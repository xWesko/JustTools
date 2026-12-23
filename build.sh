#!/bin/bash
# Compila Toolbar.app en dist/.
#   --instalar  la copia a /Applications y la abre
#   --dmg       crea dist/Toolbar-<versión>.dmg, para Apple Silicon e Intel
set -euo pipefail
cd "$(dirname "$0")"

VERSION=1.1.1
MODE="${1:-}"
case "$MODE" in
  ""|--instalar) BUILD=(swift build -c release) ;;
  --dmg) BUILD=(swift build -c release --arch arm64 --arch x86_64) ;;
  *) echo "Uso: ./build.sh [--instalar | --dmg]" >&2; exit 1 ;;
esac

"${BUILD[@]}"
APP=dist/Toolbar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$("${BUILD[@]}" --show-bin-path)/Toolbar" "$APP/Contents/MacOS/Toolbar"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.toolbar.monitor</string>
  <key>CFBundleName</key><string>Toolbar</string>
  <key>CFBundleExecutable</key><string>Toolbar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Listo: $PWD/$APP"

if [[ "$MODE" == "--instalar" ]]; then
  pkill -x Toolbar || true
  rm -rf /Applications/Toolbar.app
  cp -R "$APP" /Applications/
  open /Applications/Toolbar.app
  echo "Instalada en /Applications"
fi

if [[ "$MODE" == "--dmg" ]]; then
  DMG="dist/Toolbar-$VERSION.dmg"
  STAGE=$(mktemp -d)
  trap 'rm -rf "$STAGE"' EXIT
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname Toolbar -srcfolder "$STAGE" -format UDZO -ov -quiet "$DMG"
  echo "Listo: $PWD/$DMG"
fi
