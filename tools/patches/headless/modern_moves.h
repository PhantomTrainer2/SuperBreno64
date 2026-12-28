#ifndef MODERN_MOVES_H
#define MODERN_MOVES_H

// Shared by modern_moves.c, cappy.c and captures.c

#include <stdbool.h>

#include <ultra64.h>
#include "sm64.h"

#include "headless_internal.h"

#define ACT_CAP_THROW SM64_ACT_CAP_THROW
#define ACT_ROLLING SM64_ACT_ROLLING
#define ACT_GROUND_SPIN SM64_ACT_GROUND_SPIN
#define ACT_CAP_REEL SM64_ACT_CAP_REEL
#define ACT_CAPTURED SM64_ACT_CAPTURED
#define ACT_CAP_THROW_AIR SM64_ACT_CAP_THROW_AIR
#define ACT_CAP_BOUNCE SM64_ACT_CAP_BOUNCE
#define ACT_GROUND_POUND_JUMP SM64_ACT_GROUND_POUND_JUMP
#define ACT_SPIN_JUMP SM64_ACT_SPIN_JUMP
#define ACT_WALL_SLIDE SM64_ACT_WALL_SLIDE
#define ACT_ROLL_AIR SM64_ACT_ROLL_AIR
#define ACT_CAPTURED_AIR SM64_ACT_CAPTURED_AIR

// modern_moves.c

bool modern_moves_enabled(void);
void modern_moves_reset(void);
/** Whether the game is running, and not paused, talking or changing levels. */
bool modern_moves_is_playing(void);
/** The gravity of the next perform_air_step(), in units per tick^2, instead of the game's. */
void modern_moves_set_gravity(f32 gravity, f32 maxFallSpeed);
void modern_moves_clear_gravity(void);
/** Turns and speeds up like on foot. */
void modern_moves_steer(struct MarioState *m, f32 maxSpeed, f32 accel, f32 brake, s16 maxTurn);
/** Bounces off the cap, his own or somebody else's. */
void modern_moves_bounce(struct MarioState *m);
bool modern_moves_can_bounce(const struct MarioState *m);

/** Whether the button that throws the cap is still held. */
bool modern_moves_holds_throw(void);

// cappy.c

void cappy_reset(void);
bool cappy_is_home(void);
bool cappy_throw(struct MarioState *m, s32 kind);
/** Asks the cap, already in the air, to look for something to hit. */
void cappy_seek(struct MarioState *m);
/** Asks Cappy to wait for a dive. Returns whether he is ahead of Mario and will. */
bool cappy_meet(struct MarioState *m);
const f32 *cappy_get_meeting_point(void);
/** Puts the cap on a captured enemy, or sends it back from there. */
void cappy_set_on_enemy(const Vec3f pos, s16 yaw);
void cappy_return_from(const Vec3f pos);
s32 cappy_act_reel(struct MarioState *m);

// captures.c

/** For the behavior of an enemy that is somebody else's for a while. */
const BehaviorScript *captures_get_held_script(void);
void captures_reset(void);
/** Starts controlling an enemy, if it is one of those that can be. */
bool captures_take(struct MarioState *m, struct Object *obj);
bool captures_is_target(const struct Object *obj);
bool captures_active(void);
const Vec3f *captures_get_target(void);
/** Mario got to the enemy. */
void captures_begin(struct MarioState *m);
s32 captures_act(struct MarioState *m);
/** Notices when something in the game took Mario out of the enemy. */
void captures_update(void);

/** Attacks an object as the game would after a punch from Mario. */
void cappy_attack(struct Object *obj, s16 yaw, s32 attack);
bool cappy_is_attackable(const struct Object *obj);
bool cappy_is_boss(const struct Object *obj);
bool cappy_overlaps(const struct Object *obj, const Vec3f pos, f32 radius, f32 halfHeight);

#endif // MODERN_MOVES_H
