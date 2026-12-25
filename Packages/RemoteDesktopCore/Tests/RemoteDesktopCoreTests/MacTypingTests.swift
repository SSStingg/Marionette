// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

@testable import RemoteDesktopCore
import Testing

@Suite struct MacTypingTests {
    private let us = "com.apple.keylayout.US"

    /// "+" and "-" before a modifier say it goes down or up; other keys are named by their character.
    private func typed(_ text: String, inputSource: String?, held: [UInt32] = []) -> String {
        var down: Set<UInt32> = []
        return MacTyping.strokes(for: text, layout: inputSource.flatMap(MacKeyMap.init(inputSource:)), held: held).compactMap { stroke -> String? in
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

    @Test func everyLayoutHasItsOwnModifiers() {
        #expect(typed("aÄ{&", inputSource: "com.apple.keylayout.German") == "a +⇧ Ä -⇧ +⌥ { -⌥ +⇧ & -⇧")
        #expect(typed("1&", inputSource: "com.apple.keylayout.French") == "+⇧ 1 -⇧ &")
        #expect(typed("Ёё", inputSource: "com.apple.keylayout.Russian") == "+⇧ Ё -⇧ ё")
    }

    @Test func onAnUnknownLayoutOnlyACapitalTakesShift() {
        #expect(typed("a{Ä", inputSource: "org.example.keylayout.Mine") == "a { +⇧ Ä -⇧")
    }
}

@Suite struct MacKeyMapTests {
    private func layout(_ name: String) throws -> MacKeyMap {
        try #require(MacKeyMap(inputSource: "com.apple.keylayout.\(name)"))
    }

    @Test func aCharacterIsOnTheKeyThatTypesIt() throws {
        #expect(MacKeyMap.us.stroke(typing: "z") == .init(keyCode: 6, modifiers: []))
        #expect(MacKeyMap.us.stroke(typing: " ") == .init(keyCode: 49, modifiers: []))
        #expect(try layout("German").stroke(typing: "z") == .init(keyCode: 16, modifiers: []))
        #expect(try layout("German").stroke(typing: "@") == .init(keyCode: 37, modifiers: .leftOption))
        #expect(try layout("French").stroke(typing: "5") == .init(keyCode: 23, modifiers: .leftShift))
        #expect(MacKeyMap.us.stroke(typing: "ф") == nil)
    }

    @Test func theKeyAtTheSamePlaceComesFirst() {
        #expect(MacKeyMap.us.key(typing: "a", with: [], preferring: 0) == 0)
        #expect(MacKeyMap.us.key(typing: "`", with: [.leftShift, .leftOption], preferring: 50) == 50)
        #expect(MacKeyMap.us.key(typing: "a", with: .leftOption, preferring: 0) == nil)
    }

    @Test func aDeadKeyTypesNoCharacterByItself() throws {
        let german = try layout("German")
        #expect(german.stroke(typing: "´") == nil)
        #expect(german.key(typing: "´", with: [], isDead: true, preferring: 0) == 24)
        #expect(german.key(typing: "`", with: .leftShift, isDead: true, preferring: 0) == 24)
        #expect(german.key(typing: "´", with: [], preferring: 24) == nil)
    }

    @Test func layoutsThatTypeTheSameShareTheirKeys() throws {
        #expect(try layout("ABC") == .us)
        #expect(try layout("Austrian") == layout("German"))
    }

    @Test func onlyLayoutsThatComeWithMacOSAreKnown() {
        #expect(MacKeyMap(inputSource: "com.apple.keylayout.NoSuchLayout") == nil)
        #expect(MacKeyMap(inputSource: "com.apple.inputmethod.SCIM.ITABC") == nil)
        #expect(MacKeyMap.isInputMethod("com.apple.inputmethod.SCIM.ITABC"))
        #expect(MacKeyMap.isInputMethod("com.apple.keylayout.PinyinKeyboard"))
        #expect(!MacKeyMap.isInputMethod("com.apple.keylayout.ABC"))
    }
}
