// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import UIKit

/// Reports what a window that fills the screen has to keep free in full screen: the camera, the
/// rounded corners and the home indicator, without the bars, which a view's safe area includes.
struct WindowSafeAreaReader: UIViewRepresentable {
    let changed: (EdgeInsets) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.changed = changed
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.changed = changed
        // Reporting changes view state, which must not happen inside SwiftUI's update.
        DispatchQueue.main.async { view.report() }
    }

    final class ReaderView: UIView {
        var changed: ((EdgeInsets) -> Void)?
        private var reported: UIEdgeInsets?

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

        func report() {
            guard let window else { return }
            let insets = Self.fullScreenInsets(of: window)
            guard insets != reported else { return }
            reported = insets
            let isRightToLeft = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
            changed?(EdgeInsets(
                top: insets.top, leading: isRightToLeft ? insets.right : insets.left,
                bottom: insets.bottom, trailing: isRightToLeft ? insets.left : insets.right
            ))
        }

        private static func fullScreenInsets(of window: UIWindow) -> UIEdgeInsets {
            var insets = window.edgeInsets(for: .safeArea(cornerAdaptation: .vertical))
            let scene = window.windowScene
            let statusBar = scene?.statusBarManager?.statusBarFrame.height ?? 0
            // Beside a camera the status bar's height stays free when it is hidden. On an iPad, or
            // an iPhone with a Home button (which has nothing to keep free at the bottom), only the
            // corners are left; the inset at the sides says how much they take.
            let hasCameraAtTheTop = window.traitCollection.userInterfaceIdiom != .pad && insets.bottom > 0
            if statusBar > 0, !hasCameraAtTheTop, window.bounds.size == scene?.screen.bounds.size {
                insets.top = window.edgeInsets(for: .safeArea(cornerAdaptation: .horizontal)).left
            }
            return insets
        }
    }
}
