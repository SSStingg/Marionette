// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What each key of a Mac types on one of macOS's keyboard layouts, on an ANSI keyboard.
public struct MacKeyMap: Sendable, Hashable {
    /// The key that types a character, by its virtual key code, and the modifiers held with it.
    public struct Stroke: Sendable, Hashable {
        public var keyCode: UInt16
        /// Left Shift and left Option, or neither.
        public var modifiers: KeyModifiers
    }

    private struct Key: Sendable, Hashable {
        var text: String
        /// Types nothing by itself: it puts `text`, an accent, on the letter that follows.
        var isDead: Bool
    }

    private static let layers: [KeyModifiers] = [[], .leftShift, .leftOption, [.leftShift, .leftOption]]

    /// By layer, then by virtual key code.
    private let keys: [[Key]]
    private let strokes: [Character: Stroke]

    /// The US layout, which most of the others share their ASCII keys with.
    public static let us = MacKeyMap(inputSource: "com.apple.keylayout.US")!

    /// - Parameter inputSource: The identifier of a layout that comes with macOS, as the Mac names it;
    ///   `nil` for any other, and for an input method.
    public init?(inputSource: String) {
        let prefix = "com.apple.keylayout."
        guard inputSource.hasPrefix(prefix), let line = Self.lines[String(inputSource.dropFirst(prefix.count))] else { return nil }
        keys = line.split(separator: "\t").dropFirst().map { layer in
            // By scalar: an accent that follows the space between two keys is no character of its own.
            layer.unicodeScalars.split(separator: " ", omittingEmptySubsequences: false).map { key in
                let isDead = key.first == "◌"
                return Key(text: String(isDead ? key.dropFirst() : key), isDead: isDead)
            }
        }
        var strokes: [Character: Stroke] = [" ": Stroke(keyCode: 49, modifiers: [])]
        for (layer, modifiers) in zip(keys, Self.layers) {
            for (keyCode, key) in layer.enumerated() where !key.isDead && key.text.count == 1 {
                let character = Character(key.text)
                if strokes[character] == nil { strokes[character] = Stroke(keyCode: UInt16(keyCode), modifiers: modifiers) }
            }
        }
        self.strokes = strokes
    }

    /// Whether the input source composes text (Chinese, Japanese, Korean …) rather than typing what is
    /// on the keys. It does so over the layout that was on before it.
    public static func isInputMethod(_ inputSource: String) -> Bool {
        inputSource.contains(".inputmethod.") || inputSource.hasSuffix("PinyinKeyboard")
    }

    /// The key that types a character, with as few modifiers as it can be typed with; `nil` when it
    /// takes a dead key or is not on the layout.
    public func stroke(typing character: Character) -> Stroke? { strokes[character] }

    /// The key that types this with exactly these modifiers held (Shift, Option, both or none), the
    /// one at `position` if it does.
    ///
    /// - Parameter isDead: Look for the dead key that puts the text on the next letter as an accent.
    public func key(typing text: String, with modifiers: KeyModifiers, isDead: Bool = false, preferring position: UInt16) -> UInt16? {
        let layer = keys[(modifiers.hasShift ? 1 : 0) + (modifiers.hasOption ? 2 : 0)]
        let wanted = Key(text: text, isDead: isDead)
        guard !text.isEmpty else { return nil }
        if position < layer.count, layer[Int(position)] == wanted { return position }
        return text == " " ? 49 : layer.firstIndex(of: wanted).map(UInt16.init)
    }

    /// Written by `Scripts/make-mac-layouts.swift`, which describes the format.
    private static let lines: [String: Substring] = {
        guard let url = Bundle.module.url(forResource: "MacKeyboardLayouts", withExtension: "txt"),
              let table = try? String(contentsOf: url, encoding: .utf8)
        else { return [:] }
        var lines: [String: Substring] = [:]
        for line in table.split(separator: "\n") {
            for name in line.prefix(while: { $0 != "\t" }).split(separator: ",") { lines[String(name)] = line }
        }
        return lines
    }()
}
