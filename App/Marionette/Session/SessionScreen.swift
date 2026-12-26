// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import RemoteDesktopCore
import RemoteDesktopInteraction
import SwiftUI
import UIKit
import MarionetteKit

/// A session, from "Connecting…" to the live remote display.
///
/// Two presentations: with system chrome (title, clock, home indicator), the default; and full
/// screen, where the remote display has the whole screen and system gestures must be made twice. In
/// both, the session's controls are in the navigation bar (``SessionToolbar``); in full screen it can
/// be folded away.
struct SessionScreen: View {
    let session: SessionModel
    @Environment(\.launchOptions) private var launchOptions
    @State private var haptics = GestureHaptics()
    @State private var window = CGSize.zero
    /// The side the system stands the bar up along, if it does (iPhone Duo).
    @State private var barEdge: HorizontalEdge?
    @State private var toolbarPlace = ToolbarPlace()
    /// The layout that ``toolbarPlace`` is of.
    @State private var placedLayout: ToolbarLayout?
    @State private var stage: BarStage
    /// The way the app's own bar goes at the moment.
    @State private var flow = ToolbarFlow.row
    @State private var isRolledUp = false
    @State private var isFolded: Bool
    /// The bar's buttons out of full screen, to go back to.
    @State private var systemPlace: (layout: ToolbarLayout, place: ToolbarPlace)?
    @State private var canFold = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Which bar is on screen: the system's out of full screen, the app's own in it.
    private enum BarStage {
        case system
        case own
        /// Both, for the moment the system's takes to come back.
        case handover
    }

    init(session: SessionModel) {
        self.session = session
        _stage = State(initialValue: session.uiState.showsFullScreen ? .own : .system)
        _isFolded = State(initialValue: !session.uiState.showsToolbar)
    }

    private var toolbarLayout: ToolbarLayout {
        ToolbarLayout(window: window, barEdge: barEdge, isFullScreen: session.uiState.showsFullScreen)
    }

    private var systemFlow: ToolbarFlow { barEdge == nil ? .row : .column }

    /// In full screen the bar goes down the side where the screen is narrow, and always on an iPhone
    /// Duo, so that it is the same bar open and closed.
    private var fullScreenFlow: ToolbarFlow {
        let isNarrow = horizontalSizeClass == .compact && verticalSizeClass != .compact
        return barEdge != nil || canFold || isNarrow ? .column : .row
    }

    private var showsOwnBar: Bool { showsRemoteDisplay && (hidesTitle || stage != .system) }

    /// What the bar in full screen takes from the window's edges, for what is laid out beside it. Nil
    /// for the moment until its place is known.
    private var barInsets: EdgeInsets? {
        guard hidesTitle else { return EdgeInsets() }
        guard let button = toolbarPlace.clearOfCorners.button else { return nil }
        let half = BarGlyph.size / 2
        if fullScreenFlow == .row { return EdgeInsets(top: button.midY + half, leading: 0, bottom: 0, trailing: 0) }
        return button.midX < window.width / 2
            ? EdgeInsets(top: 0, leading: button.midX + half, bottom: 0, trailing: 0)
            : EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: window.width - button.midX + half)
    }

    private var showsRemoteDisplay: Bool { session.phase.showsRemoteDisplay }

    /// The appearance the person chose, which this presentation's own dark override hides from its
    /// environment: a screen's traits are the system's.
    private var userColorScheme: ColorScheme {
        if let forced = launchOptions.appearance { return forced == .dark ? .dark : .light }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }
    /// No title: the user's full screen, or a window smaller than the screen (iPad), where a
    /// session is always shown this way.
    private var hidesTitle: Bool { showsRemoteDisplay && session.uiState.showsFullScreen }
    private var title: String { hidesTitle ? "" : session.title }
    private var subtitle: String { hidesTitle ? "" : session.statusLine }
    /// The user's full screen with the whole screen to itself: only then are the system's own
    /// overlays and gestures held back. A window has no clock or home indicator to hide, and its
    /// edges are not the screen's.
    private var ownsTheScreen: Bool { showsRemoteDisplay && session.uiState.isFullScreen && !session.uiState.isWindowed }

    var body: some View {
        NavigationStack {
            content
                .background {
                    VerticalBarEdgeReader { edge in
                        Color.clear.onChange(of: edge, initial: true) { barEdge = edge }
                    }
                    FoldableReader { canFold = $0 || launchOptions.foldOverride != nil }
                }
                .onGeometryChange(for: CGSize.self) {
                    let insets = $0.safeAreaInsets
                    return CGSize(width: $0.size.width + insets.leading + insets.trailing, height: $0.size.height + insets.top + insets.bottom)
                } action: { window = $0 }
                .onGeometryChange(for: Double.self) { $0.safeAreaInsets.top } action: { if !showsOwnBar { toolbarPlace.topInset = $0 } }
                .background { BarButtonReader {
                    if !showsOwnBar { (toolbarPlace.button, toolbarPlace.leave, toolbarPlace.paste) = ($0, $1, $2) }
                } settled: {
                    if !showsOwnBar { placedLayout = toolbarLayout }
                } }
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { SessionToolbar(session: session, width: window.width, barEdge: barEdge, isFolded: isFolded) }
                .toolbarVisibility(showsRemoteDisplay && (hidesTitle || stage == .own) ? .hidden : .automatic, for: .navigationBar)
                // The remote display's letterbox is black in either appearance; bars must read on it.
                .toolbarColorScheme(showsRemoteDisplay ? .dark : nil, for: .navigationBar)
        }
        .overlay {
            if showsRemoteDisplay, !showsOwnBar, !isFolded, session.uiState.toolbarTools.contains(.paste), let paste = toolbarPlace.paste {
                PasteOptionsTipView(button: paste, barEdge: barEdge).ignoresSafeArea()
            }
        }
        .overlay {
            if hidesTitle, placedLayout != toolbarLayout {
                let layout = toolbarLayout
                // Until it has settled the place is of no layout: the window may go back to the last one.
                let place = Binding { toolbarPlace } set: { (toolbarPlace, placedLayout) = ($0, nil) }
                ToolbarMeasure(session: session, width: window.width, barEdge: barEdge, place: place) { placedLayout = layout }
            }
            if showsOwnBar {
                FullScreenToolbar(session: session, flow: stage == .system ? systemFlow : flow, isRolledUp: isRolledUp, systemFlow: systemFlow, place: toolbarPlace.clearOfCorners)
                    .ignoresSafeArea()
            }
        }
        .task(id: [showsRemoteDisplay, hidesTitle, fullScreenFlow == .column]) { await changeBar() }
        .onChange(of: session.uiState.showsToolbar) { _, shows in
            withAnimation(reduceMotion ? nil : .smooth) { isFolded = !shows }
        }
        // The surround is black in either appearance, so the presentation is dark while the remote
        // display shows: the status bar takes its style from the presentation, not from the bars.
        // Sheets restore the person's own appearance.
        .preferredColorScheme(showsRemoteDisplay ? .dark : nil)
        // Full screen only: no clock or home indicator, and edge swipes go to the remote desktop
        // first (its Dock, menu bar, hot corners), so system gestures need a second swipe.
        .statusBarHidden(ownsTheScreen)
        .persistentSystemOverlays(ownsTheScreen ? .hidden : .automatic)
        .defersSystemGestures(on: ownsTheScreen ? .all : [])
        .background {
            WindowModeProbe(override: launchOptions.isWindowedOverride) { session.setWindowed($0) }
        }

        .sheet(item: pendingPrompt) { pending in
            PromptSheet(pending: pending, broker: session.prompts, computerName: session.title)
                .preferredColorScheme(userColorScheme)
        }
        .sheet(isPresented: Binding(get: { session.uiState.isFilesPresented }, set: { session.setFilesPresented($0) })) {
            FilesSheet(session: session)
                .preferredColorScheme(userColorScheme)
        }
        // Connection status changes on its own, so it is announced.
        .onChange(of: spokenStatus) { _, status in
            AccessibilityNotification.Announcement(status).post()
        }
        .onChange(of: session.phase == .connected, initial: true) { _, connected in
            // Watching a remote screen is not "idle", even with no touches.
            UIApplication.shared.isIdleTimerDisabled = connected
        }
        .onAppear {
            session.onFeedback = { [haptics] in haptics.play($0) }
            ExternalDisplayController.shared.sessionAppeared(session)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            // The session stays open behind the library: nothing may stay pressed meanwhile. (App
            // lifecycle events reach every session from `SessionLifecycle`.)
            session.releaseAllInput()
            session.captureThumbnail()
            ExternalDisplayController.shared.sessionDisappeared(session)
        }
    }

    private var spokenStatus: String {
        switch session.phase {
        case .connected: String(localized: "Connected")
        case .ended(let reason): reason.title
        case .failed(let failure): failure.title
        default: session.statusLine
        }
    }

    /// From the system's bar to the app's own and back. Each takes over where the other has its buttons.
    private func changeBar() async {
        guard showsRemoteDisplay else {
            stage = session.uiState.showsFullScreen ? .own : .system
            flow = fullScreenFlow
            return
        }
        if hidesTitle {
            if stage == .system {
                if let placedLayout { systemPlace = (placedLayout, toolbarPlace) }
                flow = systemFlow
                stage = .own
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
            }
            stage = .own
            await turnBar(to: fullScreenFlow)
        } else if stage != .system {
            await turnBar(to: systemFlow)
            guard !Task.isCancelled else { return }
            stage = .handover
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            stage = .system
        }
    }

    /// Rolls the app's bar up into its button and out of it the other way.
    private func turnBar(to flow: ToolbarFlow) async {
        let turns = flow != self.flow && !reduceMotion
        if turns {
            withAnimation(.smooth(duration: 0.28)) { isRolledUp = true }
            try? await Task.sleep(for: .milliseconds(200))
            // The next change, which rolls it out again, has begun.
            guard !Task.isCancelled else { return }
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.38)) {
            self.flow = flow
            isRolledUp = false
            if !hidesTitle {
                let isKnown = systemPlace?.layout == toolbarLayout
                if isKnown, let systemPlace { toolbarPlace = systemPlace.place }
                placedLayout = isKnown ? toolbarLayout : nil
            }
        }
        // A spring goes on after its duration, and the system's bar takes over only from one at rest.
        if !reduceMotion { try? await Task.sleep(for: .milliseconds(600)) }
    }

    private var pendingPrompt: Binding<PromptBroker.Pending?> {
        // While the Files sheet is up it shows the questions itself; two sheets cannot share them.
        Binding(
            get: { session.uiState.isFilesPresented ? nil : session.prompts.pending },
            set: { if $0 == nil, !session.uiState.isFilesPresented { session.prompts.cancelPending() } }
        )
    }

    @ViewBuilder
    private var content: some View {
        switch session.phase {
        case .connecting(let step):
            ConnectingView(session: session, step: step)
                .modifier(StagePaneProbe(session: session))
        case .failed(let failure):
            FailureView(session: session, failure: failure)
        case .connected, .reconnecting, .ended:
            SessionArrangement(foldOverride: launchOptions.foldOverride, onPoseChange: { session.setDeckDocked($0 == .docked) }) {
                RemoteDisplayStage(session: session, measuredBarInsets: barInsets)
            } deck: {
                InputDeck(session: session, hiddenBarInset: showsOwnBar ? toolbarPlace.clearOfCorners.topInset : nil, barEdge: barEdge)
            }
        case .closed:
            Color.black.ignoresSafeArea()
        }
    }
}
