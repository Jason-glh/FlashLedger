import Foundation
import UIKit
import Vision
import SwiftData

struct OCRParsedReceipt {
    var amountCents: Int64
    var type: TransactionType
    var merchantOrNote: String
    var platformName: String
    var rawTextSummary: String
}

enum OfflineOCRParserError: LocalizedError {
    case invalidImage
    case amountNotFound

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "无法读取截图图像，请重试。"
        case .amountNotFound:
            return "未能在截图中识别到有效的支付金额。"
        }
    }
}

enum OfflineOCRParser {

    private struct OCRLine {
        let text: String
        /// Vision 归一化坐标系：左下角为 (0,0)，右上角为 (1,1)
        let box: CGRect

        var midY: CGFloat { box.midY }
        var height: CGFloat { box.height }
    }

    /// 常见支付页底部红包、满减、信贷广告干扰词
    private static let promoNoiseKeywords: [String] = [
        "红包", "立减", "优惠券", "代金券", "满减", "膨胀", "先用后付", "先享后付",
        "摇一摇", "奖励金", "刮刮", "抽奖", "免单", "领券", "借款", "借钱", "额度",
        "分期", "月付", "花呗", "白条", "立返", "返现", "补贴券", "再买", "推荐",
        "猜你喜欢", "广告", "立即领取", "最高可得", "元券"
    ]

    /// 非主实付金额字段（原价/余额/优惠抵扣行）
    private static let secondaryAmountLabels: [String] = [
        "原价", "商品总价", "优惠", "折扣", "抵扣", "减免", "余额", "零钱", "积分", "手续费"
    ]

    /// 实付金额强正向锚点
    private static let primaryAmountAnchors: [String] = [
        "支付成功", "付款成功", "交易成功", "实付", "合计", "支付金额", "订单金额", "扣款"
    ]

    /// 非商户名的通用界面标题词
    private static let genericUITitles: [String] = [
        "支付成功", "付款成功", "交易成功", "账单详情", "交易详情", "订单详情",
        "完成", "关闭", "返回商家", "查看订单", "微信支付", "支付宝", "全部账单",
        "当前状态", "支付方式", "付款方式", "创建时间", "支付时间", "交易时间",
        "交易单号", "商户单号", "订单编号", "商品说明", "收款方", "商户全称"
    ]

    static func recognizeAndParse(imageData: Data) async throws -> OCRParsedReceipt {
        guard let uiImage = UIImage(data: imageData),
              let cgImage = uiImage.cgImage else {
            throw OfflineOCRParserError.invalidImage
        }

        let lines = try await recognizeLines(from: cgImage)
        guard !lines.isEmpty else {
            throw OfflineOCRParserError.amountNotFound
        }

        let platform = detectPlatform(from: lines)
        let transactionType = detectType(from: lines)

        guard let bestAmount = selectPrimaryAmount(from: lines) else {
            throw OfflineOCRParserError.amountNotFound
        }

        let merchant = extractMerchant(from: lines, aroundAmountLine: bestAmount.line, platform: platform)
        let summary = lines.prefix(12).map(\.text).joined(separator: " | ")

        return OCRParsedReceipt(
            amountCents: bestAmount.cents,
            type: transactionType,
            merchantOrNote: merchant,
            platformName: platform,
            rawTextSummary: summary
        )
    }

    @MainActor
    static func buildPendingDraft(from receipt: OCRParsedReceipt, in context: ModelContext) -> PendingDraftBill {
        let searchKey = receipt.merchantOrNote.isEmpty ? receipt.platformName : receipt.merchantOrNote
        let category = CategoryMatcher.matchCategory(for: searchKey, type: receipt.type, in: context)
        let note = receipt.merchantOrNote.isEmpty ? "\(receipt.platformName)消费" : receipt.merchantOrNote

        return PendingDraftBill(
            id: UUID(),
            amountCents: receipt.amountCents,
            typeRaw: receipt.type.rawValue,
            categoryId: category.id,
            categoryName: category.name,
            categoryIcon: category.iconName,
            categoryColorHex: category.colorHex,
            note: note,
            date: Date(),
            sourceRaw: RecordSource.screenshot.rawValue,
            platformName: receipt.platformName
        )
    }

    // MARK: - Vision OCR

    private static func recognizeLines(from cgImage: CGImage) async throws -> [OCRLine] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, err in
                    if let err = err {
                        continuation.resume(throwing: err)
                        return
                    }
                    let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                    let extracted: [OCRLine] = observations.compactMap { obs in
                        guard let candidate = obs.topCandidates(1).first else { return nil }
                        let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return nil }
                        return OCRLine(text: trimmed, box: obs.boundingBox)
                    }
                    // 按从上到下排序（Vision midY 越大越靠上）
                    let sorted = extracted.sorted { $0.midY > $1.midY }
                    continuation.resume(returning: sorted)
                }
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "en-US"]
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Platform & Direction Detection

    private static func detectPlatform(from lines: [OCRLine]) -> String {
        let joined = lines.map(\.text).joined(separator: " ")
        if joined.contains("微信支付") || joined.contains("零钱通") || joined.contains("微信红包") {
            return "微信支付"
        }
        if joined.contains("支付宝") || joined.contains("花呗") || joined.contains("余额宝") {
            return "支付宝"
        }
        if joined.contains("Apple Pay") || joined.contains("钱包") || joined.contains("Apple Card") {
            return "Apple Pay"
        }
        if joined.contains("美团") {
            return "美团"
        }
        if joined.contains("拼多多") || joined.contains("多多支付") {
            return "拼多多"
        }
        if joined.contains("京东") || joined.contains("白条") {
            return "京东"
        }
        if joined.contains("淘宝") || joined.contains("天猫") {
            return "淘宝"
        }
        return "移动支付"
    }

    private static func detectType(from lines: [OCRLine]) -> TransactionType {
        for line in lines where line.midY > 0.45 {
            if line.text.contains("已存入零钱") || line.text.contains("收款成功") || line.text.contains("退款成功") {
                return .income
            }
            if line.text.hasPrefix("+") && line.text.contains(".") {
                return .income
            }
        }
        return .expense
    }

    // MARK: - Layout-Aware Amount Scoring

    private static func selectPrimaryAmount(from lines: [OCRLine]) -> (cents: Int64, line: OCRLine)? {
        // 排除顶部状态栏时间/电量 (midY > 0.93)
        let contentLines = lines.filter { $0.midY <= 0.93 }

        struct Candidate {
            let cents: Int64
            let line: OCRLine
            let score: Double
        }

        var candidates: [Candidate] = []
        let amountRegex = try? NSRegularExpression(
            pattern: #"(?:[+-]\s*)?(?:[¥￥]|RMB|CNY)?\s*(\d{1,6}\.\d{2})|(?:[¥￥])\s*(\d{1,6}(?:\.\d{1,2})?)"#
        )

        for (index, line) in contentLines.enumerated() {
            // 1. 强过滤：该行自身包含红包/立减/满减等营销词直接跳过
            if containsAny(line.text, keywords: promoNoiseKeywords) {
                continue
            }
            // 排除日期时间与订单长串编号
            if line.text.contains(":") && line.text.contains("-") {
                continue
            }

            guard let regex = amountRegex else { continue }
            let matches = regex.matches(in: line.text, range: NSRange(line.text.startIndex..., in: line.text))
            guard !matches.isEmpty else { continue }

            for match in matches {
                let numRange: Range<String.Index>?
                if match.range(at: 1).location != NSNotFound {
                    numRange = Range(match.range(at: 1), in: line.text)
                } else {
                    numRange = Range(match.range(at: 2), in: line.text)
                }
                guard let validRange = numRange,
                      let cents = CurrencyFormatter.parseToCents(String(line.text[validRange])),
                      cents > 0,
                      cents < 50_000_000 else { continue }

                var score = 0.0

                // A. 核心权重：字体框物理高度（微信/支付宝/电商/Apple Pay 主实付金额字号全屏最大）
                score += Double(line.height) * 1800.0

                // B. 屏幕垂直区间权重：支付成功页主金额通常位于屏幕中上方 (midY: 0.48 ~ 0.88)
                if line.midY >= 0.50 && line.midY <= 0.88 {
                    score += 45.0
                } else if line.midY >= 0.35 && line.midY < 0.50 {
                    score += 10.0
                } else if line.midY < 0.32 {
                    // 屏幕底部 30% 多为支付后摇红包、领券广告区，大幅降权
                    score -= 65.0
                }

                // C. 货币符号与独立行加分
                if line.text.contains("¥") || line.text.contains("￥") {
                    score += 30.0
                }
                if line.text.trimmingCharacters(in: .whitespaces).count <= 14 {
                    score += 20.0
                }

                // D. 上下文邻近行锚点加减分
                let contextWindow = neighborTexts(in: contentLines, around: index, radius: 2)
                if containsAny(contextWindow, keywords: primaryAmountAnchors) {
                    score += 35.0
                }
                if containsAny(line.text, keywords: secondaryAmountLabels) {
                    score -= 80.0
                }
                if containsAny(contextWindow, keywords: promoNoiseKeywords) && line.height < 0.035 {
                    score -= 70.0
                }

                candidates.append(Candidate(cents: cents, line: line, score: score))
            }
        }

        guard let winner = candidates.max(by: { $0.score < $1.score }) else {
            return nil
        }
        return (winner.cents, winner.line)
    }

    // MARK: - Merchant / Note Extraction

    private static func extractMerchant(
        from lines: [OCRLine],
        aroundAmountLine amountLine: OCRLine,
        platform: String
    ) -> String {
        let contentLines = lines.filter { $0.midY <= 0.92 && $0.midY >= 0.25 }

        // 1. 账单详情页常见键值结构：「商户全称 / 收款方 / 商品说明」右侧或下一行
        let detailLabels = ["商户全称", "收款方", "商家名称", "商品说明"]
        for (idx, line) in contentLines.enumerated() {
            for label in detailLabels where line.text.contains(label) {
                let inlineValue = line.text
                    .replacingOccurrences(of: label, with: "")
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：")))
                if inlineValue.count >= 2 {
                    return inlineValue
                }
                // 查找同一水平高度（右侧列）或紧邻下一行
                for candidate in contentLines[(idx + 1)...].prefix(2) {
                    if abs(candidate.midY - line.midY) < 0.025 || (line.midY - candidate.midY) < 0.05 {
                        if isCleanMerchantCandidate(candidate.text) {
                            return candidate.text
                        }
                    }
                }
            }
        }

        // 2. 支付成功页：主金额正上方最近的干净文本行通常是商户名称（如微信/支付宝/Apple Pay）
        let linesAboveAmount = contentLines
            .filter { $0.midY > amountLine.midY && ($0.midY - amountLine.midY) < 0.22 }
            .sorted { $0.midY < $1.midY } // 从离金额最近的一行往上找

        for candidate in linesAboveAmount {
            if isCleanMerchantCandidate(candidate.text) {
                return candidate.text
            }
        }

        // 3. 电商内嵌页兜底
        if ["美团", "拼多多", "京东", "淘宝"].contains(platform) {
            return "\(platform)订单"
        }

        return ""
    }

    private static func isCleanMerchantCandidate(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 && trimmed.count <= 28 else { return false }
        if containsAny(trimmed, keywords: promoNoiseKeywords) { return false }
        if containsAny(trimmed, keywords: secondaryAmountLabels) { return false }
        for title in genericUITitles {
            if trimmed == title || trimmed.hasPrefix(title + ":") || trimmed.hasPrefix(title + "：") {
                return false
            }
        }
        // 排除纯数字/金额/时间
        let digitsAndSymbols = CharacterSet(charactersIn: "0123456789.,+-¥￥:：/ ")
        if trimmed.unicodeScalars.allSatisfy({ digitsAndSymbols.contains($0) }) {
            return false
        }
        return true
    }

    private static func neighborTexts(in lines: [OCRLine], around index: Int, radius: Int) -> String {
        let lower = max(0, index - radius)
        let upper = min(lines.count - 1, index + radius)
        guard lower <= upper else { return "" }
        return lines[lower...upper].map(\.text).joined(separator: " ")
    }

    private static func containsAny(_ text: String, keywords: [String]) -> Bool {
        for kw in keywords where text.localizedCaseInsensitiveContains(kw) {
            return true
        }
        return false
    }
}
