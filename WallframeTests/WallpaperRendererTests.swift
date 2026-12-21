import AppKit
import XCTest
@testable import Wallframe

final class WallpaperRendererTests: XCTestCase {
    func testFitRendererCreatesExactDisplayDimensions() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceURL = root.appendingPathComponent("source.png")
        try makeSourceImage().write(to: sourceURL)
        let item = WallpaperItem(id: "source", libraryID: UUID(), url: sourceURL, name: "Source")
        let display = DisplayProfile(id: "test-display", name: "Test", pixelWidth: 640, pixelHeight: 360)
        let composition = Composition(
            imageID: item.id,
            displayID: display.id,
            layout: .fit,
            backgroundHex: "#112233"
        )

        let output = try WallpaperRenderer(baseURL: root).render(
            item: item,
            display: display,
            composition: composition
        )
        let result = try XCTUnwrap(NSImage(contentsOf: output))
        let representation = try XCTUnwrap(result.representations.first)
        XCTAssertEqual(representation.pixelsWide, 640)
        XCTAssertEqual(representation.pixelsHigh, 360)
    }

    func testApplicationCopiesUseFreshURLs() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("rendered.jpg")
        try Data("wallpaper".utf8).write(to: source)
        let renderer = WallpaperRenderer(baseURL: root)
        let display = DisplayProfile(id: "display", name: "Display", pixelWidth: 100, pixelHeight: 100)

        let first = try renderer.freshApplicationCopy(of: source, for: display)
        let second = try renderer.freshApplicationCopy(of: source, for: display)

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: first), Data("wallpaper".utf8))
        XCTAssertEqual(try Data(contentsOf: second), Data("wallpaper".utf8))
    }

    /// freshApplicationCopy must never prune the file it just returned. copyItem
    /// carries over the source's modification date, and render() serves cached
    /// files, so a fresh copy can inherit a very old date.
    func testFreshCopyIsNeverPrunedWhenSourceHasAnOldDate() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("rendered.jpg")
        try Data("wallpaper".utf8).write(to: source)

        let renderer = WallpaperRenderer(baseURL: root)
        let display = DisplayProfile(id: "display", name: "Display", pixelWidth: 100, pixelHeight: 100)

        // Fill the retention window with copies that carry a current date.
        for _ in 1...8 {
            _ = try renderer.freshApplicationCopy(of: source, for: display)
        }

        // Now apply a cache-hit render, whose file was written long ago.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 0)],
            ofItemAtPath: source.path
        )
        let copy = try renderer.freshApplicationCopy(of: source, for: display)

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: copy.path),
            "the copy just handed to macOS was pruned; macOS would fall back to its default wallpaper"
        )
    }

    /// The render context is y-up, so tiling has to step down from the top edge to
    /// match what the crop editor previews.
    func testTileLayoutStartsAtTopEdgeLikeThePreview() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // 100x30 tile: only the top 5 rows are red, the rest blue. 30 does not divide
        // 100, so tiling from the bottom lands a different row at the top edge.
        let sourceURL = root.appendingPathComponent("tile.png")
        try writePNG(width: 100, height: 30, to: sourceURL) { context, colorSpace in
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 1, 1])!)
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 30))
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 0, 0, 1])!)
            context.fill(CGRect(x: 0, y: 25, width: 100, height: 5)) // y-up: top 5 rows
        }

        let item = WallpaperItem(id: "tile", libraryID: UUID(), url: sourceURL, name: "Tile")
        let display = DisplayProfile(id: "tile-display", name: "Test", pixelWidth: 100, pixelHeight: 100)
        let output = try WallpaperRenderer(baseURL: root).render(
            item: item,
            display: display,
            composition: Composition(imageID: item.id, displayID: display.id, layout: .tile)
        )

        XCTAssertEqual(try dominantChannel(of: output, x: 50, y: 2), .red)
    }

    /// `.center` draws at 1:1, so it must use the file's real pixel size rather than
    /// the (possibly downsampled) decode used for the rest of the pipeline.
    func testCenterLayoutUsesNativePixelSizeNotTheDownsampledDecode() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // 1600x1600 exceeds the renderer's decode cap (2 x 200), so the decode is
        // downsampled to 400x400. Centered at native size the 200x200 canvas sits
        // entirely inside the 240x240 red square; at decode size it would not.
        let sourceURL = root.appendingPathComponent("center.png")
        try writePNG(width: 1600, height: 1600, to: sourceURL) { context, colorSpace in
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [0, 0, 1, 1])!)
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 1600))
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 0, 0, 1])!)
            context.fill(CGRect(x: 680, y: 680, width: 240, height: 240))
        }

        let item = WallpaperItem(id: "center", libraryID: UUID(), url: sourceURL, name: "Center")
        let display = DisplayProfile(id: "center-display", name: "Test", pixelWidth: 200, pixelHeight: 200)
        let output = try WallpaperRenderer(baseURL: root).render(
            item: item,
            display: display,
            composition: Composition(imageID: item.id, displayID: display.id, layout: .center)
        )

        XCTAssertEqual(try dominantChannel(of: output, x: 6, y: 6), .red)
        XCTAssertEqual(try dominantChannel(of: output, x: 193, y: 193), .red)
    }

    private enum Channel { case red, blue, other }

    private func writePNG(
        width: Int,
        height: Int,
        to url: URL,
        draw: (CGContext, CGColorSpace) -> Void
    ) throws {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        draw(context, colorSpace)
        let image = try XCTUnwrap(context.makeImage())
        let bitmap = NSBitmapImageRep(cgImage: image)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }

    /// Samples a pixel using top-left origin coordinates.
    private func dominantChannel(of url: URL, x: Int, y: Int) throws -> Channel {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let width = image.width
        let height = image.height
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: width * height * 4)
        let offset = y * width * 4 + x * 4
        let red = Int(data[offset])
        let blue = Int(data[offset + 2])
        if red > 150 && blue < 100 { return .red }
        if blue > 150 && red < 100 { return .blue }
        return .other
    }

    private func makeSourceImage() throws -> Data {
        let image = NSImage(size: CGSize(width: 300, height: 500))
        image.lockFocus()
        NSColor.systemPink.setFill()
        NSRect(x: 0, y: 0, width: 300, height: 500).fill()
        image.unlockFocus()
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
