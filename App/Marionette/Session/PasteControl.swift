// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import TipKit
import UIKit
import MarionetteKit

/// Sends this device's clipboard to the remote computer and pastes it there, in one press. A dot
/// shows the clipboard has changed since it was last sent.
///
/// In the toolbar it is a plain glyph that reads the clipboard itself, so iOS may ask "Allow Paste?"
/// (Settings › Marionette › Paste from Other Apps allows it permanently): the system `PasteButton`
/// has no menu. On the bar above the keyboard the system control is used, as a key cap. ⌘V on a
/// hardware keyboard needs neither.
///
/// Held, the toolbar's glyph offers passwords as well: one from the system's password picker
/// (``PasswordEntryBar``), and the one the computer was signed in to with. Those are typed, and go on
/// no clipboard, so the glyph is there in every clipboard mode; with sharing off the clipboard's
/// text is typed too, as from the key cap.
struct SessionPasteControl: View {
    enum Placement {
        case toolbar
        case menu
        /// On the bar above the keyboard, which draws its controls as key caps.
        case keyCap
    }

    let session: SessionModel
    var placement = Placement.toolbar

    @State private var hasText = false

    private var hasNews: Bool { session.clipboard.hasUnsentChange }

    private func refresh() {
        hasText = UIPasteboard.general.hasStrings
    }

    var body: some View {
        if placement == .keyCap {
            HStack(alignment: .top, spacing: 2) {
                PasteButton(payloadType: String.self) { strings in
                    session.paste(strings.joined(separator: "\n"))
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.roundedRectangle(radius: 6))
                .tint(Color(uiColor: .systemGray))
                .frame(height: 36)
                .accessibilityIdentifier("accessory-paste")
                if hasNews { dot.padding(.top, 2) }
            }
            .animation(.snappy, value: hasNews)
        } else {
            Group {
                if placement == .menu {
                    Menu(SessionTool.paste.title, systemImage: SessionTool.paste.systemImage) { options }
                } else {
                    Menu {
                        options
                    } label: {
                        Label(SessionTool.paste.title, systemImage: SessionTool.paste.systemImage)
                    } primaryAction: {
                        if session.pasteDeviceClipboard() { PasteOptionsTip.hasPasted = true }
                    }
                    .overlay(alignment: .topTrailing) {
                        if hasNews { Circle().fill(.red).frame(width: 9, height: 9).padding(7).allowsHitTesting(false) }
                    }
                    .accessibilityHint("Pastes the clipboard. Press and hold to paste a password")
                }
            }
            .onAppear(perform: refresh)
            .onChange(of: hasNews) { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh() }
            .toolbarAccessibilityValue(hasNews ? String(localized: "New Contents") : nil, of: .paste)
            .accessibilityIdentifier("toolbar-paste")
            // While a password is entered this would paste past the field, to the computer.
            .disabled(!session.acceptsInput || session.uiState.isPasswordEntryPresented)
        }
    }

    private var options: some View {
        Section("Paste") {
            // Whether there is text at all can be asked without iOS's question. Inside the More menu
            // nothing keeps `hasText` up to date before the menu opens.
            Button("From Clipboard", systemImage: "doc.on.clipboard") { chose { session.pasteDeviceClipboard() } }
                .disabled(!(placement == .menu ? UIPasteboard.general.hasStrings : hasText))
                .accessibilityIdentifier("paste-clipboard")
            Button("Password…", systemImage: "key") { chose { session.setPasswordEntryPresented(true) } }
                .accessibilityIdentifier("paste-password")
            Button("Login Password", systemImage: "person.badge.key") { chose { session.pasteLoginPassword() } }
                .disabled(!session.hasLoginPassword)
                .accessibilityIdentifier("paste-login-password")
        }
    }

    /// Something was chosen from the menu, so the tip about it has nothing left to say.
    private func chose(_ action: () -> Void) {
        PasteOptionsTip().invalidate(reason: .actionPerformed)
        action()
    }

    private var dot: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 7, height: 7)
            .accessibilityElement()
            .accessibilityLabel("New Clipboard Contents")
            .accessibilityIdentifier("clipboard-changed")
            .transition(.scale.combined(with: .opacity))
    }
}

extension SessionModel {
    /// Pastes this device's clipboard, read here and now: a press is the moment iOS may ask "Allow
    /// Paste?". A clipboard without text is not read, since the question would be for nothing.
    /// Returns whether anything was pasted.
    @discardableResult
    func pasteDeviceClipboard() -> Bool {
        guard UIPasteboard.general.hasStrings, let text = UIPasteboard.general.string, !text.isEmpty else { return false }
        paste(text)
        return true
    }
}

/// Names the paste control's menu once the control has been used.
///
/// Shown under the toolbar rather than as a popover: while a popover is up, the first touch anywhere
/// only dismisses it, and the press and hold this tip asks for would open nothing.
struct PasteOptionsTip: Tip {
    /// Set by the first paste from the glyph.
    @Parameter static var hasPasted: Bool = false

    var title: Text { Text("Paste Passwords") }
    var message: Text? { Text("Press and hold for more ways to paste.") }

    var rules: [Rule] {
        #Rule(Self.$hasPasted) { $0 }
    }
}

/// The tip with its arrow at the toolbar's button: under a bar across the top, beside one at the side.
///
/// In place rather than as a popover: while a popover is up, the first touch anywhere only dismisses
/// it, and the press and hold this tip asks for would open nothing.
struct PasteOptionsTipView: View {
    /// In the window's coordinates.
    let button: CGRect
    let barEdge: HorizontalEdge?

    private static let width = 230.0

    var body: some View {
        GeometryReader { proxy in
            let window = proxy.frame(in: .global)
            let button = button.offsetBy(dx: -window.minX, dy: -window.minY)
            let edge: Edge = switch barEdge {
            case nil: .top
            case .leading: .leading
            case .trailing: .trailing
            }
            let x = switch barEdge {
            case nil: min(max(button.midX - Self.width / 2, 8), window.width - Self.width - 8)
            case .leading: button.maxX + 8
            case .trailing: button.minX - Self.width - 8
            }
            TipView(PasteOptionsTip(), arrowEdge: edge)
                .frame(width: Self.width)
                .fixedSize(horizontal: false, vertical: true)
                .alignmentGuide(.top) { barEdge == nil ? -button.maxY - 8 : $0.height / 2 - button.midY }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, x)
        }
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.colorScheme, .dark)
    }
}
