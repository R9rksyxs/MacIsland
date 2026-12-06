import XCTest
@testable import MacIslandCore

final class PomodoroTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let config = PomodoroConfig()          // 25 / 5, descanso largo 15, 4 rondas

    func testDefaultsAreTwentyFiveFive() {
        XCTAssertEqual(config.focusMinutes, 25)
        XCTAssertEqual(config.shortBreakMinutes, 5)
        XCTAssertEqual(config.seconds(for: .focus), 1500)
        XCTAssertEqual(config.seconds(for: .shortBreak), 300)
        let p = Preferences()
        XCTAssertEqual(p.pomodoroConfig, PomodoroConfig())
    }

    func testIdleShowsConfiguredDuration() {
        let p = Pomodoro()
        XCTAssertEqual(p.remaining(at: t0, config: config), 1500)
        XCTAssertEqual(p.progress(at: t0, config: config), 0)
        XCTAssertFalse(p.isActive)
        XCTAssertNil(p.scheduledEnd)
    }

    func testFocusThenBreakThenFocus() {
        var p = Pomodoro()
        p.start(config: config, now: t0)
        XCTAssertEqual(p.run, .running)
        XCTAssertEqual(p.remaining(at: t0.addingTimeInterval(60), config: config), 1440, accuracy: 0.001)
        XCTAssertNil(p.update(now: t0.addingTimeInterval(1499), config: config))

        let end = t0.addingTimeInterval(1500)
        let t = p.update(now: end, config: config)
        XCTAssertEqual(t, PomodoroTransition(from: .focus, to: .shortBreak, autoStarted: true))
        XCTAssertEqual(p.phase, .shortBreak)
        XCTAssertEqual(p.run, .running)           // los descansos arrancan solos
        XCTAssertEqual(p.completedFocus, 1)
        XCTAssertNil(p.update(now: end, config: config), "una sola vez")

        let breakEnd = end.addingTimeInterval(300)
        let back = p.update(now: breakEnd, config: config)
        XCTAssertEqual(back, PomodoroTransition(from: .shortBreak, to: .focus, autoStarted: false))
        XCTAssertEqual(p.run, .idle)              // el enfoque espera
        XCTAssertEqual(p.round, 2)
        XCTAssertEqual(p.remaining(at: breakEnd, config: config), 1500)
    }

    func testLongBreakAfterConfiguredRounds() {
        var c = config
        c.rounds = 2
        c.autoStartFocus = true
        var p = Pomodoro()
        var now = t0
        p.start(config: c, now: now)
        now.addTimeInterval(1500)
        XCTAssertEqual(p.update(now: now, config: c)?.to, .shortBreak)
        now.addTimeInterval(300)
        XCTAssertEqual(p.update(now: now, config: c)?.to, .focus)
        XCTAssertEqual(p.round, 2)
        XCTAssertEqual(p.run, .running)
        now.addTimeInterval(1500)
        XCTAssertEqual(p.update(now: now, config: c)?.to, .longBreak)
        XCTAssertEqual(p.completedFocus, 2)
        now.addTimeInterval(900)
        let end = p.update(now: now, config: c)
        XCTAssertEqual(end?.from, .longBreak)
        XCTAssertEqual(p.round, 1, "el ciclo vuelve a empezar")
    }

    func testPauseAndResumeKeepRemainingTime() {
        var p = Pomodoro()
        p.start(config: config, now: t0)
        p.pause(now: t0.addingTimeInterval(100))
        XCTAssertEqual(p.run, .paused)
        XCTAssertNil(p.scheduledEnd)
        XCTAssertEqual(p.remaining(at: t0.addingTimeInterval(9999), config: config), 1400, accuracy: 0.001)
        XCTAssertNil(p.update(now: t0.addingTimeInterval(9999), config: config), "en pausa no termina")
        p.resume(now: t0.addingTimeInterval(200))
        XCTAssertEqual(p.remaining(at: t0.addingTimeInterval(260), config: config), 1340, accuracy: 0.001)
    }

    func testSkipDoesNotCountAsCompleted() {
        var p = Pomodoro()
        p.start(config: config, now: t0)
        p.skip(config: config, now: t0.addingTimeInterval(10))
        XCTAssertEqual(p.phase, .shortBreak)
        XCTAssertEqual(p.run, .running)
        XCTAssertEqual(p.completedFocus, 0)
        // En reposo, saltar deja la fase siguiente preparada.
        var q = Pomodoro()
        q.skip(config: config, now: t0)
        XCTAssertEqual(q.phase, .shortBreak)
        XCTAssertEqual(q.run, .idle)
    }

    func testSettingsDoNotChangeRunningPhase() {
        var p = Pomodoro()
        p.start(config: config, now: t0)
        var longer = config
        longer.focusMinutes = 50
        XCTAssertEqual(p.total(config: longer), 1500)
        XCTAssertEqual(p.remaining(at: t0, config: longer), 1500)
        p.reset()
        XCTAssertEqual(p.remaining(at: t0, config: longer), 3000)
    }

    func testResetRestoresCycle() {
        var p = Pomodoro()
        p.start(config: config, now: t0)
        _ = p.update(now: t0.addingTimeInterval(1500), config: config)
        p.reset()
        XCTAssertEqual(p, Pomodoro())
    }

    func testSanitizedClampsAbsurdValues() {
        let c = PomodoroConfig(focus: 0, shortBreak: 9999, longBreak: -5, rounds: 1).sanitized()
        XCTAssertEqual(c.focusMinutes, 1)
        XCTAssertEqual(c.shortBreakMinutes, 60)
        XCTAssertEqual(c.longBreakMinutes, 1)
        XCTAssertEqual(c.rounds, 2)
        var prefs = Preferences()
        prefs.pomodoroFocus = 100000
        XCTAssertEqual(prefs.sanitized().pomodoroFocus, 180)
    }

    func testPreferencesKeepPomodoroValuesAndDefaultsForOldData() {
        var prefs = Preferences()
        prefs.pomodoroFocus = 50
        prefs.pomodoroBreak = 10
        let back = Preferences.decode(prefs.encoded() ?? Data())
        XCTAssertEqual(back.pomodoroFocus, 50)
        XCTAssertEqual(back.pomodoroBreak, 10)
        let old = Preferences.decode(Data(#"{"showClock":true}"#.utf8))
        XCTAssertEqual(old.pomodoroFocus, 25)
        XCTAssertEqual(old.pomodoroBreak, 5)
        XCTAssertTrue(old.pomodoroEnabled)
    }

    func testPomodoroUsesTimerPriorityAndWideWing() {
        XCTAssertEqual(ActivityKind.pomodoro.category, .timer)
        let w = IslandLayout.compactWing(Presentation(primary: .pomodoro, secondary: nil), prefs: Preferences())
        XCTAssertGreaterThanOrEqual(w, 44)
    }
}
