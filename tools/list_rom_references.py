"""Writes romcore/src/references.inc: which functions of the original use each variable, and how.

list_rom_references.py <baserom.us.z64> [names.json]

A hack that was built again from source has everything in other places, but its functions still
use the same variables. romcore/src/recompiled.cpp has the other side of this: it finds a variable
by the functions that share it. names.json has {address: name} of the functions to look at;
without it they are the ones the file already has.
"""

import json
import re
import struct
import sys
from collections import defaultdict
from pathlib import Path

from hash_rom_symbols import SEGMENTS, SYMBOLS, sign

REFERENCES = SYMBOLS.with_name("references.inc")
MAX_USERS = 12  # for each variable: those that use the fewest others
# Variables that are structs, found by all of their fields together
STRUCTS = {"gMarioStates": 0xC8, "gHudDisplay": 14, "gLakituState": 0xC0, "sWarpDest": 8}
# Fields that are not in the same place in every version, by the variable that points to them
FIELDS = {"gCurrentArea": [0x14, 0x24]}
# Zeros this library has its own of
IGNORED = {"gVec3fZero", "gVec3sZero"}
WIDTHS = {32: 1, 33: 2, 34: 4, 35: 4, 36: 1, 37: 2, 38: 4, 40: 1, 41: 2, 42: 4, 43: 4, 46: 4,
          49: 4, 53: 8, 55: 8, 57: 4, 61: 8, 63: 8}
KIND = {0: 1, 1: 2, 2: 4, 4: 8, 8: 16}
INSIDE = 5  # shift of the kind, when there is an index


def references(words):
    """(address, kind, instruction) of each use; the address is (address, offset) through a pointer."""
    registers = {}
    out = []

    def step(i, word):
        op, rs, rt, rd = word >> 26, word >> 21 & 31, word >> 16 & 31, word >> 11 & 31
        low = word & 0xFFFF
        signed = low - 0x10000 if low & 0x8000 else low
        known = registers.get(rs)
        if op == 15:
            registers[rt] = ("address", low << 16, False, False)
        elif op in (9, 13):
            if known and known[0] == "address":
                address = (known[1] + signed if op == 9 else known[1] | low) & 0xFFFFFFFF
                if not known[2]:
                    out.append((address, KIND[0] << (INSIDE if known[3] else 0), i))
                registers[rt] = ("address", address, True, known[3])
            elif known and op == 9 and signed == 0:
                registers[rt] = known
            else:
                registers.pop(rt, None)
        elif op in WIDTHS:
            loaded = None
            if known:
                kind = KIND[WIDTHS[op]] << (INSIDE if known[3] else 0)
                if known[0] == "address":
                    address = (known[1] + signed) & 0xFFFFFFFF
                    out.append((address, kind, i))
                    if op == 35 and not known[3]:
                        loaded = ("pointer", address, False, False)
                else:
                    out.append(((known[1], signed), kind, i))
            if op < 40 or op == 55:
                registers.pop(rt, None)
                if loaded:
                    registers[rt] = loaded
        elif op == 0:
            function = word & 63
            a, b = registers.get(rs), registers.get(rt)
            result = None
            if function in (33, 37, 45):
                if rt == 0:
                    result = a
                elif rs == 0:
                    result = b
                elif function == 33:
                    base = a if a and a[0] == "address" else b
                    if base and base[0] == "address":
                        result = base[:3] + (True,)
            if rd:
                registers.pop(rd, None)
                if result:
                    registers[rd] = result
        elif op in (8, 10, 11, 12, 14):
            registers.pop(rt, None)

    call = False
    for i, word in enumerate(words):
        step(i, word)
        if call:  # what a call may change; its delay slot still runs before
            for register in [*range(2, 16), 24, 25]:
                registers.pop(register, None)
        call = word >> 26 == 3 or (word >> 26 == 0 and word & 63 == 9)
    return out


def main():
    rom = Path(sys.argv[1]).read_bytes()

    def read(start, end):
        for base, offset, size in SEGMENTS:
            if base <= start and end <= base + size:
                return struct.unpack(">%dI" % ((end - start) // 4), rom[offset + start - base : offset + end - base])
        return None

    symbols = SYMBOLS.read_text()
    variables = {n: int(a, 16) for n, a in re.findall(r"^VARIABLE\((\w+), (\w+)\)", symbols, re.M)}
    if len(sys.argv) > 2:
        names = {int(a, 16): n for a, n in json.loads(Path(sys.argv[2]).read_text()).items()}
    else:
        names = {int(a, 16): n for n, a in re.findall(r"^USER\((\w+), (\w+)", REFERENCES.read_text(), re.M)}
    names.update({int(a, 16): n for n, a in re.findall(r"^FUNCTION\((\w+), (\w+)", symbols, re.M)})

    # The end of each function: where it returns for the last time before the next one that is known
    starts = sorted(names)
    functions, users, code = {}, defaultdict(lambda: defaultdict(dict)), {}
    for start, following in zip(starts, starts[1:] + [starts[-1] + 0x1000]):
        words = read(start, min(following, start + 0x4000))
        if words is None:
            continue
        ends = [i + 2 for i, word in enumerate(words) if word == 0x03E00008]
        if len(sys.argv) <= 2:
            known = re.search(r"^USER\(%s, \w+, (\d+)" % names[start], REFERENCES.read_text(), re.M)
            words = words[: int(known.group(1))] if known else words
        elif ends:
            words = words[: ends[-1]]
        code[names[start]] = (start, words)
        functions[names[start]] = references(words)
        for address, kind, i in functions[names[start]]:
            entry = users[address][names[start]]
            entry["kinds"] = entry.get("kinds", 0) | kind
            entry.setdefault("instruction", i)
    counts = {n: len({a for a, _, _ in found}) for n, found in functions.items()}
    # Without all of the names these two would only count what the file has
    popularity = {}
    if len(sys.argv) <= 2:
        written = REFERENCES.read_text()
        counts.update({n: int(c) for n, c in re.findall(r"^USER\((\w+), .*, (\d+)\)", written, re.M)})
        popularity = {(n, int(o, 16), w): int(c)
                      for n, o, w, c in re.findall(r"^TARGET\((\w+), (\w+), (\w+), (\d+)\)", written, re.M)}

    targets = []
    for name, address in variables.items():
        if name in IGNORED:
            continue
        for offset in range(STRUCTS.get(name, 1)):
            targets.append((name, offset, "SELF", users.get(address + offset)))
        for offset in FIELDS.get(name, []):
            targets.append((name, offset, "THROUGH", users.get((address, offset))))
    lines, used = [], []
    for name, offset, way, found in targets:
        if not found:
            if name not in STRUCTS:
                print("ninguem usa %s+0x%X (%s)" % (name, offset, way))
            continue
        lines.append("TARGET(%s, 0x%X, %s, %d)" % (name, offset, way, popularity.get((name, offset, way), len(found))))
        for user in sorted(found, key=lambda n: (counts[n], n))[:MAX_USERS]:
            if user not in used:
                used.append(user)
            lines.append("USE(%s, 0x%X, %d)" % (user, found[user]["kinds"], found[user]["instruction"]))
    head = ["// Which functions of the original US ROM use each variable, for recompiled.cpp to find them",
            "// in a hack that was built from source. Made by tools/list_rom_references.py.",
            "// USER: address, instructions, signature and how many addresses it uses in all.",
            "// TARGET: offset, whether through a pointer, and by how many functions. USE: how, and where."]
    for user in sorted(used):
        start, words = code[user]
        head.append("USER(%s, 0x%08X, %d, 0x%08X, %d)" % (user, start, len(words), sign(words), counts[user]))
    REFERENCES.write_text("\n".join(head + lines) + "\n", newline="\n")
    print("%d variaveis e campos, %d funcoes" % (sum(l.startswith("TARGET") for l in lines), len(used)))


main()
