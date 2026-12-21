import Foundation
import XCTest
@testable import Wallframe

final class StateStoreTests: XCTestCase {
    func testStateRoundTripPreservesCompositionAndRecentDate() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StateStore(baseURL: root)
        let library = ImageLibrary(name: "Pictures", kind: .folder, folderBookmark: Data([1, 2]), fileBookmarks: [])
        let recentDate = Date(timeIntervalSince1970: 1_700_000_000)
        let state = PersistedState(
            libraries: [library],
            selections: [DisplaySelection(displayID: "display", libraryID: library.id, imageID: "image")],
            compositions: [Composition(
                imageID: "image",
                displayID: "display",
                layout: .customFill,
                crop: CropTransform(focalX: 0.25, focalY: 0.75, zoom: 2),
                backgroundHex: "#123456"
            )],
            recents: [RecentWallpaper(displayID: "display", imageID: "image", appliedAt: recentDate)],
            showOnAllScreens: true
        )

        try store.save(state)
        let loaded = try store.load()

        XCTAssertEqual(loaded.libraries, state.libraries)
        XCTAssertEqual(loaded.selections, state.selections)
        XCTAssertEqual(loaded.compositions, state.compositions)
        XCTAssertEqual(loaded.showOnAllScreens, true)
        let loadedDate = try XCTUnwrap(loaded.recents.first?.appliedAt)
        XCTAssertEqual(loadedDate.timeIntervalSince1970, recentDate.timeIntervalSince1970, accuracy: 0.001)
    }
}
