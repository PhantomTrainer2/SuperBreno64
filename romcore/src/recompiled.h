// Hacks that were built again from the source of the game, where nothing is in its original place.
#ifndef ROMCORE_RECOMPILED_H
#define ROMCORE_RECOMPILED_H

#include "rom.h"

/** The signature of some instructions, in symbols.cpp. Changes them. */
u32 rom_sign(u32 *words, u32 count);

/** Reads the names of the functions, if the ROM has them. */
bool recompiled_read_names(const u8 *rom, u32 size);
/** How many of the functions of the original the ROM has anywhere, out of 100. */
u32 recompiled_count_contents(const u8 *rom, u32 size);
/** Fills gSymbols, once the code of the game is in the memory. */
bool recompiled_find_symbols(void);
bool recompiled_find_menu(void);

/** What the nodes of the scene are and have; it runs functions of the ROM. */
bool recompiled_find_nodes(void);

/** In scripts.cpp. They are only in the memory once a level is. */
void recompiled_forget_scripts(void);
bool recompiled_find_scripts(void);

/** In drawing.cpp. The type of the nodes that are in a batch, or 0, and where they say which. */
void recompiled_find_drawing(u32 batchType, u32 batchField);
void recompiled_forget_drawing(void);
void recompiled_begin_drawing(const GraphNode *masterList);
/** What will be drawn if the list is added there, and its layer, or NULL. */
const Gfx *recompiled_get_drawn(u32 where, u32 list, s16 *layer);

/** The character of the game for what is there in a text of the ROM. */
u8 recompiled_read_character(const u8 *text);

u32 recompiled_find_function(const char *name);
/** The name of the function that starts at an address, or NULL. */
const char *recompiled_name_of(u32 address);
/** Where a field that *variable points to is, given where the original has it. */
u32 recompiled_offset_through(Symbol variable, u32 original);

#endif
