// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import MarionetteKit

/// File transfer progress over the remote display: a ring that fills as transfers go, and how many are
/// left when there are several. Not in the toolbar, which can be hidden, and has no room to spare.
///
/// Files dropped on or dragged from the remote display move without the Files sheet open, so this
/// is where progress shows. It stays briefly after the last transfer to show the outcome; a tap
/// opens Files.
struct TransferIndicator: View {
    let activity: TransferQueue.Activity
    var action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var symbol: String {
        switch activity.phase {
        case .finished: "checkmark"
        case .failed: "exclamationmark"
        case .active:
            switch activity.direction {
            case .upload: "arrow.up"
            case .download: "arrow.down"
            case nil: "arrow.up.arrow.down"
            }
        }
    }

    private var remaining: Int? {
        if case .active(let remaining) = activity.phase, remaining > 1 { remaining } else { nil }
    }

    private var isFailure: Bool {
        if case .failed = activity.phase { true } else { false }
    }

    private var summary: String {
        switch activity.phase {
        case .active(let remaining):
            let percent = activity.fraction.formatted(.percent.precision(.fractionLength(0)))
            return remaining == 1 ? String(localized: "1 transfer, \(percent) done") : String(localized: "\(remaining) transfers, \(percent) done")
        case .finished(let count):
            return count == 1 ? String(localized: "Transfer finished") : String(localized: "\(count) transfers finished")
        case .failed(let count):
            return count == 1 ? String(localized: "1 transfer failed") : String(localized: "\(count) transfers failed")
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .stroke(.primary.opacity(0.25), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: activity.fraction)
                        .stroke(isFailure ? AnyShapeStyle(.yellow) : AnyShapeStyle(.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 0.2), value: activity.fraction)
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(isFailure ? AnyShapeStyle(.yellow) : AnyShapeStyle(.primary))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                .frame(width: 26, height: 26)
                if let remaining {
                    Text(remaining, format: .number)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 9)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        // A piece of a bar: it cannot grow with the text, so it is shown large while held instead.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer { Label(summary, systemImage: symbol) }
        .accessibilityLabel("File Transfers")
        .accessibilityValue(summary)
        .accessibilityHint("Opens Files")
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("transfer-indicator")
        // Announced, because the indicator goes away by itself soon after.
        .onChange(of: activity.phase) { _, phase in
            if case .active = phase { return }
            AccessibilityNotification.Announcement(summary).post()
        }
    }
}

/// The indicator while there is something to say. A view of its own so that progress, which changes
/// many times a second, redraws only this.
struct TransferOverlay: View {
    let session: SessionModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let activity = session.transfers.activity {
                TransferIndicator(activity: activity) { session.setFilesPresented(true) }
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: session.transfers.hasActivity)
        // Like the bars, this floats over a picture whose surround is black.
        .environment(\.colorScheme, .dark)
    }
}
