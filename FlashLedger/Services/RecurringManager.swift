import Foundation
import SwiftData

@MainActor
enum RecurringManager {

    /// 检查并自动生成已到期的周期性固定账单（房租、工资、订阅会员等）
    @discardableResult
    static func processDueRules(in context: ModelContext, upTo now: Date = Date()) -> Int {
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let calendar = Calendar.current
        var generatedCount = 0

        for rule in rules where rule.isActive && rule.amountCents > 0 {
            var cursor = rule.lastGeneratedDate ?? calendar.date(byAdding: .day, value: -1, to: rule.createdAt) ?? now
            var safetyCounter = 0

            while let nextDue = nextOccurrence(after: cursor, for: rule, calendar: calendar),
                  nextDue <= now,
                  safetyCounter < 24 {
                let record = ExpenseRecord(
                    amountCents: rule.amountCents,
                    type: rule.type,
                    categoryId: rule.categoryId,
                    note: rule.title,
                    date: nextDue,
                    source: .recurring
                )
                context.insert(record)
                rule.lastGeneratedDate = nextDue
                cursor = nextDue
                generatedCount += 1
                safetyCounter += 1
            }
        }

        if generatedCount > 0 {
            try? context.save()
            BackupManager.shared.performAutoBackup(in: context)
        }
        return generatedCount
    }

    private static func nextOccurrence(
        after anchor: Date,
        for rule: RecurringRule,
        calendar: Calendar
    ) -> Date? {
        switch rule.frequency {
        case .weekly:
            // rule.dayOfPeriod: 1(周一)...7(周日) -> Apple Calendar weekday: 1(周日), 2(周一)...7(周六)
            let appleWeekday = (rule.dayOfPeriod % 7) + 1
            var comps = DateComponents()
            comps.weekday = appleWeekday
            comps.hour = 9
            comps.minute = 0
            return calendar.nextDate(after: anchor, matching: comps, matchingPolicy: .nextTime)

        case .monthly:
            var comps = DateComponents()
            comps.day = min(max(rule.dayOfPeriod, 1), 28)
            comps.hour = 9
            comps.minute = 0
            return calendar.nextDate(after: anchor, matching: comps, matchingPolicy: .nextTime)

        case .yearly:
            var comps = DateComponents()
            comps.month = min(max(rule.monthOfYear, 1), 12)
            comps.day = min(max(rule.dayOfPeriod, 1), 28)
            comps.hour = 9
            comps.minute = 0
            return calendar.nextDate(after: anchor, matching: comps, matchingPolicy: .nextTime)
        }
    }
}
