import Foundation
import SwiftUI
import SwiftData

// MARK: - Enums

enum TransactionType: String, Codable, CaseIterable, Identifiable {
    case expense
    case income

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        }
    }

    var signPrefix: String {
        switch self {
        case .expense: return "-"
        case .income: return "+"
        }
    }
}

enum RecordSource: String, Codable, CaseIterable, Identifiable {
    case manual
    case screenshot
    case sentence
    case recurring

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: return "手记"
        case .screenshot: return "截屏快记"
        case .sentence: return "一句话快记"
        case .recurring: return "周期自动"
        }
    }

    var iconName: String {
        switch self {
        case .manual: return "hand.tap.fill"
        case .screenshot: return "camera.viewfinder"
        case .sentence: return "text.bubble.fill"
        case .recurring: return "arrow.triangle.2.circlepath"
        }
    }
}

enum RecurringFrequency: String, Codable, CaseIterable, Identifiable {
    case weekly
    case monthly
    case yearly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        }
    }
}

// MARK: - SwiftData Models

@Model
final class ExpenseRecord {
    var id: UUID
    /// 金额（以「分」为单位存储整数，彻底杜绝浮点精度误差）
    var amountCents: Int64
    var typeRaw: String
    var categoryId: UUID
    var note: String
    var date: Date
    var sourceRaw: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        amountCents: Int64,
        type: TransactionType = .expense,
        categoryId: UUID,
        note: String = "",
        date: Date = Date(),
        source: RecordSource = .manual,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.amountCents = max(0, amountCents)
        self.typeRaw = type.rawValue
        self.categoryId = categoryId
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        self.date = date
        self.sourceRaw = source.rawValue
        self.createdAt = createdAt
    }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var source: RecordSource {
        get { RecordSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var amountDouble: Double {
        Double(amountCents) / 100.0
    }

    var formattedAmount: String {
        CurrencyFormatter.format(cents: amountCents)
    }

    var signedFormattedAmount: String {
        "\(type.signPrefix)¥\(CurrencyFormatter.formatNumber(cents: amountCents))"
    }
}

@Model
final class LedgerCategory {
    var id: UUID
    var name: String
    var iconName: String
    var colorHex: String
    var typeRaw: String
    var sortOrder: Int
    var isDefault: Bool

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String,
        colorHex: String,
        type: TransactionType,
        sortOrder: Int,
        isDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorHex = colorHex
        self.typeRaw = type.rawValue
        self.sortOrder = sortOrder
        self.isDefault = isDefault
    }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var color: Color {
        Color(hex: colorHex)
    }
}

@Model
final class RecurringRule {
    var id: UUID
    var title: String
    var amountCents: Int64
    var typeRaw: String
    var categoryId: UUID
    var frequencyRaw: String
    /// 每周: 1(周一)...7(周日)；每月/每年: 1...28
    var dayOfPeriod: Int
    /// 每年模式下使用的月份 (1...12)
    var monthOfYear: Int
    var lastGeneratedDate: Date?
    var isActive: Bool
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        amountCents: Int64,
        type: TransactionType = .expense,
        categoryId: UUID,
        frequency: RecurringFrequency = .monthly,
        dayOfPeriod: Int = 1,
        monthOfYear: Int = 1,
        lastGeneratedDate: Date? = nil,
        isActive: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.amountCents = max(0, amountCents)
        self.typeRaw = type.rawValue
        self.categoryId = categoryId
        self.frequencyRaw = frequency.rawValue
        self.dayOfPeriod = dayOfPeriod
        self.monthOfYear = monthOfYear
        self.lastGeneratedDate = lastGeneratedDate
        self.isActive = isActive
        self.createdAt = createdAt
    }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }

    var frequency: RecurringFrequency {
        get { RecurringFrequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    var scheduleDescription: String {
        switch frequency {
        case .weekly:
            let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
            let idx = min(max(dayOfPeriod - 1, 0), 6)
            return "每周\(names[idx])"
        case .monthly:
            return "每月 \(dayOfPeriod) 日"
        case .yearly:
            return "每年 \(monthOfYear) 月 \(dayOfPeriod) 日"
        }
    }
}

@Model
final class LearnedRule {
    var id: UUID
    var keyword: String
    var categoryId: UUID
    var typeRaw: String
    var hitCount: Int
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        keyword: String,
        categoryId: UUID,
        type: TransactionType = .expense,
        hitCount: Int = 1,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.keyword = keyword.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        self.categoryId = categoryId
        self.typeRaw = type.rawValue
        self.hitCount = hitCount
        self.updatedAt = updatedAt
    }

    var type: TransactionType {
        get { TransactionType(rawValue: typeRaw) ?? .expense }
        set { typeRaw = newValue.rawValue }
    }
}

// MARK: - Pending Draft for Shortcuts Floating Snippet & Deep Link

struct PendingDraftBill: Codable, Equatable {
    var id: UUID
    var amountCents: Int64
    var typeRaw: String
    var categoryId: UUID
    var categoryName: String
    var categoryIcon: String
    var categoryColorHex: String
    var note: String
    var date: Date
    var sourceRaw: String
    var platformName: String

    var type: TransactionType {
        TransactionType(rawValue: typeRaw) ?? .expense
    }

    var source: RecordSource {
        RecordSource(rawValue: sourceRaw) ?? .screenshot
    }

    private static let storageKey = "flashledger.pendingDraftBill"

    static func save(_ draft: PendingDraftBill) {
        if let data = try? JSONEncoder().encode(draft) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    static func load() -> PendingDraftBill? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(PendingDraftBill.self, from: data)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}

// MARK: - Formatting & Color Helpers

enum CurrencyFormatter {
    private static let twoFractionFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    private static let cleanFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f
    }()

    static func format(cents: Int64, alwaysShowDecimals: Bool = false) -> String {
        "¥\(formatNumber(cents: cents, alwaysShowDecimals: alwaysShowDecimals))"
    }

    static func formatNumber(cents: Int64, alwaysShowDecimals: Bool = false) -> String {
        let value = Double(cents) / 100.0
        let formatter = (alwaysShowDecimals || cents % 100 != 0) ? twoFractionFormatter : cleanFormatter
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func parseToCents(_ text: String) -> Int64? {
        let cleaned = text
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "￥", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let decimal = Decimal(string: cleaned), decimal > 0 else { return nil }
        let multiplied = decimal * Decimal(100)
        var rounded = Decimal()
        var source = multiplied
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (58, 134, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
