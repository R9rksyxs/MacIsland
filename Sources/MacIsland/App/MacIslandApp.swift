import AppKit

@main
enum MacIslandMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)      // sin icono en el Dock
        withExtendedLifetime(delegate) { app.run() }
    }
}
