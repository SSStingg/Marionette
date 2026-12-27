// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

public import CoreGraphics

/// Where a session's toolbar has its buttons: Disconnect, the one that hides the rest, and from that
/// one on, along the top or down the side, the tools and the More menu.
///
/// All of it follows from where the system would have the first two in the same window, and from the
/// way the bar goes. There is nothing to keep in step.
public struct ToolbarLayout: Equatable, Sendable {
    /// The way the bar goes from the button that hides it.
    public enum Flow: Sendable, CaseIterable {
        case row
        case column
    }

    public let window: CGSize
    public let ruler: ToolbarRuler
    public let flow: Flow
    public let leave: CGPoint
    public let fold: CGPoint
    /// The bar is on the left of the window, and a row goes from there to the right.
    public var isLeft: Bool { ruler.fold.isLeft }
    public var thickness: Double { ruler.thickness }

    /// From one button to the next, as the system's bars have them.
    private static let rowStep = 57.0
    private static let columnStep = 52.0
    /// From Disconnect to the button below it, which is another piece of glass.
    public static let pieceStep = 60.0

    public init(window: CGSize, ruler: ToolbarRuler, flow: Flow) {
        self.window = window
        self.ruler = ruler
        self.flow = flow
        let leave = ruler.leave.point(in: window), fold = ruler.fold.point(in: window)
        switch flow {
        case .row:
            self.leave = leave
            self.fold = fold
        case .column:
            // In the corner where a row has its last button, and with Disconnect at the top.
            let top = ruler.flow == .column ? leave : fold
            self.leave = top
            self.fold = CGPoint(x: top.x, y: top.y + Self.pieceStep)
        }
    }

    /// The nth place from the button that hides the bar, seen from there.
    public func place(_ index: Int) -> CGPoint {
        switch flow {
        case .row: CGPoint(x: (isLeft ? 1 : -1) * Double(index) * Self.rowStep, y: 0)
        case .column: CGPoint(x: 0, y: Double(index) * Self.columnStep)
        }
    }

    /// A button in one of these places: a tool's, or without one the More menu's. In another place it is the
    /// same button still: as a new one it would lose the menu that is open on it.
    public struct Slot: Identifiable, Equatable, Sendable {
        public let index: Int
        public let tool: SessionTool?
        public var id: SessionTool? { tool }
    }

    /// The tools in their order, from left to right or downwards, and at its end the More menu: in a row that
    /// is beside the button that hides the bar. Without room for that button they begin in its place.
    public func slots(for tools: [SessionTool], afterFold: Bool) -> [Slot] {
        let first = afterFold ? 1 : 0, isTurned = flow == .row && !isLeft
        return ((tools + [nil]) as [SessionTool?]).enumerated().map { Slot(index: first + (isTurned ? tools.count - $0 : $0), tool: $1) }
    }

    /// The glass from that button to the nth place, seen from there: with 0 the button's own.
    public func glass(to index: Int) -> CGRect {
        let end = place(index)
        return CGRect(x: min(0, end.x), y: min(0, end.y), width: abs(end.x), height: abs(end.y)).insetBy(dx: -thickness / 2, dy: -thickness / 2)
    }

    /// How many buttons there is room for, with the one that hides the bar. A column ends above what begins at
    /// `bottom`, a row before Disconnect.
    public func places(above bottom: Double) -> Int {
        let steps = switch flow {
        case .row: (abs(fold.x - leave.x) - Self.pieceStep) / Self.rowStep
        case .column: (min(bottom, window.height - ruler.bottom) - thickness / 2 - fold.y) / Self.columnStep
        }
        return max(0, Int(steps.rounded(.down)) + 1)
    }

    /// Whether what is this high at the bottom goes beside the bar: a column that has not the height for three
    /// buttons above it, as on an iPhone Duo that is closed and on its side.
    public func goesBeside(_ height: Double) -> Bool { flow == .column && places(above: window.height - height) < 3 }
}

/// Where the system has a bar's first and last button in a window, from the edges they keep to, so that it
/// holds while the window changes its size.
public struct ToolbarRuler: Equatable, Sendable {
    public struct Place: Equatable, Sendable {
        /// The left edge, or else the right one.
        public var isLeft: Bool
        public var fromEdge: Double
        public var fromTop: Double

        public init(_ point: CGPoint, in window: CGSize) {
            isLeft = point.x < window.width / 2
            fromEdge = isLeft ? point.x : window.width - point.x
            fromTop = point.y
        }

        func point(in window: CGSize) -> CGPoint {
            CGPoint(x: isLeft ? fromEdge : window.width - fromEdge, y: fromTop)
        }
    }

    public var leave: Place
    public var fold: Place
    public var thickness: Double
    /// The line a title is centred on.
    public var titleLine: Double
    /// What the title, the bar and the clock take from the window: at the top, and at the side a bar
    /// stands along.
    public var top: Double
    public var side: Double
    /// What a bar at the side keeps free at the bottom.
    public var bottom: Double

    public init(leave: CGPoint, fold: CGPoint, thickness: Double, titleLine: Double, top: Double, side: Double, bottom: Double = 24, in window: CGSize) {
        self.leave = Place(leave, in: window)
        self.fold = Place(fold, in: window)
        self.thickness = thickness
        self.titleLine = titleLine
        self.top = top
        self.side = side
        self.bottom = bottom
    }

    /// The way the system's own bar goes here: down the side only on an iPhone Duo.
    public var flow: ToolbarLayout.Flow { leave.isLeft == fold.isLeft ? .column : .row }

    /// The same with nothing higher up than this.
    public func lowered(to top: Double) -> ToolbarRuler {
        let down = max(0, top - min(leave.fromTop, fold.fromTop))
        var ruler = self
        ruler.leave.fromTop += down
        ruler.fold.fromTop += down
        ruler.titleLine += down
        ruler.top += down
        return ruler
    }
}

/// Tells when the system's bar has come to a place, from what is read of it frame by frame.
public struct ToolbarRulerReadings {
    private var seen: ToolbarRuler?
    private var last: ToolbarRuler?
    /// The window's size when the system last had its bar at the side.
    private var sizeWithBarAtSide: CGSize?

    public init() {}

    public var isEmpty: Bool { last == nil }

    /// - Parameter ruler: What is read in this frame, or nil while the bar is not laid out.
    /// - Returns: A new place, once it is there for a second frame.
    public mutating func settled(_ ruler: ToolbarRuler?, in window: CGSize) -> ToolbarRuler? {
        defer { seen = ruler }
        guard let ruler, ruler == seen, ruler != last else { return nil }
        // An iPhone Duo can lose its bar at the side for a moment while the clock comes or goes. In a window
        // of the same size that is not to be believed.
        if ruler.flow == .column { sizeWithBarAtSide = window } else if window == sizeWithBarAtSide { return nil }
        last = ruler
        return ruler
    }
}
