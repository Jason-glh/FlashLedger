import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct QuickEntrySheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \LedgerCategory.sortOrder) private var allCategories: [LedgerCategory]

    let mode: QuickEntryMode

    @State private var selectedType: TransactionType = .expense
    @State private var expressionText: String = ""
    @State private var selectedCategoryId: UUID?
    @State private var note: String = ""
    @State private var date: Date = Date()
    @State private var source: RecordSource = .manual

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isRecognizingPhoto = false
    @State private var alertMessage: String?

    private let keypadColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
    private let categoryColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    private var filteredCategories: [LedgerCategory] {
        allCategories.filter { $0.type == selectedType }
    }

    private var evaluatedCents: Int64 {
        evaluateExpressionToCents(expressionText)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 1. 金额显示卡片 + 照片截图识别按钮
                amountHeaderSection

                // 2. 一级扁平分类网格（点一下即选中）
                ScrollView {
                    LazyVGrid(columns: categoryColumns, spacing: 14) {
                        ForEach(filteredCategories) { category in
                            categoryCell(category)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                Divider()

                // 3. 备注与日期快捷栏
                noteAndDateBar

                // 4. 3秒大字号圆润数字键盘（支持 + / - 算式）
                numericKeypad
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Picker("收支类型", selection: $selectedType) {
                        ForEach(TransactionType.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        if isRecognizingPhoto {
                            ProgressView()
                        } else {
                            Image(systemName: "doc.text.viewfinder")
                        }
                    }
                    .help("从相册选择支付截图离线识别")
                }
            }
            .onAppear(perform: populateInitialState)
            .onChange(of: selectedType) { _, _ in
                if let currentId = selectedCategoryId,
                   filteredCategories.contains(where: { $0.id == currentId }) {
                    return
                }
                selectedCategoryId = filteredCategories.first?.id
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                recognizeSelectedScreenshot(newItem)
            }
            .alert("提示", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Subviews

    private var amountHeaderSection: some View {
        HStack(alignment: .firstTextBaseline) {
            if let currentCat = filteredCategories.first(where: { $0.id == selectedCategoryId }) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(currentCat.color.opacity(0.18))
                            .frame(width: 34, height: 34)
                        Image(systemName: currentCat.iconName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(currentCat.color)
                    }
                    Text(currentCat.name)
                        .font(.subheadline.weight(.semibold))
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("¥")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text(expressionText.isEmpty ? "0" : expressionText)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(selectedType == .income ? Color.green : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }

                if containsOperator(expressionText) {
                    Text("= \(CurrencyFormatter.format(cents: evaluatedCents, alwaysShowDecimals: true))")
                        .font(.system(.caption, design: .rounded).weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func categoryCell(_ category: LedgerCategory) -> some View {
        let isSelected = (category.id == selectedCategoryId)
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedCategoryId = category.id
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(isSelected ? category.color : category.color.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: category.iconName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : category.color)
                }
                Text(category.name)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var noteAndDateBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil.line")
                .foregroundStyle(.secondary)
            TextField("添加商户或备注（自动学习分类）", text: $note)
                .font(.subheadline)
                .submitLabel(.done)

            DatePicker("", selection: $date, displayedComponents: [.date])
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var numericKeypad: some View {
        let keys: [String] = [
            "7", "8", "9", "⌫",
            "4", "5", "6", "+",
            "1", "2", "3", "-",
            ".", "0", "清空", "完成"
        ]

        return LazyVGrid(columns: keypadColumns, spacing: 10) {
            ForEach(keys, id: \.self) { key in
                keypadButton(for: key)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
    }

    @ViewBuilder
    private func keypadButton(for key: String) -> some View {
        if key == "完成" {
            let showEquals = containsOperator(expressionText) && !endsWithOperator(expressionText)
            Button {
                if showEquals {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    let cents = evaluatedCents
                    expressionText = CurrencyFormatter.formatNumber(cents: cents)
                        .replacingOccurrences(of: ",", with: "")
                } else {
                    saveRecord()
                }
            } label: {
                Text(showEquals ? "=" : "保存")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        evaluatedCents > 0 ? Color.accentColor : Color.gray.opacity(0.45),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            }
            .disabled(!showEquals && evaluatedCents <= 0)
        } else {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                handleKeyPress(key)
            } label: {
                Group {
                    if key == "⌫" {
                        Image(systemName: "delete.left")
                            .font(.title3.weight(.medium))
                    } else if key == "清空" {
                        Text("清空")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(key)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    Color(.tertiarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - State & Actions

    private func populateInitialState() {
        switch mode {
        case .createNew:
            selectedType = .expense
            selectedCategoryId = filteredCategories.first?.id

        case .editRecord(let record):
            selectedType = record.type
            expressionText = CurrencyFormatter.formatNumber(cents: record.amountCents)
                .replacingOccurrences(of: ",", with: "")
            selectedCategoryId = record.categoryId
            note = record.note
            date = record.date
            source = record.source

        case .editPendingDraft(let draft):
            selectedType = draft.type
            expressionText = CurrencyFormatter.formatNumber(cents: draft.amountCents)
                .replacingOccurrences(of: ",", with: "")
            selectedCategoryId = draft.categoryId
            note = draft.note
            date = draft.date
            source = draft.source
        }
    }

    private func handleKeyPress(_ key: String) {
        switch key {
        case "清空":
            expressionText = ""
        case "⌫":
            if !expressionText.isEmpty {
                expressionText.removeLast()
            }
        case "+", "-":
            guard !expressionText.isEmpty else { return }
            if endsWithOperator(expressionText) {
                expressionText.removeLast()
            }
            expressionText.append(key)
        case ".":
            let lastSegment = currentNumberSegment(in: expressionText)
            if lastSegment.contains(".") { return }
            if lastSegment.isEmpty {
                expressionText.append("0.")
            } else {
                expressionText.append(".")
            }
        default:
            // 数字 0-9：限制每个数字最多两位小数、总长合理
            let lastSegment = currentNumberSegment(in: expressionText)
            if let dotIndex = lastSegment.firstIndex(of: ".") {
                let decimals = lastSegment[lastSegment.index(after: dotIndex)...]
                if decimals.count >= 2 { return }
            } else if lastSegment == "0" {
                expressionText.removeLast()
            } else if lastSegment.count >= 8 {
                return
            }
            expressionText.append(key)
        }
    }

    private func saveRecord() {
        let cents = evaluatedCents
        guard cents > 0 else { return }
        guard let category = filteredCategories.first(where: { $0.id == selectedCategoryId }) ?? filteredCategories.first else {
            return
        }

        switch mode {
        case .createNew:
            let record = ExpenseRecord(
                amountCents: cents,
                type: selectedType,
                categoryId: category.id,
                note: note,
                date: date,
                source: source
            )
            modelContext.insert(record)

        case .editRecord(let existing):
            existing.amountCents = cents
            existing.type = selectedType
            existing.categoryId = category.id
            existing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.date = date

        case .editPendingDraft(let draft):
            let record = ExpenseRecord(
                id: draft.id,
                amountCents: cents,
                type: selectedType,
                categoryId: category.id,
                note: note,
                date: date,
                source: draft.source
            )
            modelContext.insert(record)
            PendingDraftBill.clear()
        }

        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            CategoryMatcher.learn(note: note, category: category, in: modelContext)
        }

        try? modelContext.save()
        BackupManager.shared.performAutoBackup(in: modelContext)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    private func recognizeSelectedScreenshot(_ item: PhotosPickerItem) {
        isRecognizingPhoto = true
        Task {
            defer {
                Task { @MainActor in
                    isRecognizingPhoto = false
                    selectedPhotoItem = nil
                }
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    return
                }
                let parsed = try await OfflineOCRParser.recognizeAndParse(imageData: data)
                await MainActor.run {
                    selectedType = parsed.type
                    expressionText = CurrencyFormatter.formatNumber(cents: parsed.amountCents)
                        .replacingOccurrences(of: ",", with: "")
                    note = parsed.merchantOrNote.isEmpty ? "\(parsed.platformName)消费" : parsed.merchantOrNote
                    let matchedCat = CategoryMatcher.matchCategory(
                        for: note,
                        type: parsed.type,
                        in: modelContext
                    )
                    selectedCategoryId = matchedCat.id
                    source = .screenshot
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                await MainActor.run {
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Expression Helpers

    private func containsOperator(_ text: String) -> Bool {
        text.dropFirst().contains("+") || text.dropFirst().contains("-")
    }

    private func endsWithOperator(_ text: String) -> Bool {
        text.hasSuffix("+") || text.hasSuffix("-")
    }

    private func currentNumberSegment(in text: String) -> String {
        if let idx = text.lastIndex(where: { $0 == "+" || $0 == "-" }) {
            return String(text[text.index(after: idx)...])
        }
        return text
    }

    private func evaluateExpressionToCents(_ expr: String) -> Int64 {
        let cleaned = expr.trimmingCharacters(in: CharacterSet(charactersIn: "+-. "))
        guard !cleaned.isEmpty else { return 0 }

        var total: Decimal = 0
        var currentSign: Decimal = 1
        var buffer = ""

        for ch in cleaned {
            if ch == "+" || ch == "-" {
                if let val = Decimal(string: buffer) {
                    total += currentSign * val
                }
                buffer = ""
                currentSign = (ch == "+") ? 1 : -1
            } else {
                buffer.append(ch)
            }
        }
        if let val = Decimal(string: buffer) {
            total += currentSign * val
        }

        guard total > 0 else { return 0 }
        var source = total * Decimal(100)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}
