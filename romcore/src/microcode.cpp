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

/** The numbers of a snake go on through the commands that follow it, until one has its highest bit. */
static u32 read_snake(const Gfx *command, u32 i) {
    const u32 words[2] = { command[(i + 1) / 8].words.w0, command[(i + 1) / 8].words.w1 };
    const u32 at = (i + 1) % 8;
    return words[at / 4] >> (24 - at % 4 * 8) & 0xFF;
}

#define MAX_SNAKE 256

/** Each vertex after the third makes a triangle with the last one and one of the two before that. */
static Gfx translate_snake(const Gfx *&command, u32 &part) {
    u32 a = read_snake(command, 0) & 0x7E, b = read_snake(command, 1) & 0x7E, last = read_snake(command, 2), i = 2;
    for (; i < 2 + part && !(last & 0x80); i++) {
        const u32 next = read_snake(command, i + 1);
        (next & 1 ? a : b) = last & 0x7E;
        last = next;
    }
    part++;
    if (last & 0x80 || i >= MAX_SNAKE) {
        part = 0;
        command += (i + 1) / 8;
    }
    return { { 0x05000000u | b << 16 | a << 8 | (last & 0x7E), 0 } }; // they face the other way
}

/** The same commands as F3DEX2, except that the lights are smaller and some are new. */
static Gfx translate_new(const Gfx *&command, u32 &part) {
    const u32 w0 = command->words.w0, w1 = command->words.w1;
    switch (w0 >> 24) {
        case 0x08:
            return translate_snake(command, part);
        case 0xDB: {
            const u32 offset = w0 & 0xFFFF;
            switch (w0 >> 16 & 0xFF) {
                case 0x02: // how many lights
                    return { { 0xDB020000u, w1 / 16 * 24 } };
                case 0x0A: // the color of one
                    return { { 0xDB0A0000u | (offset / 16 * 24 + offset % 16), w1 } };
                case 0x06: // segment
                case 0x08: // fog
                    return *command;
            }
            return { { 0, 0 } };
        }
        case 0xDC: {
            const u32 size = ((w0 >> 19 & 0x1F) + 1) * 8, offset = (w0 >> 8 & 0xFF) * 8;
            if ((w0 & 0xFF) != 10) {
                return *command;
            }
            if (offset < 16) {
                return { { 0, 0 } }; // where the reflections look from
            }
            const u32 light = (offset - 16) / 16 + part, address = w1 + part * 16;
            part = (part + 1) * 16 < size ? part + 1 : 0; // several at once
            return { { 0xDC000000u | (light + 2) * 3 << 8 | 10, address } };
        }
    }
    return w0 >> 24 > 0x07 && w0 >> 24 < 0xD7 ? Gfx { { 0, 0 } } : *command;
}

Gfx rom_translate(const Gfx *&command, u32 &part) {
    if (is_literal(command)) {
        part = 0;
        return { { 0xDF000000u, 0 } };
    }
    switch (get_family()) {
        case FAMILY_F3D:
            return translate_old(command, false);
        case FAMILY_F3DEX:
            return translate_old(command, true);
        case FAMILY_F3DEX3:
            return translate_new(command, part);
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
static std::unordered_map<u64, Texture> sByPalette;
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

// The original has no textures with a palette, but the tools of the hacks make them

static struct {
    u32 image;
    u32 places[8];   // of each tile, in the memory of textures
    u32 colors[16];  // where each 16 of the palette came from
    u32 number;      // of the 16 that the small textures use
    bool isGray;     // with 8 bits of opacity
} sPalette;

void rom_watch_palette(const Gfx *command) {
    const u32 w0 = command->words.w0, w1 = command->words.w1, tile = w1 >> 24 & 7;
    switch (w0 >> 24) {
        case 0xFD:
            sPalette.image = to_guest(segmented_to_virtual((void *) (uintptr_t) w1)) & 0x1FFFFFFF;
            break;
        case 0xF5:
            sPalette.places[tile] = w0 & 0x1FF;
            if (tile == 0) {
                sPalette.number = w1 >> 20 & 15;
            }
            break;
        case 0xF0: {
            const u32 first = (sPalette.places[tile] - 0x100) / 16, count = (w1 >> 14 & 0x3FF) + 1;
            for (u32 i = 0; i * 16 < count && first + i < 16; i++) {
                sPalette.colors[first + i] = sPalette.image + i * 32;
            }
            break;
        }
        case 0xE3:
            if ((w0 & 0xFFFF) == 0x1001) {
                sPalette.isGray = (w1 & 0xC000) == 0xC000;
            }
            break;
    }
}

const u8 *rom_unpack_texture(SM64MeshMaterial *material, const void *address) {
    const u32 at = to_guest(address) & 0x1FFFFFFF, texels = material->texture_width * material->texture_height;
    const bool isSmall = material->texture_siz == 0;
    if (is_literal(address) || texels == 0 || material->texture_siz > 1 || at + (isSmall ? (texels + 1) / 2 : texels) > RAM_SIZE) {
        return NULL;
    }
    const u32 words[] = { at, texels, material->texture_siz, sPalette.number, sPalette.isGray };
    u64 key = 1ull << 63; // apart from the ones of the others
    for (u32 word : words) {
        key = key * 0x100000001B3ULL + word;
    }
    for (u32 colors : sPalette.colors) {
        key = key * 0x100000001B3ULL + colors;
    }
    material->texture_format = sPalette.isGray ? 3 : 0;
    material->texture_siz = 2;
    material->texture_size_bytes = texels * 2;
    const auto known = sByPalette.find(key);
    if (known != sByPalette.end()) {
        material->texture_id = known->second.hash;
        return known->second.bytes;
    }
    u8 *bytes = (u8 *) malloc(texels * 2);
    u64 value = 0xCBF29CE484222325ULL;
    for (u32 i = 0; i < texels; i++) {
        const u32 byte = *ram_byte(at + (isSmall ? i / 2 : i));
        const u32 color = isSmall ? sPalette.number * 16 + (byte >> (i % 2 == 0 ? 4 : 0) & 15) : byte;
        const u32 from = sPalette.colors[color / 16] + color % 16 * 2;
        for (u32 k = 0; k < 2; k++) {
            bytes[i * 2 + k] = sPalette.colors[color / 16] != 0 && from + 2 <= RAM_SIZE ? *ram_byte(from + k) : 0;
            value = (value ^ bytes[i * 2 + k]) * 0x100000001B3ULL;
        }
    }
    material->texture_id = value;
    const auto [entry, isNew] = sByHash.try_emplace(value, bytes);
    if (!isNew) {
        free(bytes);
    }
    sByPalette[key] = { value, entry->second };
    return entry->second;
}

void rom_forget_textures(void) {
    sByAddress.clear();
    sByPalette.clear();
    sPalette = {};
}
