// Plays the same input in the ROM's own code (romcore) and in the sm64ex core, and requires both to
// agree on every step: Mario, bit by bit, the action of every object, and the place of those that can be seen (the core
// draws distant objects that the cartridge hides, so the place where it draws the hidden ones differs).
//
// compare_engines <rom> <libsm64_core.dll> <new save folder> <steps per level> <seed> <level>...
// Only the original US ROM: the addresses below are its own.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

#include "../romcore/src/machine.h"
#include "sm64_bridge.h"

enum {
    ADDR_GLOBAL_TIMER = 0x8032D5D4,
    ADDR_MARIO = 0x8033B170,
    ADDR_WARP_DEST = 0x8033B248,
    ADDR_OBJECTS = 0x8033D488,
    ADDR_INITIATE_WARP = 0x8024A700,
    ADDR_LEVEL_SET_TRANSITION = 0x8024B798,
    ADDR_BASIC_UPDATE = 0x8024B390,
    ADDR_PLAY_TRANSITION = 0x8027B1A0,
    ADDR_AFTER_DELAYED_WARP = 0x8024B528, // in play_mode_normal
    OBJECT_SIZE = 0x260,
};

#define INTRO_STEPS 1900 // the logo, the file menu and Lakitu
#define MAX_OBJECTS 240

struct Thing {
    bool exists;
    uint32_t action, pos[3];
};

struct Step {
    int8_t stickX, stickY;
    uint16_t buttons;
    int warp;
    bool hasMario;
    uint32_t mario[9]; // action, position, velocity, forward velocity and health
    struct Thing *things; // of the core
    int wrongObject;      // the first that differs, or -1
};

static int sPendingWarp;
static uint32_t sSeed;

static uint32_t read_word(uint32_t address) {
    return gMachine.ram[(address & (RAM_SIZE - 1)) / 4];
}

static uint32_t next_random(void) {
    sSeed = sSeed * 1103515245 + 12345;
    return (sSeed >> 16) & 0x7FFF;
}

static double get_time(void) {
    LARGE_INTEGER now, frequency;
    QueryPerformanceCounter(&now);
    QueryPerformanceFrequency(&frequency);
    return (double) now.QuadPart * 1000.0 / (double) frequency.QuadPart;
}

/** What the core does in the same place; see play_mode_normal(). */
static void take_warp(void) {
    const uint32_t action = read_word(ADDR_MARIO + 0xC);
    const bool arriving = action == 0x1924 || action == 0x1325 || action == 0x1932 || action == 0x1333;
    if (sPendingWarp == 0 || read_word(ADDR_WARP_DEST) >> 24 != 0 || arriving) {
        return;
    }
    machine_call(ADDR_INITIATE_WARP, 4, (const uint32_t[]) { sPendingWarp, 1, 10, 0 }, 0, NULL);
    machine_call(ADDR_PLAY_TRANSITION, 5, (const uint32_t[]) { 1, 8, 0, 0, 0 }, 0, NULL);
    machine_call(ADDR_LEVEL_SET_TRANSITION, 2, (const uint32_t[]) { 10, ADDR_BASIC_UPDATE }, 0, NULL);
    sPendingWarp = 0;
}

static void plan_input(struct Step *steps, int count, int perLevel, char **levels) {
    int x = 0, y = 0, buttons = 0;
    for (int i = 0; i < count; i++) {
        struct Step *s = &steps[i];
        if (i < INTRO_STEPS - 200) {
            const bool press = i % 30 < 2 && i > 60;
            s->buttons = !press ? 0 : i <= 400 && (i / 30) % 2 ? SM64_BUTTON_START : SM64_BUTTON_A;
            continue;
        }
        if (i % 12 == 0) {
            x = (int) (next_random() % 161) - 80;
            y = (int) (next_random() % 161) - 80;
            const uint32_t pick = next_random() % 8;
            buttons = (pick < 3 ? SM64_BUTTON_A : 0) | (pick == 3 || pick == 0 ? SM64_BUTTON_B : 0)
                      | (pick == 4 || pick == 1 ? SM64_BUTTON_Z : 0);
        }
        s->stickX = x;
        s->stickY = y;
        s->buttons = i % 12 < 6 ? buttons : buttons & SM64_BUTTON_Z;
        if (i >= INTRO_STEPS && (i - INTRO_STEPS) % perLevel == 0) {
            s->warp = atoi(levels[(i - INTRO_STEPS) / perLevel]);
        }
    }
}

static int find_wrong_object(const struct Thing *things) {
    for (int id = 0; id < MAX_OBJECTS; id++) {
        const uint32_t at = ADDR_OBJECTS + id * OBJECT_SIZE;
        const bool exists = read_word(at + 0x74) >> 16 != 0;
        if (exists != things[id].exists || (exists && read_word(at + 0x14C) != things[id].action)) {
            return id;
        }
        const uint32_t flags = read_word(at) & 0xFFFF; // of the graph node
        const bool isDrawn = exists && (flags & 0x11) == 1 && read_word(at + 0x14) != 0;
        for (int axis = 0; axis < 3 && isDrawn; axis++) {
            if (read_word(at + 0x20 + axis * 4) != things[id].pos[axis]) {
                return id;
            }
        }
    }
    return -1;
}

static double get_loudness(const int16_t *audio, int samples) {
    double sum = 0;
    for (int i = 0; i < samples; i++) {
        sum += (double) audio[i] * audio[i];
    }
    return samples > 0 ? sum / samples : 0;
}

int main(int argc, char **argv) {
    if (argc < 7) {
        printf("uso: compare_engines <rom> <dll> <pasta de save nova> <passos por fase> <semente> <fase>...\n");
        return 2;
    }
    const int levelCount = argc - 6, perLevel = atoi(argv[4]), count = INTRO_STEPS + perLevel * levelCount;
    sSeed = (uint32_t) atoi(argv[5]);
    struct Step *native = calloc(count, sizeof(*native)), *rom = calloc(count, sizeof(*rom));
    plan_input(native, count, perLevel, &argv[6]);
    memcpy(rom, native, count * sizeof(*rom));

    HMODULE dll = LoadLibraryA(argv[2]);
    FILE *file = fopen(argv[1], "rb");
    if (dll == NULL || file == NULL) {
        printf("FAIL: nao abriu a DLL ou a ROM\n");
        return 1;
    }
    fseek(file, 0, SEEK_END);
    const long size = ftell(file);
    rewind(file);
    uint8_t *data = malloc(size);
    if (fread(data, 1, size, file) != (size_t) size) {
        printf("FAIL: nao leu a ROM\n");
        return 1;
    }
    fclose(file);

#define GET(name) __typeof__(&sm64_bridge_##name) name = (void *) GetProcAddress(dll, "sm64_bridge_" #name)
    GET(init);
    GET(step_frame);
    GET(set_input);
    GET(warp);
    GET(get_mario_state);
    GET(get_objects);
    GET(read_audio);
    const SM64BridgeConfig config = { .skip_intro = 0, .save_dir = argv[3], .aspect_ratio = 4.0f / 3.0f };
    if (init(&config) != SM64_BRIDGE_OK) {
        printf("FAIL: init\n");
        return 1;
    }
    static SM64ObjectSnapshot objects[512];
    static int16_t audio[AUDIO_CAPACITY][2];
    double nativeLoudness = 0, romLoudness = 0;
    for (int i = 0; i < count; i++) {
        struct Step *s = &native[i];
        set_input(&(SM64Input) { .stick_x = s->stickX, .stick_y = s->stickY, .buttons = s->buttons });
        if (s->warp != 0) {
            warp(s->warp, 1, 10);
        }
        if (step_frame() != SM64_BRIDGE_OK) {
            printf("FAIL: o core parou no passo %d\n", i);
            return 1;
        }
        const int frames = read_audio(&audio[0][0], AUDIO_CAPACITY);
        nativeLoudness += get_loudness(&audio[0][0], frames * 2) / count;
        SM64MarioSnapshot m;
        s->hasMario = get_mario_state(&m) == SM64_BRIDGE_OK && m.action != 0;
        if (!s->hasMario) {
            continue;
        }
        s->mario[0] = m.action;
        memcpy(&s->mario[1], m.pos, 12);
        memcpy(&s->mario[4], m.vel, 12);
        memcpy(&s->mario[7], &m.forward_vel, 4);
        s->mario[8] = (uint16_t) m.health;
        s->things = calloc(MAX_OBJECTS, sizeof(struct Thing));
        const int total = get_objects(objects, 512);
        for (int k = 0; k < total && k < 512; k++) {
            if (objects[k].id < MAX_OBJECTS) {
                struct Thing *thing = &s->things[objects[k].id];
                thing->exists = true;
                thing->action = (uint32_t) objects[k].action;
                memcpy(thing->pos, objects[k].pos, sizeof(thing->pos));
            }
        }
    }

    if (!machine_boot(data, (uint32_t) size)) {
        printf("FAIL: %s\n", gMachine.error);
        return 1;
    }
    double *times = calloc(count, sizeof(*times));
    for (int i = 0; i < count; i++) {
        struct Step *s = &rom[i];
        gMachine.stickX = s->stickX;
        gMachine.stickY = s->stickY;
        gMachine.buttons = s->buttons;
        if (s->warp != 0) {
            sPendingWarp = s->warp;
        }
        if (i == 100) {
            // sm64ex counts one step more than the cartridge while starting, and some objects look at
            // whether the count is even
            gMachine.ram[(ADDR_GLOBAL_TIMER & (RAM_SIZE - 1)) / 4]++;
            machine_hook(ADDR_AFTER_DELAYED_WARP, take_warp);
        }
        const double start = get_time();
        if (!machine_run_frame(600)) {
            printf("FAIL: a ROM parou no passo %d: %s\n", i, gMachine.error);
            return 1;
        }
        times[i] = get_time() - start;
        const uint32_t frames = gMachine.audioWritten - gMachine.audioRead;
        for (uint32_t k = 0; k < frames && k < AUDIO_CAPACITY; k++) {
            memcpy(audio[k], gMachine.audio[gMachine.audioRead++ % AUDIO_CAPACITY], 4);
        }
        romLoudness += get_loudness(&audio[0][0], (int) (frames < AUDIO_CAPACITY ? frames : AUDIO_CAPACITY) * 2) / count;
        s->mario[0] = read_word(ADDR_MARIO + 0xC);
        for (int k = 0; k < 7; k++) {
            s->mario[1 + k] = read_word(ADDR_MARIO + 0x3C + k * 4);
        }
        s->mario[8] = read_word(ADDR_MARIO + 0xAC) & 0xFFFF;
        s->wrongObject = native[i].hasMario ? find_wrong_object(native[i].things) : -1;
    }

    bool passed = true;
    for (int level = -1; level < levelCount; level++) {
        const int from = level < 0 ? 0 : INTRO_STEPS + level * perLevel;
        const int to = level < 0 ? INTRO_STEPS : from + perLevel;
        int compared = 0, mario = 0, all = 0, first = -1, firstObjects = -1;
        double sum = 0, worst = 0;
        for (int i = from; i < to; i++) {
            sum += times[i];
            if (!native[i].hasMario) {
                continue; // loading
            }
            worst = times[i] > worst ? times[i] : worst;
            compared++;
            if (memcmp(native[i].mario, rom[i].mario, sizeof(rom[i].mario)) == 0) {
                mario++;
            } else if (first < 0) {
                first = i;
            }
            if (rom[i].wrongObject < 0) {
                all++;
            } else if (firstObjects < 0) {
                firstObjects = i;
            }
        }
        const bool same = compared > 0 && mario == compared && all == compared;
        passed &= same;
        printf("%s fase %-6s Mario %d de %d, objetos %d de %d", same ? "PASS" : "FAIL",
               level < 0 ? "inicio" : argv[6 + level], mario, compared, all, compared);
        if (first >= 0) {
            printf(", Mario difere no passo %d", first);
        }
        if (firstObjects >= 0) {
            printf(", objeto %d no passo %d", rom[firstObjects].wrongObject, firstObjects);
        }
        printf(", %.1f ms por passo, pior %.1f\n", sum / (to - from), worst);
    }
    printf("volume medio do som: core %.0f, ROM %.0f\n", nativeLoudness, romLoudness);
    return passed ? 0 : 1;
}
