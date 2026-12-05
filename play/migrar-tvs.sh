#!/bin/bash
# Migração das TVs do app Calivix antigo (adalberto-calivix, até a 1.0.14) para o Calivix unificado
# (adalberto-calivix-play, 2.0.0 ou mais novo) no Umbrel. Os dados vão como estão: a chave ADB que as TVs já
# aprovaram, a chave do controle remoto (pareamentos), o token do Claude, as TVs, tarefas, presets e pedidos.
#
#   bash play/migrar-tvs.sh copia      copia os dados dos dois apps para o Mac (backup; nada muda no Umbrel)
#   bash play/migrar-tvs.sh conferir   mostra as impressões da chave ADB, do controle e do token dos dois lados
#   bash play/migrar-tvs.sh migrar     PARA o Calivix antigo, copia o /data dele para /data/tvs do novo e reinicia o novo
#   bash play/migrar-tvs.sh mcp        aponta a 8471 da Tailnet (endereço do conector "calivix") para o servidor novo
set -euo pipefail
UMBREL="${UMBREL:-umbrel@100.67.135.90}"
VELHO=adalberto-calivix_server_1
NOVO=adalberto-calivix-play_server_1
BACKUP="${BACKUP:-$HOME/Library/Developer/Calivix/backup-fusao-$(date +%Y-%m-%d)}"

# impressões (sha256 curto) do que as TVs reconhecem, sem mostrar as chaves
IMPRESSAO='const fs=require("fs"),c=require("crypto"),f=process.argv[1];if(!fs.existsSync(f)){console.log("  (sem dados em "+f+")");process.exit(0)}const d=JSON.parse(fs.readFileSync(f)),h=(x)=>x?c.createHash("sha256").update(JSON.stringify(x)).digest("hex").slice(0,12):"-";console.log("  chave ADB "+h(d.chaveAdb&&d.chaveAdb.n)+" · controle "+h(d.controle&&d.controle.chave)+" · token Claude "+h(d.ajustes&&d.ajustes.tokenClaude)+" · "+Object.keys(d.tvs||{}).length+" TVs, "+(d.tarefas||[]).length+" tarefas, "+(d.presets||[]).length+" presets, "+Object.keys((d.controle&&d.controle.fichas)||{}).length+" fichas do controle")'

conferir() {
  echo "Calivix antigo (cópia em $BACKUP):"
  if [ -f "$BACKUP/dados.tgz" ]; then
    T=$(mktemp -d); tar -C "$T" -xzf "$BACKUP/dados.tgz" ./calivix/calivix.json; node -e "$IMPRESSAO" "$T/calivix/calivix.json"; rm -rf "$T"
  else echo "  (sem cópia: rode antes bash play/migrar-tvs.sh copia)"; fi
  echo "Calivix novo ($NOVO):"
  ssh "$UMBREL" "docker exec $NOVO node -e '$IMPRESSAO' /data/tvs/calivix.json" || echo "  (não respondeu)"
}

case "${1:-}" in
  copia)
    mkdir -p "$BACKUP"
    ssh "$UMBREL" "rm -rf /tmp/calivix-fusao && mkdir -p /tmp/calivix-fusao && docker cp $VELHO:/data /tmp/calivix-fusao/calivix && docker cp $NOVO:/data/banco.json /tmp/calivix-fusao/play-banco.json && (docker cp $NOVO:/data/go2rtc /tmp/calivix-fusao/play-go2rtc 2>/dev/null || true) && tar -C /tmp/calivix-fusao -czf /tmp/calivix-fusao.tgz . && rm -rf /tmp/calivix-fusao"
    scp -q "$UMBREL:/tmp/calivix-fusao.tgz" "$BACKUP/dados.tgz"
    ssh "$UMBREL" "rm -f /tmp/calivix-fusao.tgz"
    echo "Backup em $BACKUP/dados.tgz ($(du -h "$BACKUP/dados.tgz" | cut -f1))"
    ;;
  conferir) conferir ;;
  migrar)
    V=$(ssh "$UMBREL" "docker exec $NOVO node -p \"require('/app/package.json').version\"")
    [[ "$V" =~ ^[2-9]\. ]] || { echo "O app novo está na $V: atualize o Calivix no Umbrel para a 2.0.0 antes de migrar."; exit 1; }
    ls "$BACKUP"/dados.tgz >/dev/null 2>&1 || { echo "Faça a cópia antes (bash play/migrar-tvs.sh copia)."; exit 1; }
    N=$(ssh "$UMBREL" "docker exec $NOVO node -p \"Object.keys(JSON.parse(require('fs').readFileSync('/data/tvs/calivix.json')).tvs||{}).length\" 2>/dev/null || echo 0")
    [ "$N" = 0 ] || [ "${FORCAR:-}" = 1 ] || { echo "O app novo já tem $N TV(s) em /data/tvs. Para sobrescrever mesmo assim: FORCAR=1 bash play/migrar-tvs.sh migrar"; exit 1; }
    echo "Parando o Calivix antigo (para os dois não falarem com as mesmas TVs ao mesmo tempo)…"
    ssh "$UMBREL" "docker stop $VELHO >/dev/null && rm -rf /tmp/calivix-tvs && docker cp $VELHO:/data /tmp/calivix-tvs && docker stop $NOVO >/dev/null && docker cp /tmp/calivix-tvs/. $NOVO:/data/tvs/ && rm -rf /tmp/calivix-tvs && docker start $NOVO >/dev/null"
    echo "Dados copiados; o Calivix novo foi reiniciado. O antigo fica parado (não desinstalado)."
    sleep 5; conferir
    ;;
  mcp)
    ssh "$UMBREL" "docker exec tailscale_web_1 tailscale serve --bg --https=8471 http://127.0.0.1:8798 && docker exec tailscale_web_1 tailscale serve status | grep -A1 ':8471'"
    ;;
  *) sed -n '2,10p' "$0"; exit 1 ;;
esac
