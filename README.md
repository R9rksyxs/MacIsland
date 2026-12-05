# MacIsland

Una isla dinámica para el notch del MacBook, escrita en Swift, SwiftUI y AppKit.
Requisitos: Apple Silicon y macOS 14 o posterior.

## Estado de esta entrega

**El código todavía no se ha compilado ni ejecutado.** Se escribió en un entorno Linux sin Xcode
ni el SDK de macOS. Lo comprobado allí: análisis sintáctico de los archivos Swift, validez de los
`.plist`, referencias internas del proyecto de Xcode, sintaxis de `build.sh` y generación del icono.
No incluye `.app` ni DMG: los genera el script en tu Mac. Es posible que la primera compilación
muestre errores.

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
| Pasar el cursor por el notch | Se expande (configurable) |
| Clic | Expandida; otro clic, vista ampliada |
| Clic fuera o apartar el cursor | Vuelve a compacta |
| Icono de cápsula en la barra de menús | Temporizadores, preferencias, salir |
| Abrir la app otra vez | Preferencias |

Enviar avisos desde Terminal o Atajos:

```bash
open "macisland://notify?app=Script&title=Copia%20terminada&message=Todo%20correcto"
open "macisland://timer?minutes=10"
```

## Permisos

| Permiso | Cuándo se pide | Para qué |
|---|---|---|
| Automatización (Música, Spotify) | Al detectar reproducción | Leer la canción y controlarla |
| Notificaciones | Primer temporizador | Aviso de respaldo del sistema |
| Calendario | Al activar los avisos de eventos | Próximos eventos |
| Descargas | Al guardar o seguir descargas | Carpeta Descargas |
| Accesibilidad | Al usar teclas multimedia sin reproductor detectado | Enviar play/pausa |
| Portapapeles | Solo con la vista previa activada | Leer el texto copiado |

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
