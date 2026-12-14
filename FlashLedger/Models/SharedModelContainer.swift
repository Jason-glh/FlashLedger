import Foundation
import SwiftData

enum SharedModelContainer {
    static let shared: ModelContainer = {
        let schema = Schema([
            ExpenseRecord.self,
            LedgerCategory.self,
            RecurringRule.self,
            LearnedRule.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            Task { @MainActor in
                ensureDefaultCategories(in: container.mainContext)
            }
            return container
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }()

    @MainActor
    static func ensureDefaultCategories(in context: ModelContext) {
        let descriptor = FetchDescriptor<LedgerCategory>()
        let existingCount = (try? context.fetchCount(descriptor)) ?? 0
        guard existingCount == 0 else { return }

        let defaultExpenses: [(String, String, String)] = [
            ("餐饮", "fork.knife", "#FF6B35"),
            ("交通", "tram.fill", "#2EC4B6"),
            ("购物", "bag.fill", "#FF3366"),
            ("日用", "basket.fill", "#3A86FF"),
            ("果蔬零食", "carrot.fill", "#00B4D8"),
            ("娱乐", "gamecontroller.fill", "#8338EC"),
            ("居住水电", "house.fill", "#FB5607"),
            ("服饰美容", "tshirt.fill", "#F72585"),
            ("医疗健康", "cross.case.fill", "#06D6A0"),
            ("数码订阅", "iphone", "#4361EE"),
            ("人情社交", "gift.fill", "#E63946"),
            ("其他支出", "square.grid.2x2.fill", "#8D99AE")
        ]

        for (index, item) in defaultExpenses.enumerated() {
            let category = LedgerCategory(
                name: item.0,
                iconName: item.1,
                colorHex: item.2,
                type: .expense,
                sortOrder: index,
                isDefault: true
            )
            context.insert(category)
        }

        let defaultIncomes: [(String, String, String)] = [
            ("工资", "banknote.fill", "#10B981"),
            ("奖金补贴", "sparkles", "#F59E0B"),
            ("理财收益", "chart.line.uptrend.xyaxis", "#3B82F6"),
            ("红包转账", "envelope.open.fill", "#EF4444"),
            ("其他收入", "plus.circle.fill", "#6B7280")
        ]

        for (index, item) in defaultIncomes.enumerated() {
            let category = LedgerCategory(
                name: item.0,
                iconName: item.1,
                colorHex: item.2,
                type: .income,
                sortOrder: index,
                isDefault: true
            )
            context.insert(category)
        }

        try? context.save()
    }
}
