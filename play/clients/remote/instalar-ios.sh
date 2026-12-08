#!/bin/bash
# Compila o Calivix Remote (o controle remoto nativo do iPhone, com o app do Apple Watch dentro) e instala em
# TODOS os iPhones e iPads conectados a este Mac. O app do relógio vai junto: o iPhone o instala no Apple Watch
# pareado (sozinho, com "Instalar apps automaticamente" ligado no app Watch; senão, em Watch › Apps disponíveis).
# Aparelhos pelo cabo ou na mesma rede; assina com a conta Apple da equipe 42KWQN2RHM. Com a conta
# gratuita, o app precisa ser reinstalado a cada 7 dias: é só rodar de novo com os aparelhos conectados.
# O projeto do Xcode é gerado do project.yml (xcodegen) e a versão é a mesma do Calivix.
#
#   bash play/clients/remote/instalar-ios.sh
set -euo pipefail
cd "$(dirname "$0")"
EQUIPE="${EQUIPE:-42KWQN2RHM}"
ENVF="$HOME/.appstoreconnect/calivix.env"
[ -f "$ENVF" ] || ENVF="$HOME/.appstoreconnect/omniview.env"
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/Calivix-Remote-device"
VERSAO="$(node -p "require('../mobile/package.json').version")"
sed -i '' "s/MARKETING_VERSION: \".*\"/MARKETING_VERSION: \"$VERSAO\"/" project.yml
cp ../../../marca/remote/icone-quadrado-1024.png Recursos/Assets.xcassets/AppIcon.appiconset/icone-1024.png
cp ../../../marca/remote/icone-quadrado-1024.png Relogio/Recursos/Assets.xcassets/AppIcon.appiconset/icone-1024.png
xcodegen generate >/dev/null
xattr -cr Fontes Recursos Relogio
echo "  compilando Calivix Remote $VERSAO para iPhone, iPad e Apple Watch…"
AUTH=()
if [ -f "$ENVF" ]; then
  source "$ENVF"
  AUTH=(-authenticationKeyPath "$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi
xcodebuild -project CalivixRemote.xcodeproj -scheme CalivixRemote -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates ${AUTH[@]+"${AUTH[@]}"} DEVELOPMENT_TEAM="$EQUIPE" CODE_SIGN_STYLE=Automatic build 2>&1 \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)"
APP="$DERIVED/Build/Products/Debug-iphoneos/Calivix Remote.app"
[ -d "$APP" ] || { echo "  ✗ app não foi gerado"; exit 1; }
echo "  ✓ app $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist") compilado e assinado"

# Aparelhos físicos disponíveis (o JSON do devicectl evita depender do texto da tabela)
J="$(mktemp)"; trap 'rm -f "$J"' EXIT
xcrun devicectl list devices --json-output "$J" >/dev/null 2>&1
LISTA="$(python3 -c '
import json,sys
d=json.load(open(sys.argv[1]))["result"]["devices"]
for x in d:
    hw=x.get("hardwareProperties",{}); cp=x.get("connectionProperties",{})
    # (com a conexão sem fio adormecida, o sistema às vezes não informa "physical": basta não ser simulador)
    if hw.get("reality")!="simulated" and cp.get("transportType")!="sameMachine" and cp.get("pairingState")=="paired" and cp.get("tunnelState")!="unavailable":
        print(x["identifier"], "|", x["deviceProperties"]["name"])
' "$J")"
[ -n "$LISTA" ] || { echo "  ✗ nenhum iPhone/iPad disponível: conecte pelo cabo, desbloqueie a tela e rode de novo"; exit 1; }
OK=0
while IFS='|' read -r ID NOME; do
  ID="$(echo $ID)"; NOME="$(echo $NOME)"
  # Até 3 tentativas: o iPad/iPhone pode estar acordando ou reconectando pela rede.
  ERRO=""
  for TENTA in 1 2 3; do
    if SAIDA="$(xcrun devicectl device install app --device "$ID" "$APP" 2>&1)"; then ERRO=""; break; fi
    ERRO="$(echo "$SAIDA" | grep -m1 -E "^ERROR:|error" | sed 's/^ERROR: *//' | cut -c1-140)"
    sleep 5
  done
  if [ -z "$ERRO" ]; then
    echo "  ✓ instalado em: $NOME"; OK=$((OK+1))
  else
    echo "  ✗ não foi possível instalar em: $NOME — $ERRO"
    echo "    (deixe o aparelho desbloqueado, perto do Mac ou no cabo, com o Modo de Desenvolvedor ligado)"
  fi
done <<< "$LISTA"
[ "$OK" -gt 0 ]
