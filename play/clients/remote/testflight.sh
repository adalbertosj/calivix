#!/bin/bash
# Envia o Calivix Remote (iPhone/iPad, com o app do Apple Watch dentro) para o TestFlight (App Store Connect).
# Usa a chave da API do App Store Connect (~/.appstoreconnect/*.env), a mesma da instalação nos aparelhos.
# Antes da primeira vez, o app precisa existir no App Store Connect (Apps › + › Novo app, ID do pacote
# app.calivix.remote). Cada envio leva um número de compilação novo (data e hora), como o TestFlight exige.
#
#   bash play/clients/remote/testflight.sh            (compila e envia)
#   SO_COMPILAR=1 bash play/clients/remote/testflight.sh   (só gera o arquivo, sem enviar)
set -euo pipefail
cd "$(dirname "$0")"
EQUIPE="${EQUIPE:-42KWQN2RHM}"
ENVF="$HOME/.appstoreconnect/calivix.env"
[ -f "$ENVF" ] || ENVF="$HOME/.appstoreconnect/omniview.env"
source "$ENVF"
AUTH=(-authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
VERSAO="$(tr -d ' \n\r' < ../../../VERSAO)"
BUILD="$(date +%Y%m%d%H%M)"
SAIDA="$HOME/Library/Developer/Calivix-testflight"
ARQ="$SAIDA/CalivixRemote-$VERSAO-$BUILD.xcarchive"
mkdir -p "$SAIDA"
sed -i '' "s/MARKETING_VERSION: \".*\"/MARKETING_VERSION: \"$VERSAO\"/" project.yml
cp ../../../marca/remote/icone-quadrado-1024.png Recursos/Assets.xcassets/AppIcon.appiconset/icone-1024.png
cp ../../../marca/remote/icone-quadrado-1024.png Relogio/Recursos/Assets.xcassets/AppIcon.appiconset/icone-1024.png
xcodegen generate >/dev/null
xattr -cr Fontes Recursos Relogio

echo "  arquivando Calivix Remote $VERSAO ($BUILD)…"
xcodebuild -project CalivixRemote.xcodeproj -scheme CalivixRemote -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARQ" \
    -allowProvisioningUpdates "${AUTH[@]}" DEVELOPMENT_TEAM="$EQUIPE" CODE_SIGN_STYLE=Automatic \
    CURRENT_PROJECT_VERSION="$BUILD" archive 2>&1 | grep -E "error:|ARCHIVE (SUCCEEDED|FAILED)"
[ -d "$ARQ" ] || { echo "  ✗ o arquivo não foi gerado"; exit 1; }
[ -n "${SO_COMPILAR:-}" ] && { echo "  ✓ arquivo pronto: $ARQ"; exit 0; }

OPCOES="$SAIDA/opcoes.plist"
cat > "$OPCOES" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$EQUIPE</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><true/>
</dict></plist>
PLIST
echo "  enviando para o App Store Connect…"
xcodebuild -exportArchive -archivePath "$ARQ" -exportOptionsPlist "$OPCOES" -exportPath "$SAIDA/envio-$BUILD" \
    -allowProvisioningUpdates "${AUTH[@]}" > "$SAIDA/envio-$BUILD.log" 2>&1 || true
grep -E "error|Upload succeeded|EXPORT (SUCCEEDED|FAILED)|Uploaded" "$SAIDA/envio-$BUILD.log" || true
# “Error Downloading App Information”: o app ainda não existe no App Store Connect (Apps › + › Novo app)
grep -q "EXPORT SUCCEEDED" "$SAIDA/envio-$BUILD.log" || { echo "  ✗ não foi enviado (veja $SAIDA/envio-$BUILD.log)"; exit 1; }
echo "  ✓ enviado: Calivix Remote $VERSAO ($BUILD). Em uns 10 a 30 minutos aparece no TestFlight."
