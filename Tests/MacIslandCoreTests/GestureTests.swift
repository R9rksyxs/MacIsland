import XCTest
@testable import MacIslandCore

final class GestureTests: XCTestCase {
    private func points(_ x: Double, _ count: Int = 3) -> [CGPoint] {
        (0..<count).map { CGPoint(x: x + Double($0) * 0.1, y: 0.5) }
    }

    func testThreeFingerSwipeLeftSelectsNextTab() {
        var tracker = ThreeFingerTracker()
        XCTAssertEqual(tracker.update(points(0.5, 2)), .idle)
        XCTAssertEqual(tracker.update(points(0.5)), .moved(dx: 0, dy: 0))
        guard case let .moved(dx, dy) = tracker.update(points(0.3)) else { return XCTFail() }
        var gesture = SwipeGesture()
        gesture.update(x: dx, y: dy)
        XCTAssertEqual(SwipeGesture.step(for: gesture.travel), 1)
        XCTAssertEqual(tracker.update(points(0.3, 1)), .ended)
    }

    func testFourFingersCancelAndVerticalIsIgnored() {
        var tracker = ThreeFingerTracker()
        _ = tracker.update(points(0.5))
        XCTAssertEqual(tracker.update(points(0.5, 4)), .cancelled)
        var gesture = SwipeGesture()
        gesture.update(x: 0.02, y: 0.2)
        gesture.update(x: 0.5, y: 0.2)
        XCTAssertEqual(gesture.travel, 0)
    }

    func testEdgesResist() {
        XCTAssertEqual(SwipeGesture.resisted(0.5, canGoBack: false, canGoForward: true), 0.09, accuracy: 0.0001)
        XCTAssertEqual(SwipeGesture.resisted(-3, canGoBack: false, canGoForward: true), -1)
    }

    func testStopwatchSplits() {
        let start = Date(timeIntervalSince1970: 0)
        var watch = Stopwatch()
        watch.start(now: start)
        watch.lap(now: start.addingTimeInterval(10))
        watch.lap(now: start.addingTimeInterval(25))
        XCTAssertEqual(watch.splits, [15, 10])
    }

    func testHoveringToExpandDoesNotResizeTheCompactIsland() {
        let notch = NotchGeometry(hasPhysicalNotch: true, width: 180, height: 32, centerX: 700, topY: 900)
        var prefs = Preferences()
        let idle = Presentation(primary: nil, secondary: nil)
        for shown in [true, false] {
            prefs.showIdleCapsule = shown
            XCTAssertEqual(
                IslandLayout.compute(state: .compact, presentation: idle, notch: notch, prefs: prefs, hovering: true),
                IslandLayout.compute(state: .compact, presentation: idle, notch: notch, prefs: prefs, hovering: false))
        }
    }
}
