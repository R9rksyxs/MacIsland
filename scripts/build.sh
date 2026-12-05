#!/bin/bash
# Compila MacIsland para Apple Silicon, crea la .app, la firma y genera el DMG.
# Variables opcionales:
#   SIGN_ID         identidad "Developer ID Application: …" (por defecto, firma local ad-hoc)
#   NOTARY_PROFILE  perfil guardado con `xcrun notarytool store-credentials`
#   SKIP_TESTS=1    no ejecutar las pruebas
set -euo pipefail
cd "$(dirname "$0")/.."

[ "$(uname)" = "Darwin" ] || { echo "Este script solo funciona en macOS."; exit 1; }
command -v swift >/dev/null || { echo "Falta Swift. Instala Xcode desde la App Store."; exit 1; }

mkdir -p build
LOG="build/build.log"
exec > >(tee "$LOG") 2>&1
trap 'echo; echo "La compilación ha fallado. El registro completo está en $LOG"' ERR

sw_vers
swift --version

if [ "${SKIP_TESTS:-0}" != "1" ]; then
  if xcrun --find xctest >/dev/null 2>&1; then
    echo "== Pruebas"
    swift test
  else
    echo "== Aviso: XCTest requiere Xcode completo; se omiten las pruebas."
  fi
fi

echo "== Compilando (arm64, release)"
swift build -c release --arch arm64 --product MacIsland
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

APP="build/MacIsland.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MacIsland" "$APP/Contents/MacOS/MacIsland"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
plutil -lint "$APP/Contents/Info.plist"

ID="${SIGN_ID:--}"
echo "== Firmando ($ID)"
TS=(); [ "$ID" != "-" ] && TS=(--timestamp)
codesign --force --options runtime ${TS[@]+"${TS[@]}"} \
  --entitlements Resources/MacIsland.entitlements --sign "$ID" "$APP"
codesign --verify --strict --verbose=2 "$APP"
lipo -info "$APP/Contents/MacOS/MacIsland"

echo "== Creando DMG"
STAGE="build/dmg"
rm -rf "$STAGE" build/MacIsland.dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MacIsland" -srcfolder "$STAGE" -ov -format UDZO build/MacIsland.dmg
rm -rf "$STAGE"

if [ "$ID" != "-" ]; then
  codesign --force --timestamp --sign "$ID" build/MacIsland.dmg
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "== Notarizando"
    xcrun notarytool submit build/MacIsland.dmg --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple build/MacIsland.dmg
  fi
fi

echo
echo "Listo: build/MacIsland.dmg"
