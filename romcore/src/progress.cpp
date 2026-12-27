// What a save has of the stars, for the players of a room to share. The struct of the API has the
// courses of the original; some hacks have more, in a save of their own, so here everything goes
// through the functions of the ROM. The bytes are: flags, stars of each course, coins of 15 courses.

#include "rom.h"
#include "headless_internal.h"

#define FIRST_STARS 4
#define COIN_SCORES 15
#define MAX_COURSES 128


// Each player loses and finds their own cap
#define SHARED_FLAGS (~(u32) (SAVE_FLAG_CAP_ON_GROUND | SAVE_FLAG_CAP_ON_KLEPTO | SAVE_FLAG_CAP_ON_UKIKI | SAVE_FLAG_CAP_ON_MR_BLIZZARD))

/** From what the ROM signs of a file: the cap's place, the flags, the stars and the signature. */
static u32 count_courses(void) {
    if (rom_is_unchanged(SYM_save_file_get_star_flags)) {
        return COURSE_COUNT;
    }
    const u32 at = gSymbols[SYM_save_file_do_save];
    u32 size = 0;
    for (u32 i = 0; i < 40; i++) {
        const u32 word = machine_peek(at + i * 4);
        if (word >> 16 == 0x2405) { // addiu a1, zero, size
            size = word & 0xFFFF;
        } else if (word == 0x24064441 && size > 16 && size - 16 <= MAX_COURSES) { // SAVE_FILE_MAGIC
            return size - 16;
        }
    }
    return COURSE_COUNT;
}

static s32 get_file(void) {
    return gCurrSaveFileNum - 1;
}

/** Returns how many bytes there are, or 0 if the game is not being played. */
extern "C" SM64_BRIDGE_API int32_t sm64_rom_get_progress(uint8_t *out, uint32_t capacity) {
    if (gMachine.ram == NULL || gMachine.failed || gMarioObject == NULL) {
        return 0;
    }
    rom_open_windows();
    const u32 courses = count_courses(), size = FIRST_STARS + courses + COIN_SCORES;
    if (out == NULL || capacity < size) {
        return 0;
    }
    memset(out, 0, size);
    const u32 flags = save_file_get_flags() & SHARED_FLAGS;
    memcpy(out, &flags, sizeof(flags));
    for (u32 i = 0; i < courses; i++) {
        out[FIRST_STARS + i] = save_file_get_star_flags(get_file(), i);
    }
    for (u32 i = 0; i < COIN_SCORES && courses == COURSE_COUNT; i++) { // the bigger ones have no room for them
        out[FIRST_STARS + courses + i] = save_file_get_course_coin_score(get_file(), i);
    }
    return size;
}

/** Adds what is missing. Returns 1 if there was something, 0 if not, or an error. */
extern "C" SM64_BRIDGE_API int32_t sm64_rom_merge_progress(const uint8_t *in, uint32_t size) {
    static u8 now[FIRST_STARS + MAX_COURSES + COIN_SCORES];
    if (in == NULL || size != (u32) sm64_rom_get_progress(now, sizeof(now))) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    const u32 courses = size - FIRST_STARS - COIN_SCORES;
    if (courses == COURSE_COUNT) {
        SM64Progress progress;
        static_assert(sizeof(progress) >= FIRST_STARS + COURSE_COUNT + COIN_SCORES);
        memset(&progress, 0, sizeof(progress));
        memcpy(&progress, in, size);
        return sm64_bridge_merge_progress(&progress);
    }
    u32 before, flags;
    memcpy(&before, now, sizeof(before));
    memcpy(&flags, in, sizeof(flags));
    flags = (flags & SHARED_FLAGS) | before;
    // A key is spent when it opens its door
    u32 spent = 0;
    if (flags & SAVE_FLAG_UNLOCKED_BASEMENT_DOOR) {
        spent |= SAVE_FLAG_HAVE_KEY_1;
    }
    if (flags & SAVE_FLAG_UNLOCKED_UPSTAIRS_DOOR) {
        spent |= SAVE_FLAG_HAVE_KEY_2;
    }
    flags &= ~spent;
    bool changed = flags != before;
    if (changed) {
        save_file_set_flags(flags);
        save_file_clear_flags(spent);
    }
    for (u32 i = 0; i < courses; i++) {
        const u8 stars = in[FIRST_STARS + i];
        if (stars & ~now[FIRST_STARS + i]) {
            save_file_set_star_flags(get_file(), i, stars);
            changed = true;
        }
    }
    if (!changed) {
        return 0;
    }
    gMarioState->numStars = save_file_get_total_star_count(get_file(), COURSE_MIN - 1, COURSE_MAX - 1);
    save_file_do_save(get_file());
    return gMachine.failed ? SM64_BRIDGE_ERR_FATAL : 1;
}
