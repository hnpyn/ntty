import AppKit
import CGhostty

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var surfaceView: SurfaceView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        surfaceView = SurfaceView()

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ntty"
        window.tabbingMode = .disallowed
        window.delegate = self
        window.contentView = surfaceView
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

// Minimal menu: just enough for cmd+q and app conventions.
func buildMenu() {
    let mainMenu = NSMenu()
    let appMenuItem = NSMenuItem()
    mainMenu.addItem(appMenuItem)
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Quit ntty", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appMenuItem.submenu = appMenu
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
