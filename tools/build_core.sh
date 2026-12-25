#!/usr/bin/env bash
# Parte de build_core.ps1 que roda no shell MINGW64. Use o .ps1.
set -euo pipefail

# O PowerShell 5.1 trata stderr redirecionado como erro
exec 2>&1

root="$(cygpath -u "$SM64_ROOT")"
out="$root/build/core"

if [[ "$(command -v gcc)" != /mingw64/bin/gcc* ]]; then
    echo "gcc do MINGW64 nao encontrado (achei: $(command -v gcc || echo nenhum))" >&2
    exit 1
fi

cd "$root/vendor/sm64ex"
if [[ "${SM64_CLEAN:-0}" == 1 ]]; then
    rm -rf build/us_headless
fi
make HEADLESS_DLL=1 VERSION=us -j"${SM64_JOBS:-4}"

mkdir -p "$out"
cp build/us_headless/libsm64_core.dll build/us_headless/libsm64_core.dll.a "$out/"
gcc -std=c11 -O2 -Wall -Wextra -I "$root/gdextension/include" \
    -o "$out/test_bridge.exe" "$root/tools/test_bridge.c" -static
