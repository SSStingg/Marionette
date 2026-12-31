// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import UIKit
import XCTest

/// End-to-end flows against the simulated back end.
final class SessionFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testConnectTypeClickZoomAndDisconnect() {
        let app = XCUIApplication.marionette()
        app.buttons["computer-Studio Mac"].waitToExist().tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))

        app.remoteDisplay.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 clicks"))

        app.showInputPanel("System Keyboard")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("hi")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “hi”"))
        app.showInputPanel("Hidden")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))

        XCTAssertTrue(app.waitForRemoteDisplay(containing: "touch mode"))
        let before = app.remoteDisplay.value as? String ?? ""
        app.remoteDisplay.pinch(withScale: 2.5, velocity: 2)
        let predicate = NSPredicate(format: "value != %@", before)
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: app.remoteDisplay)], timeout: 10), .completed)
        XCTAssertTrue((app.remoteDisplay.value as? String ?? "").contains("1 clicks"), "a pinch must not click")

        app.buttons["toggle-input-mode"].tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "trackpad mode"))

        app.buttons["close-session"].tap()
        app.buttons["computer-Studio Mac"].waitToExist()
    }

    /// A display fitted to an HDR screen is HDR, and the More menu says so under the connection.
    /// The Studio Mac shows the Mac's own displays, which are never HDR, until it fits this device.
    @MainActor
    func testTheConnectionMenuSaysHDROnlyWhileADisplayIsHDR() {
        let app = XCUIApplication.marionette(extra: ["-MarionetteHDRScreen"])

        app.buttons["computer-Studio Mac"].waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        app.openConnectionMenu()
        XCTAssertFalse(app.buttons["HDR"].exists, "the Mac's own displays are SDR")
        // Away from the menu to close it, then out of the session.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        app.buttons["close-session"].waitToExist().tap()

        // Just after a session closes, a long press sometimes opens no context menu on iPad.
        let edit = app.buttons["Edit"]
        for _ in 0..<3 {
            app.buttons["computer-Studio Mac"].waitToExist().press(forDuration: 1.0)
            if edit.waitForExistence(timeout: 3) { break }
        }
        edit.waitToExist().tap()
        let display = app.staticTexts["Display"]
        for _ in 0..<4 where !display.isHittable { app.swipeUp() }
        display.waitToExist().tap()
        // On a short screen (the iPhone Duo's outer display) the section opens below the fold.
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Show")).firstMatch
        for _ in 0..<4 where !show.waitForExistence(timeout: 1) { app.swipeUp() }
        show.waitToExist().tap()
        app.buttons["Fit This Device"].waitToExist().tap()
        // Scrolled down, the sheet's bar leaves its buttons out of the hierarchy.
        let save = app.buttons["Save"]
        for _ in 0..<4 where !save.waitForExistence(timeout: 1) { app.swipeDown() }
        save.waitToExist().tap()

        app.buttons["computer-Studio Mac"].waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // HDR is off by default; turned on in the More menu, the fitted display becomes HDR.
        app.moreMenu.waitToExist().tap()
        app.descendants(matching: .any)["High Dynamic Range"].waitToExist().tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        // HDR follows the screen's report once the session is up, a display change later; the
        // menu shows what was true when it opened, so it is opened again until the row comes.
        for _ in 0..<5 {
            app.openConnectionMenu()
            if app.buttons["HDR"].waitForExistence(timeout: 2) { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        XCTAssertTrue(app.buttons["HDR"].exists)

        // Turned off in the More menu, the display goes back to SDR, and the menu says so.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        app.moreMenu.waitToExist().tap()
        app.descendants(matching: .any)["High Dynamic Range"].waitToExist().tap()
        // The menu shows what was true when it opened, so it is opened again until the row goes.
        let hdrRow = app.buttons["HDR"]
        for _ in 0..<5 {
            app.openConnectionMenu()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: hdrRow)
            if XCTWaiter().wait(for: [gone], timeout: 2) == .completed { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        }
        XCTAssertFalse(hdrRow.exists)
    }

    @MainActor
    func testWrongPasswordShowsInlineErrorThenConnects() {
        let app = XCUIApplication.marionette(scenario: "bad-password", autoConnect: true)
        app.element("prompt-error").waitToExist()
        let password = app.secureTextFields["prompt-password"].waitToExist()
        password.tap()
        password.typeText("demo")
        app.buttons["Connect"].tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
    }

    @MainActor
    func testChangedHostKeyOffersCancelAsTheSafeChoice() {
        let app = XCUIApplication.marionette(scenario: "host-key-changed", autoConnect: true)
        app.buttons["Connect Anyway"].waitToExist()
        // No toolbar confirmation button on the warning; stopping is the prominent action.
        XCTAssertFalse(app.buttons["Trust"].exists)
        app.buttons["Cancel Connection"].tap()
        app.element("connection-failure").waitToExist()
        XCTAssertTrue(app.staticTexts["Host Key Not Trusted"].exists)
    }

    @MainActor
    func testFailureOffersRecoveryActions() {
        let app = XCUIApplication.marionette(scenario: "hp-unavailable", autoConnect: true)
        app.buttons["Connect in Standard Mode"].waitToExist().tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "Standard"))
    }

    @MainActor
    func testCancelWhileConnectingReturnsToTheLibrary() {
        let app = XCUIApplication.marionette(scenario: "slow", autoConnect: true)
        app.element("connecting").waitToExist()
        app.buttons["Cancel"].tap()
        app.buttons["computer-Studio Mac"].waitToExist()
    }

    /// There is always one empty address field, and only one.
    @MainActor
    func testAddressFieldsComeAndGoAsTheyAreFilledIn() {
        let app = XCUIApplication.marionette()
        app.buttons["computer-Studio Mac"].waitToExist()
        app.buttons["Add Computer"].waitToExist().tap()
        let first = app.textFields["address"].waitToExist(), second = app.textFields["address-2"], third = app.textFields["address-3"]
        XCTAssertFalse(second.exists)
        first.typeText("a.local")
        second.waitToExist().tap()
        second.typeText("192.0.2.20")
        third.waitToExist()
        // Emptied, the field stays while it is being edited, and goes with Return.
        first.tap()
        first.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        XCTAssertTrue(third.waitForNonExistence(timeout: 5))
        first.typeText("\n")
        XCTAssertEqual(first.value as? String, "192.0.2.20")
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertFalse(third.exists)
    }

    @MainActor
    func testConnectingToAFoundComputerAndSavingIt() {
        let app = XCUIApplication.marionette(scenario: "first-launch")
        app.staticTexts["Add a Computer"].waitToExist()
        // What is behind the tip stays usable: tapping a Mac closes the tip and connects.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kitchen iMac")).firstMatch.waitToExist().tap()
        // Remembering its password saves the computer too.
        let remember = app.switches["prompt-remember-password"].waitToExist()
        XCTAssertEqual(remember.value as? String, "0")
        remember.switches.firstMatch.exists ? remember.switches.firstMatch.tap() : remember.tap()
        let username = app.textFields["prompt-username"].waitToExist()
        username.tap()
        username.typeText("demo")
        app.secureTextFields["prompt-password"].tap()
        app.secureTextFields["prompt-password"].typeText("demo")
        app.buttons["Connect"].tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        app.answerSavePasswordPrompt()
        app.buttons["close-session"].tap()
        // Saved, with its password: it is now a computer of the library, and connects without asking.
        let saved = app.buttons["computer-Kitchen iMac"].waitToExist()
        saved.tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        XCTAssertFalse(app.secureTextFields["prompt-password"].exists)
    }

    @MainActor
    func testKeyboardControlAndFullScreenCarryOverToTheNextSession() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))

        let control = app.buttons["input-panel"].waitToExist()
        XCTAssertEqual(app.inputPanel, "Hidden")
        app.showInputPanel("Trackpad")
        app.element("deck-trackpad").waitToExist()
        app.showInputPanel("Mac Keyboard")
        app.element("mac-keyboard").waitToExist()
        // The Mac keyboard is the app's own: no system keyboard, and no bar of Mac keys with it.
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.element("keyboard-accessory").exists)
        control.tap()
        XCTAssertEqual(app.inputPanel, "Hidden")
        XCTAssertTrue(app.element("mac-keyboard").waitForNonExistence(timeout: 5))
        control.tap()
        XCTAssertEqual(app.inputPanel, "Mac Keyboard")
        app.showInputPanel("System Keyboard")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.element("keyboard-accessory").waitToExist()
        XCTAssertTrue(app.element("mac-keyboard").waitForNonExistence(timeout: 5))
        XCTAssertTrue(control.isHittable)
        control.tap()
        XCTAssertEqual(app.inputPanel, "Hidden")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.showInputPanel("Mac Keyboard")

        app.enterFullScreen()
        app.buttons["exit-full-screen"].waitToExist()

        app.buttons["collapse-controls"].tap()
        let handle = app.buttons["expand-controls"].waitToExist()
        XCTAssertTrue(app.buttons["input-panel"].waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(handle.frame.midX, app.remoteDisplay.frame.midX, "the handle sits at the side of the screen")

        let gone = NSPredicate(format: "exists == false OR isHittable == false")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: handle)], timeout: 12), .completed, "the handle should fade")
        app.remoteDisplay.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        let back = NSPredicate(format: "exists == true AND isHittable == true")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: back, object: handle)], timeout: 5), .completed, "a touch should bring the handle back")

        // Leave in full screen, with the Mac keyboard up: the next session is in full screen with
        // nothing at the bottom, and the keyboard control brings the Mac keyboard up.
        handle.tap()
        app.moreMenu.waitToExist().tap()
        app.disconnectInMenu.waitToExist().tap()

        app.buttons["computer-Studio Mac"].waitToExist().tap()
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        XCTAssertFalse(app.buttons["enter-full-screen"].exists, "still in full screen")
        XCTAssertFalse(app.element("mac-keyboard").exists)
        app.buttons["input-panel"].waitToExist().tap()
        app.element("mac-keyboard").waitToExist()
        app.buttons["exit-full-screen"].waitToExist()
        app.exitFullScreen()
        app.buttons["close-session"].waitToExist()
    }

    @MainActor
    func testAddingAComputerFromTheEmptyLibrary() {
        let app = XCUIApplication.marionette(scenario: "empty")
        app.staticTexts["No Computers"].waitToExist()
        // The tip points at +, and + works at once while it does.
        app.staticTexts["Add a Computer"].waitToExist()
        app.buttons["Add Computer"].firstMatch.tap()
        let address = app.textFields["address"].waitToExist()
        XCTAssertFalse(app.buttons["Add"].isEnabled)
        address.tap()
        address.typeText("studio-mac.local")
        XCTAssertTrue(app.buttons["Add"].isEnabled)
        app.buttons["Add"].tap()
        app.buttons["computer-studio-mac.local"].waitToExist()
    }

    /// The first time the folded toolbar's handle fades, a tip says how to get it back; a tap on the
    /// display does so, and the tip is not shown again.
    @MainActor
    func testATipSaysHowToBringBackTheHiddenControls() {
        let app = XCUIApplication.marionette(scenario: "hp", autoConnect: true)
        app.remoteDisplay.waitToExist(30)
        app.enterFullScreen()
        app.buttons["collapse-controls"].waitToExist().tap()
        let tip = app.staticTexts["Toolbar Button Is Hidden"].waitToExist()
        app.remoteDisplay.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        let handle = app.buttons["expand-controls"].waitToExist(5)
        XCTAssertFalse(tip.exists)
        XCTAssertTrue(handle.waitForNonExistence(timeout: 12))
        XCTAssertFalse(tip.waitForExistence(timeout: 2))
    }

    /// The keyboard repeats a held Delete only while it sees text before the insertion point.
    @MainActor
    func testHoldingDeleteOnTheSystemKeyboardRepeats() {
        let app = XCUIApplication.marionette(scenario: "hp", autoConnect: true)
        app.remoteDisplay.waitToExist(30)
        app.showInputPanel("System Keyboard")
        let delete = app.keyboards.keys["delete"].firstMatch.waitToExist()
        // iPadOS's own row over a text view's keyboard has nothing to act on.
        XCTAssertFalse(app.buttons["assistantUndo"].exists)
        delete.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 2)
        XCTAssertGreaterThan(app.keyPresses, 5)
        // The keyboard would otherwise make a full stop of two spaces after a word.
        for key in ["h", "i", "space", "space"] { app.keyboards.keys[key].tap() }
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “hi  ”"))
    }

    /// A key on the bar acts when the finger lifts from it, not when it lands to scroll the bar.
    @MainActor
    func testScrollingTheKeyBarTypesNothing() {
        let app = XCUIApplication.marionette(scenario: "hp", autoConnect: true)
        app.remoteDisplay.waitToExist(30)
        app.showInputPanel("System Keyboard")
        func swipe(from key: String, by distance: CGFloat, resting: TimeInterval, velocity: XCUIGestureVelocity) {
            let start = app.buttons[key].waitToExist().coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: resting, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 0)), withVelocity: velocity, thenHoldForDuration: 0)
        }
        // A modifier is not left on, by a swipe that starts at once or by one from a resting finger.
        swipe(from: "modifier-command", by: -80, resting: 0.05, velocity: .fast)
        swipe(from: "modifier-command", by: 80, resting: 0.2, velocity: .slow)
        XCTAssertEqual(app.buttons["modifier-command"].value as? String, "Off")
        let sent = app.keyPresses
        swipe(from: "key-Escape", by: -120, resting: 0.05, velocity: .fast)
        swipe(from: "key-Tab", by: 120, resting: 0.2, velocity: .slow)
        XCTAssertEqual(app.keyPresses, sent)
        app.buttons["key-Escape"].tap()
        XCTAssertEqual(app.keyPresses, sent + 1)
        app.buttons["key-Down Arrow"].press(forDuration: 1.5)
        XCTAssertGreaterThan(app.keyPresses, sent + 5, "a held arrow repeats")
    }

    @MainActor
    func testKeyboardAccessory() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        app.showInputPanel("System Keyboard")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))

        // ⌘ latched on the bar applies to the next key typed on the system keyboard, then lets go.
        let command = app.element("modifier-command").waitToExist()
        command.tap()
        XCTAssertEqual(command.value as? String, "On for the next key")
        app.typeText("c")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "2 key presses"))
        XCTAssertEqual(command.value as? String, "Off")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “”"), "⌘C types nothing")

        app.element("key-Escape").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "3 key presses"))

        app.element("accessory-page-functionKeys").tap()
        app.element("key-F5").waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "4 key presses"))
        app.element("accessory-page-moreKeys").tap()
        app.element("key-Page Down").waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "5 key presses"))
        app.element("accessory-page-keys").tap()
        app.element("key-Escape").waitToExist()

        app.element("accessory-dismiss").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))
    }

    /// Scale to Fit stays fitted and is disabled while it is; Actual Size is a zoom like any other.
    @MainActor
    func testZoomButtonsScaleToFitAndActualSize() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        let fitted = app.remoteDisplay.value as? String ?? ""
        XCTAssertFalse(app.tool("Scale to Fit").isEnabled, "already fitted")
        app.tool("Actual Size").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "zoom 100 %"))
        app.tool("Scale to Fit").tap()
        let zoom = fitted.components(separatedBy: ", ").first { $0.hasPrefix("zoom ") } ?? "zoom"
        XCTAssertTrue(app.waitForRemoteDisplay(containing: zoom), "back to the fitted zoom")
        XCTAssertFalse(app.tool("Scale to Fit").isEnabled)
        // With one display and no monitor, the View menu has nothing to hold and is left out.
        if !app.buttons["Files…"].exists { app.moreMenu.tap() }
        app.buttons["Files…"].waitToExist()
        XCTAssertFalse(app.buttons["View"].exists)
    }

    /// Guards against a pinch right after switching displays doing nothing until the pointer moves.
    @MainActor
    func testPinchRightAfterSwitchingDisplays() {
        let app = XCUIApplication.marionette(scenario: "two-displays", autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "zoom"))
        let first = app.remoteDisplay.value as? String ?? ""
        app.openViewMenu()
        app.buttons["External Display"].firstMatch.waitToExist().tap()
        // The other display is a different size, so the report changes once it is showing.
        XCTAssertTrue(waitForRemoteDisplayValue(app) { $0 != first }, "the display did not switch")
        let zoom = { (value: String) in value.components(separatedBy: ", ").first { $0.hasPrefix("zoom") } }
        let before = zoom(app.remoteDisplay.value as? String ?? "")
        app.remoteDisplay.pinch(withScale: 2.5, velocity: 2)
        XCTAssertTrue(waitForRemoteDisplayValue(app) { zoom($0) != before }, "the pinch did not zoom: \(app.remoteDisplay.value ?? "")")
    }

    /// Waits until the remote display's accessibility value passes the test.
    @MainActor
    private func waitForRemoteDisplayValue(_ app: XCUIApplication, timeout: TimeInterval = 10, _ test: @escaping (String) -> Bool) -> Bool {
        let predicate = NSPredicate { object, _ in test((object as? XCUIElement)?.value as? String ?? "") }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: app.remoteDisplay)], timeout: timeout) == .completed
    }

    @MainActor
    func testSettingsInputAndClipboard() {
        let app = XCUIApplication.marionette()
        app.openSettings()
        let natural = app.switches["natural-scrolling"].waitToExist()
        XCTAssertEqual(natural.value as? String, "1", "natural scrolling is on by default")
        // Below the fold of the iPad's sheet.
        let automatically = app.buttons["Automatically"]
        for _ in 0..<4 where !automatically.isHittable { app.swipeUp() }
        automatically.waitToExist().tap()
        app.buttons["When You Paste"].waitToExist().tap()
    }

    @MainActor
    func testSSHKeysAreMadeImportedAndListed() {
        let app = XCUIApplication.marionette()
        app.openSettingsPage("ssh-keys")
        app.staticTexts["No SSH Keys"].waitToExist()

        // A new key: an older type warns about its strength, and an unnamed key gets a generic name.
        app.buttons["New Key"].firstMatch.waitToExist().tap()
        app.navigationBars["New SSH Key"].waitToExist()
        app.buttons["ssh-key-type"].waitToExist().tap()
        app.buttons["RSA"].waitToExist().tap()
        app.buttons["ssh-key-strength"].waitToExist().tap()
        app.buttons["1024"].waitToExist().tap()
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "A 1024-bit RSA key can be broken.")).firstMatch.waitToExist()
        app.buttons["Create"].tap()
        app.element("ssh-key-RSA 1024 Key").waitToExist()
        XCTAssertTrue(app.buttons["Copy Public Key"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "SHA256:")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Backed Up"].exists, "backed up, and out of iCloud Keychain, unless chosen")

        // The Secure Enclave keeps a key out of backups and iCloud Keychain.
        app.buttons["add-ssh-key"].tap()
        app.buttons["New Key"].waitToExist().tap()
        app.staticTexts["Storage"].waitToExist().tap()
        let enclave = app.switches["secure-enclave"].waitToExist()
        flip(enclave)
        XCTAssertEqual(app.switches["include-in-backups"].value as? String, "0")
        XCTAssertEqual(app.switches["include-in-icloud"].value as? String, "0")
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "The key is stored in the Secure Enclave")).firstMatch.waitToExist()
        flip(app.switches["require-owner"])
        app.textFields["ssh-key-name"].tap()
        app.textFields["ssh-key-name"].typeText("Enclave")
        app.buttons["Create"].tap()
        app.element("ssh-key-Enclave").waitToExist()
        XCTAssertTrue(app.staticTexts["Secure Enclave · Face ID"].exists)

        // What is not a private key is refused, in the form.
        app.buttons["add-ssh-key"].tap()
        app.buttons["Import Existing Key"].waitToExist().tap()
        app.navigationBars["Import SSH Key"].waitToExist()
        XCTAssertFalse(app.buttons["Import"].isEnabled, "nothing pasted yet")
        XCTAssertTrue(app.buttons["choose-ssh-key-file"].exists)
        let text = app.textViews["ssh-key-text"].waitToExist()
        text.tap()
        text.typeText("ssh-ed25519 AAAA not-a-private-key")
        app.buttons["Import"].tap()
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "This isn’t an SSH private key.")).firstMatch.waitToExist()
        app.buttons["Cancel"].tap()

        app.buttons["Known Hosts"].waitToExist().tap()
        app.staticTexts["No Known Hosts"].waitToExist()
    }

    @MainActor
    func testPasswordSecurityKeepsPasswordsOnThisDevice() {
        let app = XCUIApplication.marionette()
        app.buttons["computer-Studio Mac"].waitToExist().press(forDuration: 1.0)
        app.buttons["Edit"].waitToExist().tap()
        app.staticTexts["Password Security"].waitToExist().tap()
        let owner = app.switches["require-owner"].waitToExist()
        let backups = app.switches["include-in-backups"]
        XCTAssertEqual(owner.value as? String, "0")
        XCTAssertEqual(backups.value as? String, "1")
        XCTAssertFalse(app.switches["include-in-icloud"].exists, "passwords stay out of iCloud Keychain")
        flip(owner)
        XCTAssertEqual(owner.value as? String, "1")
        XCTAssertEqual(backups.value as? String, "1", "Face ID and backups go together")

        // Without a password there is nothing to keep.
        let password = app.secureTextFields["password"]
        password.tap()
        password.press(forDuration: 1.2)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        password.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertFalse(app.switches["require-owner"].isEnabled)
    }

    /// Taps a switch where its control is: tapping a form row's title does not toggle it.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    /// A hardware keyboard's combinations go to the remote machine as key codes, not as text.
    @MainActor
    func testHardwareKeyCombination() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // A plain key first: on the iOS 26.1 simulator the first ⌘ combination XCUITest types after a
        // launch never reaches the app.
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "has keyboard focus"), "the remote display takes hardware keys: \(app.remoteDisplay.value ?? "")")
        app.typeFirstHardwareKey()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 key presses"))
        app.typeKey("a", modifierFlags: .command)
        // ⌘ down and A down: two more key presses, and nothing more typed.
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "3 key presses"))
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “b”"))
    }

    /// This device's clipboard goes to the remote computer when the user pastes: with the system
    /// paste control on the keyboard bar, then with ⌘V on a hardware keyboard.
    ///
    /// The clipboard is set by this runner, so to the app it is another app's. The system paste
    /// control hands it over without iOS asking. ⌘V and the toolbar's own paste control read it in the
    /// press; on iOS 26.1 such a read, triggered by XCUITest, can block the app's main thread until
    /// the test times out, so the ⌘V half runs on iOS 27 and later.
    @MainActor
    func testClipboardHardwarePasteAndPasteControl() {
        let app = XCUIApplication.marionette(autoConnect: true, extra: XCUIApplication.pasteInToolbar)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // The simulated Mac puts something on the clipboard as it connects; let that land first.
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(app.clipboardNews.exists, "a remote copy is not news")

        // A plain key first: on a freshly booted simulator the first ⌘ combination XCUITest types is
        // dropped before it reaches the app.
        app.typeFirstHardwareKey()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 key presses"))

        UIPasteboard.general.string = "from the phone"
        app.clipboardNews.waitToExist(10)
        app.showInputPanel("System Keyboard")
        app.element("accessory-paste").waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 clipboard sends"))
        // ⌘ down, then V down: the paste reached the Mac as ⌘V.
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "3 key presses"))
        XCTAssertTrue(app.clipboardNews.waitForNonExistence(timeout: 5))
        app.element("accessory-dismiss").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10))

        guard #available(iOS 27, *) else { return }
        // The remote display takes the hardware keyboard back from the system keyboard's field a
        // moment after that has gone; a key pressed before then is lost.
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "has keyboard focus"))
        app.typeKey("v", modifierFlags: .command)
        // The simulator loses a hardware key now and then. Pressed again only if nothing at all
        // arrived: a ⌘V that came as keys without the clipboard is a failure, not a lost key.
        if !app.waitForRemoteDisplay(containing: "2 clipboard sends", timeout: 5),
           (app.remoteDisplay.value as? String ?? "").contains("3 key presses") {
            app.typeKey("v", modifierFlags: .command)
        }
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "2 clipboard sends"), "\(app.remoteDisplay.value ?? "")")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "5 key presses"), "\(app.remoteDisplay.value ?? "")")
        XCTAssertFalse(app.clipboardNews.exists)
    }

    @MainActor
    func testFilesBrowseAndDownload() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        app.moreMenu.waitToExist().tap()
        app.buttons["Files…"].waitToExist().tap()
        // The simulated Mac's home folder.
        app.element("file-Documents").waitToExist().tap()
        app.element("file-Readme.txt").waitToExist().tap()
        let transfer = app.element("transfer-Readme.txt").waitToExist()
        let saved = NSPredicate(format: "label CONTAINS %@", "Saved to Files")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: saved, object: transfer)], timeout: 15), .completed)
        // The file's own row says so too, for when the list of transfers is scrolled away.
        XCTAssertTrue(app.element("file-Readme.txt").label.contains("Saved to Files"), app.element("file-Readme.txt").label)
        app.buttons["files-up"].tap()
        app.element("file-Documents").waitToExist()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.remoteDisplay.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAppShortcutsFromAHardwareKeyboard() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // A plain key first: the simulator drops the first modified key after a launch.
        app.typeFirstHardwareKey()

        // ⌃⌥⌘F is the app's own: full screen, and the Mac never sees an F.
        let chord: XCUIElement.KeyModifierFlags = [.control, .option, .command]
        app.typeKey("f", modifierFlags: chord)
        app.buttons["exit-full-screen"].waitToExist()
        XCTAssertFalse(app.buttons["enter-full-screen"].exists)
        app.typeKey("f", modifierFlags: chord)
        app.buttons["enter-full-screen"].waitToExist()
        // ⌃⌥⌘K presses the keyboard control: the on-screen input from Settings comes, then goes.
        app.typeKey("k", modifierFlags: chord)
        XCTAssertEqual(app.inputPanel, "System Keyboard")
        app.typeKey("k", modifierFlags: chord)
        XCTAssertEqual(app.inputPanel, "Hidden")
        XCTAssertTrue((app.remoteDisplay.value as? String ?? "").contains("typed “b”,"), "only the b was typed at the Mac: \(app.remoteDisplay.value ?? "")")

        // Any other combination is the Mac's, ⌘ ones included: ⌘W closes a window there, not this session.
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.remoteDisplay.exists)
        app.buttons["close-session"].waitToExist()

        // ⌃⌥⌘W disconnects; in the library the usual ⌘N adds a computer.
        app.typeKey("w", modifierFlags: chord, until: app.buttons["computer-Studio Mac"])
        app.typeKey("n", modifierFlags: .command, until: app.textFields["address"])
    }

    @MainActor
    func testLibraryShortcutsFromAHardwareKeyboard() {
        let app = XCUIApplication.marionette()
        app.buttons["computer-Studio Mac"].waitToExist()
        // ⌘N first: iOS has no use of its own for it, so it can be pressed again when the simulator
        // loses the first key after a launch.
        app.typeKey("n", modifierFlags: .command, until: app.textFields["address"])
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.textFields["address"].waitForNonExistence(timeout: 5))
        // iOS sometimes takes ⌘, for itself and opens the Settings app at its top level: about half
        // the time on the iPhone 17 simulator, now and then on the iPad Pro (both iOS 27.0). Not yet
        // checked on a device.
        XCTExpectFailure("iOS can take ⌘, and open the Settings app", options: .nonStrict())
        addTeardownBlock { @MainActor in XCUIApplication(bundleIdentifier: "com.apple.Preferences").terminate() }
        app.typeKey(",", modifierFlags: .command)
        app.switches["natural-scrolling"].waitToExist()
    }

    @MainActor
    func testInAWindowTheSessionIsAlwaysFullScreen() {
        let app = XCUIApplication.marionette(autoConnect: true, extra: ["-MarionetteWindowed"])
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // Nothing enters or leaves full screen: the session is the window.
        app.moreMenu.waitToExist()
        XCTAssertFalse(app.buttons["enter-full-screen"].exists)
        XCTAssertFalse(app.buttons["exit-full-screen"].exists)
        app.buttons["collapse-controls"].waitToExist()
        XCTAssertFalse(app.buttons["Full Screen"].exists)
        app.moreMenu.waitToExist().tap()
        app.disconnectInMenu.waitToExist().tap()
        app.buttons["computer-Studio Mac"].waitToExist()
    }

    /// In full screen the bar lies over the picture, whose top is the Mac's menu bar.
    @MainActor
    func testTouchesBetweenTheToolbarsButtonsReachTheComputer() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "the simulated display does not reach the top of an iPad's screen")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.marionette(scenario: "hp", autoConnect: true, extra: ["-session.fullScreen", "YES"])
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "0 clicks"))
        let leave = app.leaveButton.waitToExist().frame, tool = app.buttons["toggle-input-mode"].waitToExist().frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: (leave.maxX + tool.minX) / 2, dy: tool.midY)).tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 clicks"))
    }

    @MainActor
    func testTheToolbarFoldsAndOpensInAndOutOfFullScreen() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        let hide = app.buttons["collapse-controls"].waitToExist().frame
        app.buttons["collapse-controls"].tap()
        let show = app.buttons["expand-controls"].waitToExist().frame
        XCTAssertEqual(show.midX, hide.midX, accuracy: 1, "the toolbar comes back from where it went")
        XCTAssertEqual(show.midY, hide.midY, accuracy: 1)
        // Only full screen takes the title and Disconnect too.
        XCTAssertTrue(app.moreMenu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.leaveButton.exists)
        app.buttons["expand-controls"].tap()
        app.enterFullScreen()
        let fold = app.buttons["collapse-controls"].waitToExist()
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(app.leaveButton.frame.midX, fold.frame.midX, accuracy: 1, "upright, the bar goes down the side")
            XCTAssertLessThan(app.leaveButton.frame.maxY, fold.frame.minY)
        } else {
            XCTAssertEqual(fold.frame.midY, hide.midY, accuracy: 1, "clear of the corner, where iPadOS resizes the window")
        }
        fold.tap()
        let handle = app.buttons["expand-controls"].waitToExist()
        XCTAssertTrue(app.leaveButton.waitForNonExistence(timeout: 5))
        handle.tap()
        app.moreMenu.waitToExist()
        // Folding and opening it clicks nothing on the Mac.
        XCTAssertTrue((app.remoteDisplay.value as? String ?? "").contains("0 clicks"))
    }

    /// Left out of the bar, Touch Mode is in the More menu, with a checkmark while it is on.
    @MainActor
    func testTouchModeHasACheckmarkInTheMoreMenu() {
        let app = XCUIApplication.marionette(autoConnect: true, extra: ["-session.toolbar", "(fullScreen)"])
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "touch mode"))
        app.moreMenu.waitToExist().tap()
        let touchMode = app.buttons["Touch Mode"].firstMatch
        XCTAssertTrue(touchMode.waitToExist().isSelected)
        touchMode.tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "trackpad mode"))
        app.moreMenu.waitToExist().tap()
        XCTAssertFalse(touchMode.waitToExist().isSelected)
    }

    /// With the keyboard up there is room for fewer tools in a bar at the side.
    @MainActor
    func testTheToolbarsMenusStayOpenWithTheKeyboardUp() {
        let app = XCUIApplication.marionette(autoConnect: true, extra: ["-session.fullScreen", "YES"])
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        app.showInputPanel("System Keyboard")
        app.keyboards.firstMatch.waitToExist()
        app.moreMenu.waitToExist().tap()
        app.disconnectInMenu.waitToExist()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.disconnectInMenu.exists)
        // Beside the menu, over the picture.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.45)).tap()
        XCTAssertTrue(app.disconnectInMenu.waitForNonExistence(timeout: 5))
        app.showInputPanel("Hidden")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDeckTrackpadAndMacKeyboard() {
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))

        app.showInputPanel("Trackpad")
        let trackpad = app.element("deck-trackpad").waitToExist()
        trackpad.tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 clicks"))

        app.showInputPanel("Mac Keyboard")
        let command = app.element("mac-keyboard").descendants(matching: .any).matching(identifier: "modifier-command").firstMatch
        command.waitToExist()
        // Whatever trackpad the keys leave room for lies beside them, never over one.
        let beside = app.element("deck-trackpad")
        if beside.exists { XCTAssertFalse(beside.frame.intersects(app.element("mac-key-a").frame)) }
        command.tap()
        XCTAssertEqual(command.value as? String, "On for the next key")
        command.tap()
        XCTAssertEqual(command.value as? String, "Locked")
        command.tap()
        XCTAssertEqual(command.value as? String, "Off")
        app.element("mac-key-a").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “a”"))
        let shift = app.element("mac-keyboard").descendants(matching: .any).matching(identifier: "modifier-shift").firstMatch
        shift.tap()
        app.element("mac-key-a").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “aA”"))
        XCTAssertEqual(shift.value as? String, "Off", "a one-shot modifier is used up by the key")
        app.showInputPanel("Hidden")
        XCTAssertTrue(app.element("mac-keyboard").waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testFoldedLikeALaptopTheLowerPaneFollowsTheKeyboardControl() {
        let app = XCUIApplication.marionette(autoConnect: true, extra: ["-MarionetteFoldOverride", "docked"])
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        // Nothing at the bottom becomes the Mac keyboard.
        app.element("mac-keyboard").waitToExist()
        let panel = app.buttons["input-panel"].waitToExist()
        XCTAssertEqual(app.inputPanel, "Mac Keyboard")
        // The pointer control is about the picture alone.
        app.buttons["toggle-input-mode"].tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "trackpad mode"))
        XCTAssertTrue(app.element("mac-keyboard").exists)
        panel.tap()
        XCTAssertTrue(app.element("mac-keyboard").waitForNonExistence(timeout: 5))
        app.element("deck-trackpad").waitToExist()
        // The trackpad's own button brings the keys back, as the keyboard control does.
        app.buttons["show-mac-keyboard"].waitToExist().tap()
        app.element("mac-keyboard").waitToExist()
        XCTAssertEqual(app.inputPanel, "Mac Keyboard")
        XCTAssertFalse(app.buttons["show-mac-keyboard"].exists)
        panel.tap()
        XCTAssertTrue(app.element("mac-keyboard").waitForNonExistence(timeout: 5))
        // A long press lists all four; the two the pane cannot hold cannot be chosen.
        panel.press(forDuration: 1.0)
        let system = app.buttons["System Keyboard"].firstMatch.waitToExist()
        XCTAssertFalse(system.isEnabled)
        XCTAssertFalse(app.buttons["Hidden"].firstMatch.isEnabled)
        XCTAssertTrue(app.buttons["Mac Keyboard"].firstMatch.isEnabled)
        app.buttons["Mac Keyboard"].firstMatch.tap()
        app.element("mac-keyboard").waitToExist()
    }

    /// On its side an iPhone's deck is short and wide, and gives a column beside the keys to the
    /// trackpad; an iPad's has a band under them.
    @MainActor
    func testTheTrackpadBesideTheMacKeyboardGrowsOverTheKeysWhileAFingerCrossesThem() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication.marionette(autoConnect: true)
        app.remoteDisplay.waitToExist()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "High Performance"))
        if UIDevice.current.userInterfaceIdiom == .phone {
            let before = app.remoteDisplay.value as? String ?? ""
            XCUIDevice.shared.orientation = .landscapeLeft
            var rotated = false
            for _ in 0..<40 where !rotated {
                rotated = (app.remoteDisplay.value as? String ?? before) != before
                if !rotated { Thread.sleep(forTimeInterval: 0.5) }
            }
            try XCTSkipUnless(rotated, "the interface did not rotate to landscape on this device")
        }

        app.showInputPanel("Mac Keyboard")
        let keyboard = app.element("mac-keyboard").waitToExist()
        let trackpad = app.element("deck-trackpad").waitToExist()
        XCTAssertFalse(trackpad.frame.intersects(app.element("mac-key-a").frame), "the trackpad is beside the keys")
        trackpad.tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "1 clicks"))
        app.element("mac-key-a").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “a”"))

        // From the trackpad into the keys and up again there: the pointer goes with the finger, and
        // no key is pressed where it lifts.
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.element("mac-key-g").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “a”,"), "\(app.remoteDisplay.value ?? "")")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: " 1 clicks"), "\(app.remoteDisplay.value ?? "")")
        // With the finger up the keys are keys again.
        app.element("mac-key-g").tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “ag”"), "\(app.remoteDisplay.value ?? "")")

        let panel = app.buttons["input-panel"]
        app.buttons["expand-trackpad"].waitToExist().tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.inputPanel, "Trackpad")
        // The trackpad alone is the whole deck, and its button is where the other was.
        app.element("deck-trackpad").waitToExist().tap()
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "2 clicks"))
        app.buttons["show-mac-keyboard"].waitToExist().tap()
        app.element("mac-keyboard").waitToExist()
        XCTAssertEqual(app.inputPanel, "Mac Keyboard")
        XCTAssertTrue(app.waitForRemoteDisplay(containing: "typed “ag”,"), "\(app.remoteDisplay.value ?? "")")
    }
}
