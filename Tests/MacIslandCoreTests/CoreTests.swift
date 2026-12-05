import XCTest
#if canImport(MacIslandCore)
@testable import MacIslandCore
#else
@testable import MacIsland
#endif

private let t0 = Date(timeIntervalSince1970: 1_000_000)

final class GeometryTests: XCTestCase {
    private func air13() -> ScreenMetrics {
        ScreenMetrics(frame: CGRect(x: 0, y: 0, width: 1470, height: 956), visibleMaxY: 924,
                      safeAreaTop: 32, leftAreaWidth: 643, rightAreaWidth: 643)
    }

    func testNotchIsDerivedFromAuxiliaryAreas() {
        let n = NotchGeometry.detect(air13())
        XCTAssertTrue(n.hasPhysicalNotch)
        XCTAssertEqual(n.width, 184, accuracy: 0.01)
        XCTAssertEqual(n.height, 32)
        XCTAssertEqual(n.centerX, 735, accuracy: 0.01)
        XCTAssertEqual(n.topY, 956)
    }

    func testSecondaryScreenOffsetIsRespected() {
        var m = air13()
        m.frame.origin = CGPoint(x: -1470, y: 200)
        m.visibleMaxY = 1124
        let n = NotchGeometry.detect(m)
        XCTAssertEqual(n.centerX, -735, accuracy: 0.01)
        XCTAssertEqual(n.topY, 1156)
    }

    func testScreenWithoutNotchGetsVirtualCapsule() {
        let m = ScreenMetrics(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), visibleMaxY: 1055,
                              safeAreaTop: 0, leftAreaWidth: nil, rightAreaWidth: nil)
        let n = NotchGeometry.detect(m)
        XCTAssertFalse(n.hasPhysicalNotch)
        XCTAssertEqual(n.height, 25)
        XCTAssertEqual(n.centerX, 960)
    }

    func testPointerAtTopEdgeCountsAsHit() {
        let n = NotchGeometry.detect(air13())
        let r = n.rect(for: CGSize(width: 184, height: 32))
        XCTAssertTrue(NotchGeometry.hit(CGPoint(x: 735, y: 956), in: r))
        XCTAssertFalse(NotchGeometry.hit(CGPoint(x: 400, y: 956), in: r))
    }

    func testCanvasContainsLargestState() {
        let n = NotchGeometry.detect(air13())
        let prefs = Preferences()
        let canvas = IslandLayout.canvas(notch: n, prefs: prefs)
        for state in [IslandState.compact, .expanded, .large] {
            let l = IslandLayout.compute(state: state, presentation: Presentation(primary: .notification, secondary: nil),
                                         notch: n, prefs: prefs, hovering: true)
            XCTAssertLessThan(l.size.width, canvas.width)
            XCTAssertLessThan(l.size.height, canvas.height)
        }
    }

    func testIdleCompactMatchesNotchExactly() {
        let n = NotchGeometry.detect(air13())
        let l = IslandLayout.compute(state: .compact, presentation: Presentation(primary: nil, secondary: nil),
                                     notch: n, prefs: Preferences(), hovering: false)
        XCTAssertEqual(l.size, CGSize(width: n.width, height: n.height))
    }
}

final class StateMachineTests: XCTestCase {
    private let config = InteractionConfig(hover: .expand, click: .expand, hoverDelay: 0.2, collapseDelay: 1)

    func testHoverExpandsAfterDelay() {
        var m = IslandStateMachine()
        m.handle(.pointerEntered, now: t0, config: config)
        m.handle(.tick, now: t0.addingTimeInterval(0.1), config: config)
        XCTAssertEqual(m.state, .compact)
        m.handle(.tick, now: t0.addingTimeInterval(0.25), config: config)
        XCTAssertEqual(m.state, .expanded)
    }

    func testClickProgressesAndExitCollapses() {
        var m = IslandStateMachine()
        m.handle(.click, now: t0, config: config)
        m.handle(.click, now: t0, config: config)
        XCTAssertEqual(m.state, .large)
        m.handle(.pointerExited, now: t0, config: config)
        m.handle(.tick, now: t0.addingTimeInterval(0.5), config: config)
        XCTAssertEqual(m.state, .large)
        m.handle(.tick, now: t0.addingTimeInterval(1.1), config: config)
        XCTAssertEqual(m.state, .compact)
    }

    func testReenteringCancelsCollapse() {
        var m = IslandStateMachine()
        m.handle(.click, now: t0, config: config)
        m.handle(.pointerExited, now: t0, config: config)
        m.handle(.pointerEntered, now: t0.addingTimeInterval(0.5), config: config)
        m.handle(.tick, now: t0.addingTimeInterval(5), config: config)
        XCTAssertEqual(m.state, .expanded)
    }

    func testPlayPauseClickDoesNotChangeState() {
        var m = IslandStateMachine()
        let c = InteractionConfig(hover: .none, click: .playPause, hoverDelay: 0, collapseDelay: 1)
        XCTAssertTrue(m.handle(.click, now: t0, config: c))
        XCTAssertEqual(m.state, .compact)
    }
}

final class PriorityTests: XCTestCase {
    func testCriticalBeatsEverythingAndMediaStaysAsSecondary() {
        let p = PriorityResolver.resolve([
            Activity(kind: .media, since: t0),
            Activity(kind: .volume, since: t0, expiresAt: t0.addingTimeInterval(2)),
            Activity(kind: .criticalAlert, since: t0)
        ], order: Preferences().priorityOrder, now: t0)
        XCTAssertEqual(p.primary, .criticalAlert)
        XCTAssertEqual(p.secondary, .media)
    }

    func testExpiredTransientFallsBackToMedia() {
        let p = PriorityResolver.resolve([
            Activity(kind: .media, since: t0),
            Activity(kind: .clipboard, since: t0, expiresAt: t0.addingTimeInterval(1))
        ], order: Preferences().priorityOrder, now: t0.addingTimeInterval(2))
        XCTAssertEqual(p.primary, .media)
        XCTAssertNil(p.secondary)
    }

    func testUserOrderIsHonoured() {
        var prefs = Preferences()
        prefs.priorityOrder = [.media, .timer]
        let order = prefs.sanitized().priorityOrder
        XCTAssertEqual(order.first, .critical)
        XCTAssertEqual(order.count, PriorityCategory.allCases.count)
        let p = PriorityResolver.resolve([Activity(kind: .timer, since: t0), Activity(kind: .media, since: t0)],
                                         order: order, now: t0)
        XCTAssertEqual(p.primary, .media)
    }
}

final class NotificationQueueTests: XCTestCase {
    private func note(_ title: String, critical: Bool = false) -> IslandNotification {
        IslandNotification(appName: "App", title: title, message: "m", isCritical: critical)
    }

    func testGroupingAndOrder() {
        var q = IslandQueue(duration: 5)
        q.push(note("a")); q.push(note("b")); q.push(note("b")); q.push(note("a"))
        XCTAssertEqual(q.current?.count, 2)
        XCTAssertEqual(q.pending.count, 1)
        XCTAssertEqual(q.pending.first?.count, 2)
    }

    func testTimeOnlyRunsWhileVisible() {
        var q = IslandQueue(duration: 5)
        q.push(note("a"))
        q.elapse(100, visible: false)
        XCTAssertNotNil(q.current)
        q.elapse(5, visible: true)
        XCTAssertNil(q.current)
    }

    func testCriticalPreemptsAndPreviousReturns() {
        var q = IslandQueue(duration: 5)
        q.push(note("a")); q.push(note("urgente", critical: true))
        XCTAssertEqual(q.current?.title, "urgente")
        q.dismissCurrent()
        XCTAssertEqual(q.current?.title, "a")
    }

    func testRateLimiter() {
        var r = RateLimiter(limit: 2, window: 10)
        XCTAssertTrue(r.allow(now: t0))
        XCTAssertTrue(r.allow(now: t0))
        XCTAssertFalse(r.allow(now: t0))
        XCTAssertTrue(r.allow(now: t0.addingTimeInterval(10)))
    }
}

final class ClockTests: XCTestCase {
    func testCountdownPauseResumeFinishOnce() {
        var c = CountdownTimer()
        c.start(60, now: t0)
        c.pause(now: t0.addingTimeInterval(20))
        XCTAssertEqual(c.remaining(at: t0.addingTimeInterval(500)), 40, accuracy: 0.001)
        c.resume(now: t0.addingTimeInterval(500))
        XCTAssertFalse(c.update(now: t0.addingTimeInterval(539)))
        XCTAssertTrue(c.update(now: t0.addingTimeInterval(541)))
        XCTAssertFalse(c.update(now: t0.addingTimeInterval(542)))
        XCTAssertEqual(c.progress(at: t0), 1)
    }

    func testStopwatch() {
        var s = Stopwatch()
        s.start(now: t0)
        s.lap(now: t0.addingTimeInterval(2))
        s.pause(now: t0.addingTimeInterval(3))
        s.start(now: t0.addingTimeInterval(10))
        XCTAssertEqual(s.elapsed(at: t0.addingTimeInterval(12)), 5, accuracy: 0.001)
        XCTAssertEqual(s.laps, [2])
    }
}

final class FormattingAndParsingTests: XCTestCase {
    func testTimeFormat() {
        XCTAssertEqual(Format.time(0), "0:00")
        XCTAssertEqual(Format.time(65), "1:05")
        XCTAssertEqual(Format.time(3661), "1:01:01")
        XCTAssertEqual(Format.time(59.2, roundUp: true), "1:00")
    }

    func testFileNames() {
        XCTAssertEqual(FileNames.sanitize("../../etc/passwd"), "_.._etc_passwd")
        XCTAssertEqual(FileNames.sanitize("..."), "descarga")
        XCTAssertEqual(FileNames.unique("a.zip") { $0 == "a.zip" }, "a 2.zip")
    }

    func testTransferETA() {
        var m = TransferMeter()
        m.sample(bytes: 0, at: t0)
        m.sample(bytes: 1000, at: t0.addingTimeInterval(1))
        XCTAssertEqual(m.eta(received: 1000, total: 3000) ?? 0, 2, accuracy: 0.001)
    }

    func testSpanishDecimalsAndSpotifyMilliseconds() {
        let raw = ["playing", "Canción", "Artista", "Álbum", "200000", "12,5"].joined(separator: "\u{1F}")
        let info = MediaParsing.scriptOutput(raw, source: .spotify, now: t0)
        XCTAssertEqual(info?.duration, 200)
        XCTAssertEqual(info?.anchorPosition, 12.5)
        XCTAssertEqual(info?.position(at: t0.addingTimeInterval(1000)), 200)
    }

    func testExternalNowPlayingLine() {
        let json = #"{"type":"data","diff":false,"payload":{"bundleIdentifier":"com.apple.Safari","title":"Vídeo","playing":true,"durationMicros":90000000,"elapsedTimeMicros":3000000}}"#
        let parsed = MediaParsing.externalLine(Data(json.utf8), now: t0)
        XCTAssertEqual(parsed?.info?.duration, 90)
        XCTAssertEqual(parsed?.info?.source, .external(bundleID: "com.apple.Safari"))
    }

    func testURLCommands() {
        XCTAssertEqual(URLCommand.parse(URL(string: "macisland://timer?minutes=5")!), .timer(seconds: 300))
        XCTAssertNil(URLCommand.parse(URL(string: "macisland://timer?minutes=inf")!))
        XCTAssertNil(URLCommand.parse(URL(string: "macisland://download?url=x")!))
        XCTAssertNil(URLCommand.parse(URL(string: "https://notify?title=a")!))
    }

    func testPreferencesTolerateMissingAndBadKeys() {
        let p = Preferences.decode(Data(#"{"compactWing":9999,"theme":"nope","showClock":true}"#.utf8))
        XCTAssertEqual(p.compactWing, 90)
        XCTAssertEqual(p.theme, .black)
        XCTAssertTrue(p.showClock)
    }

    func testBatteryEvents() {
        let a = BatteryReading(percent: 21, isCharging: false, onAC: false, minutesRemaining: -1)
        let b = BatteryReading(percent: 20, isCharging: false, onAC: false, minutesRemaining: 80)
        XCTAssertNil(a.minutesRemaining)
        XCTAssertEqual(BatteryEvent.between(a, b), .low(20))
        XCTAssertNil(BatteryEvent.between(nil, b))
    }
}

final class MediaSessionTests: XCTestCase {
    private func info(_ source: MediaSource, playing: Bool, position: TimeInterval = 10, date: Date = t0) -> NowPlaying {
        NowPlaying(source: source, title: "T", artist: "A", album: "", duration: 200,
                   position: position, date: date, isPlaying: playing)
    }

    func testLatestStartedSourceWins() {
        var s = MediaSessions()
        s.update(info(.spotify, playing: true), now: t0)
        s.update(info(.browser(bundleID: "com.apple.Safari"), playing: true), now: t0.addingTimeInterval(5))
        XCTAssertEqual(s.current?.source, .browser(bundleID: "com.apple.Safari"))
        s.update(info(.browser(bundleID: "com.apple.Safari"), playing: false), now: t0.addingTimeInterval(9))
        XCTAssertEqual(s.current?.source, .spotify)
    }

    func testPinIsHonouredUntilAnotherSourceStarts() {
        var s = MediaSessions()
        s.update(info(.spotify, playing: false), now: t0)
        s.update(info(.appleMusic, playing: true), now: t0)
        s.pin(.spotify)
        XCTAssertEqual(s.current?.source, .spotify)
        s.update(info(.quickTime, playing: true), now: t0.addingTimeInterval(1))
        XCTAssertEqual(s.current?.source, .quickTime)
    }

    func testSmallDriftKeepsAnchorAndJumpsAreApplied() {
        var s = MediaSessions()
        s.update(info(.spotify, playing: true), now: t0)
        s.update(info(.spotify, playing: true, position: 12.4, date: t0.addingTimeInterval(2)),
                 now: t0.addingTimeInterval(2))
        XCTAssertEqual(s.current?.anchorDate, t0)
        s.update(info(.spotify, playing: true, position: 90, date: t0.addingTimeInterval(3)),
                 now: t0.addingTimeInterval(3))
        XCTAssertEqual(s.current?.anchorPosition, 90)
    }
}

final class BrowserMediaTests: XCTestCase {
    func testJavaScriptCanBeEmbeddedInAppleScript() {
        for js in [BrowserMedia.probeJavaScript, BrowserMedia.toggleJavaScript, BrowserMedia.seekJavaScript(.infinity)] {
            XCTAssertFalse(js.contains("\""))
            XCTAssertFalse(js.contains("\\"))
        }
    }

    func testHostileURLCannotEscapeTheLiteral() {
        XCTAssertEqual(BrowserMedia.literal(#"a"b\c"#), #""a\"b\\c""#)
        XCTAssertNil(BrowserMedia.literal("a\nb"))
        XCTAssertNil(BrowserMedia.controlScript(bundleID: "com.evil", pageURL: "https://a", javaScript: ""))
    }

    func testParsingPrefersPlayingTabAndBuildsThumbnail() {
        let paused = "https://vimeo.com/1\u{1F}{\"title\":\"Uno\",\"playing\":false}\u{1E}"
        let playing = "https://www.youtube.com/watch?v=abc_123\u{1F}{\"title\":\"Dos\",\"playing\":true,\"video\":true,\"duration\":60,\"position\":5,\"art\":\"\"}\u{1E}\n"
        let result = BrowserMedia.parse(paused + playing, bundleID: BrowserMedia.safari, now: t0)
        XCTAssertEqual(result?.info.title, "Dos")
        XCTAssertEqual(result?.info.isVideo, true)
        XCTAssertEqual(result?.artworkURL?.absoluteString, "https://i.ytimg.com/vi/abc_123/hqdefault.jpg")
        XCTAssertNil(BrowserMedia.youTubeThumbnail("https://youtube.com.evil.net/watch?v=a"))
    }
}
