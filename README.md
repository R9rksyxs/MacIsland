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
| Pasar el cursor por el notch | Se abre el reproductor de música y vídeo (configurable) |
| Clic | Expandida; otro clic, vista ampliada |
| Clic fuera o apartar el cursor | Vuelve a compacta |
| Deslizar en horizontal en el trackpad (vista ampliada) | Cambia de pestaña |
| Arrastrar un archivo hacia el notch | Abre la bandeja y la zona AirDrop |
| Arrastrar un archivo desde la bandeja | Lo copia donde lo sueltes (el original no se toca) |
| Icono de cápsula en la barra de menús | Temporizadores, preferencias, salir |
| Abrir la app otra vez | Preferencias |

Enviar avisos desde Terminal o Atajos:

```bash
open "macisland://notify?app=Script&title=Copia%20terminada&message=Todo%20correcto"
open "macisland://timer?minutes=10"
```

## Vídeos del navegador

Actívalos en Preferencias → Funcionalidades y permite JavaScript en el navegador:

- **Safari:** Ajustes → Avanzado → mostrar funciones para desarrolladores; en Desarrollador, activa
  «Permitir JavaScript desde eventos de Apple».
- **Chrome, Brave, Edge:** Ver → Opciones para desarrolladores → Permitir JavaScript desde eventos de Apple.

Se revisan las pestañas de sitios de vídeo conocidos y la pestaña activa, cada 2 s mientras el
navegador está abierto. Ese ajuste permite a cualquier app con permiso de Automatización ejecutar
código en tus pestañas: actívalo solo si te compensa.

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
| Escritorio, Documentos, Descargas | Al usar archivos de esas carpetas en la bandeja | Abrirlos y compartirlos |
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
