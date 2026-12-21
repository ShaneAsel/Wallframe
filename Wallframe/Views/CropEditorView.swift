import AppKit
import SwiftUI

struct CropEditorView: View {
    @EnvironmentObject private var model: WallframeModel
    @State private var image: NSImage?
    @State private var imagePixelSize: CGSize?
    @State private var dragStart: CropTransform?

    var body: some View {
        Group {
            if let item = model.selectedItem, let display = model.activeDisplay {
                editor(item: item, display: display)
            } else {
                ContentUnavailableView(
                    "Choose an Image",
                    systemImage: "rectangle.and.hand.point.up.left",
                    description: Text("Select a library and image to compose your wallpaper.")
                )
            }
        }
        .navigationTitle(model.selectedItem?.name ?? "Preview")
        .task(id: model.selectedItem?.id) {
            guard let item = model.selectedItem else {
                image = nil
                imagePixelSize = nil
                return
            }
            let loaded = await Task.detached {
                (NSImage(contentsOf: item.url), ImageMetadata.orientedPixelSize(url: item.url))
            }.value
            image = loaded.0
            imagePixelSize = loaded.1
        }
    }

    private func editor(item: WallpaperItem, display: DisplayProfile) -> some View {
        let composition = model.composition(imageID: item.id, displayID: display.id)
        return VStack(spacing: 18) {
            GeometryReader { proxy in
                let available = CGSize(width: max(1, proxy.size.width - 48), height: max(1, proxy.size.height - 24))
                let preview = fittedSize(aspectRatio: display.aspectRatio, within: available)
                ZStack {
                    Color.clear
                    if let image {
                        WallpaperCanvas(
                            image: image,
                            imagePixelSize: imagePixelSize ?? image.size,
                            displayPixelSize: display.pixelSize,
                            composition: composition
                        )
                        .frame(width: preview.width, height: preview.height)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(.white.opacity(0.22), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.28), radius: 20, y: 10)
                        .gesture(composition.layout == .customFill ? dragGesture(
                            composition: composition,
                            imageSize: imagePixelSize ?? image.size,
                            canvasSize: preview
                        ) : nil)
                        .focusable()
                        .onMoveCommand { direction in
                            guard composition.layout == .customFill else { return }
                            nudge(
                                composition: composition,
                                imageSize: imagePixelSize ?? image.size,
                                canvasSize: preview,
                                direction: direction
                            )
                        }
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            VStack(spacing: 12) {
                HStack {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    if let size = imagePixelSize {
                        Text("\(Int(size.width)) × \(Int(size.height))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Picker("Layout", selection: compositionBinding(item: item, display: display).layout) {
                        ForEach(WallpaperLayout.allCases) { layout in
                            Text(layout.title).tag(layout)
                        }
                    }
                    .pickerStyle(.segmented)

                    if composition.layout.usesBackgroundColor {
                        ColorPicker(
                            "Background",
                            selection: Binding(
                                get: { Color(wallframeHex: composition.backgroundHex) },
                                set: { color in
                                    var updated = composition
                                    updated.backgroundHex = color.wallframeHex
                                    model.updateComposition(updated)
                                }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                    }
                }

                if composition.layout == .customFill {
                    HStack {
                        Image(systemName: "minus.magnifyingglass")
                        Slider(
                            value: compositionBinding(item: item, display: display).crop.zoom,
                            in: 1...4
                        )
                        Image(systemName: "plus.magnifyingglass")
                        Button("Reset") {
                            var updated = composition
                            updated.crop = .centered
                            model.updateComposition(updated)
                        }
                    }
                }

                HStack {
                    Label(
                        "\(display.pixelWidth) × \(display.pixelHeight)",
                        systemImage: "display"
                    )
                    .foregroundStyle(.secondary)
                    if let status = model.applyStatus {
                        Label(
                            status.message,
                            systemImage: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(status.isError ? Color.red : .secondary)
                    }
                    Spacer()
                    Toggle(
                        "Show on all screens",
                        isOn: Binding(
                            get: { model.showOnAllScreens },
                            set: { model.showOnAllScreens = $0 }
                        )
                    )
                    .toggleStyle(.switch)
                    .help("Apply the selected image to every connected display")
                    if model.isApplying { ProgressView().controlSize(.small) }
                    Button(model.showOnAllScreens ? "Apply to All Screens" : "Apply to \(display.name)") {
                        model.applyActive()
                    }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isApplying || image == nil)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private func compositionBinding(item: WallpaperItem, display: DisplayProfile) -> Binding<Composition> {
        Binding(
            get: { model.composition(imageID: item.id, displayID: display.id) },
            set: { model.updateComposition($0) }
        )
    }

    private func dragGesture(
        composition: Composition,
        imageSize: CGSize,
        canvasSize: CGSize
    ) -> AnyGesture<DragGesture.Value> {
        AnyGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragStart == nil { dragStart = composition.crop }
                    guard let dragStart else { return }
                    var updated = composition
                    updated.crop = CropGeometry.dragged(
                        from: dragStart,
                        translation: value.translation,
                        imageSize: imageSize,
                        canvasSize: canvasSize
                    )
                    model.updateComposition(updated)
                }
                .onEnded { _ in dragStart = nil }
        )
    }

    private func fittedSize(aspectRatio: CGFloat, within available: CGSize) -> CGSize {
        let availableRatio = available.width / available.height
        if availableRatio > aspectRatio {
            return CGSize(width: available.height * aspectRatio, height: available.height)
        }
        return CGSize(width: available.width, height: available.width / aspectRatio)
    }

    private func nudge(
        composition: Composition,
        imageSize: CGSize,
        canvasSize: CGSize,
        direction: MoveCommandDirection
    ) {
        let distance: CGFloat = 4
        let translation: CGSize
        switch direction {
        case .left: translation = CGSize(width: -distance, height: 0)
        case .right: translation = CGSize(width: distance, height: 0)
        case .up: translation = CGSize(width: 0, height: -distance)
        case .down: translation = CGSize(width: 0, height: distance)
        @unknown default: return
        }
        var updated = composition
        updated.crop = CropGeometry.dragged(
            from: composition.crop,
            translation: translation,
            imageSize: imageSize,
            canvasSize: canvasSize
        )
        model.updateComposition(updated)
    }
}

private struct WallpaperCanvas: View {
    let image: NSImage
    let imagePixelSize: CGSize
    let displayPixelSize: CGSize
    let composition: Composition

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(wallframeHex: composition.backgroundHex)))
            let imageSize = imagePixelSize
            guard imageSize.width > 0, imageSize.height > 0 else { return }
            let rendered = Image(nsImage: image)

            switch composition.layout {
            case .customFill:
                let rect = CropGeometry.destinationRect(
                    imageSize: imageSize,
                    canvasSize: size,
                    transform: composition.crop
                )
                context.draw(rendered, in: rect)
            case .fit:
                let scale = min(size.width / imageSize.width, size.height / imageSize.height)
                let target = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
                context.draw(rendered, in: centered(target, in: size))
            case .stretch:
                context.draw(rendered, in: CGRect(origin: .zero, size: size))
            case .center:
                let scale = size.width / displayPixelSize.width
                let target = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
                context.draw(rendered, in: centered(target, in: size))
            case .tile:
                let scale = size.width / displayPixelSize.width
                let target = CGSize(width: max(1, imageSize.width * scale), height: max(1, imageSize.height * scale))
                var y: CGFloat = 0
                while y < size.height {
                    var x: CGFloat = 0
                    while x < size.width {
                        context.draw(rendered, in: CGRect(x: x, y: y, width: target.width, height: target.height))
                        x += target.width
                    }
                    y += target.height
                }
            }
        }
    }

    private func centered(_ target: CGSize, in canvas: CGSize) -> CGRect {
        CGRect(
            x: (canvas.width - target.width) / 2,
            y: (canvas.height - target.height) / 2,
            width: target.width,
            height: target.height
        )
    }
}

private extension Binding where Value == Composition {
    var layout: Binding<WallpaperLayout> {
        Binding<WallpaperLayout>(get: { wrappedValue.layout }, set: { wrappedValue.layout = $0 })
    }

    var crop: Binding<CropTransform> {
        Binding<CropTransform>(get: { wrappedValue.crop }, set: { wrappedValue.crop = $0 })
    }
}

private extension Binding where Value == CropTransform {
    var zoom: Binding<Double> {
        Binding<Double>(get: { wrappedValue.zoom }, set: { wrappedValue.zoom = $0 })
    }
}
