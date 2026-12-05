import SwiftUI
import AppKit
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Pestaña del tiempo: ahora a la izquierda; curva de las próximas horas y cinco días a la derecha.
struct WeatherPane: View {
    @ObservedObject var weather: WeatherService
    let chooseCity: () -> Void

    var body: some View {
        ZStack {
            if let report = weather.report, report.place == weather.place {
                HStack(spacing: 10) {
                    WeatherNowCard(weather: weather, report: report, chooseCity: chooseCity)
                        .frame(width: 176)
                    VStack(spacing: 8) {
                        HourlyCard(report: report)
                        DaysCard(report: report).frame(height: 96)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if weather.loading {
                ProgressView().controlSize(.small)
            } else {
                setup
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: weather.report)
        .onAppear { weather.refreshIfStale() }
    }

    private var setup: some View {
        VStack(spacing: 10) {
            Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 42))
            Text(weather.isConfigured ? "No hay datos todavía" : "Configura el tiempo")
                .font(.system(size: 16, weight: .semibold))
            if let message = weather.message {
                Text(message).font(.system(size: 11)).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                Button("Usar mi ubicación") { weather.useCurrentLocation() }
                    .buttonStyle(IslandButtonStyle(prominent: true))
                Button("Elegir ciudad…") { chooseCity() }.buttonStyle(IslandButtonStyle())
                if weather.isConfigured {
                    Button("Reintentar") { weather.refresh() }.buttonStyle(IslandButtonStyle())
                }
            }
            .font(.system(size: 12, weight: .medium))
        }
    }
}

/// Temperatura actual en la cabecera del reproductor.
struct WeatherChip: View {
    @ObservedObject var weather: WeatherService
    let action: () -> Void

    var body: some View {
        if let report = weather.report, report.place == weather.place,
           Date().timeIntervalSince(report.fetched) < 2 * 3600 {
            Button(action: action) {
                HStack(spacing: 3) {
                    Image(systemName: WeatherCode.symbol(report.now.code, isDay: report.now.isDay))
                        .symbolRenderingMode(.multicolor)
                    Text("\(Int(report.now.temperature.rounded()))°").monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .help("\(report.place.name): \(WeatherCode.text(report.now.code))")
        }
    }
}

private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }

private func weatherText(_ date: Date, _ format: String, _ zone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "es_ES")
    formatter.timeZone = zone
    formatter.dateFormat = format
    return formatter.string(from: date)
}

struct WeatherCardBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color.white.opacity(0.055))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }
}

struct WeatherNowCard: View {
    @ObservedObject var weather: WeatherService
    let report: WeatherReport
    let chooseCity: () -> Void

    var body: some View {
        let now = report.now
        let today = report.upcomingDays(from: Date(), count: 1).first
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button(action: chooseCity) {
                    HStack(spacing: 4) {
                        Image(systemName: weather.followsLocation ? "location.fill" : "mappin.and.ellipse")
                            .font(.system(size: 9, weight: .bold))
                        Text(report.place.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help("Cambiar de ciudad")
                Spacer(minLength: 0)
                if weather.loading {
                    ProgressView().controlSize(.mini)
                } else {
                    Button { weather.refresh() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .bold))
                            .frame(width: 18, height: 18).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .help("Actualizado a las \(weatherText(report.fetched, "HH:mm", .current))")
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Image(systemName: WeatherCode.symbol(now.code, isDay: now.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 30))
                    .frame(width: 42, height: 42)
                Text(degrees(now.temperature))
                    .font(.system(size: 46, weight: .thin, design: .rounded))
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(WeatherCode.text(now.code)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            HStack(spacing: 6) {
                Text("Sensación \(degrees(now.apparent))")
                if let day = today { Text("↑\(degrees(day.maximum)) ↓\(degrees(day.minimum))") }
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.white.opacity(0.65))
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.top, 2)
            Spacer(minLength: 4)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 7) {
                metric("humidity.fill", "\(now.humidity) %", "Humedad")
                metric("wind", "\(Int(now.wind.rounded())) km/h", "Viento")
                metric("umbrella.fill", "\(today?.rain ?? 0) %", "Lluvia")
                metric("sun.max.fill", "\(Int((today?.uv ?? 0).rounded()))", "Índice UV")
            }
            Spacer(minLength: 4)
            if let message = weather.message {
                Text(message).font(.system(size: 9)).foregroundStyle(.orange).lineLimit(1)
            } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") {
                Button {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                } label: {
                    HStack(spacing: 4) {
                        Text("Abrir Tiempo")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                    .contentShape(Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .background(shape.fill(LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    /// El color acompaña al cielo.
    private var tint: [Color] {
        switch WeatherCode.sky(report.now.code) {
        case .clear:
            return report.now.isDay
                ? [Color(red: 0.13, green: 0.45, blue: 0.85), Color(red: 0.07, green: 0.2, blue: 0.42)]
                : [Color(red: 0.17, green: 0.15, blue: 0.4), Color(red: 0.05, green: 0.05, blue: 0.16)]
        case .cloudy: return [Color(red: 0.28, green: 0.36, blue: 0.47), Color(red: 0.11, green: 0.14, blue: 0.2)]
        case .fog: return [Color(white: 0.36), Color(white: 0.14)]
        case .rain: return [Color(red: 0.15, green: 0.3, blue: 0.47), Color(red: 0.05, green: 0.1, blue: 0.2)]
        case .snow: return [Color(red: 0.4, green: 0.52, blue: 0.65), Color(red: 0.16, green: 0.22, blue: 0.32)]
        case .storm: return [Color(red: 0.3, green: 0.2, blue: 0.45), Color(red: 0.08, green: 0.06, blue: 0.16)]
        }
    }

    private func metric(_ symbol: String, _ value: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10)).frame(width: 13)
                .foregroundStyle(Color.white.opacity(0.7))
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 10.5, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(label).font(.system(size: 8.5)).foregroundStyle(Color.white.opacity(0.55))
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }
}

struct HourlyCard: View {
    let report: WeatherReport
    @State var drawn = false

    var body: some View {
        let hours = report.upcomingHours(from: Date())
        VStack(spacing: 4) {
            HStack {
                Text("Próximas horas").font(.system(size: 11, weight: .semibold))
                Spacer()
                Button { if let url = URL(string: "https://open-meteo.com/") { NSWorkspace.shared.open(url) } } label: {
                    Text("Datos: Open-Meteo.com").font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.35))
                }
                .buttonStyle(PressStyle())
            }
            GeometryReader { geometry in
                curve(hours, in: geometry.size)
            }
            HStack(spacing: 0) {
                ForEach(Array(hours.enumerated()), id: \.offset) { index, hour in
                    VStack(spacing: 2) {
                        Image(systemName: WeatherCode.symbol(hour.code, isDay: hour.isDay))
                            .symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16)
                        Text(index == 0 ? "Ahora" : weatherText(hour.date, "HH'h'", report.timeZone))
                            .font(.system(size: 9, weight: .medium)).foregroundStyle(Color.white.opacity(0.55))
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(WeatherCode.text(hour.code)) · lluvia \(hour.rain) %")
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 9)
        .background(WeatherCardBackground())
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.08)) { drawn = true } }
    }

    private func curve(_ hours: [WeatherHour], in size: CGSize) -> some View {
        let values = hours.map { $0.temperature }
        let low = values.min() ?? 0
        let span = max(4, (values.max() ?? 1) - low)
        let column = size.width / CGFloat(max(1, hours.count))
        let points: [CGPoint] = values.enumerated().map { index, value in
            CGPoint(x: column * (CGFloat(index) + 0.5),
                    y: 15 + (size.height - 19) * CGFloat(1 - (value - low) / span))
        }
        var line = Path()
        if let first = points.first {
            line.move(to: first)
            for (a, b) in zip(points, points.dropFirst()) {
                let middle = (a.x + b.x) / 2
                line.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
            }
        }
        var area = line
        if let first = points.first, let last = points.last {
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
        }
        let warm = Color(red: 1, green: 0.72, blue: 0.3)
        return ZStack {
            area.fill(LinearGradient(colors: [warm.opacity(0.28), warm.opacity(0)], startPoint: .top, endPoint: .bottom))
                .opacity(drawn ? 1 : 0)
            line.trim(from: 0, to: drawn ? 1 : 0)
                .stroke(warm, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                Circle().fill(index == 0 ? Color.white : warm)
                    .frame(width: index == 0 ? 6 : 4, height: index == 0 ? 6 : 4)
                    .position(point)
                Text(degrees(values[index]))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded)).monospacedDigit()
                    .position(x: point.x, y: point.y - 10)
            }
            .opacity(drawn ? 1 : 0)
        }
    }
}

struct DaysCard: View {
    let report: WeatherReport

    var body: some View {
        let days = report.upcomingDays(from: Date())
        let utc = TimeZone(secondsFromGMT: 0) ?? .current
        HStack(spacing: 4) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                VStack(spacing: 3) {
                    Text(index == 0 ? "Hoy" : weatherText(day.date, "EEE", utc).capitalized)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(index == 0 ? 1 : 0.6))
                    Image(systemName: WeatherCode.symbol(day.code, isDay: true))
                        .symbolRenderingMode(.multicolor).font(.system(size: 16)).frame(height: 20)
                    HStack(spacing: 4) {
                        Text(degrees(day.maximum)).fontWeight(.semibold)
                        Text(degrees(day.minimum)).foregroundStyle(Color.white.opacity(0.45))
                    }
                    .font(.system(size: 11, design: .rounded)).monospacedDigit()
                    Text(day.rain >= 20 ? "\(day.rain) %" : " ")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.45, green: 0.75, blue: 1))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(index == 0 ? 0.09 : 0)))
                .help(WeatherCode.text(day.code))
            }
        }
        .padding(5)
        .background(WeatherCardBackground())
    }
}
