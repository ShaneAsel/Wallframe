import AppKit

protocol WallpaperApplying: Sendable {
    @MainActor
    func apply(url: URL, to display: DisplayProfile) async throws

    @MainActor
    func currentURL(for display: DisplayProfile) -> URL?
}

struct WorkspaceWallpaperApplier: WallpaperApplying {
    // Do not add process killing here. Two variants were tried on Tahoe 26.3 and
    // both made things worse:
    //
    //  - Killing WallpaperAgent (what the original code did, via a bundle
    //    identifier that only ever matched the agent) makes the next
    //    setDesktopImageURL block on a dead XPC peer and can drop the pending
    //    choice, which showed up as a frozen UI and a reset to the default
    //    wallpaper.
    //  - Killing WallpaperImageExtension and immediately re-issuing the wallpaper
    //    wedged this process in an uninterruptible wait, pinwheeling the Dock and
    //    desktop, because apply() is @MainActor and setDesktopImageURL is a
    //    synchronous XPC call into the subsystem being restarted.
    //
    // setDesktopImageURL on its own does work, for secondary displays too.
    @MainActor
    func apply(url: URL, to display: DisplayProfile) async throws {
        guard let screen = DisplayService.screen(for: display) else {
            throw ApplyError.displayDisconnected
        }
        // Preserve Tahoe's current wallpaper-provider options. Replacing this
        // dictionary wholesale can leave WallpaperAgent with an incomplete choice.
        var options = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
        options[.imageScaling] = NSImageScaling.scaleAxesIndependently.rawValue
        options[.allowClipping] = false

        // Measured at ~2s per call on a loaded machine: this is a synchronous XPC
        // round trip into WallpaperAgent, so it must never run on the main thread.
        // Doing so froze the UI for seconds per display.
        let target = screen
        let settings = options
        try await Task.detached(priority: .userInitiated) {
            try NSWorkspace.shared.setDesktopImageURL(url, for: target, options: settings)
        }.value

        // The desktop repaints lazily: the choice is recorded immediately but the
        // previous image keeps showing until some later wallpaper activity flushes
        // it. Re-issuing the same choice is what triggers that flush, and unlike
        // restarting the renderer it cannot wedge anything.
        try? await Task.sleep(for: .milliseconds(300))
        try? await Task.detached(priority: .userInitiated) {
            try NSWorkspace.shared.setDesktopImageURL(url, for: target, options: settings)
        }.value
    }

    // Note: on macOS 14+ this is a legacy shim that reports the system default even
    // while a per-display choice is live, so it cannot confirm an apply.
    @MainActor
    func currentURL(for display: DisplayProfile) -> URL? {
        guard let screen = DisplayService.screen(for: display) else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }

    enum ApplyError: LocalizedError {
        case displayDisconnected

        var errorDescription: String? {
            "That display is no longer connected."
        }
    }
}
