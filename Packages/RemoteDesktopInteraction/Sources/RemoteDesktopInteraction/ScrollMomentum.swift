// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import RemoteDesktopCore

/// Scrolling that goes on by itself after a flick, slower and slower.
struct ScrollMomentum: Sendable, Hashable {
    /// How often it wants to move on.
    static let tickInterval = 1.0 / 60.0
    /// Longest step taken at once, so a late timer cannot fling the content.
    static let maximumTick = 0.1
    /// It decays as e^(-rate × t).
    static let decayRate = 3.0
    /// Finger speed (points per second) needed at lift for it to start, and below which it ends.
    static let startSpeed = 120.0
    static let stopSpeed = 12.0
    /// Fingers that rested this long before they lifted were stopping, not flicking.
    static let maximumPause = 0.1

    /// View points per second.
    private var velocity: ViewVector
    /// Remote pixels per view point, signed for the scroll direction.
    private let factor: Double
    private let position: PixelPoint
    private var target: PointerTarget
    private var lastTick: Double

    /// `nil` when the fingers were too slow for a flick.
    init?(velocity: ViewVector, factor: Double, position: PixelPoint, target: PointerTarget, time: Double) {
        guard velocity.length >= Self.startSpeed else { return nil }
        self.velocity = velocity
        self.factor = factor
        self.position = position
        self.target = target
        lastTick = time
    }

    var nextDeadline: Double { lastTick + Self.tickInterval }

    func began(_ context: InteractionContext) -> InteractionEffect { effect(0, 0, .began, context) }

    func cancelled(_ context: InteractionContext) -> InteractionEffect {
        var last = self
        last.target = context.target ?? target
        return last.effect(0, 0, .cancelled, context)
    }

    /// Scrolls on up to `time`. The last effect says when it is over.
    mutating func advance(to time: Double, _ context: InteractionContext) -> (effects: [InteractionEffect], isOver: Bool) {
        let elapsed = min(max(time - lastTick, 0), Self.maximumTick)
        guard elapsed > 0 else { return ([], false) }
        // e^(-x) for the small x of one tick, without needing libm.
        let x = Self.decayRate * elapsed
        let decay = 1 / (1 + x + x * x / 2)
        let travel = elapsed * (1 + decay) / 2
        let (deltaX, deltaY) = (velocity.dx * travel * factor, velocity.dy * travel * factor)
        velocity = velocity * decay
        lastTick = time
        target = context.target ?? target
        let step = effect(deltaX, deltaY, .changed, context)
        guard velocity.length < Self.stopSpeed else { return ([step], false) }
        return ([step, effect(0, 0, .ended, context)], true)
    }

    private func effect(_ deltaX: Double, _ deltaY: Double, _ phase: ScrollEvent.Phase, _ context: InteractionContext) -> InteractionEffect {
        .input(.scroll(ScrollEvent(
            display: target.display,
            position: position,
            deltaX: deltaX,
            deltaY: deltaY,
            isPrecise: true,
            phase: .none,
            momentumPhase: phase,
            modifiers: context.modifiers,
            layoutGeneration: target.layoutGeneration
        )))
    }
}
