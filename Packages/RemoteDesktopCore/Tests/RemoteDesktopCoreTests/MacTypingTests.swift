// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

@testable import RemoteDesktopCore
import Testing

@Suite struct MacTypingTests {
    private let us = "com.apple.keylayout.US"

    /// "+" and "-" before a modifier say it goes down or up; other keys are named by their character.
    private func typed(_ text: String, inputSource: String?, held: [UInt32] = []) -> String {
        var down: Set<UInt32> = []
        return MacTyping.strokes(for: text, inputSource: inputSource, held: held).compactMap { stroke -> String? in
            #expect(stroke.isDown ? down.insert(stroke.keysym).inserted : down.remove(stroke.keysym) != nil)
            switch stroke.keysym {
            case X11Keysym.shiftLeft: return stroke.isDown ? "+⇧" : "-⇧"
            case X11Keysym.metaLeft: return stroke.isDown ? "+⌥" : "-⌥"
            default: return stroke.isDown ? String(UnicodeScalar(stroke.keysym & 0xff_ffff)!) : nil
            }
        }.joined(separator: " ")
    }

    @Test func aSymbolIsTypedWithTheModifiersItTakes() {
        #expect(typed("a!b", inputSource: us) == "a +⇧ ! -⇧ b")
        #expect(typed("å", inputSource: us) == "+⌥ å -⌥")
        #expect(typed("€", inputSource: us) == "+⌥ +⇧ € -⇧ -⌥")
        #expect(typed("1-=[];',./`\\ é", inputSource: us) == "1 - = [ ] ; ' , . / ` \\   é")
    }

    @Test func aModifierStaysDownThroughARunThatNeedsIt() {
        #expect(typed("AB!c", inputSource: us) == "+⇧ A B ! -⇧ c")
        #expect(typed("A€å", inputSource: us) == "+⇧ A +⌥ € -⇧ å -⌥")
    }

    @Test func aModifierAlreadyHeldIsLeftAlone() {
        #expect(typed("A", inputSource: us, held: [X11Keysym.shiftRight]) == "A")
        #expect(typed("€", inputSource: us, held: [X11Keysym.metaLeft]) == "+⇧ € -⇧")
    }

    @Test func otherLayoutsGetOnlyTheModifiersKnownToApply() {
        #expect(typed("aÄ{", inputSource: "com.apple.keylayout.German") == "a +⇧ Ä -⇧ {")
        #expect(typed("{å", inputSource: "com.apple.keylayout.USExtended") == "+⇧ { -⇧ å")
        #expect(typed("{å", inputSource: "com.apple.inputmethod.SCIM.ITABC") == "+⇧ { -⇧ å")
        #expect(typed("{A", inputSource: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese") == "{ +⇧ A -⇧")
        #expect(typed("{å", inputSource: nil) == "+⇧ { -⇧ +⌥ å -⌥")
    }
}
