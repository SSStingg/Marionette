// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import SwiftUI
import UIKit

/// The touch of one finger on a key, from landing to lifting.
enum KeyTouch {
    case began
    /// It moved further than a finger at rest does.
    case moved
    case ended(BarTouchEnd)
}

/// Reports the touch on a key in a bar that scrolls. A button or a SwiftUI gesture there says too
/// little: not that the finger moved, nor whether the bar took it.
struct KeyTouchReader: UIViewRepresentable {
    let changed: (KeyTouch) -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeUIView(context: Context) -> ReaderView {
        ReaderView()
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.recognizer.changed = changed
        view.isUserInteractionEnabled = isEnabled
    }

    final class ReaderView: UIView {
        fileprivate let recognizer = KeyTouchRecognizer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addGestureRecognizer(recognizer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { recognizer.keyRemoved() }
        }
    }
}

/// Follows a finger and never recognises anything. A recogniser, because a scroll view holds touches
/// back from the views in it for a moment, and the key would hear of its finger after a key pressed
/// with another.
private final class KeyTouchRecognizer: UIGestureRecognizer {
    var changed: ((KeyTouch) -> Void)?
    private var finger: UITouch?
    private var start = CGPoint.zero
    private var hasMoved = false
    private static let restingDistance: CGFloat = 6

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first else { return }
        // A finger that stops a bar still coasting is not on the key that happens to be under it.
        guard !isBarCoasting else {
            state = .failed
            return
        }
        finger = touch
        start = touch.location(in: nil)
        hasMoved = false
        changed?(.began)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        noteMovement()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger), let view else { return }
        // A finger at rest can roll over the edge of a small key as it lifts.
        let area = view.bounds.insetBy(dx: -Self.restingDistance, dy: -Self.restingDistance)
        finish(.lifted(isInside: area.contains(finger.location(in: view))))
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        takenToScroll()
        state = .failed
    }

    /// Also what is left to hear of a touch when the scroll view's pan takes it.
    override func reset() {
        super.reset()
        takenToScroll()
    }

    func keyRemoved() {
        guard finger != nil else { return }
        finger = nil
        // SwiftUI is in the middle of an update.
        DispatchQueue.main.async { [changed] in changed?(.ended(.keyRemoved)) }
    }

    private var isBarCoasting: Bool {
        var ancestor = view?.superview
        while let current = ancestor {
            if let bar = current as? UIScrollView { return bar.isDecelerating }
            ancestor = current.superview
        }
        return false
    }

    private func noteMovement() {
        guard let finger, !hasMoved else { return }
        let point = finger.location(in: nil)
        guard hypot(point.x - start.x, point.y - start.y) > Self.restingDistance else { return }
        hasMoved = true
        changed?(.moved)
    }

    private func takenToScroll() {
        // The movement that began the scroll may not have been heard of.
        noteMovement()
        finish(.takenToScroll(hasMoved: hasMoved))
    }

    private func finish(_ end: BarTouchEnd) {
        guard finger != nil else { return }
        finger = nil
        changed?(.ended(end))
    }
}
