import SwiftUI
import UIKit
import SwiftData
import Charts

enum StatsPeriod: String, CaseIterable, Identifiable {
    case week = "按周"
    case month = "按月"
    case year = "按年"
    case custom = "自定义"

    var id: String { rawValue }
}

struct StatsView: View {
    @Query(sort: \ExpenseRecord.date, order: .forward) private var allRecords: [ExpenseRecord]
    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    @State private var period: StatsPeriod = .month
    @State private var selectedType: TransactionType = .expense
    @State private var anchorDate: Date = Date()
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()

    private var categoryById: [UUID: LedgerCategory] {
        Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })
    }

    private var currentInterval: DateInterval {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        switch period {
        case .week:
            return cal.dateInterval(of: .weekOfYear, for: anchorDate) ?? DateInterval(start: anchorDate, duration: 86400 * 7)
        case .month:
            return cal.dateInterval(of: .month, for: anchorDate) ?? DateInterval(start: anchorDate, duration: 86400 * 30)
        case .year:
            return cal.dateInterval(of: .year, for: anchorDate) ?? DateInterval(start: anchorDate, duration: 86400 * 365)
        case .custom:
            let start = cal.startOfDay(for: min(customStartDate, customEndDate))
            let endInclusive = cal.startOfDay(for: max(customStartDate, customEndDate))
            let endExclusive = cal.date(byAdding: .day, value: 1, to: endInclusive) ?? endInclusive
            return DateInterval(start: start, end: max(start, endExclusive))
        }
    }

    private var filteredRecords: [ExpenseRecord] {
        let interval = currentInterval
        return allRecords.filter { rec in
            rec.type == selectedType && rec.date >= interval.start && rec.date < interval.end
        }
    }

    private var totalCents: Int64 {
        filteredRecords.reduce(0) { $0 + $1.amountCents }
    }

    private struct TrendBucket: Identifiable {
        let id: Int
        let label: String
        let cents: Int64
        var yuan: Double { Double(cents) / 100.0 }
    }

    private struct CategorySummary: Identifiable {
        let id: UUID
        let name: String
        let iconName: String
        let color: Color
        let cents: Int64
        let count: Int
        let ratio: Double
        var yuan: Double { Double(cents) / 100.0 }
    }

    private var trendBuckets: [TrendBucket] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let interval = currentInterval

        switch period {
        case .week:
            let labels = ["一", "二", "三", "四", "五", "六", "日"]
            return (0..<7).map { offset in
                let dayStart = cal.date(byAdding: .day, value: offset, to: interval.start) ?? interval.start
                let sum = filteredRecords
                    .filter { cal.isDate($0.date, inSameDayAs: dayStart) }
                    .reduce(Int64(0)) { $0 + $1.amountCents }
                return TrendBucket(id: offset, label: labels[offset], cents: sum)
            }

        case .month:
            let dayRange = cal.range(of: .day, in: .month, for: interval.start) ?? 1..<31
            return dayRange.map { day in
                let sum = filteredRecords
                    .filter { cal.component(.day, from: $0.date) == day }
                    .reduce(Int64(0)) { $0 + $1.amountCents }
                let label = (day == 1 || day % 5 == 0) ? "\(day)" : ""
                return TrendBucket(id: day, label: label, cents: sum)
            }

        case .year:
            return (1...12).map { month in
                let sum = filteredRecords
                    .filter { cal.component(.month, from: $0.date) == month }
                    .reduce(Int64(0)) { $0 + $1.amountCents }
                return TrendBucket(id: month, label: "\(month)月", cents: sum)
            }

        case .custom:
            let totalDays = max(1, cal.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1)
            if totalDays <= 45 {
                let strideStep = max(1, totalDays / 6)
                let df = DateFormatter()
                df.dateFormat = "M/d"
                return (0..<totalDays).map { offset in
                    let dayStart = cal.date(byAdding: .day, value: offset, to: interval.start) ?? interval.start
                    let sum = filteredRecords
                        .filter { cal.isDate($0.date, inSameDayAs: dayStart) }
                        .reduce(Int64(0)) { $0 + $1.amountCents }
                    let label = (offset == 0 || offset == totalDays - 1 || offset % strideStep == 0) ? df.string(from: dayStart) : ""
                    return TrendBucket(id: offset, label: label, cents: sum)
                }
            } else {
                // 跨度较长时按月份聚合展示柱状趋势
                var buckets: [TrendBucket] = []
                var cursor = cal.date(from: cal.dateComponents([.year, .month], from: interval.start)) ?? interval.start
                var idx = 0
                let df = DateFormatter()
                df.dateFormat = "yy/M"
                while cursor < interval.end && idx < 36 {
                    let nextMonth = cal.date(byAdding: .month, value: 1, to: cursor) ?? interval.end
                    let sum = filteredRecords
                        .filter { $0.date >= cursor && $0.date < nextMonth }
                        .reduce(Int64(0)) { $0 + $1.amountCents }
                    buckets.append(TrendBucket(id: idx, label: df.string(from: cursor), cents: sum))
                    cursor = nextMonth
                    idx += 1
                }
                return buckets
            }
        }
    }

    private var categorySummaries: [CategorySummary] {
        let total = max(Double(totalCents), 1.0)
        let grouped = Dictionary(grouping: filteredRecords, by: \.categoryId)
        return grouped.map { (catId, recs) in
            let cat = categoryById[catId]
            let sum = recs.reduce(Int64(0)) { $0 + $1.amountCents }
            return CategorySummary(
                id: catId,
                name: cat?.name ?? "未分类",
                iconName: cat?.iconName ?? "questionmark",
                color: cat?.color ?? .gray,
                cents: sum,
                count: recs.count,
                ratio: Double(sum) / total
            )
        }
        .sorted { $0.cents > $1.cents }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    periodControlCard
                    trendChartCard
                    donutAndRankingCard
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("统计报表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("收支", selection: $selectedType) {
                        ForEach(TransactionType.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 120)
                }
            }
        }
    }

    // MARK: - Cards

    private var periodControlCard: some View {
        VStack(spacing: 14) {
            Picker("统计周期", selection: $period) {
                ForEach(StatsPeriod.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if period == .custom {
                HStack {
                    DatePicker("起", selection: $customStartDate, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                    Spacer()
                    DatePicker("止", selection: $customEndDate, in: customStartDate..., displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                }
                .font(.caption)
            } else {
                HStack {
                    Button {
                        shiftPeriod(by: -1)
                    } label: {
                        Image(systemName: "chevron.left.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(spacing: 3) {
                        Text(periodTitle)
                            .font(.subheadline.weight(.semibold))
                        Text("共 \(filteredRecords.count) 笔\(selectedType.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        shiftPeriod(by: 1)
                    } label: {
                        Image(systemName: "chevron.right.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Text(CurrencyFormatter.format(cents: totalCents, alwaysShowDecimals: true))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(selectedType == .income ? Color.green : Color.primary)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var trendChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(selectedType.title)趋势")
                .font(.subheadline.weight(.semibold))

            Chart(trendBuckets) { bucket in
                BarMark(
                    x: .value("时间", bucket.id),
                    y: .value("金额", bucket.yuan)
                )
                .foregroundStyle(selectedType == .income ? Color.green.gradient : Color.accentColor.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: trendBuckets.map(\.id)) { value in
                    if let idx = value.as(Int.self),
                       let match = trendBuckets.first(where: { $0.id == idx }),
                       !match.label.isEmpty {
                        AxisValueLabel {
                            Text(match.label)
                                .font(.caption2)
                        }
                    }
                }
            }
            .frame(height: 180)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var donutAndRankingCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("分类占比与排行")
                .font(.subheadline.weight(.semibold))

            if categorySummaries.isEmpty {
                Text("当前周期暂无\(selectedType.title)记录")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else {
                ZStack {
                    Chart(categorySummaries) { item in
                        SectorMark(
                            angle: .value("金额", item.yuan),
                            innerRadius: .ratio(0.62),
                            angularInset: 1.5
                        )
                        .foregroundStyle(item.color)
                        .cornerRadius(4)
                    }
                    .frame(height: 210)

                    VStack(spacing: 2) {
                        Text("总\(selectedType.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(CurrencyFormatter.format(cents: totalCents))
                            .font(.system(.headline, design: .rounded).weight(.bold))
                    }
                }

                Divider()

                VStack(spacing: 14) {
                    ForEach(categorySummaries) { item in
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(item.color.opacity(0.16))
                                    .frame(width: 38, height: 38)
                                Image(systemName: item.iconName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(item.color)
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(item.name)
                                        .font(.subheadline.weight(.medium))
                                    Text(String(format: "%.1f%% · %d笔", item.ratio * 100, item.count))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(CurrencyFormatter.format(cents: item.cents, alwaysShowDecimals: true))
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.secondary.opacity(0.12))
                                            .frame(height: 6)
                                        Capsule()
                                            .fill(item.color)
                                            .frame(width: max(6, geo.size.width * item.ratio), height: 6)
                                    }
                                }
                                .frame(height: 6)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Helpers

    private var periodTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        switch period {
        case .week:
            let interval = currentInterval
            f.dateFormat = "M月d日"
            let endDay = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
            return "\(f.string(from: interval.start)) - \(f.string(from: endDay))"
        case .month:
            f.dateFormat = "yyyy年M月"
            return f.string(from: anchorDate)
        case .year:
            f.dateFormat = "yyyy年"
            return f.string(from: anchorDate)
        case .custom:
            f.dateFormat = "yyyy.M.d"
            return "\(f.string(from: customStartDate))-\(f.string(from: customEndDate))"
        }
    }

    private func shiftPeriod(by step: Int) {
        let cal = Calendar.current
        let comp: Calendar.Component
        switch period {
        case .week: comp = .weekOfYear
        case .month: comp = .month
        case .year: comp = .year
        case .custom: return
        }
        if let shifted = cal.date(byAdding: comp, value: step, to: anchorDate) {
            anchorDate = shifted
        }
    }
}
