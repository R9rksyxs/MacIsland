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

    private func compileBrowser(_ id: String, path: String) throws {
        try compile(BrowserMedia.probeScript(bundleID: id), requires: path)
        let control = try XCTUnwrap(BrowserMedia.controlScript(
            bundleID: id, pageURL: "https://www.youtube.com/watch?v=a", javaScript: BrowserMedia.toggleJavaScript))
        try compile(control, requires: path)
    }

    func testSafari() throws { try compileBrowser("com.apple.Safari", path: "/Applications/Safari.app") }
    func testChrome() throws { try compileBrowser("com.google.Chrome", path: "/Applications/Google Chrome.app") }
    func testEdge() throws { try compileBrowser("com.microsoft.edgemac", path: "/Applications/Microsoft Edge.app") }

    func testQuickTime() throws {
        let path = "/System/Applications/QuickTime Player.app"
        try compile(try XCTUnwrap(MediaScripts.status(.quickTime)), requires: path)
        try compile(MediaScripts.quickTimeToggle, requires: path)
        try compile(MediaScripts.quickTimeSeek(5), requires: path)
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
