import AppKit
import Combine
#if canImport(MacIslandCore)
import MacIslandCore
#endif

struct DownloadItem: Identifiable, Equatable {
    enum Status: Equatable { case downloading, paused, finished, failed(String) }

    let id: UUID
    var name: String
    var received: Int64 = 0
    var total: Int64 = 0
    var fraction: Double?
    var meter = TransferMeter()
    var status = Status.downloading
    var location: URL?
    var isOwn: Bool

    var isActive: Bool { status == .downloading || status == .paused }

    var progress: Double? {
        if status == .finished { return 1 }
        if total > 0 { return min(1, Double(received) / Double(total)) }
        return fraction
    }

    var detail: String {
        switch status {
        case .finished: return "Completada"
        case .paused: return "En pausa"
        case .failed(let reason): return "Error: \(reason)"
        case .downloading:
            var parts: [String] = []
            if let p = progress { parts.append("\(Int(p * 100)) %") }
            if received > 0 { parts.append(total > 0 ? "\(Format.bytes(received)) de \(Format.bytes(total))" : Format.bytes(received)) }
            if meter.bytesPerSecond > 1 { parts.append("\(Format.bytes(Int64(meter.bytesPerSecond)))/s") }
            if let eta = meter.eta(received: received, total: total) { parts.append("quedan \(Format.time(eta, roundUp: true))") }
            return parts.isEmpty ? "Descargando…" : parts.joined(separator: " · ")
        }
    }
}

/// Dos fuentes: descargas iniciadas aquí (URLSession) y progresos que otras apps publican
/// con `NSProgress` sobre la carpeta Descargas. No existe una supervisión universal.
@MainActor
final class DownloadService: NSObject, ObservableObject {
    @Published private(set) var items: [DownloadItem] = []
    @Published private(set) var lastError: String?
    var onChange: () -> Void = {}
    var onFinish: (String) -> Void = { _ in }

    private var session: URLSession?
    private var tasks: [UUID: URLSessionDownloadTask] = [:]
    private var resumeData: [UUID: Data] = [:]
    private var subscriber: Any?
    private var external: [UUID: (progress: Progress, observation: NSKeyValueObservation)] = [:]
    private var lastPublish: [UUID: Date] = [:]

    var hasActive: Bool { items.contains { $0.status == .downloading } }

    var overallProgress: Double? {
        let values = items.filter { $0.status == .downloading }.compactMap { $0.progress }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private var folder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    private func activeSession() -> URLSession {
        if let s = session { return s }
        let s = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        session = s
        return s
    }

    // MARK: - Descargas propias

    func startFromPasteboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else {
            lastError = "No hay ningún enlace copiado."
            return
        }
        start(text)
    }

    func start(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https", url.host != nil else {
            lastError = "Solo se admiten enlaces https válidos."
            return
        }
        lastError = nil
        let id = UUID()
        let name = FileNames.sanitize(url.lastPathComponent)
        run(activeSession().downloadTask(with: url), id: id)
        items.insert(DownloadItem(id: id, name: name, isOwn: true), at: 0)
        onChange()
    }

    private func run(_ task: URLSessionDownloadTask, id: UUID) {
        task.taskDescription = id.uuidString
        tasks[id] = task
        task.resume()
    }

    func pause(_ id: UUID) {
        guard let task = tasks[id] else { return }
        tasks[id] = nil
        update(id) { $0.status = .paused }
        task.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in self?.resumeData[id] = data }
        })
        onChange()
    }

    func resume(_ id: UUID) {
        guard let data = resumeData.removeValue(forKey: id) else {
            update(id) { $0.status = .failed("el servidor no permite reanudar") }
            onChange()
            return
        }
        run(activeSession().downloadTask(withResumeData: data), id: id)
        update(id) { $0.status = .downloading; $0.meter = TransferMeter() }
        onChange()
    }

    func remove(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        resumeData[id] = nil
        items.removeAll { $0.id == id }
        onChange()
    }

    func reveal(_ id: UUID) {
        guard let url = items.first(where: { $0.id == id })?.location else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func update(_ id: UUID, _ change: (inout DownloadItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
    }

    private func progressed(_ id: UUID, received: Int64, total: Int64) {
        let now = Date()
        // Como mucho cuatro actualizaciones de interfaz por segundo.
        if let last = lastPublish[id], now.timeIntervalSince(last) < 0.25, received != total { return }
        lastPublish[id] = now
        update(id) {
            $0.received = received
            $0.total = max(0, total)
            $0.meter.sample(bytes: received, at: now)
        }
        onChange()
    }

    private func completed(_ id: UUID, temporary: URL, response: URLResponse?) {
        tasks[id] = nil
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            update(id) { $0.status = .failed("HTTP \(http.statusCode)") }
            onChange()
            return
        }
        let suggested = FileNames.sanitize(response?.suggestedFilename ?? items.first { $0.id == id }?.name ?? "descarga")
        let directory = folder
        let name = FileNames.unique(suggested) {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
        let destination = directory.appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
            update(id) { $0.name = name; $0.location = destination; $0.status = .finished }
            onFinish(name)
        } catch {
            update(id) { $0.status = .failed(error.localizedDescription) }
        }
        onChange()
    }

    private func failed(_ id: UUID, message: String) {
        tasks[id] = nil
        update(id) { $0.status = .failed(message) }
        onChange()
    }

    // MARK: - Progresos publicados por otras apps

    func configure(watchPublished: Bool) {
        if watchPublished, subscriber == nil {
            subscriber = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
                let id = UUID()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.attach(progress, id: id) }
                }
                return {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { self?.detach(id) }
                    }
                }
            }
        } else if !watchPublished, let s = subscriber {
            Progress.removeSubscriber(s)
            subscriber = nil
            Array(external.keys).forEach { detach($0) }
        }
    }

    private func attach(_ progress: Progress, id: UUID) {
        let name = progress.fileURL?.lastPathComponent ?? "Descarga"
        let observation = progress.observe(\.fractionCompleted) { [weak self] _, _ in
            Task { @MainActor in self?.refreshExternal(id) }
        }
        external[id] = (progress, observation)
        items.insert(DownloadItem(id: id, name: name, isOwn: false), at: 0)
        refreshExternal(id)
    }

    private func refreshExternal(_ id: UUID) {
        guard let progress = external[id]?.progress else { return }
        let now = Date()
        if let last = lastPublish[id], now.timeIntervalSince(last) < 0.25, progress.fractionCompleted < 1 { return }
        lastPublish[id] = now
        let isBytes = progress.kind == .file
        update(id) {
            $0.fraction = progress.isIndeterminate ? nil : progress.fractionCompleted
            if isBytes && progress.totalUnitCount > 0 {
                $0.received = progress.completedUnitCount
                $0.total = progress.totalUnitCount
                $0.meter.sample(bytes: progress.completedUnitCount, at: now)
            }
        }
        onChange()
    }

    private func detach(_ id: UUID) {
        guard let entry = external.removeValue(forKey: id) else { return }
        entry.observation.invalidate()
        let done = entry.progress.fractionCompleted >= 0.999
        update(id) {
            $0.status = done ? .finished : .failed("interrumpida")
            $0.location = entry.progress.fileURL
        }
        onChange()
    }

    func stop() {
        configure(watchPublished: false)
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        // La sesión retiene a su delegado: hay que invalidarla para no fugar memoria.
        session?.invalidateAndCancel()
        session = nil
    }
}

extension DownloadService: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        MainActor.assumeIsolated { progressed(id, received: totalBytesWritten, total: totalBytesExpectedToWrite) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        // El archivo temporal desaparece al volver: se mueve de forma síncrona.
        let response = downloadTask.response
        MainActor.assumeIsolated { completed(id, temporary: location, response: response) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, (error as NSError).code != NSURLErrorCancelled,
              let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        let message = error.localizedDescription
        MainActor.assumeIsolated { failed(id, message: message) }
    }
}
