import SwiftUI

@main
struct WallframeApp: App {
    @StateObject private var model = WallframeModel()

    var body: some Scene {
        WindowGroup("Wallframe", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1180, minHeight: 680)
        }
        .defaultSize(width: 1380, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }

        MenuBarExtra("Wallframe", systemImage: "photo.on.rectangle.angled") {
            MenuBarView()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}
