import SwiftUI
import SwiftData
import UIKit

enum HomeDateQueryMode: String, CaseIterable, Identifiable {
    case cycle = "月度账期"
    case customRange = "自定义日期"

    var id: String { rawValue }
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseRecord.date, order: .reverse) private var allRecords: [ExpenseRecord]
    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    let onOpenKeypad: () -> Void
    let onEditRecord: (ExpenseRecord) -> Void

    /// 每月账期起始日（1~28；例如设为 15，则账期为 2026.12.15–2027.1.14）
    @AppStorage("flashledger.billingCycleStartDay") private var billingCycleStartDay: Int = 1
    @AppStorage("flashledger.hideHomeAmounts") private var hideAmounts: Bool = false

    @State private var dateQueryMode: HomeDateQueryMode = .cycle
    /// 月度账期偏移（0 = 当前所在账期，-1 = 上一账期，+1 = 下一账期）
    @State private var cycleOffset: Int = 0
    @State private var customStartDate: Date = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    @State private var customEndDate: Date = Date()
    @State private var showDateRangeSheet: Bool = false

    @State private var quickSentenceInput: String = ""
    @State private var toastText: String?

    // 搜索与分类/金额附加筛选状态
    @State private var isFilterExpanded: Bool = false
    @State private var searchKeyword: String = ""
    @State private var filterCategoryId: UUID?
    @State private var minAmountText: String = ""
    @State private var maxAmountText: String = ""

    private var categoryById: [UUID: LedgerCategory] {
        Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })
    }

    /// 当前生效的起止日期（均为闭区间自然日：startOfDay(start) ... startOfDay(end)）
    private var activeDateRange: (start: Date, end: Date) {
        let cal = Calendar.current
        switch dateQueryMode {
        case .cycle:
            let baseRange = Self.computeBillingCycle(containing: Date(), startDay: billingCycleStartDay, calendar: cal)
            guard cycleOffset != 0 else { return baseRange }
            let shiftedStart = cal.date(byAdding: .month, value: cycleOffset, to: baseRange.start) ?? baseRange.start
            let nextStart = cal.date(byAdding: .month, value: 1, to: shiftedStart) ?? shiftedStart
            let shiftedEnd = cal.date(byAdding: .day, value: -1, to: nextStart) ?? shiftedStart
            return (cal.startOfDay(for: shiftedStart), cal.startOfDay(for: shiftedEnd))

        case .customRange:
            let s = cal.startOfDay(for: min(customStartDate, customEndDate))
            let e = cal.startOfDay(for: max(customStartDate, customEndDate))
            return (s, e)
        }
    }

    private var isExtraFilteringActive: Bool {
        !searchKeyword.trimmingCharacters(in: .whitespaces).isEmpty
            || filterCategoryId != nil
            || !minAmountText.isEmpty
            || !maxAmountText.isEmpty
    }

    private var displayedRecords: [ExpenseRecord] {
        let cal = Calendar.current
        let range = activeDateRange
        let upperExclusive = cal.date(byAdding: .day, value: 1, to: range.end) ?? range.end

        let minCents = CurrencyFormatter.parseToCents(minAmountText)
        let maxCents = CurrencyFormatter.parseToCents(maxAmountText)
        let trimmedKeyword = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)

        return allRecords.filter { record in
            guard record.date >= range.start && record.date < upperExclusive else {
                return false
            }

            if let catId = filterCategoryId, record.categoryId != catId {
                return false
            }

            if !trimmedKeyword.isEmpty {
                let catName = categoryById[record.categoryId]?.name ?? ""
                let matchedNote = record.note.localizedCaseInsensitiveContains(trimmedKeyword)
                let matchedCat = catName.localizedCaseInsensitiveContains(trimmedKeyword)
                if !matchedNote && !matchedCat { return false }
            }

            if let minC = minCents, record.amountCents < minC {
                return false
            }
            if let maxC = maxCents, record.amountCents > maxC {
                return false
            }
            return true
        }
    }

    private var groupedByDay: [(day: Date, records: [ExpenseRecord])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: displayedRecords) { cal.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { day in
            (day: day, records: dict[day] ?? [])
        }
    }

    private var totalExpenseCents: Int64 {
        displayedRecords.filter { $0.type == .expense }.reduce(0) { $0 + $1.amountCents }
    }

    private var totalIncomeCents: Int64 {
        displayedRecords.filter { $0.type == .income }.reduce(0) { $0 + $1.amountCents }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                List {
                    Section {
                        summaryCard
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    if isFilterExpanded {
                        Section {
                            advancedFilterPanel
                        }
                    }

                    if groupedByDay.isEmpty {
                        Section {
                            emptyPlaceholder
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } else {
                        ForEach(groupedByDay, id: \.day) { group in
                            Section(header: dayHeader(for: group.day, records: group.records)) {
                                ForEach(group.records) { record in
                                    Button {
                                        onEditRecord(record)
                                    } label: {
                                        transactionRow(record)
                                    }
                                    .buttonStyle(.plain)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            deleteRecord(record)
                                        } label: {
                                            Label("删除", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section {
                        Color.clear.frame(height: 68)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.insetGrouped)

                floatingQuickBar
            }
            .navigationTitle("闪记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if dateQueryMode == .customRange || cycleOffset != 0 {
                        Button("回到当期") {
                            withAnimation(.snappy) {
                                dateQueryMode = .cycle
                                cycleOffset = 0
                            }
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button {
                            showDateRangeSheet = true
                        } label: {
                            Image(systemName: dateQueryMode == .customRange ? "calendar.badge.clock" : "calendar")
                        }

                        Button {
                            withAnimation(.snappy) {
                                isFilterExpanded.toggle()
                            }
                        } label: {
                            Image(systemName: isExtraFilteringActive ? "line.3.horizontal.decrease.circle.fill" : "magnifyingglass")
                        }
                    }
                }
            }
            .sheet(isPresented: $showDateRangeSheet) {
                HomeDateRangeSheet(
                    mode: $dateQueryMode,
                    billingCycleStartDay: $billingCycleStartDay,
                    cycleOffset: $cycleOffset,
                    customStartDate: $customStartDate,
                    customEndDate: $customEndDate
                )
            }
            .overlay(alignment: .top) {
                if let toastText {
                    Text(toastText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82), in: Capsule())
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    // MARK: - Summary Card (参照截图样式：顶部可点击日期区间 + 彩色竖条 + 小眼睛隐藏金额)

    private var summaryCard: some View {
        let range = activeDateRange
        let periodPrefix = (dateQueryMode == .cycle) ? "月" : "区间"

        return VStack(alignment: .leading, spacing: 16) {
            // 顶部日期范围行：如 "2026.12.15–2027.1.14 ⌄" + 左右快速翻期
            HStack(spacing: 8) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showDateRangeSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Text("\(dotDateString(range.start))–\(dotDateString(range.end))")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)

                Spacer()

                if dateQueryMode == .cycle {
                    HStack(spacing: 12) {
                        Button {
                            withAnimation(.snappy) { cycleOffset -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                                .background(Color.secondary.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.snappy) { cycleOffset += 1 }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                                .background(Color.secondary.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("自定义查询")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
            }

            // 主支出区域：蓝色竖条 + 标题 + 大字号金额 + 隐藏金额小眼睛
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Capsule()
                        .fill(Color.blue)
                        .frame(width: 3.5, height: 13)
                    Text(isExtraFilteringActive ? "筛选支出" : "\(periodPrefix)支出")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if isExtraFilteringActive {
                        Button("清除筛选") {
                            resetExtraFilters()
                        }
                        .font(.caption.weight(.semibold))
                    } else {
                        Text("共 \(displayedRecords.count) 笔")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .center, spacing: 10) {
                    Text(hideAmounts ? "¥ ****" : CurrencyFormatter.format(cents: totalExpenseCents, alwaysShowDecimals: true))
                        .font(.system(size: 34, weight: .bold, design: .rounded))

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        hideAmounts.toggle()
                    } label: {
                        Image(systemName: hideAmounts ? "eye.slash.fill" : "eye.fill")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 底部收入与结余并排：橙色竖条 + 绿色竖条
            HStack(spacing: 32) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Capsule()
                            .fill(Color.orange)
                            .frame(width: 3.5, height: 12)
                        Text("\(periodPrefix)收入")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(hideAmounts ? "¥ ****" : CurrencyFormatter.format(cents: totalIncomeCents, alwaysShowDecimals: true))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Capsule()
                            .fill(Color.green)
                            .frame(width: 3.5, height: 12)
                        Text("\(periodPrefix)结余")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    let net = totalIncomeCents - totalExpenseCents
                    let prefix = net < 0 ? "-" : ""
                    Text(hideAmounts ? "¥ ****" : "\(prefix)\(CurrencyFormatter.format(cents: abs(net), alwaysShowDecimals: true))")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 10, y: 4)
    }

    private var advancedFilterPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索商户、备注或分类名", text: $searchKeyword)
                if !searchKeyword.isEmpty {
                    Button {
                        searchKeyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: "全部分类", isSelected: filterCategoryId == nil) {
                        filterCategoryId = nil
                    }
                    ForEach(allCategories) { cat in
                        FilterChip(title: cat.name, isSelected: filterCategoryId == cat.id) {
                            filterCategoryId = (filterCategoryId == cat.id) ? nil : cat.id
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Text("金额区间:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("最低", text: $minAmountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                Text("~")
                TextField("最高", text: $maxAmountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 4)
    }

    private func dayHeader(for day: Date, records: [ExpenseRecord]) -> some View {
        let dayExpense = records.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amountCents }
        let dayIncome = records.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amountCents }

        return HStack {
            Text(dayHeaderTitle(for: day))
                .font(.caption.weight(.semibold))
            Spacer()
            if !hideAmounts {
                HStack(spacing: 10) {
                    if dayIncome > 0 {
                        Text("收 \(CurrencyFormatter.format(cents: dayIncome))")
                    }
                    if dayExpense > 0 {
                        Text("支 \(CurrencyFormatter.format(cents: dayExpense))")
                    }
                }
                .font(.system(.caption, design: .rounded))
            }
        }
    }

    private func transactionRow(_ record: ExpenseRecord) -> some View {
        let cat = categoryById[record.categoryId]
        let color = cat?.color ?? .accentColor

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: cat?.iconName ?? "questionmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(record.note.isEmpty ? (cat?.name ?? "未分类") : record.note)
                        .font(.body.weight(.medium))
                        .lineLimit(1)

                    if record.source != .manual {
                        Text(record.source.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }

                Text("\(cat?.name ?? "未分类") · \(timeString(for: record.date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(hideAmounts ? "****" : record.signedFormattedAmount)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(record.type == .income ? Color.green : Color.primary)
        }
        .padding(.vertical, 3)
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 38))
                .foregroundStyle(.secondary.opacity(0.6))
            Text(isExtraFilteringActive ? "没有符合筛选条件的账单" : "该日期区间内还没有记账")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text("点击卡片顶部日期可随时切换任意查询区间")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private var floatingQuickBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)

                TextField("一句话快记：如 午饭麦当劳 28.5", text: $quickSentenceInput)
                    .font(.subheadline)
                    .submitLabel(.send)
                    .onSubmit(submitQuickSentence)

                if !quickSentenceInput.isEmpty {
                    Button(action: submitQuickSentence) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onOpenKeypad()
            } label: {
                Image(systemName: "plus")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Color.accentColor, in: Circle())
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Billing Cycle & Actions

    static func computeBillingCycle(containing referenceDate: Date, startDay: Int, calendar: Calendar) -> (start: Date, end: Date) {
        let clampedDay = min(max(startDay, 1), 28)
        let comps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        let currentDay = comps.day ?? 1

        var startComps = DateComponents()
        startComps.year = comps.year
        startComps.month = comps.month
        startComps.day = clampedDay

        var cycleStart = calendar.date(from: startComps) ?? calendar.startOfDay(for: referenceDate)
        if currentDay < clampedDay {
            cycleStart = calendar.date(byAdding: .month, value: -1, to: cycleStart) ?? cycleStart
        }
        let nextCycleStart = calendar.date(byAdding: .month, value: 1, to: cycleStart) ?? cycleStart
        let cycleEnd = calendar.date(byAdding: .day, value: -1, to: nextCycleStart) ?? cycleStart
        return (calendar.startOfDay(for: cycleStart), calendar.startOfDay(for: cycleEnd))
    }

    private func submitQuickSentence() {
        guard let parsed = SentenceParser.parse(quickSentenceInput, in: modelContext) else {
            showToast("没识别到金额，试试如「咖啡 16.5」")
            return
        }

        let record = ExpenseRecord(
            amountCents: parsed.amountCents,
            type: parsed.type,
            categoryId: parsed.category.id,
            note: parsed.note,
            date: Date(),
            source: .sentence
        )
        modelContext.insert(record)
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        quickSentenceInput = ""
        showToast("已记入 \(parsed.category.name) \(record.signedFormattedAmount)")
    }

    private func deleteRecord(_ record: ExpenseRecord) {
        modelContext.delete(record)
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
    }

    private func resetExtraFilters() {
        searchKeyword = ""
        filterCategoryId = nil
        minAmountText = ""
        maxAmountText = ""
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(duration: 0.3)) {
            toastText = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation(.easeOut(duration: 0.25)) {
                if toastText == text {
                    toastText = nil
                }
            }
        }
    }

    private func dotDateString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.M.d"
        return f.string(from: date)
    }

    private func dayHeaderTitle(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }

    private func timeString(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

// MARK: - 首页自定义日期区间 & 月账期选择弹窗

private struct HomeDateRangeSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var mode: HomeDateQueryMode
    @Binding var billingCycleStartDay: Int
    @Binding var cycleOffset: Int
    @Binding var customStartDate: Date
    @Binding var customEndDate: Date

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("查询模式", selection: $mode) {
                        ForEach(HomeDateQueryMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if mode == .customRange {
                    Section("快捷日期预设") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                presetButton("今天") { applyPresetDays(0) }
                                presetButton("近 7 天") { applyPresetDays(6) }
                                presetButton("近 30 天") { applyPresetDays(29) }
                                presetButton("本月") { applyCurrentCalendarMonth() }
                                presetButton("上月") { applyPreviousCalendarMonth() }
                                presetButton("今年以来") { applyCurrentYear() }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Section("自由选择起止日期") {
                        DatePicker("开始日期", selection: $customStartDate, displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "zh_CN"))

                        DatePicker("结束日期", selection: $customEndDate, in: customStartDate..., displayedComponents: .date)
                            .environment(\.locale, Locale(identifier: "zh_CN"))
                    }
                } else {
                    Section {
                        Stepper("每月账期起始日：\(billingCycleStartDay) 日", value: $billingCycleStartDay, in: 1...28)

                        let preview = HomeView.computeBillingCycle(
                            containing: Date(),
                            startDay: billingCycleStartDay,
                            calendar: .current
                        )
                        HStack {
                            Text("当前账期范围")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(formatDot(preview.start))–\(formatDot(preview.end))")
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        }

                        if cycleOffset != 0 {
                            Button("回到最新当前账期") {
                                cycleOffset = 0
                            }
                        }
                    } header: {
                        Text("固定月度账期设置")
                    } footer: {
                        Text("例如设为 15 日（发薪日），首页会自动按「本月15日–下月14日」统计整月收支；设为 1 日即为标准自然月。")
                    }
                }
            }
            .navigationTitle("选择查询日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.14), in: Capsule())
                .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
    }

    private func applyPresetDays(_ daysBack: Int) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        customEndDate = today
        customStartDate = cal.date(byAdding: .day, value: -daysBack, to: today) ?? today
    }

    private func applyCurrentCalendarMonth() {
        let cal = Calendar.current
        if let interval = cal.dateInterval(of: .month, for: Date()) {
            customStartDate = interval.start
            customEndDate = cal.date(byAdding: .day, value: -1, to: interval.end) ?? Date()
        }
    }

    private func applyPreviousCalendarMonth() {
        let cal = Calendar.current
        if let prevMonth = cal.date(byAdding: .month, value: -1, to: Date()),
           let interval = cal.dateInterval(of: .month, for: prevMonth) {
            customStartDate = interval.start
            customEndDate = cal.date(byAdding: .day, value: -1, to: interval.end) ?? prevMonth
        }
    }

    private func applyCurrentYear() {
        let cal = Calendar.current
        if let interval = cal.dateInterval(of: .year, for: Date()) {
            customStartDate = interval.start
            customEndDate = cal.startOfDay(for: Date())
        }
    }

    private func formatDot(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.M.d"
        return f.string(from: date)
    }
}

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.14),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}
