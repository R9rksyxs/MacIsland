import SwiftUI
#if canImport(MacIslandCore)
import MacIslandCore
#endif

enum PreferencesTab: Hashable { case general, appearance, features, weather, behavior }

@MainActor
final class PreferencesSelection: ObservableObject {
    @Published var tab = PreferencesTab.general
}

private struct WeatherPreferences: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var weather: WeatherService
    @State var query = ""

    var body: some View {
        Form {
            Section("El tiempo") {
                Toggle("Mostrar el tiempo", isOn: $store.prefs.weatherEnabled)
                if let place = weather.place {
                    LabeledContent("Lugar actual", value: [place.name, place.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                Button("Usar mi ubicación") { weather.useCurrentLocation() }
                    .disabled(!store.prefs.weatherEnabled)
            }
            Section("Elegir ciudad") {
                HStack {
                    TextField("Nombre de la ciudad", text: $query).onSubmit { weather.search(query) }
                    Button("Buscar") { weather.search(query) }
                        .disabled(query.trimmingCharacters(in: .whitespaces).count < 2)
                }
                .disabled(!store.prefs.weatherEnabled)
                ForEach(weather.results, id: \.id) { place in
                    Button {
                        weather.select(place)
                        query = ""
                    } label: {
                        HStack {
                            Text(place.name)
                            Spacer()
                            Text(place.detail).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let message = weather.message { Text(message).font(.caption).foregroundStyle(.orange) }
                Text("Datos de Open-Meteo.com (CC BY 4.0), gratuito para uso no comercial. Se envían el nombre buscado o tus coordenadas redondeadas a un kilómetro aproximadamente.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}

struct PreferencesView: View {
    @ObservedObject var store: SettingsStore
    let model: IslandModel
    @ObservedObject var selection: PreferencesSelection

    var body: some View {
        TabView(selection: $selection.tab) {
            GeneralPane(store: store).tabItem { Label("General", systemImage: "gearshape") }
                .tag(PreferencesTab.general)
            AppearancePane(store: store).tabItem { Label("Apariencia", systemImage: "paintbrush") }
                .tag(PreferencesTab.appearance)
            FeaturesPane(store: store, model: model)
                .tabItem { Label("Funcionalidades", systemImage: "square.grid.2x2") }
                .tag(PreferencesTab.features)
            WeatherPreferences(store: store, weather: model.weather)
                .tabItem { Label("El tiempo", systemImage: "cloud.sun") }
                .tag(PreferencesTab.weather)
            BehaviorPane(store: store).tabItem { Label("Comportamiento", systemImage: "cursorarrow.motionlines") }
                .tag(PreferencesTab.behavior)
        }
        .frame(width: 560, height: 560)
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range).frame(width: 220)
                Text(format(value)).monospacedDigit().frame(width: 58, alignment: .trailing)
            }
        }
    }
}

private struct GeneralPane: View {
    @ObservedObject var store: SettingsStore
    @State var launchAtLogin = LoginItem.isEnabled
    @State var loginError: String?

    var body: some View {
        Form {
            Toggle("Activar MacIsland", isOn: $store.prefs.enabled)
            Toggle("Iniciar al encender el Mac", isOn: Binding(
                get: { launchAtLogin },
                set: { wanted in
                    do {
                        try LoginItem.set(wanted)
                        loginError = LoginItem.needsApproval
                            ? "Aprueba MacIsland en Ajustes del Sistema → General → Ítems de inicio." : nil
                    } catch {
                        loginError = "No se pudo cambiar: \(error.localizedDescription)"
                    }
                    launchAtLogin = LoginItem.isEnabled
                }))
            if let loginError = loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
            Toggle("Mostrar la cápsula cuando no hay actividad", isOn: $store.prefs.showIdleCapsule)
            Toggle("Mostrar la hora en estado compacto", isOn: $store.prefs.showClock)
            Toggle("Mostrar sobre apps a pantalla completa", isOn: $store.prefs.showInFullScreen)
            Picker("Al hacer clic en la cápsula", selection: $store.prefs.clickBehavior) {
                Text("Expandir").tag(ClickBehavior.expand)
                Text("Abrir la vista ampliada").tag(ClickBehavior.openLarge)
                Text("Reproducir o pausar").tag(ClickBehavior.playPause)
            }
            Button("Restablecer todos los ajustes") { store.reset() }
        }
        .formStyle(.grouped)
    }
}

private struct AppearancePane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Tamaño") {
                SliderRow(title: "Ancho lateral en compacto", value: $store.prefs.sideWidth, range: 28...90) { "\(Int($0)) pt" }
                SliderRow(title: "Ajuste del ancho del notch", value: $store.prefs.notchWidthAdjustment, range: -12...12) {
                    String(format: "%+.0f pt", $0)
                }
                SliderRow(title: "Ancho expandido", value: $store.prefs.expandedWidth, range: 360...520) { "\(Int($0)) pt" }
                SliderRow(title: "Ancho ampliado", value: $store.prefs.largeWidth, range: 520...700) { "\(Int($0)) pt" }
            }
            Section("Estilo") {
                SliderRow(title: "Radio de esquinas", value: $store.prefs.cornerRadius, range: 14...40) { "\(Int($0)) pt" }
                SliderRow(title: "Velocidad de animación", value: $store.prefs.animationSpeed, range: 0.5...2) {
                    String(format: "%.1f×", $0)
                }
                Toggle("Sombra al expandirse", isOn: $store.prefs.showShadow)
            }
        }
        .formStyle(.grouped)
    }
}

private struct FeaturesPane: View {
    @ObservedObject var store: SettingsStore
    let model: IslandModel

    var body: some View {
        Form {
            Section("Música y vídeo") {
                Toggle("Música, Spotify y QuickTime", isOn: $store.prefs.mediaEnabled)
                Toggle("Cualquier otra app (experimental)", isOn: $store.prefs.externalNowPlaying)
                    .disabled(!store.prefs.mediaEnabled)
                note(MediaService.externalTool == nil
                     ? "Requiere la herramienta externa media-control (brew install media-control), que accede a MediaRemote, un framework privado de Apple."
                     : "media-control detectado. Accede a MediaRemote, un framework privado de Apple: puede dejar de funcionar.")
            }
            Section("Notificaciones") {
                Toggle("Notificaciones", isOn: $store.prefs.notificationsEnabled)
                Toggle("Avisar de eventos del Calendario", isOn: $store.prefs.calendarAlerts)
                    .disabled(!store.prefs.notificationsEnabled)
                note("macOS no permite leer las notificaciones de otras apps. Se muestran las de MacIsland, el Calendario y las enviadas con macisland://notify.")
                Button("Enviar notificación de prueba") {
                    model.post(IslandNotification(appName: "MacIsland", title: "Prueba", message: "La isla funciona."))
                }
            }
            Section("Pantalla de reposo") {
                Toggle("Mostrar la canción sobre el salvapantallas", isOn: $store.prefs.sleepScreenEnabled)
                Toggle("Mostrar la letra", isOn: $store.prefs.sleepLyrics)
                    .disabled(!store.prefs.sleepScreenEnabled)
                Toggle("Pantalla propia tras un rato sin tocar el Mac", isOn: $store.prefs.sleepIdleScene)
                    .disabled(!store.prefs.sleepScreenEnabled)
                SliderRow(title: "Tiempo sin tocar el Mac", value: $store.prefs.sleepIdleDelay, range: 15...600) { "\(Int($0)) s" }
                    .disabled(!store.prefs.sleepScreenEnabled || !store.prefs.sleepIdleScene)
                note("Aparece mientras suena Música o Spotify, sobre el salvapantallas o, pasado ese tiempo, en una pantalla propia. Ponlo por debajo del tiempo que tengas para apagar la pantalla o bloquear el Mac. macOS no permite dibujar sobre la pantalla de bloqueo, la de la contraseña: cualquier tecla o toque cierra todo esto. La letra se descarga de lrclib.net, al que se envían el título, el artista, el álbum y la duración mientras se muestra.")
            }
            Section("Reloj") {
                Toggle("Temporizador", isOn: $store.prefs.timerEnabled)
                Toggle("Cronómetro", isOn: $store.prefs.stopwatchEnabled)
            }
            Section("Pomodoro") {
                Toggle("Pestaña Pomodoro", isOn: $store.prefs.pomodoroEnabled)
                Stepper("Enfoque: \(store.prefs.pomodoroFocus) min", value: $store.prefs.pomodoroFocus,
                        in: PomodoroConfig.focusRange)
                Stepper("Descanso: \(store.prefs.pomodoroBreak) min", value: $store.prefs.pomodoroBreak,
                        in: PomodoroConfig.shortBreakRange)
                Stepper("Descanso largo: \(store.prefs.pomodoroLongBreak) min", value: $store.prefs.pomodoroLongBreak,
                        in: PomodoroConfig.longBreakRange)
                Stepper("Rondas hasta el descanso largo: \(store.prefs.pomodoroRounds)", value: $store.prefs.pomodoroRounds,
                        in: PomodoroConfig.roundsRange)
                Toggle("Empezar el descanso automáticamente", isOn: $store.prefs.pomodoroAutoBreaks)
                Toggle("Empezar el siguiente enfoque automáticamente", isOn: $store.prefs.pomodoroAutoFocus)
                Toggle("Sonido al cambiar de fase", isOn: $store.prefs.pomodoroSound)
                note("Por defecto 25 minutos de enfoque y 5 de descanso. También puedes cambiarlo desde la propia pestaña Pomodoro de la isla. Los cambios se aplican a la siguiente fase; la que está en curso no se altera.")
            }
            Section("Sistema") {
                Toggle("Batería", isOn: $store.prefs.batteryEnabled)
                Toggle("Volumen", isOn: $store.prefs.volumeEnabled)
                Toggle("Brillo (usa una API privada)", isOn: $store.prefs.brightnessEnabled)
                note("No hay API pública de brillo en Apple Silicon. El indicador del sistema seguirá apareciendo.")
            }
            Section("Portapapeles") {
                Toggle("Indicador al copiar", isOn: $store.prefs.clipboardEnabled)
                note("Solo se detecta que has copiado algo; el contenido no se lee.")
            }
            Section("Gestos") {
                Toggle("Cambiar de pestaña deslizando en el trackpad", isOn: $store.prefs.swipeEnabled)
                note("Si al deslizar con tres dedos macOS cambia de escritorio: Ajustes del Sistema → Trackpad → Más gestos → «Deslizar entre aplicaciones a pantalla completa» → cuatro dedos. Con dos dedos también funciona.")
                Toggle("Captura avanzada de tres dedos", isOn: $store.prefs.swipeAdvanced)
                    .disabled(!store.prefs.swipeEnabled)
                    .onChange(of: store.prefs.swipeAdvanced) { _, on in
                        if on { _ = CGRequestListenEventAccess() }
                    }
                note("Actívala solo si tres dedos no responden. Necesita Monitorización de entrada y volver a abrir la app. Solo se leen los gestos del trackpad.")
            }
        }
        .formStyle(.grouped)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct BehaviorPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Interacción") {
                Picker("Al pasar el cursor", selection: $store.prefs.hoverBehavior) {
                    Text("No hacer nada").tag(HoverBehavior.none)
                    Text("Resaltar").tag(HoverBehavior.highlight)
                    Text("Expandir").tag(HoverBehavior.expand)
                }
                SliderRow(title: "Retardo al pasar", value: $store.prefs.hoverDelay, range: 0...1.5) { String(format: "%.2f s", $0) }
                SliderRow(title: "Tiempo antes de contraerse", value: $store.prefs.collapseDelay, range: 0.2...8) {
                    String(format: "%.1f s", $0)
                }
            }
            Section("Duración") {
                SliderRow(title: "Notificaciones", value: $store.prefs.notificationDuration, range: 2...20) { "\(Int($0)) s" }
                SliderRow(title: "Volumen, brillo y copias", value: $store.prefs.hudDuration, range: 0.8...5) {
                    String(format: "%.1f s", $0)
                }
            }
            Section("Prioridad de los eventos (arriba gana)") {
                ForEach(Array(store.prefs.priorityOrder.enumerated()), id: \.element) { index, category in
                    HStack {
                        Text(title(category))
                        Spacer()
                        Button { move(index, -1) } label: { Image(systemName: "chevron.up") }.disabled(index <= 1)
                        Button { move(index, 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == 0 || index == store.prefs.priorityOrder.count - 1)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func move(_ index: Int, _ offset: Int) {
        var order = store.prefs.priorityOrder
        let target = index + offset
        guard target >= 1, target < order.count, index >= 1 else { return }
        order.swapAt(index, target)
        store.prefs.priorityOrder = order
    }

    private func title(_ c: PriorityCategory) -> String {
        switch c {
        case .critical: return "Eventos críticos (siempre primero)"
        case .system: return "Volumen y brillo"
        case .notification: return "Notificaciones"
        case .clipboard: return "Portapapeles"
        case .battery: return "Batería"
        case .timer: return "Temporizador, cronómetro y Pomodoro"
        case .media: return "Multimedia"
        }
    }
}
