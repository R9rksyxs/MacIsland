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
}
