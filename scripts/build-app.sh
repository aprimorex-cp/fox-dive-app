#!/bin/bash
# Compila e instala "Fox Dive" em ~/Applications. Não abre o Xcode: usa só o compilador dele.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product FoxDive
APP="$HOME/Applications/Fox Dive.app"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/FoxDive "$APP/Contents/MacOS/FoxDive"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.foxdive.mac</string>
  <key>CFBundleName</key><string>Fox Dive</string>
  <key>CFBundleDisplayName</key><string>Fox Dive</string>
  <key>CFBundleExecutable</key><string>FoxDive</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>Fox Dive</string>
    <key>CFBundleURLSchemes</key><array><string>foxdive</string></array>
  </dict></array>
  <key>NSMicrophoneUsageDescription</key><string>Para ouvir seus pedidos por voz. O áudio não sai do Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Para transformar sua fala em texto no próprio Mac.</string>
</dict></plist>
PLIST
# Com um certificado Apple Development, a assinatura é a mesma a cada compilação e o macOS
# mantém as permissões. Sem ele, assina "ad hoc": funciona, mas o macOS pede as permissões de novo
# depois de cada compilação.
if security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  codesign --force --sign "Apple Development" --identifier local.foxdive.mac "$APP"
else
  codesign --force --sign - --identifier local.foxdive.mac "$APP"
  echo "Aviso: nenhum certificado Apple Development encontrado; assinei ad hoc."
  echo "       Depois de cada compilação, ligue de novo as permissões do app em Ajustes do Sistema."
fi
echo "Instalado: $APP"
