import AppKit
import Foundation
import ServiceManagement

@MainActor
final class WallframeModel: ObservableObject {
    @Published private(set) var state: PersistedState
    @Published private(set) var displays: [DisplayProfile] = []
    @Published private(set) var itemsByLibrary: [UUID: [WallpaperItem]] = [:]
    @Published var activeDisplayID: String?
    @Published var isApplying = false
    @Published var applyStatus: ApplyStatus?
    @Published var presentedError: PresentedError?

    private let store: StateStore
    private let libraryService: ImageLibraryService
    private let renderer: WallpaperRenderer
    private let applier: any WallpaperApplying
    private var saveTask: Task<Void, Never>?
    private var screenObserver: NSObjectProtocol?

    init(
        store: StateStore = StateStore(),
        libraryService: ImageLibraryService = ImageLibraryService(),
        renderer: WallpaperRenderer = WallpaperRenderer(),
        applier: any WallpaperApplying = WorkspaceWallpaperApplier()
    ) {
        self.store = store
        self.libraryService = libraryService
        self.renderer = renderer
        self.applier = applier
        do {
            state = try store.load()
        } catch {
            state = PersistedState()
            presentedError = PresentedError(error)
        }

        refreshDisplays()
        refreshAllLibraries()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshDisplays() }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    var activeDisplay: DisplayProfile? {
        guard let activeDisplayID else { return displays.first }
        return displays.first { $0.id == activeDisplayID }
    }

    var libraries: [ImageLibrary] { state.libraries }

    var activeSelection: DisplaySelection? {
        guard let displayID = activeDisplay?.id else { return nil }
        return state.selections.first { $0.displayID == displayID }
    }

    var activeLibraryID: UUID? { activeSelection?.libraryID }

    var activeItems: [WallpaperItem] {
        guard let id = activeLibraryID else { return [] }
        return itemsByLibrary[id] ?? []
    }

    var selectedItem: WallpaperItem? {
        guard let imageID = activeSelection?.imageID else { return nil }
        return activeItems.first { $0.id == imageID }
    }

    var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    var showOnAllScreens: Bool {
        get { state.showOnAllScreens ?? false }
        set {
            state.showOnAllScreens = newValue
            scheduleSave()
        }
    }

    func refreshDisplays() {
        displays = DisplayService.connectedDisplays()
        if activeDisplayID == nil || !displays.contains(where: { $0.id == activeDisplayID }) {
            activeDisplayID = displays.first?.id
        }
        for display in displays where !state.selections.contains(where: { $0.displayID == display.id }) {
            state.selections.append(DisplaySelection(displayID: display.id))
        }
        scheduleSave()
    }

    func addFolder(_ url: URL) {
        do {
            let bookmark = try libraryService.bookmark(for: url)
            let library = ImageLibrary(
                name: url.lastPathComponent,
                kind: .folder,
                folderBookmark: bookmark,
                fileBookmarks: []
            )
            state.libraries.append(library)
            refreshLibrary(library.id)
            selectLibrary(library.id)
            scheduleSave()
        } catch {
            show(error)
        }
    }

    func addFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        do {
            let bookmarks = try urls.map(libraryService.bookmark(for:))
            let name = urls.count == 1
                ? urls[0].deletingPathExtension().lastPathComponent
                : "Selected Images"
            let library = ImageLibrary(
                name: name,
                kind: .files,
                folderBookmark: nil,
                fileBookmarks: bookmarks
            )
            state.libraries.append(library)
            refreshLibrary(library.id)
            selectLibrary(library.id)
            scheduleSave()
        } catch {
            show(error)
        }
    }

    func removeLibrary(_ id: UUID) {
        state.libraries.removeAll { $0.id == id }
        itemsByLibrary[id] = nil
        for index in state.selections.indices where state.selections[index].libraryID == id {
            state.selections[index].libraryID = nil
            state.selections[index].imageID = nil
        }
        scheduleSave()
    }

    func setIncludeSubfolders(_ value: Bool, libraryID: UUID) {
        guard let index = state.libraries.firstIndex(where: { $0.id == libraryID }) else { return }
        state.libraries[index].includeSubfolders = value
        refreshLibrary(libraryID)
        scheduleSave()
    }

    func refreshAllLibraries() {
        for library in state.libraries { refreshLibrary(library.id) }
    }

    func refreshLibrary(_ id: UUID) {
        guard let library = state.libraries.first(where: { $0.id == id }) else { return }
        do {
            itemsByLibrary[id] = try libraryService.scan(library)
            repairSelection(for: id)
        } catch {
            itemsByLibrary[id] = []
            show(error)
        }
    }

    func selectLibrary(_ libraryID: UUID) {
        guard let displayID = activeDisplay?.id else { return }
        mutateSelection(displayID: displayID) { selection in
            selection.libraryID = libraryID
            let items = itemsByLibrary[libraryID] ?? []
            if !items.contains(where: { $0.id == selection.imageID }) {
                selection.imageID = items.first?.id
            }
        }
        scheduleSave()
    }

    func selectImage(_ imageID: String) {
        guard let displayID = activeDisplay?.id else { return }
        mutateSelection(displayID: displayID) { $0.imageID = imageID }
        scheduleSave()
    }

    func composition(imageID: String, displayID: String) -> Composition {
        state.compositions.first {
            $0.imageID == imageID && $0.displayID == displayID
        } ?? Composition(imageID: imageID, displayID: displayID)
    }

    func updateComposition(_ composition: Composition) {
        if let index = state.compositions.firstIndex(where: { $0.id == composition.id }) {
            state.compositions[index] = composition
        } else {
            state.compositions.append(composition)
        }
        scheduleSave()
    }

    func applyActive() {
        if showOnAllScreens {
            applyToAllDisplays()
            return
        }
        guard let item = selectedItem, let display = activeDisplay else { return }
        apply(item: item, to: display)
    }

    func applyToAllDisplays() {
        guard let activeItem = selectedItem else { return }
        for display in displays {
            mutateSelection(displayID: display.id) { selection in
                selection.libraryID = activeItem.libraryID
                selection.imageID = activeItem.id
            }
        }
        scheduleSave()
        isApplying = true
        applyStatus = ApplyStatus(message: "Applying to all screens…", isError: false)
        let targets = displays
        Task {
            do {
                for (index, display) in targets.enumerated() {
                    applyStatus = ApplyStatus(
                        message: "Applying screen \(index + 1) of \(targets.count)…",
                        isError: false
                    )
                    let composition = composition(imageID: activeItem.id, displayID: display.id)
                    let output = try await Task.detached(priority: .userInitiated) {
                        let rendered = try self.renderer.render(item: activeItem, display: display, composition: composition)
                        return try self.renderer.freshApplicationCopy(of: rendered, for: display)
                    }.value
                    try await applier.apply(url: output, to: display)
                    remember(imageID: activeItem.id, displayID: display.id)
                }
                applyStatus = ApplyStatus(message: "Applied to \(targets.count) screens", isError: false)
            } catch {
                show(error)
                applyStatus = ApplyStatus(message: "Wallpaper was not applied", isError: true)
            }
            isApplying = false
        }
    }

    func applyRecent(_ recent: RecentWallpaper) {
        guard
            let display = displays.first(where: { $0.id == recent.displayID }),
            let item = allItems.first(where: { $0.id == recent.imageID })
        else {
            show(MessageError("That image or display is no longer available."))
            return
        }
        activeDisplayID = display.id
        selectLibrary(item.libraryID)
        selectImage(item.id)
        if showOnAllScreens {
            applyToAllDisplays()
        } else {
            apply(item: item, to: display)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            objectWillChange.send()
        } catch {
            show(error)
        }
    }

    func show(_ error: Error) {
        presentedError = PresentedError(error)
    }

    private var allItems: [WallpaperItem] {
        Array(itemsByLibrary.values.joined())
    }

    private func apply(item: WallpaperItem, to display: DisplayProfile) {
        let composition = composition(imageID: item.id, displayID: display.id)
        isApplying = true
        applyStatus = ApplyStatus(message: "Applying to \(display.name)…", isError: false)
        Task {
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    let rendered = try self.renderer.render(item: item, display: display, composition: composition)
                    // Hand macOS a URL it has never seen; re-applying the same path
                    // is treated as a no-op and leaves the old wallpaper up.
                    return try self.renderer.freshApplicationCopy(of: rendered, for: display)
                }.value
                try await applier.apply(url: output, to: display)
                remember(imageID: item.id, displayID: display.id)
                applyStatus = ApplyStatus(message: "Applied to \(display.name)", isError: false)
            } catch {
                show(error)
                applyStatus = ApplyStatus(message: "Wallpaper was not applied", isError: true)
            }
            isApplying = false
        }
    }

    private func remember(imageID: String, displayID: String) {
        state.recents.removeAll { $0.imageID == imageID && $0.displayID == displayID }
        state.recents.insert(
            RecentWallpaper(displayID: displayID, imageID: imageID, appliedAt: .now),
            at: 0
        )
        state.recents = Array(state.recents.prefix(12))
        scheduleSave()
    }

    private func repairSelection(for libraryID: UUID) {
        let items = itemsByLibrary[libraryID] ?? []
        for index in state.selections.indices where state.selections[index].libraryID == libraryID {
            if !items.contains(where: { $0.id == state.selections[index].imageID }) {
                state.selections[index].imageID = items.first?.id
            }
        }
    }

    private func mutateSelection(displayID: String, change: (inout DisplaySelection) -> Void) {
        if let index = state.selections.firstIndex(where: { $0.displayID == displayID }) {
            change(&state.selections[index])
        } else {
            var selection = DisplaySelection(displayID: displayID)
            change(&selection)
            state.selections.append(selection)
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = state
        let store = store
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            do {
                try await Task.detached { try store.save(snapshot) }.value
            } catch {
                self?.show(error)
            }
        }
    }
}

struct ApplyStatus: Equatable {
    let message: String
    let isError: Bool
}

struct PresentedError: Identifiable {
    let id = UUID()
    let message: String

    init(_ error: Error) {
        message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

struct MessageError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
