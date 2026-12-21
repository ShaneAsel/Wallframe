import AppKit
import CoreGraphics

enum DisplayService {
    static func connectedDisplays() -> [DisplayProfile] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let displayID = CGDirectDisplayID(number.uint32Value)
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
                return nil
            }
            // CGDisplayPixelsWide/High report the mode's point size, which is half the
            // framebuffer on a Retina display. Rendering at that size hands macOS an
            // undersized image, and macOS then rescales and re-crops it.
            let mode = CGDisplayCopyDisplayMode(displayID)
            return DisplayProfile(
                id: CFUUIDCreateString(nil, uuid) as String,
                name: screen.localizedName,
                pixelWidth: mode?.pixelWidth ?? Int(screen.frame.width * screen.backingScaleFactor),
                pixelHeight: mode?.pixelHeight ?? Int(screen.frame.height * screen.backingScaleFactor)
            )
        }
    }

    static func screen(for profile: DisplayProfile) -> NSScreen? {
        NSScreen.screens.first { screen in
            guard
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                let uuid = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(number.uint32Value))?.takeRetainedValue()
            else { return false }
            return (CFUUIDCreateString(nil, uuid) as String) == profile.id
        }
    }
}
