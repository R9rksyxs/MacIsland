import XCTest
@testable import MacIslandCore

final class LyricsTests: XCTestCase {
    func testParsesTimedLinesTagsAndRepeats() {
        let lrc = "[ar:Alguien]\n[00:10.50] Uno\n[00:05.00]Dos\n[00:20.00][00:30.00]Coro <00:20.10>fin\n[00:40.00]\nsin marca"
        let lines = LRCLib.parseLRC(lrc)
        XCTAssertEqual(lines.map { $0.text }, ["Dos", "Uno", "Coro fin", "Coro fin", ""])
        XCTAssertEqual(lines.map { $0.time }, [5, 10.5, 20, 30, 40])
    }

    func testCurrentLineFollowsPosition() {
        let lyrics = Lyrics(lines: LRCLib.parseLRC("[00:05.00]a\n[00:10.00]b\n[00:15.00]c"), synced: true)
        XCTAssertNil(lyrics.index(at: 2))
        XCTAssertEqual(lyrics.index(at: 4.8), 0)
        XCTAssertEqual(lyrics.index(at: 12), 1)
        XCTAssertEqual(lyrics.index(at: 999), 2)
        XCTAssertNil(Lyrics(lines: [LyricLine(time: nil, text: "x")], synced: false).index(at: 5))
    }

    func testResponses() throws {
        let get = Data(#"{"instrumental":false,"plainLyrics":"a\nb","syncedLyrics":"[00:01.00] a\n[00:02.00] b"}"#.utf8)
        XCTAssertEqual(LRCLib.lyrics(fromGet: get)?.synced, true)
        let plain = Data(#"{"instrumental":false,"plainLyrics":"a\nb","syncedLyrics":null}"#.utf8)
        XCTAssertEqual(LRCLib.lyrics(fromGet: plain)?.synced, false)
        XCTAssertNil(LRCLib.lyrics(fromGet: Data(#"{"instrumental":true,"plainLyrics":"x"}"#.utf8)))
        XCTAssertNil(LRCLib.lyrics(fromGet: Data(#"{"statusCode":404}"#.utf8)))
        let search = Data(#"[{"duration":100,"syncedLyrics":"[00:01.00] a\n[00:02.00] b"},{"duration":200,"syncedLyrics":"[00:01.00] c\n[00:02.00] d"}]"#.utf8)
        XCTAssertEqual(LRCLib.lyrics(fromSearch: search, duration: 199)?.lines.first?.text, "c")
        XCTAssertNotNil(LRCLib.getURL(title: "A & B", artist: "C", album: "", duration: 200.4))
        XCTAssertEqual(LRCLib.getURL(title: "A", artist: "C", album: "", duration: 200.4)?.query,
                       "track_name=A&artist_name=C&duration=200")
    }

    /// Contrato real con el servicio. Sin red o sin esa canción en su base de datos, se omite.
    func testLiveServiceMatchesParser() async throws {
        let url = try XCTUnwrap(LRCLib.getURL(title: "Bohemian Rhapsody", artist: "Queen",
                                              album: "A Night at the Opera", duration: 354))
        var request = URLRequest(url: url)
        request.setValue(LRCLib.userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        let data: Data
        do {
            let (body, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 200 { throw XCTSkip("Servicio de letras: HTTP \(status)") }
            data = body
        } catch let error as URLError {
            throw XCTSkip("Sin red: \(error.localizedDescription)")
        }
        let lyrics = try XCTUnwrap(LRCLib.lyrics(fromGet: data), "La respuesta real no se pudo interpretar")
        XCTAssertGreaterThan(lyrics.lines.count, 5)
    }
}
