import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: WallframeModel

    var body: some View {
        Form {
            Toggle(
                "Launch Wallframe at login",
                isOn: Binding(
                    get: { model.launchAtLoginEnabled },
                    set: { model.setLaunchAtLogin($0) }
                )
            )
            Text("Wallframe changes wallpapers only when you explicitly press Apply. It never rotates or shuffles images.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .padding()
        .frame(width: 460, height: 180)
    }
}

