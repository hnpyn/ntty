import AppKit
import Carbon.HIToolbox
import CGhostty

final class SurfaceView: NSView {
    private(set) var surface: ghostty_surface_t?

    /// Accumulates text committed by the IME during a keyDown's
    /// interpretKeyEvents call. Non-nil only while inside keyDown.
    var keyTextAccumulator: [String]? = nil

    /// Marked (preedit) text from the IME.
    var markedText = NSMutableAttributedString()

    /// Last preedit string synced to the core, to avoid redundant calls.
    private var lastPreedit: String? = nil

    private var trackingArea: NSTrackingArea? = nil

    override var acceptsFirstResponder: Bool { true }

    /// With a hidden titlebar the whole window is this view; never let a
    /// drag move the window instead of selecting text.
    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        wantsLayer = true

        var cfg = ghostty_surface_config_new()
        cfg.platform_tag = GHOSTTY_PLATFORM_MACOS
        cfg.platform = ghostty_platform_u(macos: ghostty_platform_macos_s(
            nsview: Unmanaged.passUnretained(self).toOpaque()
        ))
        cfg.userdata = Unmanaged.passUnretained(self).toOpaque()
        cfg.scale_factor = Double(NSScreen.main?.backingScaleFactor ?? 2.0)

        guard let surface = ghostty_surface_new(GhosttyRuntime.shared.app, &cfg) else {
            fatalError("ghostty_surface_new failed")
        }
        self.surface = surface
        updateColorScheme()
    }

    required init?(coder: NSCoder) { fatalError("unsupported") }

    deinit {
        if let surface { ghostty_surface_free(surface) }
    }

    // MARK: - Layout / display

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.makeFirstResponder(self)
        updateDisplayID()
        updateScale()
        updateSurfaceSize()
    }

    func updateDisplayID() {
        guard let surface,
              let screen = window?.screen,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return
        }
        ghostty_surface_set_display_id(surface, number.uint32Value)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateSurfaceSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let window {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contentsScale = window.backingScaleFactor
            CATransaction.commit()
        }
        updateScale()
        updateSurfaceSize()
    }

    private func updateScale() {
        guard let surface, frame.width > 0, frame.height > 0 else { return }
        let fb = convertToBacking(frame)
        ghostty_surface_set_content_scale(surface, fb.width / frame.width, fb.height / frame.height)
    }

    private func updateSurfaceSize() {
        guard let surface else { return }
        let scaled = convertToBacking(bounds.size)
        guard scaled.width > 0, scaled.height > 0 else { return }
        ghostty_surface_set_size(surface, UInt32(scaled.width), UInt32(scaled.height))
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColorScheme()
    }

    private func updateColorScheme() {
        guard let surface else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ghostty_surface_set_color_scheme(surface, dark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT)
    }

    override func updateTrackingAreas() {
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .inVisibleRect, .activeAlways],
            owner: self
        )
        trackingArea = area
        addTrackingArea(area)
        super.updateTrackingAreas()
    }

    // MARK: - Focus

    /// Single entry point for focus changes: propagates to both the ghostty
    /// surface and the app (IME/focus state lives in both).
    func setFocused(_ focused: Bool) {
        guard let surface else { return }
        ghostty_surface_set_focus(surface, focused)
        GhosttyRuntime.shared.setAppFocus(focused)
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result { setFocused(true) }
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result { setFocused(false) }
        return result
    }

    // MARK: - Mouse shape

    func setMouseShape(_ shape: ghostty_action_mouse_shape_e) {
        let cursor: NSCursor
        switch shape {
        case GHOSTTY_MOUSE_SHAPE_TEXT: cursor = .iBeam
        case GHOSTTY_MOUSE_SHAPE_POINTER: cursor = .pointingHand
        case GHOSTTY_MOUSE_SHAPE_GRAB: cursor = .openHand
        case GHOSTTY_MOUSE_SHAPE_GRABBING: cursor = .closedHand
        case GHOSTTY_MOUSE_SHAPE_CROSSHAIR: cursor = .crosshair
        case GHOSTTY_MOUSE_SHAPE_NOT_ALLOWED: cursor = .operationNotAllowed
        case GHOSTTY_MOUSE_SHAPE_VERTICAL_TEXT: cursor = .iBeamCursorForVerticalLayout
        default: cursor = .arrow
        }
        cursor.set()
    }

    // MARK: - Mouse input

    override func mouseDown(with event: NSEvent) {
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_LEFT, event.modifierFlags.ghosttyMods)
    }

    override func mouseUp(with event: NSEvent) {
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_LEFT, event.modifierFlags.ghosttyMods)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_RIGHT, event.modifierFlags.ghosttyMods)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let surface else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_RIGHT, event.modifierFlags.ghosttyMods)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard let surface, event.buttonNumber == 2 else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_MIDDLE, event.modifierFlags.ghosttyMods)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard let surface, event.buttonNumber == 2 else { return }
        _ = ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_MIDDLE, event.modifierFlags.ghosttyMods)
    }

    private func sendMousePos(_ event: NSEvent) {
        guard let surface else { return }
        let pos = convert(event.locationInWindow, from: nil)
        ghostty_surface_mouse_pos(surface, pos.x, frame.height - pos.y, event.modifierFlags.ghosttyMods)
    }

    override func mouseMoved(with event: NSEvent) { sendMousePos(event) }
    override func mouseDragged(with event: NSEvent) { sendMousePos(event) }
    override func rightMouseDragged(with event: NSEvent) { sendMousePos(event) }
    override func otherMouseDragged(with event: NSEvent) { sendMousePos(event) }

    override func mouseEntered(with event: NSEvent) {
        // Reset position after mouseExited's (-1, -1); hover/link state
        // depends on the cursor being inside the viewport again.
        sendMousePos(event)
    }

    override func mouseExited(with event: NSEvent) {
        guard let surface else { return }
        // Drags keep delivering mouseDragged outside the view; don't clear.
        if NSEvent.pressedMouseButtons != 0 { return }
        // Negative position indicates the mouse left the surface.
        ghostty_surface_mouse_pos(surface, -1, -1, event.modifierFlags.ghosttyMods)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let surface else { return }
        var x = event.scrollingDeltaX
        var y = event.scrollingDeltaY
        let precision = event.hasPreciseScrollingDeltas
        // Trackpad deltas arrive in fine sub-point steps; scale them up so
        // scroll speed matches ghostty's expected input range.
        if precision {
            x *= 2
            y *= 2
        }

        // ScrollMods packed struct: bit 0 = precision, bits 1-3 = momentum.
        var scrollMods: Int32 = 0
        if precision { scrollMods |= 1 }
        let momentum: ghostty_input_mouse_momentum_e
        switch event.momentumPhase {
        case .began: momentum = GHOSTTY_MOUSE_MOMENTUM_BEGAN
        case .stationary: momentum = GHOSTTY_MOUSE_MOMENTUM_STATIONARY
        case .changed: momentum = GHOSTTY_MOUSE_MOMENTUM_CHANGED
        case .ended: momentum = GHOSTTY_MOUSE_MOMENTUM_ENDED
        case .cancelled: momentum = GHOSTTY_MOUSE_MOMENTUM_CANCELLED
        case .mayBegin: momentum = GHOSTTY_MOUSE_MOMENTUM_MAY_BEGIN
        default: momentum = GHOSTTY_MOUSE_MOMENTUM_NONE
        }
        scrollMods |= Int32(momentum.rawValue) << 1

        ghostty_surface_mouse_scroll(surface, x, y, scrollMods)
    }

    // MARK: - Keyboard input

    override func keyDown(with event: NSEvent) {
        guard let surface else { return }

        // Translation mods handle option-as-alt configs.
        let translationModsGhostty = InputMods.eventFlags(
            from: ghostty_surface_key_translation_mods(surface, event.modifierFlags.ghosttyMods)
        )
        var translationMods = event.modifierFlags
        for flag in [NSEvent.ModifierFlags.shift, .control, .option, .command] {
            if translationModsGhostty.contains(flag) {
                translationMods.insert(flag)
            } else {
                translationMods.remove(flag)
            }
        }

        let translationEvent: NSEvent
        if translationMods == event.modifierFlags {
            translationEvent = event
        } else {
            translationEvent = NSEvent.keyEvent(
                with: event.type,
                location: event.locationInWindow,
                modifierFlags: translationMods,
                timestamp: event.timestamp,
                windowNumber: event.windowNumber,
                context: nil,
                characters: event.characters(byApplyingModifiers: translationMods) ?? "",
                charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                isARepeat: event.isARepeat,
                keyCode: event.keyCode
            ) ?? event
        }

        let action = event.isARepeat ? GHOSTTY_ACTION_REPEAT : GHOSTTY_ACTION_PRESS

        keyTextAccumulator = []
        defer { keyTextAccumulator = nil }

        let markedTextBefore = markedText.length > 0

        interpretKeyEvents([translationEvent])

        syncPreedit(clearWhenEmpty: markedTextBefore)

        let composing = markedText.length > 0 || markedTextBefore

        if let list = keyTextAccumulator, !list.isEmpty {
            // IME committed text (either normal typing or preedit commit).
            for text in list {
                if markedTextBefore {
                    // Text committed out of a preedit session: send as pure
                    // text, no key encoding.
                    sendCommittedText(text, action: action)
                } else {
                    _ = keyAction(action, event: event, translationEvent: translationEvent, text: text)
                }
            }
        } else {
            _ = keyAction(
                action,
                event: event,
                translationEvent: translationEvent,
                text: composing ? nil : translationEvent.ghosttyCharacters,
                composing: composing
            )
        }
    }

    override func keyUp(with event: NSEvent) {
        _ = keyAction(GHOSTTY_ACTION_RELEASE, event: event)
    }

    override func flagsChanged(with event: NSEvent) {
        let mod: UInt32
        switch Int(event.keyCode) {
        case kVK_CapsLock: mod = GHOSTTY_MODS_CAPS.rawValue
        case kVK_Shift, kVK_RightShift: mod = GHOSTTY_MODS_SHIFT.rawValue
        case kVK_Control, kVK_RightControl: mod = GHOSTTY_MODS_CTRL.rawValue
        case kVK_Option, kVK_RightOption: mod = GHOSTTY_MODS_ALT.rawValue
        case kVK_Command, kVK_RightCommand: mod = GHOSTTY_MODS_SUPER.rawValue
        default: return
        }
        if hasMarkedText() { return }

        let mods = event.modifierFlags.ghosttyMods
        var action = GHOSTTY_ACTION_RELEASE
        if mods.rawValue & mod != 0 {
            let sidePressed: Bool
            switch Int(event.keyCode) {
            case kVK_RightShift: sidePressed = event.modifierFlags.rawValue & NX_DEVICERSHIFTKEYMASK != 0
            case kVK_RightControl: sidePressed = event.modifierFlags.rawValue & NX_DEVICERCTLKEYMASK != 0
            case kVK_RightOption: sidePressed = event.modifierFlags.rawValue & NX_DEVICERALTKEYMASK != 0
            case kVK_RightCommand: sidePressed = event.modifierFlags.rawValue & NX_DEVICERCMDKEYMASK != 0
            default: sidePressed = true
            }
            if sidePressed { action = GHOSTTY_ACTION_PRESS }
        }
        _ = keyAction(action, event: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // AppKit asks here first for menu key equivalents (⌘/⌃ combos).
        // Only consume the event when it matches a Ghostty keybind; otherwise
        // return false so system/menu shortcuts (⌘H, ⌘M, ⌘W, ⌘Q, …) work.
        guard event.type == .keyDown else { return false }
        guard let window, window.isKeyWindow, window.firstResponder === self else { return false }
        guard let surface else { return false }

        // fn-modified combos are system window shortcuts (fn+ctrl+f
        // fullscreen, fn+ctrl+arrows tiling): let AppKit have them.
        if event.modifierFlags.contains(.function) {
            return false
        }

        var keyEv = ghostty_input_key_s()
        keyEv.action = GHOSTTY_ACTION_PRESS
        keyEv.keycode = UInt32(event.keyCode)
        keyEv.composing = false
        keyEv.mods = event.modifierFlags.ghosttyMods
        keyEv.consumed_mods = event.modifierFlags.subtracting([.control, .command]).ghosttyMods
        keyEv.unshifted_codepoint = 0
        if let chars = event.characters(byApplyingModifiers: []),
           let cp = chars.unicodeScalars.first {
            keyEv.unshifted_codepoint = cp.value
        }

        var flags = ghostty_binding_flags_e(0)
        let isBinding = (event.characters ?? "").withCString { ptr in
            keyEv.text = ptr
            return ghostty_surface_key_is_binding(surface, keyEv, &flags)
        }
        guard isBinding else { return false }

        keyDown(with: event)
        return true
    }

    private func keyAction(
        _ action: ghostty_input_action_e,
        event: NSEvent,
        translationEvent: NSEvent? = nil,
        text: String? = nil,
        composing: Bool = false
    ) -> Bool {
        guard let surface else { return false }

        var keyEv = ghostty_input_key_s()
        keyEv.action = action
        keyEv.keycode = UInt32(event.keyCode)
        keyEv.composing = composing
        keyEv.mods = event.modifierFlags.ghosttyMods
        keyEv.consumed_mods = (translationEvent?.modifierFlags ?? event.modifierFlags)
            .subtracting([.control, .command]).ghosttyMods
        keyEv.unshifted_codepoint = 0
        if event.type == .keyDown || event.type == .keyUp {
            if let chars = event.characters(byApplyingModifiers: []),
               let cp = chars.unicodeScalars.first {
                keyEv.unshifted_codepoint = cp.value
            }
        }

        // Only pass text through when it's not a bare control character;
        // ghostty's key encoder handles control encoding itself.
        if let text, !text.isEmpty, let first = text.utf8.first, first >= 0x20 {
            return text.withCString { ptr in
                keyEv.text = ptr
                return ghostty_surface_key(surface, keyEv)
            }
        }
        return ghostty_surface_key(surface, keyEv)
    }

    private func sendCommittedText(_ text: String, action: ghostty_input_action_e) {
        guard let surface, !text.isEmpty else { return }
        var keyEv = ghostty_input_key_s()
        keyEv.action = action
        keyEv.keycode = 0
        keyEv.composing = false
        keyEv.mods = GHOSTTY_MODS_NONE
        keyEv.consumed_mods = GHOSTTY_MODS_NONE
        keyEv.unshifted_codepoint = 0
        _ = text.withCString { ptr in
            keyEv.text = ptr
            return ghostty_surface_key(surface, keyEv)
        }
    }

    /// Sync preedit state to the core.
    func syncPreedit(clearWhenEmpty: Bool) {
        guard let surface else { return }
        if markedText.length > 0 {
            let str = markedText.string
            if str != lastPreedit {
                lastPreedit = str
                str.withCString { ptr in
                    ghostty_surface_preedit(surface, ptr, UInt(strlen(ptr)))
                }
            }
        } else if clearWhenEmpty || lastPreedit != nil {
            lastPreedit = nil
            ghostty_surface_preedit(surface, nil, 0)
        }
    }
}

