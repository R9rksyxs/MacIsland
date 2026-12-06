import SwiftUI
import AppKit
#if canImport(MacIslandCore)
import MacIslandCore
#endif

/// Playlists a la izquierda y canciones de la elegida a la derecha.
struct LibraryPane: View {
    @ObservedObject var library: MusicLibraryService
    let accent: Color
    let didPlay: () -> Void

    var body: some View {
        Group {
            if !library.musicRunning {
                notRunning
            } else if library.playlists.isEmpty {
                VStack(spacing: 8) {
                    if library.loadingPlaylists {
                        ProgressView().controlSize(.small)
                        Text("Cargando tus playlists…").foregroundStyle(Color.white.opacity(0.55))
                    } else {
                        Image(systemName: "music.note.list").font(.system(size: 30)).foregroundStyle(.secondary)
                        Text(library.message ?? "No hay playlists.").foregroundStyle(.orange).multilineTextAlignment(.center)
                        Button("Reintentar") { library.refresh() }.buttonStyle(IslandButtonStyle())
                    }
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    playlistColumn.frame(width: 188)
                    Rectangle().fill(Color.white.opacity(0.08)).frame(width: 0.5)
                    trackColumn
                }
            }
        }
        .onAppear { library.setVisible(true) }
        .onDisappear { library.setVisible(false) }
    }

    private var notRunning: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list").font(.system(size: 34)).foregroundStyle(.secondary)
            Text("Abre Música para ver tus playlists").font(.system(size: 14, weight: .semibold))
            Button("Abrir Música") { library.openMusic() }.buttonStyle(IslandButtonStyle(prominent: true))
                .font(.system(size: 12, weight: .medium))
            Text("Spotify no permite consultar tus playlists desde otras apps.")
                .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var playlistColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Playlists").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { library.refresh() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .bold))
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help("Actualizar")
            }
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(library.playlists) { playlist in
                        LibraryRow(selected: library.selected?.id == playlist.id, accent: accent) {
                            library.select(playlist)
                        } label: {
                            HStack(spacing: 6) {
                                Text(playlist.name).lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(playlist.count)").foregroundStyle(Color.white.opacity(0.4)).monospacedDigit()
                            }
                            .font(.system(size: 12, weight: .medium))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var trackColumn: some View {
        if let playlist = library.selected {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(playlist.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    pill("play.fill", "Reproducir", prominent: true) {
                        library.play(playlist, shuffle: false, done: didPlay)
                    }
                    pill("shuffle", "Aleatorio", prominent: false) {
                        library.play(playlist, shuffle: true, done: didPlay)
                    }
                }
                if library.loadingTracks {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 1) {
                            ForEach(library.tracks) { track in
                                LibraryRow(selected: false, accent: accent) {
                                    library.play(trackAt: track.id, in: playlist, done: didPlay)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("\(track.id)").frame(width: 22, alignment: .trailing)
                                            .foregroundStyle(Color.white.opacity(0.35)).monospacedDigit()
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(track.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                            if !track.artist.isEmpty {
                                                Text(track.artist).font(.system(size: 10))
                                                    .foregroundStyle(Color.white.opacity(0.5)).lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .font(.system(size: 11))
                                }
                            }
                            if playlist.count > MusicLibrary.maxTracks {
                                Text("Se muestran las primeras \(MusicLibrary.maxTracks) canciones.")
                                    .font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.35)).padding(.top, 4)
                            }
                        }
                    }
                }
                if let message = library.message {
                    Text(message).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2)
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "hand.point.left.fill").font(.system(size: 22)).foregroundStyle(.secondary)
                Text("Elige una playlist").foregroundStyle(Color.white.opacity(0.55))
                if let message = library.message {
                    Text(message).font(.system(size: 10)).foregroundStyle(.orange)
                }
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func pill(_ symbol: String, _ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                Text(title)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 9).frame(height: 22)
            .foregroundStyle(prominent ? Color.black : Color.white)
            .background(Capsule().fill(prominent ? accent : Color.white.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// Fila de lista con resaltado al pasar el cursor.
struct LibraryRow<Label: View>: View {
    let selected: Bool
    let accent: Color
    let action: () -> Void
    @ViewBuilder var label: Label
    @State var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? accent.opacity(0.22) : Color.white.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
    }
}
