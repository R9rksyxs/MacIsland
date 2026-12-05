import Foundation
import Combine
import CoreGraphics

/// ⚠️ API PRIVADA. En Apple Silicon no existe una API pública para leer o fijar el brillo
/// de la pantalla integrada. Se carga `DisplayServices` en tiempo de ejecución, solo si el
/// usuario activa la opción. Puede dejar de funcionar con cualquier actualización de macOS
/// y descarta la distribución en la Mac App Store.
@MainActor
final class BrightnessService: ObservableObject {
    @Published private(set) var level: Double = 0
    @Published private(set) var available = false
    var onChange: () -> Void = {}

    private typealias GetFunction = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFunction = @convention(c) (UInt32, Float) -> Int32

    private var handle: UnsafeMutableRawPointer?
    private var getter: GetFunction?
    private var setter: SetFunction?
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        if handle == nil {
            handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        }
        guard let handle = handle,
              let g = dlsym(handle, "DisplayServicesGetBrightness"),
              let s = dlsym(handle, "DisplayServicesSetBrightness") else {
            available = false
            return
        }
        getter = unsafeBitCast(g, to: GetFunction.self)
        setter = unsafeBitCast(s, to: SetFunction.self)
        guard let initial = read() else { available = false; return }
        level = initial
        available = true
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        available = false
    }

    private var builtInDisplay: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    private func read() -> Double? {
        guard let getter = getter, let display = builtInDisplay else { return nil }
        var value: Float = 0
        return getter(display, &value) == 0 ? Double(value) : nil
    }

    private func poll() {
        // Los cambios lentos del sensor de luz ambiental quedan por debajo del umbral.
        guard let value = read(), abs(value - level) > 0.02 else { return }
        level = value
        onChange()
    }

    func setLevel(_ value: Double) {
        guard available, let setter = setter, let display = builtInDisplay else { return }
        let v = Float(min(1, max(0, value)))
        if setter(display, v) == 0 { level = Double(v) }
    }
}
