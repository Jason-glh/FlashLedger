import SwiftUI
import SwiftData
import UIKit

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ExpenseRecord.date, order: .reverse) private var allRecords: [ExpenseRecord]
    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    let onOpenKeypad: () -> Void
    let onEditRecord: (ExpenseRecord) -> Void

    @State private var currentMonthAnchor: Date = Date()
    @State private var quickSentenceInput: String = ""
    @State private var toastText: String?

    // 搜索与高级筛选状态
    @State private var isFilterExpanded: Bool = false
    @State private var searchKeyword: String = ""
    @State private var filterCategoryId: UUID?
    @State private var useDateRangeFilter: Bool = false
    @State private var filterStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var filterEndDate: Date = Date()
    @State private var minAmountText: String = ""
    @State private var maxAmountText: String = ""

    private var categoryById: [UUID: LedgerCategory] {
        Dictionary(uniqueKeysWithValues: allCategories.map { ($0.id, $0) })
    }

    private var isFilteringActive: Bool {
        !searchKeyword.trimmingCharacters(in: .whitespaces).isEmpty
            || filterCategoryId != nil
            || useDateRangeFilter
            || !minAmountText.isEmpty
            || !maxAmountText.isEmpty
    }

    private var displayedRecords: [ExpenseRecord] {
        let cal = Calendar.current
        let minCents = CurrencyFormatter.parseToCents(minAmountText)
        let maxCents = CurrencyFormatter.parseToCents(maxAmountText)
        let trimmedKeyword = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)

        return allRecords.filter { record in
            if useDateRangeFilter {
                let start = cal.startOfDay(for: filterStartDate)
                let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: filterEndDate)) ?? filterEndDate
                guard record.date >= start && record.date < end else { return false }
            } else if !isFilteringActive {
                guard cal.isDate(record.date, equalTo: currentMonthAnchor, toGranularity: .month) else {
                    return false
                }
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
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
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

                    // 留出底部悬浮快记栏空间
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
                    monthSwitcher
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy) {
                            isFilterExpanded.toggle()
                        }
                    } label: {
                        Image(systemName: isFilteringActive ? "line.3.horizontal.decrease.circle.fill" : "magnifyingglass")
                    }
                }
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

    // MARK: - Components

    private var monthSwitcher: some View {
        HStack(spacing: 6) {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
            }

            Text(monthTitle(for: currentMonthAnchor))
                .font(.subheadline.weight(.semibold))

            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isFilteringActive ? "筛选结果总支出" : "本月总支出")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if isFilteringActive {
                    Button("重置筛选") {
                        resetFilters()
                    }
                    .font(.caption.weight(.semibold))
                } else {
                    Text("共 \(displayedRecords.count) 笔")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(CurrencyFormatter.format(cents: totalExpenseCents, alwaysShowDecimals: true))
                .font(.system(size: 34, weight: .bold, design: .rounded))

            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("收入")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(CurrencyFormatter.format(cents: totalIncomeCents, alwaysShowDecimals: true))
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(.green)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("结余")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    let net = totalIncomeCents - totalExpenseCents
                    let prefix = net >= 0 ? "+" : "-"
                    Text("\(prefix)\(CurrencyFormatter.format(cents: abs(net), alwaysShowDecimals: true))")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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

            Toggle("按自定义日期范围筛选", isOn: $useDateRangeFilter)
                .font(.caption)

            if useDateRangeFilter {
                HStack {
                    DatePicker("起", selection: $filterStartDate, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                    DatePicker("止", selection: $filterEndDate, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                }
                .font(.caption)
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

            Text(record.signedFormattedAmount)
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
            Text(isFilteringActive ? "没有符合筛选条件的账单" : "本月还没有记账")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text("试试下方输入「早饭豆浆油条 8.5」或点 + 键盘快记")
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

    // MARK: - Actions & Formatting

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

    private func shiftMonth(by offset: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: offset, to: currentMonthAnchor) {
            currentMonthAnchor = next
        }
    }

    private func resetFilters() {
        searchKeyword = ""
        filterCategoryId = nil
        useDateRangeFilter = false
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

    private func monthTitle(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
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
