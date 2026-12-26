// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import RemoteDesktopCore

/// How a finger left a key of the bar above the system keyboard.
public enum BarTouchEnd: Sendable, Hashable {
    case lifted(isInside: Bool)
    /// The bar took it to scroll. It moved, or stayed put while another finger did the scrolling.
    case takenToScroll(hasMoved: Bool)
    /// The key went away under it.
    case keyRemoved
}

/// Decides what the fingers on the keyboard bar's keys mean, modifiers excepted.
///
/// The bar scrolls, so a finger that lands on a key has not pressed it yet:
///
/// - Lifted from the key, it was a tap.
/// - Held still for ``SessionModel/keyHoldDelay``, it holds the key down until it lifts.
/// - Once it moves it holds nothing. When the bar scrolls, the finger is taken away, and nothing is sent.
/// - Another key or text while it waits comes after it: the key goes down first, as on a keyboard.
struct BarKeyTouches: Sendable, Hashable {
    private struct Finger: Sendable, Hashable {
        var id: Int
        var key: KeyCode
        var isDown = false
        var hasMoved = false

        var isWaiting: Bool { !isDown && !hasMoved }
    }

    /// In the order they landed.
    private var fingers: [Finger] = []

    mutating func began(_ id: Int, on key: KeyCode) {
        fingers.append(Finger(id: id, key: key))
    }

    mutating func moved(_ id: Int) {
        guard let index = index(of: id) else { return }
        fingers[index].hasMoved = true
    }

    /// The finger has been there for the hold delay. Returns its key if that is to go down.
    mutating func held(_ id: Int) -> KeyCode? {
        guard let index = index(of: id), fingers[index].isWaiting else { return nil }
        fingers[index].isDown = true
        return fingers[index].key
    }

    /// Another key or text is about to go out. Returns the keys that go down before it.
    ///
    /// - Parameter id: The finger the input comes from, if it is on the bar itself; those that landed
    ///   after it are not in its way.
    mutating func waiting(before id: Int? = nil) -> [KeyCode] {
        // A finger that was forgotten meanwhile brings nothing.
        guard let end = id == nil ? fingers.endIndex : id.flatMap(index(of:)) else { return [] }
        var keys: [KeyCode] = []
        for index in fingers.indices.prefix(end) where fingers[index].isWaiting {
            fingers[index].isDown = true
            keys.append(fingers[index].key)
        }
        return keys
    }

    enum Outcome: Sendable, Hashable {
        case nothing
        case tap(KeyCode)
        case release(KeyCode)
    }

    mutating func ended(_ id: Int, _ end: BarTouchEnd) -> Outcome {
        guard let index = index(of: id) else { return .nothing }
        let finger = fingers.remove(at: index)
        if finger.isDown { return .release(finger.key) }
        return end == .lifted(isInside: true) ? .tap(finger.key) : .nothing
    }

    private func index(of id: Int) -> Int? { fingers.firstIndex { $0.id == id } }
}
