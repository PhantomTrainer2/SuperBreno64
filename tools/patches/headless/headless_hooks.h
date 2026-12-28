#ifndef HEADLESS_HOOKS_H
#define HEADLESS_HOOKS_H

// Calls made by the game's own code when built with HEADLESS_DLL

#include <types.h>

#include "engine/graph_node.h"

/** Every display list the scene graph draws, with its matrix in camera space. */
void headless_on_display_list(void *displayList, s16 layer, Mat4 mtx);
void headless_set_billboard(s32 active);
/** The node whose function built the next display list, or NULL. */
void headless_set_generated(const struct GraphNodeGenerated *node);
/** The matrix that lays Mario on a slope, in the world. */
void headless_on_mario_matrix(Mat4 mtx);
void headless_on_shadow(Vec3f pos, f32 scale, u8 solidity, s8 type);

/** If the API asked for a warp, returns true and its level, area and node. */
s32 headless_take_warp(s16 warp[3]);

/** Act to enter without showing the star select screen, or 0. */
s32 headless_get_forced_act(void);

/** The end of the game or "save and quit": the title screen belongs to the program. */
s32 headless_leave_game(s16 arg, s32 reg);

/** Whether the menu after a star answers itself with "continue, don't save". */
s32 headless_skips_save_menu(void);

/** What follows a game over. */
extern const LevelScript headless_game_over[];

/** Keeps a warp inside the level the match is locked to. Returns true if it must reload the level. */
s32 headless_lock_warp(s16 *level, s16 *area, s16 *node);

/** Whether the star with these parameters is not the one the match is about. */
s32 headless_is_star_hidden(u32 behParams);

/** Whether to draw a node: the objects that are only far away, too. */
s32 headless_is_drawn(const struct GraphNode *node);
enum { HEADLESS_NOT_SHOWN, HEADLESS_SHOWN_IN_VIEW, HEADLESS_SHOWN };
/** Whether an object appears: if the game's camera sees it, wherever that is, or never. */
s32 headless_get_visibility(const struct GraphNodeObject *node);
/** Around the drawing of an object. If the first returns true, the second must be called. */
s32 headless_begin_far_object(struct Object *obj);
void headless_end_far_object(struct Object *obj);
/** What the game will create when Mario gets close, one by one from *index = 0; NULL after the last. */
struct Object *headless_next_far_spawn(s32 *index);

struct Camera;

/** The free camera: updates it after the game's, and puts its view in the scene graph. */
void headless_update_camera(struct Camera *c, s32 justCreated);
void headless_place_camera(struct GraphNodeCamera *node);

/** Texture speed of a moving texture, in 1/1024 of its width per tick. Defined in moving_texture.c. */
s32 headless_moving_texture_speed(u32 id, GraphNodeFunc func);

/** Before a sound is played. Returns true if it is a voice that is not to be heard. */
s32 headless_replace_voice(s32 soundBits);

/** Defined in star_select.c. */
void headless_get_star_select(s32 *visible, s32 *selected);

struct MarioState;

// The modern movement. In the classic one, these leave everything to the game.

/** Gives an action its own speeds, over the game's. oldForwardVel is from before them. */
s32 headless_start_action(struct MarioState *m, u32 action, u32 actionArg, f32 oldForwardVel);
/** What the buttons start, before the current action runs. */
void headless_before_actions(struct MarioState *m);
/** Runs the current action if it is not the game's; inLoop is what the game's functions return. */
s32 headless_execute_action(struct MarioState *m, s32 *inLoop);
s32 headless_apply_gravity(struct MarioState *m);
s32 headless_update_walking_speed(struct MarioState *m);
f32 headless_get_stop_decel(void);
s32 headless_skips_braking(void);
s32 headless_can_pick_up(const struct MarioState *m);

#endif // HEADLESS_HOOKS_H
