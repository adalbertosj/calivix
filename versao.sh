#!/bin/bash
# O Calivix tem UM número de versão (arquivo VERSAO) e todas as partes dizem esse número: servidor, imagem
# Docker, app da loja do Umbrel, apps de Mac/Windows, iPhone/iPad, Android (box do carro) e o Calivix Remote.
# Desde a 2.0.0 o Calivix e o Calivix Play são um app só (o código fica em play/).
#
#   bash versao.sh            mostra a versão em cada parte (e se alguma está diferente)
#   bash versao.sh 2.0.1      sobe tudo para 2.0.1 (o versionCode do Android sobe 1)
set -euo pipefail
cd "$(dirname "$0")"
ATUAL="$(tr -d ' \n\r' < VERSAO)"
LOJA=umbrel/adalberto-calivix-play

mostrar() {
  printf '  %-28s %s\n' "VERSAO" "$(cat VERSAO)"
  printf '  %-28s %s\n' "servidor" "$(node -p "require('./play/server/package.json').version")"
  printf '  %-28s %s\n' "app Mac/Windows" "$(node -p "require('./play/clients/desktop/package.json').version")"
  printf '  %-28s %s\n' "app iPhone/iPad" "$(node -p "require('./play/clients/mobile/package.json').version")"
  printf '  %-28s %s\n' "app Android (box)" "$(sed -n "s/.*versionName '\(.*\)'/\1/p" play/android/app/build.gradle) ($(sed -n 's/.*versionCode \([0-9]*\).*/\1/p' play/android/app/build.gradle))"
  printf '  %-28s %s\n' "Calivix (nativo, iOS)" "$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' play/clients/ios/project.yml 2>/dev/null)"
  printf '  %-28s %s\n' "Calivix Remote" "$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' play/clients/remote/project.yml)"
  printf '  %-28s %s\n' "loja: Calivix" "$(sed -n 's/^version: "\(.*\)"/\1/p' $LOJA/umbrel-app.yml)"
  printf '  %-28s %s\n' "loja: imagem" "$(grep -o 'calivix-server:[0-9.]*' $LOJA/docker-compose.yml | cut -d: -f2 | sort -u | tr '\n' ' ')"
}

if [ $# -eq 0 ]; then mostrar; exit 0; fi
NOVA="$1"
[[ "$NOVA" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Versão inválida: $NOVA"; exit 1; }
echo "$NOVA" > VERSAO
for f in play/server/package.json play/clients/desktop/package.json play/clients/mobile/package.json; do
  node -e "const f='$f',p=require('./'+f);p.version='$NOVA';require('fs').writeFileSync(f,JSON.stringify(p,null,2)+'\n')"
done
CODIGO=$(( $(sed -n 's/.*versionCode \([0-9]*\).*/\1/p' play/android/app/build.gradle) + 1 ))
sed -i '' -E "s/versionCode [0-9]+/versionCode $CODIGO/; s/versionName '[0-9.]+'/versionName '$NOVA'/" play/android/app/build.gradle
sed -i '' -E "s/MARKETING_VERSION: \"[0-9.]+\"/MARKETING_VERSION: \"$NOVA\"/" play/clients/remote/project.yml
[ -f play/clients/ios/project.yml ] && sed -i '' -E "s/MARKETING_VERSION: \"[0-9.]+\"/MARKETING_VERSION: \"$NOVA\"/" play/clients/ios/project.yml
sed -i '' "s/^version: \"[0-9.]*\"/version: \"$NOVA\"/" $LOJA/umbrel-app.yml
sed -i '' -E "s/(calivix-server):[0-9.]+/\1:$NOVA/g" $LOJA/docker-compose.yml
echo "Versão $ATUAL → $NOVA"
mostrar
