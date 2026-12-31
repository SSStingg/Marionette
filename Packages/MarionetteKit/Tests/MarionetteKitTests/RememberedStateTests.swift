// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import Foundation
import RemoteDesktopCore
import RemoteDesktopInteraction
import Testing
@testable import MarionetteKit

@MainActor
@Suite struct RememberedStateTests {
    @Test func aFirstSessionShowsTheWholeInterface() throws {
        let model = try Fixture().makeModel()
        #expect(model.uiState.inputPanel == .hidden)
        #expect(!model.uiState.isKeyboardRequested)
        #expect(model.uiState.deckSurface == nil)
        #expect(!model.uiState.isFullScreen)
        #expect(!model.uiState.areControlsCollapsed)
        #expect(model.uiState.inputMode == .trackpad, "mouse by default")
        #expect(model.isPictureInPictureEnabled, "on by default")
        #expect(!model.isHDREnabled, "off by default")
    }

    @Test func theKeyboardControlShowsAndHidesTheOnScreenInput() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        // With nothing chosen yet, the one in Settings: the system keyboard unless changed.
        model.toggleInputPanel()
        #expect(model.uiState.inputPanel == .systemKeyboard)
        #expect(model.uiState.isKeyboardRequested)
        model.toggleInputPanel()
        #expect(model.uiState.inputPanel == .hidden)
        #expect(!model.uiState.isKeyboardRequested)
        // One chosen from the menu is what the control brings back afterwards.
        model.setInputPanel(.trackpad)
        #expect(model.uiState.deckSurface == .trackpad)
        model.toggleInputPanel()
        #expect(model.uiState.inputPanel == .hidden)
        #expect(model.uiState.deckSurface == nil)
        model.toggleInputPanel()
        #expect(model.uiState.inputPanel == .trackpad)

        var preferences = SessionPreferences(defaults: fixture.defaults)
        preferences.lastInputPanel = nil
        preferences.defaultInputPanel = .deckKeyboard
        preferences.save(to: fixture.defaults)
        let next = fixture.makeModel()
        next.toggleInputPanel()
        #expect(next.uiState.inputPanel == .deckKeyboard)
        #expect(next.uiState.deckSurface == .keyboard)
    }


    /// Only which input comes up is kept, not that it was up.
    @Test func theNextSessionStartsWithNothingAtTheBottomAndBringsUpTheLastInput() throws {
        let fixture = try Fixture()
        let first = fixture.makeModel()
        first.setInputPanel(.deckKeyboard)
        let second = fixture.makeModel()
        #expect(second.uiState.inputPanel == .hidden)
        #expect(second.panelForKeyboardControl == .deckKeyboard)
        second.toggleInputPanel()
        #expect(second.uiState.inputPanel == .deckKeyboard)
        second.setInputPanel(.trackpad)
        // Hiding it, or anything else saved by a session that showed another, changes nothing.
        second.toggleInputPanel()
        first.setFullScreen(true)
        #expect(fixture.makeModel().panelForKeyboardControl == .trackpad)

        // Another default chosen in Settings, in a window beside this session.
        var preferences = SessionPreferences(defaults: fixture.defaults)
        preferences.lastInputPanel = nil
        preferences.defaultInputPanel = .systemKeyboard
        preferences.save(to: fixture.defaults)
        second.toggleInputPanel()
        #expect(second.uiState.inputPanel == .systemKeyboard)
    }

    @Test func theNextSessionStartsTheWayTheLastOneWasLeft() throws {
        let fixture = try Fixture()
        let first = fixture.makeModel()
        first.setFullScreen(true)
        first.setControlsCollapsed(true)
        first.setAccessoryPage(.functionKeys)
        first.setScaleToFit(false)
        first.setInputMode(.trackpad)

        let next = fixture.makeModel()
        #expect(next.uiState.isFullScreen)
        #expect(next.uiState.areControlsCollapsed)
        #expect(next.uiState.accessoryPage == .functionKeys)
        #expect(next.uiState.zoomMode == .actualSize)
        #expect(next.uiState.inputMode == .trackpad)
    }

    /// The picture has the whole screen in full screen or not: the bars and the home indicator come
    /// and go over it, and nothing about the picture changes with them.
    @Test func fullScreenChangesNothingAboutThePicture() async throws {
        let model = try await Fixture().connectedModel()
        let insets = ViewInsets(top: 100, bottom: 34)
        model.stageLayoutChanged(size: CGSize(width: 400, height: 800), safeArea: insets, deviceScale: 2)
        #expect(model.uiState.viewport.safeAreaInsets == ViewInsets.zero)
        #expect(model.uiState.viewport.availableRect.height == 800)
        let before = model.uiState.viewport

        model.setFullScreen(true)
        #expect(model.uiState.viewport == before)
        model.stageLayoutChanged(size: CGSize(width: 400, height: 800), safeArea: insets, deviceScale: 2)
        #expect(model.uiState.viewport == before)

        model.setFullScreen(false)
        #expect(model.uiState.viewport == before)
        model.disconnect()
    }

    /// Only the camera takes room from the picture, and the remote display: not the bars, which come
    /// and go, nor the home indicator.
    @Test(arguments: [true, false]) func thePictureStaysClearOfTheCameraIfSettingsSaysSo(avoidsCamera: Bool) async throws {
        var fixture = try Fixture()
        fixture.computer.display = .fitToDevice
        var preferences = SessionPreferences()
        preferences.avoidsCamera = avoidsCamera
        preferences.save(to: fixture.defaults)
        let model = fixture.makeModel()
        let bars = ViewInsets(top: 80, left: 60, bottom: 20, right: 60)
        let camera = ViewRect(x: 1316, y: 400, width: 40, height: 130)
        model.stageLayoutChanged(size: CGSize(width: 1376, height: 1032), safeArea: bars, cameras: [camera], deviceScale: 2)
        model.start()
        try await waitUntil { model.phase == .connected && !model.layout.displays.isEmpty }
        let width = avoidsCamera ? 1316 : 1376
        #expect(model.selectedDisplay?.pixelSize == PixelSize(width: width * 2, height: 1032 * 2))
        #expect(model.uiState.viewport.contentFrame == ViewRect(x: 0, y: 0, width: Double(width), height: 1032))
        model.disconnect()
    }

    @Test func displaySettingsApplyToAnOpenSession() async throws {
        var fixture = try Fixture()
        fixture.computer.display = .fitToDevice
        let model = fixture.makeModel()
        let camera = ViewRect(x: 1316, y: 400, width: 40, height: 130)
        model.stageLayoutChanged(size: CGSize(width: 1376, height: 1032), safeArea: .zero, cameras: [camera], deviceScale: 2)
        model.start()
        try await waitUntil { model.phase == .connected && !model.layout.displays.isEmpty }
        var preferences = SessionPreferences(defaults: fixture.defaults)
        preferences.avoidsCamera = true
        preferences.displayZoom = .largerText
        preferences.save(to: fixture.defaults)
        model.displaySettingsChanged()
        await model.waitUntilPaneIsSizedFor(answered: true)
        #expect(model.selectedDisplay?.pixelSize == PixelSize(width: 1976, height: 1548))
        #expect(model.uiState.viewport.contentFrame.width <= 1316)
        model.disconnect()
    }

    /// The size asked for while connecting is the one asked for once the Mac has given its limits.
    @Test func aPhoneHeldUprightGetsItsLargerTextDisplayAtTheFirstRequest() async throws {
        var fixture = try Fixture()
        fixture.computer.display = .fitToDevice
        var preferences = SessionPreferences()
        preferences.displayZoom = .largerText
        preferences.save(to: fixture.defaults)
        let model = fixture.makeModel()
        model.stageLayoutChanged(size: CGSize(width: 402, height: 874), safeArea: .zero, deviceScale: 3)
        model.start()
        try await waitUntil { model.phase == .connected && !model.layout.displays.isEmpty }
        #expect(model.selectedDisplay?.pixelSize == PixelSize(width: 604, height: 1312))
        model.disconnect()
    }

    @Test func inAWindowTheSessionIsAlwaysFullScreenAndTheSavedChoiceIsLeftAlone() async throws {
        let fixture = try Fixture()
        let model = try await fixture.connectedModel()
        let insets = ViewInsets(top: 60, bottom: 20)
        model.stageLayoutChanged(size: CGSize(width: 700, height: 500), safeArea: insets, deviceScale: 2)
        #expect(!model.uiState.showsFullScreen)

        model.setWindowed(true)
        #expect(model.uiState.showsFullScreen)
        #expect(!model.uiState.isFullScreen)
        #expect(model.uiState.viewport.safeAreaInsets == ViewInsets.zero)
        // There is no leaving full screen in a window, and no entering it for later either.
        model.setFullScreen(false)
        #expect(model.uiState.showsFullScreen)
        model.setFullScreen(true)
        #expect(!model.uiState.isFullScreen)
        #expect(!SessionPreferences(defaults: fixture.defaults).isFullScreen)
        model.stageLayoutChanged(size: CGSize(width: 900, height: 640), safeArea: insets, deviceScale: 2)
        #expect(model.uiState.viewport.availableRect.width == 900)
        #expect(model.uiState.viewport.availableRect.height == 640)

        // Back to the whole screen: the title bar returns, as the user had it, over the picture.
        model.setWindowed(false)
        #expect(!model.uiState.showsFullScreen)
        #expect(model.uiState.viewport.safeAreaInsets == ViewInsets.zero)

        // A user who chose full screen keeps it through a spell in a window.
        model.setFullScreen(true)
        model.setWindowed(true)
        model.setWindowed(false)
        #expect(model.uiState.isFullScreen)
        #expect(SessionPreferences(defaults: fixture.defaults).isFullScreen)
        model.disconnect()
    }

    @Test func foldedLikeALaptopTheLowerPaneFollowsTheKeyboardControl() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        model.setInputPanel(.systemKeyboard)
        model.setDeckDocked(true)
        // The pane below the fold is always in use: the system keyboard becomes the Mac keyboard.
        #expect(!model.uiState.isKeyboardRequested)
        #expect(model.uiState.inputPanel == .deckKeyboard)
        #expect(model.uiState.deckSurface == .keyboard)
        // The pointer control is the picture's own business; the pane does not follow it.
        model.setInputMode(.trackpad)
        #expect(model.uiState.deckSurface == .keyboard)
        // The two the pane cannot hold cannot be chosen.
        model.setInputPanel(.hidden)
        model.setInputPanel(.systemKeyboard)
        #expect(model.uiState.inputPanel == .deckKeyboard)
        // Unfolded, the panel docking replaced is back, and it was what stayed remembered.
        #expect(SessionPreferences(defaults: fixture.defaults).lastInputPanel == .systemKeyboard)
        model.setDeckDocked(false)
        #expect(model.uiState.inputPanel == .systemKeyboard)
        #expect(model.uiState.isKeyboardRequested)

        // Docked again, the keyboard control switches between the trackpad and the Mac keyboard only.
        model.setDeckDocked(true)
        model.toggleInputPanel()
        #expect(model.uiState.deckSurface == .trackpad)
        model.toggleInputPanel()
        #expect(model.uiState.deckSurface == .keyboard)
        model.setDeckDocked(false)
    }

    @Test func foldedLikeALaptopNothingAtTheBottomBecomesTheMacKeyboard() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        model.setDeckDocked(true)
        #expect(model.uiState.deckSurface == .keyboard)
        // Switching the lower pane is about that pane only: unfolded, nothing is at the bottom
        // again, and the keyboard control still brings up what it did before.
        model.toggleInputPanel()
        #expect(model.uiState.deckSurface == .trackpad)
        model.setDeckDocked(false)
        #expect(model.uiState.inputPanel == .hidden)
        #expect(SessionPreferences(defaults: fixture.defaults).lastInputPanel == nil)
        #expect(model.panelForKeyboardControl == .systemKeyboard)
        model.toggleInputPanel()
        #expect(model.uiState.inputPanel == .systemKeyboard)
    }

    @Test func foldedLikeALaptopTheTrackpadChosenUnfoldedStaysTheTrackpad() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        model.setInputPanel(.trackpad)
        model.setDeckDocked(true)
        #expect(model.uiState.deckSurface == .trackpad)
        // The next session starts with nothing at the bottom, but folds to the trackpad too.
        let next = fixture.makeModel()
        next.setDeckDocked(true)
        #expect(next.uiState.deckSurface == .trackpad)
        // And to the default chosen in Settings, which does away with the one shown last.
        var preferences = SessionPreferences(defaults: fixture.defaults)
        preferences.lastInputPanel = nil
        preferences.defaultInputPanel = .trackpad
        preferences.save(to: fixture.defaults)
        let another = fixture.makeModel()
        another.setDeckDocked(true)
        #expect(another.uiState.deckSurface == .trackpad)
    }

    @Test func foldedLikeALaptopTheLowerPaneHoldsWhatWasLastChosenThere() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        model.setDeckDocked(true)
        model.setInputPanel(.trackpad)
        model.setDeckDocked(false)
        // Whatever is at the bottom unfolded, the next fold brings back the trackpad.
        model.setInputPanel(.deckKeyboard)
        model.setDeckDocked(true)
        #expect(model.uiState.deckSurface == .trackpad)
        model.setInputPanel(.deckKeyboard)
        model.setDeckDocked(false)
        model.setInputPanel(.trackpad)
        model.setDeckDocked(true)
        #expect(model.uiState.deckSurface == .keyboard)
        model.setDeckDocked(false)
        #expect(model.uiState.inputPanel == .trackpad)

        // And in the next session.
        #expect(SessionPreferences(defaults: fixture.defaults).dockedInputPanel == .deckKeyboard)
        let next = fixture.makeModel()
        next.setDeckDocked(true)
        #expect(next.uiState.deckSurface == .keyboard)
        next.toggleInputPanel()
        let last = fixture.makeModel()
        last.setInputPanel(.deckKeyboard)
        last.setDeckDocked(true)
        #expect(last.uiState.deckSurface == .trackpad)
    }

    /// Two windows on an iPad each have a session; the choice made in one is the one the other
    /// folds to, even when the other saves its own preferences in between.
    @Test func foldedLikeALaptopTheChoiceMadeInAnotherWindowIsKept() throws {
        let fixture = try Fixture()
        let first = fixture.makeModel()
        let second = fixture.makeModel()
        first.setDeckDocked(true)
        first.setInputPanel(.trackpad)
        first.setDeckDocked(false)
        second.setDeckDocked(true)
        second.setInputPanel(.deckKeyboard)
        first.setFullScreen(true)
        first.setDeckDocked(true)
        #expect(first.uiState.deckSurface == .keyboard)
        #expect(SessionPreferences(defaults: fixture.defaults).dockedInputPanel == .deckKeyboard)
    }

    @Test func aFoldedToolbarStaysFoldedInAndOutOfFullScreen() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        #expect(model.uiState.showsToolbar)
        model.setControlsCollapsed(true)
        #expect(!model.uiState.showsToolbar)
        model.setFullScreen(true)
        #expect(!model.uiState.showsToolbar)
        model.setControlsCollapsed(false)
        model.setFullScreen(false)
        #expect(model.uiState.showsToolbar)
    }

    @Test func aBarHoldsTheFirstToolsItHasRoomForAndThoseThatStay() {
        let tools = SessionTool.allCases
        #expect(SessionTool.fitting(tools, room: 3) == [.inputMode, .inputPanel, .fullScreen])
        #expect(SessionTool.fitting([.files, .paste, .sound, .view], room: 3) == [.files, .paste, .sound])
        #expect(SessionTool.fitting(tools, room: tools.count) == tools)
        #expect(SessionTool.fitting(tools, room: 0).isEmpty)
        // In whatever order they were chosen: what the keyboard control shows need not have a key that hides it.
        #expect(SessionTool.fitting([.paste, .fullScreen, .inputPanel], room: 2) == [.fullScreen, .inputPanel])
        #expect(SessionTool.fitting([.paste, .fullScreen, .inputPanel], room: 1) == [.inputPanel])
    }

    @Test func aToolbarChosenInSettingsReachesAnOpenSession() throws {
        let fixture = try Fixture()
        let model = fixture.makeModel()
        #expect(model.uiState.toolbarTools == SessionTool.standard)
        SessionPreferences(defaults: fixture.defaults).save(to: fixture.defaults)
        #expect(fixture.defaults.object(forKey: "session.toolbar") == nil)
        var preferences = SessionPreferences(defaults: fixture.defaults)
        preferences.toolbarTools = [.files, .paste]
        preferences.save(to: fixture.defaults)
        // What a session saves leaves the choice alone.
        model.setFullScreen(true)
        model.displaySettingsChanged()
        #expect(model.uiState.toolbarTools == [.files, .paste])
        #expect(SessionTool.others(than: model.uiState.toolbarTools).count == SessionTool.allCases.count - 2)
    }

    @Test func aStoredToolbarIsReadWithoutWhatThisVersionDoesNotKnow() throws {
        let fixture = try Fixture()
        fixture.defaults.set(["files", "teleport", "paste", "files"], forKey: "session.toolbar")
        #expect(SessionPreferences(defaults: fixture.defaults).toolbarTools == [.files, .paste])
        fixture.defaults.set([String](), forKey: "session.toolbar")
        #expect(SessionPreferences(defaults: fixture.defaults).toolbarTools.isEmpty)
    }

    @Test func theHandleOfAFoldedToolbarFadesAndATouchBringsItBack() async throws {
        var fixture = try Fixture()
        fixture.controlsHandleTimeout = .milliseconds(40)
        let model = try await fixture.connectedModel()
        model.setFullScreen(true)
        model.setControlsCollapsed(true)
        #expect(model.uiState.isControlsHandleVisible)
        try await waitUntil { !model.uiState.isControlsHandleVisible }

        for samples in tap(at: ViewPoint(x: 10, y: 10)) { model.handleTouches(samples, on: .stage) }
        #expect(model.uiState.isControlsHandleVisible)
        try await waitUntil { !model.uiState.isControlsHandleVisible }

        // A mouse or trackpad does so at the top edge only: with one attached, nothing needs to be on
        // screen.
        model.pointerMoved(to: ViewPoint(x: 50, y: 50))
        #expect(!model.uiState.isControlsHandleVisible)
        model.pointerMoved(to: ViewPoint(x: 50, y: 0))
        #expect(model.uiState.isControlsHandleVisible)

        model.setControlsCollapsed(false)
        #expect(model.uiState.isControlsHandleVisible)
        try await Task.sleep(for: .milliseconds(120))
        #expect(model.uiState.isControlsHandleVisible)
        #expect(!model.uiState.areControlsCollapsed)
        model.disconnect()
    }

    @Test func muteIsRemembered() throws {
        let fixture = try Fixture()
        fixture.makeModel().setAudioMuted(true)
        #expect(SessionPreferences(defaults: fixture.defaults).isAudioMuted)
    }

    @Test func aPinchedZoomIsNotRememberedButTheModeBeforeItIs() throws {
        let fixture = try Fixture()
        let first = fixture.makeModel()
        first.setZoomMode(.actualSize)
        first.uiState.viewport.setMode(.free)
        first.setInputPanel(.trackpad)   // saves again while the zoom is free
        #expect(fixture.makeModel().uiState.zoomMode == .actualSize)
    }

    @Test func aComputerFoundOnTheNetworkIsSavedWhenTheUserKeepsItsPassword() async throws {
        var fixture = try Fixture(savePassword: false)
        fixture.computer = ComputerConfiguration(name: "Found Mac", host: "found.local")
        let model = fixture.makeModel()
        model.start()
        try await waitUntil { model.prompts.pending != nil }
        model.prompts.reply(.credentials(username: "demo", password: "demo"), remember: true)
        try await waitUntil { model.phase == .connected }

        let saved = try #require(fixture.repository.record(id: model.computer.id))
        #expect(saved.configuration.host == "found.local")
        #expect(saved.configuration.username == "demo")
        #expect(saved.lastConnected != nil)
        #expect(try fixture.secrets.secret(for: .remoteDesktopPassword(for: model.computer)) == "demo")
        model.disconnect()
    }

    @Test func filesAreReachedAtTheSessionsAddressWithTheAccountJustUsed() async throws {
        var fixture = try Fixture(savePassword: false)
        fixture.computer.username = "old"
        fixture.computer.otherAddresses = [.init(host: "vpn.example.com")]
        let model = fixture.makeModel()
        model.start()
        try await waitUntil { model.prompts.pending != nil }
        model.prompts.reply(.credentials(username: "demo", password: "demo"), remember: true)
        try await waitUntil { model.phase == .connected }
        #expect(model.files.computer?.username == "demo")
        #expect(model.files.computer?.host == "test.local" && model.files.computer?.otherAddresses.isEmpty == true)
        model.disconnect()
    }

    @Test func aComputerFoundOnTheNetworkIsLeftOutWhenTheUserDoesNotKeepIt() async throws {
        var fixture = try Fixture(savePassword: false)
        fixture.computer = ComputerConfiguration(name: "Found Mac", host: "found.local")
        let model = fixture.makeModel()
        model.start()
        try await waitUntil { model.prompts.pending != nil }
        model.prompts.reply(.credentials(username: "demo", password: "demo"), remember: false)
        try await waitUntil { model.phase == .connected }

        #expect(fixture.repository.record(id: model.computer.id) == nil)
        #expect(try fixture.secrets.secret(for: .remoteDesktopPassword(for: model.computer)) == nil)
        model.disconnect()
    }

    @Test func theAddressDemoIsTheDemo() {
        #expect(ComputerConfiguration(host: "demo").isDemoAddress)
        #expect(ComputerConfiguration(host: " Demo ").isDemoAddress)
        #expect(!ComputerConfiguration(host: "demo.local").isDemoAddress)
        #expect(!ComputerConfiguration.demo.isDemoAddress)
    }
}
