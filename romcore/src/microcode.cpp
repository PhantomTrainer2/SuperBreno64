// Display lists: each family of microcodes has its own commands, and level_mesh.c only knows one.

#include <unordered_map>

#include "rom.h"

enum Family { FAMILY_UNKNOWN, FAMILY_F3D, FAMILY_F3DEX, FAMILY_F3DEX2, FAMILY_F3DEX3 };

static Family sFamily;
static u32 sKnownMicrocode;

/** Every microcode says its name in its data. */
static Family find_family(void) {
    const u32 at = (gMachine.microcode & 0x1FFFFFFF & ~3u), size = 0x1000;
    std::string text;
    for (u32 i = 0; i < size && at + i < RAM_SIZE; i++) {
        text.push_back((char) *ram_byte(at + i));
    }
    if (text.find("F3DEX3") != std::string::npos) {
        return FAMILY_F3DEX3;
    }
    const size_t name = text.find("RSP Gfx ucode ");
    if (name != std::string::npos) {
        // "RSP Gfx ucode F3DEX.NoN   fifo 2.08  Yoshitaka Yasumoto 1999 Nintendo."
        const size_t version = text.find_first_of("012", name + 14 + 9);
        return version != std::string::npos && text[version] == '2' ? FAMILY_F3DEX2 : FAMILY_F3DEX;
    }
    return FAMILY_F3D;
}

static Family get_family(void) {
    if (gMachine.microcode != sKnownMicrocode) {
        sKnownMicrocode = gMachine.microcode;
        sFamily = find_family();
    }
    return sFamily;
}

/** The bits of the geometry mode, from the first microcodes to the last ones. */
static u32 translate_mode(u32 bits) {
    u32 out = bits & (0x1 | 0x4 | 0x10000 | 0x20000 | 0x40000 | 0x80000);
    out |= bits & 0x200 ? 0x200000 : 0;  // smooth shading
    out |= bits & 0x1000 ? 0x200 : 0;    // culling of the front
    out |= bits & 0x2000 ? 0x400 : 0;    // and of the back
    return out;
}

static Gfx translate_old(const Gfx *command, bool extended) {
    const u32 w0 = command->words.w0, w1 = command->words.w1;
    const u32 parameter = (w0 >> 16) & 0xFF;
    const u32 unit = extended ? 2 : 10; // of the numbers of the vertices
    const auto vertices = [unit](u32 word) {
        return ((word >> 16 & 0xFF) / unit * 2) << 16 | ((word >> 8 & 0xFF) / unit * 2) << 8 | (word & 0xFF) / unit * 2;
    };
    switch (w0 >> 24) {
        case 0x01: { // matrix
            const u32 flags = (parameter & 1 ? 4 : 0) | (parameter & 2) | (parameter & 4 ? 1 : 0);
            return { { 0xDA000000u | (flags ^ 1), w1 } };
        }
        case 0x03: // lights
            if (parameter >= 0x86 && parameter <= 0x94) {
                return { { 0xDC000000u | ((parameter - 0x86) / 2 + 2) * 3 << 8 | 10, w1 } };
            }
            break;
        case 0x04: { // vertices
            const u32 first = extended ? parameter / 2 : parameter & 15;
            const u32 count = extended ? (w0 >> 10) & 63 : (parameter >> 4) + 1;
            return { { 0x01000000u | count << 12 | (first + count) << 1, w1 } };
        }
        case 0x06:
            return { { 0xDE000000u | parameter << 16, w1 } };
        case 0xB1:
            if (extended) {
                return { { 0x06000000u | vertices(w0), vertices(w1) } };
            }
            break;
        case 0xB6:
            return { { 0xD9000000u | (~translate_mode(w1) & 0xFFFFFF), 0 } };
        case 0xB7:
            return { { 0xD9FFFFFFu, translate_mode(w1) } };
        case 0xB8:
            return { { 0xDF000000u, 0 } };
        case 0xBB:
            return { { 0xD7000000u | (w0 & 0xFFFFFF), w1 } };
        case 0xBC:
            if ((w0 & 0xFF) == 2) { // how many lights
                return { { 0xDB020000u, (((w1 & 0xFFF) >> 5) - 1) * 24 } };
            }
            break;
        case 0xBD:
            return { { 0xD8000000u, 64 } };
        case 0xBF:
            return { { 0x05000000u | vertices(w1), 0 } };
        default:
            if (w0 >> 24 >= 0xE4) { // those of the RDP are always the same
                return *command;
            }
    }
    return { { 0, 0 } };
}

Gfx rom_translate(const Gfx *command) {
    if (is_literal(command)) {
        return { { 0xDF000000u, 0 } };
    }
    switch (get_family()) {
        case FAMILY_F3D:
            return translate_old(command, false);
        case FAMILY_F3DEX:
            return translate_old(command, true);
        default:
            return *command;
    }
}

/** 16 whole parts and then 16 fractions. */
void rom_read_matrix(const void *address, Mat4 out) {
    const Packed<s16> whole = { to_guest(address) };
    const Packed<u16> fraction = { to_guest(address) + 32 };
    for (s32 i = 0; i < 16; i++) {
        out[i / 4][i % 4] = is_literal(address) ? (i % 5 == 0) : whole[i] + fraction[i] / 65536.0f;
    }
}

// Textures

struct Texture {
    u64 hash;
    const u8 *bytes;
};

static std::unordered_map<u64, Texture> sByAddress; // and size
static std::unordered_map<u64, const u8 *> sByHash;

const u8 *rom_get_texture(const void *address, u32 size, u64 *hash) {
    *hash = 0;
    const u32 at = to_guest(address) & 0x1FFFFFFF;
    if (is_literal(address) || at + size > RAM_SIZE) {
        return NULL;
    }
    const u64 key = (u64) at << 32 | size;
    const auto known = sByAddress.find(key);
    if (known != sByAddress.end()) {
        *hash = known->second.hash;
        return known->second.bytes;
    }
    u8 *bytes = (u8 *) malloc(size + 4);
    u64 value = 0xCBF29CE484222325ULL; // Has to be the same as hash_bytes() in level_mesh.c
    for (u32 i = 0; i < size; i++) {
        bytes[i] = *ram_byte(at + i);
        value = (value ^ bytes[i]) * 0x100000001B3ULL;
    }
    const auto [entry, isNew] = sByHash.try_emplace(value, bytes);
    if (!isNew) {
        free(bytes);
    }
    sByAddress[key] = { value, entry->second };
    *hash = value;
    return entry->second;
}

void rom_forget_textures(void) {
    sByAddress.clear();
}
