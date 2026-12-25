// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import RemoteDesktopInteraction
import SwiftUI
import UIKit

/// Reports where a camera covers this view, in the view's own points: nothing on a screen without
/// one, nor before iOS 27.1, which first says. An iPhone Duo reports the area around its camera too,
/// where the system shows the time and the battery. Bars, the home indicator and rounded corners are
/// not reported. It has to fill the area it is to report on.
struct CameraReader: UIViewRepresentable {
    /// Whether the system says where the camera is, on a device that has one in its screen.
    @MainActor static var isSupported: Bool {
        guard #available(iOS 27.1, *) else { return false }
        return UIDevice.current.userInterfaceIdiom == .phone
    }

    let changed: ([ViewRect]) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.changed = changed
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.changed = changed
        view.report()
    }

    final class ReaderView: UIView {
        var changed: (([ViewRect]) -> Void)?
        private var orientation: NSKeyValueObservation?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // Turned from one side onto the other, neither the size nor the safe area changes.
            orientation = window?.windowScene?.observe(\.effectiveGeometry) { [weak self] _, _ in
                Task { @MainActor in self?.report() }
            }
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        /// On the next turn: this can run inside SwiftUI's update, which must not change view state.
        /// Repeats cost nothing, and one that SwiftUI dropped is made up for.
        func report() {
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil, !bounds.isEmpty else { return }
                changed?(cameras.filter { $0.intersects(self.bounds) }.map { ViewRect($0.intersection(self.bounds)) })
            }
        }

        private var cameras: [CGRect] {
            guard #available(iOS 27.1, *) else { return [] }
            // Without the margins, which are for controls beside it.
            return reservedRegions(kind: .occlusion).map { $0.frame.inset(by: $0.margins) }
        }
    }
}
