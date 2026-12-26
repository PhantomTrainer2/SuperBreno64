#!/usr/bin/env bash
# Parte de build_game_data.ps1 que roda no shell MINGW64.
set -euo pipefail
exec 2>&1

if [[ "$(command -v gcc)" != /mingw64/bin/gcc* ]]; then
    echo "gcc do MINGW64 nao encontrado (achei: $(command -v gcc || echo nenhum))"
    exit 1
fi
cd "$(cygpath -u "$SM64_SOURCE")"
export PYTHONUNBUFFERED=1 # Para a extracao da ROM aparecer no registro enquanto anda
make HEADLESS_DLL=1 VERSION=us BRIDGE_INCLUDE_DIR=../include -j"$(nproc)"
strip build/us_headless/libsm64_core.dll
