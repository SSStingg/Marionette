// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import AVFAudio
import Synchronization

/// The process-wide audio session, held by whoever needs it active: a session playing remote
/// sound, and the Picture in Picture window keeping the app running behind it.
///
/// The system session is one per process, so a holder letting go must not deactivate it under
/// another holder: the session is deactivated only when the last hold is released. Every
/// ``acquire()`` that returns true is paired with one ``release()``.
public final class SharedAudioSession: Sendable {
    public static let shared = SharedAudioSession()

    private struct State {
        var holds = 0
        var isActive = false
    }

    private let state = Mutex(State())
    private let activate: @Sendable () throws -> Void
    private let deactivate: @Sendable () throws -> Void

    private init() {
        activate = {
            #if !os(macOS)
            let session = AVAudioSession.sharedInstance()
            // Remote sound is the point of the session, so it plays with the silent switch on,
            // but it mixes with whatever else is playing instead of taking over.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            #endif
        }
        deactivate = {
            #if !os(macOS)
            try AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            #endif
        }
    }

    init(
        activate: @escaping @Sendable () throws -> Void,
        deactivate: @escaping @Sendable () throws -> Void
    ) {
        self.activate = activate
        self.deactivate = deactivate
    }

    /// Takes a hold, activating the session first if nobody holds it. False while it cannot be
    /// activated, in which case no hold is taken and the caller may try again later.
    public func acquire() -> Bool {
        state.withLock { state in
            if !state.isActive {
                guard (try? activate()) != nil else { return false }
                state.isActive = true
            }
            state.holds += 1
            return true
        }
    }

    /// Activates the session again for a hold already taken, after the system deactivated it
    /// under the holder (an interruption, a media-services reset). The hold count is unchanged.
    public func reactivate() -> Bool {
        state.withLock { state in
            guard state.holds > 0 else { return false }
            guard (try? activate()) != nil else {
                state.isActive = false
                return false
            }
            state.isActive = true
            return true
        }
    }

    /// Lets go of one hold, deactivating the session when the last one goes.
    public func release() {
        state.withLock { state in
            guard state.holds > 0 else { return }
            state.holds -= 1
            guard state.holds == 0, state.isActive else { return }
            state.isActive = false
            try? deactivate()
        }
    }
}
