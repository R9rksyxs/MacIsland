import Foundation

public struct BatteryReading: Equatable {
    public var percent: Int
    public var isCharging: Bool
    public var onAC: Bool
    /// Minutos hasta vaciarse o llenarse; `nil` mientras el sistema lo calcula.
    public var minutesRemaining: Int?

    public init(percent: Int, isCharging: Bool, onAC: Bool, minutesRemaining: Int?) {
        self.percent = min(100, max(0, percent))
        self.isCharging = isCharging
        self.onAC = onAC
        self.minutesRemaining = minutesRemaining.flatMap { $0 > 0 ? $0 : nil }
    }

    public var symbolName: String {
        if isCharging || onAC { return "battery.100percent.bolt" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    public var timeText: String? {
        guard let m = minutesRemaining else { return nil }
        let text = m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
        return isCharging ? "\(text) para cargar" : "\(text) restantes"
    }
}

public enum BatteryEvent: Equatable {
    case pluggedIn, unplugged, low(Int)

    public static func between(_ old: BatteryReading?, _ new: BatteryReading) -> BatteryEvent? {
        guard let old = old else { return nil }
        if old.onAC != new.onAC { return new.onAC ? .pluggedIn : .unplugged }
        if !new.onAC {
            for threshold in [10, 20] where old.percent > threshold && new.percent <= threshold {
                return .low(new.percent)
            }
        }
        return nil
    }
}

public enum PowerScripts {
    /// No existe API pública para cambiar el ahorro de batería: se usa `pmset`, que exige administrador.
    /// El texto es fijo; macOS pide la autorización y MacIsland nunca ve la contraseña.
    public static func lowPowerMode(_ on: Bool) -> String {
        "do shell script \"/usr/bin/pmset -a lowpowermode \(on ? 1 : 0)\" "
            + "with prompt \"MacIsland quiere cambiar el ahorro de batería.\" with administrator privileges"
    }
}
