import CoreGraphics
import Foundation

enum CropGeometry {
    static func fillScale(imageSize: CGSize, canvasSize: CGSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        return max(canvasSize.width / imageSize.width, canvasSize.height / imageSize.height)
    }

    static func clamped(
        _ transform: CropTransform,
        imageSize: CGSize,
        canvasSize: CGSize
    ) -> CropTransform {
        // A display can briefly have no drawable area during a layout change.
        guard imageSize.width > 0, imageSize.height > 0,
              canvasSize.width > 0, canvasSize.height > 0 else { return .centered }
        let zoom = max(1, min(transform.zoom, 4))
        let scale = fillScale(imageSize: imageSize, canvasSize: canvasSize) * zoom
        guard scale > 0 else { return .centered }

        let visibleWidth = min(imageSize.width, canvasSize.width / scale)
        let visibleHeight = min(imageSize.height, canvasSize.height / scale)
        let halfX = visibleWidth / imageSize.width / 2
        let halfY = visibleHeight / imageSize.height / 2

        return CropTransform(
            focalX: min(max(transform.focalX, halfX), 1 - halfX),
            focalY: min(max(transform.focalY, halfY), 1 - halfY),
            zoom: zoom
        )
    }

    static func destinationRect(
        imageSize: CGSize,
        canvasSize: CGSize,
        transform: CropTransform
    ) -> CGRect {
        let value = clamped(transform, imageSize: imageSize, canvasSize: canvasSize)
        let scale = fillScale(imageSize: imageSize, canvasSize: canvasSize) * value.zoom
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: canvasSize.width / 2 - value.focalX * size.width,
            y: canvasSize.height / 2 - value.focalY * size.height,
            width: size.width,
            height: size.height
        )
    }

    static func dragged(
        from initial: CropTransform,
        translation: CGSize,
        imageSize: CGSize,
        canvasSize: CGSize
    ) -> CropTransform {
        let current = clamped(initial, imageSize: imageSize, canvasSize: canvasSize)
        let rect = destinationRect(imageSize: imageSize, canvasSize: canvasSize, transform: current)
        guard rect.width > 0, rect.height > 0 else { return current }

        return clamped(
            CropTransform(
                focalX: current.focalX - translation.width / rect.width,
                focalY: current.focalY - translation.height / rect.height,
                zoom: current.zoom
            ),
            imageSize: imageSize,
            canvasSize: canvasSize
        )
    }
}

