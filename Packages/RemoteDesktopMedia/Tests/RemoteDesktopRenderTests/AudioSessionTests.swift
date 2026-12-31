// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

@testable import RemoteDesktopRender
import Synchronization
import Testing

private struct ActivationFailure: Error {}

/// Counts activations and deactivations, and can be told to fail activation.
private final class FakeAudioSession: Sendable {
    private struct Counts {
        var activations = 0
        var deactivations = 0
        var failsActivation = false
    }

    private let counts = Mutex(Counts())

    var activations: Int { counts.withLock { $0.activations } }
    var deactivations: Int { counts.withLock { $0.deactivations } }

    func failActivation(_ fails: Bool) {
        counts.withLock { $0.failsActivation = fails }
    }

    func makeSession() -> SharedAudioSession {
        SharedAudioSession(
            activate: {
                let fails = self.counts.withLock { counts in
                    counts.activations += 1
                    return counts.failsActivation
                }
                if fails { throw ActivationFailure() }
            },
            deactivate: {
                self.counts.withLock { $0.deactivations += 1 }
            }
        )
    }
}

struct AudioSessionTests {
    @Test func lastReleaseDeactivates() {
        let fake = FakeAudioSession()
        let session = fake.makeSession()

        #expect(session.acquire())
        #expect(session.acquire())
        #expect(fake.activations == 1, "the second hold does not activate again")

        session.release()
        #expect(fake.deactivations == 0, "one hold remains, so the session stays active")

        session.release()
        #expect(fake.deactivations == 1, "the last hold deactivates")
    }

    @Test func releaseWithoutAHoldDoesNothing() {
        let fake = FakeAudioSession()
        let session = fake.makeSession()

        session.release()
        #expect(fake.deactivations == 0)

        #expect(session.acquire())
        session.release()
        session.release()
        #expect(fake.deactivations == 1, "an extra release does not deactivate twice")
    }

    @Test func failedActivationTakesNoHold() {
        let fake = FakeAudioSession()
        let session = fake.makeSession()
        fake.failActivation(true)

        #expect(!session.acquire())
        session.release()
        #expect(fake.deactivations == 0, "nothing was held, so nothing is deactivated")

        fake.failActivation(false)
        #expect(session.acquire(), "activation is tried again on the next acquire")
        session.release()
        #expect(fake.deactivations == 1)
    }

    @Test func reactivateKeepsTheHoldCount() {
        let fake = FakeAudioSession()
        let session = fake.makeSession()

        #expect(!session.reactivate(), "nothing held, nothing to reactivate")
        #expect(fake.activations == 0)

        #expect(session.acquire())
        #expect(session.reactivate())
        #expect(fake.activations == 2, "the session is activated again for the same hold")

        session.release()
        #expect(fake.deactivations == 1, "one release still lets go of the only hold")
    }

    @Test func acquireAfterFailedReactivationActivatesAgain() {
        let fake = FakeAudioSession()
        let session = fake.makeSession()

        #expect(session.acquire())
        fake.failActivation(true)
        #expect(!session.reactivate(), "the system would not reactivate it")

        fake.failActivation(false)
        #expect(session.acquire(), "a new holder activates the session again")
        session.release()
        #expect(fake.deactivations == 0, "the first hold remains")
        session.release()
        #expect(fake.deactivations == 1)
    }
}
