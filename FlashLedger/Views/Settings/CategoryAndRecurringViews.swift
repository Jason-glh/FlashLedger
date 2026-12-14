import SwiftUI
import UIKit
import SwiftData

// MARK: - 1. 快捷指令配置图文引导页

struct ShortcutsGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                guideStepCard(
                    step: "第一步",
                    title: "在「快捷指令」新建一个 2 步动作",
                    detail: """
                    1. 打开 iPhone 自带的「快捷指令」App，点右上角「+」。
                    2. 搜索并添加系统动作：【截屏】。
                    3. 继续搜索「闪记」，添加动作：【识别支付截图记账】（会自动接收上一步的屏幕截图）。
                    4. 点开该动作展开箭头，如果不希望每次点确认，也可以打开「识别后直接静默入账」开关。
                    """
                )

                guideStepCard(
                    step: "第二步（任选其一）",
                    title: "绑定「轻敲背面」或「操作按钮」",
                    detail: """
                    • 方式 A（所有 iPhone 通用）：
                      进入系统【设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下】，勾选刚才建好的快捷指令。

                    • 方式 B（带操作按钮机型）：
                      进入系统【设置 → 操作按钮】，滑到「快捷指令」，直接选择刚才建好的截屏记账指令。
                    """
                )

                guideStepCard(
                    step: "日常使用姿势",
                    title: "付款成功 → 敲两下手机背面 → 顶部点确认",
                    detail: """
                    在微信、支付宝、美团、京东、拼多多、淘宝或 Apple Pay 付完款停留在结果页时，手指在手机背面轻敲两下：
                    • 全程纯离线 0.2 秒提取主实付金额（自动过滤底部摇红包与满减广告）；
                    • 屏幕顶部直接弹出悬浮卡片，核对无误点【确认入账】，有误点【进 App 微调】，完全不打断聊天或购物！
                    """
                )
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("截屏快记配置教程")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideStepCard(step: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(step)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Color.accentColor, in: Capsule())

            Text(title)
                .font(.headline)

            Text(detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - 2. 一级分类管理页

struct CategoryManageView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    @State private var selectedType: TransactionType = .expense
    @State private var showingAddSheet = false
    @State private var editingCategory: LedgerCategory?

    private var typedCategories: [LedgerCategory] {
        allCategories.filter { $0.type == selectedType }
    }

    var body: some View {
        List {
            Section {
                Picker("收支类型", selection: $selectedType) {
                    ForEach(TransactionType.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            Section("点选可编辑，按住右侧可拖拽调整键盘顺序") {
                ForEach(typedCategories) { category in
                    Button {
                        editingCategory = category
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(category.color.opacity(0.18))
                                    .frame(width: 36, height: 36)
                                Image(systemName: category.iconName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(category.color)
                            }
                            Text(category.name)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .onMove(perform: moveCategories)
                .onDelete(perform: deleteCategories)
            }
        }
        .navigationTitle("一级分类管理")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            CategoryEditorSheet(type: selectedType, existing: nil, nextSortOrder: typedCategories.count)
        }
        .sheet(item: $editingCategory) { cat in
            CategoryEditorSheet(type: cat.type, existing: cat, nextSortOrder: cat.sortOrder)
        }
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        var reordered = typedCategories
        reordered.move(fromOffsets: source, toOffset: destination)
        for (idx, item) in reordered.enumerated() {
            item.sortOrder = idx
        }
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
    }

    private func deleteCategories(at offsets: IndexSet) {
        guard typedCategories.count > 1 else { return }
        for index in offsets {
            modelContext.delete(typedCategories[index])
        }
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
    }
}

private struct CategoryEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let type: TransactionType
    let existing: LedgerCategory?
    let nextSortOrder: Int

    @State private var name: String = ""
    @State private var selectedIcon: String = "tag.fill"
    @State private var selectedHex: String = "#FF6B35"

    private let presetIcons = [
        "fork.knife", "cup.and.saucer.fill", "tram.fill", "car.fill", "bag.fill",
        "basket.fill", "carrot.fill", "gamecontroller.fill", "film.fill", "house.fill",
        "tshirt.fill", "cross.case.fill", "iphone", "gift.fill", "book.fill",
        "pawprint.fill", "airplane", "dumbbell.fill", "banknote.fill", "sparkles",
        "chart.line.uptrend.xyaxis", "envelope.open.fill", "tag.fill", "square.grid.2x2.fill"
    ]

    private let presetColors = [
        "#FF6B35", "#FF3366", "#F72585", "#8338EC", "#4361EE",
        "#3A86FF", "#00B4D8", "#2EC4B6", "#10B981", "#F59E0B",
        "#E63946", "#8D99AE"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("分类名称") {
                    TextField("例如：咖啡奶茶、宠物", text: $name)
                }

                Section("主题颜色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(presetColors, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 34, height: 34)
                                .overlay {
                                    if selectedHex == hex {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture {
                                    selectedHex = hex
                                }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                        ForEach(presetIcons, id: \.self) { icon in
                            ZStack {
                                Circle()
                                    .fill(selectedIcon == icon ? Color(hex: selectedHex) : Color.secondary.opacity(0.14))
                                    .frame(width: 40, height: 40)
                                Image(systemName: icon)
                                    .foregroundStyle(selectedIcon == icon ? .white : .primary)
                            }
                            .onTapGesture {
                                selectedIcon = icon
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(existing == nil ? "新增分类" : "编辑分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    selectedIcon = existing.iconName
                    selectedHex = existing.colorHex
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let existing {
            existing.name = trimmed
            existing.iconName = selectedIcon
            existing.colorHex = selectedHex
        } else {
            let cat = LedgerCategory(
                name: trimmed,
                iconName: selectedIcon,
                colorHex: selectedHex,
                type: type,
                sortOrder: nextSortOrder,
                isDefault: false
            )
            modelContext.insert(cat)
        }
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
        dismiss()
    }
}

// MARK: - 3. 周期性固定账单管理页

struct RecurringManageView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RecurringRule.createdAt, order: .reverse) private var rules: [RecurringRule]
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    @State private var showAddSheet = false

    private var categoryById: [UUID: LedgerCategory] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    var body: some View {
        List {
            if rules.isEmpty {
                Section {
                    Text("暂无周期账单。可添加房租、工资、话费或 Apple Music 会员，到日期打开 App 时自动入账。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
            } else {
                Section("到期自动生成收支流水") {
                    ForEach(rules) { rule in
                        HStack(spacing: 12) {
                            let cat = categoryById[rule.categoryId]
                            ZStack {
                                Circle()
                                    .fill((cat?.color ?? .accentColor).opacity(0.16))
                                    .frame(width: 38, height: 38)
                                Image(systemName: cat?.iconName ?? "repeat")
                                    .foregroundStyle(cat?.color ?? .accentColor)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.title)
                                    .font(.body.weight(.medium))
                                Text("\(rule.scheduleDescription) · \(rule.type.signPrefix)\(CurrencyFormatter.format(cents: rule.amountCents))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { rule.isActive },
                                set: { newVal in
                                    rule.isActive = newVal
                                    try? modelContext.save()
                                    BackupManager.shared.performAutoBackup(in: modelContext)
                                }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onDelete(perform: deleteRules)
                }
            }
        }
        .navigationTitle("周期固定账单")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            RecurringRuleEditorSheet()
        }
    }

    private func deleteRules(at offsets: IndexSet) {
        for idx in offsets {
            modelContext.delete(rules[idx])
        }
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
    }
}

private struct RecurringRuleEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    @State private var title: String = ""
    @State private var amountText: String = ""
    @State private var type: TransactionType = .expense
    @State private var categoryId: UUID?
    @State private var frequency: RecurringFrequency = .monthly
    @State private var dayOfPeriod: Int = 1
    @State private var monthOfYear: Int = 1

    private var filteredCategories: [LedgerCategory] {
        allCategories.filter { $0.type == type }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    Picker("收支类型", selection: $type) {
                        ForEach(TransactionType.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    TextField("名称（如：房租、发工资、iCloud 订阅）", text: $title)
                    TextField("金额（元）", text: $amountText)
                        .keyboardType(.decimalPad)

                    Picker("归属分类", selection: $categoryId) {
                        ForEach(filteredCategories) { cat in
                            Text(cat.name).tag(Optional(cat.id))
                        }
                    }
                }

                Section("重复周期") {
                    Picker("周期频率", selection: $frequency) {
                        ForEach(RecurringFrequency.allCases) { freq in
                            Text(freq.title).tag(freq)
                        }
                    }

                    if frequency == .weekly {
                        Picker("每周几", selection: $dayOfPeriod) {
                            let days = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
                            ForEach(1...7, id: \.self) { idx in
                                Text(days[idx - 1]).tag(idx)
                            }
                        }
                    } else if frequency == .monthly {
                        Stepper("每月 \(dayOfPeriod) 日", value: $dayOfPeriod, in: 1...28)
                    } else {
                        Stepper("每年 \(monthOfYear) 月", value: $monthOfYear, in: 1...12)
                        Stepper("\(dayOfPeriod) 日", value: $dayOfPeriod, in: 1...28)
                    }
                }
            }
            .navigationTitle("新增周期账单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || CurrencyFormatter.parseToCents(amountText) == nil)
                }
            }
            .onAppear {
                categoryId = filteredCategories.first?.id
            }
            .onChange(of: type) { _, _ in
                categoryId = filteredCategories.first?.id
            }
        }
    }

    private func save() {
        guard let cents = CurrencyFormatter.parseToCents(amountText),
              let catId = categoryId ?? filteredCategories.first?.id else { return }

        let rule = RecurringRule(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            amountCents: cents,
            type: type,
            categoryId: catId,
            frequency: frequency,
            dayOfPeriod: dayOfPeriod,
            monthOfYear: monthOfYear,
            lastGeneratedDate: Date()
        )
        modelContext.insert(rule)
        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
        dismiss()
    }
}

// MARK: - 4. 离线自学习商户词库页

struct LearnedRulesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \LearnedRule.hitCount, order: .reverse) private var learnedRules: [LearnedRule]
    @Query(sort: \LedgerCategory.sortOrder) private var categories: [LedgerCategory]

    private var categoryById: [UUID: LedgerCategory] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    var body: some View {
        List {
            if learnedRules.isEmpty {
                Section {
                    Text("当你手动记账或修改过某个商户/备注的分类后，这里会自动记住对应关系，后续离线截屏和一句话快记将优先按你的习惯归类。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
            } else {
                Section("左滑可删除单条记忆规则（共 \(learnedRules.count) 条）") {
                    ForEach(learnedRules) { rule in
                        let cat = categoryById[rule.categoryId]
                        HStack {
                            Text(rule.keyword)
                                .font(.body.weight(.medium))
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                            Text(cat?.name ?? "已删除分类")
                                .font(.subheadline)
                                .foregroundStyle(cat?.color ?? .secondary)
                            Spacer()
                            Text("命中 \(rule.hitCount) 次")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            modelContext.delete(learnedRules[idx])
                        }
                        try? modelContext.save()
                        BackupManager.shared.performAutoBackup(in: modelContext)
                    }
                }
            }
        }
        .navigationTitle("离线自学习词库")
    }
}
