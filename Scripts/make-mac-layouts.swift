#!/usr/bin/env swift
// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0
//
// Writes what each key types on every keyboard layout of this Mac's macOS, for MacKeyMap.
//
//   swift Scripts/make-mac-layouts.swift > Packages/RemoteDesktopCore/Sources/RemoteDesktopCore/Resources/MacKeyboardLayouts.txt
//
// A line is the names of the layouts that type the same, separated by commas, then a tab and what the
// keys type alone, with Shift, with Option and with both. Within these, the keys are separated by
// spaces, in the order of their virtual key codes from 0 to 50; a key that types nothing, or a
// control character, is empty, and a dead key is "◌" and the accent it types before a space.

import Carbon

let ansiKeyboard: UInt32 = 40
let space: UInt16 = 49
let keyCodes: ClosedRange<UInt16> = 0...50
let modifiers = [0, shiftKey, optionKey, shiftKey | optionKey].map { UInt32($0 >> 8) }

func property<T>(_ key: CFString, of source: TISInputSource) -> T? {
    TISGetInputSourceProperty(source, key).flatMap { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() as? T }
}

func typed(_ keyCode: UInt16, _ modifiers: UInt32, on layout: Data) -> String {
    layout.withUnsafeBytes { bytes in
        let layout = bytes.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKey: UInt32 = 0
        func press(_ keyCode: UInt16, _ modifiers: UInt32) -> String {
            var length = 0
            var units = [UniChar](repeating: 0, count: 8)
            UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), modifiers, ansiKeyboard, 0, &deadKey, units.count, &length, &units)
            let text = String(utf16CodeUnits: units, count: length)
            return text.unicodeScalars.contains { $0.value <= 0x20 || $0.value == 0x7F } ? "" : text
        }
        let text = press(keyCode, modifiers)
        return deadKey == 0 ? text : "◌" + press(space, 0)
    }
}

let prefix = "com.apple.keylayout."
let sources = TISCreateInputSourceList(nil, true).takeRetainedValue() as? [TISInputSource] ?? []
var namesByKeys: [String: [String]] = [:]
for source in sources {
    guard let identifier: String = property(kTISPropertyInputSourceID, of: source), identifier.hasPrefix(prefix),
          let layout: Data = property(kTISPropertyUnicodeKeyLayoutData, of: source)
    else { continue }
    let keys = modifiers.map { modifiers in keyCodes.map { typed($0, modifiers, on: layout) }.joined(separator: " ") }
    namesByKeys[keys.joined(separator: "\t"), default: []].append(String(identifier.dropFirst(prefix.count)))
}
for (names, keys) in namesByKeys.map({ ($0.value.sorted().joined(separator: ","), $0.key) }).sorted(by: { $0.0 < $1.0 }) {
    print(names, keys, separator: "\t")
}
