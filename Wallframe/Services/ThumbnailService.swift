import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Memory cache. NSCache is thread safe, so this is reachable from any context.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    private init() {
        cache.countLimit = 1200
    }

    func image(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func insert(_ image: NSImage, for url: URL) {
        cache.setObject(image, forKey: url as NSURL)
    }
}

/// On-disk thumbnail cache. Lives in Caches on the internal drive, so revisiting an
/// image never touches the (possibly slow, possibly external) original again.
enum ThumbnailStore {
    private static let root: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        let directory = caches.appendingPathComponent("Wallframe/Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    /// Keyed on size and modification date so an edited or replaced file misses.
    private static func location(for url: URL, maxPixelSize: Int) -> URL? {
        guard let root else { return nil }
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let bytes = values?.fileSize ?? 0
        let key = "v1|\(url.path)|\(modified)|\(bytes)|\(maxPixelSize)"
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(digest + ".jpg")
    }

    static func read(url: URL, maxPixelSize: Int) -> NSImage? {
        guard
            let location = location(for: url, maxPixelSize: maxPixelSize),
            let source = CGImageSourceCreateWithURL(location as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static func write(_ image: CGImage, url: URL, maxPixelSize: Int) {
        guard let location = location(for: url, maxPixelSize: maxPixelSize) else { return }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return }
        try? (data as Data).write(to: location, options: .atomic)
    }
}

/// Caps how many originals are decoded at once. Unbounded decoding thrashes a
/// spinning or external disk; a small amount of parallelism is measurably faster
/// than going serial.
private actor ThumbnailGate {
    static let shared = ThumbnailGate()
    private let limit = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount))
    private var active = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < limit {
            active += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty {
            active -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}

enum ThumbnailService {
    static let gridPixelSize = 360

    /// Returns a grid thumbnail, preferring the on-disk cache.
    ///
    /// Measured on a 6300-image folder on an external USB drive: decoding the
    /// original costs ~113ms uncontended, so a fast scroll must not queue work for
    /// rows that have already gone by. The cancellation check after the permit is
    /// what drops that abandoned work, and the disk cache makes every later visit
    /// ~0.1ms. A progressive embedded-preview pass was tried and measured slower
    /// (209ms vs 144ms per screenful) with no earlier first paint, so it is not used.
    static func thumbnail(for url: URL, maxPixelSize: Int = gridPixelSize) async -> NSImage? {
        if let cached = ThumbnailStore.read(url: url, maxPixelSize: maxPixelSize) {
            ThumbnailCache.shared.insert(cached, for: url)
            return cached
        }
        guard !Task.isCancelled else { return nil }

        await ThumbnailGate.shared.acquire()
        defer { Task { await ThumbnailGate.shared.release() } }
        // The caller may have scrolled away while waiting for a permit.
        guard !Task.isCancelled else { return nil }

        let decoded = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let image = decode(url: url, maxPixelSize: maxPixelSize) else { return nil }
            ThumbnailStore.write(image, url: url, maxPixelSize: maxPixelSize)
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }.value

        if let decoded { ThumbnailCache.shared.insert(decoded, for: url) }
        return decoded
    }

    private static func decode(url: URL, maxPixelSize: Int) -> CGImage? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

enum ImageMetadata {
    static func orientedPixelSize(url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return orientedPixelSize(source: source)
    }

    static func orientedPixelSize(source: CGImageSource) -> CGSize? {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber
        else { return nil }

        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if [5, 6, 7, 8].contains(orientation) {
            return CGSize(width: height.doubleValue, height: width.doubleValue)
        }
        return CGSize(width: width.doubleValue, height: height.doubleValue)
    }
}
