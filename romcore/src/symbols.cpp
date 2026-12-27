// Finds the game's functions and variables in the ROM.

#include "rom.h"

struct Function {
    u32 size; // in instructions; 0 for what is not a function
    u32 signature;
};

u32 gSymbols[SYM_COUNT];

static const u32 sOriginal[SYM_COUNT] = {
#define FUNCTION(name, address, size, signature) address,
#define VARIABLE(name, address) address,
#define POINT(name, function, offset) 0,
#define BEHAVIOR(name, offset) 0x13000000u + (offset),
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
};

static const Function sFunctions[SYM_COUNT] = {
#define FUNCTION(name, address, size, signature) { size, signature },
#define VARIABLE(name, address) { 0, 0 },
#define POINT(name, function, offset) { 0, 0 },
#define BEHAVIOR(name, offset) { 0, 0 },
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
};

/** The same as in tools/hash_rom_symbols.py: the instructions, without the addresses in them. */
static u32 sign(u32 *words, u32 count) {
    s32 high[32]; // the lui that is half of the address in each register
    memset(high, -1, sizeof(high));
    for (u32 i = 0; i < count; i++) {
        const u32 word = words[i], op = word >> 26;
        const u32 rs = word >> 21 & 31, rt = word >> 16 & 31, rd = word >> 11 & 31;
        if (op == 2 || op == 3) {
            words[i] = word & 0xFC000000;
        } else if (op == 15) {
            high[rt] = i;
        } else if (op == 0 && (word & 63) == 33 && (high[rs] >= 0 || high[rt] >= 0)) {
            high[rd] = high[rs] >= 0 ? high[rs] : high[rt];
        } else if (op == 9 || op == 13 || op >= 32) {
            if (high[rs] >= 0) {
                words[i] = word & 0xFFFF0000;
                words[high[rs]] &= 0xFFFF0000;
            }
            if (op < 40 || op == 48 || op == 52 || op == 55) {
                high[rt] = -1;
            }
        } else if (op < 16 && op != 1 && (op < 4 || op > 7)) {
            high[op == 0 ? rd : rt] = -1;
        }
    }
    u32 value = 0x811C9DC5;
    for (u32 i = 0; i < count; i++) {
        for (s32 shift = 24; shift >= 0; shift -= 8) {
            value = (value ^ (words[i] >> shift & 255)) * 0x1000193;
        }
    }
    return value;
}

bool rom_is_unchanged(Symbol function) {
    static u32 words[0x1000];
    const Function &known = sFunctions[function];
    if (gSymbols[function] == 0 || known.size == 0 || known.size > 0x1000) {
        return false;
    }
    for (u32 i = 0; i < known.size; i++) {
        words[i] = machine_peek(gSymbols[function] + i * 4);
    }
    return sign(words, known.size) == known.signature;
}

/** Where the original's cartridge has what the console sees at an address; 0 if it is not code. */
static u32 get_offset(u32 address) {
    if (address >= 0x80246000 && address < 0x80335000) {
        return address - 0x80246000 + 0x1000;
    }
    return address >= 0x80378800 && address < 0x80386800 ? address - 0x80378800 + 0xF5580 : 0;
}

static u32 read_word(const u8 *rom, u32 at) {
    return (u32) rom[at] << 24 | rom[at + 1] << 16 | rom[at + 2] << 8 | rom[at + 3];
}

/** How many of the game's functions are where the original has them, out of 100. */
static u32 count_known(const u8 *rom, u32 size) {
    static u32 words[0x1000];
    u32 known = 0, all = 0;
    for (u32 symbol = 0; symbol < SYM_COUNT; symbol++) {
        const Function &function = sFunctions[symbol];
        const u32 at = get_offset(sOriginal[symbol]);
        if (function.size == 0 || function.size > 0x1000 || at == 0 || at + function.size * 4 > size) {
            continue;
        }
        for (u32 i = 0; i < function.size; i++) {
            words[i] = read_word(rom, at + i * 4);
        }
        known += sign(words, function.size) == function.signature;
        all++;
    }
    return all != 0 ? known * 100 / all : 0;
}

/** HackerSM64 and the like carry the names of their functions, for their crash screen. */
static bool has_function_names(const u8 *rom, u32 size) {
    static const char name[] = "\0drop_and_set_mario_action";
    for (u32 i = 0; i + sizeof(name) <= size; i++) {
        if (rom[i + 1] == 'd' && memcmp(rom + i, name, sizeof(name)) == 0) {
            return true;
        }
    }
    return false;
}

/** Hacks with more areas than the original put them elsewhere: where load_area() looks for them. */
static u32 find_areas(const u8 *rom, u32 size) {
    const u32 at = get_offset(sOriginal[SYM_load_area]);
    u32 value[32] = { 0 };
    bool known[32] = { false }, indexed[32] = { false };
    for (u32 i = 0; i < 32 && at + i * 4 + 4 <= size; i++) {
        const u32 word = read_word(rom, at + i * 4);
        const u32 op = word >> 26, rs = word >> 21 & 31, rt = word >> 16 & 31, rd = word >> 11 & 31;
        const u32 low = word & 0xFFFF, added = (u32) (s16) low;
        if (op == 15) {
            value[rt] = low << 16;
            known[rt] = true;
            indexed[rt] = false;
        } else if ((op == 13 || op == 9) && known[rs]) {
            value[rt] = op == 13 ? value[rs] | low : value[rs] + added;
            known[rt] = true;
            indexed[rt] = indexed[rs];
        } else if (op == 0 && (word & 63) == 33 && (known[rs] || known[rt])) {
            value[rd] = known[rs] ? value[rs] : value[rt];
            known[rd] = indexed[rd] = true;
        } else if (op == 35 && known[rs] && indexed[rs]) {
            return value[rs] + added - 4; // gAreaData[index].unk04
        } else if (op == 0) {
            known[rd] = false;
        } else if (op == 9 || op == 13 || (op >= 32 && op < 40)) {
            known[rt] = false;
        }
    }
    return sOriginal[SYM_gAreaData];
}

// A hack made over the original's binary changes some functions and leaves the others in place;
// in one built again from source nothing is where it was
#define MIN_KNOWN 30

const char *rom_find_symbols(const u8 *rom, u32 size) {
    if (rom[0] != 0x80 || count_known(rom, size) < MIN_KNOWN) {
        return has_function_names(rom, size)
            ? "esta hackrom foi compilada de novo a partir do codigo-fonte (HackerSM64), e o jogo ainda nao sabe ler esse tipo"
            : "esta ROM nao e uma versao de Super Mario 64 que o jogo reconheca";
    }
    memcpy(gSymbols, sOriginal, sizeof(gSymbols));
    gSymbols[SYM_gAreaData] = find_areas(rom, size);
#define FUNCTION(name, address, size, signature)
#define VARIABLE(name, address)
#define POINT(name, function, offset) \
    gSymbols[SYM_##name] = gSymbols[SYM_##function] != 0 ? gSymbols[SYM_##function] + (offset) : 0;
#define BEHAVIOR(name, offset)
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
    // Where a hack that changed a function really starts it: past what it left empty, or elsewhere
    for (u32 symbol = 0; symbol < SYM_COUNT; symbol++) {
        u32 at = sFunctions[symbol].size != 0 ? get_offset(gSymbols[symbol]) : 0;
        if (at == 0) {
            continue;
        }
        for (u32 i = 0; i < 8 && read_word(rom, at) == 0; i++) {
            at += 4;
            gSymbols[symbol] += 4;
        }
        if (read_word(rom, at) >> 26 == 2) {
            gSymbols[symbol] = 0x80000000u | (read_word(rom, at) & 0x3FFFFFF) << 2;
        }
    }
    return NULL;
}
