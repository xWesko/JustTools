#!/bin/bash
# Compila JustTools.app en dist/.
#   --instalar  la copia a /Applications y la abre
#   --dmg       crea dist/JustTools-<versión>.dmg, para Apple Silicon e Intel
set -euo pipefail
cd "$(dirname "$0")"

VERSION=1.5.0
MODE="${1:-}"
case "$MODE" in
  ""|--instalar) BUILD=(swift build -c release) ;;
  --dmg) BUILD=(swift build -c release --arch arm64 --arch x86_64) ;;
  *) echo "Uso: ./build.sh [--instalar | --dmg]" >&2; exit 1 ;;
esac

"${BUILD[@]}"
APP=dist/JustTools.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$("${BUILD[@]}" --show-bin-path)/JustTools" "$APP/Contents/MacOS/JustTools"

# ffmpeg va dentro de la app. La primera vez se compila, y tarda varios minutos.
[[ -x vendor/ffmpeg/bin/ffmpeg && -x vendor/ffmpeg/bin/ffprobe ]] || ./scripts/build-ffmpeg.sh
mkdir -p "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp vendor/ffmpeg/bin/ffmpeg vendor/ffmpeg/bin/ffprobe "$APP/Contents/Helpers/"
cp -R vendor/ffmpeg/licenses "$APP/Contents/Resources/Licencias"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp LICENSE "$APP/Contents/Resources/Licencias/justtools.txt"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.xwesko.justtools</string>
  <key>CFBundleName</key><string>JustTools</string>
  <key>CFBundleExecutable</key><string>JustTools</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocationWhenInUseUsageDescription</key><string>macOS lo exige para mostrar la MAC en uso, el nombre de tu red Wi-Fi, el BSSID y el país. JustTools no consulta tu ubicación.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP/Contents/Helpers/ffmpeg" "$APP/Contents/Helpers/ffprobe"
codesign --force --sign - "$APP"
echo "Listo: $PWD/$APP"

if [[ "$MODE" == "--instalar" ]]; then
  pkill -x JustTools || true
  rm -rf /Applications/JustTools.app
  cp -R "$APP" /Applications/
  open /Applications/JustTools.app
  echo "Instalada en /Applications"
fi

if [[ "$MODE" == "--dmg" ]]; then
  DMG="dist/JustTools-$VERSION.dmg"
  STAGE=$(mktemp -d)
  trap 'rm -rf "$STAGE"' EXIT
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname JustTools -srcfolder "$STAGE" -format UDZO -ov -quiet "$DMG"
  echo "Listo: $PWD/$DMG"
fi
