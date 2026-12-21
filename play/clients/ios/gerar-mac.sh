#!/bin/bash
# Gera o instalador do Calivix do Mac: o app nativo (este mesmo projeto, pelo Mac Catalyst, Apple Silicon e Intel)
# assinado com Developer ID, notarizado e dentro do Calivix-<versão>.dmg em INSTALADORES/Mac — a mesma janela
# de instalador do app Electron (play/clients/desktop/scripts/build-mac.sh faz a assinatura, o .dmg e a notarização).
# Depois, `bash play/publicar-apps.sh` manda o .dmg para o servidor: os Macs com o Calivix (o nativo e também o
# Electron antigo, que tem o mesmo identificador app.calivix.play) se atualizam sozinhos para ele.
#
#   bash play/clients/ios/gerar-mac.sh
set -euo pipefail
cd "$(dirname "$0")"
VERSAO="$(tr -d ' \n\r' < ../../../VERSAO)"
[ "$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)" = "$VERSAO" ] || { echo "Versão do project.yml diferente de VERSAO: rode bash versao.sh"; exit 1; }
cp ../../../marca/play/icone-quadrado-1024.png Recursos/Assets.xcassets/AppIcon.appiconset/icone-1024.png
xcodegen generate >/dev/null
xattr -cr Fontes Recursos
# fora do iCloud (o iCloud anexa metadados que estragam a assinatura)
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/Calivix-mac-release"
echo "  compilando Calivix $VERSAO para o Mac (Apple Silicon e Intel)…"
xcodebuild -project Calivix.xcodeproj -scheme Calivix -configuration Release \
    -destination 'generic/platform=macOS,variant=Mac Catalyst' -derivedDataPath "$DERIVED" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build 2>&1 \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
APP="$DERIVED/Build/Products/Release-maccatalyst/Calivix.app"
[ -d "$APP" ] || { echo "  ✗ app não foi gerado"; exit 1; }
APP_NATIVO="$APP" bash ../desktop/scripts/build-mac.sh
