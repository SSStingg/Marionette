// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Adapted from OpenScreens (https://github.com/burakgon/OpenScreens),
// Copyright © 2026 burakgon and contributors, licensed under GPL-3.0:
// the sample-buffer Picture in Picture window, its frame pacer, and the
// audio-session keep-alive behind it. Marionette is GPL-3.0-or-later.

import AVFoundation
import AVKit
import CoreVideo
import MarionetteKit
import QuartzCore
import RemoteDesktopCore
import RemoteDesktopRender
import SwiftUI
import Synchronization
import UIKit

/// Shows a session's remote screen in Picture in Picture, so leaving the app
/// keeps the session connected behind a floating window that can be kept an
/// eye on from another app.
///
/// The system's floating window shows a sample-buffer layer, given the
/// pictures the session shows on its own screen, as they are: nothing is
/// copied or drawn on the way, and the layer scales them to the window. The
/// locally drawn pointer is not in those pictures, so the window shows no
/// cursor. With several displays, the window shows the one on screen.
///
/// On by default (Settings can turn it off): leaving the app during a
/// session brings the window up by itself, which needs a picture already in
/// the layer, so while the session is on screen the layer is given one a
/// second. While the window is up it is given fifteen a second. A still
/// screen gives it nothing at either rate. The window closes when the app
/// is in front again, and stays up while the session reconnects; closing it
/// by hand in the background ends the session, as putting the app away
/// without it would have.
@MainActor
final class PictureInPicture: NSObject {
    /// Whether this device can show Picture in Picture at all.
    static var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    /// Whether the remote screen is in the floating window, or on its way there.
    private(set) var isActive = false

    /// What the system shows. It has to be in a window for Picture in
    /// Picture to start from it; ``PictureInPictureLayer`` puts it there.
    let layer = AVSampleBufferDisplayLayer()

    private weak var session: SessionModel?
    private var controller: AVPictureInPictureController?
    private var feedTask: Task<Void, Never>?
    private var pacer = PictureInPicturePacer<DisplayFrame>(interval: 1)
    private var turn: Task<Void, Never>?
    /// The last two pictures given to the layer. The system reads a surface
    /// for a short while after the next one has replaced it, and a surface
    /// let go of could be written again before then.
    private var given: [DisplayFrame] = []
    /// Whether the session is on screen and connected, with Picture in
    /// Picture turned on.
    private var isPrepared = false
    private var isAppInBackground = UIApplication.shared.applicationState == .background
    /// Whether the app has been in the background since it was last active.
    private var wasInBackground = false
    /// Whether the window has the audio session active, which keeps the app
    /// running behind it.
    private var holdsAudioSession = false
    private var lifecycleTasks: [Task<Void, Never>] = []
    /// When the session came on screen, on the host's clock: where the
    /// window's time range starts. The system asks for that range on
    /// threads of its own.
    nonisolated private let liveSince = Mutex(CMTime.invalid)
    /// Whether the window is shown as paused, which the system asks on
    /// threads of its own. It is playing while it is up, and while it may
    /// come up by itself; otherwise it is paused, and so not brought up by
    /// the system when the app is left.
    nonisolated private let isPaused = Mutex(true)

    /// A picture a second, for the window to open on.
    private static let standbyInterval: TimeInterval = 1
    /// Fifteen a second while the window is up: enough to watch a job run,
    /// without decoding and drawing at the session's full rate behind it.
    private static let activeInterval: TimeInterval = 1.0 / 15

    init(session: SessionModel) {
        self.session = session
        super.init()
        layer.videoGravity = .resizeAspect
        guard Self.isSupported else { return }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        // A live screen has nothing to skip through.
        controller.requiresLinearPlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.controller = controller
        observeApplicationLifecycle()
    }

    isolated deinit {
        feedTask?.cancel()
        turn?.cancel()
        lifecycleTasks.forEach { $0.cancel() }
        if holdsAudioSession {
            SharedAudioSession.shared.release()
        }
    }

    private func observeApplicationLifecycle() {
        let center = NotificationCenter.default
        lifecycleTasks = [
            Task { [weak self] in
                for await _ in center.notifications(named: UIApplication.didEnterBackgroundNotification) {
                    guard !Task.isCancelled, let self else { return }
                    isAppInBackground = true
                    wasInBackground = true
                    followFrames()
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: UIApplication.willEnterForegroundNotification) {
                    guard !Task.isCancelled, let self else { return }
                    isAppInBackground = false
                    followFrames()
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: UIApplication.didBecomeActiveNotification) {
                    guard !Task.isCancelled, let self else { return }
                    guard wasInBackground else { continue }
                    // Back in the app, which shows the session itself. Asked
                    // to close before the app is active again, the window
                    // stayed up in the iPad Simulator (OpenScreens).
                    wasInBackground = false
                    stop()
                }
            },
        ]
    }

    /// The session screen says whether the session is connected and Picture
    /// in Picture is turned on; the window is prepared only while both hold.
    func update(isEnabled: Bool, isConnected: Bool) {
        let prepared = isEnabled && isConnected && controller != nil
        guard prepared != isPrepared else {
            followFrames()
            return
        }
        isPrepared = prepared
        if prepared {
            liveSince.withLock { $0 = Self.now }
            controller?.invalidatePlaybackState()
            startFeed()
        } else {
            stop()
            stopFeed()
            given = []
            liveSince.withLock { $0 = .invalid }
            // Taking the picture off is drawing too: not while locked.
            if UIApplication.shared.isProtectedDataAvailable {
                layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
            }
        }
        followFrames()
    }

    /// The shown display changed: follow its pictures instead.
    func restartFeed() {
        guard isPrepared else { return }
        startFeed()
        pacer.reset()
    }

    func stop() {
        guard isActive else { return }
        if controller?.isPictureInPictureActive == true {
            controller?.stopPictureInPicture()
        } else {
            windowWentAway()
        }
    }

    /// Closed, or never came up. In the background, the session stops with
    /// it, as it would have had the app been put away without it.
    private func windowWentAway() {
        let wasActive = isActive
        isActive = false
        if wasActive {
            session?.pictureInPictureChanged(isUp: false)
        }
        followFrames()
    }

    // MARK: Frames

    /// How far apart the window is given pictures, in seconds: fifteen a
    /// second while it is up, a second apart while it may come up by
    /// itself on the way out of the app, and nil, none at all, otherwise.
    private var pictureInterval: TimeInterval? {
        guard isPrepared else { return nil }
        if isActive { return Self.activeInterval }
        return isAppInBackground ? nil : Self.standbyInterval
    }

    /// Gives the window pictures at the interval wanted now, or none, and
    /// keeps the app running behind the window only while it is up.
    private func followFrames() {
        let interval = pictureInterval
        if interval != nil, !holdsAudioSession {
            // The app goes on running behind the window only while it is
            // playing. The hold is shared with the session's own audio, so
            // letting go of it below never silences remote sound that is
            // still playing.
            holdsAudioSession = SharedAudioSession.shared.acquire()
        } else if interval == nil, holdsAudioSession {
            // No window to keep the app running for: turned off, disconnected,
            // closed in the background, or put away without it. Let go in the
            // foreground too, not only in the background.
            holdsAudioSession = false
            SharedAudioSession.shared.release()
        }
        if let interval, pacer.interval != interval {
            pacer.interval = interval
            scheduleTurn(again: true)
        }
        followPlayback()
    }

    private func followPlayback() {
        let paused = !(isActive || isPrepared)
        let changed = isPaused.withLock { (isPaused: inout Bool) -> Bool in
            guard isPaused != paused else { return false }
            isPaused = paused
            return true
        }
        if changed {
            controller?.invalidatePlaybackState()
        }
    }

    private func startFeed() {
        stopFeed()
        guard let mailbox = session?.pictureInPictureFrames() else { return }
        feedTask = Task.detached(priority: .userInitiated) { [weak self] in
            while let frame = await mailbox.next() {
                guard !Task.isCancelled else { return }
                await self?.offer(frame)
            }
        }
    }

    private func stopFeed() {
        feedTask?.cancel()
        feedTask = nil
        turn?.cancel()
        turn = nil
        pacer.reset()
    }

    /// The session showed `frame`.
    private func offer(_ frame: DisplayFrame) {
        guard pictureInterval != nil else { return }
        if let frame = pacer.offer(frame, at: CACurrentMediaTime()) {
            show(frame)
        }
        scheduleTurn()
    }

    /// Hands on the picture waiting once its turn has come.
    private func scheduleTurn(again: Bool = false) {
        if again {
            turn?.cancel()
            turn = nil
        }
        guard turn == nil, let due = pacer.dueTime else { return }
        turn = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due - CACurrentMediaTime())))
            guard !Task.isCancelled, let self else { return }
            turn = nil
            if let frame = pacer.take(at: CACurrentMediaTime()) {
                show(frame)
            }
            scheduleTurn()
        }
    }

    private func show(_ frame: DisplayFrame) {
        // Nothing may be drawn while the device may be locked, a window of
        // the system's included: the process is killed for it.
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        let renderer = layer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
        }
        frame.surface.withUnsafeBuffer { buffer in
            if let sample = Self.sampleBuffer(for: buffer) {
                renderer.enqueue(sample)
            }
        }
        given = [given.last, frame].compactMap { $0 }
    }

    private nonisolated static var now: CMTime {
        CMClockGetTime(CMClockGetHostTimeClock())
    }

    /// The picture wrapped for the layer: no pixel is copied, and it is
    /// shown as it arrives.
    private nonisolated static func sampleBuffer(for buffer: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: .invalid,
            decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: buffer, formatDescription: format,
            sampleTiming: &timing, sampleBufferOut: &sample)
        guard let sample else { return nil }
        // Shown as it arrives, as a live picture is.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)
            as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return sample
    }
}

extension PictureInPicture: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ controller: AVPictureInPictureController
    ) {
        // Started by the system on the way out of the app.
        MainActor.assumeIsolated {
            isActive = true
            session?.pictureInPictureChanged(isUp: true)
            followFrames()
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ controller: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            windowWentAway()
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        MainActor.assumeIsolated {
            windowWentAway()
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        // The session screen is still there, behind the window.
        completionHandler(true)
    }
}

extension PictureInPicture: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController, setPlaying playing: Bool
    ) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ controller: AVPictureInPictureController
    ) -> CMTimeRange {
        let start = liveSince.withLock { $0 }
        guard start.isValid else { return .invalid }
        // Without an end: the system shows it as live, with nothing to
        // skip through.
        return CMTimeRange(start: start, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ controller: AVPictureInPictureController
    ) -> Bool {
        isPaused.withLock { $0 }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

/// Puts the Picture in Picture layer in the window, behind the remote
/// screen, where the system can take it from.
struct PictureInPictureLayer: UIViewRepresentable {
    let pictureInPicture: PictureInPicture

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.layer.addSublayer(pictureInPicture.layer)
        return view
    }

    func updateUIView(_ view: HostView, context: Context) {}

    final class HostView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            layer.sublayers?.forEach { $0.frame = bounds }
        }
    }
}

/// Decides when the Picture in Picture window is given a picture, and which
/// (OpenScreens' pacer). A picture that comes before its turn waits, and
/// any that comes after it while it waits takes its place, so the window
/// stops on the last picture shown, not one before it. A still screen
/// gives the window nothing, at any rate.
struct PictureInPicturePacer<Picture> {
    var interval: TimeInterval
    private(set) var lastShown: TimeInterval?
    private(set) var waiting: Picture?

    var dueTime: TimeInterval? {
        guard waiting != nil, let lastShown else { return nil }
        return lastShown + interval
    }

    mutating func offer(_ picture: Picture, at time: TimeInterval) -> Picture? {
        if let lastShown, time - lastShown < interval {
            waiting = picture
            return nil
        }
        waiting = nil
        lastShown = time
        return picture
    }

    mutating func take(at time: TimeInterval) -> Picture? {
        guard let picture = waiting, let due = dueTime, time >= due else { return nil }
        waiting = nil
        lastShown = time
        return picture
    }

    mutating func reset() {
        waiting = nil
        lastShown = nil
    }
}
