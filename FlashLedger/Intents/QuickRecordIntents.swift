import Foundation
import SwiftUI
import SwiftData
import AppIntents

// MARK: - 1. 截屏识别快记 Intent（绑定轻敲背面 / 操作按钮）

struct QuickScreenshotRecordIntent: AppIntent {
    static var title: LocalizedStringResource = "识别支付截图记账"
    static var description = IntentDescription("离线识别微信、支付宝、主流电商或 Apple Pay 支付截图，在屏幕顶部弹出确认卡片一键记账。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "支付截图")
    var screenshot: IntentFile

    @Parameter(title: "识别后直接静默入账（免点确认）", default: false)
    var autoCommit: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let context = SharedModelContainer.shared.mainContext
        SharedModelContainer.ensureDefaultCategories(in: context)
        RecurringManager.processDueRules(in: context)

        let imageData = screenshot.data
        let receipt = try await OfflineOCRParser.recognizeAndParse(imageData: imageData)
        let draft = OfflineOCRParser.buildPendingDraft(from: receipt, in: context)

        if autoCommit {
            commitDraft(draft, in: context)
            PendingDraftBill.clear()
            return .result(
                dialog: IntentDialog("已记入\(draft.categoryName) \(CurrencyFormatter.format(cents: draft.amountCents))"),
                view: SnippetConfirmationView(draft: draft, isCommitted: true)
            )
        } else {
            PendingDraftBill.save(draft)
            return .result(
                dialog: IntentDialog("识别到\(draft.platformName)\(draft.type.title) \(CurrencyFormatter.format(cents: draft.amountCents))"),
                view: SnippetConfirmationView(draft: draft, isCommitted: false)
            )
        }
    }
}

// MARK: - 2. 顶部悬浮卡片点击「确认入账」动作

struct ConfirmPendingDraftIntent: AppIntent {
    static var title: LocalizedStringResource = "确认记入待定账单"
    static var description = IntentDescription("将悬浮卡片中待确认的解析账单正式写入本地账本并同步备份。")
    static var openAppWhenRun: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let context = SharedModelContainer.shared.mainContext
        guard let draft = PendingDraftBill.load() else {
            throw ConfirmDraftError.noPendingDraft
        }

        commitDraft(draft, in: context)
        PendingDraftBill.clear()

        return .result(
            dialog: IntentDialog("已入账：\(draft.categoryName) \(CurrencyFormatter.format(cents: draft.amountCents))"),
            view: SnippetConfirmationView(draft: draft, isCommitted: true)
        )
    }

    private enum ConfirmDraftError: LocalizedError {
        case noPendingDraft
        var errorDescription: String? { "当前没有待确认的账单，可能已经入账。" }
    }
}

// MARK: - 3. 一句话自然语言快记 Intent（支持快捷指令 / Siri 输入）

struct QuickSentenceRecordIntent: AppIntent {
    static var title: LocalizedStringResource = "一句话极速记账"
    static var description = IntentDescription("输入如「早饭豆浆油条 8.5」，离线自动拆解金额、分类与备注。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "账单内容", requestValueDialog: IntentDialog("请说出或输入这笔消费，例如：午饭麦当劳 28.5"))
    var sentence: String

    @Parameter(title: "直接入账（免点确认）", default: false)
    var autoCommit: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let context = SharedModelContainer.shared.mainContext
        SharedModelContainer.ensureDefaultCategories(in: context)

        guard let parsed = SentenceParser.parse(sentence, in: context) else {
            throw SentenceIntentError.cannotExtractAmount
        }

        let draft = PendingDraftBill(
            id: UUID(),
            amountCents: parsed.amountCents,
            typeRaw: parsed.type.rawValue,
            categoryId: parsed.category.id,
            categoryName: parsed.category.name,
            categoryIcon: parsed.category.iconName,
            categoryColorHex: parsed.category.colorHex,
            note: parsed.note,
            date: Date(),
            sourceRaw: RecordSource.sentence.rawValue,
            platformName: "一句话快记"
        )

        if autoCommit {
            commitDraft(draft, in: context)
            PendingDraftBill.clear()
            return .result(
                dialog: IntentDialog("已入账：\(draft.categoryName) \(CurrencyFormatter.format(cents: draft.amountCents))"),
                view: SnippetConfirmationView(draft: draft, isCommitted: true)
            )
        } else {
            PendingDraftBill.save(draft)
            return .result(
                dialog: IntentDialog("识别为\(draft.categoryName) \(CurrencyFormatter.format(cents: draft.amountCents))"),
                view: SnippetConfirmationView(draft: draft, isCommitted: false)
            )
        }
    }

    private enum SentenceIntentError: LocalizedError {
        case cannotExtractAmount
        var errorDescription: String? { "未识别到金额，请包含数字，例如：买水果 25.5" }
    }
}

// MARK: - Shared Commit Helper & AppShortcutsProvider

@MainActor
private func commitDraft(_ draft: PendingDraftBill, in context: ModelContext) {
    let record = ExpenseRecord(
        id: draft.id,
        amountCents: draft.amountCents,
        type: draft.type,
        categoryId: draft.categoryId,
        note: draft.note,
        date: draft.date,
        source: draft.source
    )
    context.insert(record)
    try? context.save()
    BackupManager.shared.performAutoBackup(in: context)
}

struct FlashLedgerShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickSentenceRecordIntent(),
            phrases: [
                "用\(.applicationName)快记一笔",
                "在\(.applicationName)一句话记账"
            ],
            shortTitle: "一句话快记",
            systemImageName: "bolt.circle.fill"
        )
    }
}
