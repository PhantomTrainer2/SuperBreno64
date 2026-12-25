#!/usr/bin/env bash
# Parte de build_gdextension.ps1 que roda no shell MINGW64. Use o .ps1.
set -euo pipefail

# O PowerShell 5.1 trata stderr redirecionado como erro
exec 2>&1

root="$(cygpath -u "$SM64_ROOT")"

if [[ "$(command -v g++)" != /mingw64/bin/g++* ]]; then
    echo "g++ do MINGW64 nao encontrado (achei: $(command -v g++ || echo nenhum))" >&2
    exit 1
fi

cd "$root/gdextension"
args=(platform=windows use_mingw=yes arch=x86_64 "target=$SM64_TARGET" "-j$SM64_JOBS")
if [[ "${SM64_CLEAN:-0}" == 1 ]]; then
    "$root/.venv/Scripts/scons.exe" "${args[@]}" --clean
fi
"$root/.venv/Scripts/scons.exe" "${args[@]}"
