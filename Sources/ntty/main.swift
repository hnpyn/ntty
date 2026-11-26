import AppKit
import CoreServices
import CGhostty

final class NTAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var surfaceView: SurfaceView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        surfaceView = SurfaceView()

        let decorated = GhosttyRuntime.shared.windowDecoration
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        if !decorated { style.insert(.fullSizeContentView) }

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = "ntty"
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.tabbingMode = .disallowed
        window.delegate = self
        window.contentView = surfaceView

        if !decorated {
            // WezTerm window_decorations = "RESIZE" equivalent: no titlebar,
            // still resizable, rounded corners kept.
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.standardWindowButton(.closeButton)?.isHidden = true
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
        }

        let opacity = GhosttyRuntime.shared.backgroundOpacity
        if opacity < 1 {
            window.isOpaque = false
            // Not .clear: the near-zero alpha matches Terminal.app's look
            // (same trick Ghostty uses).
            window.backgroundColor = .white.withAlphaComponent(0.001)
            // Reads background-blur from config internally.
            ghostty_set_window_background_blur(
                GhosttyRuntime.shared.app,
                Unmanaged.passUnretained(window).toOpaque()
            )
        }

        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(surfaceView)

        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        GhosttyRuntime.shared.tick()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // No visible window (e.g. the last one was just closed and
        // windowShouldClose already confirmed): don't ask again.
        if NSApp.windows.allSatisfy({ !$0.isVisible }) { return .terminateNow }

        // Logout/restart/shutdown: never block the session from ending.
        if isSystemSessionEnding() { return .terminateNow }

        // Confirm quit only when a process is still running.
        guard !ghostty_app_needs_confirm_quit(GhosttyRuntime.shared.app) else {
            return confirmQuit() ? .terminateNow : .terminateCancel
        }
        return .terminateNow
    }

    /// True when the quit was requested by the system (logout, restart,
    /// shutdown) rather than by the user.
    private func isSystemSessionEnding() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let keyword = AEKeyword("why?"), // kAEQuitReason attribute
              let why = event.attributeDescriptor(forKeyword: keyword)
        else { return false }
        switch why.typeCodeValue {
        case kAEShutDown, kAERestart, kAEReallyLogOut:
            return true
        default:
            return false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let surface = surfaceView?.surface, ghostty_surface_needs_confirm_quit(surface) else {
            return true
        }
        return confirmQuit()
    }

    private func confirmQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Quit ntty?"
        alert.informativeText = "A process is still running in this terminal."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    func windowDidBecomeKey(_ notification: Notification) {
        surfaceView?.setFocused(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        surfaceView?.setFocused(false)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let surface = surfaceView?.surface else { return }
        ghostty_surface_set_occlusion(surface, window.occlusionState.contains(.visible))
    }

    func windowDidChangeScreen(_ notification: Notification) {
        surfaceView?.updateDisplayID()
        DispatchQueue.main.async { [weak self] in
            self?.surfaceView?.viewDidChangeBackingProperties()
        }
    }
}

// Minimal menu: cmd+q, plus a Window menu so the system injects the
// fullscreen / Move & Resize items (fn+ctrl+f and friends need this).
func buildMenu() {
    let mainMenu = NSMenu()

    let appMenuItem = NSMenuItem()
    mainMenu.addItem(appMenuItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Quit ntty", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appMenuItem.submenu = appMenu

    let windowMenuItem = NSMenuItem()
    mainMenu.addItem(windowMenuItem)
    let windowMenu = NSMenu(title: "Window")
    let fullscreen = NSMenuItem(
        title: "Enter Full Screen",
        action: #selector(NSWindow.toggleFullScreen(_:)),
        keyEquivalent: "f"
    )
    fullscreen.keyEquivalentModifierMask = [.control, .command]
    windowMenu.addItem(fullscreen)
    windowMenuItem.submenu = windowMenu
    NSApp.windowsMenu = windowMenu

    NSApp.mainMenu = mainMenu
}

// MARK: - Entry point

let app = NSApplication.shared
app.setActivationPolicy(.regular)
buildMenu()

let delegate = NTAppDelegate()
app.delegate = delegate
app.run()
