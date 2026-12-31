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
/// both, the session's controls are in its toolbar (``SessionToolbar``).
struct SessionScreen: View {
    let session: SessionModel
    @Environment(\.launchOptions) private var launchOptions
    @State private var haptics = GestureHaptics()
    @State private var pictureInPicture: PictureInPicture?
    @State private var window = CGSize.zero
    /// Where the system would have the toolbar.
    @State private var ruler: ToolbarRuler?
    /// The device is one that folds. Once seen that stays so: what tells of it comes and goes with the
    /// bars and the clock, and the toolbar must not turn for that.
    @State private var isFoldable = false
    /// The clock follows ``ownsTheScreen`` by an animation of its own, or it would come and go at once.
    @State private var hidesClock = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// In full screen the toolbar goes down the side where the screen is narrow, and always on an iPhone
    /// Duo, so that it is the same open and closed. Out of it, it goes the way the system's would.
    private func flow(_ ruler: ToolbarRuler) -> ToolbarLayout.Flow {
        let isNarrow = horizontalSizeClass == .compact && verticalSizeClass != .compact
        return session.uiState.showsFullScreen && (isFoldable || isNarrow) ? .column : ruler.flow
    }

    /// Where the toolbar is, for what is laid out beside it. Nil for the moment until that is read.
    private var bar: ToolbarLayout? { ruler.map { ToolbarLayout(window: window, ruler: $0, flow: flow($0)) } }

    private var showsRemoteDisplay: Bool { session.phase.showsRemoteDisplay }

    /// The appearance the person chose, which this presentation's own dark override hides from its
    /// environment: a screen's traits are the system's.
    private var userColorScheme: ColorScheme {
        if let forced = launchOptions.appearance { return forced == .dark ? .dark : .light }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }
    /// The user's full screen with the whole screen to itself: only then are the system's own
    /// overlays and gestures held back. A window has no clock or home indicator to hide, and its
    /// edges are not the screen's.
    private var ownsTheScreen: Bool { showsRemoteDisplay && session.uiState.isFullScreen && !session.uiState.isWindowed }

    var body: some View {
        NavigationStack {
            content
                .onGeometryChange(for: CGSize.self) {
                    let insets = $0.safeAreaInsets
                    return CGSize(width: $0.size.width + insets.leading + insets.trailing, height: $0.size.height + insets.top + insets.bottom)
                } action: { window = $0 }
                .navigationTitle(session.title)
                .navigationSubtitle(session.statusLine)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { leaveButton } }
                // Over the remote display the toolbar is the app's own.
                .toolbarVisibility(showsRemoteDisplay ? .hidden : .automatic, for: .navigationBar)
                // The remote display's letterbox is black in either appearance; bars must read on it.
                .toolbarColorScheme(showsRemoteDisplay ? .dark : nil, for: .navigationBar)
        }
        .background {
            FoldableReader { if $0 || launchOptions.foldOverride != nil { isFoldable = true } }
            ToolbarRulerReader(isFoldable: isFoldable, showsClock: !ownsTheScreen) { ruler = $0 }.ignoresSafeArea()
        }
        .overlay {
            if showsRemoteDisplay, let ruler { SessionToolbar(session: session, ruler: ruler, flow: flow(ruler)) }
        }
        // The surround is black in either appearance, so the presentation is dark while the remote
        // display shows: the status bar takes its style from the presentation, not from the bars.
        // Sheets restore the person's own appearance.
        .preferredColorScheme(showsRemoteDisplay ? .dark : nil)
        // Full screen only: no clock or home indicator, and edge swipes go to the remote desktop
        // first (its Dock, menu bar, hot corners), so system gestures need a second swipe.
        .statusBarHidden(hidesClock)
        .onChange(of: ownsTheScreen, initial: true) { _, owns in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) { hidesClock = owns }
        }
        .persistentSystemOverlays(ownsTheScreen ? .hidden : .automatic)
        .defersSystemGestures(on: ownsTheScreen ? .all : [])
        .background {
            WindowModeProbe(override: launchOptions.isWindowedOverride) { session.setWindowed($0) }
        }
        .background {
            // Behind the remote screen, where the system takes the floating
            // window from when the app is left.
            if let pictureInPicture {
                PictureInPictureLayer(pictureInPicture: pictureInPicture)
            }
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
            if pictureInPicture == nil {
                pictureInPicture = PictureInPicture(session: session)
            }
            updatePictureInPicture()
        }
        .onChange(of: session.phase) { _, _ in updatePictureInPicture() }
        .onChange(of: session.isPictureInPictureEnabled) { _, _ in updatePictureInPicture() }
        .onChange(of: session.layout) { _, _ in
            // The shown display may have changed; the window follows it.
            pictureInPicture?.restartFeed()
        }
        .onChange(of: session.selectedDisplay?.id) { _, _ in
            pictureInPicture?.restartFeed()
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

    private func updatePictureInPicture() {
        pictureInPicture?.update(
            isEnabled: session.isPictureInPictureEnabled,
            isConnected: session.phase.showsRemoteDisplay)
    }

    private var spokenStatus: String {
        switch session.phase {
        case .connected: String(localized: "Connected")
        case .ended(let reason): reason.title
        case .failed(let failure): failure.title
        default: session.statusLine
        }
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
                RemoteDisplayStage(session: session, bar: bar)
            } deck: {
                InputDeck(session: session, bar: bar)
            }
        case .closed:
            Color.black.ignoresSafeArea()
        }
    }
}
