// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

/// Types text at a Mac as the keyboard in front of it would, modifier keys included.
///
/// A Mac finds the key for a keysym by itself and marks the key event with the modifiers it takes,
/// but posts no events for the modifier keys. A text field needs no more. An app that passes key
/// codes on, such as Screen Sharing on that Mac or a virtual machine, sees the 1 key without a Shift
/// key, and types "1" for "!".
///
/// A modifier that turns out wrong does no harm on the Mac itself, which goes by the keysym.
///
/// Other servers get Shift around capitals only: they press a Shift of their own for a capital that
/// comes without one, and a KDE Plasma desktop behind TigerVNC can leave it down.
public enum MacTyping {
    /// One key going down or up.
    public struct Stroke: Sendable, Hashable {
        public var keysym: UInt32
        /// The virtual key code of the key that types the character, where there is one.
        public var keyCode: UInt16?
        public var isDown: Bool
    }

    /// The strokes that type `text`.
    ///
    /// - Parameters:
    ///   - layout: The Mac's keyboard layout. Of one that is not known, `nil`, only that a capital
    ///     letter takes Shift is taken for granted.
    ///   - style: How the server reads keysyms. Of a server that is not a Mac, the layout is not known.
    ///   - held: The keysyms already down, whose modifiers are neither pressed again nor let go.
    public static func strokes(
        for text: String, layout: MacKeyMap?, style: X11Keysym.ModifierStyle = .mac, held: some Collection<UInt32>
    ) -> [Stroke] {
        let isShiftHeld = held.contains(X11Keysym.shiftLeft) || held.contains(X11Keysym.shiftRight)
        let isOptionHeld = held.contains(X11Keysym.metaLeft) || held.contains(X11Keysym.metaRight)
        var strokes: [Stroke] = []
        var pressed: [UInt32] = []
        for character in text {
            let key = layout?.stroke(typing: character)
            let needed = key?.modifiers ?? (layout == nil && isCapital(character) ? .leftShift : [])
            var wanted: [UInt32] = []
            if needed.hasOption, !isOptionHeld { wanted.append(X11Keysym.metaLeft) }
            if needed.hasShift, !isShiftHeld { wanted.append(X11Keysym.shiftLeft) }
            // A run of characters that need the same modifiers is typed with them held throughout.
            for keysym in pressed.reversed() where !wanted.contains(keysym) { strokes.append(Stroke(keysym: keysym, isDown: false)) }
            for keysym in wanted where !pressed.contains(keysym) { strokes.append(Stroke(keysym: keysym, isDown: true)) }
            pressed = wanted
            for keysym in X11Keysym.keysyms(for: character, style: style) {
                strokes.append(Stroke(keysym: keysym, keyCode: key?.keyCode, isDown: true))
                strokes.append(Stroke(keysym: keysym, keyCode: key?.keyCode, isDown: false))
            }
        }
        for keysym in pressed.reversed() { strokes.append(Stroke(keysym: keysym, isDown: false)) }
        return strokes
    }

    private static func isCapital(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && character.isUppercase && character.lowercased() != String(character)
    }
}
