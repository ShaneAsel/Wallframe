import XCTest
@testable import Wallframe

final class CropGeometryTests: XCTestCase {
    func testFillScaleCoversLandscapeCanvasWithPortraitImage() {
        let scale = CropGeometry.fillScale(
            imageSize: CGSize(width: 2000, height: 3000),
            canvasSize: CGSize(width: 1920, height: 1080)
        )
        XCTAssertEqual(scale, 0.96, accuracy: 0.0001)
    }

    func testCenteredCropProducesCanvasCenteredDestination() {
        let rect = CropGeometry.destinationRect(
            imageSize: CGSize(width: 4000, height: 3000),
            canvasSize: CGSize(width: 1920, height: 1080),
            transform: .centered
        )
        XCTAssertEqual(rect.midX, 960, accuracy: 0.001)
        XCTAssertEqual(rect.midY, 540, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(rect.width, 1920)
        XCTAssertGreaterThanOrEqual(rect.height, 1080)
    }

    func testCropClampsFocalPointToPreventBlankEdges() {
        let value = CropGeometry.clamped(
            CropTransform(focalX: -10, focalY: 10, zoom: 1),
            imageSize: CGSize(width: 4000, height: 3000),
            canvasSize: CGSize(width: 1920, height: 1080)
        )
        XCTAssertGreaterThan(value.focalX, 0)
        XCTAssertLessThan(value.focalY, 1)
    }

    func testDraggingImageRightMovesFocalPointLeft() {
        let value = CropGeometry.dragged(
            from: CropTransform(focalX: 0.5, focalY: 0.5, zoom: 2),
            translation: CGSize(width: 200, height: 0),
            imageSize: CGSize(width: 4000, height: 3000),
            canvasSize: CGSize(width: 1920, height: 1080)
        )
        XCTAssertLessThan(value.focalX, 0.5)
    }

    func testZoomIsLimitedToSupportedRange() {
        let low = CropGeometry.clamped(
            CropTransform(focalX: 0.5, focalY: 0.5, zoom: 0.1),
            imageSize: CGSize(width: 100, height: 100),
            canvasSize: CGSize(width: 100, height: 100)
        )
        let high = CropGeometry.clamped(
            CropTransform(focalX: 0.5, focalY: 0.5, zoom: 9),
            imageSize: CGSize(width: 100, height: 100),
            canvasSize: CGSize(width: 100, height: 100)
        )
        XCTAssertEqual(low.zoom, 1)
        XCTAssertEqual(high.zoom, 4)
    }
}
