import AppKit
import Combine
import CoreLocation
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// El tiempo para una ciudad elegida o para la ubicación actual. No hace ninguna petición
/// hasta que el usuario elige una de las dos cosas.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var report: WeatherReport?
    @Published private(set) var place: WeatherPlace?
    @Published private(set) var results: [WeatherPlace] = []
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var followsLocation = false

    private static let placeKey = "weatherPlace"
    private static let reportKey = "weatherReport"
    private static let followKey = "weatherFollowsLocation"

    private var enabled = false
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var generation = 0
    private var lastAttempt = Date.distantPast
    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        return manager
    }()

    var isConfigured: Bool { followsLocation || place != nil }

    override init() {
        super.init()
        let defaults = UserDefaults.standard
        followsLocation = defaults.bool(forKey: Self.followKey)
        place = defaults.data(forKey: Self.placeKey).flatMap { try? JSONDecoder().decode(WeatherPlace.self, from: $0) }
        report = defaults.data(forKey: Self.reportKey).flatMap { try? JSONDecoder().decode(WeatherReport.self, from: $0) }
    }

    func configure(enabled: Bool) {
        guard enabled != self.enabled else { return }
        self.enabled = enabled
        if enabled { start() } else { stop() }
    }

    private func start() {
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer.tolerance = 5 * 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshIfStale() }
        }
        refreshIfStale()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let observer = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        wakeObserver = nil
        generation += 1
        loading = false
        enabled = false
    }

    func refreshIfStale() {
        guard enabled, isConfigured, Date().timeIntervalSince(lastAttempt) > 60 else { return }
        if let report = report, report.place == place, Date().timeIntervalSince(report.fetched) < 15 * 60 { return }
        refresh()
    }

    func refresh() {
        guard enabled, isConfigured else { return }
        lastAttempt = Date()
        if followsLocation { locate() } else if let place = place { fetch(place) }
    }

    // MARK: - Lugar

    func select(_ newPlace: WeatherPlace) {
        setFollowing(false)
        results = []
        store(newPlace)
        lastAttempt = Date()
        fetch(newPlace)
    }

    func useCurrentLocation() {
        setFollowing(true)
        message = nil
        if manager.authorizationStatus == .notDetermined {
            NSApp.activate()
            manager.requestWhenInUseAuthorization()
        } else {
            locate()
        }
    }

    func search(_ text: String) {
        guard let url = OpenMeteo.searchURL(text) else { return }
        message = nil
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            Task { @MainActor in
                guard let self = self else { return }
                guard let data = data else {
                    self.message = "No se pudo buscar. Comprueba la conexión."
                    return
                }
                self.results = OpenMeteo.places(data)
                if self.results.isEmpty { self.message = "No se ha encontrado esa ciudad." }
            }
        }.resume()
    }

    private func setFollowing(_ value: Bool) {
        followsLocation = value
        UserDefaults.standard.set(value, forKey: Self.followKey)
    }

    private func store(_ newPlace: WeatherPlace) {
        place = newPlace
        UserDefaults.standard.set(try? JSONEncoder().encode(newPlace), forKey: Self.placeKey)
    }

    private func locate() {
        switch manager.authorizationStatus {
        case .notDetermined:
            return                      // se continúa cuando el usuario responda
        case .denied, .restricted:
            loading = false
            message = "Permite la ubicación en Ajustes del Sistema → Privacidad y seguridad, o elige una ciudad."
        default:
            loading = report == nil
            manager.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.followsLocation { self.locate() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let latitude = location.coordinate.latitude, longitude = location.coordinate.longitude
        Task { @MainActor in self.located(latitude: latitude, longitude: longitude) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.loading = false
            self.message = "No se pudo obtener tu ubicación. Puedes elegir una ciudad."
        }
    }

    private func located(latitude: Double, longitude: Double) {
        guard enabled, followsLocation else { return }
        // Precisión de un kilómetro: suficiente para el tiempo.
        let rounded = CLLocation(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
        CLGeocoder().reverseGeocodeLocation(rounded) { [weak self] marks, _ in
            let name = marks?.first?.locality ?? "Mi ubicación"
            let detail = marks?.first?.country ?? ""
            Task { @MainActor in
                guard let self = self, self.followsLocation else { return }
                let found = WeatherPlace(name: name, detail: detail, latitude: rounded.coordinate.latitude,
                                         longitude: rounded.coordinate.longitude)
                self.store(found)
                self.fetch(found)
            }
        }
    }

    // MARK: - Datos

    private func fetch(_ target: WeatherPlace) {
        guard let url = OpenMeteo.forecastURL(for: target) else { return }
        generation += 1
        let token = generation
        loading = true
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            Task { @MainActor in
                guard let self = self, token == self.generation else { return }
                self.loading = false
                guard let data = data, let fresh = OpenMeteo.report(data, place: target, fetched: Date()) else {
                    self.message = "Sin respuesta del servicio del tiempo."
                    return
                }
                self.message = nil
                self.report = fresh
                UserDefaults.standard.set(try? JSONEncoder().encode(fresh), forKey: Self.reportKey)
            }
        }.resume()
    }
}
