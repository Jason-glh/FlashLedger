import Foundation
import SwiftData

struct ParsedSentenceBill {
    var amountCents: Int64
    var type: TransactionType
    var category: LedgerCategory
    var note: String
}

enum SentenceParser {

    /// 解析如「早饭豆浆油条 8.5」「打车去机场 68块5」「发工资 +12000」「午饭二十五块五」
    @MainActor
    static func parse(_ input: String, in context: ModelContext) -> ParsedSentenceBill? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        let type = CategoryMatcher.detectTransactionType(from: raw)

        guard let extraction = extractAmountAndRemainingNote(from: raw) else {
            return nil
        }

        let category = CategoryMatcher.matchCategory(
            for: extraction.note.isEmpty ? raw : extraction.note,
            type: type,
            in: context
        )

        let finalNote = extraction.note.isEmpty ? category.name : extraction.note

        return ParsedSentenceBill(
            amountCents: extraction.cents,
            type: type,
            category: category,
            note: finalNote
        )
    }

    private static func extractAmountAndRemainingNote(from text: String) -> (cents: Int64, note: String)? {
        // 1. 匹配形如 "68块5" / "8元5角" 的口语小数表达
        let colloquialPattern = #"([+-]?\s*[¥￥]?\s*(\d+)\s*[块元]\s*(\d{1,2})\s*[毛角分]?)"#
        if let regex = try? NSRegularExpression(pattern: colloquialPattern),
           let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
           let fullRange = Range(match.range(at: 1), in: text),
           let yuanRange = Range(match.range(at: 2), in: text),
           let fracRange = Range(match.range(at: 3), in: text),
           let yuan = Int64(text[yuanRange]) {
            let fracStr = String(text[fracRange])
            let fracCents: Int64
            if fracStr.count == 1, let d = Int64(fracStr) {
                fracCents = d * 10
            } else {
                fracCents = Int64(fracStr) ?? 0
            }
            let totalCents = yuan * 100 + fracCents
            if totalCents > 0 {
                let note = cleanRemainingNote(text.replacingCharacters(in: fullRange, with: " "))
                return (totalCents, note)
            }
        }

        // 2. 匹配标准阿拉伯数字金额（优先取句末或带货币单位的数字，如 "8.5", "¥35.80", "28元", "+12000"）
        let decimalPattern = #"([+-]?\s*[¥￥]?\s*(\d+(?:\.\d{1,2})?)\s*(?:元|块|RMB|rmb)?)"#
        if let regex = try? NSRegularExpression(pattern: decimalPattern) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            // 优先选最后一个合法数字（避免把 "711便利店 15.5" 里的 "711" 当成金额）
            for match in matches.reversed() {
                guard let fullRange = Range(match.range(at: 1), in: text),
                      let numRange = Range(match.range(at: 2), in: text) else { continue }
                let numberString = String(text[numRange])
                // 如果整句有多个数字，排除紧贴着 "711" / "12306" 等商户名的前置整数
                if matches.count > 1 && fullRange.upperBound < text.endIndex {
                    let suffix = String(text[fullRange.upperBound...])
                    if suffix.hasPrefix("便利店") || suffix.hasPrefix("路") {
                        continue
                    }
                }
                if let cents = CurrencyFormatter.parseToCents(numberString), cents > 0 {
                    let note = cleanRemainingNote(text.replacingCharacters(in: fullRange, with: " "))
                    return (cents, note)
                }
            }
        }

        // 3. 匹配常见中文口语金额（如 "二十五块五"、"三十八元"、"十五块"）
        let chinesePattern = #"([零一二两三四五六七八九十百千万]+)\s*[块元]\s*([一二两三四五六七八九])?\s*[毛角]?"#
        if let regex = try? NSRegularExpression(pattern: chinesePattern),
           let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
           let fullRange = Range(match.range(at: 0), in: text),
           let intRange = Range(match.range(at: 1), in: text) {
            let yuan = parseChineseInteger(String(text[intRange]))
            var jiao: Int64 = 0
            if match.range(at: 2).location != NSNotFound,
               let fracRange = Range(match.range(at: 2), in: text) {
                jiao = parseChineseDigit(text[fracRange].first) * 10
            }
            let totalCents = yuan * 100 + jiao
            if totalCents > 0 {
                let note = cleanRemainingNote(text.replacingCharacters(in: fullRange, with: " "))
                return (totalCents, note)
            }
        }

        return nil
    }

    private static func cleanRemainingNote(_ raw: String) -> String {
        raw.replacingOccurrences(of: "花了", with: " ")
            .replacingOccurrences(of: "消费", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "+-·,，。:：")))
    }

    private static func parseChineseDigit(_ ch: Character?) -> Int64 {
        switch ch {
        case "一": return 1
        case "二", "两": return 2
        case "三": return 3
        case "四": return 4
        case "五": return 5
        case "六": return 6
        case "七": return 7
        case "八": return 8
        case "九": return 9
        default: return 0
        }
    }

    private static func parseChineseInteger(_ str: String) -> Int64 {
        var total: Int64 = 0
        var current: Int64 = 0
        for ch in str {
            switch ch {
            case "零":
                continue
            case "十":
                total += (current == 0 ? 1 : current) * 10
                current = 0
            case "百":
                total += (current == 0 ? 1 : current) * 100
                current = 0
            case "千":
                total += (current == 0 ? 1 : current) * 1000
                current = 0
            case "万":
                total = (total + (current == 0 ? 1 : current)) * 10000
                current = 0
            default:
                current = parseChineseDigit(ch)
            }
        }
        return total + current
    }
}
