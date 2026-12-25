// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import RemoteDesktopCore
import RemoteDesktopInteraction
import SwiftUI

/// The session's controls, all in the navigation bar: Disconnect, and as one piece of glass Hide
/// Toolbar, the tools the user chose, and a More menu with everything else. What does not fit moves to
/// that menu by itself.
///
/// The bar hangs from the top trailing corner, and that glass rolls up into Hide Toolbar at its near
/// end: the top of a bar at the side, the trailing end of one across the top. For that they have to be
/// one piece: a group apart only fades.
///
/// No button gives its place to another one: what a second tap does has to be what the first did, or
/// its opposite.
struct SessionToolbar: ToolbarContent {
    let session: SessionModel
    /// The bar's. Before iOS 27 a bar does not move what does not fit to its menu by itself.
    let width: Double
    /// The side the system stands the bar up along, if it does (iPhone Duo).
    let barEdge: HorizontalEdge?
    /// The tools and the More menu are folded into the button that brings them back.
    var isFolded = false

    var body: some ToolbarContent {
        let showsSession = session.phase.showsRemoteDisplay
        if #available(iOS 27, *) {
            ToolbarItem(placement: .topBarLeading) { leaveButton }.visibilityPriority(.high)
        } else {
            ToolbarItem(placement: .topBarLeading) { leaveButton }
        }
        if showsSession, barEdge != nil { foldItem }
        if showsSession, !isFolded {
            let tools = barTools
            if #available(iOS 27, *) {
                ForEach(tools) { tool in
                    ToolbarItem(placement: .topBarTrailing) { SessionToolControl(session: session, tool: tool) }
                        .visibilityPriority(tool.staysInBar ? .high : .automatic)
                }
                ToolbarOverflowMenu { SessionMoreMenu(session: session, barTools: tools) }
            } else {
                ForEach(tools) { tool in
                    ToolbarItem(placement: .topBarTrailing) { SessionToolControl(session: session, tool: tool) }
                }
                ToolbarItemGroup(placement: .secondaryAction) { SessionMoreMenu(session: session, barTools: tools) }
            }
        }
        if showsSession, barEdge == nil { foldItem }
    }

    @ToolbarContentBuilder
    private var foldItem: some ToolbarContent {
        if #available(iOS 27, *) {
            // Pinned, it is beyond the More menu too.
            ToolbarItem(placement: barEdge == nil ? .topBarPinnedTrailing : .topBarTrailing) { FoldToolbarButton(session: session, isShown: !isFolded, barEdge: barEdge) }
                .visibilityPriority(.high)
        } else {
            ToolbarItem(placement: .topBarTrailing) { FoldToolbarButton(session: session, isShown: !isFolded, barEdge: barEdge) }
        }
    }

    private var barTools: [SessionTool] {
        let tools = session.uiState.toolbarTools.filter(session.offers)
        // A keyboard or the deck takes the lower part of a bar at the side. The system keyboard has a key
        // that puts it away; the deck has not.
        if barEdge != nil, session.uiState.deckSurface != nil { return tools.filter { $0 == .inputPanel } }
        if barEdge != nil, session.uiState.bottomObstruction > 0 { return [] }
        if #available(iOS 27, *) { return tools }
        return SessionTool.fitting(tools, in: width, isWindowed: session.uiState.isWindowed)
    }

    @ViewBuilder
    private var leaveButton: some View {
        if session.phase.isConnecting {
            Button("Cancel", role: .cancel) { session.disconnect() }
        } else {
            Button("Disconnect", systemImage: "xmark", role: .close) { session.disconnect() }
                .accessibilityIdentifier("close-session")
        }
    }
}

private struct FoldToolbarButton: View {
    let session: SessionModel
    let isShown: Bool
    let barEdge: HorizontalEdge?

    var body: some View {
        Button {
            session.setControlsCollapsed(isShown)
        } label: {
            Label { Text(isShown ? "Hide Toolbar" : "Show Toolbar") } icon: { ToolbarGlyph(isShown: isShown, edge: barEdge).image }
        }
        .accessibilityIdentifier(isShown ? "collapse-controls" : "expand-controls")
    }
}

/// The symbol that hides the toolbar and shows it again: a screen with its bar where the bar is, and a
/// chevron the way the bar goes, into its near end and out of it.
struct ToolbarGlyph {
    let isShown: Bool
    /// The side the bar stands along, or nil at the top.
    let edge: HorizontalEdge?

    /// One image, since a menu shows no other kind of icon.
    var image: Image { Image(uiImage: drawn) }

    private var drawn: UIImage {
        // The names, and the middle of what the bar leaves free.
        let (screenName, chevronName, middle) = switch edge {
        case nil: ("rectangle.topthird.inset.filled", isShown ? "chevron.forward" : "chevron.backward", CGPoint(x: 0.5, y: 0.65))
        case .leading: ("rectangle.leadingthird.inset.filled", isShown ? "chevron.up" : "chevron.down", CGPoint(x: 0.63, y: 0.5))
        case .trailing: ("rectangle.trailingthird.inset.filled", isShown ? "chevron.up" : "chevron.down", CGPoint(x: 0.37, y: 0.5))
        }
        guard let screen = UIImage(systemName: screenName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)),
              let chevron = UIImage(systemName: chevronName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .black))
        else { return UIImage() }
        return UIGraphicsImageRenderer(size: screen.size).image { _ in
            screen.draw(at: .zero)
            chevron.draw(at: CGPoint(x: screen.size.width * middle.x - chevron.size.width / 2, y: screen.size.height * middle.y - chevron.size.height / 2))
        }.withRenderingMode(.alwaysTemplate)
    }
}

extension SessionModel {
    /// Enters or leaves full screen. Without the clock above it, a bar at the side is higher up.
    func changeFullScreen(_ fullScreen: Bool) {
        UIWindow.crossFade { setFullScreen(fullScreen) }
    }
}

extension UIWindow {
    /// Makes a change that moves the bars, and fades from what was on screen to the outcome. The system
    /// moves its bars in one step, whatever the animation, and a moment after the views under them.
    static func crossFade(_ change: () -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive && $0.keyWindow != nil }?.keyWindow
        let before = window?.snapshotView(afterScreenUpdates: false)
        if let before {
            before.isUserInteractionEnabled = false
            window?.addSubview(before)
        }
        change()
        guard let before else { return }
        UIView.animate(withDuration: 0.25, delay: 0.1) { before.alpha = 0 } completion: { _ in before.removeFromSuperview() }
    }
}

/// Where the toolbar would be while it is gone from full screen: a copy of the bar that is laid out by the
/// system as the bar itself is, on any device and in any window, but neither seen nor touched. (An
/// invisible bar in place would still take the touches meant for the remote display.) It is there only
/// until it is ``settled``: VoiceOver finds its buttons, whatever is said about them.
struct ToolbarMeasure: View {
    let session: SessionModel
    let width: Double
    let barEdge: HorizontalEdge?
    @Binding var place: ToolbarPlace
    let settled: () -> Void

    var body: some View {
        NavigationStack {
            Color.clear
                .onGeometryChange(for: Double.self) { $0.safeAreaInsets.top } action: { if $0 > 0 { place.topInset = $0 } }
                .background { BarButtonReader { button, _ in place.button = button } settled: { settled() } }
                .toolbar { SessionToolbar(session: session, width: width, barEdge: barEdge, isFolded: true) }
                .navigationBarTitleDisplayMode(.inline)
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

/// Asks the system where it put Hide Toolbar and Paste in the bar this view is under. A bar's button
/// says nothing of its place to SwiftUI, and a plain view, which would, is not put in a bar at the side.
struct BarButtonReader: UIViewControllerRepresentable {
    let moved: (_ fold: CGRect, _ paste: CGRect?) -> Void
    /// The buttons have had the time to get to where they stay.
    var settled: (() -> Void)?

    func makeUIViewController(context: Context) -> Reader { Reader() }

    func updateUIViewController(_ reader: Reader, context: Context) {
        reader.moved = moved
        reader.settled = settled
        reader.readSoon()
    }

    final class Reader: UIViewController {
        var moved: ((CGRect, CGRect?) -> Void)?
        var settled: (() -> Void)?
        private var reading: Task<Void, Never>?
        private var hasRead = false

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            readSoon()
        }

        /// The bar lays its buttons out after the view under it, and may move them there.
        func readSoon() {
            reading?.cancel()
            reading = Task { [weak self] in
                for delay in [0, 50, 150, 400] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard !Task.isCancelled else { return }
                    self?.read()
                }
                // Without the button's place nothing on screen would bring the toolbar back.
                while let self, !hasRead {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    read()
                }
                self?.settled?()
            }
        }

        private func read() {
            guard let window = view.window, let bar = navigationController?.topViewController?.navigationItem else { return }
            let buttons = (bar.leadingItemGroups + bar.trailingItemGroups + [bar.pinnedTrailingGroup].compactMap(\.self)).flatMap(\.barButtonItems)
            func place(of titles: String...) -> CGRect? {
                buttons.first { titles.contains($0.title ?? "") }?.frame(in: window).flatMap { $0.isEmpty ? nil : $0 }
            }
            guard let fold = place(of: String(localized: "Hide Toolbar"), String(localized: "Show Toolbar")) else { return }
            hasRead = true
            moved?(fold, place(of: SessionTool.paste.title))
        }
    }
}

/// Gives the remote display the touches between the buttons of a bar across the top, which the bar
/// would keep: in full screen the Mac's menu bar is there. Laid over everything; its buttons and the
/// rest of the screen are left alone.
struct BarGap: UIViewRepresentable {
    func makeUIView(context: Context) -> GapView { GapView() }
    func updateUIView(_ view: GapView, context: Context) {}

    final class GapView: UIView {
        private weak var display: InputCaptureView?

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            if display?.window == nil { display = window.flatMap(Self.display) }
            guard let display,
                  let navigation = sequence(first: display as UIResponder, next: \.next).first(where: { $0 is UINavigationController }) as? UINavigationController,
                  navigation.navigationBar.convert(navigation.navigationBar.bounds, to: self).contains(point),
                  let item = navigation.topViewController?.navigationItem,
                  let leading = frame(of: item.leadingItemGroups), let trailing = frame(of: item.trailingItemGroups + [item.pinnedTrailingGroup].compactMap(\.self))
            else { return nil }
            let (left, right) = leading.minX < trailing.minX ? (leading, trailing) : (trailing, leading)
            guard point.x > left.maxX + 12, point.x < right.minX - 12 else { return nil }
            return display.point(inside: convert(point, to: display), with: event) ? display : nil
        }

        /// The More menu is not among the groups, but between those that are.
        private func frame(of groups: [UIBarButtonItemGroup]) -> CGRect? {
            let frames = groups.flatMap(\.barButtonItems).compactMap { $0.frame(in: self) }.filter { !$0.isEmpty }
            return frames.isEmpty ? nil : frames.reduce(.null) { $0.union($1) }
        }

        private static func display(in view: UIView) -> InputCaptureView? {
            if let capture = view as? InputCaptureView, capture.surface == .stage { return capture }
            return view.subviews.lazy.compactMap { display(in: $0) }.first
        }
    }
}

/// How much of the toolbar there is. The system animates its bar into one button, but does not let
/// touches through beside it, nor the button fade: in full screen ``ControlsHandle`` then takes its
/// place.
enum ToolbarFold {
    case open
    /// The bar with the one button: folded out of full screen, or on the way to either of the others.
    case button
    /// Folded in full screen.
    case gone
}

/// What decides where the bar's buttons are.
struct ToolbarLayout: Equatable {
    var window = CGSize.zero
    var barEdge: HorizontalEdge?
    var isFullScreen = false
}

struct ToolbarPlace: Equatable {
    /// The button that folds it and brings it back, in the window's coordinates.
    var button: CGRect?
    /// Paste, or the More menu where that has no room.
    var paste: CGRect?
    /// What the bar takes at the top, the system's own reserve included.
    var topInset: Double?
}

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
            session.changeFullScreen(!isOn)
        }
        .accessibilityIdentifier(isOn ? "exit-full-screen" : "enter-full-screen")
    }

    private var inputMode: some View {
        let mode = session.uiState.inputMode
        return Button(tool.title, systemImage: mode == .touch ? tool.systemImage : "cursorarrow.motionlines") {
            session.toggleInputMode()
        }
        .toolbarAccessibilityValue(mode == .touch ? String(localized: "Direct Input") : String(localized: "Trackpad"), of: tool)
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
    /// A tool's state for VoiceOver. In its label, as a bar does not pass on an accessibility value
    /// (iOS 27).
    func toolbarAccessibilityValue(_ value: String?, of tool: SessionTool) -> some View {
        accessibilityLabel(value.map { "\(tool.title), \($0)" } ?? tool.title)
    }
}

/// What the More menu always holds: the tools that are not in the bar, what the computer can be
/// told to do, and the connection.
private struct SessionMoreMenu: View {
    let session: SessionModel
    let barTools: [SessionTool]

    var body: some View {
        let others = SessionTool.others(than: barTools).filter(session.offers)
        ForEach(others.filter { $0 != .curtain }) { SessionToolControl(session: session, tool: $0, isInMenu: true) }
        if !session.features.remoteActions.isEmpty || others.contains(.curtain) {
            // A menu of its own: the bar adds what did not fit below all this, and that has to be in
            // reach without scrolling.
            Menu("On the Computer", systemImage: "desktopcomputer") {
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
