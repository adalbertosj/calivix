#!/bin/bash
# Gera o instalador Android único do Calivix Play (box do carro, celular, tablet, TV):
# INSTALADORES/Android/Calivix-Play-<versão>.apk. Assinado com a mesma chave do Calivix Carro
# (os dois conversam na box), então as versões novas instalam por cima das antigas.
#
#   bash play/android/gerar-apk.sh
set -euo pipefail
cd "$(dirname "$0")"
RAIZ="$(cd ../.. && pwd)"
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 21 2>/dev/null || /usr/libexec/java_home -v 17 2>/dev/null || echo "/Applications/Android Studio.app/Contents/jbr/Contents/Home")}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
VERSAO="$(sed -n "s/.*versionName '\(.*\)'.*/\1/p" app/build.gradle)"
./gradlew -q assembleRelease
APK="$(find "$HOME/Library/Caches/calivix-play" -path "*outputs/apk/release/*.apk" -newer app/build.gradle | head -1)"
[ -f "$APK" ] || APK="$(find "$HOME/Library/Caches/calivix-play" -path "*outputs/apk/release/*.apk" | head -1)"
OUT="$RAIZ/INSTALADORES/Android"; mkdir -p "$OUT"
rm -f "$OUT"/Calivix-Play-[0-9]*.apk
cp "$APK" "$OUT/Calivix-Play-$VERSAO.apk"
echo "Pronto: INSTALADORES/Android/Calivix-Play-$VERSAO.apk ($(du -h "$OUT/Calivix-Play-$VERSAO.apk" | cut -f1 | tr -d ' '))"
