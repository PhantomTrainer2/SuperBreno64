#!/usr/bin/env bash
# Compila o motor que roda a propria ROM (romcore/) em libsm64_rom.dll, com a mesma API do core,
# e o teste que o compara com o sm64ex. No shell MINGW64, com o core ja compilado por build_core.ps1.
set -euo pipefail
exec 2>&1
cd "$(dirname "$0")/.."
out=build/romcore
mkdir -p $out/gen $out/obj
"${PYTHON:-.venv/Scripts/python.exe}" -I tools/adapt_headless.py vendor/sm64ex $out/gen

includes="-I romcore/src -I $out/gen -I gdextension/include -I vendor/sm64ex/build/us_headless/include"
compile() {
    local name=$(basename "${1%.*}")
    case $1 in
        *.c) gcc -std=gnu11 -O3 -msse4.1 -Wall -Wextra -c "$1" -o $out/obj/$name.o ;;
        # What comes from C is not meant to be this strict. The memory of the ROM has every type
        *) g++ -std=gnu++20 -O2 -fpermissive -w -fno-strict-aliasing -DSM64_BRIDGE_BUILD $includes -c "$1" -o $out/obj/$name.o ;;
    esac
}
export -f compile
export out includes
printf '%s\n' romcore/src/*.c romcore/src/*.cpp $out/gen/*.cpp | xargs -P 4 -I{} bash -c 'compile {}'
g++ -shared -static -s -o $out/libsm64_rom.dll $(printf "$out/obj/%s.o " $(ls romcore/src/*.c romcore/src/*.cpp $out/gen/*.cpp | xargs -n1 basename | sed 's/\.[a-z]*$//'))
gcc -std=gnu11 -O2 -msse4.1 -Wall -Wextra -I gdextension/include -o $out/compare_engines.exe \
    tools/compare_engines.c romcore/src/{machine,cpu,io,rsp}.c -lm -static
ls -la $out/libsm64_rom.dll
