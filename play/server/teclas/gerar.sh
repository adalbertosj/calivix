#!/bin/bash
# Compila o teclado virtual das TVs (calivix-teclas.c) para Android (ARM 32 bits, roda também nos de 64)
# e coloca em src/tvs/, de onde o servidor envia para a TV pelo ADB.
set -euo pipefail
cd "$(dirname "$0")"
NDK="${NDK:-$(ls -d "$HOME"/Library/Android/sdk/ndk/* | sort -V | tail -1)}"
"$NDK"/toolchains/llvm/prebuilt/darwin-x86_64/bin/armv7a-linux-androideabi21-clang -O2 -s -Wall -o ../src/tvs/calivix-teclas calivix-teclas.c
ls -la ../src/tvs/calivix-teclas
