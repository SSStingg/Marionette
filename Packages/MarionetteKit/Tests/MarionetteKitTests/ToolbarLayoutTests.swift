// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing
@testable import MarionetteKit

/// Where the session's toolbar has its buttons, from where the system has a bar's first and last one.
@Suite struct ToolbarLayoutTests {
    private static func ruler(leave: CGPoint, fold: CGPoint, thickness: Double = 44, in window: CGSize) -> ToolbarRuler {
        ToolbarRuler(leave: leave, fold: fold, thickness: thickness, titleLine: leave.y, top: 116, side: 0, in: window)
    }

    private static let phone = CGSize(width: 402, height: 874)
    private static let phoneRuler = ruler(leave: CGPoint(x: 38, y: 84), fold: CGPoint(x: 364, y: 84), in: phone)
    private static let duo = CGSize(width: 466, height: 678)
    private static let duoRuler = ruler(leave: CGPoint(x: 418, y: 198), fold: CGPoint(x: 418, y: 258), thickness: 48, in: duo)
    /// Closed and on its side, where the system has its bar on the left.
    private static let duoOnItsSide = CGSize(width: 678, height: 466)
    private static let leftRuler = ruler(leave: CGPoint(x: 48, y: 48), fold: CGPoint(x: 48, y: 108), thickness: 48, in: duoOnItsSide)

    private static let all: [(CGSize, ToolbarRuler)] = [(phone, phoneRuler), (duo, duoRuler), (duoOnItsSide, leftRuler)]

    @Test func theSystemsBarGoesDownTheSideWhereBothButtonsAreOnOne() {
        #expect(Self.phoneRuler.flow == .row)
        #expect(Self.duoRuler.flow == .column)
        #expect(Self.leftRuler.flow == .column)
    }

    @Test func theButtonsAreWhereTheSystemHasThem() {
        for (window, ruler) in Self.all {
            let bar = ToolbarLayout(window: window, ruler: ruler, flow: ruler.flow)
            #expect(bar.leave == ruler.leave.point(in: window))
            #expect(bar.fold == ruler.fold.point(in: window))
        }
    }

    @Test func aColumnInPlaceOfARowStandsInTheRowsCorner() {
        let bar = ToolbarLayout(window: Self.phone, ruler: Self.phoneRuler, flow: .column)
        #expect(bar.leave == CGPoint(x: 364, y: 84))
        #expect(bar.fold == CGPoint(x: 364, y: 144))
        #expect(!bar.isLeft)
    }

    @Test func aBarKeepsToItsEdgeWhileTheWindowChangesItsSize() {
        let wider = CGSize(width: Self.phone.width + 100, height: Self.phone.height + 50)
        let row = ToolbarLayout(window: wider, ruler: Self.phoneRuler, flow: .row)
        #expect(row.leave == CGPoint(x: 38, y: 84))
        #expect(row.fold == CGPoint(x: 464, y: 84))
        #expect(ToolbarLayout(window: wider, ruler: Self.phoneRuler, flow: .column).leave == CGPoint(x: 464, y: 84))
    }

    @Test(arguments: ToolbarLayout.Flow.allCases)
    func everyButtonIsOnTheGlassAndClearOfTheOthers(flow: ToolbarLayout.Flow) {
        for (window, ruler) in Self.all {
            let bar = ToolbarLayout(window: window, ruler: ruler, flow: flow)
            let tools = SessionTool.fitting(SessionTool.allCases, room: bar.places(above: window.height) - 2)
            let places = [CGPoint.zero] + bar.slots(for: tools, afterFold: true).map { bar.place($0.index) }
            let glass = bar.glass(to: tools.count + 1)
            for (index, place) in places.enumerated() {
                #expect(glass.contains(CGRect(origin: place, size: .zero).insetBy(dx: -20, dy: -20)))
                for other in places[(index + 1)...] { #expect(hypot(place.x - other.x, place.y - other.y) >= 44) }
            }
            // All of it in the window, and not over Disconnect.
            let inWindow = glass.offsetBy(dx: bar.fold.x, dy: bar.fold.y)
            #expect(CGRect(origin: .zero, size: window).contains(inWindow))
            let leave = CGRect(origin: bar.leave, size: .zero).insetBy(dx: -bar.thickness / 2, dy: -bar.thickness / 2)
            #expect(!inWindow.intersects(leave))
        }
    }

    @Test func aHiddenBarIsTheGlassOfOneButton() {
        for (window, ruler) in Self.all {
            for flow in ToolbarLayout.Flow.allCases {
                let half = ruler.thickness / 2
                #expect(ToolbarLayout(window: window, ruler: ruler, flow: flow).glass(to: 0) == CGRect(x: -half, y: -half, width: 2 * half, height: 2 * half))
            }
        }
    }

    @Test func theToolsAreInTheirOrderAndTheMoreMenuIsLast() {
        let tools: [SessionTool] = [.inputMode, .inputPanel, .fullScreen]
        func order(_ window: CGSize, _ ruler: ToolbarRuler, _ flow: ToolbarLayout.Flow) -> [SessionTool?] {
            let bar = ToolbarLayout(window: window, ruler: ruler, flow: flow)
            return bar.slots(for: tools, afterFold: true).sorted {
                let (a, b) = (bar.place($0.index), bar.place($1.index))
                return flow == .row ? a.x < b.x : a.y < b.y
            }.map(\.tool)
        }
        for (window, ruler) in Self.all {
            #expect(order(window, ruler, .row) == tools + [nil])
            #expect(order(window, ruler, .column) == tools + [nil])
        }
    }

    @Test func aButtonStaysTheSameInAnotherPlace() {
        let bar = ToolbarLayout(window: Self.duo, ruler: Self.duoRuler, flow: .column)
        let few = bar.slots(for: [.inputPanel], afterFold: true), all = bar.slots(for: SessionTool.allCases, afterFold: true)
        #expect(Set(all.map(\.id)).count == all.count)
        for slot in few {
            let same = all.filter { $0.id == slot.id }
            #expect(same.count == 1 && same[0].index != slot.index)
        }
        // With room for one button only it is the More menu, in the place of the one that hides the bar.
        let last = bar.slots(for: [], afterFold: false)
        #expect(last.map(\.index) == [0] && last[0].id == all.last?.id)
    }

    @Test func aBarHasRoomUpToWhatIsBelowOrBeforeIt() {
        #expect(ToolbarLayout(window: Self.phone, ruler: Self.phoneRuler, flow: .row).places(above: Self.phone.height) == 5)
        let column = ToolbarLayout(window: Self.duo, ruler: Self.duoRuler, flow: .column)
        #expect(column.places(above: Self.duo.height) == 8)
        // Above a keyboard, for the first button alone, and for not even that.
        #expect(column.places(above: 400) == 3)
        #expect(column.places(above: 290) == 1)
        #expect(column.places(above: 270) == 0)
        // Above the camera, which is below it on an iPhone Duo on its side.
        var ruler = Self.leftRuler
        let onItsSide = ToolbarLayout(window: Self.duoOnItsSide, ruler: ruler, flow: .column).places(above: Self.duoOnItsSide.height)
        ruler.bottom = 80
        #expect(ToolbarLayout(window: Self.duoOnItsSide, ruler: ruler, flow: .column).places(above: Self.duoOnItsSide.height) == onItsSide - 1)
    }

    @Test func aDeckGoesBesideABarThatHasNotTheHeightAboveIt() {
        // Upright there is room for two buttons above the Mac keyboard, and on its side for none.
        #expect(!ToolbarLayout(window: Self.duo, ruler: Self.duoRuler, flow: .column).goesBeside(290))
        #expect(ToolbarLayout(window: Self.duoOnItsSide, ruler: Self.leftRuler, flow: .column).goesBeside(290))
        // A bar along the top has nothing beside it.
        #expect(!ToolbarLayout(window: CGSize(width: 874, height: 402), ruler: Self.phoneRuler, flow: .row).goesBeside(290))
    }

    @Test func aPlaceCountsOnceItIsThereForASecondFrame() {
        var readings = ToolbarRulerReadings()
        #expect(readings.settled(nil, in: Self.phone) == nil)
        #expect(readings.settled(Self.phoneRuler, in: Self.phone) == nil)
        #expect(readings.isEmpty)
        #expect(readings.settled(Self.phoneRuler, in: Self.phone) == Self.phoneRuler)
        #expect(!readings.isEmpty)
        // It is told once, also when nothing could be read in between.
        for ruler in [Self.phoneRuler, nil, Self.phoneRuler, Self.phoneRuler] { #expect(readings.settled(ruler, in: Self.phone) == nil) }
        // On its way through others it is in none of them.
        for y in stride(from: 80.0, to: 50, by: -10) {
            #expect(readings.settled(Self.ruler(leave: CGPoint(x: 38, y: y), fold: CGPoint(x: 364, y: y), in: Self.phone), in: Self.phone) == nil)
        }
    }

    @Test func aBarAtTheSideIsNotLostInAWindowOfTheSameSize() {
        let row = Self.ruler(leave: CGPoint(x: 44, y: 48), fold: CGPoint(x: 418, y: 48), thickness: 48, in: Self.duo)
        let higher = Self.ruler(leave: CGPoint(x: 418, y: 106), fold: CGPoint(x: 418, y: 166), thickness: 48, in: Self.duo)
        var readings = ToolbarRulerReadings()
        _ = readings.settled(Self.duoRuler, in: Self.duo)
        #expect(readings.settled(Self.duoRuler, in: Self.duo) == Self.duoRuler)
        for _ in 0..<30 { #expect(readings.settled(row, in: Self.duo) == nil) }
        _ = readings.settled(higher, in: Self.duo)
        #expect(readings.settled(higher, in: Self.duo) == higher)
        // Opened, its bar is across the top.
        let open = CGSize(width: 669, height: 951)
        _ = readings.settled(row, in: open)
        #expect(readings.settled(row, in: open) == row)
    }

    @Test func aBarIsLoweredAsAWhole() {
        let ruler = Self.ruler(leave: CGPoint(x: 32, y: 30), fold: CGPoint(x: 370, y: 30), in: Self.phone)
        let lowered = ruler.lowered(to: 54)
        #expect(lowered.leave.fromTop == 54)
        #expect(lowered.fold.fromTop == 54)
        #expect(lowered.titleLine == 54)
        #expect(lowered.top == 140)
        #expect(lowered.lowered(to: 40) == lowered)
    }
}
