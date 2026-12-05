import AppKit
import Combine
import UniformTypeIdentifiers

/// Bandeja temporal. Guarda referencias a los archivos: no mueve ni duplica los originales.
/// Solo las imágenes arrastradas desde una web (sin archivo propio) se copian en una carpeta de la app.
@MainActor
final class ShelfService: ObservableObject {
    struct Item: Identifiable, Equatable {
        let url: URL
        var id: String { url.path }
        var name: String { url.lastPathComponent }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var message: String?
    /// Verdadero mientras se está sacando un archivo de la bandeja.
    var isDraggingOut = false

    private static let key = "shelfBookmarks"
    static let limit = 30
    private var airDropService: NSSharingService?

    nonisolated static var storage: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MacIsland/Bandeja", isDirectory: true)
    }

    static let airDropIcon: NSImage = {
        // El icono oficial lo aporta el propio sistema.
        let path = "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"
        if FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        return NSSharingService(named: .sendViaAirDrop)?.image ?? NSImage()
    }()

    init() { load() }

    func add(_ urls: [URL]) {
        var list = items
        for url in urls.reversed() where url.isFileURL && FileManager.default.fileExists(atPath: url.path) {
            let item = Item(url: url.standardizedFileURL)
            list.removeAll { $0.id == item.id }
            list.insert(item, at: 0)
        }
        if list.count > Self.limit {
            list.removeLast(list.count - Self.limit)
            message = "La bandeja admite \(Self.limit) elementos."
        } else {
            message = nil
        }
        items = list
        save()
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        discardCopy(item.url)
        message = nil
        save()
    }

    func clear() {
        items.forEach { discardCopy($0.url) }
        items = []
        message = nil
        save()
    }

    /// Quita lo que se haya borrado o movido fuera del alcance.
    func prune() {
        let alive = items.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if alive.count != items.count {
            items = alive
            save()
        }
    }

    func open(_ item: Item) { NSWorkspace.shared.open(item.url) }
    func reveal(_ item: Item) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }

    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else {
            message = "AirDrop no está disponible. Comprueba que Wi‑Fi y Bluetooth estén activados."
            return
        }
        message = nil
        airDropService = service
        NSApp.activate()
        service.perform(withItems: urls)
    }

    /// Recoge los archivos (o imágenes) de un arrastre.
    func accept(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let found = DroppedURLs()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url = url { found.append((url as NSURL).filePathURL ?? url) }
                    group.leave()
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                group.enter()
                let name = provider.suggestedName
                _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { temporary, _ in
                    // El archivo temporal desaparece al volver: se copia ahora.
                    if let temporary = temporary, let copy = Self.keep(temporary, suggestedName: name) {
                        found.append(copy)
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                let urls = found.urls
                if urls.isEmpty { self?.message = "Ese elemento no se puede guardar como archivo." }
                completion(urls)
            }
        }
    }

    private nonisolated static func keep(_ temporary: URL, suggestedName: String?) -> URL? {
        let folder = storage.appendingPathComponent(UUID().uuidString, isDirectory: true)
        var name = (suggestedName ?? "Imagen").replacingOccurrences(of: "/", with: "-")
        if name.hasPrefix(".") { name = "Imagen" }
        var target = folder.appendingPathComponent(String(name.prefix(80)))
        if target.pathExtension.isEmpty { target.appendPathExtension(temporary.pathExtension) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: temporary, to: target)
            return target
        } catch {
            return nil
        }
    }

    /// Solo se borran las copias creadas por la propia bandeja.
    private func discardCopy(_ url: URL) {
        let root = Self.storage.standardizedFileURL.path + "/"
        let folder = url.deletingLastPathComponent().standardizedFileURL
        if folder.path.hasPrefix(root) { try? FileManager.default.removeItem(at: folder) }
    }

    private func save() {
        let bookmarks = items.compactMap { try? $0.url.bookmarkData() }
        UserDefaults.standard.set(bookmarks, forKey: Self.key)
    }

    private func load() {
        let bookmarks = UserDefaults.standard.array(forKey: Self.key) as? [Data] ?? []
        items = bookmarks.compactMap { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            return Item(url: url.standardizedFileURL)
        }
    }
}

private final class DroppedURLs: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []
    var urls: [URL] { lock.lock(); defer { lock.unlock() }; return storage }
    func append(_ url: URL) { lock.lock(); storage.append(url); lock.unlock() }
}
