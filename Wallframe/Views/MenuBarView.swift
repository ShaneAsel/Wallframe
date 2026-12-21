import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var model: WallframeModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Wallframe", systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                Spacer()
                if model.isApplying { ProgressView().controlSize(.small) }
            }

            if model.displays.count > 1 {
                Picker("Display", selection: Binding(
                    get: { model.activeDisplayID ?? "" },
                    set: { model.activeDisplayID = $0 }
                )) {
                    ForEach(model.displays) { display in Text(display.name).tag(display.id) }
                }
            }

            if model.state.recents.isEmpty {
                Text("Applied wallpapers will appear here for quick access.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Recent Compositions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(Array(model.state.recents.prefix(8).enumerated()), id: \.offset) { _, recent in
                            if let item = item(for: recent) {
                                MenuThumbnail(item: item)
                                    .onTapGesture { model.applyRecent(recent) }
                                    .help("Apply \(item.name)")
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            Divider()
            HStack {
                Button("Open Wallframe") {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "main")
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding()
        .frame(width: 330)
    }

    private func item(for recent: RecentWallpaper) -> WallpaperItem? {
        model.itemsByLibrary.values.lazy.flatMap { $0 }.first { $0.id == recent.imageID }
    }
}

private struct MenuThumbnail: View {
    let item: WallpaperItem
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(.quaternary)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .task(id: item.url) {
            if let cached = ThumbnailCache.shared.image(for: item.url) {
                image = cached
                return
            }
            if let loaded = await ThumbnailService.thumbnail(for: item.url) {
                image = loaded
            }
        }
    }
}

