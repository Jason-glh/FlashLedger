import SwiftUI
import UIKit
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var backupManager = BackupManager.shared

    @AppStorage("flashledger.autoShowKeypadOnLaunch") private var autoShowKeypadOnLaunch = false

    @State private var showFolderPicker = false
    @State private var showJSONFilePicker = false
    @State private var alertTitle = ""
    @State private var alertMessage = ""
    @State private var showAlert = false

    var body: some View {
        NavigationStack {
            List {
                // 1. 快捷指令无感截屏配置引导
                Section {
                    NavigationLink {
                        ShortcutsGuideView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bolt.badge.automatic.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("1 分钟配好「截屏无感快记」")
                                    .font(.subheadline.weight(.semibold))
                                Text("绑定轻敲背面或操作按钮，付款完即刻弹窗确认")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }

                // 2. 沙盒外自动防丢备份（解决免费自签 7 天重装隐患）
                Section {
                    HStack {
                        Label("当前备份目录", systemImage: "folder.fill.badge.gearshape")
                        Spacer()
                        Text(backupManager.boundFolderName ?? "未绑定")
                            .foregroundStyle(backupManager.isFolderBound ? .primary : .secondary)
                    }

                    if let lastDate = backupManager.lastBackupDate {
                        HStack {
                            Label("最近自动备份", systemImage: "checkmark.icloud.fill")
                            Spacer()
                            Text(formatDateTime(lastDate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        showFolderPicker = true
                    } label: {
                        Label(
                            backupManager.isFolderBound ? "更换外部备份文件夹" : "绑定「文件 / iCloud 云盘」备份文件夹",
                            systemImage: "folder.badge.plus"
                        )
                    }

                    if backupManager.isFolderBound {
                        Button {
                            backupManager.performAutoBackup(in: modelContext)
                            if let err = backupManager.lastErrorMessage {
                                presentAlert(title: "备份失败", message: err)
                            } else {
                                presentAlert(title: "备份成功", message: "已将完整 JSON 快照与 Excel CSV 明细写入备份目录。")
                            }
                        } label: {
                            Label("立即执行一次备份", systemImage: "arrow.clockwise")
                        }

                        Button {
                            do {
                                let res = try backupManager.restoreFromBoundFolder(in: modelContext)
                                presentAlert(
                                    title: "恢复完成",
                                    message: "新增恢复 \(res.recordsRestored) 笔历史账单、\(res.rulesRestored) 条自学习词库规则。"
                                )
                            } catch {
                                presentAlert(title: "恢复失败", message: error.localizedDescription)
                            }
                        } label: {
                            Label("从绑定目录一键恢复数据", systemImage: "arrow.down.doc.fill")
                        }
                    }

                    Button {
                        showJSONFilePicker = true
                    } label: {
                        Label("手动选择 backup.json 文件恢复", systemImage: "doc.badge.arrow.up")
                    }
                } header: {
                    Text("沙盒外自动静默备份（防自签重装丢失）")
                } footer: {
                    Text("首次在系统「文件 → iCloud 云盘」新建并选中一个文件夹后，每次记账都会自动同步写入 flashledger_backup.json 与 CSV 表格，无需付费开发者权限，卸载重装也能秒恢复。")
                }

                // 3. 记账体验与账本配置
                Section("记账与分类管理") {
                    Toggle(isOn: $autoShowKeypadOnLaunch) {
                        Label("启动 App 自动弹出记账键盘", systemImage: "keyboard.fill")
                    }

                    NavigationLink {
                        CategoryManageView()
                    } label: {
                        Label("一级收支分类管理", systemImage: "square.grid.2x2.fill")
                    }

                    NavigationLink {
                        RecurringManageView()
                    } label: {
                        Label("周期性固定账单（房租/工资/订阅）", systemImage: "repeat.circle.fill")
                    }

                    NavigationLink {
                        LearnedRulesView()
                    } label: {
                        Label("离线自学习商户词库", systemImage: "brain.head.profile")
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showFolderPicker) {
                SystemDocumentPicker(contentTypes: [.folder]) { url in
                    do {
                        try backupManager.bindBackupFolder(url, in: modelContext)
                        presentAlert(title: "绑定成功", message: "已绑定「\(url.lastPathComponent)」并完成首次全量备份。")
                    } catch {
                        presentAlert(title: "绑定失败", message: error.localizedDescription)
                    }
                }
            }
            .sheet(isPresented: $showJSONFilePicker) {
                SystemDocumentPicker(contentTypes: [.json]) { url in
                    do {
                        let res = try backupManager.restoreFromSelectedJSONFile(url, in: modelContext)
                        presentAlert(
                            title: "导入恢复成功",
                            message: "共恢复 \(res.recordsRestored) 笔账单及 \(res.rulesRestored) 条自学习词库。"
                        )
                    } catch {
                        presentAlert(title: "导入失败", message: error.localizedDescription)
                    }
                }
            }
            .alert(alertTitle, isPresented: $showAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }

    private func presentAlert(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

    private func formatDateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f.string(from: date)
    }
}

struct SystemDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void

        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let first = urls.first else { return }
            onPick(first)
        }
    }
}
