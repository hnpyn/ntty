import AppKit
import CGhostty

// MARK: - NSTextInputClient

extension SurfaceView: NSTextInputClient {
    func hasMarkedText() -> Bool { markedText.length > 0 }

    func markedRange() -> NSRange {
        guard markedText.length > 0 else { return NSRange() }
        return NSRange(0...(markedText.length - 1))
    }

    func selectedRange() -> NSRange { NSRange() }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        switch string {
        case let v as NSAttributedString:
            markedText = NSMutableAttributedString(attributedString: v)
        case let v as String:
            markedText = NSMutableAttributedString(string: v)
        default:
            break
        }
        // If we're not inside a keyDown (e.g. IME palette input), sync now.
        if keyTextAccumulator == nil { syncPreedit(clearWhenEmpty: false) }
    }

    func unmarkText() {
        if markedText.length > 0 {
            markedText.mutableString.setString("")
            if keyTextAccumulator == nil { syncPreedit(clearWhenEmpty: true) }
        }
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    func characterIndex(for point: NSPoint) -> Int { 0 }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let surface, let window else { return .zero }
        var x: Double = 0, y: Double = 0, width: Double = 0, height: Double = 0
        ghostty_surface_ime_point(surface, &x, &y, &width, &height)
        // Ghostty coordinates are top-left origin in points; convert.
        let viewRect = NSRect(x: x, y: frame.height - y, width: width, height: height)
        let winRect = convert(viewRect, to: nil)
        return window.convertToScreen(winRect)
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text: String
        switch string {
        case let v as NSAttributedString: text = v.string
        case let v as String: text = v
        default: return
        }

        // Marked text is always cleared when text is inserted.
        markedText.mutableString.setString("")

        if keyTextAccumulator != nil {
            // Inside keyDown: accumulate, keyDown sends it with full key info.
            keyTextAccumulator?.append(text)
        } else if let surface {
            // Direct insertion (IME candidate click, dictation, etc.)
            syncPreedit(clearWhenEmpty: true)
            text.withCString { ptr in
                ghostty_surface_text(surface, ptr, UInt(strlen(ptr)))
            }
        }
    }

    override func doCommand(by selector: Selector) {
        // Do nothing: keyDown handles the raw event after interpretKeyEvents.
        // Implementing this prevents AppKit from beeping on unhandled keys.
    }
}

extension NSEvent {
    /// Text to attach to a ghostty key event, filtering control characters
    /// and function-key PUA codepoints (handled by ghostty's key encoder).
    var ghosttyCharacters: String? {
        guard let characters else { return nil }
        if characters.count == 1, let scalar = characters.unicodeScalars.first {
            if scalar.value < 0x20 {
                return self.characters(byApplyingModifiers: modifierFlags.subtracting(.control))
            }
            if scalar.value >= 0xF700 && scalar.value <= 0xF8FF {
                return nil
            }
        }
        return characters
    }
}
