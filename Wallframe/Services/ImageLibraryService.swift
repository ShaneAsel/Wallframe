import Foundation
import UniformTypeIdentifiers

struct ImageLibraryService: Sendable {
    func bookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    func resolve(_ bookmark: Data) throws -> URL {
        var stale = false
        return try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
    }

    func scan(_ library: ImageLibrary) throws -> [WallpaperItem] {
        switch library.kind {
        case .folder:
            guard let bookmark = library.folderBookmark else { return [] }
            let folder = try resolve(bookmark)
            let accessing = folder.startAccessingSecurityScopedResource()
            defer { if accessing { folder.stopAccessingSecurityScopedResource() } }

            let keys: [URLResourceKey] = [.isRegularFileKey, .contentTypeKey, .nameKey]
            let options: FileManager.DirectoryEnumerationOptions = library.includeSubfolders
                ? [.skipsHiddenFiles, .skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants, .skipsSubdirectoryDescendants]
            let urls = FileManager.default.enumerator(
                at: folder,
                includingPropertiesForKeys: keys,
                options: options
            )?.allObjects as? [URL] ?? []

            return urls.compactMap { url in
                guard isImage(url) else { return nil }
                let relative = url.path.replacingOccurrences(of: folder.path + "/", with: "")
                return WallpaperItem(
                    id: "\(library.id.uuidString):\(relative)",
                    libraryID: library.id,
                    url: url,
                    name: url.deletingPathExtension().lastPathComponent
                )
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        case .files:
            return library.fileBookmarks.enumerated().compactMap { index, bookmark in
                guard let url = try? resolve(bookmark), isImage(url) else { return nil }
                return WallpaperItem(
                    id: "\(library.id.uuidString):\(index):\(url.lastPathComponent)",
                    libraryID: library.id,
                    url: url,
                    name: url.deletingPathExtension().lastPathComponent
                )
            }
        }
    }

    private func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }
}

