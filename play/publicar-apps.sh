#!/bin/bash
# Envia os instaladores do Calivix da versão atual (INSTALADORES/*/Calivix-<versão>*) para o servidor no Umbrel.
# Cada app, ao abrir, pergunta ao servidor se há versão mais nova e se atualiza sozinho; a aba Apps
# da gestão do Calivix oferece os mesmos arquivos para a primeira instalação.
# (Até a 2.0.0 os arquivos se chamavam Calivix-Play-*; os antigos são apagados do servidor aqui.)
#
#   bash play/publicar-apps.sh
set -euo pipefail
cd "$(dirname "$0")/.."
UMBREL="${UMBREL:-umbrel@100.67.135.90}"
C=adalberto-calivix-play_server_1
V="$(node -p "require('./play/server/package.json').version")"
ARQS=(INSTALADORES/Mac/Calivix-$V.dmg INSTALADORES/Windows/Calivix-Instalador-$V.exe INSTALADORES/Android/Calivix-$V.apk)
for f in "${ARQS[@]}"; do [ -f "$f" ] || { echo "Falta $f"; exit 1; }; done
TMP=/tmp/calivix-apps
ssh "$UMBREL" "rm -rf $TMP && mkdir -p $TMP"
scp -q "${ARQS[@]}" "$UMBREL:$TMP/"
ssh "$UMBREL" "docker exec $C sh -c 'mkdir -p /data/apps && rm -f /data/apps/Calivix-*' && for f in $TMP/*; do docker cp \"\$f\" $C:/data/apps/; done && rm -rf $TMP && docker exec $C ls -la /data/apps"
