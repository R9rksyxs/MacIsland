import AppKit
import SwiftUI
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SettingsStore()
    private var model: IslandModel?
    private var windowController: IslandWindowController?
    private var sleepScreen: SleepScreenController?
    private var statusItem: NSStatusItem?
    private var preferencesWindow: NSWindow?
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        installStatusItem()
        let model = IslandModel(store: store)
        self.model = model
        model.openPreferences = { [weak self] in self?.showPreferences() }
        model.openWeatherSettings = { [weak self] in self?.showWeatherPreferences() }
        windowController = IslandWindowController(model: model, store: store)
        sleepScreen = SleepScreenController(model: model, store: store)
        sleepScreen?.start()
        model.start()
        for url in pendingURLs { handle(url) }
        pendingURLs = []
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.stop()
        sleepScreen?.stop()
        windowController?.stop()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if model == nil { pendingURLs += urls } else { for url in urls { handle(url) } }
    }

    /// Abrir la app de nuevo muestra Preferencias (útil si el icono de la barra queda oculto).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPreferences()
        return false
    }

    private func handle(_ url: URL) {
        guard let command = URLCommand.parse(url) else { return }
        if command == .open { showPreferences() } else { model?.perform(command) }
    }

    // MARK: - Menús

    private func installMainMenu() {
        // Necesario para ⌘C, ⌘V y ⌘W dentro de la ventana de preferencias.
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Salir de MacIsland", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edición")
        edit.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Cerrar ventana", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "MacIsland")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, _ key: String = "", tag: Int = 0) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.tag = tag
            menu.addItem(item)
        }
        add(store.prefs.enabled ? "Desactivar MacIsland" : "Activar MacIsland", #selector(toggleEnabled))
        menu.addItem(.separator())
        if store.prefs.timerEnabled {
            for minutes in [5, 15, 25] { add("Temporizador de \(minutes) min", #selector(startTimer(_:)), tag: minutes) }
            menu.addItem(.separator())
        }
        add("Preferencias…", #selector(openPreferencesAction), ",")
        add("Salir", #selector(quit), "q")
    }

    @objc private func toggleEnabled() { store.prefs.enabled.toggle() }
    @objc private func startTimer(_ sender: NSMenuItem) { model?.timers.start(Double(sender.tag * 60)) }
    @objc private func openPreferencesAction() { showPreferences() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Preferencias

    private let preferencesSelection = PreferencesSelection()

    func showWeatherPreferences() {
        preferencesSelection.tab = .weather
        showPreferences()
    }

    func showPreferences() {
        guard let model = model else { return }
        if preferencesWindow == nil {
            let view = PreferencesView(store: store, model: model, selection: preferencesSelection)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Preferencias de MacIsland"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            preferencesWindow = window
        }
        NSApp.activate()
        preferencesWindow?.makeKeyAndOrderFront(nil)
    }
}
