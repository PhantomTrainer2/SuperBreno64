"""Confere se o pacote distribuivel nao leva nada da Nintendo.

    python tools/audit_package.py dist/SuperBreno64 [--rom baserom.us.z64]

Olha todos os arquivos, tambem dentro dos .zip e na lista do .pck: extensoes, assinaturas
de formatos do N64 e do Switch, o core compilado e, com --rom, pedacos da propria ROM.
O sm64ex tambem nao pode ir: o codigo dele traz textos, modelos e animacoes do jogo.
"""

import argparse
import io
import math
import re
import sys
import zipfile
from collections import Counter
from pathlib import Path

FORBIDDEN = {".z64", ".n64", ".v64", ".szs", ".sarc", ".bfres", ".bntx", ".byml", ".nsp", ".xci", ".nca", ".glb", ".gltf",
             ".scn", ".res", ".png", ".jpg", ".dds", ".ctex", ".ctexarray", ".aiff", ".m64", ".mio0", ".wav"}
MAGIC = {b"Yaz0": "Yaz0 (.szs)", b"SARC": "SARC", b"FRES    ": "BFRES", b"BNTX": "BNTX", b"glTF\x02": "GLB", b"MIO0": "MIO0",
         b"\x80\x37\x12\x40": "ROM .z64", b"\x37\x80\x40\x12": "ROM .v64", b"\x40\x12\x37\x80": "ROM .n64"}
# Onde uma imagem importada pode aparecer no .pck: so os icones proprios, em ui/
OWN_IMAGES = re.compile(rb"(cap|coin|red_coin|heart|key|star|star_empty)\.svg-")
# Arquivos do sm64ex com conteudo do jogo. As nossas alteracoes ficam em setup/core
DECOMPILED = re.compile(r"\.inc\.c$|(^|/)dialogs\.h$|(^|[/!])sm64ex[^/]*\.zip$|(^|[/!])sm64ex/")
PIECE, PIECES = 32, 300


def rom_pieces(path):
    """Trechos variados da ROM; os repetitivos aparecem em qualquer arquivo."""
    data = path.read_bytes()
    pieces = []
    step = len(data) // (PIECES * 2)
    for start in range(0x1000, len(data) - PIECE, step):
        piece = data[start:start + PIECE]
        entropy = -sum(n / PIECE * math.log2(n / PIECE) for n in Counter(piece).values())
        if entropy > 4.3:
            pieces.append(piece)
    return pieces[:PIECES]


def files_in(name, data):
    """O arquivo e, se for um .zip ou .whl, tudo o que ha dentro dele."""
    yield name, data
    if data[:4] == b"PK\x03\x04":
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            for entry in archive.infolist():
                if not entry.is_dir():
                    yield from files_in(f"{name}!{entry.filename}", archive.read(entry))


def check(name, data, pieces):
    path = Path(name.rsplit("!", 1)[-1])
    if path.suffix.lower() in FORBIDDEN:
        yield f"extensao proibida {path.suffix}"
    if DECOMPILED.search(name):
        yield "conteudo do sm64ex"
    if "libsm64_core" in path.name.lower():
        yield "core compilado"
    for magic, kind in MAGIC.items():
        if data.startswith(magic):
            yield f"assinatura de {kind}"
    if path.suffix == ".pck":
        for magic in (b"FRES    ", b"BNTX", b"glTF\x02"):
            if magic in data:
                yield f"contem {MAGIC[magic]}"
        for found in sorted(set(re.findall(rb"(?:res://)?[\w./-]+\.(?:glb|scn|ctex|ctexarray|png|dll|z64)\b", data))):
            if b"assets/smo/" in found and found.endswith((b".glb", b".png")) and b"%" not in found:
                yield f"o .pck lista {found.decode()}"
            elif found.endswith((b".ctex", b".ctexarray")) and not OWN_IMAGES.search(found):
                yield f"o .pck lista {found.decode()}"
    if path.suffix != ".exe":  # O executavel e o modelo oficial do Godot
        hits = sum(piece in data for piece in pieces)
        if hits:
            yield f"{hits} trechos da ROM"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("package", type=Path)
    parser.add_argument("--rom", type=Path)
    args = parser.parse_args()
    pieces = rom_pieces(args.rom) if args.rom else []
    count, size, problems = 0, 0, []
    for file in sorted(args.package.rglob("*")):
        if not file.is_file():
            continue
        size += file.stat().st_size
        for name, data in files_in(file.relative_to(args.package).as_posix(), file.read_bytes()):
            count += 1
            problems += [f"{name}: {problem}" for problem in check(name, data, pieces)]
    print(f"{count} arquivos conferidos, {size / 1e6:.1f} MB, {len(pieces)} trechos da ROM procurados")
    print("\n".join(problems) or "LIMPO: nada da Nintendo no pacote")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
