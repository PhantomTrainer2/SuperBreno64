#ifndef HEADLESS_HOOKS_H
#define HEADLESS_HOOKS_H

// Calls made by the game's own code when built with HEADLESS_DLL

#include <types.h>

#include "engine/graph_node.h"

/** Every display list the scene graph draws, with its matrix in camera space. */
void headless_on_display_list(void *displayList, s16 layer, Mat4 mtx);
void headless_set_billboard(s32 active);
void headless_on_shadow(Vec3f pos, f32 scale, u8 solidity, s8 type);

/** If the API asked for a warp, returns true and its level, area and node. */
s32 headless_take_warp(s16 warp[3]);

/** Texture speed of a moving texture, in 1/1024 of its width per tick. Defined in moving_texture.c. */
s32 headless_moving_texture_speed(u32 id, GraphNodeFunc func);

/** Defined in star_select.c. */
void headless_get_star_select(s32 *visible, s32 *selected);

#endif // HEADLESS_HOOKS_H
