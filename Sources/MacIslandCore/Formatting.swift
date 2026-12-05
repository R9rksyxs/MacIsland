import Foundation

public enum Format {
    /// `m:ss` o `h:mm:ss`.
    public static func time(_ seconds: TimeInterval, roundUp: Bool = false) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(roundUp ? seconds.rounded(.up) : seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? "\(h):\(pad(m)):\(pad(s))" : "\(m):\(pad(s))"
    }

    public static func stopwatch(_ seconds: TimeInterval) -> String {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let tenths = Int((safe * 10).rounded(.down)) % 10
        return "\(time(safe)).\(tenths)"
    }

    public static func bytes(_ count: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(max(0, count))
        var i = 0
        while value >= 1000 && i < units.count - 1 { value /= 1000; i += 1 }
        if i == 0 { return "\(Int(value)) B" }
        return String(format: "%.1f %@", value, units[i])
    }

    private static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}

public struct TransferMeter: Equatable {
    public private(set) var bytesPerSecond: Double = 0
    private var lastBytes: Int64 = 0
    private var lastDate: Date?

    public init() {}

    /// Media móvil exponencial; ignora muestras a menos de 250 ms.
    public mutating func sample(bytes: Int64, at now: Date) {
        guard let previous = lastDate else { lastDate = now; lastBytes = bytes; return }
        let dt = now.timeIntervalSince(previous)
        guard dt >= 0.25 else { return }
        let instant = Double(max(0, bytes - lastBytes)) / dt
        bytesPerSecond = bytesPerSecond == 0 ? instant : bytesPerSecond * 0.7 + instant * 0.3
        lastDate = now
        lastBytes = bytes
    }

    public func eta(received: Int64, total: Int64) -> TimeInterval? {
        guard total > 0, bytesPerSecond > 1, received <= total else { return nil }
        return Double(total - received) / bytesPerSecond
    }
}

public enum FileNames {
    /// Elimina separadores de ruta y nombres peligrosos de un nombre sugerido por un servidor.
    public static func sanitize(_ raw: String) -> String {
        var name = raw.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        name = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 200 { name = String(name.suffix(200)) }
        return name.isEmpty ? "descarga" : name
    }

    /// Añade " 2", " 3"… hasta encontrar un nombre libre.
    public static func unique(_ name: String, exists: (String) -> Bool) -> String {
        if !exists(name) { return name }
        let ns = name as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var i = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"
            if !exists(candidate) { return candidate }
            i += 1
        }
    }
}
