import Foundation

/// Órdenes del esquema `macisland://`. Cualquier app o web puede invocarlo, así que
/// solo admite acciones inofensivas y recorta las longitudes. No inicia descargas.
public enum URLCommand: Equatable {
    case notify(app: String, title: String, message: String, critical: Bool)
    case timer(seconds: TimeInterval)
    case open

    public static func parse(_ url: URL) -> URLCommand? {
        guard url.scheme?.lowercased() == "macisland",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] { query[item.name] = item.value ?? "" }
        switch parts.host?.lowercased() {
        case "notify":
            guard let title = query["title"], !title.isEmpty else { return nil }
            return .notify(app: clip(query["app"] ?? "Externa", 40),
                           title: clip(title, 80),
                           message: clip(query["message"] ?? "", 240),
                           critical: query["critical"] == "1")
        case "timer":
            let minutes = Double(query["minutes"] ?? "") ?? 0
            let seconds = Double(query["seconds"] ?? "") ?? 0
            let total = minutes * 60 + seconds
            guard total.isFinite, total >= 1, total <= 24 * 3600 else { return nil }
            return .timer(seconds: total)
        case "open":
            return .open
        default:
            return nil
        }
    }

    private static func clip(_ s: String, _ n: Int) -> String { String(s.prefix(n)) }
}
