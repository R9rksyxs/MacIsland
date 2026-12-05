import Foundation

/// Vídeo y audio de pestañas del navegador mediante AppleScript. Requiere que el usuario active
/// "Permitir JavaScript desde eventos de Apple". El código inyectado es fijo y solo toca el reproductor.
public enum BrowserMedia {
    public static let safari = "com.apple.Safari"
    public static let browserIDs = [safari, "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac"]
    public static let recordSeparator: Character = "\u{1E}"
    /// Código de error propio cuando ninguna pestaña deja ejecutar JavaScript.
    public static let javaScriptErrorCode = 9001

    static let hosts = ["youtube.com/", "youtu.be/", "vimeo.com/", "twitch.tv/", "netflix.com/watch",
                        "primevideo.com/", "disneyplus.com/", "max.com/", "open.spotify.com/",
                        "soundcloud.com/", "rtve.es/", "atresplayer.com/", "tiktok.com/"]

    // El JavaScript no puede contener comillas dobles ni barras invertidas (va dentro de AppleScript).
    private static let select = "var m=Array.prototype.slice.call(document.querySelectorAll('video,audio')).filter(function(e){return !e.muted&&(e.currentTime>0||!e.paused)});m.sort(function(a,b){return (a.paused-b.paused)||((b.duration||0)-(a.duration||0))});var e=m[0];"

    public static let probeJavaScript = "(function(){" + select + "if(!e)return '';var d=navigator.mediaSession&&navigator.mediaSession.metadata;var art=d&&d.artwork&&d.artwork.length?d.artwork[d.artwork.length-1].src:(e.poster||'');return JSON.stringify({title:(d&&d.title)||document.title,artist:(d&&d.artist)||location.hostname,art:art,position:e.currentTime,duration:isFinite(e.duration)?e.duration:0,playing:!e.paused,video:e.tagName==='VIDEO'})})()"

    public static let toggleJavaScript = "(function(){" + select + "if(e){if(e.paused){e.play()}else{e.pause()}}return 'ok'})()"

    public static func seekJavaScript(_ seconds: TimeInterval) -> String {
        let whole = seconds.isFinite ? Int(min(max(0, seconds), 1_000_000)) : 0
        return "(function(){" + select + "if(e){e.currentTime=\(whole)}return 'ok'})()"
    }

    /// Literal de AppleScript seguro. La URL la controla la página: nunca se interpola sin escapar.
    public static func literal(_ text: String) -> String? {
        guard text.count <= 4000,
              !text.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || $0.value == 0x2028 || $0.value == 0x2029 })
        else { return nil }
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func execute(_ javaScript: String, safari isSafari: Bool) -> String {
        isSafari ? "do JavaScript \"\(javaScript)\" in t" : "execute t javascript \"\(javaScript)\""
    }

    public static func probeScript(bundleID: String) -> String {
        let isSafari = bundleID == safari
        let front = isSafari ? "current tab of front window" : "active tab of front window"
        let wanted = hosts.map { "u contains \"\($0)\"" }.joined(separator: " or ")
        return """
        tell application id "\(bundleID)"
            set sep to character id 31
            set rs to character id 30
            set found to ""
            set problem to ""
            set frontURL to ""
            try
                set frontURL to URL of \(front)
            end try
            repeat with w in windows
                try
                    repeat with t in tabs of w
                        set u to URL of t
                        if u is not missing value then
                            if \(wanted) or (u as text) is (frontURL as text) then
                                try
                                    set r to \(execute(probeJavaScript, safari: isSafari))
                                    if r is not missing value then
                                        if (r as text) is not "" then set found to found & u & sep & r & rs
                                    end if
                                on error errText
                                    set problem to errText
                                end try
                            end if
                        end if
                    end repeat
                end try
            end repeat
            if found is "" and problem is not "" then error problem number \(javaScriptErrorCode)
            return found
        end tell
        """
    }

    public static func controlScript(bundleID: String, pageURL: String, javaScript: String) -> String? {
        guard browserIDs.contains(bundleID), let target = literal(pageURL) else { return nil }
        return """
        tell application id "\(bundleID)"
            repeat with w in windows
                repeat with t in tabs of w
                    if (URL of t) is \(target) then
                        \(execute(javaScript, safari: bundleID == safari))
                        return "ok"
                    end if
                end repeat
            end repeat
            return "missing"
        end tell
        """
    }

    public struct Result: Equatable {
        public var info: NowPlaying
        public var artworkURL: URL?
    }

    /// Registros `URL ␟ JSON ␞`. Se prefiere la pestaña que está reproduciendo.
    public static func parse(_ output: String, bundleID: String, now: Date) -> Result? {
        var results: [Result] = []
        for record in output.split(separator: recordSeparator) {
            let fields = record.split(separator: MediaParsing.fieldSeparator, maxSplits: 1).map(String.init)
            guard fields.count == 2,
                  let json = (try? JSONSerialization.jsonObject(with: Data(fields[1].utf8))) as? [String: Any],
                  let title = json["title"] as? String, !title.isEmpty else { continue }
            let page = fields[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let info = NowPlaying(source: .browser(bundleID: bundleID),
                                  title: String(title.prefix(200)),
                                  artist: String((json["artist"] as? String ?? "").prefix(120)),
                                  album: "",
                                  duration: (json["duration"] as? NSNumber)?.doubleValue ?? 0,
                                  position: (json["position"] as? NSNumber)?.doubleValue ?? 0,
                                  date: now,
                                  isPlaying: json["playing"] as? Bool ?? false,
                                  isVideo: json["video"] as? Bool ?? true,
                                  pageURL: page)
            var art = (json["art"] as? String).flatMap { URL(string: $0) }
            if art?.scheme != "https" { art = youTubeThumbnail(page) }
            results.append(Result(info: info, artworkURL: art))
        }
        return results.first { $0.info.isPlaying } ?? results.first
    }

    public static func youTubeThumbnail(_ page: String) -> URL? {
        guard let parts = URLComponents(string: page), let host = parts.host,
              host == "youtube.com" || host.hasSuffix(".youtube.com"),
              let id = parts.queryItems?.first(where: { $0.name == "v" })?.value,
              !id.isEmpty, id.count <= 20,
              id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
    }
}
