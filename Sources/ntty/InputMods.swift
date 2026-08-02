import AppKit
import CGhostty

// Sided modifier device masks (IOKit NX_DEVICE*) are not exposed to Swift.
let NX_DEVICERSHIFTKEYMASK: UInt = 0x00000004
let NX_DEVICERCMDKEYMASK: UInt = 0x00000010
let NX_DEVICERALTKEYMASK: UInt = 0x00000040
let NX_DEVICERCTLKEYMASK: UInt = 0x00002000

enum InputMods {
    /// NSEvent modifier flags → ghostty mods, including right-side device
    /// masks.
    static func ghostty(from flags: NSEvent.ModifierFlags) -> ghostty_input_mods_e {
        var mods: UInt32 = GHOSTTY_MODS_NONE.rawValue
        if flags.contains(.shift) { mods |= GHOSTTY_MODS_SHIFT.rawValue }
        if flags.contains(.control) { mods |= GHOSTTY_MODS_CTRL.rawValue }
        if flags.contains(.option) { mods |= GHOSTTY_MODS_ALT.rawValue }
        if flags.contains(.command) { mods |= GHOSTTY_MODS_SUPER.rawValue }
        if flags.contains(.capsLock) { mods |= GHOSTTY_MODS_CAPS.rawValue }
        let raw = flags.rawValue
        if raw & NX_DEVICERSHIFTKEYMASK != 0 { mods |= GHOSTTY_MODS_SHIFT_RIGHT.rawValue }
        if raw & NX_DEVICERCTLKEYMASK != 0 { mods |= GHOSTTY_MODS_CTRL_RIGHT.rawValue }
        if raw & NX_DEVICERALTKEYMASK != 0 { mods |= GHOSTTY_MODS_ALT_RIGHT.rawValue }
        if raw & NX_DEVICERCMDKEYMASK != 0 { mods |= GHOSTTY_MODS_SUPER_RIGHT.rawValue }
        return ghostty_input_mods_e(mods)
    }

    /// Ghostty mods → NSEvent flags. Right-side bits are dropped (AppKit
    /// has no representation for them); used for key translation.
    static func eventFlags(from mods: ghostty_input_mods_e) -> NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags(rawValue: 0)
        if mods.rawValue & GHOSTTY_MODS_SHIFT.rawValue != 0 { flags.insert(.shift) }
        if mods.rawValue & GHOSTTY_MODS_CTRL.rawValue != 0 { flags.insert(.control) }
        if mods.rawValue & GHOSTTY_MODS_ALT.rawValue != 0 { flags.insert(.option) }
        if mods.rawValue & GHOSTTY_MODS_SUPER.rawValue != 0 { flags.insert(.command) }
        if mods.rawValue & GHOSTTY_MODS_CAPS.rawValue != 0 { flags.insert(.capsLock) }
        return flags
    }
}

extension NSEvent.ModifierFlags {
    /// Ghostty mods for these modifier flags.
    var ghosttyMods: ghostty_input_mods_e { InputMods.ghostty(from: self) }
}
