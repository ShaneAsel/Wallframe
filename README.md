# Wallframe

Frame the same photo for a wide monitor and a portrait display. Each screen keeps its own crop. Drag the photo, zoom in and check the preview before applying it.

Wallframe renders an image at each display’s pixel dimensions before handing it to macOS. This keeps a carefully positioned crop from shifting when the desktop scales the image. You can also fit, stretch, tile or center an image and reopen recent compositions from the menu bar.

## Build

Open `Wallframe.xcodeproj` in Xcode 16 or newer, select the Wallframe scheme and run on a Mac running macOS 14 or later. Use **Sign to Run Locally** for a local build. Regenerate the project with `xcodegen generate` only after editing `project.yml`.

```sh
xcodebuild -project Wallframe.xcodeproj -scheme Wallframe -destination 'platform=macOS' test
```

## A good place to start reading

[CropGeometry](Wallframe/Models/CropGeometry.swift) maps a focal point and zoom level onto display pixels. The [renderer tests](WallframeTests/WallpaperRendererTests.swift) check exact output size, tile alignment and how large source images behave when the preview is downsampled.

Wallframe stores its library locally. It changes wallpaper only when you apply a composition. Live wallpapers and per-Space controls are outside its scope.
