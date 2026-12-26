// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import RemoteDesktopCore
import RemoteDesktopInteraction
import SwiftUI
import MarionetteKit

/// What kind of key a key cap is, which decides its colour.
enum KeyTone {
    /// Letters, digits, punctuation.
    case character
    /// Modifiers and the other keys that do not type anything.
    case control
    /// A modifier that is latched or locked.
    case active

    func fill(isPressed: Bool, in colorScheme: ColorScheme) -> Color {
        let dark = colorScheme == .dark
        switch (self, isPressed) {
        case (.active, _): return .prominentFill
        case (.character, false): return dark ? Color(white: 0.42) : .white
        case (.character, true): return dark ? Color(white: 0.30) : Color(white: 0.72)
        case (.control, false): return dark ? Color(white: 0.28) : Color(white: 0.70)
        case (.control, true): return dark ? Color(white: 0.42) : .white
        }
    }
}

/// One key of an on-screen keyboard. A key cap is content, so it is an opaque surface, never glass.
/// It does not decide what a touch means: that is the session model's, or the deck's.
struct KeyCap<Label: View>: View {
    typealias Tone = KeyTone

    var tone: Tone = .control
    let accessibilityName: String
    var accessibilityValue = ""
    /// Whether a finger is on the key, when something else reads the touches (the Mac keyboard's
    /// deck). `nil`: the key reads its own.
    var pressed: Bool?
    var onTouch: (KeyTouch) -> Void = { _ in }
    /// VoiceOver's press.
    let onPress: () -> Void
    @ViewBuilder var label: Label

    @State private var isPressed = false

    var body: some View {
        label
            .modifier(KeyCapSurface(tone: tone, isPressed: pressed ?? isPressed))
            .overlay {
                if pressed == nil {
                    KeyTouchReader { touch in
                        switch touch {
                        case .began: isPressed = true
                        case .ended: isPressed = false
                        case .moved: break
                        }
                        onTouch(touch)
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(accessibilityName)
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits([.isButton, .isKeyboardKey])
            .accessibilityAction(.default, onPress)
    }
}

/// A key's face.
private struct KeyCapSurface: ViewModifier {
    let tone: KeyTone
    let isPressed: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(tone == .active ? Color.white : Color.primary)
            .background(tone.fill(isPressed: isPressed, in: colorScheme), in: .rect(cornerRadius: 6))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.25), radius: 0, y: 1)
            .contentShape(.rect)
    }
}

/// A button among the keys that acts on the deck rather than typing: it looks like a key that does
/// not type.
struct KeyCapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KeyCapSurface(tone: .control, isPressed: configuration.isPressed))
    }
}

/// A modifier key with its three states: off, on for the next key, and locked. It changes when a
/// finger lands on it, and back if that finger turns out to scroll the bar.
struct ModifierKeyCap: View {
    let session: SessionModel
    let modifier: ModifierLatch.Modifier
    /// Which of the modifier's keys this is; a full keyboard has a right-hand one too.
    var side: ModifierLatch.Side = .left
    var label: String?
    var pressed: Bool?
    @State private var undo: (() -> Void)?
    @ScaledMetric(relativeTo: .caption2) private var lockSize: CGFloat = 7

    var body: some View {
        let state = session.uiState.modifiers.state(of: modifier, side: side)
        KeyCap(
            tone: state == .off ? .control : .active,
            accessibilityName: Self.name(of: modifier),
            accessibilityValue: state == .off ? String(localized: "Off") : state == .oneShot ? String(localized: "On for the next key") : String(localized: "Locked"),
            pressed: pressed,
            onTouch: { touch in
                switch touch {
                case .began: undo = session.barModifierTouched(modifier, side: side)
                case .ended(.takenToScroll(hasMoved: true)): undo?()
                case .moved, .ended: break
                }
            },
            onPress: { session.tapModifier(modifier, side: side) }
        ) {
            VStack(spacing: 0) {
                Text(label ?? modifier.symbol)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                // The lock mark is what tells "locked" from "next key only" without relying on colour.
                Image(systemName: "lock.fill")
                    .font(.system(size: lockSize, weight: .bold))
                    .opacity(state == .locked ? 1 : 0)
                    .frame(height: lockSize + 1)
            }
            .padding(.top, 4)
        }
        .accessibilityHint("Tap for the next key, tap again to lock")
        .accessibilityIdentifier(side == .left || modifier == .function ? "modifier-\(modifier.rawValue)" : "modifier-\(modifier.rawValue)-right")
    }

    static func name(of modifier: ModifierLatch.Modifier) -> String {
        switch modifier {
        case .control: String(localized: "Control")
        case .option: String(localized: "Option")
        case .shift: String(localized: "Shift")
        case .command: String(localized: "Command")
        case .function: String(localized: "Function")
        }
    }
}

/// A key of the bar that sends one key code.
struct SessionKeyCap: View {
    let session: SessionModel
    let key: KeyCode
    let title: String
    let name: String
    var systemImage: String?
    var tone: KeyTone = .control
    /// Not state itself: it is read once more when the key has gone.
    @State private var touch = Touch()

    private final class Touch {
        var id: Int?
    }

    var body: some View {
        KeyCap(tone: tone, accessibilityName: name, onTouch: touched) {
            session.tapBarKey(key)
        } label: {
            AnyView(
                Group {
                    if let systemImage {
                        Image(systemName: systemImage)
                    } else {
                        Text(title)
                    }
                }
                .font(.system(.callout, design: .rounded).weight(.medium))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            )
        }
        .accessibilityIdentifier("key-\(name)")
    }

    private func touched(_ change: KeyTouch) {
        switch change {
        case .began:
            touch.id = session.barKeyTouched(key)
        case .moved:
            if let id = touch.id { session.barTouchMoved(id) }
        case .ended(let end):
            if let id = touch.id { session.barTouchEnded(id, end) }
            touch.id = nil
        }
    }
}
