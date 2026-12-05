import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Bandeja temporal a la izquierda y destino AirDrop a la derecha.
struct ShelfPane: View {
    @ObservedObject var shelf: ShelfService
    @State var trayTargeted = false
    @State var airTargeted = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 12) {
                tray
                airDrop.frame(width: 148)
            }
            if let message = shelf.message {
                Text(message).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
            }
        }
        .onAppear { shelf.prune() }
    }

    private var tray: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("Bandeja").font(.system(size: 13, weight: .semibold))
                if !shelf.items.isEmpty {
                    Text("\(shelf.items.count)")
                        .font(.system(size: 10, weight: .bold)).monospacedDigit()
                        .padding(.horizontal, 6).frame(height: 16)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                Spacer()
                if !shelf.items.isEmpty {
                    Button("Vaciar") { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { shelf.clear() } }
                        .buttonStyle(PressStyle())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                }
            }
            if shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(Color.white.opacity(trayTargeted ? 0.95 : 0.55))
                        .offset(y: trayTargeted ? 4 : 0)
                    Text("Arrastra archivos aquí").font(.system(size: 13, weight: .medium))
                    Text("Se quedan a mano hasta que los saques")
                        .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 78, maximum: 100), spacing: 8)], spacing: 8) {
                        ForEach(shelf.items) { item in
                            ShelfCell(item: item, shelf: shelf)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Color.white.opacity(trayTargeted ? 0.11 : 0.05)))
        .overlay(shape.strokeBorder(Color.white.opacity(trayTargeted ? 0.6 : 0.12),
                                    style: StrokeStyle(lineWidth: 1, dash: shelf.items.isEmpty || trayTargeted ? [5, 4] : [])))
        .contentShape(shape)
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $trayTargeted) { providers in
            shelf.accept(providers) { urls in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { shelf.add(urls) }
            }
            return true
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: trayTargeted)
    }

    private var airDrop: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.blue.opacity(airTargeted ? 0.4 : 0.16))
                    .frame(width: 76, height: 76)
                    .scaleEffect(airTargeted ? 1.14 : 1)
                    .blur(radius: 10)
                Image(nsImage: ShelfService.airDropIcon)
                    .resizable().interpolation(.high)
                    .frame(width: 56, height: 56)
                    .scaleEffect(airTargeted ? 1.1 : 1)
            }
            VStack(spacing: 3) {
                Text("AirDrop").font(.system(size: 14, weight: .semibold))
                Text(airTargeted ? "Suelta para enviar"
                     : (shelf.items.isEmpty ? "Arrastra para compartir" : "Arrastra, o pulsa para enviar todo"))
                    .font(.system(size: 10, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(height: 26, alignment: .top)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(LinearGradient(colors: [Color.blue.opacity(airTargeted ? 0.3 : 0.13), Color.blue.opacity(0.03)],
                                              startPoint: .top, endPoint: .bottom)))
        .overlay(shape.strokeBorder(Color.blue.opacity(airTargeted ? 0.95 : 0.3), lineWidth: airTargeted ? 1.5 : 1))
        .contentShape(shape)
        .onTapGesture { shelf.airDrop(shelf.items.map { $0.url }) }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $airTargeted) { providers in
            shelf.accept(providers) { shelf.airDrop($0) }
            return true
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.65), value: airTargeted)
        .accessibilityLabel("Compartir por AirDrop")
    }
}

struct ShelfCell: View {
    let item: ShelfService.Item
    @ObservedObject var shelf: ShelfService
    @State var hovering = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                FileThumbnail(url: item.url).frame(width: 50, height: 44)
                Text(item.name)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(2).truncationMode(.middle)
                    .multilineTextAlignment(.center)
                    .frame(height: 26, alignment: .top)
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.13 : 0.05)))
            .overlay(FileDragSource(item: item, shelf: shelf))
            if hovering {
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { shelf.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                        .foregroundStyle(.white, Color(white: 0.3))
                }
                .buttonStyle(PressStyle())
                .padding(3)
                .accessibilityLabel("Quitar de la bandeja")
            }
        }
        .scaleEffect(hovering ? 1.04 : 1)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: hovering)
        .help("\(item.name)\nArrástralo fuera para usarlo; doble clic para abrirlo.")
    }
}

/// Vista previa de Quick Look; mientras llega, el icono del archivo.
struct FileThumbnail: View {
    let url: URL
    @State var preview: NSImage? = nil

    var body: some View {
        Image(nsImage: preview ?? NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .onAppear(perform: load)
    }

    private func load() {
        guard preview == nil else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 100, height: 88),
                                                   scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { result, _ in
            guard let image = result?.nsImage else { return }
            DispatchQueue.main.async { preview = image }
        }
    }
}

/// Origen de arrastre de AppKit: se comporta como arrastrar desde Finder y avisa al terminar.
struct FileDragSource: NSViewRepresentable {
    let item: ShelfService.Item
    let shelf: ShelfService

    func makeNSView(context: Context) -> FileDragNSView { FileDragNSView() }
    func updateNSView(_ view: FileDragNSView, context: Context) {
        view.item = item
        view.shelf = shelf
    }
}

final class FileDragNSView: NSView, NSDraggingSource {
    var item: ShelfService.Item?
    weak var shelf: ShelfService?
    private var start: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        if event.clickCount == 2, let item = item { shelf?.open(item) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let item = item, let origin = start,
              hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) > 3 else { return }
        start = nil
        let dragged = NSDraggingItem(pasteboardWriter: item.url as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        dragged.setDraggingFrame(NSRect(x: bounds.midX - 24, y: bounds.midY - 24, width: 48, height: 48), contents: icon)
        shelf?.isDraggingOut = true
        beginDraggingSession(with: [dragged], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        // Nunca "mover": el original no se toca.
        [.copy, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        shelf?.isDraggingOut = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Abrir", #selector(openItem)), ("Mostrar en Finder", #selector(revealItem)),
                                ("Enviar por AirDrop", #selector(sendItem)), ("Quitar de la bandeja", #selector(removeItem))] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        return menu
    }

    @objc private func openItem() { if let item = item { shelf?.open(item) } }
    @objc private func revealItem() { if let item = item { shelf?.reveal(item) } }
    @objc private func sendItem() { if let item = item { shelf?.airDrop([item.url]) } }
    @objc private func removeItem() { if let item = item { shelf?.remove(item) } }
}
