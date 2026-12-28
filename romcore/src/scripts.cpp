// The scripts of the objects, in hacks that were built again from the source of the game: each one
// of the original (behaviors.inc) is matched to one of the hack by the functions both call, by
// their commands and by their order, which is still that of the source.

#include <algorithm>
#include <cstring>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "recompiled.h"

#undef min
#undef max

#define COMMANDS 0x38
#define CALL_NATIVE 0x0C
#define MAX_COMMANDS 60
#define OBJECT_LISTS 13
#define SEGMENT 0x13
#define SEGMENT_SIZE 0x8000 // enough for those of the original, as segmented_to_virtual() expects
#define NOWHERE 0x80000010u // where no script can be

static const char *const sCommandNames[COMMANDS] = {
    "begin", "delay", "call", "return", "goto", "begin_repeat", "end_repeat", "end_repeat_continue", "begin_loop",
    "end_loop", "break", "break_unused", "call_native", "add_float", "set_float", "add_int", "set_int", "or_int",
    "bit_clear", "set_int_rand_rshift", "set_random_float", "set_random_int", "add_random_float",
    "add_int_rand_rshift", "nop_1", "nop_2", "nop_3", "set_model", "spawn_child", "deactivate", "drop_to_floor",
    "sum_float", "sum_int", "billboard", "hide", "set_hitbox", "nop_4", "delay_var", "begin_repeat_unused",
    "load_animations", "animate", "spawn_child_with_param", "load_collision_data", "set_hitbox_with_offset",
    "spawn_obj", "set_home", "set_hurtbox", "set_interact_type", "set_obj_physics", "set_interact_subtype", "scale",
    "parent_bit_clear", "animate_texture", "disable_rendering", "set_int_unused", "spawn_water_droplet",
};
static const u8 sCommandWords[COMMANDS] = {
    1, 1, 2, 1, 2, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 1, 1, 1, 1,
    3, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 2, 1, 3, 2, 3, 3, 1, 2, 2, 5, 2, 1, 2, 1, 1, 2, 2,
};
#define OTHER_COMMAND 0x3F // that the original does not have

struct Command {
    u8 original, words;
};

struct Script {
    u32 address; // or symbol
    u32 commands, signature;
    std::vector<u32> calls;
};

static std::vector<u32> sPlaces; // of each script of the original, by its word in the segment
const u32 *gScripts;

static bool is_last(u32 command) {
    return command == 3 || command == 4 || command == 9 || command == 10 || command == 0x1D;
}

static std::vector<Script> read_originals(std::unordered_map<std::string, u32> &ids) {
    std::vector<Script> out;
#define NATIVE(name, address) ids.emplace(#name, (u32) ids.size());
#define SCRIPT(name, commands, signature)
#define CALLS(name)
#include "behaviors.inc"
#undef NATIVE
#undef SCRIPT
#undef CALLS
#define NATIVE(name, address)
#define SCRIPT(name, commands, signature) out.push_back({ SYM_##name, commands, signature, {} });
#define CALLS(name) out.back().calls.push_back(ids[#name]);
#include "behaviors.inc"
#undef NATIVE
#undef SCRIPT
#undef CALLS
    return out;
}

/** What each number means, by the table of functions that run them. */
static void read_commands(Command *commands) {
    for (u32 i = 0; i < 256; i++) {
        commands[i] = { (u8) i, (u8) (i < COMMANDS ? sCommandWords[i] : 0) };
    }
    std::unordered_map<u32, u32> known; // address -> command
    for (u32 i = 0; i < COMMANDS; i++) {
        const u32 address = recompiled_find_function((std::string("bhv_cmd_") + sCommandNames[i]).c_str());
        if (address != 0) {
            known[address] = i;
        }
    }
    for (const char *name : { "or_long", "bhv_cmd_or_long" }) {
        const u32 address = recompiled_find_function(name);
        if (address != 0) {
            known[address] = OTHER_COMMAND;
        }
    }
    const auto begin = [&](u32 at) {
        const auto found = known.find(gMachine.ram[at]);
        return found != known.end() ? (s32) found->second : -1;
    };
    for (u32 at = 0x100; at + COMMANDS + 8 < RAM_SIZE / 4; at++) {
        if (begin(at) != 0 || begin(at + 1) != 1 || begin(at + 2) != 2 || begin(at + 3) != 3) {
            continue;
        }
        for (u32 i = 0; i < 64; i++) {
            const s32 command = begin(at + i);
            if (command < 0) {
                // One that it does not know: everything after it would be a guess
                const bool ended = i >= COMMANDS;
                commands[i] = { OTHER_COMMAND, (u8) (ended ? 0 : 1) };
            } else {
                commands[i] = { (u8) command, (u8) (command == OTHER_COMMAND ? 2 : sCommandWords[command]) };
            }
        }
        return;
    }
}

/** Reads the script at a word of the memory. Returns how many words it has, or 0 if it is not one. */
static u32 read_script(u32 at, const Command *commands, const std::unordered_map<std::string, u32> &ids, Script *out) {
    const u32 *ram = gMachine.ram;
    if (at + 2 >= RAM_SIZE / 4 || (ram[at] & 0xFF00FFFF) != 0 || ram[at] >> 16 >= OBJECT_LISTS
        || (ram[at] == 0 && (ram[at + 1] & 0xFF00FFFF) == 0)) {
        return 0;
    }
    *out = { 0x80000000u + at * 4, 0, 0x811C9DC5, {} };
    const u32 start = at;
    while (out->commands < MAX_COMMANDS && at + 5 < RAM_SIZE / 4) {
        const u32 word = ram[at];
        const Command command = commands[word >> 24];
        if (command.words == 0) {
            return 0;
        }
        out->commands++;
        out->signature = (out->signature ^ command.original) * 0x1000193;
        u32 words = command.words;
        if (command.original == CALL_NATIVE) {
            const bool isShort = (word & 0xFFFFFF) != 0; // some hacks put the address in the same word
            const u32 native = isShort ? 0x80000000u | (word & 0xFFFFFF) : ram[at + 1];
            const char *name = recompiled_name_of(native);
            if (name == NULL) { // the names of what is loaded over other things are a little off
                name = recompiled_name_of(native + 0x10);
            } else if (strcmp(name, "load_object_static_model") == 0) { // for what never moves
                name = "load_object_collision_model";
            }
            words = isShort ? 1 : 2;
            const auto id = name != NULL ? ids.find(name) : ids.end();
            const u32 call = id != ids.end() ? id->second : 0x10000u + (isShort ? word & 0xFFFFFF : ram[at + 1] & 0xFFFFFF);
            if (std::find(out->calls.begin(), out->calls.end(), call) == out->calls.end()) {
                out->calls.push_back(call);
            }
        }
        at += words;
        if (is_last(command.original)) {
            return at - start;
        }
    }
    return 0;
}

/** The part of the memory with the most words that call functions of objects. */
static bool find_region(const std::unordered_map<std::string, u32> &ids, u32 *start, u32 *end) {
    std::unordered_set<u32> functions;
    for (const auto &[name, id] : ids) {
        const u32 address = recompiled_find_function(name.c_str());
        if (address != 0) {
            functions.insert(address);
        }
    }
    const u32 gap = 0x1000 / 4;
    u32 most = 0, count = 0, first = 0, last = 0;
    for (u32 at = 0x100; at + 1 < RAM_SIZE / 4; at++) {
        const u32 word = gMachine.ram[at];
        if (word >> 24 != CALL_NATIVE || !functions.count(word & 0xFFFFFF ? 0x80000000u | (word & 0xFFFFFF) : gMachine.ram[at + 1])) {
            continue;
        }
        if (count == 0 || at - last > gap) {
            count = 0;
            first = at;
        }
        last = at;
        if (++count > most) {
            most = count;
            *start = first;
            *end = last;
        }
    }
    *start -= std::min(*start, gap);
    *end = std::min(*end + gap, RAM_SIZE / 4);
    return most >= 60;
}

#define SPECIFIC 0.34f // the weight of a function that at most two scripts call

static float compare(const Script &a, const Script &b, const std::vector<float> &weights) {
    float shared = 0.0f, all = 0.0f;
    bool sharesSpecific = false, hasSpecific = false;
    for (u32 call : a.calls) {
        all += weights[call];
        hasSpecific |= weights[call] > SPECIFIC;
        if (std::find(b.calls.begin(), b.calls.end(), call) != b.calls.end()) {
            shared += weights[call];
            sharesSpecific |= weights[call] > SPECIFIC;
        }
    }
    for (u32 call : b.calls) {
        if (std::find(a.calls.begin(), a.calls.end(), call) == a.calls.end()) {
            all += call < weights.size() ? weights[call] : 0.5f;
            hasSpecific |= call >= weights.size() || weights[call] > SPECIFIC;
        }
    }
    const float same = a.signature == b.signature ? 1.0f : 0.0f;
    if (hasSpecific && !sharesSpecific) {
        return 0.0f;
    }
    const float size = (float) std::min(a.commands, b.commands) / std::max(a.commands, b.commands);
    if (all == 0.0f || (!hasSpecific && same == 0.0f)) { // only what many do, so its place says more
        return shared > 0.0f ? same + 0.3f * size : same;
    }
    return 4.0f * shared / all + same + 0.5f * size;
}

/** The pairs that are the most alike in all, without crossing. Returns how much that is. */
static float align(const std::vector<Script> &originals, const std::vector<Script> &scripts,
                   const std::vector<float> &weights, std::vector<float> *alike, std::vector<u32> *pairs) {
    const u32 n = originals.size(), m = scripts.size();
    std::vector<float> best((n + 1) * (m + 1));
    alike->assign(n * m, 0.0f);
    pairs->assign(n, m);
    for (u32 i = n; i-- > 0;) {
        for (u32 j = m; j-- > 0;) {
            const float value = (*alike)[i * m + j] = compare(originals[i], scripts[j], weights);
            float &total = best[i * (m + 1) + j];
            total = std::max(best[(i + 1) * (m + 1) + j], best[i * (m + 1) + j + 1]);
            if (value > 0.0f) {
                total = std::max(total, best[(i + 1) * (m + 1) + j + 1] + value);
            }
        }
    }
    for (u32 i = 0, j = 0; i < n && j < m;) {
        const float total = best[i * (m + 1) + j], value = (*alike)[i * m + j];
        if (value > 0.0f && total == best[(i + 1) * (m + 1) + j + 1] + value) {
            (*pairs)[i++] = j++;
        } else if (total == best[(i + 1) * (m + 1) + j]) {
            i++;
        } else {
            j++;
        }
    }
    return best[0];
}

/** As many left in both, between two that are known: they are the same ones, changed. */
static void fill_gaps(const std::vector<Script> &originals, const std::vector<Script> &scripts, std::vector<u32> *pairs) {
    const u32 n = originals.size(), m = scripts.size();
    for (u32 i = 1; i < n; i++) {
        if ((*pairs)[i] != m || (*pairs)[i - 1] == m) {
            continue;
        }
        u32 end = i;
        while (end < n && (*pairs)[end] == m) {
            end++;
        }
        const u32 first = (*pairs)[i - 1] + 1;
        if (end < n && (*pairs)[end] - first == end - i) {
            for (u32 k = i; k < end; k++) {
                const u32 a = originals[k].commands, b = scripts[first + k - i].commands;
                if (std::max(a, b) <= std::min(a, b) * 2) {
                    (*pairs)[k] = first + k - i;
                }
            }
        }
        i = end;
    }
}

void recompiled_forget_scripts(void) {
    sPlaces.assign(SEGMENT_SIZE / 4, NOWHERE);
    gScripts = rom_is_recompiled() ? sPlaces.data() : NULL;
}

bool recompiled_find_scripts(void) {
    std::unordered_map<std::string, u32> ids;
    const std::vector<Script> originals = read_originals(ids);
    u32 start, end;
    if (!find_region(ids, &start, &end)) {
        return false;
    }
    Command commands[256];
    read_commands(commands);
    std::vector<Script> scripts;
    for (u32 at = start; at < end;) {
        Script script;
        const u32 words = read_script(at, commands, ids, &script);
        if (words != 0) {
            scripts.push_back(std::move(script));
        }
        at += words != 0 ? words : 1;
    }
    std::vector<float> weights(ids.size());
    for (const Script &script : originals) {
        for (u32 call : script.calls) {
            weights[call] += 1.0f;
        }
    }
    for (float &weight : weights) {
        weight = 1.0f / std::max(weight, 1.0f);
    }
    // Some compilers write them from the last to the first
    std::vector<float> alike;
    std::vector<u32> pairs;
    const float straight = align(originals, scripts, weights, &alike, &pairs);
    std::vector<Script> backwards(scripts.rbegin(), scripts.rend());
    std::vector<float> otherAlike;
    std::vector<u32> otherPairs;
    if (align(originals, backwards, weights, &otherAlike, &otherPairs) > straight) {
        scripts.swap(backwards);
        alike.swap(otherAlike);
        pairs.swap(otherPairs);
    }
    const u32 n = originals.size(), m = scripts.size();
    fill_gaps(originals, scripts, &pairs);
    std::vector<bool> taken(m);
    for (u32 pair : pairs) {
        if (pair != m) {
            taken[pair] = true;
        }
    }
    u32 found = 0;
    for (u32 i = 0; i < n; i++) {
        for (u32 j = 0; j < m && pairs[i] == m; j++) { // moved somewhere else
            if (!taken[j] && alike[i * m + j] >= 2.5f) {
                pairs[i] = j;
                taken[j] = true;
            }
        }
        if (pairs[i] != m) {
            const u32 offset = gSymbols[originals[i].address] & 0xFFFFFF;
            sPlaces[offset / 4] = scripts[pairs[i]].address;
            found++;
        }
    }
    if (getenv("SM64_ROM_SYMBOLS") != NULL) {
        static const char *const names[] = {
#define NATIVE(name, address)
#define SCRIPT(name, commands, signature) #name,
#define CALLS(name)
#include "behaviors.inc"
#undef NATIVE
#undef SCRIPT
#undef CALLS
        };
        fprintf(stderr, "scripts: %u de %u, em %u da ROM, de %08X a %08X\n", found, n, m, 0x80000000u + start * 4, 0x80000000u + end * 4);
        for (u32 i = 0; i < n; i++) {
            fprintf(stderr, "script %-36s %08X %.2f\n", names[i], pairs[i] != m ? scripts[pairs[i]].address : 0,
                    pairs[i] != m ? alike[i * m + pairs[i]] : 0.0f);
        }
        std::vector<std::string> byId(ids.size());
        for (const auto &[name, id] : ids) {
            byId[id] = name;
        }
        for (u32 j = 0; j < m; j++) {
            if (!taken[j]) {
                fprintf(stderr, "sobra %08X %u", scripts[j].address, scripts[j].commands);
                for (u32 call : scripts[j].calls) {
                    const char *name = call < 0x10000 ? byId[call].c_str() : recompiled_name_of(0x80000000u | (call - 0x10000));
                    fprintf(stderr, " %s", name != NULL ? name : "?");
                }
                fprintf(stderr, "\n");
            }
        }
    }
    return true;
}

/** A script as the functions of the ROM take it. */
u32 recompiled_get_script(u32 original) {
    const u32 offset = (original & 0xFFFFFF) / 4;
    const u32 address = original >> 24 == SEGMENT && offset < sPlaces.size() ? sPlaces[offset] : original;
    const u32 base = 0x80000000u | (rom_segment_base(SEGMENT) & 0x1FFFFFFF);
    return address >= base && address < base + 0x20000 ? 0x13000000u + (address - base) : address;
}
