"""Writes romcore/src/behaviors.inc: how to recognize the script of each kind of object.

list_rom_behaviors.py <baserom.us.z64> [names.json]

A hack that was built again from source has the scripts elsewhere, and some of them changed.
romcore/src/scripts.cpp matches them by the functions they call, their commands and their order.
names.json has {address: name} of the functions; without it they are the ones the file already has.
"""

import json
import re
import struct
import sys
from pathlib import Path

from hash_rom_symbols import SYMBOLS

BEHAVIORS = SYMBOLS.with_name("behaviors.inc")
SEGMENT = 0x219E00  # where the original ROM has segment 0x13, as it is
# Words of each command, if not 1; and those after which another script starts
LENGTHS = {0x02: 2, 0x04: 2, 0x0C: 2, 0x13: 2, 0x14: 2, 0x15: 2, 0x16: 2, 0x17: 2, 0x1C: 3, 0x23: 2, 0x27: 2, 0x29: 3,
           0x2A: 2, 0x2B: 3, 0x2C: 3, 0x2E: 2, 0x2F: 2, 0x30: 5, 0x31: 2, 0x33: 2, 0x36: 2, 0x37: 2}
LAST = {0x03, 0x04, 0x09, 0x0A, 0x1D}
CALL_NATIVE = 0x0C
MAX_COMMANDS = 60


def hash_bytes(values):
    result = 0x811C9DC5
    for value in values:
        result = ((result ^ value) * 0x1000193) & 0xFFFFFFFF
    return result


def main():
    rom = Path(sys.argv[1]).read_bytes()
    behaviors = [(n, int(o, 16)) for n, o in re.findall(r"^BEHAVIOR\((\w+), (\w+)\)", SYMBOLS.read_text(), re.M)]
    if len(sys.argv) > 2:
        names = {int(a, 16): n for a, n in json.loads(Path(sys.argv[2]).read_text()).items()}
    else:
        names = {int(a, 16): n for n, a in re.findall(r"^NATIVE\((\w+), (\w+)\)", BEHAVIORS.read_text(), re.M)}
    lines, used, unknown = [], {}, set()
    for name, offset in sorted(behaviors, key=lambda b: b[1]):
        at, opcodes, calls = SEGMENT + offset, [], []
        for _ in range(MAX_COMMANDS):
            word, argument = struct.unpack_from(">2I", rom, at)
            opcode = word >> 24
            if opcode > 0x37:
                sys.exit("%s nao parece um script" % name)
            opcodes.append(opcode)
            if opcode == CALL_NATIVE:
                if argument in names:
                    used[argument] = names[argument]
                    calls.append(names[argument])
                else:
                    unknown.add(argument)
            if opcode in LAST:
                break
            at += 4 * LENGTHS.get(opcode, 1)
        if opcodes[0] != 0:  # only a part of others, or nothing at all
            continue
        lines.append("SCRIPT(%s, %d, 0x%08X)" % (name, len(opcodes), hash_bytes(opcodes)))
        lines += ["CALLS(%s)" % call for call in dict.fromkeys(calls)]
    head = ["// What the script of each object of the original US ROM does, in order, for scripts.cpp to find",
            "// them in a hack that was built from source. Made by tools/list_rom_behaviors.py.",
            "// SCRIPT: commands, and a signature of which. CALLS: the functions of the game it calls."]
    head += ["NATIVE(%s, 0x%08X)" % (n, a) for a, n in sorted(used.items())]
    BEHAVIORS.write_text("\n".join(head + lines) + "\n", newline="\n")
    print("%d scripts, %d funcoes, %d sem nome" % (sum(l.startswith("SCRIPT") for l in lines), len(used), len(unknown)))


main()
