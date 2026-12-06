import XCTest
@testable import MacIslandCore

final class MusicLibraryTests: XCTestCase {
    func testParsingPlaylistsAndTracks() {
        let rs = "\u{1E}", fs = "\u{1F}"
        let list = "0123456789ABCDEF\(fs)Gimnasio\(fs)42\(rs)FEDCBA9876543210\(fs)Con, coma\(fs)3\(rs)\n"
        XCTAssertEqual(MusicLibrary.parsePlaylists(list), [
            MusicPlaylist(id: "0123456789ABCDEF", name: "Gimnasio", count: 42),
            MusicPlaylist(id: "FEDCBA9876543210", name: "Con, coma", count: 3)])
        XCTAssertTrue(MusicLibrary.parsePlaylists("no\(fs)es\(fs)1\(rs)").isEmpty)
        XCTAssertEqual(MusicLibrary.parseTracks("Uno\(fs)Ana\(rs)Dos\(fs)\(rs)"),
                       [MusicTrackItem(id: 1, title: "Uno", artist: "Ana"), MusicTrackItem(id: 2, title: "Dos", artist: "")])
        XCTAssertTrue(MusicLibrary.parseTracks("").isEmpty)
    }

    func testIdentifiersCannotInjectScript() {
        XCTAssertNil(MusicLibrary.tracksScript(playlistID: "\" & (do shell script \"x\") & \""))
        XCTAssertNil(MusicLibrary.playScript(playlistID: "", shuffle: false))
        XCTAssertNil(MusicLibrary.playTrackScript(playlistID: "0123456789ABCDEF", index: 0))
        XCTAssertNotNil(MusicLibrary.playTrackScript(playlistID: "0123456789ABCDEF", index: 5))
    }

    func testTracksCarryPersistentIDs() {
        let rs = "\u{1E}", fs = "\u{1F}"
        let items = MusicLibrary.parseTracks("Uno\(fs)Ana\(fs)0123456789ABCDEF\(rs)Dos\(fs)Bo\(fs)no es id\(rs)")
        XCTAssertEqual(items[0].persistentID, "0123456789ABCDEF")
        XCTAssertNil(items[1].persistentID)
    }

    func testSearchIgnoresCaseAccentsAndWordOrder() {
        let tracks = [MusicTrackItem(id: 1, title: "Canción del Mariachi", artist: "Los Lobos"),
                      MusicTrackItem(id: 2, title: "Bohemian Rhapsody", artist: "Queen"),
                      MusicTrackItem(id: 3, title: "Under Pressure", artist: "Queen & David Bowie")]
        XCTAssertEqual(MusicLibrary.filter(tracks, query: "cancion").map(\.id), [1])
        XCTAssertEqual(MusicLibrary.filter(tracks, query: "QUEEN").map(\.id), [2, 3])
        XCTAssertEqual(MusicLibrary.filter(tracks, query: "rhapsody queen").map(\.id), [2])
        XCTAssertEqual(MusicLibrary.filter(tracks, query: "  ").count, 3)
        XCTAssertTrue(MusicLibrary.filter(tracks, query: "zzz").isEmpty)
    }

    func testSearchQueryCannotBreakOutOfTheScript() throws {
        XCTAssertEqual(MusicLibrary.literal("a\"b\\c"), "\"a\\\"b\\\\c\"")
        let hostile = "x\" & (do shell script \"touch /tmp/pwn\") & \""
        let script = try XCTUnwrap(MusicLibrary.searchScript(playlistID: "0123456789ABCDEF", query: hostile))
        // La palabra elegida va como literal escapado: no queda ninguna comilla sin escapar dentro de ella.
        let key = try XCTUnwrap(MusicLibrary.searchKey(hostile))
        XCTAssertTrue(script.contains(MusicLibrary.literal(key)))
        XCTAssertNil(MusicLibrary.searchScript(playlistID: "0123456789ABCDEF", query: "   "))
        XCTAssertNil(MusicLibrary.searchScript(playlistID: "no es un id", query: "queen"))
        XCTAssertEqual(MusicLibrary.cleanQuery(String(repeating: "a", count: 500)).count, MusicLibrary.maxQueryLength)
        XCTAssertEqual(MusicLibrary.cleanQuery("hola\u{0}\n"), "hola")
    }

    func testPlayByTrackID() {
        XCTAssertNil(MusicLibrary.playTrackScript(playlistID: "0123456789ABCDEF", trackID: "\" & x"))
        XCTAssertNotNil(MusicLibrary.playTrackScript(playlistID: "0123456789ABCDEF", trackID: "FEDCBA9876543210"))
    }
}
