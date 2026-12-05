#!/bin/bash
# Envia os instaladores do Calivix (INSTALADORES/*/Calivix-Play-*) para o servidor no Umbrel. Os arquivos
# continuam com o nome Calivix-Play-*: os apps até a 0.4.10 só se atualizam com esse nome.
# Cada app, ao abrir, pergunta ao servidor se há versão mais nova e se atualiza sozinho; a aba Apps
# da gestão do Calivix oferece os mesmos arquivos para a primeira instalação.
#
#   bash play/publicar-apps.sh
set -euo pipefail
cd "$(dirname "$0")/.."
UMBREL="${UMBREL:-umbrel@100.67.135.90}"
C=adalberto-calivix-play_server_1
ARQS=(INSTALADORES/Mac/Calivix-Play-*.dmg INSTALADORES/Windows/Calivix-Play-Instalador-*.exe INSTALADORES/Android/Calivix-Play-*.apk)
TMP=/tmp/calivix-play-apps
ssh "$UMBREL" "rm -rf $TMP && mkdir -p $TMP"
scp -q "${ARQS[@]}" "$UMBREL:$TMP/"
ssh "$UMBREL" "docker exec $C sh -c 'mkdir -p /data/apps && rm -f /data/apps/Calivix-Play-*' && for f in $TMP/*; do docker cp \"\$f\" $C:/data/apps/; done && rm -rf $TMP && docker exec $C ls -la /data/apps"
