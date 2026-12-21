import AppKit
import Foundation

struct DisplayProfile: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var pixelWidth: Int
    var pixelHeight: Int

    var pixelSize: CGSize {
        CGSize(width: pixelWidth, height: pixelHeight)
    }

    var aspectRatio: CGFloat {
        guard pixelHeight > 0 else { return 1 }
        return CGFloat(pixelWidth) / CGFloat(pixelHeight)
    }
}

enum LibraryKind: String, Codable, CaseIterable, Sendable {
    case folder
    case files
}

struct ImageLibrary: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var kind: LibraryKind
    var folderBookmark: Data?
    var fileBookmarks: [Data]
    var includeSubfolders = false
}

struct WallpaperItem: Identifiable, Hashable, Sendable {
    let id: String
    let libraryID: UUID
    let url: URL
    let name: String
}

enum WallpaperLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case customFill
    case fit
    case stretch
    case center
    case tile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .customFill: "Custom Fill"
        case .fit: "Fit"
        case .stretch: "Stretch"
        case .center: "Center"
        case .tile: "Tile"
        }
    }

    var usesBackgroundColor: Bool {
        self == .fit || self == .center || self == .tile
    }
}

struct CropTransform: Codable, Hashable, Sendable {
    var focalX = 0.5
    var focalY = 0.5
    var zoom = 1.0

    static let centered = CropTransform()
}

struct Composition: Identifiable, Codable, Hashable, Sendable {
    var imageID: String
    var displayID: String
    var layout: WallpaperLayout = .customFill
    var crop: CropTransform = .centered
    var backgroundHex = "#000000"

    var id: String { Self.identifier(imageID: imageID, displayID: displayID) }

    static func identifier(imageID: String, displayID: String) -> String {
        "\(displayID)::\(imageID)"
    }
}

struct DisplaySelection: Codable, Hashable, Sendable {
    var displayID: String
    var libraryID: UUID?
    var imageID: String?
}

struct RecentWallpaper: Codable, Hashable, Sendable {
    var displayID: String
    var imageID: String
    var appliedAt: Date
}

struct PersistedState: Codable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var libraries: [ImageLibrary] = []
    var selections: [DisplaySelection] = []
    var compositions: [Composition] = []
    var recents: [RecentWallpaper] = []
    var showOnAllScreens: Bool?
}
