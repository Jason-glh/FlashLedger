import SwiftUI
import SwiftData

@main
struct FlashLedgerApp: App {
    let container = SharedModelContainer.shared

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .modelContainer(container)
        }
    }
}
