# Documentación técnica

## 1. El notch: qué permite macOS

El notch es un hueco físico: no hay píxeles. MacIsland no dibuja "dentro", sino una superficie
negra que lo rodea y crece desde él.

- Geometría: `NSScreen.safeAreaInsets.top` (alto) y `auxiliaryTopLeftArea` /
  `auxiliaryTopRightArea` (zonas a los lados). Ancho = pantalla − izquierda − derecha.
- Ventana: `NSPanel` sin bordes, no activable, tres niveles por encima de `mainMenuWindow`, con
  `constrainFrameRect` anulado para que AppKit no la baje.
- Tamaño de ventana fijo; la isla se anima dentro. Fuera de la silueta, `ignoresMouseEvents`
  deja pasar los clics.

Limitaciones:

- Las alas del estado compacto **tapan** parte de la barra de menús junto al notch mientras hay
  actividad. Sin actividad, la isla mide lo mismo que el notch.
- No se puede aparecer sobre la pantalla de bloqueo ni garantizar el orden frente a otras
  utilidades que usen niveles de ventana superiores.
- Sin notch (monitor externo) se dibuja una cápsula virtual. Se prioriza la pantalla con notch.
- El ancho calculado puede diferir uno o dos puntos del hueco real: hay un ajuste en Apariencia.

## 2. Arquitectura

```
Sources/MacIslandCore   Lógica pura: geometría, estados, prioridades, cola, relojes, análisis
Sources/MacIsland
  App/                  Arranque, modelo coordinador, ajustes
  Window/               Panel, posicionamiento y seguimiento del puntero
  Views/                SwiftUI: compacta, expandida, ampliada
  Services/             Una clase por integración con el sistema
  Preferences/          Ventana de preferencias
Tests/                  Pruebas XCTest de la lógica
```

Flujo: servicios → `IslandModel` → `PriorityResolver` → `IslandLayout` → vistas.
Solo hay una actividad principal a la vez, así que los eventos no se superponen.

Prioridad por defecto: críticos, volumen y brillo, notificaciones, portapapeles, batería,
temporizador, multimedia. Los críticos van siempre primero; el resto se reordena.
El tiempo de una notificación solo corre mientras está visible y sin el cursor encima.

Se usa el modo de lenguaje Swift 5. Las animaciones son muelles de SwiftUI; el ecualizador usa
Core Animation. AVFoundation no se usa: no da acceso a lo que reproducen otras apps.

## 3. Qué se puede y qué no

| Función | Implementación | Límite |
|---|---|---|
| Música y Spotify | Notificaciones distribuidas + AppleScript | Mecanismos de cada app, no una API de sistema; una actualización puede cambiarlos |
| QuickTime Player | AppleScript cada 2 s mientras está abierto | Solo el documento en primer plano |
| Playlists de Música | AppleScript (`user playlist`, `persistent ID`); identificador validado antes de interpolarlo | Solo Apple Music; Spotify no ofrece equivalente público. Se cargan 200 canciones por playlist; el buscador consulta la playlist entera (máx. 100 resultados) con la palabra más larga y afina localmente |
| Teclado para el buscador | `NSPanel` que solo es ventana clave mientras se escribe (`canBecomeKey` bajo demanda) | Sin verificar en un Mac real: si macOS no concede el teclado a un panel no activante, se avisa en la isla |
| Pomodoro | Lógica propia con fechas absolutas (`Pomodoro`) y notificación del sistema de respaldo | Ninguna |
| Pantalla de reposo | Panel a `screenSaverWindow + 1` (nivel que Apple documenta para ello); `NSWorkspace` y avisos `com.apple.screensaver.didstart/didstop` | Los avisos no están documentados. Nada puede dibujar sobre la ventana de inicio de sesión (contraseña) |
| Reposo propio | `CGEventSource.secondsSinceLastEventType` (sin permisos), panel a `screenSaverWindow + 1` | Solo con Música o Spotify sonando; debe saltar antes que el bloqueo o el apagado de pantalla |
| Letras | LRCLIB por https (`/api/get`, con `/api/search` de respaldo) | Servicio de terceros; la app Música no expone las suyas. Se consulta solo con el salvapantallas activo |
| Otras apps | Opcional: `media-control`; si no, teclas multimedia | No hay API pública para leer el "En reproducción" ajeno |
| Portadas | Spotify: URL; Música: AppleScript | Pueden faltar en contenido en streaming |
| Notificaciones | Propias, Calendario y `macisland://notify` | **No se pueden leer las de otras apps** |
| Llamadas | No implementado | No hay API pública para detectarlas |
| Volumen | CoreAudio | Algunas salidas (HDMI) no lo exponen |
| Brillo | `DisplayServices` (**privada**), desactivado | Solo pantalla integrada |
| HUD del sistema | No se oculta | No hay forma pública de suprimirlo |
| Batería | IOKit Power Sources | El tiempo estimado tarda en aparecer |
| Portapapeles | `NSPasteboard.changeCount` cada 0,7 s | No existe notificación de cambio |
| El tiempo | Open-Meteo por https, cada 30 min; ciudad o CoreLocation | Uso no comercial; WeatherKit requiere el programa de pago |
| Ahorro de batería | Estado con `ProcessInfo`; cambio con `pmset -a lowpowermode` vía `osascript` | Pide administrador cada vez; no hay API pública |
| Gesto de dos y tres dedos | Eventos de scroll y `NSTouch`; opcional, `CGEventTap` de solo escucha | macOS puede quedarse con el gesto de tres dedos |

## 4. APIs privadas (aviso)

1. **Brillo.** `DisplayServicesGetBrightness` y `SetBrightness` cargadas con `dlopen`. Motivo: no
   hay alternativa pública en Apple Silicon. Desactivado por defecto.
2. **`media-control`** (proyecto de terceros, no incluido). Accede a MediaRemote, que Apple
   restringió a partir de macOS 15.4. Desactivado por defecto.
   Instalación: `brew install media-control`.

Cualquiera de las dos puede romperse con una actualización e impide publicar en la Mac App Store.
La app tampoco está preparada para el sandbox.

## 5. Seguridad y privacidad

- `macisland://` lo puede invocar cualquier app o web: solo admite avisos (marcados como externos,
  recortados y limitados a 5 cada 10 s), temporizadores y abrir preferencias. No descarga nada.
- Las letras envían a lrclib.net título, artista, álbum y duración, solo con el salvapantallas activo y si la opción está encendida.
- El portapapeles solo se vigila por tipos: no se lee su contenido y se ignoran los marcados como confidenciales.
- El tiempo solo hace peticiones tras elegir ciudad o ubicación; las coordenadas se redondean a dos decimales.

## 6. Rendimiento

Diseño pensado para bajo consumo (**sin medir todavía**): eventos en vez de sondeo para volumen,
batería y reproducción; un temporizador de un disparo que solo existe si hay algo pendiente.
Sondeos: QuickTime (2 s, solo si está abierto), portapapeles (0,7 s), brillo (0,4 s, si se activa), calendario (30 s, si se activa) y
puntero (0,2 s, solo mientras está sobre la isla).

## 7. Pruebas pendientes en el MacBook Air M3

- [ ] La cápsula en reposo no se distingue del notch (probar también otra resolución escalada).
- [ ] Los clics junto a la isla llegan a la barra de menús y a las ventanas.
- [ ] Expandir, ampliar y contraer sin saltos ni parpadeos.
- [ ] Varios escritorios, pantalla completa, monitor externo, tapa cerrada y reposo.
- [ ] Música y Spotify: datos, portada, controles y arrastre de la barra.
- [ ] Volumen (teclas, auriculares Bluetooth), cargador y batería baja.
- [ ] Temporizador que termina con el Mac suspendido.
- [ ] Playlists: abrir la lista, elegir una, reproducir, aleatorio y una canción suelta.
- [ ] Buscador de playlist: escribir (¿llegan las teclas a la isla?), reproducir un resultado, Intro, Esc, clic fuera, y que otra app recupere el teclado.
- [ ] Pomodoro: 25/5 por defecto, pausa, saltar, cambiar ajustes, fin de fase con aviso y sonido, descanso largo tras 4 rondas.
- [ ] Salvapantallas con música: aparecen carátula 3D y letra, y se van al tocar una tecla. Probar también con la pantalla bloqueada.
- [ ] Deslizar con dos y tres dedos, con y sin captura avanzada.
- [ ] Pasar el cursor por el notch: no aparece ningún bloque antes de abrirse.
- [ ] Monitor de Actividad: CPU en reposo y memoria tras varias horas.
- [ ] Instruments → Leaks tras activar y desactivar cada módulo.
- [ ] Inicio de sesión con la app en Aplicaciones.
