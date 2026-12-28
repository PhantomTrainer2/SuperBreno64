// The program around the game: how the ROM starts, steps, fails, saves and sounds.
// Has the part of tools/patches/headless/headless_platform.c that is not about sm64ex.

#include <cstdarg>
#include <sys/stat.h>
#include <windows.h>

#include "recompiled.h"
#include "headless_internal.h"

// Errors

static char sErrorMessage[1024];
static int32_t sErrorCode = SM64_BRIDGE_OK;
static bool sGuarded = false;
static void *sJumpBuffer[5];

static void set_error_va(int32_t code, const char *format, va_list arguments) {
    sErrorCode = code;
    vsnprintf(sErrorMessage, sizeof(sErrorMessage), format, arguments);
}

void headless_set_error(int32_t code, const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    set_error_va(code, format, arguments);
    va_end(arguments);
}

int32_t headless_error_code(void) {
    return sErrorCode;
}

const char *headless_error_message(void) {
    return sErrorMessage;
}

// As in headless_platform.c: the builtins need nothing from the frames they leave
__attribute__((noinline)) bool headless_run_guarded(void (*function)(void)) {
    if (__builtin_setjmp(sJumpBuffer) == 0) {
        sGuarded = true;
        function();
        sGuarded = false;
        return true;
    }
    sGuarded = false;
    return false;
}

static __attribute__((noinline, noreturn)) void unwind(void) {
    if (!sGuarded) {
        fprintf(stderr, "sm64_rom: %s\n", sErrorMessage);
        abort();
    }
    __builtin_longjmp(sJumpBuffer, 1);
}

void headless_abort(int32_t code, const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    set_error_va(code, format, arguments);
    va_end(arguments);
    unwind();
}

void rom_bad_pointer(const void *pointer) {
    headless_abort(SM64_BRIDGE_ERR_FATAL, "o ponteiro %p nao pode ir para a ROM", pointer);
}

// Memory

extern "C" IMAGE_DOS_HEADER __ImageBase;
u32 gFieldOffsets[FIELD_COUNT];
const s16 *gNodeTypes;
u32 gAreaSize = sizeof(Area);
bool gHasCollisionFlags;

u32 rom_segment_base(u32 segment) {
    return segment < 32 ? ROM_AT(u32, sSegmentTable)[segment] : 0;
}

/** The two windows through which the ROM sees this library. The stack is that of whoever calls. */
void rom_open_windows(void) {
    gMachine.image = (u8 *) &__ImageBase;
    gMachine.stackTop = (u8 *) ((NT_TIB *) NtCurrentTeb())->StackBase;
}

const u8 *rom_text(u32 address) {
    static u8 texts[8][2048];
    static u32 next = 0;
    u8 *text = texts[next++ % 8];
    const void *start = segmented_to_virtual((const void *) (uintptr_t) address);
    s32 i = 0;
    if (!is_literal(start)) {
        const Packed<u8> source = { to_guest(start) };
        for (; i < (s32) sizeof(texts[0]) - 1; i++) {
            const u8 next[3] = { source[i], source[i + 1], source[i + 2] };
            text[i] = rom_is_recompiled() ? recompiled_read_character(next) : next[0];
            if (text[i] == 0xFF) {
                break;
            }
        }
    }
    text[i] = 0xFF;
    return text;
}

// Saves

static char sSaveDirectory[1024];
static bool sSkipIntro;
f32 gRomAspectRatio = 16.0f / 9.0f;

static void get_save_path(char *out, size_t size, const char *name) {
    snprintf(out, size, "%s/%s", sSaveDirectory, name);
}

static void read_save(const char *name, u8 *out, u32 size) {
    char path[1100];
    get_save_path(path, sizeof(path), name);
    FILE *file = fopen(path, "rb");
    if (file != NULL) {
        fread(out, 1, size, file);
        fclose(file);
    }
}

/** Never leaves half a file in the place of a whole one. */
static void write_save(const char *name, const u8 *data, u32 size) {
    char path[1100], temporary[1110];
    get_save_path(path, sizeof(path), name);
    snprintf(temporary, sizeof(temporary), "%s.tmp", path);
    FILE *file = fopen(temporary, "wb");
    if (file == NULL) {
        return;
    }
    const bool complete = fwrite(data, 1, size, file) == size;
    if (fclose(file) == 0 && complete) {
        MoveFileExA(temporary, path, MOVEFILE_REPLACE_EXISTING);
    }
}

static void write_saves(void) {
    static u8 sramWritten[SRAM_SIZE];
    write_save("save.eep", gMachine.eeprom, EEPROM_SIZE);
    if (memcmp(sramWritten, gMachine.sram, SRAM_SIZE) != 0) {
        memcpy(sramWritten, gMachine.sram, SRAM_SIZE);
        write_save("save.sra", gMachine.sram, SRAM_SIZE);
    }
}

static void make_directories(char *path) {
    for (char *p = path; *p; p++) {
        if (*p == '\\') {
            *p = '/';
        }
        if (*p == '/' && p > path && p[-1] != ':') {
            *p = '\0';
            CreateDirectoryA(path, NULL);
            *p = '/';
        }
    }
    CreateDirectoryA(path, NULL);
}

void rom_configure(const char *saveDirectory, bool skipIntro, f32 aspectRatio) {
    snprintf(sSaveDirectory, sizeof(sSaveDirectory), "%s", saveDirectory);
    make_directories(sSaveDirectory);
    sSkipIntro = skipIntro;
    gRomAspectRatio = aspectRatio;
}

bool rom_skips_intro(void) {
    return sSkipIntro;
}

// Lifecycle

#define MAX_BOOT_FIELDS 900
#define MAX_STEP_FIELDS 900 // loading takes longer than usual
#define MAX_INTRO_STEPS 900

static bool sHasScripts; // recompiled_find_scripts() did all it could
static u32 sAttempts;
static u8 *sRom;
static u32 sRomSize;

extern "C" SM64_BRIDGE_API int32_t sm64_rom_load(const uint8_t *data, uint32_t size) {
    free(sRom);
    sRom = NULL;
    if (data == NULL || size < 0x100000 || size > 0x4000000 * 2) {
        headless_set_error(SM64_BRIDGE_ERR_INVALID_ARG, "o arquivo nao tem o tamanho de uma ROM");
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    const char *problem = rom_find_symbols(data, size);
    if (problem != NULL) {
        headless_set_error(SM64_BRIDGE_ERR_INVALID_ARG, "%s", problem);
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    sRom = (u8 *) malloc(size);
    memcpy(sRom, data, size);
    sRomSize = size;
    return SM64_BRIDGE_OK;
}

static void run_to_game_loop(u32 maxFields) {
    // One at a time, as the hooks are to be put back in what the game loads
    for (u32 i = 0; i < maxFields; i++) {
        if (machine_run_until_paused(1)) {
            return;
        }
        if (gMachine.failed) {
            headless_abort(SM64_BRIDGE_ERR_FATAL, "%s", gMachine.error);
        }
    }
    headless_abort(SM64_BRIDGE_ERR_FATAL, "a ROM parou de responder em 0x%08X (falha %u em 0x%08X, endereco 0x%08X)",
                   gMachine.pc, gMachine.faultCode, gMachine.faultPc, gMachine.faultAddress);
}

void rom_boot(void) {
    if (sRom == NULL) {
        headless_abort(SM64_BRIDGE_ERR_INVALID_ARG, "nenhuma ROM foi carregada");
    }
    memset(gMachine.eeprom, 0, sizeof(gMachine.eeprom));
    memset(gMachine.sram, 0, sizeof(gMachine.sram));
    read_save("save.eep", gMachine.eeprom, EEPROM_SIZE);
    read_save("save.sra", gMachine.sram, SRAM_SIZE);
    if (!machine_boot(sRom, sRomSize)) {
        headless_abort(SM64_BRIDGE_ERR_FATAL, "%s", gMachine.error);
    }
    free(sRom);
    sRom = NULL;
    rom_open_windows();
    static const u32 offsets[] = {
#define X(id, offset) offset,
        MOVED_FIELDS(X)
#undef X
    };
    memcpy(gFieldOffsets, offsets, sizeof(offsets));
    gNodeTypes = NULL;
    gAreaSize = sizeof(Area);
    sHasScripts = false;
    sAttempts = 0;
    gHasCollisionFlags = false;
    recompiled_forget_scripts();
    recompiled_forget_drawing();
    if (rom_is_recompiled()) {
        // Until it draws something, when all of its code is in the memory
        for (u32 i = 0; i < MAX_BOOT_FIELDS && !machine_run_frame(1) && !gMachine.failed; i++) {
        }
        if (gMachine.displayLists == 0 || gMachine.failed || !recompiled_find_symbols()
            || !recompiled_find_nodes()) {
            headless_abort(SM64_BRIDGE_ERR_FATAL, "o jogo nao conseguiu ler o codigo desta ROM %s", gMachine.error);
        }
    }
    rom_install_hooks();
    run_to_game_loop(MAX_BOOT_FIELDS);
    rom_install_fast_functions();
    for (s32 i = 0; i < MAX_INTRO_STEPS && sSkipIntro && !rom_is_past_intro(); i++) {
        rom_step();
    }
    gMachine.audioRead = gMachine.audioWritten;
}

/** What can only be found once there is a level. */
static void look_at_level(void) {
    if (sHasScripts || !rom_is_recompiled() || gMarioObject == NULL || gCurrentArea == NULL) {
        return;
    }
    const u32 index = gCurrentArea->index, distance = to_guest((Area *) gCurrentArea) - gSymbols[SYM_gAreaData];
    if (index != 0 && distance % index == 0 && distance / index >= 0x20 && distance / index <= 0x80) {
        gAreaSize = distance / index;
    }
    sHasScripts = recompiled_find_scripts() || ++sAttempts == 30;
}

void rom_step(void) {
    rom_open_windows();
    run_to_game_loop(MAX_STEP_FIELDS);
    look_at_level();
    if (gMachine.saveChanged) {
        gMachine.saveChanged = false;
        write_saves();
    }
}

void rom_shut_down(void) {
    if (gMachine.saveChanged) {
        write_saves();
    }
    free(gMachine.ram);
    free(gMachine.rom);
    memset(&gMachine, 0, sizeof(gMachine));
}

void headless_set_pad(s8 stickX, s8 stickY, u16 buttons) {
    gMachine.stickX = stickX;
    gMachine.stickY = stickY;
    gMachine.buttons = buttons;
}

s32 rom_audio_available(void) {
    return (s32) (gMachine.audioWritten - gMachine.audioRead);
}

s32 rom_read_audio(s16 *out, s32 maxFrames) {
    if (gMachine.audioWritten - gMachine.audioRead > AUDIO_CAPACITY) {
        gMachine.audioRead = gMachine.audioWritten - AUDIO_CAPACITY;
    }
    s32 count = 0;
    for (; count < maxFrames && gMachine.audioRead != gMachine.audioWritten; count++) {
        memcpy(out + count * 2, gMachine.audio[gMachine.audioRead++ % AUDIO_CAPACITY], 4);
    }
    return count;
}

// Animations

/** Where a pointer, of a segment or not, leads to in the RAM; 0 if it is not to size bytes of it. */
static u32 resolve(u32 pointer, u32 size) {
    if (pointer < 0x80000000u && pointer >> 24 >= 0x20) {
        return 0;
    }
    const u32 at = pointer < 0x80000000u ? rom_segment_base(pointer >> 24) + (pointer & 0xFFFFFF) : pointer;
    const u32 physical = at & 0x1FFFFFFF;
    return physical >= 0x1000 && physical + size <= RAM_SIZE && physical % 2 == 0 ? physical : 0;
}

bool rom_is_animation(u32 pointer) {
    const u32 entry = resolve(pointer, 4);
    const u32 at = entry != 0 && entry % 4 == 0 ? resolve(gMachine.ram[entry / 4], 0x18) : 0;
    if (at == 0 || at % 4 != 0) {
        return false;
    }
    // flags, height | start, loop start | loop end, bones | values | index | length
    const u32 *anim = &gMachine.ram[at / 4];
    const s16 end = anim[2] >> 16;
    const s16 bones = anim[2] & 0xFFFF;
    if (end <= 0 || end > 4000 || bones <= 0 || bones > 100 || anim[0] >> 16 > 0xFF) {
        return false;
    }
    const u32 index = resolve(anim[4], (bones + 1) * 12);
    if (index == 0) {
        return false;
    }
    for (s32 i = 0; i < (bones + 1) * 3; i++) {
        const u32 half = index + i * 4;
        const u16 frames = gMachine.ram[half / 4] >> (half & 2 ? 0 : 16);
        const u32 next = half + 2;
        const u16 start = gMachine.ram[next / 4] >> (next & 2 ? 0 : 16);
        if (resolve(anim[3], (start + frames) * 2u) == 0) {
            return false;
        }
    }
    return true;
}

/** For the tests, which look at the memory. */
extern "C" SM64_BRIDGE_API struct Machine *sm64_rom_get_machine(void) {
    return &gMachine;
}
