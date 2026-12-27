// What stands in for the program around the game: how it starts, steps, fails and sounds.
#ifndef ROMCORE_ROM_H
#define ROMCORE_ROM_H

#include "game.h"
#include "sm64_bridge.h"

/** Notes what sm64_bridge_init() was asked for. */
void rom_configure(const char *saveDirectory, bool skipIntro, f32 aspectRatio);
bool rom_skips_intro(void);
// These two may only run inside headless_run_guarded()
void rom_boot(void);
void rom_step(void);
void rom_shut_down(void);

s32 rom_audio_available(void);
s32 rom_read_audio(s16 *out, s32 maxFrames);

/** A text of the game, copied to where its bytes are in order. Valid until a few more are asked for. */
const u8 *rom_text(u32 address);

/** Finds what the rest needs in the ROM's code. Returns why it cannot run, or NULL if it can. */
const char *rom_find_symbols(const u8 *rom, u32 size);
/** Whether the ROM has the function as the original game does. Only after it started. */
bool rom_is_unchanged(Symbol function);
/** Whether there is an animation in what a pointer to its pointer leads to. */
bool rom_is_animation(u32 pointer);
void rom_install_hooks(void);
void rom_install_fast_functions(void);
/** Whether the title screen and the choice of file are over. */
bool rom_is_past_intro(void);
void rom_open_windows(void);

extern f32 gRomAspectRatio;

#endif
