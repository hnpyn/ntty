import AppKit
import CGhostty

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var surfaceView: SurfaceView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        surfaceView = SurfaceView()

        let decorated = Runtime.shared.windowDecoration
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

        let opacity = Runtime.shared.backgroundOpacity
        if opacity < 1 {
            window.isOpaque = false
            // Not .clear: the near-zero alpha matches Terminal.app's look
            // (same trick Ghostty uses).
            window.backgroundColor = .white.withAlphaComponent(0.001)
            // Reads background-blur from config internally.
            ghostty_set_window_background_blur(
                Runtime.shared.app,
                Unmanaged.passUnretained(window).toOpaque()
            )
        }

        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(surfaceView)

        NSApp.activate(ignoringOtherApps: true)
        Runtime.shared.tick()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app = Runtime.shared?.app, ghostty_app_needs_confirm_quit(app) else {
            return .terminateNow
        }
        return confirmQuit() ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let surface = surfaceView?.surface, ghostty_surface_needs_confirm_quit(surface) else {
            return true
        }
        return confirmQuit()
    }

    private func confirmQuit() -> Bool {
        let alert = NSAlert()
        alert.messageText = "退出 ntty？"
        alert.informativeText = "终端里仍有进程在运行。"
        alert.addButton(withTitle: "退出")
        alert.addButton(withTitle: "取消")
        alert.alertStyle = .warning
        return alert.runModal() == .alertFirstButtonReturn
    }

    func windowDidBecomeKey(_ notification: Notification) {
        Runtime.shared.setFocus(true)
        surfaceView?.setFocus(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        surfaceView?.setFocus(false)
        Runtime.shared.setFocus(false)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let surface = surfaceView?.surface else { return }
        ghostty_surface_set_occlusion(surface, window.occlusionState.contains(.visible))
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

Runtime.shared = Runtime()

let app = NSApplication.shared
app.setActivationPolicy(.regular)
buildMenu()

let delegate = AppDelegate()
app.delegate = delegate
app.run()
