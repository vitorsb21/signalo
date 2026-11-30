#!/bin/zsh
# Monta o "Signalo.app" a partir do código em Sources/
set -e
cd "$(dirname "$0")"

APP="Signalo.app"
rm -rf "$APP" build
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Ícone
swift Ferramentas/gerar-icone.swift build/icone.png
mkdir -p build/Icone.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s build/icone.png --out build/Icone.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icone.png --out build/Icone.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/Icone.iconset -o "$APP/Contents/Resources/Icone.icns"

# Programa
# Universal: roda em Mac Intel e em Mac com chip Apple, do macOS 13 Ventura em diante
swiftc -O -parse-as-library -target arm64-apple-macos13 Sources/*.swift -o build/Signalo-arm64
swiftc -O -parse-as-library -target x86_64-apple-macos13 Sources/*.swift -o build/Signalo-x86_64
lipo -create build/Signalo-arm64 build/Signalo-x86_64 -output "$APP/Contents/MacOS/Signalo"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Signalo</string>
  <key>CFBundleDisplayName</key><string>Signalo</string>
  <key>CFBundleIdentifier</key><string>com.vitor.signalo</string>
  <key>CFBundleExecutable</key><string>Signalo</string>
  <key>CFBundleIconFile</key><string>Icone</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.1</string>
  <key>CFBundleVersion</key><string>6</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocationUsageDescription</key><string>macOS requires this before any app can read your Wi-Fi network name. Signalo never reads or stores your location, and nothing is shared.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>macOS requires this before any app can read your Wi-Fi network name. Signalo never reads or stores your location, and nothing is shared.</string>
</dict></plist>
EOF

xattr -cr "$APP"
codesign --force --deep -s - "$APP"
echo "Pronto: $APP"
