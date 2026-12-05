import Foundation

public struct WeatherPlace: Codable, Equatable, Sendable {
    public var name: String
    public var detail: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, detail: String, latitude: Double, longitude: Double) {
        self.name = name
        self.detail = detail
        self.latitude = latitude
        self.longitude = longitude
    }

    public var id: String { "\(latitude),\(longitude)" }
}

public struct WeatherNow: Codable, Equatable {
    public var temperature, apparent, wind: Double
    public var humidity, code: Int
    public var isDay: Bool
}

public struct WeatherHour: Codable, Equatable {
    public var date: Date
    public var temperature: Double
    public var code, rain: Int
    public var isDay: Bool
}

public struct WeatherDay: Codable, Equatable {
    /// Mediodía UTC de la fecha local: se formatea siempre en UTC.
    public var date: Date
    public var code, rain: Int
    public var minimum, maximum, uv: Double
    public var sunrise, sunset: Date?
}

public struct WeatherReport: Codable, Equatable {
    public var place: WeatherPlace
    public var timeZoneID: String
    public var utcOffset: Int
    public var now: WeatherNow
    public var hours: [WeatherHour]
    public var days: [WeatherDay]
    public var fetched: Date

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneID) ?? TimeZone(secondsFromGMT: utcOffset) ?? .current
    }

    /// Próximas horas a partir de la actual, una de cada `step`.
    public func upcomingHours(from date: Date, step: Int = 2, count: Int = 8) -> [WeatherHour] {
        guard let first = hours.firstIndex(where: { $0.date.addingTimeInterval(3600) > date }) else { return [] }
        return Array(stride(from: first, to: hours.count, by: max(1, step)).prefix(count).map { hours[$0] })
    }

    /// Días desde hoy (en la hora local del lugar).
    public func upcomingDays(from date: Date, count: Int = 5) -> [WeatherDay] {
        let today = (date.timeIntervalSince1970 + Double(utcOffset)) / 86400
        return Array(days.filter { ($0.date.timeIntervalSince1970 / 86400).rounded(.down) >= today.rounded(.down) }
            .prefix(count))
    }
}

/// Servicio meteorológico Open-Meteo: sin clave, gratuito para uso no comercial (CC BY 4.0).
public enum OpenMeteo {
    public static func forecastURL(for place: WeatherPlace) -> URL? {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", place.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max,sunrise,sunset"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_days", value: "6")
        ]
        return parts?.url
    }

    public static func searchURL(_ text: String) -> URL? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { return nil }
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [URLQueryItem(name: "name", value: String(name.prefix(80))),
                             URLQueryItem(name: "count", value: "6"),
                             URLQueryItem(name: "language", value: "es")]
        return parts?.url
    }

    public static func places(_ data: Data) -> [WeatherPlace] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { item in
            guard let name = item["name"] as? String,
                  let latitude = (item["latitude"] as? NSNumber)?.doubleValue,
                  let longitude = (item["longitude"] as? NSNumber)?.doubleValue else { return nil }
            let detail = [item["admin1"] as? String, item["country"] as? String].compactMap { $0 }.joined(separator: ", ")
            return WeatherPlace(name: name, detail: detail, latitude: latitude, longitude: longitude)
        }
    }

    public static func report(_ data: Data, place: WeatherPlace, fetched: Date) -> WeatherReport? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let current = root["current"] as? [String: Any],
              let hourly = root["hourly"] as? [String: Any],
              let daily = root["daily"] as? [String: Any],
              let temperature = number(current["temperature_2m"]),
              let code = number(current["weather_code"]) else { return nil }
        let offset = Int(number(root["utc_offset_seconds"]) ?? 0)
        let now = WeatherNow(temperature: temperature,
                             apparent: number(current["apparent_temperature"]) ?? temperature,
                             wind: number(current["wind_speed_10m"]) ?? 0,
                             humidity: Int(number(current["relative_humidity_2m"]) ?? 0),
                             code: Int(code),
                             isDay: number(current["is_day"]) != 0)

        func column(_ table: [String: Any], _ key: String) -> [Double?] {
            (table[key] as? [Any])?.map { number($0) } ?? []
        }
        func value(_ list: [Double?], _ i: Int) -> Double? { i < list.count ? list[i] : nil }

        let hourTimes = column(hourly, "time")
        let temperatures = column(hourly, "temperature_2m")
        let hourCodes = column(hourly, "weather_code")
        let hourRain = column(hourly, "precipitation_probability")
        let daylight = column(hourly, "is_day")
        let hours: [WeatherHour] = hourTimes.indices.compactMap { i in
            guard let time = hourTimes[i], let t = value(temperatures, i) else { return nil }
            return WeatherHour(date: Date(timeIntervalSince1970: time), temperature: t,
                               code: Int(value(hourCodes, i) ?? 0), rain: Int(value(hourRain, i) ?? 0),
                               isDay: value(daylight, i) != 0)
        }

        let dayTimes = column(daily, "time")
        let highs = column(daily, "temperature_2m_max")
        let lows = column(daily, "temperature_2m_min")
        let dayCodes = column(daily, "weather_code")
        let dayRain = column(daily, "precipitation_probability_max")
        let uv = column(daily, "uv_index_max")
        let sunrise = column(daily, "sunrise")
        let sunset = column(daily, "sunset")
        let days: [WeatherDay] = dayTimes.indices.compactMap { i in
            guard let time = dayTimes[i], let high = value(highs, i), let low = value(lows, i) else { return nil }
            let noon = ((time + Double(offset) + 43200) / 86400).rounded(.down) * 86400 + 43200
            return WeatherDay(date: Date(timeIntervalSince1970: noon),
                              code: Int(value(dayCodes, i) ?? 0), rain: Int(value(dayRain, i) ?? 0),
                              minimum: low, maximum: high, uv: value(uv, i) ?? 0,
                              sunrise: value(sunrise, i).map { Date(timeIntervalSince1970: $0) },
                              sunset: value(sunset, i).map { Date(timeIntervalSince1970: $0) })
        }
        guard !hours.isEmpty, !days.isEmpty else { return nil }
        return WeatherReport(place: place, timeZoneID: root["timezone"] as? String ?? "", utcOffset: offset,
                             now: now, hours: hours, days: days, fetched: fetched)
    }

    private static func number(_ item: Any?) -> Double? { (item as? NSNumber)?.doubleValue }
}

/// Códigos meteorológicos de la OMM.
public enum WeatherCode {
    public enum Sky: Equatable { case clear, cloudy, fog, rain, snow, storm }

    public static func sky(_ code: Int) -> Sky {
        switch code {
        case 0, 1: return .clear
        case 45, 48: return .fog
        case 51...67, 80...82: return .rain
        case 71...77, 85, 86: return .snow
        case 95...99: return .storm
        default: return .cloudy
        }
    }

    public static func text(_ code: Int) -> String {
        switch code {
        case 0: return "Despejado"
        case 1: return "Casi despejado"
        case 2: return "Intervalos nubosos"
        case 3: return "Cubierto"
        case 45, 48: return "Niebla"
        case 51, 53, 55: return "Llovizna"
        case 56, 57: return "Llovizna helada"
        case 61: return "Lluvia débil"
        case 63: return "Lluvia"
        case 65: return "Lluvia intensa"
        case 66, 67: return "Lluvia helada"
        case 71, 73, 75, 77: return "Nieve"
        case 80, 81, 82: return "Chubascos"
        case 85, 86: return "Chubascos de nieve"
        case 95: return "Tormenta"
        case 96, 99: return "Tormenta con granizo"
        default: return "Variable"
        }
    }

    /// Nombre de SF Symbols.
    public static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0, 1: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57, 66, 67: return "cloud.sleet.fill"
        case 61, 63: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81: return isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
