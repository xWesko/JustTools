#!/bin/bash
# Compila Toolbar.app en dist/. Con --instalar, la copia a /Applications y la abre.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=dist/Toolbar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Toolbar" "$APP/Contents/MacOS/Toolbar"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.toolbar.monitor</string>
  <key>CFBundleName</key><string>Toolbar</string>
  <key>CFBundleExecutable</key><string>Toolbar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Listo: $PWD/$APP"

if [[ "${1:-}" == "--instalar" ]]; then
  pkill -x Toolbar || true
  rm -rf /Applications/Toolbar.app
  cp -R "$APP" /Applications/
  open /Applications/Toolbar.app
  echo "Instalada en /Applications"
fi
