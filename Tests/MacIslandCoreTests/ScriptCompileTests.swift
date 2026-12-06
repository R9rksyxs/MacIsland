#if os(macOS)
import XCTest
@testable import MacIslandCore

/// Compila (sin ejecutar) el AppleScript con el diccionario real de cada app instalada.
final class ScriptCompileTests: XCTestCase {
    private func compile(_ script: String, requires path: String) throws {
        guard FileManager.default.fileExists(atPath: path) else { throw XCTSkip("No está instalado: \(path)") }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).scpt")
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
        process.arguments = ["-o", output.path, "-e", script]
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: watchdog)
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        watchdog.cancel()
        XCTAssertEqual(process.terminationStatus, 0, message)
    }

    func testQuickTime() throws {
        let path = "/System/Applications/QuickTime Player.app"
        try compile(try XCTUnwrap(MediaScripts.status(.quickTime)), requires: path)
        try compile(MediaScripts.quickTimeToggle, requires: path)
        try compile(MediaScripts.quickTimeSeek(5), requires: path)
    }

    func testPlaylists() throws {
        let path = "/System/Applications/Music.app"
        let id = "0123456789ABCDEF"
        try compile(MusicLibrary.playlistsScript, requires: path)
        try compile(try XCTUnwrap(MusicLibrary.tracksScript(playlistID: id)), requires: path)
        try compile(try XCTUnwrap(MusicLibrary.playScript(playlistID: id, shuffle: true)), requires: path)
        try compile(try XCTUnwrap(MusicLibrary.playScript(playlistID: id, shuffle: false)), requires: path)
        try compile(try XCTUnwrap(MusicLibrary.playTrackScript(playlistID: id, index: 3)), requires: path)
        try compile(try XCTUnwrap(MusicLibrary.playTrackScript(playlistID: id, trackID: "FEDCBA9876543210")), requires: path)
        try compile(try XCTUnwrap(MusicLibrary.searchScript(playlistID: id, query: "queen \"bohemian\" \\ rhapsody")), requires: path)
    }

    func testLowPowerMode() throws {
        try compile(PowerScripts.lowPowerMode(true), requires: "/usr/bin/osascript")
        try compile(PowerScripts.lowPowerMode(false), requires: "/usr/bin/osascript")
    }

    func testMusic() throws {
        let path = "/System/Applications/Music.app"
        try compile(try XCTUnwrap(MediaScripts.status(.appleMusic)), requires: path)
        for command in ["playpause", "next track", "previous track", "set player position to 5"] {
            try compile(MediaScripts.tell(.appleMusic, command), requires: path)
        }
    }
}
#endif
