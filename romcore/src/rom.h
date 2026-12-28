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
/** Whether it was built again from source, so that only recompiled.h can find things in it. */
bool rom_is_recompiled(void);
/** Whether the ROM has the function as the original game does. Only after it started. */
bool rom_is_unchanged(Symbol function);
/** Whether there is an animation in what a pointer to its pointer leads to. */
bool rom_is_animation(u32 pointer);
/** What a layer is in the original. */
s16 rom_layer(s32 layer);
/** The list that a node draws, with what it is made of. */
const Gfx *rom_node_list(const GraphNode *node);
/** Whether it was built for the frame. */
bool rom_is_in_pool(const void *address);

/** Whether what is drawn is where it is in the world, instead of as the camera sees it. */
bool rom_has_world_matrices(void);

/** What comes after a warp of the area's list. Some hacks do not keep the object in them. */
const struct ObjectWarpNode *rom_get_next_warp(const struct ObjectWarpNode *warp);

/** The collision: first the triangles that never move, gNumStaticSurfaces of them, then the others. */
const Surface *rom_get_surface(s32 i);
void rom_install_hooks(void);
void rom_install_fast_functions(void);
/** Whether the title screen and the choice of file are over. */
bool rom_is_past_intro(void);
void rom_open_windows(void);

extern f32 gRomAspectRatio;

#endif
