import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: WallframeModel
    @State private var searchText = ""

    var body: some View {
        NavigationSplitView {
            librarySidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 290)
        } content: {
            imageGallery
                .navigationSplitViewColumnWidth(min: 360, ideal: 460, max: 640)
        } detail: {
            CropEditorView()
        }
        .toolbar { toolbar }
        .alert(item: $model.presentedError) { error in
            Alert(title: Text("Wallframe"), message: Text(error.message), dismissButton: .default(Text("OK")))
        }
    }

    private var librarySidebar: some View {
        List(selection: Binding(
            get: { model.activeLibraryID },
            set: { if let id = $0 { model.selectLibrary(id) } }
        )) {
            Section("Screens") {
                ForEach(model.displays) { display in
                    Button {
                        model.activeDisplayID = display.id
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "display")
                                .foregroundStyle(model.activeDisplayID == display.id ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(display.name)
                                    .lineLimit(1)
                                Text("\(display.pixelWidth) × \(display.pixelHeight)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.activeDisplayID == display.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Folders & Collections") {
                ForEach(model.libraries) { library in
                    Label(
                        library.name,
                        systemImage: library.kind == .folder ? "folder" : "photo.stack"
                    )
                    .tag(library.id)
                    .contextMenu {
                        if library.kind == .folder {
                            Toggle(
                                "Include Subfolders",
                                isOn: Binding(
                                    get: { library.includeSubfolders },
                                    set: { model.setIncludeSubfolders($0, libraryID: library.id) }
                                )
                            )
                            Button("Rescan") { model.refreshLibrary(library.id) }
                            Divider()
                        }
                        Button("Remove Library", role: .destructive) { model.removeLibrary(library.id) }
                    }
                }
            }
        }
        .overlay {
            if model.libraries.isEmpty {
                ContentUnavailableView(
                    "Add Your Pictures",
                    systemImage: "photo.badge.plus",
                    description: Text("Add a folder or choose individual image files.")
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("Add Folder…", systemImage: "folder.badge.plus") { chooseFolder() }
                    Button("Add Images…", systemImage: "photo.badge.plus") { chooseImages() }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                Spacer()
            }
            .padding(10)
            .background(.bar)
        }
    }

    private var imageGallery: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search images", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.bar)

            ScrollView {
                LazyVGrid(columns: Self.gridColumns, spacing: 12) {
                    ForEach(filteredItems) { item in
                        ImageBrowserCell(item: item, isSelected: model.selectedItem?.id == item.id)
                            .onTapGesture { model.selectImage(item.id) }
                    }
                }
                .padding(12)
            }

            HStack {
                Text("\(filteredItems.count) \(filteredItems.count == 1 ? "image" : "images")")
                Spacer()
                if let library = model.libraries.first(where: { $0.id == model.activeLibraryID }) {
                    Label(library.name, systemImage: library.kind == .folder ? "externaldrive" : "photo.stack")
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.bar)
        }
        .overlay {
            if model.activeLibraryID != nil && model.activeItems.isEmpty {
                ContentUnavailableView(
                    "No Images Found",
                    systemImage: "photo",
                    description: Text("This library does not contain any supported image files.")
                )
            }
        }
        .navigationTitle("Images")
    }

    private static let gridColumns = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: 4
    )

    private var filteredItems: [WallpaperItem] {
        guard !searchText.isEmpty else { return model.activeItems }
        return model.activeItems.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Display", selection: Binding(
                get: { model.activeDisplayID ?? "" },
                set: { model.activeDisplayID = $0 }
            )) {
                ForEach(model.displays) { display in
                    Text(display.name).tag(display.id)
                }
            }
            .frame(maxWidth: 260)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                if let id = model.activeLibraryID { model.refreshLibrary(id) }
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            .disabled(model.activeLibraryID == nil)

            Button("Apply", systemImage: "checkmark.circle.fill") { model.applyActive() }
                .disabled(model.selectedItem == nil || model.isApplying)
                .keyboardShortcut(.return, modifiers: .command)

            Menu {
                Button("Apply to All Displays") { model.applyToAllDisplays() }
                    .disabled(model.selectedItem == nil || model.displays.count < 2)
            } label: {
                Label("Apply Options", systemImage: "chevron.down.circle")
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add an Image Folder"
        panel.prompt = "Add Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            model.addFolder(url)
        }
    }

    private func chooseImages() {
        let panel = NSOpenPanel()
        panel.title = "Add Images"
        panel.prompt = "Add Images"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK {
            model.addFiles(panel.urls)
        }
    }
}

private struct ImageBrowserCell: View {
    let item: WallpaperItem
    let isSelected: Bool
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 5) {
            // Color.clear drives the layout so the filled image, which overflows the
            // cell by design, cannot stretch it into a ragged row.
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .background(.quaternary)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                }

            Text(item.name)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(isSelected ? Color.accentColor : .primary)
        }
        .contentShape(Rectangle())
        .help(item.name)
        .task(id: item.url) {
            if let cached = ThumbnailCache.shared.image(for: item.url) {
                image = cached
                return
            }
            // Leaving the row cancels this task, which cancels the decode behind the
            // stream, so scrolling past a row stops paying for it.
            if let loaded = await ThumbnailService.thumbnail(for: item.url) {
                image = loaded
            }
        }
    }
}
