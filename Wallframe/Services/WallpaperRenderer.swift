import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct WallpaperRenderer: Sendable {
    let outputRoot: URL

    init(baseURL: URL? = nil) {
        if let baseURL {
            outputRoot = baseURL.appendingPathComponent("Wallframe/Rendered", isDirectory: true)
        } else {
            let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            outputRoot = pictures.appendingPathComponent("Wallframe Wallpapers/Rendered", isDirectory: true)
        }
    }

    func render(item: WallpaperItem, display: DisplayProfile, composition: Composition) throws -> URL {
        let accessing = item.url.startAccessingSecurityScopedResource()
        defer { if accessing { item.url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(item.url as CFURL, nil) else {
            throw RenderError.unreadableImage(item.name)
        }

        let width = display.pixelWidth
        let height = display.pixelHeight
        guard width > 0, height > 0 else { throw RenderError.invalidDisplaySize }

        let directory = outputRoot.appendingPathComponent(display.id, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = cacheKey(item: item, display: display, composition: composition) + ".jpg"
        let destination = directory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destination.path) { return destination }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height) * 2,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw RenderError.unreadableImage(item.name)
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else {
            throw RenderError.cannotCreateBitmap
        }

        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(Self.color(hex: composition.backgroundHex, colorSpace: colorSpace))
        context.fill(canvas)
        context.interpolationQuality = .high

        let sourceSize = CGSize(width: image.width, height: image.height)
        // `image` may have been downsampled by the thumbnail cap above, so layouts
        // that draw at 1:1 need the file's real oriented dimensions instead.
        let nativeSize = ImageMetadata.orientedPixelSize(source: source) ?? sourceSize
        draw(
            image: image,
            sourceSize: sourceSize,
            nativeSize: nativeSize,
            canvas: canvas,
            composition: composition,
            context: context
        )
        guard let rendered = context.makeImage() else { throw RenderError.cannotCreateBitmap }
        let data = NSMutableData()
        guard let destinationWriter = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw RenderError.cannotEncodeImage
        }
        CGImageDestinationAddImage(
            destinationWriter,
            rendered,
            [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary
        )
        guard CGImageDestinationFinalize(destinationWriter) else {
            throw RenderError.cannotEncodeImage
        }
        try (data as Data).write(to: destination, options: .atomic)
        return destination
    }

    func freshApplicationCopy(of renderedURL: URL, for display: DisplayProfile) throws -> URL {
        let directory = outputRoot
            .deletingLastPathComponent()
            .appendingPathComponent("Applied", isDirectory: true)
            .appendingPathComponent(display.id, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("wallpaper-\(UUID().uuidString).jpg")
        try FileManager.default.copyItem(at: renderedURL, to: destination)
        // copyItem carries over the source's modification date, and render() serves
        // cached files, so without this the new copy can sort as the oldest.
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: destination.path
        )

        let oldFiles = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        // Never consider the copy we are about to hand to macOS; deleting the file
        // behind the current wallpaper is what makes macOS fall back to its default.
        let sorted = oldFiles
            .filter { $0.lastPathComponent != destination.lastPathComponent }
            .sorted {
                let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return left > right
            }
        for staleURL in sorted.dropFirst(7) {
            try? FileManager.default.removeItem(at: staleURL)
        }
        return destination
    }

    private func draw(
        image: CGImage,
        sourceSize: CGSize,
        nativeSize: CGSize,
        canvas: CGRect,
        composition: Composition,
        context: CGContext
    ) {
        let canvasSize = canvas.size
        switch composition.layout {
        case .customFill:
            let topDown = CropGeometry.destinationRect(
                imageSize: sourceSize,
                canvasSize: canvasSize,
                transform: composition.crop
            )
            let rect = CGRect(
                x: topDown.minX,
                y: canvas.height - topDown.maxY,
                width: topDown.width,
                height: topDown.height
            )
            context.draw(image, in: rect)

        case .fit:
            let scale = min(canvas.width / sourceSize.width, canvas.height / sourceSize.height)
            let size = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
            let rect = CGRect(
                x: (canvas.width - size.width) / 2,
                y: (canvas.height - size.height) / 2,
                width: size.width,
                height: size.height
            )
            context.draw(image, in: rect)

        case .stretch:
            context.draw(image, in: canvas)

        case .center:
            let rect = CGRect(
                x: (canvas.width - nativeSize.width) / 2,
                y: (canvas.height - nativeSize.height) / 2,
                width: nativeSize.width,
                height: nativeSize.height
            )
            context.draw(image, in: rect)

        case .tile:
            guard nativeSize.width >= 1, nativeSize.height >= 1 else { return }
            // The context is y-up, so step down from the top edge to match the preview.
            var top: CGFloat = 0
            while top < canvas.height {
                var x: CGFloat = 0
                while x < canvas.width {
                    context.draw(image, in: CGRect(
                        x: x,
                        y: canvas.height - top - nativeSize.height,
                        width: nativeSize.width,
                        height: nativeSize.height
                    ))
                    x += nativeSize.width
                }
                top += nativeSize.height
            }
        }
    }

    private static func color(hex: String, colorSpace: CGColorSpace) -> CGColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt64(cleaned, radix: 16) ?? 0
        let red = CGFloat((value >> 16) & 0xff) / 255
        let green = CGFloat((value >> 8) & 0xff) / 255
        let blue = CGFloat(value & 0xff) / 255
        return CGColor(colorSpace: colorSpace, components: [red, green, blue, 1])!
    }

    private func cacheKey(item: WallpaperItem, display: DisplayProfile, composition: Composition) -> String {
        let modified = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let value = "renderer-v4|\(item.id)|\(display.pixelWidth)x\(display.pixelHeight)|\(composition.layout.rawValue)|\(composition.crop.focalX)|\(composition.crop.focalY)|\(composition.crop.zoom)|\(composition.backgroundHex)|\(modified)"
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    enum RenderError: LocalizedError {
        case unreadableImage(String)
        case invalidDisplaySize
        case cannotCreateBitmap
        case cannotEncodeImage

        var errorDescription: String? {
            switch self {
            case .unreadableImage(let name): "Wallframe could not read “\(name)”."
            case .invalidDisplaySize: "The selected display has an invalid resolution."
            case .cannotCreateBitmap: "Wallframe could not create the rendered wallpaper."
            case .cannotEncodeImage: "Wallframe could not save the rendered wallpaper."
            }
        }
    }
}
