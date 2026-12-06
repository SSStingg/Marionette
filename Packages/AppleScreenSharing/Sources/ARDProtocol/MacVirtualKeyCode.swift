// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

public import RemoteDesktopCore

/// macOS virtual key codes (HIToolbox `kVK_*`) for physical keys.
///
/// Sent inside ``EncryptedInputEvent`` (`0x10`) key blocks so `ScreensharingAgent` posts the
/// physical key with the held modifier flags intact rather than stripping Option and Shift on
/// printable keys.
public enum MacVirtualKeyCode {
    /// Standard Apple ANSI keyboard type (`kKeyboardANSI`), carried beside a virtual key code in
    /// ``EncryptedInputEvent`` blocks.
    public static let ansiKeyboardType: UInt16 = 0x28

    /// The code of the key at this position, or `nil` for one that a Mac's keyboard does not have.
    ///
    /// Help (Insert) is left out, as `ScreensharingAgent` drops its code, and so is Caps Lock, which
    /// the Mac takes by its keysym.
    public static func forKey(_ key: KeyCode) -> UInt16? {
        table[key]
    }

    /// The key to press at a Mac with this keyboard layout for a key pressed here, or `nil` when no
    /// key there does the same and the character has to be sent by itself.
    ///
    /// The Mac's layout gives a key code its meaning, and the keyboard here may have another. So the
    /// key that types the same there, with the modifiers that are held, is pressed: the one at the
    /// same position if it does. A dead key is matched by its accent.
    ///
    /// In a shortcut the character without modifiers counts. The position decides where the Mac's
    /// layout does not have it (⌘ with a Cyrillic letter), and on a layout that is not known, `nil`,
    /// as in Screen Sharing.
    public static func forEvent(_ event: KeyEvent, on layout: MacKeyMap?) -> UInt16? {
        guard let key = event.key, let position = table[key] else { return nil }
        guard let layout, !isOnKeypad(key) else { return position }
        var held = event.modifiers
        var isDead = false
        var typed = event.characters
        if held.hasCommand || held.hasControl || typed == nil && held.hasOption {
            // What Option makes of the key is left to the Mac.
            held.subtract(.option)
            typed = held.hasShift ? event.charactersIgnoringModifiers?.uppercased() : event.charactersIgnoringModifiers?.lowercased()
        } else if typed == nil {
            typed = event.charactersIgnoringModifiers
            isDead = true
        } else {
            return layout.key(typing: typed!, with: held, preferring: position)
        }
        guard let typed, typed.count == 1 else { return position }
        if let code = layout.key(typing: typed, with: held, isDead: isDead, preferring: position) { return code }
        return isDead || layout.stroke(typing: Character(typed)) == nil ? position : nil
    }

    private static func isOnKeypad(_ key: KeyCode) -> Bool {
        (KeyCode.keypadNumLock.rawValue...KeyCode.keypadPeriod.rawValue).contains(key.rawValue) || key == .keypadEqual
    }

    private static let table: [KeyCode: UInt16] = [
        // Letters
        .a: 0x00, .s: 0x01, .d: 0x02, .f: 0x03, .h: 0x04, .g: 0x05,
        .z: 0x06, .x: 0x07, .c: 0x08, .v: 0x09, .b: 0x0B, .q: 0x0C,
        .w: 0x0D, .e: 0x0E, .r: 0x0F, .y: 0x10, .t: 0x11, .o: 0x1F,
        .u: 0x20, .i: 0x22, .p: 0x23, .l: 0x25, .j: 0x26, .k: 0x28,
        .n: 0x2D, .m: 0x2E,

        // Number row
        .digit1: 0x12, .digit2: 0x13, .digit3: 0x14, .digit4: 0x15, .digit6: 0x16,
        .digit5: 0x17, .digit9: 0x19, .digit7: 0x1A, .digit8: 0x1C, .digit0: 0x1D,

        // Editing, punctuation and whitespace
        .equal: 0x18, .hyphen: 0x1B, .closeBracket: 0x1E, .openBracket: 0x21,
        .returnOrEnter: 0x24, .quote: 0x27, .semicolon: 0x29, .backslash: 0x2A,
        .nonUSPound: 0x2A, .comma: 0x2B, .slash: 0x2C, .period: 0x2F,
        .tab: 0x30, .space: 0x31, .graveAccent: 0x32, .deleteBackward: 0x33,
        .escape: 0x35, .nonUSBackslash: 0x0A,

        // On a Japanese keyboard: _, ¥, かな and 英数
        KeyCode(rawValue: 0x87): 0x5E, KeyCode(rawValue: 0x89): 0x5D, KeyCode(rawValue: 0x90): 0x68, KeyCode(rawValue: 0x91): 0x66,

        // Modifiers
        .rightCommand: 0x36, .leftCommand: 0x37, .leftShift: 0x38,
        .leftOption: 0x3A, .leftControl: 0x3B, .rightShift: 0x3C,
        .rightOption: 0x3D, .rightControl: 0x3E,

        // Function keys
        .f1: 0x7A, .f2: 0x78, .f3: 0x63, .f4: 0x76, .f5: 0x60,
        .f6: 0x61, .f7: 0x62, .f8: 0x64, .f9: 0x65, .f10: 0x6D,
        .f11: 0x67, .f12: 0x6F, .f13: 0x69, .f14: 0x6B, .f15: 0x71,
        .f16: 0x6A, .f17: 0x40, .f18: 0x4F, .f19: 0x50, .f20: 0x5A,

        // Navigation and contextual menu
        .application: 0x6E, .home: 0x73, .pageUp: 0x74, .deleteForward: 0x75,
        .end: 0x77, .pageDown: 0x79, .leftArrow: 0x7B, .rightArrow: 0x7C,
        .downArrow: 0x7D, .upArrow: 0x7E,

        // Keypad
        .keypadPeriod: 0x41, .keypadAsterisk: 0x43, .keypadPlus: 0x45,
        .keypadNumLock: 0x47, .keypadSlash: 0x4B, .keypadEnter: 0x4C,
        .keypadHyphen: 0x4E, .keypadEqual: 0x51,
        .keypad0: 0x52, .keypad1: 0x53, .keypad2: 0x54, .keypad3: 0x55, .keypad4: 0x56,
        .keypad5: 0x57, .keypad6: 0x58, .keypad7: 0x59, .keypad8: 0x5B, .keypad9: 0x5C,
    ]
}
