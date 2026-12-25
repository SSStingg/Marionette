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
    /// Follows what the model says, one step at a time.
    @State private var fold: ToolbarFold
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(session: SessionModel) {
        self.session = session
        _fold = State(initialValue: Self.fold(of: session.uiState))
    }

    /// Where the toolbar comes to rest.
    private static func fold(of ui: SessionUIState) -> ToolbarFold {
        ui.showsToolbar ? .open : ui.showsFullScreen ? .gone : .button
    }

    private var toolbarLayout: ToolbarLayout {
        ToolbarLayout(window: window, barEdge: barEdge, isFullScreen: session.uiState.showsFullScreen)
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
                }
                .onGeometryChange(for: CGSize.self) {
                    let insets = $0.safeAreaInsets
                    return CGSize(width: $0.size.width + insets.leading + insets.trailing, height: $0.size.height + insets.top + insets.bottom)
                } action: { window = $0 }
                // Known before the toolbar is folded away, so that what is left is in place at once.
                .onGeometryChange(for: Double.self) { $0.safeAreaInsets.top } action: { if fold != .gone { toolbarPlace.topInset = $0 } }
                .background { BarButtonReader {
                    guard fold != .gone else { return }
                    toolbarPlace.button = $0
                    toolbarPlace.paste = $1
                } settled: {
                    if fold != .gone { placedLayout = toolbarLayout }
                } }
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { SessionToolbar(session: session, width: window.width, barEdge: barEdge, isFolded: fold != .open) }
                .toolbarVisibility(showsRemoteDisplay && fold == .gone ? .hidden : .automatic, for: .navigationBar)
                // The remote display's letterbox is black in either appearance; bars must read on it.
                .toolbarColorScheme(showsRemoteDisplay ? .dark : nil, for: .navigationBar)
        }
        .overlay {
            if hidesTitle, fold != .gone, barEdge == nil { BarGap().ignoresSafeArea() }
        }
        .overlay {
            if showsRemoteDisplay, fold == .open, session.uiState.toolbarTools.contains(.paste), let paste = toolbarPlace.paste {
                PasteOptionsTipView(button: paste, barEdge: barEdge).ignoresSafeArea()
            }
        }
        .overlay {
            if showsRemoteDisplay, fold == .gone {
                let layout = toolbarLayout
                if placedLayout != layout {
                    ToolbarMeasure(session: session, width: window.width, barEdge: barEdge, place: $toolbarPlace) { placedLayout = layout }
                }
                if let button = toolbarPlace.button {
                    ControlsHandle(session: session, place: button, barEdge: barEdge)
                        .ignoresSafeArea()
                }
            }
        }
        .task(id: Self.fold(of: session.uiState)) { await foldToolbar(Self.fold(of: session.uiState)) }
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

    /// Goes there by way of the bar with one button, into and out of which the system animates.
    private func foldToolbar(_ end: ToolbarFold) async {
        guard fold != end else { return }
        guard !reduceMotion, showsRemoteDisplay else {
            fold = end
            return
        }
        if fold == .open {
            withAnimation(.smooth) { fold = .button }
            if end == .gone { try? await Task.sleep(for: .seconds(0.6)) }
        } else if fold == .gone {
            UIWindow.crossFade { fold = .button }
            if end == .open { try? await Task.sleep(for: .seconds(0.1)) }
        }
        guard !Task.isCancelled, fold != end else { return }
        if end == .gone { UIWindow.crossFade { fold = .gone } } else { withAnimation(.smooth) { fold = end } }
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
                RemoteDisplayStage(session: session)
            } deck: {
                InputDeck(session: session, hiddenBarInset: fold == .gone ? toolbarPlace.topInset : nil, barEdge: barEdge)
            }
        case .closed:
            Color.black.ignoresSafeArea()
        }
    }
}
