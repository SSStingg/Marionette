// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

@testable import MarionetteKit
import RemoteDesktopCore
import RemoteDesktopInteraction
import Testing

@Suite struct KeyboardDocumentTests {
    private typealias Edit = KeyboardDocument.Edit
    private let base = KeyboardDocument.standInCount

    /// The keyboard stops repeating Delete once nothing is left before the insertion point.
    @Test func deleteAlwaysHasTextBeforeIt() {
        var document = KeyboardDocument()
        for _ in 0..<1000 { #expect(document.deleteBackward() == Edit(deletions: 1)) }
        #expect(document.count == base)
    }

    @Test func whatIsTypedIsSentAndDeletedCharacterByCharacter() {
        var document = KeyboardDocument()
        #expect(document.insert("h") == Edit(insertion: "h"))
        #expect(document.insert("👍🏽") == Edit(insertion: "👍🏽"))
        #expect(document.deleteBackward() == Edit(deletions: 1))
        #expect(document.text(in: base..<document.count) == "h")
    }

    /// Held long enough, Delete takes whole words, which the keyboard selects first.
    @Test func aSelectedWordIsDeletedWhole() {
        var document = KeyboardDocument()
        _ = document.insert("two words")
        document.select(document.count - 5..<document.count)
        #expect(document.deleteBackward() == Edit(deletions: 5))
        // What was there before is not known: a word of it is one Delete.
        var fresh = KeyboardDocument()
        fresh.select(fresh.count - 2..<fresh.count)
        #expect(fresh.deleteBackward() == Edit(deletions: 1))
    }

    /// Dictation corrects a word it has already typed.
    @Test func aReplacementRetypesWhatFollowsIt() {
        var document = KeyboardDocument()
        _ = document.insert("to cats")
        #expect(document.replace(base..<base + 2, with: "two") == Edit(deletions: 6, insertion: "wo cats"))
        #expect(document.text(in: base..<document.count) == "two cats")
    }

    /// The keyboard makes a full stop of two spaces where it sees a letter before the first.
    @Test func noLetterIsShownBeforeASpaceAtTheEnd() {
        var document = KeyboardDocument()
        #expect(document.insert("hi ") == Edit(insertion: "hi "))
        #expect(document.text(in: base..<document.count) == "h, ")
        #expect(document.insert("a") == Edit(insertion: "a"))
        #expect(document.text(in: base..<document.count) == "hi a")
    }

    /// Thai, Hindi, Arabic and Hebrew marks are keys of their own, and a Mac's Delete takes one at a time.
    @Test(arguments: ["ที่", "कि", "نَ", "שָׁ"])
    func aMarkIsTypedAndDeletedByItself(word: String) {
        var document = KeyboardDocument()
        for scalar in word.unicodeScalars { #expect(document.insert(String(scalar)) == Edit(insertion: String(scalar))) }
        for _ in word.unicodeScalars { #expect(document.deleteBackward() == Edit(deletions: 1)) }
        #expect(document.count == base)
        _ = document.insert(word + " " + word)
        let length = word.utf16.count
        #expect(document.replace(document.count - length..<document.count, with: "") == Edit(deletions: word.unicodeScalars.count))
    }

    /// Everything else goes with all its accents at once.
    @Test(arguments: ["e\u{301}", "한", "👩‍💻", "🇫🇷", "か\u{3099}"])
    func otherCharactersAreDeletedWhole(character: String) {
        var document = KeyboardDocument()
        _ = document.insert("a" + character)
        #expect(document.deleteBackward() == Edit(deletions: 1))
        #expect(document.text(in: base..<document.count) == "a")
    }

    /// A Korean keyboard puts each syllable in place of the one before it.
    @Test func aSyllableReplacesTheUnfinishedOne() {
        var document = KeyboardDocument()
        _ = document.insert("하")
        #expect(document.replace(base..<base + 1, with: "한") == Edit(deletions: 1, insertion: "한"))
    }

    @Test func aCompositionIsSentWhenItIsSettled() {
        var document = KeyboardDocument()
        #expect(document.setMarkedText("に") == Edit())
        #expect(document.setMarkedText("にほん") == Edit())
        #expect(document.markedRange == base..<base + 3)
        #expect(document.insert("日本") == Edit(insertion: "日本"))
        #expect(document.markedRange == nil)
        _ = document.setMarkedText("ご")
        #expect(document.unmarkText() == Edit(insertion: "ご"))
        #expect(document.unmarkText() == Edit())
    }

    /// UIKit measures in UTF-16 code units, of which this emoji has four.
    @Test func positionsAreUTF16AndDeletionsAreCharacters() {
        var document = KeyboardDocument()
        _ = document.insert("👍🏽 to cats")
        #expect(document.count == base + 12)
        #expect(document.text(in: base + 5..<base + 7) == "to")
        #expect(document.replace(base + 5..<base + 7, with: "two") == Edit(deletions: 6, insertion: "wo cats"))
        // Into the middle of the emoji: it goes whole.
        #expect(document.replace(base + 2..<base + 4, with: "") == Edit(deletions: 10, insertion: " two cats"))
    }

    /// The keyboard goes on using positions from before the oldest text was let go.
    @Test func positionsStayRightWhenOldTextIsLetGo() {
        var document = KeyboardDocument()
        _ = document.insert(String(repeating: "x", count: KeyboardDocument.typedLimit) + "one")
        #expect(document.count == base + KeyboardDocument.typedLimit + 3)
        let word = document.count - 3..<document.count
        #expect(document.text(in: word) == "one")
        #expect(document.replace(word, with: "two") == Edit(deletions: 3, insertion: "two"))
    }

    @Test func aSelectionNothingCameOfReplacesNothing() {
        var document = KeyboardDocument()
        _ = document.insert("hello")
        document.select(base..<base + 5)
        document.deselect()
        #expect(document.insert("x") == Edit(insertion: "x"))
    }

    /// The text at the remote computer, starting from none.
    private func typed(_ input: [InputEvent]) -> String {
        input.reduce(into: "") { text, event in
            switch event {
            case .text(let more): text += more
            case .key(let key) where key.phase == .down && key.key == .deleteBackward: _ = text.popLast()
            case .key(let key) where key.phase == .down && key.key == .returnOrEnter: text += "\n"
            default: break
            }
        }
    }

    /// What the keyboard of an iPhone Duo does while "hello new line world" is dictated. A second
    /// Return could send a message twice.
    @MainActor @Test func dictationWithANewLineSendsReturnOnce() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        model.editWithKeyboard { $0.insert("Hel") }
        model.editWithKeyboard { $0.replace(base..<base + 3, with: "Hello") }
        // The app was left for a moment.
        model.releaseAllInput()
        model.editWithKeyboard { $0.replace(base..<base + 5, with: "hello\n") }
        model.editWithKeyboard { $0.replace(base..<base + 6, with: "hello\nWorld") }
        model.editWithKeyboard { $0.replace(base..<base + 11, with: "", mayBeRefilled: true) }
        model.editWithKeyboard { $0.insert("hello\nWorld") }
        let input = fixture.backend.sessions[0].receivedInput
        #expect(typed(input) == "hello\nWorld")
        #expect(input.filter { $0 == .text("\n") || $0.key?.key == .returnOrEnter && $0.key?.phase == .down }.count == 1)
        model.disconnect()
    }

    @MainActor @Test func aDeletionThatIsNotRefilledGoesOut() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        model.editWithKeyboard { $0.insert("word") }
        model.editWithKeyboard { $0.replace(base..<base + 4, with: "", mayBeRefilled: true) }
        let session = fixture.backend.sessions[0]
        #expect(typed(session.receivedInput) == "word")
        try await waitUntil { typed(session.receivedInput) == "" }
        model.disconnect()
    }

    /// Dictation ends with a click: what it deletes and inserts again is where it was.
    @Test func textFromBeforeTheDocumentStartedOverIsNotTypedAgain() {
        var document = KeyboardDocument()
        #expect(document.replace(base..<base + 5, with: "", mayBeRefilled: true) == Edit())
        #expect(document.insert("hello") == Edit())
        #expect(document.insert("word") == Edit(insertion: "word"))
    }

    @MainActor @Test func editsGoOutAsDeletesAndTextAndAClickStartsOver() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let session = fixture.backend.sessions[0]
        model.editWithKeyboard { $0.insert("cats") }
        model.editWithKeyboard { $0.replace($0.count - 4..<$0.count - 1, with: "dog") }
        #expect(session.receivedInput.prefix(1) == [.text("cats")])
        #expect(session.receivedInput.compactMap(\.key).filter { $0.phase == .down }.map(\.key) == Array(repeating: .deleteBackward, count: 4))
        #expect(session.receivedInput.last == .text("dogs"))
        #expect(model.keyboardDocument.count == base + 4)
        model.pointerMoved(to: ViewPoint(x: 10, y: 10))
        #expect(model.keyboardDocument.count == base + 4)
        model.pointerButtons(.primary, at: ViewPoint(x: 10, y: 10))
        #expect(model.keyboardDocument == KeyboardDocument())
        model.disconnect()
    }

    /// What was typed before a paste, or before the connection dropped, is not what is there now.
    @MainActor @Test func aPasteAndADroppedConnectionStartOver() async throws {
        let fixture = try Fixture([fastScenario(), fastScenario()])
        let model = try await fixture.connectedModel()
        var resets = 0
        model.onKeyboardDocumentReset = { resets += 1 }
        model.editWithKeyboard { $0.insert("hello") }
        model.paste("0123456789")
        #expect(model.keyboardDocument == KeyboardDocument())
        try await waitUntil { fixture.backend.sessions[0].receivedInput.compactMap(\.key).contains { $0.key == .v } }
        model.editWithKeyboard { $0.insert("hello") }
        fixture.backend.sessions[0].simulateDisconnect(.connectionLost(detail: ""))
        try await waitUntil { model.phase != .connected }
        #expect(model.keyboardDocument == KeyboardDocument())
        #expect(resets == 2)
        model.disconnect()
    }

    @MainActor @Test func aCompositionGoesOutBeforeOtherInputAndIsAShortcutsKeyAtOnce() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let session = fixture.backend.sessions[0]
        model.editWithKeyboard { $0.setMarkedText("ni") }
        #expect(session.receivedInput.isEmpty)
        model.pressKey(.tab)
        #expect(session.receivedInput.first == .text("ni"))
        #expect(session.receivedInput.dropFirst().first?.key?.key == .tab)

        model.tapModifier(.command)
        model.editWithKeyboard { $0.setMarkedText("c") }
        let key = try #require(session.receivedInput.compactMap(\.key).last { $0.key == .c && $0.phase == .down })
        #expect(key.modifiers.hasCommand)
        #expect(model.keyboardDocument == KeyboardDocument())
        model.disconnect()
    }

    /// The key was pressed before the composition began.
    @MainActor @Test func lettingGoOfAKeyLeavesACompositionAlone() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        model.keyDown(.leftArrow)
        model.editWithKeyboard { $0.setMarkedText("に") }
        #expect(model.composedText == "に")
        model.keyUp(.leftArrow)
        #expect(model.composedText == "に")
        model.editWithKeyboard { $0.insert("二") }
        #expect(model.composedText.isEmpty)
        #expect(fixture.backend.sessions[0].receivedInput.last == .text("二"))
        model.disconnect()
    }

    /// What the Arabic and English keyboard does for ب, ا and ب: it takes the first key for a "d", then
    /// thinks again, and deletes the space before the word along with it.
    @Test func aRevisedWordLeavesTheTextBeforeItAlone() {
        var document = KeyboardDocument()
        var remote = "Dear"
        func apply(_ edit: Edit) {
            remote.removeLast(edit.deletions)
            remote += edit.insertion
        }
        func deleteLast(_ count: Int) {
            document.select(document.count - count..<document.count)
            apply(document.deleteBackward())
        }
        apply(document.insert("d"))
        deleteLast(2)
        apply(document.insert(" "))
        #expect(remote == "Dear")
        apply(document.insert("با"))
        deleteLast(2)
        apply(document.insert("ب"))
        deleteLast(2)
        apply(document.insert(" "))
        apply(document.insert("باب"))
        #expect(remote == "Dearباب")
    }

    /// While Delete is held, each word goes as the next one is taken.
    @Test func wordsDeletedOneAfterAnotherDoNotWaitForEachOther() {
        var document = KeyboardDocument()
        _ = document.insert("one two three")
        document.select(document.count - 6..<document.count)
        #expect(document.deleteBackward() == Edit())
        document.select(document.count - 4..<document.count)
        #expect(document.deleteBackward() == Edit(deletions: 6))
        #expect(document.deleteBackward() == Edit(deletions: 5))
        #expect(document.text(in: base..<document.count) == "on")
    }

    /// Held long enough, Delete takes a word with the space before it, and nothing comes back.
    @MainActor @Test func aWordDeletedWithTheSpaceBeforeItGoes() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        model.editWithKeyboard { $0.insert("word") }
        model.editWithKeyboard {
            $0.select($0.count - 5..<$0.count)
            return $0.deleteBackward()
        }
        let session = fixture.backend.sessions[0]
        try await waitUntil { session.receivedInput.compactMap(\.key).filter { $0.key == .deleteBackward && $0.phase == .down }.count == 5 }
        model.disconnect()
    }

    /// Positions the keyboard kept from before the document started over.
    @Test func rangesPastTheEndReachNothing() {
        var document = KeyboardDocument()
        #expect(document.text(in: base + 50..<base + 60) == "")
        #expect(document.replace(base + 50..<base + 60, with: "a") == Edit())
        #expect(document.count == base)
        document.select(-5..<2)
        #expect(document.selection == 0..<2)
    }
}
