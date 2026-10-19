import AppKit
import CGhostty

/// Owns the libghostty app instance and bridges its runtime callbacks
/// to AppKit. ntty is single-window/single-surface by design, so this
/// is a plain singleton.
final class GhosttyRuntime {
    static let shared = GhosttyRuntime()

    let app: ghostty_app_t
    let config: ghostty_config_t

    /// Cell size in points, reported by the core. Used for window
    /// resize increments.
    var cellSize: NSSize = .init(width: 1, height: 1)

    init() {
        // Resources (terminfo, shell integration, themes) live in the
        // vendored ghostty build. Required before ghostty_init.
        if getenv("GHOSTTY_RESOURCES_DIR") == nil {
            var candidates: [URL] = []
            // App bundle: ntty.app/Contents/Resources/ghostty (terminfo sits
            // adjacent, which is what the core expects).
            if let bundled = Bundle.main.resourceURL?.appendingPathComponent("ghostty") {
                candidates.append(bundled)
            }
            // Dev fallback: the vendored build in the repo.
            let root = URL(fileURLWithPath: #filePath) // .../Sources/ntty/GhosttyRuntime.swift
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            candidates.append(root.appendingPathComponent("vendor/ghostty/zig-out/share/ghostty"))

            for url in candidates where FileManager.default.fileExists(atPath: url.path) {
                setenv("GHOSTTY_RESOURCES_DIR", url.path, 1)
                break
            }
        }

        guard ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv) == GHOSTTY_SUCCESS else {
            fatalError("ghostty_init failed")
        }

        // Config: ~/.config/ntty/config in ghostty syntax, nothing else.
        guard let cfg = ghostty_config_new() else { fatalError("config_new failed") }
        let path = NSString(string: "~/.config/ntty/config").expandingTildeInPath
        if FileManager.default.fileExists(atPath: path) {
            ghostty_config_load_file(cfg, path)
        }
        ghostty_config_finalize(cfg)
        let diagCount = ghostty_config_diagnostics_count(cfg)
        for i in 0..<diagCount {
            let diag = ghostty_config_get_diagnostic(cfg, i)
            if let msg = diag.message {
                FileHandle.standardError.write("config: \(String(cString: msg))\n".data(using: .utf8)!)
            }
        }
        self.config = cfg
        self.windowStepResize = Self.boolConfig(cfg, key: "window-step-resize", default: false)

        var runtime = ghostty_runtime_config_s(
            userdata: nil,
            supports_selection_clipboard: false,
            wakeup_cb: { _ in GhosttyRuntime.onWakeup() },
            action_cb: { app, target, action in GhosttyRuntime.onAction(app, target: target, action: action) },
            read_clipboard_cb: { ud, loc, state in GhosttyRuntime.onReadClipboard(ud, location: loc, state: state) },
            confirm_read_clipboard_cb: { ud, str, state, req in GhosttyRuntime.onConfirmReadClipboard(ud, string: str, state: state, request: req) },
            write_clipboard_cb: { ud, loc, content, len, confirm in GhosttyRuntime.onWriteClipboard(ud, location: loc, content: content, len: len, confirm: confirm) },
            close_surface_cb: { ud, alive in GhosttyRuntime.onCloseSurface(ud, processAlive: alive) }
        )
        guard let app = ghostty_app_new(&runtime, cfg) else {
            fatalError("ghostty_app_new failed")
        }
        self.app = app
    }

    /// background-opacity from config (1 = fully opaque).
    var backgroundOpacity: Double {
        var v: Double = 1
        let key = "background-opacity"
        _ = ghostty_config_get(config, &v, key, UInt(key.utf8.count))
        return v
    }

    /// window-decoration from config; "none"/"false" hides the titlebar.
    var windowDecoration: Bool {
        var v: UnsafePointer<CChar>? = nil
        let key = "window-decoration"
        guard ghostty_config_get(config, &v, key, UInt(key.utf8.count)), let v else { return true }
        switch String(cString: v) {
        case "none", "false": return false
        default: return true
        }
    }

    /// window-step-resize: only snap resize to cell grid when enabled
    /// (ghostty default is false; snapping also breaks system Fill/zoom).
    /// Read once at startup: consulted on every CELL_SIZE action.
    let windowStepResize: Bool

    private static func boolConfig(
        _ config: ghostty_config_t,
        key: String,
        default value: Bool
    ) -> Bool {
        var v = value
        _ = ghostty_config_get(config, &v, key, UInt(key.utf8.count))
        return v
    }

    func tick() {
        ghostty_app_tick(app)
    }

    func setAppFocus(_ focused: Bool) {
        ghostty_app_set_focus(app, focused)
    }

    // MARK: - Helpers

    private static func view(fromSurfaceUserdata ud: UnsafeMutableRawPointer?) -> SurfaceView? {
        guard let ud else { return nil }
        return Unmanaged<SurfaceView>.fromOpaque(ud).takeUnretainedValue()
    }

    private static func view(fromTarget target: ghostty_target_s) -> SurfaceView? {
        guard target.tag == GHOSTTY_TARGET_SURFACE,
              let surface = target.target.surface,
              let ud = ghostty_surface_userdata(surface) else { return nil }
        return Unmanaged<SurfaceView>.fromOpaque(ud).takeUnretainedValue()
    }

    static func spawnNewInstance() {
        let url = Bundle.main.bundleURL
        if url.pathExtension == "app" {
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        } else {
            // Dev fallback: bare binary run via swift build.
            let proc = Process()
            proc.executableURL = Bundle.main.executableURL
            try? proc.run()
        }
    }

    // MARK: - Callbacks

    private static func onWakeup() {
        DispatchQueue.main.async { GhosttyRuntime.shared.tick() }
    }

    private static func onAction(
        _ app: ghostty_app_t?,
        target: ghostty_target_s,
        action: ghostty_action_s
    ) -> Bool {
        switch action.tag {
        case GHOSTTY_ACTION_RENDER:
            guard target.tag == GHOSTTY_TARGET_SURFACE, let surface = target.target.surface else { return false }
            ghostty_surface_draw(surface)
            return true

        case GHOSTTY_ACTION_RELOAD_CONFIG:
            // Only soft reloads (light/dark switch); config file is read once.
            guard action.action.reload_config.soft,
                  target.tag == GHOSTTY_TARGET_SURFACE, let surface = target.target.surface else { return false }
            ghostty_surface_update_config(surface, GhosttyRuntime.shared.config)
            return true

        case GHOSTTY_ACTION_SET_TITLE:
            guard let view = view(fromTarget: target), let cTitle = action.action.set_title.title else { return false }
            let title = String(cString: cTitle)
            DispatchQueue.main.async { view.window?.title = title }
            return true

        case GHOSTTY_ACTION_CELL_SIZE:
            let size = action.action.cell_size
            guard let view = view(fromTarget: target) else { return false }
            DispatchQueue.main.async {
                let scale = view.window?.backingScaleFactor ?? 2
                let points = NSSize(width: CGFloat(size.width) / scale, height: CGFloat(size.height) / scale)
                GhosttyRuntime.shared.cellSize = points
                if GhosttyRuntime.shared.windowStepResize {
                    view.window?.contentResizeIncrements = points
                }
            }
            return true

        case GHOSTTY_ACTION_INITIAL_SIZE:
            let size = action.action.initial_size
            guard let view = view(fromTarget: target) else { return false }
            // Reported in points; core already accounts for content scale.
            DispatchQueue.main.async {
                guard let window = view.window else { return }
                window.setContentSize(NSSize(width: CGFloat(size.width), height: CGFloat(size.height)))
                window.center()
            }
            return true

        case GHOSTTY_ACTION_MOUSE_SHAPE:
            guard let view = view(fromTarget: target) else { return false }
            let shape = action.action.mouse_shape
            DispatchQueue.main.async { view.setMouseShape(shape) }
            return true

        case GHOSTTY_ACTION_MOUSE_VISIBILITY:
            return true // ignore for now

        case GHOSTTY_ACTION_TOGGLE_FULLSCREEN:
            guard let view = view(fromTarget: target) else { return false }
            DispatchQueue.main.async { view.window?.toggleFullScreen(nil) }
            return true

        case GHOSTTY_ACTION_TOGGLE_MAXIMIZE:
            guard let view = view(fromTarget: target) else { return false }
            DispatchQueue.main.async { view.window?.zoom(nil) }
            return true

        case GHOSTTY_ACTION_NEW_WINDOW, GHOSTTY_ACTION_NEW_TAB:
            // Single window per process by design: a new terminal is a new
            // ntty instance, st-style.
            DispatchQueue.main.async { GhosttyRuntime.spawnNewInstance() }
            return true

        case GHOSTTY_ACTION_RING_BELL:
            DispatchQueue.main.async { NSSound.beep() }
            return true

        case GHOSTTY_ACTION_QUIT, GHOSTTY_ACTION_CLOSE_WINDOW, GHOSTTY_ACTION_CLOSE_TAB:
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return true

        default:
            return false
        }
    }

    private static func onReadClipboard(
        _ ud: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        state: UnsafeMutableRawPointer?
    ) -> Bool {
        guard let view = view(fromSurfaceUserdata: ud), let surface = view.surface else { return false }
        guard let str = NSPasteboard.general.string(forType: .string) else { return false }
        // confirmed=false: core may still ask via confirm_read (paste protection / OSC 52).
        str.withCString { ptr in
            ghostty_surface_complete_clipboard_request(surface, ptr, state, false)
        }
        return true
    }

    private static func onConfirmReadClipboard(
        _ ud: UnsafeMutableRawPointer?,
        string: UnsafePointer<CChar>?,
        state: UnsafeMutableRawPointer?,
        request: ghostty_clipboard_request_e
    ) {
        // C string is only valid for this call; copy before hopping threads.
        let contents = string.map { String(cString: $0) } ?? ""
        guard let view = view(fromSurfaceUserdata: ud), let surface = view.surface else { return }

        DispatchQueue.main.async {
            let allowed = presentClipboardConfirm(contents: contents, request: request)
            // Always complete with confirmed=true so the ask is not re-armed;
            // deny sends empty data (Ghostty AppKit behavior).
            let result = allowed ? contents : ""
            result.withCString { ptr in
                ghostty_surface_complete_clipboard_request(surface, ptr, state, true)
            }
        }
    }

    private static func onWriteClipboard(
        _ ud: UnsafeMutableRawPointer?,
        location: ghostty_clipboard_e,
        content: UnsafePointer<ghostty_clipboard_content_s>?,
        len: Int,
        confirm: Bool
    ) {
        guard let content, len > 0 else { return }
        var text: String?
        for i in 0..<len {
            let item = content[i]
            guard let mime = item.mime, let data = item.data else { continue }
            if String(cString: mime) == "text/plain" {
                text = String(cString: data)
                break
            }
        }
        guard let text else { return }

        DispatchQueue.main.async {
            if confirm {
                guard presentClipboardConfirm(
                    contents: text,
                    request: GHOSTTY_CLIPBOARD_REQUEST_OSC_52_WRITE
                ) else { return }
            }
            writePasteboard(text)
        }
    }

    private static func writePasteboard(_ text: String) {
        NSPasteboard.general.declareTypes([.string], owner: nil)
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// NSAlert confirm for paste protection / OSC 52. Returns true if allowed.
    private static func presentClipboardConfirm(
        contents: String,
        request: ghostty_clipboard_request_e
    ) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        let preview = clipboardPreview(contents)

        switch request {
        case GHOSTTY_CLIPBOARD_REQUEST_PASTE:
            alert.messageText = "Confirm paste?"
            alert.informativeText =
                "The pasted content may contain commands that would be executed.\n\n\(preview)"
            alert.addButton(withTitle: "Paste")
            alert.addButton(withTitle: "Cancel")
        case GHOSTTY_CLIPBOARD_REQUEST_OSC_52_READ:
            alert.messageText = "Allow clipboard read?"
            alert.informativeText =
                "A program in the terminal is trying to read the clipboard.\n\n\(preview)"
            alert.addButton(withTitle: "Allow")
            alert.addButton(withTitle: "Deny")
        case GHOSTTY_CLIPBOARD_REQUEST_OSC_52_WRITE:
            alert.messageText = "Allow clipboard write?"
            alert.informativeText =
                "A program in the terminal is trying to write the clipboard.\n\n\(preview)"
            alert.addButton(withTitle: "Allow")
            alert.addButton(withTitle: "Deny")
        default:
            alert.messageText = "Confirm clipboard action?"
            alert.informativeText = preview
            alert.addButton(withTitle: "Allow")
            alert.addButton(withTitle: "Deny")
        }

        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func clipboardPreview(_ text: String, limit: Int = 500) -> String {
        guard text.count > limit else { return text }
        let end = text.index(text.startIndex, offsetBy: limit)
        return String(text[..<end]) + "\n…"
    }

    private static func onCloseSurface(_ ud: UnsafeMutableRawPointer?, processAlive: Bool) {
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
