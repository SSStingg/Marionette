// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import RemoteDesktopCore
import RemoteDesktopInteraction
import SwiftUI

extension SessionTool {
    var systemImage: String {
        switch self {
        case .inputMode: "hand.tap"
        case .inputPanel: "keyboard"
        case .paste: "doc.on.clipboard"
        case .actualSize: "1.magnifyingglass"
        case .scaleToFit: "arrow.up.left.and.down.right.magnifyingglass"
        case .view: "display.2"
        case .quality: "dial.medium"
        // Screen Sharing's symbol for the same setting.
        case .highDynamicRange: "square.stack.3d.up"
        case .curtain: "lock.display"
        case .shortcuts: "command"
        case .files: "folder"
        case .sound: "speaker.slash"
        case .fullScreen: "arrow.up.left.and.arrow.down.right"
        }
    }
}

extension SessionModel {
    /// Whether a tool has anything to do in this session. One that has only for now is disabled instead.
    func offers(_ tool: SessionTool) -> Bool {
        switch tool {
        case .inputMode, .inputPanel, .paste, .actualSize, .scaleToFit, .shortcuts, .files: true
        case .view: layout.displays.count > 1 || !availableExternalDisplayModes.isEmpty
        case .quality: !features.qualityPresets.isEmpty
        case .highDynamicRange: offersHDR
        case .curtain: features.curtain != .unavailable(.notSupportedByBackend)
        case .sound: features.audio.isAvailable
        // In a window there is no leaving full screen: the session is the window.
        case .fullScreen: !uiState.isWindowed
        }
    }
}

extension InputPanel {
    var systemImage: String {
        switch self {
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .deckKeyboard: "command.square"
        case .systemKeyboard: "keyboard"
        case .hidden: "keyboard.chevron.compact.down"
        }
    }
}

/// One tool, in the bar or in the More menu.
struct SessionToolControl: View {
    let session: SessionModel
    let tool: SessionTool
    var isInMenu = false
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch tool {
        case .inputMode: inputMode
        case .inputPanel: inputPanel
        case .paste: SessionPasteControl(session: session, placement: isInMenu ? .menu : .toolbar)
        // Screen Sharing's two zooms: Scale to Fit, which keeps the picture fitted through
        // rotations and folds, and Actual Size, a zoom like any other.
        case .actualSize:
            Button(tool.title, systemImage: tool.systemImage) { session.setZoomMode(.actualSize) }
                .accessibilityIdentifier("actual-size")
        case .scaleToFit:
            Button(tool.title, systemImage: tool.systemImage) { session.setScaleToFit(true) }
                .disabled(session.uiState.zoomMode == .fit)
                .accessibilityIdentifier("scale-to-fit")
        case .view:
            Menu(tool.title, systemImage: tool.systemImage) { viewMenu }
                .accessibilityIdentifier("view-menu")
        case .quality: quality
        case .highDynamicRange:
            // Off and disabled where HDR cannot happen; the choice itself is kept for when it can.
            Toggle(tool.title, systemImage: tool.systemImage, isOn: Binding(get: { session.isHDREnabled && session.isHDRAvailable }, set: { session.setHDREnabled($0) }))
                .disabled(!session.isHDRAvailable)
                .accessibilityIdentifier("high-dynamic-range")
        case .curtain: curtain
        case .shortcuts: shortcuts
        case .files:
            Button("Files…", systemImage: tool.systemImage) { session.setFilesPresented(true) }
                .accessibilityIdentifier("open-files")
        case .sound:
            Toggle(tool.title, systemImage: tool.systemImage, isOn: Binding(get: { session.isAudioMuted }, set: { session.setAudioMuted($0) }))
                .accessibilityIdentifier("mute-sound")
        case .fullScreen: fullScreen
        }
    }

    private var fullScreen: some View {
        let isOn = session.uiState.isFullScreen
        return Button(isOn ? "Exit Full Screen" : "Full Screen", systemImage: isOn ? "arrow.down.right.and.arrow.up.left" : tool.systemImage) {
            session.setFullScreen(!isOn)
        }
        .accessibilityIdentifier(isOn ? "exit-full-screen" : "enter-full-screen")
    }

    /// The glyph says which mode it is; in a menu a checkmark does too.
    private var inputMode: some View {
        let isTouch = session.uiState.inputMode == .touch
        let symbol = isTouch ? tool.systemImage : "cursorarrow.motionlines"
        return Group {
            if isInMenu {
                Toggle(tool.title, systemImage: symbol, isOn: Binding(get: { isTouch }, set: { _ in session.toggleInputMode() }))
            } else {
                Button(tool.title, systemImage: symbol) { session.toggleInputMode() }
                    .toolbarAccessibilityValue(isTouch ? String(localized: "Direct Input") : String(localized: "Trackpad"), of: tool)
            }
        }
        .accessibilityHint("Switches between touching the screen directly and using it as a trackpad")
        .accessibilityIdentifier("toggle-input-mode")
        // The picture is on the monitor: this screen can only be a trackpad.
        .disabled(session.externalDisplayMode == .externalOnly)
    }

    /// A press shows or hides the on-screen input (the last shown, or the Settings default); a long
    /// press chooses one. Docked, a press switches between trackpad and Mac keyboard, and the other
    /// options are disabled.
    @ViewBuilder
    private var inputPanel: some View {
        let ui = session.uiState
        // The glyph is the panel on screen, or the one a press brings up: never a "hide" glyph.
        let symbol = session.panelForKeyboardControl.systemImage
        Group {
            if isInMenu {
                Menu(tool.title, systemImage: symbol) { inputPanels }
            } else {
                Menu {
                    inputPanels
                } label: {
                    Label(tool.title, systemImage: symbol)
                } primaryAction: {
                    session.toggleInputPanel()
                }
                .accessibilityHint(ui.isDeckDocked
                    ? "Switches the lower screen between the trackpad and the Mac keyboard"
                    : "Shows or hides the on-screen input. Press and hold to choose input type")
            }
        }
        .toolbarAccessibilityValue(ui.inputPanel.title, of: tool)
        .accessibilityIdentifier("input-panel")
        // The password field has the keyboard.
        .disabled(!session.acceptsInput || session.uiState.isPasswordEntryPresented)
    }

    private var inputPanels: some View {
        ForEach(InputPanel.allCases, id: \.self) { option in
            Toggle(option.title, systemImage: option.systemImage, isOn: Binding(get: { session.uiState.inputPanel == option }, set: { if $0 { session.setInputPanel(option) } }))
                .disabled(session.uiState.isDeckDocked && !option.isAvailableDocked)
        }
    }

    private var quality: some View {
        // A picker by itself would show the choice in the bar, in words.
        Menu(tool.title, systemImage: tool.systemImage) {
            Picker(tool.title, selection: Binding(get: { session.quality }, set: { session.setQuality($0) })) {
                ForEach(session.features.qualityPresets, id: \.self) { preset in
                    Text(preset == .adaptive ? "Adaptive Quality" : "Full Quality").tag(preset)
                }
            }
            .pickerStyle(.inline)
        }
        .accessibilityIdentifier("quality-menu")
    }

    /// Curtain mode hides the computer's own screen.
    @ViewBuilder
    private var curtain: some View {
        if case .unavailable(let reason) = session.features.curtain {
            // A menu shows the second text as a subtitle, which wraps.
            Button {} label: {
                Label {
                    Text(tool.title)
                    Text(reason.explanation)
                } icon: {
                    Image(systemName: tool.systemImage)
                }
            }
            .disabled(true)
        } else {
            Toggle(tool.title, systemImage: tool.systemImage, isOn: Binding(get: { session.features.isCurtained }, set: { session.setCurtained($0) }))
                .accessibilityIdentifier("curtain-mode")
        }
    }

    private var shortcuts: some View {
        Menu(tool.title, systemImage: tool.systemImage) {
            ForEach(ShortcutCatalog.Category.allCases, id: \.self) { category in
                Section(category.title) {
                    ForEach(ShortcutCatalog.shortcuts(in: category)) { shortcut in
                        Button("\(shortcut.title)  \(shortcut.symbols)") { session.perform(shortcut) }
                    }
                }
            }
        }
        .disabled(!session.acceptsInput)
    }

    @ViewBuilder
    private var viewMenu: some View {
        if session.layout.displays.count > 1 {
            Picker("Display", selection: Binding(get: { session.selectedDisplay?.id }, set: { if let id = $0 { session.selectDisplay(id) } })) {
                ForEach(session.layout.displays) { display in
                    Label(display.name, systemImage: "display").tag(Optional(display.id))
                }
            }
            .pickerStyle(.inline)
        }
        if session.layout.displays.count > 1, ExternalDisplayController.shared.offersDisplayWindow {
            Button("Show Other Display in New Window", systemImage: "macwindow.badge.plus") {
                let other = session.layout.displays.first { $0.id != session.selectedDisplay?.id } ?? session.layout.displays[0]
                openWindow(id: "session", value: SessionWindowID(sessionID: session.id, displayID: other.id.rawValue))
            }
            .accessibilityIdentifier("open-display-window")
        }
        if !session.availableExternalDisplayModes.isEmpty {
            Section(ExternalDisplayController.shared.isWindow ? "Other Window" : "External Display") {
                Picker("External Display", selection: Binding(get: { session.externalDisplayMode }, set: { session.setExternalDisplayMode($0) })) {
                    ForEach(session.availableExternalDisplayModes, id: \.self) { mode in
                        Label(mode.title, systemImage: mode.symbolName).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("external-display-mode")
            }
        }
    }
}

extension View {
    /// A tool's state for VoiceOver. In its label, as a menu does not pass on an accessibility value
    /// (iOS 27).
    func toolbarAccessibilityValue(_ value: String?, of tool: SessionTool) -> some View {
        accessibilityLabel(value.map { "\(tool.title), \($0)" } ?? tool.title)
    }
}

/// What the More menu always holds: the tools that are not in the bar, what the computer can be
/// told to do, and the connection.
struct SessionMoreMenu: View {
    let session: SessionModel
    let barTools: [SessionTool]

    var body: some View {
        // The keyboard lives under the fold button, never in this menu.
        let others = SessionTool.others(than: barTools).filter { $0 != .inputPanel && session.offers($0) }
        ForEach(others.filter { $0 != .curtain }) { SessionToolControl(session: session, tool: $0, isInMenu: true) }
        if !session.features.remoteActions.isEmpty || others.contains(.curtain) {
            // A menu of its own, so that this one is seen without scrolling.
            Menu("Actions", systemImage: "macwindow.and.cursorarrow") {
                ForEach(session.features.remoteActions, id: \.self) { action in
                    Button(action.title, systemImage: action.symbolName) { session.perform(action) }
                }
                if others.contains(.curtain) { SessionToolControl(session: session, tool: .curtain, isInMenu: true) }
            }
            .accessibilityIdentifier("computer-menu")
        }
        Section {
            Menu("Connection", systemImage: "info.circle") { ConnectionDetails(session: session) }
            Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { session.disconnect() }
        }
    }
}

/// What a menu says about the connection.
struct ConnectionDetails: View {
    let session: SessionModel

    var body: some View {
        if let info = session.info {
            Section(info.remoteName) {
                Label(info.mode.title, systemImage: info.mode == .highPerformance ? "bolt.fill" : "display")
                if info.isTunnelled {
                    Label("Through an SSH Tunnel", systemImage: "lock.fill")
                } else if info.isEncrypted {
                    Label("Direct Connection, Encrypted", systemImage: "lock.fill")
                } else {
                    // A menu shows the second text as a subtitle, which wraps; one long label is cut off.
                    Label {
                        Text("Not Secure")
                        Text(SessionBanner.notEncryptedMessage)
                    } icon: {
                        Image(systemName: "lock.open")
                    }
                }
                if session.isShowingHDR {
                    Label("HDR", systemImage: "sun.max")
                }
                if case .unavailable(let reason) = session.features.audio {
                    Label {
                        Text("No Sound")
                        Text(reason.explanation)
                    } icon: {
                        Image(systemName: "speaker.slash")
                    }
                }
            }
        }
    }
}
