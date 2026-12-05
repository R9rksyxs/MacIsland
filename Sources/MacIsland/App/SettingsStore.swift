import Foundation
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

@MainActor
final class SettingsStore: ObservableObject {
    private static let key = "preferences.v1"

    @Published var prefs: Preferences {
        didSet {
            guard prefs != oldValue, let data = prefs.encoded() else { return }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            prefs = Preferences.decode(data)
        } else {
            prefs = Preferences()
        }
    }

    func reset() { prefs = Preferences() }
}
