import SwiftUI
import SwiftData

enum QuickEntryMode: Identifiable {
    case createNew
    case editRecord(ExpenseRecord)
    case editPendingDraft(PendingDraftBill)

    var id: String {
        switch self {
        case .createNew:
            return "createNew"
        case .editRecord(let rec):
            return "edit-\(rec.id.uuidString)"
        case .editPendingDraft(let draft):
            return "draft-\(draft.id.uuidString)"
        }
    }
}

struct MainTabView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("flashledger.autoShowKeypadOnLaunch") private var autoShowKeypadOnLaunch = false
    @State private var selectedTab: Int = 0
    @State private var activeEntryMode: QuickEntryMode?
    @State private var hasCheckedColdLaunch = false

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(onOpenKeypad: {
                activeEntryMode = .createNew
            }, onEditRecord: { record in
                activeEntryMode = .editRecord(record)
            })
            .tabItem {
                Label("流水", systemImage: "list.bullet.rectangle.portrait.fill")
            }
            .tag(0)

            StatsView()
                .tabItem {
                    Label("统计", systemImage: "chart.pie.fill")
                }
                .tag(1)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape.fill")
                }
                .tag(2)
        }
        .sheet(item: $activeEntryMode) { mode in
            QuickEntrySheet(mode: mode)
        }
        .onAppear {
            SharedModelContainer.ensureDefaultCategories(in: modelContext)
            RecurringManager.processDueRules(in: modelContext)

            if !hasCheckedColdLaunch {
                hasCheckedColdLaunch = true
                if autoShowKeypadOnLaunch {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if activeEntryMode == nil {
                            activeEntryMode = .createNew
                        }
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                RecurringManager.processDueRules(in: modelContext)
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "flashledger" else { return }
        if url.host == "open-draft", let draft = PendingDraftBill.load() {
            selectedTab = 0
            activeEntryMode = .editPendingDraft(draft)
        } else if url.host == "quick-add" {
            selectedTab = 0
            activeEntryMode = .createNew
        }
    }
}
