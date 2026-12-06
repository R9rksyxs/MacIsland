import XCTest
@testable import MacIslandCore

final class CompactWidthTests: XCTestCase {
    func testMusicAndTimerStayNarrow() {
        let prefs = Preferences()
        func wing(_ primary: ActivityKind, _ secondary: ActivityKind? = nil) -> CGFloat {
            IslandLayout.compactWing(Presentation(primary: primary, secondary: secondary), prefs: prefs)
        }
        XCTAssertEqual(wing(.media), 32)
        XCTAssertEqual(wing(.media, .timer), 44)
        XCTAssertEqual(wing(.timer), 44)
        XCTAssertEqual(wing(.stopwatch), 44)
    }

    func testIdleDelayIsClamped() {
        XCTAssertEqual(Preferences.decode(Data(#"{"sleepIdleDelay":1}"#.utf8)).sleepIdleDelay, 15)
        XCTAssertEqual(Preferences.decode(Data("{}".utf8)).sleepIdleDelay, 60)
    }

    func testOldStoredWidthIsIgnored() {
        XCTAssertEqual(Preferences.decode(Data(#"{"compactWing":44}"#.utf8)).sideWidth, 32)
    }
}
