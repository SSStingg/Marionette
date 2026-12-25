// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

/// Types text at a Mac as the keyboard in front of it would, modifier keys included.
///
/// A Mac finds the key for a keysym by itself and marks the key event with the modifiers it takes,
/// but posts no events for the modifier keys. A text field needs no more. An app that passes key
/// codes on, such as Screen Sharing on that Mac or a virtual machine, sees the 1 key without a Shift
/// key, and types "1" for "!".
///
/// The modifier pressed is the one the Mac's own keyboard layout would need. A wrong one does no
/// harm on the Mac itself, which goes by the keysym.
public enum MacTyping {
    /// One key going down or up.
    public struct Stroke: Sendable, Hashable {
        public var keysym: UInt32
        public var isDown: Bool

        public init(keysym: UInt32, isDown: Bool) {
            self.keysym = keysym
            self.isDown = isDown
        }
    }

    /// The strokes that type `text`.
    ///
    /// - Parameters:
    ///   - inputSource: The Mac's input source identifier, or `nil` when it has not said; it is then
    ///     taken to be the US layout.
    ///   - held: The keysyms already down, whose modifiers are neither pressed again nor let go.
    public static func strokes(for text: String, inputSource: String?, held: some Collection<UInt32>) -> [Stroke] {
        let layout = Layout(inputSource: inputSource)
        let isShiftHeld = held.contains(X11Keysym.shiftLeft) || held.contains(X11Keysym.shiftRight)
        let isOptionHeld = held.contains(X11Keysym.metaLeft) || held.contains(X11Keysym.metaRight)
        var strokes: [Stroke] = []
        var pressed: [UInt32] = []
        for character in text {
            let needed = layout.modifiers(for: character)
            var wanted: [UInt32] = []
            if needed.hasOption, !isOptionHeld { wanted.append(X11Keysym.metaLeft) }
            if needed.hasShift, !isShiftHeld { wanted.append(X11Keysym.shiftLeft) }
            // A run of characters that need the same modifiers is typed with them held throughout.
            for keysym in pressed.reversed() where !wanted.contains(keysym) { strokes.append(Stroke(keysym: keysym, isDown: false)) }
            for keysym in wanted where !pressed.contains(keysym) { strokes.append(Stroke(keysym: keysym, isDown: true)) }
            pressed = wanted
            for keysym in X11Keysym.keysyms(for: character, style: .mac) {
                strokes.append(Stroke(keysym: keysym, isDown: true))
                strokes.append(Stroke(keysym: keysym, isDown: false))
            }
        }
        for keysym in pressed.reversed() { strokes.append(Stroke(keysym: keysym, isDown: false)) }
        return strokes
    }

    /// How much of the US layout a Mac's layout shares.
    enum Layout {
        /// Every character is typed as on the US layout.
        case us
        /// The ASCII characters are; those typed with Option are not.
        case usASCII
        /// Only that a capital letter takes Shift is known.
        case other

        init(inputSource: String?) {
            guard let inputSource else {
                self = .us
                return
            }
            let prefix = "com.apple.keylayout."
            guard inputSource.hasPrefix(prefix) else {
                // An input method types over the ABC layout, but a Mac used in Japanese often has a
                // JIS keyboard, whose symbols are on other keys whatever the layout is called.
                let isJapanese = inputSource.contains("Kotoeri") || inputSource.contains("Japanese")
                self = inputSource.hasPrefix("com.apple.inputmethod.") && !isJapanese ? .usASCII : .other
                return
            }
            let name = String(inputSource.dropFirst(prefix.count))
            self = Self.likeUS.contains(name) ? .us : Self.likeUSInASCII.contains(name) ? .usASCII : .other
        }

        // Found by comparing every layout of macOS with the US one, key by key, on an ANSI keyboard
        // (`UCKeyTranslate`).
        private static let likeUS: Set = [
            "US", "ABC", "Australian", "Brazilian", "Canadian", "Colemak", "Dvorak", "Dvorak-Left", "Dvorak-Right", "DVORAK-QWERTYCMD",
        ]
        private static let likeUSInASCII: Set = ["USExtended", "Dutch", "Turkish-QWERTY", "UnicodeHexInput"]

        func modifiers(for character: Character) -> KeyModifiers {
            if character.unicodeScalars.count == 1, character.isUppercase, character.lowercased() != String(character), character.isASCII || self == .other {
                return .leftShift
            }
            if self != .other, "~!@#$%^&*()_+{}|:\"<>?".contains(character) { return .leftShift }
            guard self == .us else { return [] }
            if "¡¢£¥©ª«¬®µ¶ºßåæç÷øœƒ˙˚Ωπ–‘“†•…™∂∆∑√∞∫≈≠≤≥".contains(character) { return .leftOption }
            if "¨¯°´·¸»¿ÁÂÅÆÇÍÎÏÒÓÔØÚıŒˆˇ˘˛˜˝—’‚”„‡‰‹›⁄€∏◊ﬁﬂ±".contains(character) { return [.leftShift, .leftOption] }
            return []
        }
    }
}
