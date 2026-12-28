// Hacks that were built again from the source of the game, such as those made with HackerSM64:
// nothing is where the original has it. The functions are found by the names that these ROMs carry
// for their crash screen or, without them, by what they do; the variables, by which functions use
// them (references.inc has that of the original).

#include <algorithm>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "recompiled.h"

#undef min
#undef max

enum { SELF, THROUGH };

struct User {
    const char *name;
    u32 address, size, signature, count;
};

enum UserId {
#define USER(name, address, size, signature, count) USER_##name,
#define TARGET(variable, offset, way, count)
#define USE(user, kinds, instruction)
#include "references.inc"
#undef USER
#undef TARGET
#undef USE
    USER_COUNT
};

static const User sUsers[] = {
#define USER(name, address, size, signature, count) { #name, address, size, signature, count },
#define TARGET(variable, offset, way, count)
#define USE(user, kinds, instruction)
#include "references.inc"
#undef USER
#undef TARGET
#undef USE
};

struct Line {
    bool isTarget;
    u16 a, b, c, d;
};

static const Line sLines[] = {
#define USER(name, address, size, signature, count)
#define TARGET(variable, offset, way, count) { true, SYM_##variable, offset, way, count },
#define USE(user, kinds, instruction) { false, USER_##user, kinds, instruction, 0 },
#include "references.inc"
#undef USER
#undef TARGET
#undef USE
};

// Code

#define MENU_CODE 0x80700000u // loaded over other things, after all the rest
#define JUMP_BACK 0x03E00008u

struct Function {
    std::string name;
    u32 start, end;
    bool isWhole; // not a part of it, nor a copy with other parameters, that the compiler made
};

static std::vector<Function> sCode; // by address
static std::unordered_map<std::string, std::vector<u32>> sByName; // places in sCode
static bool sByContents;

static u32 read_word(const u8 *rom, u32 at) {
    return (u32) rom[at] << 24 | rom[at + 1] << 16 | rom[at + 2] << 8 | rom[at + 3];
}

static bool is_code_address(u32 address) {
    return address >= 0x80000400u && address < 0x80000000u + RAM_SIZE;
}

/** Where the list of functions starts: address, place of the name, its length and a line, by address. */
static u32 find_names(const u8 *rom, u32 size) {
    const u32 enough = 64;
    for (u32 at = 0; at + enough * 16 <= size; at += 4) {
        if (rom[at] != 0x80 || read_word(rom, at + 4) != 0) {
            continue;
        }
        u32 i = 1;
        for (; i < enough; i++) {
            const u32 entry = at + i * 16, before = entry - 16;
            const u32 length = read_word(rom, before + 8);
            if (length == 0 || length > 200 || !is_code_address(read_word(rom, entry))
                || read_word(rom, entry) < read_word(rom, before)
                || read_word(rom, entry + 4) != ((read_word(rom, before + 4) + length + 4) & ~3u)) {
                break;
            }
        }
        if (i == enough) {
            return at;
        }
    }
    return 0;
}

static void index_names(void) {
    sByName.clear();
    for (u32 i = 0; i < sCode.size(); i++) {
        sByName[sCode[i].name].push_back(i);
    }
}

bool recompiled_read_names(const u8 *rom, u32 size) {
    sCode.clear();
    sByContents = false;
    const u32 table = find_names(rom, size);
    if (table == 0) {
        return false;
    }
    u32 count = 0;
    while (table + count * 16 + 16 <= size && is_code_address(read_word(rom, table + count * 16))
           && (count == 0 || read_word(rom, table + count * 16) >= read_word(rom, table + count * 16 - 16))) {
        count++;
    }
    const u32 names = table + count * 16;
    for (u32 i = 0; i < count; i++) {
        const u32 entry = table + i * 16;
        const u32 at = names + read_word(rom, entry + 4), length = read_word(rom, entry + 8);
        if (length > 200 || at + length > size) {
            continue;
        }
        std::string name((const char *) rom + at, length);
        const size_t suffix = name.find('.'); // of what the compiler did to it
        const u32 start = read_word(rom, entry);
        sCode.push_back({ name.substr(0, suffix), start, start, suffix == std::string::npos });
    }
    for (u32 i = 0; i + 1 < sCode.size(); i++) {
        for (u32 next = i + 1; next < sCode.size() && sCode[i].end == sCode[i].start; next++) {
            sCode[i].end = std::min(sCode[next].start, sCode[i].start + 0x8000);
        }
    }
    index_names();
    return true;
}

u32 recompiled_find_function(const char *name) {
    const auto found = sByName.find(name);
    if (found != sByName.end()) {
        for (u32 i : found->second) {
            if (sCode[i].isWhole) {
                return sCode[i].start;
            }
        }
    }
    return 0;
}

const char *recompiled_name_of(u32 address) {
    const auto after = std::upper_bound(sCode.begin(), sCode.end(), address,
                                        [](u32 value, const Function &function) { return value < function.start; });
    for (auto it = after; it != sCode.begin() && (it - 1)->start == address; it--) {
        if ((it - 1)->isWhole) {
            return (it - 1)->name.c_str();
        }
    }
    return NULL;
}

// Hacks without the names, but whose functions the same compiler made: each is what the original
// has, somewhere else

template <class Read> static u32 find_contents(u32 count, const Read &read, u32 base) {
    struct Wanted {
        const char *name;
        u32 size, signature;
    };
    std::vector<Wanted> wanted;
#define FUNCTION(name, address, size, signature) \
    if (size > 8) { \
        wanted.push_back({ #name, size, signature }); \
    }
#define VARIABLE(name, address)
#define POINT(name, function, offset)
#define BEHAVIOR(name, offset)
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
    for (const User &user : sUsers) {
        if (user.size > 8) {
            wanted.push_back({ user.name, user.size, user.signature });
        }
    }
    std::vector<bool> found(wanted.size());
    std::vector<u32> words;
    sCode.clear();
    for (u32 i = 2; i + 8 < count; i++) {
        // A function starts after the end of another, and what fills the space between them
        if (read(i - 2) != 0x03E00008 && !(read(i - 1) == 0 && !sCode.empty() && sCode.back().end == base + (i - 1) * 4)) {
            continue;
        }
        u32 start = i;
        while (start + 8 < count && read(start) == 0) {
            start++;
        }
        for (u32 w = 0; w < wanted.size(); w++) {
            const u32 size = wanted[w].size;
            if (found[w] || start + size > count) {
                continue;
            }
            words.resize(size);
            for (u32 j = 0; j < size; j++) {
                words[j] = read(start + j);
            }
            if (rom_sign(words.data(), size) == wanted[w].signature) {
                found[w] = true;
                sCode.push_back({ wanted[w].name, base + start * 4, base + (start + size) * 4, true });
            }
        }
    }
    std::stable_sort(sCode.begin(), sCode.end(), [](const Function &a, const Function &b) { return a.start < b.start; });
    sByContents = true;
    index_names();
    return sCode.size() * 100 / wanted.size();
}

u32 recompiled_count_contents(const u8 *rom, u32 size) {
    const u32 most = 0x200000; // the code comes first
    return find_contents(std::min(size, most) / 4, [rom](u32 i) { return read_word(rom, i * 4); }, 0);
}

static void find_loaded_contents(void) {
    find_contents(RAM_SIZE / 4, [](u32 i) { return machine_peek(0x80000000u + i * 4); }, 0x80000000u);
}

// What the code refers to

struct Reference {
    u64 key; // an address or, through a pointer in one, that and the offset
    u16 kinds, instruction;
};

#define KEY_THROUGH (1ull << 63)
#define ADDRESS_KIND 1 // its address is taken; then 1, 2, 4 and 8 bytes; and all of them, with an index
#define INDEXED 5

static u32 get_access_kind(u32 op) {
    switch (op) {
        case 32: case 36: case 40:
            return 2;
        case 33: case 37: case 41:
            return 4;
        case 34: case 35: case 38: case 42: case 43: case 46: case 49: case 57:
            return 8;
        case 53: case 55: case 61: case 63:
            return 16;
    }
    return 0;
}

/** The same as in tools/list_rom_references.py. */
static std::vector<Reference> read_references(u32 start, u32 end, u32 globals) {
    struct Known {
        enum { NOTHING, ADDRESS, POINTER } what;
        u32 value;
        bool isWhole, isIndexed;
    } registers[32] = {};
    std::vector<Reference> out;
    if (globals != 0) {
        registers[28] = { Known::ADDRESS, globals, false, false };
    }
    bool call = false;
    for (u32 at = start; at < end; at += 4) {
        const u32 word = machine_peek(at), op = word >> 26, rs = word >> 21 & 31, rt = word >> 16 & 31, rd = word >> 11 & 31;
        const u32 low = word & 0xFFFF, added = (u32) (s16) low;
        const u16 i = (at - start) / 4;
        const Known known = registers[rs];
        const u32 access = get_access_kind(op);
        if (op == 15) {
            registers[rt] = { Known::ADDRESS, low << 16, false, false };
        } else if (op == 9 || op == 13) {
            registers[rt] = {};
            if (known.what == Known::ADDRESS) {
                const u32 address = op == 9 ? known.value + added : known.value | low;
                if (!known.isWhole) {
                    out.push_back({ address, (u16) (ADDRESS_KIND << (known.isIndexed ? INDEXED : 0)), i });
                }
                registers[rt] = { Known::ADDRESS, address, true, known.isIndexed };
            } else if (op == 9 && added == 0) {
                registers[rt] = known;
            }
        } else if (access != 0) {
            Known loaded = {};
            if (known.what != Known::NOTHING) {
                const u16 kinds = access << (known.isIndexed ? INDEXED : 0);
                if (known.what == Known::ADDRESS) {
                    const u32 address = known.value + added;
                    out.push_back({ address, kinds, i });
                    if (op == 35 && !known.isIndexed) {
                        loaded = { Known::POINTER, address, false, false };
                    }
                } else {
                    out.push_back({ KEY_THROUGH | (u64) low << 32 | known.value, kinds, i });
                }
            }
            if (op < 40 || op == 55) {
                registers[rt] = loaded;
            }
        } else if (op == 0) {
            const u32 function = word & 63;
            const Known other = registers[rt];
            Known result = {};
            if (function == 33 || function == 37 || function == 45) {
                if (rt == 0) {
                    result = known;
                } else if (rs == 0) {
                    result = other;
                } else if (function == 33) {
                    const Known &base = known.what == Known::ADDRESS ? known : other;
                    if (base.what == Known::ADDRESS) {
                        result = base;
                        result.isIndexed = true;
                    }
                }
            }
            if (rd != 0) {
                registers[rd] = result;
            }
        } else if (op == 8 || (op >= 10 && op <= 14)) {
            registers[rt] = {};
        }
        registers[0] = {};
        if (call) { // what a call may change; its delay slot still runs before
            for (u32 r = 2; r < 16; r++) {
                registers[r] = {};
            }
            registers[24] = registers[25] = {};
        }
        call = op == 3 || (op == 0 && (word & 63) == 9);
    }
    return out;
}

// Variables

#define MAX_USERS 12
#define MIN_SCORE 0.12f

struct Candidate {
    float score;
    u32 target; // line of it
    u64 key;
    u16 kinds;
};

static u8 sWidths[SYM_COUNT];
static u32 sMenuCode; // what the menu had where the names say, when its variables were looked for
static u32 sMenuShift; // how far from their names the functions of the menus are
static bool sIsAscii; // the texts, instead of having the characters of the game
static std::unordered_map<u32, u32> sThrough; // offsets, by variable << 16 | offset in the original

u32 rom_width_of(Symbol variable, u32 usual) {
    return sWidths[variable] != 0 ? sWidths[variable] : usual;
}

static u32 get_globals(void) {
    // Some have their smaller variables around a register that never changes
    const u32 globals = gMachine.r[28];
    return is_code_address(globals) && globals % 16 == 0 ? globals : 0;
}

/** From the most certain to the least. Only for the variables that are asked for. */
template <class Wanted> static std::vector<Candidate> find_candidates(const Wanted &wanted) {
    const u32 lines = sizeof(sLines) / sizeof(sLines[0]), globals = get_globals();
    std::vector<std::unordered_map<u64, Reference>> uses(USER_COUNT);
    std::vector<bool> isKnown(USER_COUNT);
    std::unordered_map<u64, u32> popularity;
    // Every function counts for how popular an address is
    std::unordered_map<std::string, u32> ids;
    for (u32 i = 0; i < USER_COUNT; i++) {
        ids[sUsers[i].name] = i;
    }
    for (const auto &[name, places] : sByName) {
        std::unordered_set<u64> seen;
        const auto id = ids.find(name);
        for (u32 place : places) {
            const Function &function = sCode[place];
            if (function.end <= function.start || machine_peek(function.start) == 0) {
                continue;
            }
            const u32 shift = function.start >= MENU_CODE ? sMenuShift : 0;
            for (const Reference &reference : read_references(function.start - shift, function.end - shift, globals)) {
                seen.insert(reference.key);
                if (id != ids.end()) {
                    Reference &use = uses[id->second].try_emplace(reference.key, Reference { reference.key, 0, reference.instruction }).first->second;
                    use.kinds |= reference.kinds;
                    isKnown[id->second] = true;
                }
            }
        }
        for (u64 key : seen) {
            popularity[key]++;
        }
    }
    std::vector<Candidate> candidates;
    for (u32 i = 0; i < lines; i++) {
        const Line &target = sLines[i];
        if (!target.isTarget || !wanted((Symbol) target.a)) {
            continue;
        }
        std::unordered_map<u64, std::pair<float, u16>> scores;
        float all = 0.0f;
        const bool isTable = target.a >= SYM_seg2_dialog_table && target.a <= SYM_seg2_act_name_table;
        for (u32 j = i + 1; j < lines && !sLines[j].isTarget; j++) {
            const Line &use = sLines[j];
            if (!isKnown[use.a]) {
                continue;
            }
            const float weight = 1.0f / (1.0f + logf(1.0f + sUsers[use.a].count));
            all += weight;
            for (const auto &[key, reference] : uses[use.a]) {
                const bool isThrough = (key & KEY_THROUGH) != 0;
                if (isThrough != (target.c == THROUGH) || (!isThrough && key >> 24 != (isTable ? 2 : 0x80))
                    || (sByContents && reference.instruction != use.c)) {
                    continue;
                }
                auto &score = scores[key];
                score.first += reference.kinds & use.b ? weight : weight * 0.4f;
                score.second |= reference.kinds;
            }
        }
        for (const auto &[key, score] : scores) {
            const float popular = fabsf(logf((popularity[key] + 1.0f) / (target.d + 1.0f)));
            candidates.push_back({ score.first / all / (1.0f + 0.35f * popular), i, key, score.second });
        }
    }
    std::sort(candidates.begin(), candidates.end(), [](const Candidate &a, const Candidate &b) {
        const s32 x = lrintf(a.score * 100000.0f), y = lrintf(b.score * 100000.0f);
        return x != y ? x > y : a.target != b.target ? a.target < b.target : a.key < b.key;
    });
    return candidates;
}

static bool is_struct(Symbol variable) {
    return variable == SYM_gMarioStates || variable == SYM_gHudDisplay || variable == SYM_gLakituState || variable == SYM_sWarpDest;
}

template <class Wanted> static void find_variables(const Wanted &wanted) {
    const std::vector<Candidate> candidates = find_candidates(wanted);
    std::unordered_set<u32> given; // targets
    std::unordered_set<u64> taken; // addresses
    std::unordered_map<u32, std::unordered_map<u32, float>> bases;
    for (const Candidate &candidate : candidates) {
        const Line &target = sLines[candidate.target];
        const Symbol variable = (Symbol) target.a;
        if (target.c == THROUGH || candidate.score < MIN_SCORE || given.count(candidate.target) || taken.count(candidate.key)) {
            continue;
        }
        given.insert(candidate.target);
        taken.insert(candidate.key);
        if (is_struct(variable)) {
            bases[variable][(u32) candidate.key - target.b] += candidate.score;
        } else {
            gSymbols[variable] = (u32) candidate.key;
            const u32 kinds = candidate.kinds | candidate.kinds >> INDEXED;
            sWidths[variable] = kinds & 8 ? 4 : kinds & 4 ? 2 : kinds & 2 ? 1 : 0;
        }
    }
    for (const auto &[variable, votes] : bases) {
        gSymbols[variable] = std::max_element(votes.begin(), votes.end(), [](const auto &a, const auto &b) {
            return a.second != b.second ? a.second < b.second : a.first > b.first;
        })->first;
    }
    for (const Candidate &candidate : candidates) {
        const Line &target = sLines[candidate.target];
        if (target.c == THROUGH && (u32) candidate.key == gSymbols[target.a]) {
            sThrough.try_emplace((u32) target.a << 16 | target.b, (u32) (candidate.key >> 32) & 0xFFFF);
        }
    }
}

u32 recompiled_offset_through(Symbol variable, u32 original) {
    const auto found = sThrough.find((u32) variable << 16 | original);
    return found != sThrough.end() ? found->second : original;
}

/** One of these is copied to the other in render_dialog_entries(), when the page changes. */
static void tell_dialog_positions_apart(void) {
    const auto found = sByName.find("render_dialog_entries");
    const u32 a = gSymbols[SYM_gDialogTextPos], b = gSymbols[SYM_gLastDialogPageStrPos];
    if (found == sByName.end() || a == 0 || b == 0) {
        return;
    }
    for (u32 place : found->second) {
        const Function &function = sCode[place];
        std::vector<Reference> references = read_references(function.start, function.end, get_globals());
        u32 loaded[32] = { 0 };
        u32 next = 0;
        for (u32 at = function.start; at < function.end; at += 4) {
            const u32 word = machine_peek(at), op = word >> 26, rt = word >> 16 & 31;
            u32 address = 0;
            for (; next < references.size() && references[next].instruction == (at - function.start) / 4; next++) {
                address = (u32) references[next].key;
            }
            if (op == 33 || op == 35 || op == 37) {
                loaded[rt] = address;
            } else if ((op == 41 || op == 43) && (address == a || address == b)) {
                if (loaded[rt] == (address == a ? b : a)) {
                    gSymbols[SYM_gDialogTextPos] = address;
                    gSymbols[SYM_gLastDialogPageStrPos] = loaded[rt];
                    return;
                }
            } else if (op == 0) {
                loaded[word >> 11 & 31] = 0;
            } else if (op >= 8 && op < 40) {
                loaded[rt] = 0;
            }
        }
    }
}

static bool is_of_menu(Symbol symbol) {
    return symbol == SYM_sVisibleStars || symbol == SYM_sSelectedActIndex;
}

// Texts

#define TEXT_SEGMENT 0x02
#define TEXT_SEGMENT_SIZE 0x40000

/** Whether there is a text there, in the characters of the game or in the usual ones. */
static bool is_text(u32 address, bool *isAscii) {
    const Packed<u8> text = { to_guest(segmented_to_virtual((void *) (uintptr_t) address)) };
    u32 letters = 0, usual = 0, others = 0, length = 0;
    bool endsAsAscii = true;
    if (address >> 24 != TEXT_SEGMENT || (text[0] == 0 && text[1] == 0)) { // a dialog starts with a number
        return false;
    }
    for (; length < 1000 && text[length] != 0xFF; length++) {
        const u8 c = text[length];
        if (c == 0 && usual > letters) {
            break;
        }
        usual += c == ' ' || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
        letters += (c >= 0x0A && c < 0x3E) || c == 0x9E;
        others++;
    }
    endsAsAscii = text[length] == 0;
    *isAscii = endsAsAscii;
    return length > 0 && length < 1000 && (endsAsAscii ? usual : letters) * 10 >= others * 6;
}

/** Tables of texts are easier to tell by what they have than by who uses them. */
static void find_texts(void) {
    const u32 start = (to_guest(segmented_to_virtual((void *) (uintptr_t) (TEXT_SEGMENT << 24))) & 0x1FFFFFFF) / 4;
    const u32 end = std::min<u32>(start + TEXT_SEGMENT_SIZE / 4, RAM_SIZE / 4);
    u32 courses = 0, acts = 0, dialogs = 0;
    for (u32 at = start; at < end;) {
        u32 count = 0;
        while (at + count < end && gMachine.ram[at + count] >> 24 == TEXT_SEGMENT) {
            count++;
        }
        if (count >= 20) {
            const u32 address = (TEXT_SEGMENT << 24) + (at - start) * 4, first = gMachine.ram[at], second = gMachine.ram[at + 1];
            const auto dialog_text = [](u32 entry) { return ((const u32 *) segmented_to_virtual((void *) (uintptr_t) entry))[3]; };
            bool isAscii, other;
            if (is_text(first, &isAscii) && is_text(second, &other) && isAscii == other) {
                u32 &table = count >= 60 ? acts : courses;
                if (table == 0) {
                    table = address;
                    sIsAscii = isAscii;
                }
            } else if (dialogs == 0 && count >= 60 && is_text(dialog_text(first), &isAscii) && is_text(dialog_text(second), &other)) {
                dialogs = address;
            }
        }
        at += count + 1;
    }
    gSymbols[SYM_seg2_course_name_table] = courses;
    gSymbols[SYM_seg2_act_name_table] = acts;
    gSymbols[SYM_seg2_dialog_table] = dialogs;
}

/** From the usual characters to those of the game, as many as there were. */
u8 recompiled_read_character(const u8 *text) {
    static const struct {
        char usual;
        u8 code;
    } codes[] = { { '\'', 0x3E }, { '.', 0x3F }, { ',', 0x6F }, { ' ', 0x9E }, { '\t', 0x9E }, { '-', 0x9F }, { '/', 0xD0 },
                  { '(', 0xE1 }, { ')', 0xE3 }, { '+', 0xE4 }, { '&', 0xE5 }, { ':', 0xE6 }, { '!', 0xF2 }, { '%', 0xF3 },
                  { '?', 0xF4 }, { '"', 0xF6 }, { '~', 0xF7 }, { '\n', 0xFE } };
    static const struct {
        const char *symbol;
        u8 code;
    } symbols[] = { { "\u24B6", 0x54 }, { "\u24B7", 0x55 }, { "\u24B8", 0x56 }, { "\u2605", 0xFA }, { "\u2606", 0xFD },
                    { "\u25CF", 0xF9 }, { "\u2191", 0x50 }, { "\u2193", 0x51 }, { "\u2190", 0x52 }, { "\u2192", 0x53 } };
    const u8 c = text[0];
    if (!sIsAscii) {
        return c;
    }
    if (c >= '0' && c <= '9') {
        return c - '0';
    }
    if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) {
        return c <= 'Z' ? c - 'A' + 0x0A : c - 'a' + 0x24;
    }
    for (const auto &entry : codes) {
        if (c == (u8) entry.usual) {
            return entry.code;
        }
    }
    for (const auto &entry : symbols) {
        if (memcmp(text, entry.symbol, 3) == 0) {
            return entry.code;
        }
    }
    return c == 0 ? 0xFF : 0x7F; // nothing
}

bool recompiled_find_symbols(void) {
    if (sByContents) {
        find_loaded_contents();
    }
    memset(gSymbols, 0, sizeof(gSymbols));
    memset(sWidths, 0, sizeof(sWidths));
    sThrough.clear();
    sIsAscii = false;
    sMenuCode = sMenuShift = 0;
#define FUNCTION(name, address, size, signature) gSymbols[SYM_##name] = recompiled_find_function(#name);
#define VARIABLE(name, address)
#define POINT(name, function, offset)
#define BEHAVIOR(name, offset) gSymbols[SYM_##name] = 0x13000000u + (offset);
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
    find_variables([](Symbol symbol) { return !is_of_menu(symbol); });
    tell_dialog_positions_apart();
    if (gSymbols[SYM_sSegmentTable] != 0) {
        find_texts();
    }
    static const u32 zeros[3] = { 0 };
    gSymbols[SYM_gVec3fZero] = gSymbols[SYM_gVec3sZero] = to_guest(zeros);
#define FUNCTION(name, address, size, signature)
#define VARIABLE(name, address)
#define POINT(name, function, offset) gSymbols[SYM_##name] = rom_is_unchanged(SYM_##function) ? gSymbols[SYM_##function] + (offset) : 0;
#define BEHAVIOR(name, offset)
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
    if (getenv("SM64_ROM_SYMBOLS") != NULL) {
        static const char *const names[] = {
#define FUNCTION(name, address, size, signature) #name,
#define VARIABLE(name, address) #name,
#define POINT(name, function, offset) #name,
#define BEHAVIOR(name, offset) #name,
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
        };
        for (u32 i = 0; i < SYM_bhvStarDoor; i++) {
            fprintf(stderr, "%-36s %08X %d\n", names[i], gSymbols[i], sWidths[i]);
        }
        for (const auto &[key, offset] : sThrough) {
            fprintf(stderr, "%s->%X = %X\n", names[key >> 16], key & 0xFFFF, offset);
        }
    }
    return gSymbols[SYM_gMarioState] != 0 && gSymbols[SYM_gObjectPool] != 0 && gSymbols[SYM_gCurrentArea] != 0;
}

/** Those of the choice of star, whose code is only there meanwhile. */
bool recompiled_find_menu(void) {
    const u32 at = recompiled_find_function("bhv_act_selector_loop");
    if (at < MENU_CODE || machine_peek(at) == 0) {
        return false;
    }
    if (sMenuCode != machine_peek(at)) {
        sMenuCode = machine_peek(at);
        // A function comes after the return of another
        for (sMenuShift = 0; sMenuShift < 0x20; sMenuShift += 4) {
            u32 before = at - sMenuShift - 4;
            while (machine_peek(before) == 0 && before + 16 > at - sMenuShift) {
                before -= 4;
            }
            if (machine_peek(at - sMenuShift) != 0 && (machine_peek(before) == JUMP_BACK || machine_peek(before - 4) == JUMP_BACK)) {
                break;
            }
        }
        gSymbols[SYM_sVisibleStars] = gSymbols[SYM_sSelectedActIndex] = 0;
        find_variables(is_of_menu);
    }
    return gSymbols[SYM_sVisibleStars] != 0 && gSymbols[SYM_sSelectedActIndex] != 0;
}

// Nodes of the scene

/** Has a function of the ROM fill a node with known values, to see where it puts them. */
static bool make_node(const char *name, std::vector<u32> arguments, bool hasPool, u32 *node) {
    static u32 made[0x100 / 4];
    const u32 address = recompiled_find_function((std::string("init_graph_node_") + name).c_str());
    memset(made, 0, sizeof(made));
    if (address == 0) {
        return false;
    }
    arguments.insert(arguments.begin(), to_guest(made));
    if (hasPool) { // where it would take the memory from, instead of being given it
        arguments.insert(arguments.begin(), 0);
    }
    machine_call(address, (int) arguments.size(), arguments.data(), 0, NULL);
    memcpy(node, made, sizeof(made));
    return true;
}

static void find_half(const u32 *node, u16 value, MovedFieldId field) {
    for (u32 offset = 0x14; offset < 0x40; offset += 2) {
        if ((u16) (node[offset / 4] >> (offset & 2 ? 0 : 16)) == value) {
            gFieldOffsets[field] = offset;
            return;
        }
    }
}

static void find_word(const u32 *node, u32 value, MovedFieldId field, u32 mask = 0xFFFFFFFF) {
    for (u32 offset = 0x14; offset < 0x40; offset += 4) {
        if ((node[offset / 4] & mask) == value) {
            gFieldOffsets[field] = offset;
            return;
        }
    }
}

bool recompiled_find_nodes(void) {
    static s16 types[256];
    static f32 vector[3] = { 1.0f, 2.0f, 3.0f };
    static u32 angles[2] = { 0x00010002, 0x00030000 };
    const u32 v = to_guest(vector), a = to_guest(angles), fov = 0x42340000; // 45.0f
    const struct {
        const char *name;
        s16 type;
        std::vector<u32> arguments;
    } nodes[] = {
        { "root", GRAPH_NODE_TYPE_ROOT, { 1, 160, 120, 160, 120 } },
        { "ortho_projection", GRAPH_NODE_TYPE_ORTHO_PROJECTION, { fov } },
        { "perspective", GRAPH_NODE_TYPE_PERSPECTIVE, { fov, 100, 10000, 0, 0 } },
        { "start", GRAPH_NODE_TYPE_START, {} },
        { "master_list", GRAPH_NODE_TYPE_MASTER_LIST, { 1 } },
        { "render_range", GRAPH_NODE_TYPE_LEVEL_OF_DETAIL, { 0x123, 0x456 } },
        { "switch_case", GRAPH_NODE_TYPE_SWITCH_CASE, { 0x123, 0x456, 0, 0 } },
        { "camera", GRAPH_NODE_TYPE_CAMERA, { v, v, 0, 1 } },
        { "translation_rotation", GRAPH_NODE_TYPE_TRANSLATION_ROTATION, { 1, 0, a, a } },
        { "translation", GRAPH_NODE_TYPE_TRANSLATION, { 1, 0, a } },
        { "rotation", GRAPH_NODE_TYPE_ROTATION, { 1, 0, a } },
        { "scale", GRAPH_NODE_TYPE_SCALE, { 1, 0, fov } },
        { "object", GRAPH_NODE_TYPE_OBJECT, { 0, v, a, v } },
        { "culling_radius", GRAPH_NODE_TYPE_CULLING_RADIUS, { 0x123 } },
        { "animated_part", GRAPH_NODE_TYPE_ANIMATED_PART, { 1, 0, a } },
        { "billboard", GRAPH_NODE_TYPE_BILLBOARD, { 1, 0, a } },
        { "display_list", GRAPH_NODE_TYPE_DISPLAY_LIST, { 1, 0 } },
        { "shadow", GRAPH_NODE_TYPE_SHADOW, { 100, 150, 1 } },
        { "object_parent", GRAPH_NODE_TYPE_OBJECT_PARENT, { 0 } },
        { "generated", GRAPH_NODE_TYPE_GENERATED_LIST, { 0, 0x123 } },
        { "background", GRAPH_NODE_TYPE_BACKGROUND, { 0x123, 0, 0 } },
        { "held_object", GRAPH_NODE_TYPE_HELD_OBJ, { v, a, 0, 0 } },
    };
    gFieldOffsets[FIELD_AREA_WARP_NODES] = recompiled_offset_through(SYM_gCurrentArea, 0x14);
    gFieldOffsets[FIELD_AREA_PAINTING_WARPS] = gFieldOffsets[FIELD_AREA_WARP_NODES] + 4; // always the next one
    gFieldOffsets[FIELD_AREA_CAMERA] = recompiled_offset_through(SYM_gCurrentArea, 0x24);
    gFieldOffsets[FIELD_AREA_SPAWN_INFOS] = gFieldOffsets[FIELD_AREA_CAMERA] - 4;
    if (sByContents) { // then nobody changed them
        return true;
    }
    for (s16 &type : types) {
        type = 0x7F; // unlike any that is known
    }
    u32 found = 0, radius[0x100 / 4];
    // One that expected a pool would find it full, and do nothing
    make_node("culling_radius", { 0x123 }, false, radius);
    const bool hasPool = radius[0x14 / 4] >> 16 != 0x123;
    for (const auto &entry : nodes) {
        u32 node[0x100 / 4];
        if (!make_node(entry.name, entry.arguments, hasPool, node)) {
            continue;
        }
        types[node[0] >> 16 & 0xFF] = entry.type;
        found++;
        switch (entry.type) {
            case GRAPH_NODE_TYPE_PERSPECTIVE:
                find_word(node, fov, FIELD_PERSPECTIVE_FOV);
                break;
            case GRAPH_NODE_TYPE_SWITCH_CASE:
                find_half(node, 0x123, FIELD_SWITCH_CASES);
                find_half(node, 0x456, FIELD_SWITCH_SELECTED);
                break;
            case GRAPH_NODE_TYPE_BACKGROUND:
                find_word(node, 0x123, FIELD_BACKGROUND_ID, 0xFFFF);
                break;
            case GRAPH_NODE_TYPE_HELD_OBJ:
                find_word(node, v, FIELD_HELD_OBJECT);
                break;
        }
        if (getenv("SM64_ROM_SYMBOLS") != NULL) {
            fprintf(stderr, "no %-22s", entry.name);
            for (u32 i = 0; i < 18; i++) {
                fprintf(stderr, " %X", node[i]);
            }
            fprintf(stderr, "\n");
        }
    }
    gNodeTypes = types;
    u32 batched[0x100 / 4], batchType = 0, batchField = 0;
    if (make_node("batch_display_list", { 1, 0, 0x123 }, hasPool, batched)) {
        batchType = batched[0] >> 16;
        for (u32 offset = 0x14; offset < 0x40 && batchField == 0; offset += 4) {
            batchField = batched[offset / 4] == 0x123 ? offset : 0;
        }
        types[batchType & 0xFF] = GRAPH_NODE_TYPE_DISPLAY_LIST;
        if (make_node("batch_generated", { 0, 0x123 }, hasPool, batched)) {
            types[batched[0] >> 16 & 0xFF] = GRAPH_NODE_TYPE_GENERATED_LIST;
        }
    }
    recompiled_find_drawing(batchField != 0 ? batchType : 0, batchField);
    // find_floor() turns off what it was asked for: the bits of each thing, in only one variable
    const u32 floor = (recompiled_find_function("find_floor") & 0x1FFFFFFF) / 4;
    for (u32 i = 0; floor != 0 && i < 0x100 && floor + i < RAM_SIZE / 4; i++) {
        gHasCollisionFlags |= (gMachine.ram[floor + i] & 0xFFE0FFFF) == 0x2400FFE5; // -27
    }
    return found >= 20;
}
