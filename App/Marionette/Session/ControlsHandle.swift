// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import SwiftUI
import TipKit

/// What is left of the toolbar while it is folded away: a glass button that brings it back, where the
/// bar itself had it. It fades after a few seconds without a touch, so that nothing is left over the picture
/// when a mouse is used, and returns on a touch.
struct ControlsHandle: View {
    let session: SessionModel
    /// Where that button is in the bar, in the window's coordinates.
    let place: CGRect
    /// The side the system stands its bars up along, if it does.
    let barEdge: HorizontalEdge?

    private let hiddenControlsTip = HiddenControlsTip()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        // With VoiceOver it stays, since the touch that brings it back cannot be found by ear.
        let isVisible = session.uiState.isControlsHandleVisible || voiceOverEnabled
        GeometryReader { proxy in
            let window = proxy.frame(in: .global)
            let isLeading = place.midX < window.midX
            let side = (isLeading ? place.midX - window.minX : window.maxX - place.midX) - BarGlyph.size / 2
            ZStack(alignment: isLeading ? .topLeading : .topTrailing) {
                Color.clear
                // Faded means removed: a merely transparent view stops taking taps once shown again.
                if isVisible { handle.transition(.opacity) }
                if showsHiddenControlsTip {
                    TipView(hiddenControlsTip)
                        .frame(maxWidth: 340)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .padding(.top, place.midY - window.minY - BarGlyph.size / 2)
            .padding(isLeading ? .leading : .trailing, side)
            .padding(isLeading ? .trailing : .leading)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: isVisible)
        .animation(reduceMotion ? nil : .smooth, value: place)
        // Dark glass with light glyphs in either appearance: it floats over a remote screen and its
        // black surround, and has to read on both.
        .environment(\.colorScheme, .dark)
        .onChange(of: session.uiState.isControlsHandleVisible) { _, isVisible in
            // The touch that brought the handle back is what the tip asks for.
            if isVisible { hiddenControlsTip.invalidate(reason: .actionPerformed) }
        }
    }

    /// In place of the handle, the first time it has faded.
    private var showsHiddenControlsTip: Bool {
        !session.uiState.isControlsHandleVisible && !voiceOverEnabled && session.phase == .connected
    }

    private var handle: some View {
        Button {
            session.setControlsCollapsed(false)
        } label: {
            ToolbarGlyph(isShown: false, edge: barEdge).image
                .frame(width: BarGlyph.size, height: BarGlyph.size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Show Toolbar")
        .accessibilityShowsLargeContentViewer { Label { Text("Show Toolbar") } icon: { ToolbarGlyph(isShown: false, edge: barEdge).image } }
        .accessibilityIdentifier("expand-controls")
    }
}

/// Said once, when the handle of the folded toolbar fades for the first time and nothing on screen
/// shows how to get the controls back.
struct HiddenControlsTip: Tip {
    var title: Text { Text("Toolbar Button Is Hidden") }
    var message: Text? { Text("Tap the screen to show it again.") }
    var image: Image? { Image(systemName: "hand.tap") }
}

/// A plain glyph button that dims while it cannot be used, as the system's bar buttons do.
struct BarGlyphButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}

/// A glyph on glass of this app's own, sized like a bar button's.
struct BarGlyph: View {
    static let size: CGFloat = 44
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 19, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: Self.size, height: Self.size)
            .contentShape(.rect)
    }
}
