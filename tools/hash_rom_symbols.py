"""Writes the size and the signature of each function in romcore/src/symbols.inc.

hash_rom_symbols.py <baserom.us.z64>

The signature has the instructions of the function without the addresses in them, so that it is
the same wherever a hack puts it. romcore/src/symbols.cpp makes the same ones. The sizes stay as
they are in the file, unless a line has none: then it goes until the next function of the file
or, with "jr $ra", its end.
"""

import re
import struct
import sys
from pathlib import Path

SYMBOLS = Path(__file__).resolve().parent.parent / "romcore" / "src" / "symbols.inc"
# Where the console has each part of the original ROM: address, offset, size
SEGMENTS = [(0x80246000, 0x1000, 0xEF000), (0x80378800, 0xF5580, 0xE000), (0x8016F000, 0x21F4C0, 0x10000)]


def sign(words):
    """FNV-1a of the instructions, without the addresses."""
    words = list(words)
    high = {}  # register -> the lui that is half of an address in it
    for i, word in enumerate(words):
        op, rs, rt, rd = word >> 26, word >> 21 & 31, word >> 16 & 31, word >> 11 & 31
        if op in (2, 3):
            words[i] = word & 0xFC000000
        elif op == 15:
            high[rt] = i
        elif op == 0 and word & 63 == 33 and (rs in high or rt in high):  # an index
            high[rd] = high[rs] if rs in high else high[rt]
        elif op in (9, 13) or op >= 32:
            if rs in high:
                words[i] = word & 0xFFFF0000
                words[high[rs]] &= 0xFFFF0000
            if op < 40 or op in (48, 52, 55):
                high.pop(rt, None)
        elif op < 16 and op not in (1, 4, 5, 6, 7):
            high.pop(rd if op == 0 else rt, None)
    value = 0x811C9DC5
    for word in words:
        for shift in (24, 16, 8, 0):
            value = ((value ^ (word >> shift & 255)) * 0x1000193) & 0xFFFFFFFF
    return value


def main():
    rom = Path(sys.argv[1]).read_bytes()

    def read(address, count):
        for start, offset, size in SEGMENTS:
            if start <= address < start + size:
                at = offset + address - start
                return struct.unpack(">%dI" % count, rom[at : at + count * 4])
        sys.exit("0x%08X nao esta em nenhum segmento" % address)

    text = SYMBOLS.read_text()
    starts = sorted(int(a, 16) for a in re.findall(r"^FUNCTION\(\w+, (0x\w+)", text, re.M))

    def rewrite(match):
        name, address, size = match.group(1), int(match.group(2), 16), match.group(3)
        if size is None:
            following = [a for a in starts if a > address] + [address + 0x4000]
            words = read(address, (min(following[0], address + 0x4000) - address) // 4)
            size = next((i + 2 for i, w in enumerate(words) if w == 0x03E00008), len(words))
        size = int(size)
        if size == 0:  # not worth a signature: the menus, only known by where they are
            return match.group(0)
        return "FUNCTION(%s, 0x%08X, %d, 0x%08X)" % (name, address, size, sign(read(address, size)))

    text = re.sub(r"^FUNCTION\((\w+), (0x\w+)(?:, (\d+), 0x\w+)?\)", rewrite, text, flags=re.M)
    SYMBOLS.write_text(text, newline="\n")


if __name__ == "__main__":
    main()
