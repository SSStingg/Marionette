// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import Foundation
import RemoteDesktopCore
import RemoteDesktopInteraction
import Testing
@testable import MarionetteKit

/// The keys of the bar above the system keyboard, which scrolls under the finger.
@MainActor
@Suite struct BarKeyTests {
    private func keys(_ model: SessionModel, _ fixture: Fixture) -> [String] {
        fixture.backend.sessions[0].receivedInput.compactMap { event in
            switch event {
            case .key(let key) where key.isRepeat: nil
            case .key(let key): "\(key.phase == .down ? "+" : "-")\(key.key == .leftCommand ? "⌘" : key.key == .escape ? "esc" : key.key == .downArrow ? "↓" : key.key == .c ? "c" : "?")"
            case .text(let text): text
            default: nil
            }
        }
    }

    @Test func aTapIsSentWhenTheFingerLifts() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let touch = model.barKeyTouched(.escape)
        #expect(keys(model, fixture).isEmpty)
        model.barTouchEnded(touch, .lifted(isInside: true))
        #expect(keys(model, fixture) == ["+esc"])
        try await waitUntil { keys(model, fixture) == ["+esc", "-esc"] }
        model.disconnect()
    }

    @Test func aFingerThatScrollsTheBarOrSlidesOffSendsNothing() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        // It rests on the key first, then creeps, and the bar takes it.
        let slow = model.barKeyTouched(.escape)
        model.barTouchMoved(slow)
        try await Task.sleep(for: SessionModel.keyHoldDelay + .milliseconds(100))
        model.barTouchEnded(slow, .takenToScroll(hasMoved: true))
        model.barTouchEnded(model.barKeyTouched(.escape), .lifted(isInside: false))
        #expect(keys(model, fixture).isEmpty)
        model.disconnect()
    }

    @Test func aFingerThatStaysHoldsTheKeyDown() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let touch = model.barKeyTouched(.downArrow)
        try await waitUntil { fixture.backend.sessions[0].receivedInput.compactMap(\.key).contains(where: \.isRepeat) }
        model.barTouchEnded(touch, .lifted(isInside: true))
        #expect(keys(model, fixture) == ["+↓", "-↓"])
        #expect(!model.hasHeldKeys)
        // The bar shows another page, and the key is gone from under the finger.
        let other = model.barKeyTouched(.escape)
        try await waitUntil { model.hasHeldKeys }
        model.barTouchEnded(other, .keyRemoved)
        #expect(!model.hasHeldKeys)
        model.disconnect()
    }

    /// A modifier has to be there for whatever is done with another finger, so it latches at once.
    @Test func aModifierLatchesUnderTheFingerAndIsTakenBackByAScroll() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let undoFirst = model.barModifierTouched(.command)
        #expect(model.uiState.modifiers.state(of: .command) == .oneShot)
        undoFirst()
        #expect(keys(model, fixture) == ["+⌘", "-⌘"])
        #expect(model.uiState.modifiers.isEmpty)

        // Latched already: a scroll begun on it leaves it as it was, not locked.
        model.tapModifier(.command)
        model.barModifierTouched(.command)()
        #expect(model.uiState.modifiers.state(of: .command) == .oneShot)
        model.insertText("c")
        #expect(model.uiState.modifiers.isEmpty)

        // Used meanwhile: there is nothing left to take back.
        let undoUsed = model.barModifierTouched(.command)
        model.insertText("c")
        undoUsed()
        #expect(model.uiState.modifiers.isEmpty)
        model.disconnect()
    }

    /// Escape, then ":" before the finger is off Escape.
    @Test func keysGoOutInTheOrderTheyWereTouched() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let escape = model.barKeyTouched(.escape)
        model.insertText(":")
        model.barTouchEnded(escape, .lifted(isInside: true))
        #expect(keys(model, fixture) == ["+esc", ":", "-esc"])
        // A modifier or a paste overtakes it no more than text does.
        let arrow = model.barKeyTouched(.downArrow)
        _ = model.barModifierTouched(.command)
        model.barTouchEnded(arrow, .lifted(isInside: true))
        #expect(keys(model, fixture).suffix(4) == ["+↓", "+⌘", "-↓", "-⌘"])
        let second = model.barKeyTouched(.downArrow)
        model.pasteFromHardwareKeyboard(nil)
        #expect(keys(model, fixture).last { $0.contains("↓") || $0.contains("?") } == "-?", "V came last")
        #expect(keys(model, fixture).filter { $0 == "+↓" }.count == 2)
        model.barTouchEnded(second, .lifted(isInside: true))
        model.disconnect()
    }

    /// The key tapped last is still down for a moment. What follows does not wait for it, and a
    /// modifier tapped after it is not used up by it.
    @Test func quickTapsAfterEachOtherAreAllSent() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        for _ in 0..<2 { model.barTouchEnded(model.barKeyTouched(.downArrow), .lifted(isInside: true)) }
        _ = model.barModifierTouched(.command)
        #expect(keys(model, fixture) == ["+↓", "-↓", "+↓", "-↓", "+⌘"])
        try await Task.sleep(for: Shortcut.holdDuration * 2)
        #expect(model.uiState.modifiers.state(of: .command) == .oneShot)
        model.insertText("c")
        #expect(model.uiState.modifiers.isEmpty)
        model.disconnect()
    }

    /// Whatever became of the finger on the bar, nothing it began applies afterwards.
    @Test func lettingGoOfEverythingForgetsTheFingersOnTheBar() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let touch = model.barKeyTouched(.escape)
        model.releaseAllInput()
        model.insertText("x")
        model.barTouchEnded(touch, .lifted(isInside: true))
        #expect(keys(model, fixture) == ["x"])

        // Nor does the end of a forgotten touch press what another finger is on.
        let forgotten = model.barKeyTouched(.escape)
        let undo = model.barModifierTouched(.command)
        model.releaseAllInput()
        let count = keys(model, fixture).count
        _ = model.barKeyTouched(.downArrow)
        model.barTouchEnded(forgotten, .lifted(isInside: true))
        undo()
        #expect(keys(model, fixture).count == count)
        #expect(model.uiState.modifiers.isEmpty)
        model.disconnect()
    }
}
