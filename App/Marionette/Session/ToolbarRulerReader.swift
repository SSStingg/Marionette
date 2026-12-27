// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import SwiftUI
import UIKit

/// Asks the system where a bar has its first and its last button in this window. It draws nothing.
struct ToolbarRulerReader: UIViewControllerRepresentable {
    /// The device is an iPhone Duo.
    let isFoldable: Bool
    /// Whether the clock is to be there: on an iPhone Duo a bar is below it or beside it.
    let showsClock: Bool
    let read: (ToolbarRuler) -> Void

    func makeUIViewController(context: Context) -> RulerController { RulerController() }

    func updateUIViewController(_ controller: RulerController, context: Context) {
        controller.read = read
        controller.isFoldable = isFoldable
        controller.watch()
    }

    static func dismantleUIViewController(_ controller: RulerController, coordinator: ()) { controller.stop() }
}

/// On an iPhone Duo UIKit tells the place of a bar. Elsewhere it is read from a bar of the system's with
/// two buttons, in any window. Nobody is told when either has changed, which is some frames after the
/// layout or after the clock has gone, so it looks for a while after everything that may change them.
final class RulerController: UINavigationController {
    var read: ((ToolbarRuler) -> Void)?
    var isFoldable = false
    private let leave = UIBarButtonItem(image: UIImage(systemName: "xmark"), style: .plain, target: nil, action: nil)
    private let fold = UIBarButtonItem(image: UIImage(systemName: "xmark"), style: .plain, target: nil, action: nil)
    private var link: CADisplayLink?
    private var end = 0.0
    private var hidClock = false
    private var readings = ToolbarRulerReadings()

    init() {
        let content = UIViewController()
        content.navigationItem.leftBarButtonItem = leave
        content.navigationItem.rightBarButtonItem = fold
        super.init(nibName: nil, bundle: nil)
        viewControllers = [content]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.isHidden = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        watch()
    }

    func watch() {
        end = CACurrentMediaTime() + 1
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(look))
        link?.add(to: .main, forMode: .common)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func look() {
        // Without a place there is no toolbar, while there is a session.
        if CACurrentMediaTime() > end, !readings.isEmpty || view.window == nil { stop() }
        guard let scene = view.window?.windowScene else { return }
        // The system leaves its buttons where they are when only the clock comes or goes.
        let hidesClock = scene.statusBarManager?.isStatusBarHidden ?? true
        if hidesClock != hidClock {
            hidClock = hidesClock
            view.setNeedsLayout()
        }
        // An iPhone Duo does not need the buttons, and at the side VoiceOver would find them.
        let onDuo = barOnDuo
        if isNavigationBarHidden != (onDuo != nil) { setNavigationBarHidden(onDuo != nil, animated: false) }
        view.layoutIfNeeded()
        if let ruler = readings.settled(onDuo ?? barAtTop, in: view.bounds.size) { read?(ruler) }
    }

    /// At the side, or at the top beside the clock.
    private var barOnDuo: ToolbarRuler? {
        guard #available(iOS 27.1, *), isFoldable || traitCollection.verticalBarEdge != .unspecified else { return nil }
        let size = view.bounds.size, thickness = 48.0
        func region(_ edge: UIRectEdge) -> CGRect { view.bounds.inset(by: view.edgeInsets(for: .bar(onEdge: edge, extent: thickness))) }
        let top = region(.top)
        // The system's own bar ends up to 2 points further down, by drawing its buttons closer together.
        func bottom(_ bar: CGRect) -> Double { size.height - bar.maxY - 2 }
        guard traitCollection.verticalBarEdge != .unspecified else {
            let first = max(top.minX, view.layoutMargins.left) + thickness / 2
            let last = min(top.maxX, size.width - view.layoutMargins.right) - thickness / 2
            return ToolbarRuler(
                leave: CGPoint(x: first, y: top.midY), fold: CGPoint(x: last, y: top.midY), thickness: thickness,
                titleLine: top.minY + 22, top: top.minY + 58, side: 0, bottom: bottom(region(.right)), in: size
            )
        }
        let isLeft = (traitCollection.verticalBarEdge == .leading) == (view.effectiveUserInterfaceLayoutDirection == .leftToRight)
        let bar = region(isLeft ? .left : .right)
        let first = CGPoint(x: bar.midX, y: max(bar.minY, top.minY) + thickness / 2)
        return ToolbarRuler(
            leave: first, fold: CGPoint(x: first.x, y: first.y + ToolbarLayout.pieceStep), thickness: thickness, titleLine: top.minY + 22,
            // The title is above the content, and beside the bar there is some space.
            top: top.minY + 60, side: (isLeft ? bar.maxX : size.width - bar.minX) + 12, bottom: bottom(bar), in: size
        )
    }

    private var barAtTop: ToolbarRuler? {
        // Not beside each other they have not been laid out.
        guard let leave = leave.frame(in: view), let fold = fold.frame(in: view), leave.minY == fold.minY, !leave.intersects(fold) else { return nil }
        let bar = navigationBar.convert(navigationBar.bounds, to: view)
        let ruler = ToolbarRuler(
            leave: CGPoint(x: leave.midX, y: leave.midY), fold: CGPoint(x: fold.midX, y: fold.midY), thickness: 44,
            titleLine: bar.minY + 22, top: bar.maxY, side: 0, in: view.bounds.size
        )
        // iPadOS takes touches up to some 50 points from a window's corner for resizing it, and without the
        // clock its bar goes up into there. This is the height it has under the clock.
        return traitCollection.userInterfaceIdiom == .pad ? ruler.lowered(to: 54) : ruler
    }
}
