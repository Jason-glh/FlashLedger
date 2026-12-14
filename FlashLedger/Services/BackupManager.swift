import Foundation
import Combine
import SwiftData

// MARK: - Codable Backup Snapshot DTOs

struct FullLedgerBackupSnapshot: Codable {
    var version: Int = 1
    var exportedAt: Date
    var categories: [CategoryDTO]
    var records: [RecordDTO]
    var recurringRules: [RecurringRuleDTO]
    var learnedRules: [LearnedRuleDTO]

    struct CategoryDTO: Codable {
        var id: UUID
        var name: String
        var iconName: String
        var colorHex: String
        var typeRaw: String
        var sortOrder: Int
        var isDefault: Bool
    }

    struct RecordDTO: Codable {
        var id: UUID
        var amountCents: Int64
        var typeRaw: String
        var categoryId: UUID
        var note: String
        var date: Date
        var sourceRaw: String
        var createdAt: Date
    }

    struct RecurringRuleDTO: Codable {
        var id: UUID
        var title: String
        var amountCents: Int64
        var typeRaw: String
        var categoryId: UUID
        var frequencyRaw: String
        var dayOfPeriod: Int
        var monthOfYear: Int
        var lastGeneratedDate: Date?
        var isActive: Bool
        var createdAt: Date
    }

    struct LearnedRuleDTO: Codable {
        var id: UUID
        var keyword: String
        var categoryId: UUID
        var typeRaw: String
        var hitCount: Int
        var updatedAt: Date
    }
}

enum BackupError: LocalizedError {
    case noFolderBound
    case permissionDenied
    case backupFileNotFound

    var errorDescription: String? {
        switch self {
        case .noFolderBound:
            return "尚未绑定外部备份文件夹。"
        case .permissionDenied:
            return "无法访问备份文件夹，请重新授权选定目录。"
        case .backupFileNotFound:
            return "在所选文件夹中未找到 flashledger_backup.json 备份文件。"
        }
    }
}

// MARK: - BackupManager

@MainActor
final class BackupManager: ObservableObject {
    static let shared = BackupManager()

    @Published private(set) var boundFolderName: String?
    @Published private(set) var lastBackupDate: Date?
    @Published var lastErrorMessage: String?

    private let bookmarkKey = "flashledger.backupFolderBookmark"
    private let lastBackupTimeKey = "flashledger.lastBackupDate"
    private let jsonFileName = "flashledger_backup.json"
    private let csvFileName = "flashledger_transactions.csv"

    private init() {
        if let ts = UserDefaults.standard.object(forKey: lastBackupTimeKey) as? Date {
            self.lastBackupDate = ts
        }
        refreshFolderDisplayName()
    }

    var isFolderBound: Bool {
        boundFolderName != nil
    }

    func bindBackupFolder(_ folderURL: URL, in context: ModelContext) throws {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { folderURL.stopAccessingSecurityScopedResource() }
        }

        let bookmarkData = try folderURL.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
        boundFolderName = folderURL.lastPathComponent
        lastErrorMessage = nil

        try writeBackupFiles(to: folderURL, in: context, alreadyAccessingScope: true)
    }

    func unbindFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        boundFolderName = nil
    }

    /// 每次新增/编辑/删除账单或分类后静默调用
    func performAutoBackup(in context: ModelContext) {
        guard let folderURL = resolveBoundFolderURL() else { return }
        do {
            try writeBackupFiles(to: folderURL, in: context, alreadyAccessingScope: false)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    /// 从绑定的文件夹一键无损恢复（重装 App 后选回原目录即可恢复所有账单、自定义分类与自学习词库）
    func restoreFromBoundFolder(in context: ModelContext) throws -> (recordsRestored: Int, rulesRestored: Int) {
        guard let folderURL = resolveBoundFolderURL() else {
            throw BackupError.noFolderBound
        }
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { folderURL.stopAccessingSecurityScopedResource() }
        }

        let jsonURL = folderURL.appendingPathComponent(jsonFileName)
        guard FileManager.default.fileExists(atPath: jsonURL.path) else {
            throw BackupError.backupFileNotFound
        }
        let data = try Data(contentsOf: jsonURL)
        return try importSnapshotData(data, in: context)
    }

    func restoreFromSelectedJSONFile(_ fileURL: URL, in context: ModelContext) throws -> (recordsRestored: Int, rulesRestored: Int) {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { fileURL.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: fileURL)
        return try importSnapshotData(data, in: context)
    }

    // MARK: - Internal Helpers

    private func refreshFolderDisplayName() {
        if let url = resolveBoundFolderURL() {
            boundFolderName = url.lastPathComponent
        } else {
            boundFolderName = nil
        }
    }

    private func resolveBoundFolderURL() -> URL? {
        guard let bookmarkData = UserDefaults.standard.data(forKey: bookmarkKey) else {
            return nil
        }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        if isStale {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let refreshed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
            }
        }
        return url
    }

    private func writeBackupFiles(
        to folderURL: URL,
        in context: ModelContext,
        alreadyAccessingScope: Bool
    ) throws {
        let accessed = alreadyAccessingScope ? false : folderURL.startAccessingSecurityScopedResource()
        defer {
            if !alreadyAccessingScope && accessed {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        let categories = (try? context.fetch(FetchDescriptor<LedgerCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let records = (try? context.fetch(FetchDescriptor<ExpenseRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let recurring = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let learned = (try? context.fetch(FetchDescriptor<LearnedRule>())) ?? []

        let snapshot = FullLedgerBackupSnapshot(
            exportedAt: Date(),
            categories: categories.map {
                .init(
                    id: $0.id,
                    name: $0.name,
                    iconName: $0.iconName,
                    colorHex: $0.colorHex,
                    typeRaw: $0.typeRaw,
                    sortOrder: $0.sortOrder,
                    isDefault: $0.isDefault
                )
            },
            records: records.map {
                .init(
                    id: $0.id,
                    amountCents: $0.amountCents,
                    typeRaw: $0.typeRaw,
                    categoryId: $0.categoryId,
                    note: $0.note,
                    date: $0.date,
                    sourceRaw: $0.sourceRaw,
                    createdAt: $0.createdAt
                )
            },
            recurringRules: recurring.map {
                .init(
                    id: $0.id,
                    title: $0.title,
                    amountCents: $0.amountCents,
                    typeRaw: $0.typeRaw,
                    categoryId: $0.categoryId,
                    frequencyRaw: $0.frequencyRaw,
                    dayOfPeriod: $0.dayOfPeriod,
                    monthOfYear: $0.monthOfYear,
                    lastGeneratedDate: $0.lastGeneratedDate,
                    isActive: $0.isActive,
                    createdAt: $0.createdAt
                )
            },
            learnedRules: learned.map {
                .init(
                    id: $0.id,
                    keyword: $0.keyword,
                    categoryId: $0.categoryId,
                    typeRaw: $0.typeRaw,
                    hitCount: $0.hitCount,
                    updatedAt: $0.updatedAt
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(snapshot)

        let csvData = buildCSVData(records: records, categories: categories)

        let jsonURL = folderURL.appendingPathComponent(jsonFileName)
        let csvURL = folderURL.appendingPathComponent(csvFileName)

        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()

        coordinator.coordinate(writingItemAt: jsonURL, options: .forReplacing, error: &coordinatorError) { targetURL in
            do {
                try jsonData.write(to: targetURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let err = coordinatorError ?? writeError {
            throw err
        }

        coordinator.coordinate(writingItemAt: csvURL, options: .forReplacing, error: &coordinatorError) { targetURL in
            do {
                try csvData.write(to: targetURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let err = coordinatorError ?? writeError {
            throw err
        }

        let now = Date()
        lastBackupDate = now
        UserDefaults.standard.set(now, forKey: lastBackupTimeKey)
    }

    private func buildCSVData(records: [ExpenseRecord], categories: [LedgerCategory]) -> Data {
        let catMap = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"

        // 添加 UTF-8 BOM 头，保证 Windows Excel 与 macOS Numbers 打开中文不乱码
        var lines: [String] = ["\u{FEFF}日期时间,收支类型,分类,金额(元),备注,来源"]
        for rec in records {
            let dateStr = df.string(from: rec.date)
            let typeStr = rec.type.title
            let catStr = escapeCSV(catMap[rec.categoryId] ?? "未分类")
            let amountStr = String(format: "%.2f", rec.amountDouble)
            let noteStr = escapeCSV(rec.note)
            let sourceStr = rec.source.title
            lines.append("\(dateStr),\(typeStr),\(catStr),\(amountStr),\(noteStr),\(sourceStr)")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return value
    }

    private func importSnapshotData(_ data: Data, in context: ModelContext) throws -> (recordsRestored: Int, rulesRestored: Int) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(FullLedgerBackupSnapshot.self, from: data)

        let existingCategories = (try? context.fetch(FetchDescriptor<LedgerCategory>())) ?? []
        var catById = Dictionary(uniqueKeysWithValues: existingCategories.map { ($0.id, $0) })
        var catIdRemap: [UUID: UUID] = [:]

        for dto in snapshot.categories {
            if catById[dto.id] != nil {
                catIdRemap[dto.id] = dto.id
            } else if let sameName = existingCategories.first(where: { $0.name == dto.name && $0.typeRaw == dto.typeRaw }) {
                // 合并同名默认分类，确保历史流水关联到现有同名分类
                catIdRemap[dto.id] = sameName.id
            } else {
                let newCat = LedgerCategory(
                    id: dto.id,
                    name: dto.name,
                    iconName: dto.iconName,
                    colorHex: dto.colorHex,
                    type: TransactionType(rawValue: dto.typeRaw) ?? .expense,
                    sortOrder: dto.sortOrder,
                    isDefault: dto.isDefault
                )
                context.insert(newCat)
                catById[dto.id] = newCat
                catIdRemap[dto.id] = dto.id
            }
        }

        let existingRecords = (try? context.fetch(FetchDescriptor<ExpenseRecord>())) ?? []
        let existingRecordIds = Set(existingRecords.map(\.id))
        var addedRecords = 0

        for dto in snapshot.records where !existingRecordIds.contains(dto.id) {
            let mappedCatId = catIdRemap[dto.categoryId] ?? dto.categoryId
            let rec = ExpenseRecord(
                id: dto.id,
                amountCents: dto.amountCents,
                type: TransactionType(rawValue: dto.typeRaw) ?? .expense,
                categoryId: mappedCatId,
                note: dto.note,
                date: dto.date,
                source: RecordSource(rawValue: dto.sourceRaw) ?? .manual,
                createdAt: dto.createdAt
            )
            context.insert(rec)
            addedRecords += 1
        }

        let existingRecurring = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let existingRecurringIds = Set(existingRecurring.map(\.id))
        for dto in snapshot.recurringRules where !existingRecurringIds.contains(dto.id) {
            let mappedCatId = catIdRemap[dto.categoryId] ?? dto.categoryId
            let rule = RecurringRule(
                id: dto.id,
                title: dto.title,
                amountCents: dto.amountCents,
                type: TransactionType(rawValue: dto.typeRaw) ?? .expense,
                categoryId: mappedCatId,
                frequency: RecurringFrequency(rawValue: dto.frequencyRaw) ?? .monthly,
                dayOfPeriod: dto.dayOfPeriod,
                monthOfYear: dto.monthOfYear,
                lastGeneratedDate: dto.lastGeneratedDate,
                isActive: dto.isActive,
                createdAt: dto.createdAt
            )
            context.insert(rule)
        }

        let existingLearned = (try? context.fetch(FetchDescriptor<LearnedRule>())) ?? []
        var addedLearned = 0
        for dto in snapshot.learnedRules {
            let mappedCatId = catIdRemap[dto.categoryId] ?? dto.categoryId
            if let found = existingLearned.first(where: { $0.keyword == dto.keyword && $0.typeRaw == dto.typeRaw }) {
                if dto.updatedAt > found.updatedAt {
                    found.categoryId = mappedCatId
                    found.hitCount = max(found.hitCount, dto.hitCount)
                    found.updatedAt = dto.updatedAt
                }
            } else {
                let learned = LearnedRule(
                    id: dto.id,
                    keyword: dto.keyword,
                    categoryId: mappedCatId,
                    type: TransactionType(rawValue: dto.typeRaw) ?? .expense,
                    hitCount: dto.hitCount,
                    updatedAt: dto.updatedAt
                )
                context.insert(learned)
                addedLearned += 1
            }
        }

        try context.save()
        return (addedRecords, addedLearned)
    }
}
