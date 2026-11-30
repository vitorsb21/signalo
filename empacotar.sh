#!/bin/zsh
# Monta o app e o instalador Signalo.dmg (janela com seta "arraste pra Aplicativos"
# e o passo a passo pra liberar o app na primeira vez).
set -e
cd "$(dirname "$0")"

./build.sh

NOME="Signalo"
DMG="$NOME.dmg"
TEMP="build/temp.dmg"
PASTA="build/dmg"
VOLUME="/Volumes/$NOME"

# Desmonta sobras de uma execução anterior
[ -d "$VOLUME" ] && hdiutil detach "$VOLUME" -quiet -force || true
rm -rf "$PASTA" "$TEMP" "$DMG"
mkdir -p "$PASTA/.background"

# Fundo nítido em tela comum e Retina
swift Ferramentas/gerar-fundo-dmg.swift build/fundo.png 1
swift Ferramentas/gerar-fundo-dmg.swift build/fundo@2x.png 2
tiffutil -cathidpicheck build/fundo.png build/fundo@2x.png -out "$PASTA/.background/fundo.tiff" >/dev/null

cp -R "$NOME.app" "$PASTA/"
ln -s /Applications "$PASTA/Applications"

hdiutil create -volname "$NOME" -srcfolder "$PASTA" -fs HFS+ -format UDRW -ov "$TEMP" -quiet
hdiutil attach "$TEMP" -readwrite -noverify -noautoopen -quiet
sleep 1

# Arruma a janela no Finder: tamanho, ícones grandes, fundo e posições
osascript <<EOF
tell application "Finder"
  tell disk "$NOME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 880, 658}
    set opcoes to the icon view options of container window
    set arrangement of opcoes to not arranged
    set icon size of opcoes to 96
    set text size of opcoes to 13
    set background picture of opcoes to file ".background:fundo.tiff"
    set position of item "$NOME.app" of container window to {170, 140}
    set position of item "Applications" of container window to {510, 140}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

sync
hdiutil detach "$VOLUME" -quiet
hdiutil convert "$TEMP" -format UDZO -imagekey zlib-level=9 -o "$DMG" -quiet
rm -f "$TEMP"
echo "Pronto: $DMG"
