// Replaces levels/entry.c in the headless build. The original entry script is
// still compiled in and used unless a direct boot was requested.

#include <ultra64.h>
#include "sm64.h"
#include "segment_symbols.h"
#include "level_commands.h"
#include "level_table.h"

#include "levels/scripts.h"

#include "headless_hooks.h"
#include "headless_internal.h"

#define level_script_entry headless_original_entry
#include "levels/entry.c"
#undef level_script_entry

s32 gHeadlessSkipIntro = FALSE;

s32 headless_boot_mode(UNUSED s16 arg, UNUSED s32 reg) {
    return gHeadlessSkipIntro;
}

extern void game_exit(void); // pc_main.c

s32 headless_leave_game(UNUSED s16 arg, UNUSED s32 reg) {
    if (gHeadlessSkipIntro) {
        game_exit();
    }
    return 0;
}

// Same tail as level_main_menu_entry_1 after a file is selected.
const LevelScript headless_direct_boot[] = {
    INIT_LEVEL(),
    CLEAR_LEVEL(),
    SLEEP_BEFORE_EXIT(/*frames*/ 1),
    SET_REG(/*value*/ LEVEL_CASTLE_GROUNDS),
    EXIT_AND_EXECUTE(/*seg*/ 0x15, _scriptsSegmentRomStart, _scriptsSegmentRomEnd, level_main_scripts_entry),
};

// Without the title screen, a game over goes back to the castle with new lives.
const LevelScript headless_game_over[] = {
    CALL(/*arg*/ 0, /*func*/ headless_boot_mode),
    JUMP_IF(/*op*/ OP_NEQ, /*arg*/ 0, headless_direct_boot),
    EXIT_AND_EXECUTE(/*seg*/ 0x14, _introSegmentRomStart, _introSegmentRomEnd, level_intro_entry_3),
};

// EXIT_AND_EXECUTE needs a stack frame, which only EXECUTE creates.
const LevelScript headless_run_direct_boot[] = {
    EXECUTE(/*seg*/ 0x14, NULL, NULL, headless_direct_boot),
    JUMP(/*target*/ headless_original_entry),
};

const LevelScript level_script_entry[] = {
    CALL(/*arg*/ 0, /*func*/ headless_boot_mode),
    JUMP_IF(/*op*/ OP_NEQ, /*arg*/ 0, headless_run_direct_boot),
    JUMP(/*target*/ headless_original_entry),
};
