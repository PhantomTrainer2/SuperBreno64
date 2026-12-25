"""Descompacta .szs (Yaz0 + SARC) do RomFS para build/smo_extracted/<nome>/.

Uso: python extract_szs.py [--romfs PASTA] [--out PASTA] [--force] Mario MarioHead ...
"""

import argparse
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def yaz0_decompress(data: bytes) -> bytes:
    if data[:4] != b"Yaz0":
        return data
    size = struct.unpack_from(">I", data, 4)[0]
    out = bytearray()
    pos = 16
    while len(out) < size:
        group = data[pos]
        pos += 1
        for bit in (128, 64, 32, 16, 8, 4, 2, 1):
            if len(out) >= size:
                break
            if group & bit:
                out.append(data[pos])
                pos += 1
                continue
            first, second = data[pos], data[pos + 1]
            pos += 2
            distance = ((first & 0x0F) << 8 | second) + 1
            count = first >> 4
            if count == 0:
                count = data[pos] + 0x12
                pos += 1
            else:
                count += 2
            start = len(out) - distance
            if distance >= count:
                out += out[start : start + count]
            else:
                pattern = out[start:]
                out += (pattern * (count // distance + 1))[:count]
    return bytes(out[:size])


def sarc_files(data: bytes):
    """Devolve (nome, conteudo) de cada arquivo do SARC."""
    if data[:4] != b"SARC":
        raise ValueError("nao e um SARC")
    endian = "<" if data[6:8] == b"\xff\xfe" else ">"
    header_size, _, _, data_offset = struct.unpack_from(endian + "HHII", data, 4)
    if data[header_size : header_size + 4] != b"SFAT":
        raise ValueError("SARC sem SFAT")
    sfat_size, count = struct.unpack_from(endian + "HH", data, header_size + 4)
    nodes = header_size + sfat_size
    names = nodes + count * 16 + 8
    for i in range(count):
        _, attributes, start, end = struct.unpack_from(endian + "IIII", data, nodes + i * 16)
        name_start = names + (attributes & 0xFFFF) * 4
        name = data[name_start : data.index(b"\0", name_start)].decode("utf-8")
        yield name, data[data_offset + start : data_offset + end]


def extract(szs: Path, out_dir: Path, force: bool) -> str:
    target = out_dir / szs.stem
    # O marcador e gravado por ultimo: uma extracao interrompida e refeita
    marker = target / ".completo"
    if marker.exists() and not force and marker.stat().st_mtime >= szs.stat().st_mtime:
        return f"{szs.stem}: ja extraido"
    names = []
    for name, content in sarc_files(yaz0_decompress(szs.read_bytes())):
        path = (target / name).resolve()
        if not path.is_relative_to(target.resolve()):
            raise ValueError(f"caminho invalido no SARC: {name}")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        names.append(f"{name} ({len(content)})")
    marker.touch()
    return f"{szs.stem}: {', '.join(names)}"


def find_object_data(romfs: Path) -> Path:
    for candidate in (romfs / "ObjectData", romfs / "romfs" / "ObjectData"):
        if candidate.is_dir():
            return candidate
    raise SystemExit(f"ObjectData nao encontrado em {romfs}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="+")
    parser.add_argument("--romfs", type=Path, default=ROOT / "raw_assets" / "smo_romfs")
    parser.add_argument("--out", type=Path, default=ROOT / "build" / "smo_extracted")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    object_data = find_object_data(args.romfs)
    files = [object_data / f"{name}.szs" for name in args.names]
    missing = [f.name for f in files if not f.is_file()]
    if missing:
        raise SystemExit(f"Faltam no RomFS: {', '.join(missing)}")
    with ProcessPoolExecutor(max_workers=6) as pool:
        for line in pool.map(extract, files, [args.out] * len(files), [args.force] * len(files)):
            print(line)


if __name__ == "__main__":
    sys.exit(main())
