// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import SwiftUI
import TipKit

/// The way a toolbar goes from its corner button: along the top, or down the side.
enum ToolbarFlow {
    case row
    case column
}

/// The session's toolbar in full screen, which the app draws itself: the system stands its bar up only
/// on a closed iPhone Duo, keeps the touches beside its buttons, which here are the Mac's, and has no
/// button that fades.
///
/// It hangs from the corner where the system's bar has its last button. A row goes from there with
/// Disconnect at its other end; a column goes down from there with Disconnect at its top, as the system's
/// has it on the iPhone Duo. The rest is one piece of glass, placed from the button that folds it, so that
/// either can roll up into that button, and the row become the column on the way. Folded, the button fades
/// after a few seconds without a touch, so that nothing is left over the picture when a mouse is used, and
/// returns on a touch.
struct FullScreenToolbar: View {
    let session: SessionModel
    let flow: ToolbarFlow
    /// On its way from one flow to the other the bar goes through the button that folds it.
    var isRolledUp = false
    /// The way the system's own bar goes here.
    let systemFlow: ToolbarFlow
    /// Where the system's bar has its buttons, in the window's coordinates.
    let place: ToolbarPlace

    /// From one button to the next, about as the system's bars have them.
    private static let rowStep = 57.0
    private static let columnStep = 52.0
    /// From Disconnect to the button below it, which is another piece of glass.
    private static let pieceStep = 60.0

    private let hiddenControlsTip = HiddenControlsTip()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private var ui: SessionUIState { session.uiState }

    var body: some View {
        GeometryReader { proxy in
            if let button = place.button {
                let window = proxy.frame(in: .global)
                let hung = CGPoint(x: button.midX - window.minX, y: button.midY - window.minY)
                let leave = place.leave.map { CGPoint(x: $0.midX - window.minX, y: $0.midY - window.minY) }
                let top = systemFlow == .column ? leave ?? CGPoint(x: hung.x, y: hung.y - Self.pieceStep) : hung
                // The button that folds the bar, from which its glass goes.
                let corner = flow == .column ? CGPoint(x: top.x, y: top.y + Self.pieceStep) : hung
                let isLeading = corner.x < window.width / 2
                let otherEnd = flow == .column ? top : leave ?? CGPoint(x: window.width - corner.x, y: corner.y)
                let tools = shownTools(corner: corner, otherEnd: otherEnd, in: window.size)
                let isOut = ui.showsToolbar && !isRolledUp
                // With VoiceOver it stays, since the touch that brings it back cannot be found by ear.
                let showsButton = ui.showsToolbar || ui.isControlsHandleVisible || voiceOverEnabled
                ZStack {
                    if showsButton { glass(corner: corner, isLeading: isLeading, count: isOut ? tools.count + 2 : 1).transition(.opacity) }
                    if ui.showsToolbar {
                        leaveButton
                            .position(otherEnd)
                            .transition(.opacity)
                    }
                    if isOut {
                        ForEach(Array(tools.enumerated()), id: \.element) { index, tool in
                            SessionToolControl(session: session, tool: tool)
                                .overlay(alignment: .topTrailing) { if tool == .paste, session.clipboard.hasUnsentChange { newsMark } }
                                .modifier(BarSlot(position: position(flow == .column ? index + 1 : tools.count + 1 - index, from: corner, isLeading: isLeading), corner: corner))
                        }
                        Menu("More", systemImage: "ellipsis") { SessionMoreMenu(session: session, barTools: tools) }
                            .accessibilityIdentifier("more-menu")
                            .modifier(BarSlot(position: position(flow == .column ? tools.count + 1 : 1, from: corner, isLeading: isLeading), corner: corner))
                    }
                    if showsButton {
                        FoldToolbarButton(session: session, isShown: ui.showsToolbar, barEdge: flow == .row ? nil : isLeading ? .leading : .trailing)
                            .modifier(BarSlot(position: corner, corner: corner))
                    }
                    if showsHiddenControlsTip { tip(corner: corner, side: min(corner.x, window.width - corner.x), isLeading: isLeading).transition(.opacity) }
                    if isOut, let index = tools.firstIndex(of: .paste) {
                        let paste = position(flow == .column ? index + 1 : tools.count + 1 - index, from: corner, isLeading: isLeading)
                        PasteOptionsTipView(
                            button: CGRect(x: paste.x + window.minX - 19, y: paste.y + window.minY - 19, width: 38, height: 38),
                            barEdge: flow == .row ? nil : isLeading ? .leading : .trailing
                        )
                        .modifier(PlainControls())
                    }
                }
                .labelStyle(BarGlyphLabelStyle())
                .buttonStyle(BarGlyphButtonStyle())
                .toggleStyle(BarGlyphToggleStyle())
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .tint(.primary)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: ui.showsToolbar)
        .animation(reduceMotion ? nil : .smooth, value: place)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: ui.isControlsHandleVisible)
        .animation(reduceMotion ? nil : .smooth, value: ui.bottomObstruction)
        // Dark glass with light glyphs in either appearance: it floats over a remote screen and its
        // black surround, and has to read on both.
        .environment(\.colorScheme, .dark)
        .onChange(of: ui.isControlsHandleVisible) { _, isVisible in
            // The touch that brought the button back is what the tip asks for.
            if isVisible { hiddenControlsTip.invalidate(reason: .actionPerformed) }
        }
    }

    /// Those there is room for, beside the corner button and More; the rest is in the More menu.
    private func shownTools(corner: CGPoint, otherEnd: CGPoint, in window: CGSize) -> [SessionTool] {
        let tools = ui.toolbarTools.filter(session.offers)
        guard flow == .column else {
            var length = abs(corner.x - otherEnd.x)
            // Before iOS 27 the system's bar has its More menu beyond the corner button.
            if #unavailable(iOS 27) { length = max(length, window.width - 2 * min(otherEnd.x, window.width - otherEnd.x)) }
            return SessionTool.fitting(tools, room: Int((length - Self.pieceStep) / Self.rowStep) - 1)
        }
        // Folded like a laptop, only the upper half has the picture.
        let bottom = ui.isDeckDocked ? window.height / 2 : window.height - ui.bottomObstruction
        return SessionTool.fitting(tools, room: Int((bottom - 12 - (corner.y - BarGlyph.size / 2)) / Self.columnStep) - 2)
    }

    /// The nth place from the corner button.
    private func position(_ index: Int, from corner: CGPoint, isLeading: Bool) -> CGPoint {
        flow == .column
            ? CGPoint(x: corner.x, y: corner.y + Double(index) * Self.columnStep)
            : CGPoint(x: corner.x + (isLeading ? 1 : -1) * Double(index) * Self.rowStep, y: corner.y)
    }

    private func glass(corner: CGPoint, isLeading: Bool, count: Int) -> some View {
        let end = position(count - 1, from: corner, isLeading: isLeading)
        return Color.clear
            // The Mac gets no touch that falls between two buttons.
            .contentShape(.rect)
            .onTapGesture {}
            .glassEffect(.regular, in: .rect(cornerRadius: BarGlyph.size / 2))
            .frame(width: abs(end.x - corner.x) + BarGlyph.size, height: abs(end.y - corner.y) + BarGlyph.size)
            .position(x: (corner.x + end.x) / 2, y: (corner.y + end.y) / 2)
            .accessibilityHidden(true)
    }

    private var leaveButton: some View {
        Button("Disconnect", systemImage: "xmark") { session.disconnect() }
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityIdentifier("close-session")
    }

    private var newsMark: some View {
        Circle()
            .fill(.red)
            .frame(width: 9, height: 9)
            .padding(7)
            .allowsHitTesting(false)
    }

    /// In place of the button, the first time it has faded.
    private var showsHiddenControlsTip: Bool {
        !ui.showsToolbar && !ui.isControlsHandleVisible && !voiceOverEnabled && session.phase == .connected
    }

    private func tip(corner: CGPoint, side: Double, isLeading: Bool) -> some View {
        TipView(hiddenControlsTip)
            .frame(maxWidth: 340)
            .fixedSize(horizontal: false, vertical: true)
            // It is on the screen that it says to tap.
            .simultaneousGesture(TapGesture().onEnded { session.screenTouched() })
            .modifier(PlainControls())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeading ? .topLeading : .topTrailing)
            .padding(.top, corner.y - BarGlyph.size / 2)
            .padding(isLeading ? .leading : .trailing, side - BarGlyph.size / 2)
            .padding(isLeading ? .trailing : .leading, 16)
    }
}

/// For what is among the bar's buttons but not one of them.
private struct PlainControls: ViewModifier {
    func body(content: Content) -> some View {
        content.labelStyle(.automatic).buttonStyle(.automatic).tint(.accentColor)
    }
}

/// One button of the bar the app draws, which comes out of the corner and goes back into it.
private struct BarSlot: ViewModifier {
    let position: CGPoint
    let corner: CGPoint

    func body(content: Content) -> some View {
        content
            // A new glyph, as Full Screen gets, moves with the bar instead of waiting where it is going.
            .geometryGroup()
            .position(position)
            .transition(.offset(x: corner.x - position.x, y: corner.y - position.y).combined(with: .opacity))
            // On its way out a view would otherwise go behind the glass.
            .zIndex(1)
    }
}

/// A bar's glyph, its title for VoiceOver and, held, the Large Content Viewer.
private struct BarGlyphLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon
            .font(.system(size: 19, weight: .medium))
            .frame(width: BarGlyph.size, height: BarGlyph.size)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel { _ in configuration.title }
            .accessibilityShowsLargeContentViewer { configuration.title; configuration.icon }
    }
}

/// On, a tool is drawn on a lighter ground.
private struct BarGlyphToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .background(.primary.opacity(configuration.isOn ? 0.22 : 0), in: .circle.inset(by: 4))
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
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
