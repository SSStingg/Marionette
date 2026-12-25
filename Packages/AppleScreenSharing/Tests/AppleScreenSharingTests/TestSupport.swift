// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

@testable import AppleScreenSharing
import Synchronization
import Testing

/// Polls `condition` every 10 ms; records an issue if it is still false after `timeout`.
func until(_ what: String, timeout: Duration = .seconds(5), _ condition: () -> Bool) async {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("timed out waiting for \(what)")
            return
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// Time that stands still until a test puts it forward.
final class SteppedTime: Sendable {
    private struct State {
        var now = ContinuousClock.now
        var sleepers: [(until: ContinuousClock.Instant, wake: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    var nudgeClock: PointerNudgeClock {
        PointerNudgeClock(now: { self.state.withLock(\.now) }, sleep: { await self.sleep(until: $0) })
    }

    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now += duration
            defer { state.sleepers.removeAll { $0.until <= state.now } }
            return state.sleepers.filter { $0.until <= state.now }
        }
        for sleeper in due { sleeper.wake.resume() }
    }

    private func sleep(until instant: ContinuousClock.Instant) async {
        await withCheckedContinuation { wake in
            let isDue = state.withLock { state in
                if instant <= state.now { return true }
                state.sleepers.append((instant, wake))
                return false
            }
            if isDue { wake.resume() }
        }
    }
}
