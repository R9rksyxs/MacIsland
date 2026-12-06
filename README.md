# MacIsland

Una isla dinámica para el notch del MacBook, escrita en Swift, SwiftUI y AppKit.
Requisitos: Apple Silicon y macOS 14 o posterior.

## Estado

Compila en GitHub Actions (macOS 15, Swift 6.1), pasan las pruebas de la lógica y se genera
un DMG para arm64 con firma local. **Todavía no se ha probado en un MacBook real**: aspecto,
permisos, integraciones, consumo y memoria están pendientes (lista en `docs/TECNICO.md`).

## Compilar y generar el DMG

1. Instala Xcode desde la App Store, ábrelo una vez y acepta la licencia.
2. Descomprime el proyecto, abre Terminal, escribe `cd ` (con el espacio), arrastra la carpeta
   `MacIsland` a la ventana y pulsa Intro.
3. Ejecuta:

   ```bash
   sudo xcode-select -s /Applications/Xcode.app
   bash scripts/build.sh
   ```

4. El resultado queda en `build/MacIsland.dmg`. Ábrelo y arrastra MacIsland a Aplicaciones.

Si falla, el registro completo queda en `build/build.log`.

Para trabajar en Xcode: abre `MacIsland.xcodeproj` (Xcode 16 o posterior) y pulsa ⌘R.
Las pruebas se ejecutan con `swift test` o abriendo `Package.swift` en Xcode.

### Sin Xcode: compilar en GitHub

El flujo `.github/workflows/build.yml` compila en un Mac de GitHub. Sube la carpeta a un
repositorio, abre la pestaña **Actions** y descarga el artefacto `MacIsland`.
Ese DMG no está notarizado, así que macOS lo bloqueará la primera vez: ve a
**Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.

## Uso

| Acción | Resultado |
|---|---|
| Pasar el cursor por el notch | Se abre el reproductor de música (configurable) |
| Clic | Expandida; otro clic, vista ampliada |
| Clic fuera o apartar el cursor | Vuelve a compacta |
| Deslizar en horizontal en el trackpad (vista ampliada) | Cambia de pestaña |
| Icono de cápsula en la barra de menús | Temporizadores, preferencias, salir |
| Abrir la app otra vez | Preferencias |

Enviar avisos desde Terminal o Atajos:

```bash
open "macisland://notify?app=Script&title=Copia%20terminada&message=Todo%20correcto"
open "macisland://timer?minutes=10"
```

## Playlists

En la vista ampliada, pestaña de música, pulsa el icono de lista (arriba a la derecha) para ver tus playlists de
la app Música: elige una, reproduce todo, en aleatorio o una canción concreta. Música debe estar abierta; MacIsland
nunca la abre por su cuenta. Spotify no permite consultar tus playlists desde otras apps.

Encima de la lista de canciones hay un **buscador**: púlsalo, escribe parte del título o del artista (sin importar
mayúsculas ni tildes) y pulsa una canción para reproducirla, o Intro para la primera. Esc borra la búsqueda y, con el
campo vacío, devuelve el teclado a la app en la que estabas; un clic fuera también. En playlists de más de 200
canciones la búsqueda se hace en la playlist entera a través de Música.

## Pomodoro

Pestaña **Pomodoro**, entre El tiempo y Sistema: 25 minutos de enfoque y 5 de descanso por defecto, descanso largo
(15 min) cada 4 rondas. Desde la propia pestaña puedes elegir un preset (15/3, 25/5, 50/10) o pulsar el icono de
ajustes para cambiar enfoque, descanso, descanso largo, rondas y si cada fase empieza sola. Los mismos ajustes están
en Preferencias → Funciones. Al acabar cada fase suena un aviso y aparece en la isla; el contador se ve también en
el notch mientras corre.

## Pantalla de reposo

Mientras suena Música o Spotify y el Mac lleva un minuto sin tocarse (ajustable), o sobre el salvapantallas, MacIsland muestra a la derecha la carátula y el título,
inclinados en 3D hacia el centro, y a la izquierda la letra sincronizada. Las letras vienen de
[LRCLIB](https://lrclib.net/) (título, artista, álbum y duración se envían solo mientras se muestra) y no existe
una forma pública de leer las de la app Música. macOS no permite dibujar sobre la pantalla de bloqueo (la
de la contraseña): al tocar una tecla o el ratón todo esto desaparece, y si el Mac ya se ha bloqueado no se puede mostrar nada.

## Gesto de tres dedos

macOS usa por defecto los gestos de tres o cuatro dedos para cambiar de escritorio. Si ocurre al deslizar sobre la isla:
**Ajustes del Sistema → Trackpad → Más gestos → Deslizar entre aplicaciones a pantalla completa → cuatro dedos**.
Si tienes activado el arrastre con tres dedos (Accesibilidad), el gesto no puede funcionar. Con dos dedos funciona siempre.
Si tres dedos no responden, activa **Captura avanzada** en Preferencias (pide Monitorización de entrada).

## El tiempo

Elige una ciudad en Preferencias → El tiempo o pulsa «Usar mi ubicación». Los datos son de
[Open-Meteo.com](https://open-meteo.com/) (CC BY 4.0), gratuitos solo para uso no comercial.
macOS no ofrece forma de leer los datos de la app Tiempo, y WeatherKit exige una cuenta de pago
del Apple Developer Program. La pestaña incluye un botón para abrir la app Tiempo.

## Ahorro de batería

En la pestaña Sistema, pulsa la tarjeta de la batería para activarlo o desactivarlo. macOS no
ofrece una API pública para cambiarlo, así que se usa `pmset`, que pide autorización de
administrador cada vez. Se aplica tanto con batería como con el cargador conectado.

## Permisos

| Permiso | Cuándo se pide | Para qué |
|---|---|---|
| Automatización (Música, Spotify) | Al detectar reproducción | Leer la canción y controlarla |
| Notificaciones | Primer temporizador | Aviso de respaldo del sistema |
| Calendario | Al activar los avisos de eventos | Próximos eventos |
| Monitorización de entrada | Solo con la captura avanzada de gestos | Leer los toques del trackpad |
| Accesibilidad | Al usar teclas multimedia sin reproductor detectado | Enviar play/pausa |
| Ubicación | Solo al pulsar «Usar mi ubicación» | El tiempo de donde estás |
| Administrador | Al pulsar la tarjeta de la batería | Cambiar el ahorro de batería |

Con la firma local (ad-hoc), macOS puede volver a pedir permisos después de cada recompilación.
Si un permiso se atasca: `tccutil reset All com.mikel.macisland`.

El inicio con la sesión requiere que la app esté en Aplicaciones.

## Firma y notarización (solo para distribuirla)

Necesitas una cuenta del Apple Developer Program y un certificado *Developer ID Application*.

```bash
xcrun notarytool store-credentials macisland --apple-id TU_APPLE_ID --team-id TU_TEAM_ID
SIGN_ID="Developer ID Application: Tu Nombre (TU_TEAM_ID)" NOTARY_PROFILE=macisland bash scripts/build.sh
```

## Limitaciones

Consulta [docs/TECNICO.md](docs/TECNICO.md).
