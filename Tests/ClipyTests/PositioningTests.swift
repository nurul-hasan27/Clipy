import XCTest
@testable import ClipyKit

/// Popup positioning math (spec §6): anchor near the pointer, prefer below,
/// fall back above, else centered; always fully inside the visible frame.
@MainActor
final class PositioningTests: XCTestCase {

    private let panelSize = CGSize(width: 780, height: 520)
    private let visibleFrame = CGRect(x: 0, y: 25, width: 1440, height: 900) // menu bar respected
    private let margin = PanelPositioning.defaultScreenMargin
    private let gap = PanelPositioning.defaultCursorGap

    func testPrefersBelowPointerWhenItFits() {
        let mouse = CGPoint(x: 720, y: 600) // plenty of room below
        let o = PanelPositioning.origin(mouse: mouse, visibleFrame: visibleFrame, panelSize: panelSize)
        XCTAssertEqual(o.y, mouse.y - gap - panelSize.height,
                       "panel top edge must sit one cursor gap under the pointer")
        XCTAssertEqual(o.x, mouse.x - panelSize.width / 2,
                       "horizontally centered on the pointer")
    }

    func testFallsBackAboveWhenBelowDoesNotFit() {
        let mouse = CGPoint(x: 720, y: 60) // near the top: nothing fits below
        let o = PanelPositioning.origin(mouse: mouse, visibleFrame: visibleFrame, panelSize: panelSize)
        XCTAssertEqual(o.y, mouse.y + gap,
                       "panel bottom edge must sit one cursor gap over the pointer")
    }

    func testCentersVerticallyWhenItFitsNowhere() {
        // Panel fits inside the frame's height, but the pointer sits in the
        // vertical middle so neither below nor above leaves room.
        let tinyFrame = CGRect(x: 0, y: 0, width: 1000, height: 400)
        let size = CGSize(width: 400, height: 280)
        let mouse = CGPoint(x: 500, y: 200)
        let o = PanelPositioning.origin(mouse: mouse, visibleFrame: tinyFrame, panelSize: size)
        XCTAssertEqual(o.y, tinyFrame.minY + (tinyFrame.height - size.height) / 2)
        XCTAssertTrue(tinyFrame.contains(CGRect(origin: o, size: size)))
    }

    func testDegenerateTallerThanWorkAreaStillStaysInsideHorizontallyAndClamped() {
        // Panel taller than the work area: no position satisfies both margins,
        // but the result must still be contained vertically as much as possible.
        let tinyFrame = CGRect(x: 0, y: 0, width: 1000, height: 300)
        let size = CGSize(width: 400, height: 280)
        let o = PanelPositioning.origin(mouse: CGPoint(x: 500, y: 150),
                                        visibleFrame: tinyFrame, panelSize: size)
        XCTAssertGreaterThanOrEqual(o.y, tinyFrame.minY)
        XCTAssertLessThanOrEqual(o.y + size.height, tinyFrame.maxY)
    }

    func testHorizontalClampingAtEdges() {
        let mouseLeft = CGPoint(x: 5, y: 600)
        let o1 = PanelPositioning.origin(mouse: mouseLeft, visibleFrame: visibleFrame, panelSize: panelSize)
        XCTAssertEqual(o1.x, visibleFrame.minX + margin)

        let mouseRight = CGPoint(x: 1438, y: 600)
        let o2 = PanelPositioning.origin(mouse: mouseRight, visibleFrame: visibleFrame, panelSize: panelSize)
        XCTAssertEqual(o2.x, visibleFrame.maxX - margin - panelSize.width)
    }

    func testPanelWiderThanFrameIsCenteredHorizontally() {
        let narrow = CGRect(x: 0, y: 0, width: 500, height: 800)
        let o = PanelPositioning.origin(mouse: CGPoint(x: 250, y: 400),
                                        visibleFrame: narrow,
                                        panelSize: panelSize)
        XCTAssertEqual(o.x, narrow.midX - panelSize.width / 2)
    }

    func testFrameAlwaysContainsPointerOutsidePanelAndInsideVisibleFrame() {
        let size = CGSize(width: 780, height: 520)
        let frame = CGRect(x: 0, y: 25, width: 1512, height: 982 - 25)
        // Sweep pointer positions across the whole work area (synthetic screen).
        for x in stride(from: CGFloat(0), through: frame.maxX, by: 60) {
            for y in stride(from: frame.minY, through: frame.maxY, by: 45) {
                let mouse = CGPoint(x: x, y: y)
                let rect = PanelPositioning.frame(mouse: mouse, visibleFrame: frame, panelSize: size)
                XCTAssertTrue(frame.contains(rect),
                              "panel escaped the visible frame for pointer \(mouse)")
                // The pointer is only kept clear when the panel actually fits
                // below or above it; in the centered fallback covering the
                // invocation point is unavoidable and acceptable.
                let fitsBelow = mouse.y - gap - size.height >= frame.minY + margin
                let fitsAbove = mouse.y + gap + size.height <= frame.maxY - margin
                if fitsBelow || fitsAbove {
                    XCTAssertFalse(rect.contains(mouse),
                                   "pointer \(mouse) was covered although the panel fit beside it")
                    if fitsBelow {
                        XCTAssertEqual(rect.maxY, mouse.y - gap,
                                       "below-placement must anchor one cursor gap under the pointer")
                    } else {
                        XCTAssertEqual(rect.minY, mouse.y + gap,
                                       "above-placement must anchor one cursor gap over the pointer")
                    }
                }
            }
        }
    }

    func testFrameMatchesOrigin() {
        let mouse = CGPoint(x: 990, y: 430)
        let f = PanelPositioning.frame(mouse: mouse, visibleFrame: visibleFrame, panelSize: panelSize)
        let o = PanelPositioning.origin(mouse: mouse, visibleFrame: visibleFrame, panelSize: panelSize)
        XCTAssertEqual(f.origin, o)
        XCTAssertEqual(f.size, panelSize)
    }

    static let suite = TestSuite("PositioningTests", instance: PositioningTests.self) { t in
        [
        ("testPrefersBelowPointerWhenItFits", { t.testPrefersBelowPointerWhenItFits() }),
        ("testFallsBackAboveWhenBelowDoesNotFit", { t.testFallsBackAboveWhenBelowDoesNotFit() }),
        ("testCentersVerticallyWhenItFitsNowhere", { t.testCentersVerticallyWhenItFitsNowhere() }),
        ("testDegenerateTallerThanWorkAreaStillStaysInsideHorizontallyAndClamped", { t.testDegenerateTallerThanWorkAreaStillStaysInsideHorizontallyAndClamped() }),
        ("testHorizontalClampingAtEdges", { t.testHorizontalClampingAtEdges() }),
        ("testPanelWiderThanFrameIsCenteredHorizontally", { t.testPanelWiderThanFrameIsCenteredHorizontally() }),
        ("testFrameAlwaysContainsPointerOutsidePanelAndInsideVisibleFrame", { t.testFrameAlwaysContainsPointerOutsidePanelAndInsideVisibleFrame() }),
        ("testFrameMatchesOrigin", { t.testFrameMatchesOrigin() })
        ]
    }
}
