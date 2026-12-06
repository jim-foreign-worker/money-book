import SwiftData
import SwiftUI

@main
struct MoneyBookApp: App {
    let container = AppStore.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif

        #if os(macOS)
        Settings {
            NavigationStack { SettingsView() }
                .frame(width: 460, height: 360)
                .modelContainer(container)
        }
        #endif
    }
}
