#ifndef HEADLESS_INTERNAL_H
#define HEADLESS_INTERNAL_H

#include <stdbool.h>

#include "headless_hooks.h"
#include "sm64_bridge.h"

struct GraphNode;

// headless_platform.c

/** Runs fn. Returns false if it was aborted by headless_abort(). */
bool headless_run_guarded(void (*fn)(void));
/** Records the message and unwinds to headless_run_guarded(). */
void headless_abort(int32_t code, const char *fmt, ...) __attribute__((noreturn, format(printf, 2, 3)));
void headless_set_error(int32_t code, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
int32_t headless_error_code(void);
const char *headless_error_message(void);

/** Points the filesystem layer at the given save directory, creating it if needed. */
bool headless_fs_init(const char *saveDir);
void headless_set_pad(s8 stickX, s8 stickY, u16 buttons);

// headless_entry.c

extern s32 gHeadlessSkipIntro;

// level_mesh.c

/** Finds the first node of a type in the scene graph, ignoring objects. */
struct GraphNode *headless_find_node(struct GraphNode *first, s16 type);
/** Detects area changes; call once after every step. */
void level_mesh_update(void);
uint32_t level_mesh_generation(void);
void level_mesh_get(SM64LevelMesh *out);
void level_mesh_get_view(SM64LevelInfo *out);
/** Extracts lists[0]; the others are the ones drawn before it, most recent first. */
/** Whether the list this node builds every frame is geometry, and not just state for the next ones. */
bool level_mesh_is_geometry(const struct GraphNodeGenerated *node);
/** Builds the list of such a node, at rest. scroll gets its texture speed. */
Gfx *level_mesh_generate(const struct GraphNodeGenerated *node, f32 *scroll);
void level_mesh_get_lists(const Gfx *const *lists, s32 count, s16 layer, f32 scroll,
                          SM64LevelMesh *out);
int32_t level_mesh_get_paintings(SM64PaintingState *out, int32_t max);
void level_mesh_free(void);

// object_draws.c

/** Call before every step. */
void object_draws_begin_frame(void);
/** Forgets the meshes, which belong to the previous area. */
void object_draws_reset(void);
int32_t object_draws_add_models(void);
int32_t object_draws_get(SM64ObjectDraw *out, int32_t max);
int32_t object_shadows_get(SM64ObjectShadow *out, int32_t max);
bool object_draws_get_mesh(int32_t mesh_id, SM64LevelMesh *out);

// far_objects.c

/** Call before every step. */
void far_objects_begin_frame(void);
/** Whether an object appears, far away or not. */
bool far_objects_is_shown(const struct Object *obj);
/** The frame an object is drawn in: the game does not move the ones far away. */
s16 far_objects_get_anim_frame(const struct Object *obj);
/** What the game has not created yet, by index, or NULL. */
const struct Object *far_objects_get_spawn(s32 index);
s32 far_objects_get_capacity(void);
/** The room the player looks at from elsewhere than the game, or 0. */
s32 far_objects_get_view_room(void);
/** Whether the level is seen from somewhere other than the camera of the game. */
bool far_objects_has_view(void);
/** The index of one of these, or -1 if it is something else. */
s32 far_objects_find_spawn(const struct Object *obj);

// rules.c

/** Whether the match has no such object. */
bool rules_hides(const struct Object *obj);

void rules_before_step(void);
void rules_after_step(void);
/** The act the match is on, or 0 to let the player choose. */
s32 rules_get_act(void);

/** The players around, one by one, if the cap may touch them. NULL after the last. */
const f32 *rules_get_rival(s32 index, s32 *id);
/** The cap touched a player. Returns whether it counts. */
bool rules_cap_hit(s32 id);
void rules_check_target(const struct Object *obj);

// modern_moves.c

/** SM64_EXTRA_* held in this tick. */
void modern_moves_set_extra(u16 extra);

// characters.c

/** SM64_ABILITY_* in use. */
s32 characters_get_ability(void);

// cappy.c

void cappy_update(void);

// captures.c

/** Whether Mario is inside the enemy he controls. */
bool captures_hide_mario(void);

// puppets.c

void puppets_before_step(void);
void puppets_follow_mario(void);
bool puppets_hide_mario(void);
bool puppets_is_puppet(const struct Object *obj);
/** The behavior of the object it looks like, or its own if it is not one of these. */
const BehaviorScript *puppets_get_behavior(const struct Object *obj);
bool puppets_can_look_like(const struct Object *obj);
bool puppets_describe(const struct Object *obj, const Vec3f feet, SM64Look *out);
void puppets_animate(struct Object *obj, s32 index);
/** Gives obj an animation of the ones that a behavior loads. */
void puppets_load_animation(struct Object *obj, const BehaviorScript *script, s32 index);

// modern_camera.c

bool modern_camera_is_free(void);

#endif // HEADLESS_INTERNAL_H
