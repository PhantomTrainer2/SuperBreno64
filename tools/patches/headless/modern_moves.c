// Movement in the style of Super Mario Odyssey, written on top of the game's own steps,
// collision and interactions. The classic movement never gets here.
//
// Speeds are in SM64 units per tick of 1/30 s, and accelerations per tick^2.

#include "characters.h"

#include "audio/external.h"
#include "behavior_data.h"
#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/camera.h"
#include "game/game_init.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/mario_step.h"
#include "game/object_list_processor.h"
#include "mario_animation_ids.h"
#include "surface_terrains.h"

extern s16 gMenuMode; // ingame_menu.c
extern s16 gDialogID;
// mario_actions_airborne.c
s32 lava_boost_on_wall(struct MarioState *m);
s32 check_horizontal_wind(struct MarioState *m);
s32 check_common_airborne_cancels(struct MarioState *m);
s32 check_kick_or_dive_in_air(struct MarioState *m);
void play_flip_sounds(struct MarioState *m, s16 frame1, s16 frame2, s16 frame3);
// mario_actions_moving.c
s32 check_common_moving_cancels(struct MarioState *m);
s32 should_begin_sliding(struct MarioState *m);
void apply_slope_accel(struct MarioState *m);
// interaction.c
u32 mario_check_object_grab(struct MarioState *m);
void mario_grab_used_object(struct MarioState *m);

#define RUN_SPEED 28.0f
#define SLOW_RUN_SPEED 22.0f
#define RUN_START_SPEED 6.0f
#define RUN_ACCEL 1.1f
#define STOP_DECEL 5.6f

#define AIR_ACCEL_FRONT 2.0f
#define AIR_ACCEL_BACK 4.0f
#define AIR_ACCEL_SIDE 1.2f
#define AIR_MIN_TOP_SPEED 22.0f
#define AIR_MAX_TOP_SPEED 60.0f
#define FALL_GRAVITY 6.0f
#define MAX_FALL_SPEED 70.0f
#define HOLD_TICKS 5 // holding A keeps the first ticks of a jump free from gravity

#define ROLL_SPEED 40.0f
#define ROLL_BOOST_SPEED 60.0f
#define ROLL_END_SPEED 34.0f
#define ROLL_MAX_SPEED 70.0f
#define ROLL_MIN_TICKS 22
#define ROLL_PUSH_INTERVAL 15 // between one push and the next

#define WALL_KICK_LOCK_TICKS 12 // the stick does nothing just after leaving a wall

#define THROW_RELEASE_TICK 3
#define THROW_END_TICK 9
#define AIR_THROW_RELEASE_TICK 2
#define AIR_THROW_END_TICK 7

#define SPIN_TICKS 45
#define FULL_TURN 0x10000
#define POUND_JUMP_TICKS 15

enum { MODERN_DIVE_ARG = 2 };

static bool sModern = false;
static f32 sSideVel;       // sideways, to Mario's right
static f32 sTopSpeed;      // in this jump
static f32 sGravity = FALL_GRAVITY;
static s32 sHoldTicks;
static bool sHasGravity = false; // the current step uses the two below
static f32 sStepGravity, sStepMaxFall;
static bool sAirThrowUsed, sBounceUsed;
static s16 sWallYaw;       // away from the last wall touched
static s32 sWallTimer;
static s32 sWallKickTimer; // while the stick does nothing
static s32 sRollTimer;     // until the next push
// The last wall kicked since Mario was on the ground, which he cannot climb by kicking it again
static struct {
    bool known;
    s16 yaw;
    Vec3f pos;
    f32 height; // of the first kick
} sKickedWall;
static s32 sPoundTimer;    // since the ground pound landed
static u16 sExtra, sExtraPressed;
// Turning the stick around makes Mario spin
static s16 sStickYaw;
static s32 sStickTurn, sStickRest;

int32_t sm64_bridge_set_movement(int32_t mode) {
    if (mode < SM64_MOVEMENT_CLASSIC || mode > SM64_MOVEMENT_MODERN) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    sModern = mode == SM64_MOVEMENT_MODERN;
    return SM64_BRIDGE_OK;
}

bool modern_moves_enabled(void) {
    return sModern;
}

void modern_moves_set_extra(u16 extra) {
    sExtraPressed = extra & ~sExtra;
    sExtra = extra;
}

bool modern_moves_is_playing(void) {
    return gMarioObject != NULL && gCurrentArea != NULL && gCurrentArea->camera != NULL
           && gMarioState->action != ACT_UNINITIALIZED && gMenuMode == -1 && gDialogID == -1
           && !(gTimeStopState & TIME_STOP_ENABLED);
}

void modern_moves_reset(void) {
    sSideVel = 0.0f;
    sTopSpeed = AIR_MIN_TOP_SPEED;
    sGravity = FALL_GRAVITY;
    sHoldTicks = 0;
    sAirThrowUsed = sBounceUsed = false;
    sWallTimer = sWallKickTimer = sRollTimer = sStickTurn = 0;
    sKickedWall.known = false;
    characters_reset();
}

bool modern_moves_holds_throw(void) {
    const struct Controller *pad = gMarioState->controller;
    return (sExtra & (SM64_EXTRA_THROW_UP | SM64_EXTRA_THROW_DOWN)) || (pad != NULL && (pad->buttonDown & B_BUTTON));
}

static f32 clampf(f32 value, f32 low, f32 high) {
    return value < low ? low : value > high ? high : value;
}

static f32 approach(f32 value, f32 target, f32 step) {
    return value < target ? MIN(value + step, target) : MAX(value - step, target);
}

static bool is_on_ground(const struct MarioState *m) {
    const u32 group = m->action & ACT_GROUP_MASK;
    return group == ACT_GROUP_STATIONARY || group == ACT_GROUP_MOVING;
}

static void play_voice(struct MarioState *m, s32 sound) {
    play_sound(sound, m->marioObj->header.gfx.cameraToObject);
}

// Gravity

void modern_moves_set_gravity(f32 gravity, f32 maxFallSpeed) {
    sHasGravity = true;
    sStepGravity = gravity;
    sStepMaxFall = maxFallSpeed;
}

void modern_moves_clear_gravity(void) {
    sHasGravity = false;
}

s32 headless_apply_gravity(struct MarioState *m) {
    const f32 poundSpeed = -90.0f;
    if (characters_apply_gravity(m, sHasGravity ? sStepGravity : 0.0f, sHasGravity ? sStepMaxFall : 0.0f)) {
        return TRUE;
    }
    if (sHasGravity) {
        m->vel[1] = MAX(m->vel[1] - sStepGravity, -sStepMaxFall);
        return TRUE;
    }
    if (sModern && m->action == ACT_GROUND_POUND && m->actionState == 1) {
        m->vel[1] = poundSpeed;
        return TRUE;
    }
    return FALSE;
}

// Starting actions

static void start_air(struct MarioState *m, f32 velY, f32 gravity, s32 holdTicks) {
    if (m->squishTimer != 0 || m->quicksandDepth > 1.0f) {
        velY *= 0.5f;
        holdTicks = 0;
    }
    m->vel[1] = velY;
    sGravity = gravity;
    sHoldTicks = holdTicks;
    sTopSpeed = clampf(ABS(m->forwardVel), AIR_MIN_TOP_SPEED, AIR_MAX_TOP_SPEED);
    m->marioObj->header.gfx.unk38.animID = -1;
}

/** Whether the action started here, and the game's own speeds for it do not apply. */
static s32 start_modern_action(struct MarioState *m, u32 action, u32 actionArg, f32 oldForwardVel) {
    const bool wasModernAir = (m->action & ACT_FLAG_AIR) && m->action != ACT_WALL_SLIDE;

    if (action == ACT_CAP_BOUNCE) {
        const f32 power = 44.0f, gravity = 5.2f;
        start_air(m, power, gravity, 0);
        sTopSpeed = MAX(sTopSpeed, 32.0f);
    } else if (!sModern) {
        return FALSE;
    } else {
        if (!wasModernAir || action == ACT_WALL_KICK_AIR || action == ACT_DIVE) {
            sSideVel = 0.0f;
        }
        switch (action) {
            case ACT_JUMP:
                m->forwardVel = oldForwardVel;
                start_air(m, 34.0f + 5.0f * clampf(m->forwardVel / RUN_SPEED, 0.0f, 1.0f), 6.0f, HOLD_TICKS);
                break;
            case ACT_DOUBLE_JUMP:
                m->forwardVel = oldForwardVel;
                start_air(m, 42.0f, 6.0f, HOLD_TICKS);
                break;
            case ACT_TRIPLE_JUMP:
                m->forwardVel = oldForwardVel;
                start_air(m, 50.0f, 4.0f, HOLD_TICKS);
                break;
            case ACT_BACKFLIP:
                m->forwardVel = -10.0f;
                start_air(m, 64.0f, 4.0f, 0);
                sTopSpeed = 18.0f;
                break;
            case ACT_SIDE_FLIP:
                m->faceAngle[1] = m->intendedYaw;
                m->forwardVel = 18.0f;
                start_air(m, 64.0f, 4.0f, 0);
                break;
            case ACT_LONG_JUMP:
                m->forwardVel = clampf(MAX(oldForwardVel, 28.0f) + 8.0f, 36.0f, 46.0f);
                start_air(m, 24.0f, 1.92f, 0);
                break;
            case ACT_WALL_KICK_AIR:
                m->forwardVel = 17.2f;
                start_air(m, 46.0f, 3.8f, 0);
                m->wallKickTimer = 0;
                break;
            case ACT_GROUND_POUND_JUMP:
                m->forwardVel = 0.0f;
                start_air(m, 80.0f, 6.0f, 0);
                break;
            case ACT_SPIN_JUMP:
                start_air(m, 40.0f, 1.6f, 0);
                sTopSpeed = 16.0f;
                break;
            case ACT_CAP_THROW_AIR: {
                const f32 lift = 12.0f;
                if (!sAirThrowUsed && m->vel[1] < lift) {
                    m->vel[1] = lift;
                }
                sAirThrowUsed = true;
                sHoldTicks = 0;
                break;
            }
            case ACT_DIVE:
                if (actionArg != MODERN_DIVE_ARG) {
                    return FALSE;
                }
                m->forwardVel = 40.0f;
                start_air(m, 56.0f, 8.0f, 0);
                m->faceAngle[0] = 0;
                break;
            case ACT_ROLL_AIR:
                m->vel[1] = 0.0f;
                sGravity = FALL_GRAVITY;
                break;
            case ACT_FREEFALL:
                if (!wasModernAir) {
                    sTopSpeed = clampf(ABS(m->forwardVel), AIR_MIN_TOP_SPEED, AIR_MAX_TOP_SPEED);
                }
                sGravity = FALL_GRAVITY;
                sHoldTicks = 0;
                break;
            default:
                return FALSE;
        }
    }
    m->peakHeight = m->pos[1];
    m->flags |= MARIO_UNKNOWN_08;
    return TRUE;
}

s32 headless_start_action(struct MarioState *m, u32 action, u32 actionArg, f32 oldForwardVel) {
    const s32 started = start_modern_action(m, action, actionArg, oldForwardVel);
    characters_start_action(m, action);
    return started;
}

/** After having moved, the next action waits for the next tick, as in the game's own
 *  functions: running it at once could go around in circles without ever ending. */
static s32 set_next_action(struct MarioState *m, u32 action, u32 actionArg) {
    set_mario_action(m, action, actionArg);
    return FALSE;
}

// On the ground

void modern_moves_steer(struct MarioState *m, f32 maxSpeed, f32 accel, f32 brake, s16 maxTurn) {
    const f32 target = m->input & INPUT_NONZERO_ANALOG ? maxSpeed * m->intendedMag / 32.0f : 0.0f;

    m->forwardVel = approach(m->forwardVel, target, m->forwardVel < target ? accel : brake);
    if (target > 0.0f) {
        m->faceAngle[1] =
            m->intendedYaw - approach_s32((s16) (m->intendedYaw - m->faceAngle[1]), 0, maxTurn, maxTurn);
    }
}

/** Replaces the way a run speeds up and turns. */
s32 headless_update_walking_speed(struct MarioState *m) {
    if (!sModern) {
        return FALSE;
    }
    const f32 top = m->floor != NULL && m->floor->type == SURFACE_SLOW ? SLOW_RUN_SPEED : RUN_SPEED;
    f32 target = top * m->intendedMag / 32.0f;
    if (m->quicksandDepth > 10.0f) {
        target *= 6.25f / m->quicksandDepth;
    }
    if (m->forwardVel < RUN_START_SPEED && m->forwardVel < target) {
        m->forwardVel = MIN(RUN_START_SPEED, target);
    } else if (m->forwardVel <= target) {
        m->forwardVel = MIN(m->forwardVel + RUN_ACCEL, target);
    } else {
        m->forwardVel = MAX(m->forwardVel - 1.0f, target);
    }
    const s16 maxTurn = m->forwardVel > 20.0f ? 0x0C00 : 0x1400;
    m->faceAngle[1] =
        m->intendedYaw - approach_s32((s16) (m->intendedYaw - m->faceAngle[1]), 0, maxTurn, maxTurn);
    apply_slope_accel(m);
    return TRUE;
}

/** How fast Mario stops after letting go of the stick. */
f32 headless_get_stop_decel(void) {
    return sModern ? STOP_DECEL : 1.0f;
}

s32 headless_skips_braking(void) {
    return sModern;
}

s32 headless_can_pick_up(const struct MarioState *m) {
    return sModern && (m->input & INPUT_B_PRESSED) && is_on_ground(m);
}

static s32 leave_ground(struct MarioState *m) {
    return set_mario_action(m, ACT_FREEFALL, 0);
}

static s32 end_on_ground(struct MarioState *m) {
    if (m->input & INPUT_NONZERO_ANALOG) {
        return set_mario_action(m, ACT_WALKING, 0);
    }
    return set_mario_action(m, m->forwardVel > 1.0f ? ACT_DECELERATING : ACT_IDLE, 0);
}

static s32 act_cap_throw(struct MarioState *m) {
    if (m->input & INPUT_OFF_FLOOR) {
        return leave_ground(m);
    }
    if (should_begin_sliding(m)) {
        return set_mario_action(m, ACT_BEGIN_SLIDING, 0);
    }
    if (m->actionTimer == 0) {
        play_voice(m, SOUND_MARIO_PUNCH_HOO);
        play_sound(SOUND_ACTION_THROW, m->marioObj->header.gfx.cameraToObject);
    }
    if (m->actionTimer == THROW_RELEASE_TICK || (m->input & (INPUT_A_PRESSED | INPUT_Z_PRESSED))) {
        if (m->actionState == 0) {
            cappy_throw(m, m->actionArg);
            m->actionState = 1;
        }
    }
    if (m->input & INPUT_A_PRESSED) {
        return set_jump_from_landing(m);
    }
    if (++m->actionTimer > THROW_END_TICK) {
        return end_on_ground(m);
    }
    modern_moves_steer(m, 0.8f * RUN_SPEED, RUN_ACCEL, 1.5f, 0x0600);
    apply_slope_accel(m);
    set_mario_animation(m, MARIO_ANIM_GROUND_THROW);
    switch (perform_ground_step(m)) {
        case GROUND_STEP_LEFT_GROUND:
            return set_next_action(m, ACT_FREEFALL, 0);
        case GROUND_STEP_HIT_WALL:
            m->forwardVel = MIN(m->forwardVel, 6.0f);
            break;
    }
    return FALSE;
}

static s32 act_rolling(struct MarioState *m) {
    if (m->input & INPUT_OFF_FLOOR) {
        return set_mario_action(m, ACT_ROLL_AIR, 0);
    }
    if (m->input & INPUT_A_PRESSED) {
        return set_jumping_action(m, m->input & INPUT_Z_DOWN ? ACT_LONG_JUMP : ACT_JUMP, 0);
    }
    if (m->actionState == 0) {
        m->actionState = 1;
        play_sound(SOUND_ACTION_SPIN, m->marioObj->header.gfx.cameraToObject);
        m->actionTimer = m->actionArg;
    } else if (m->actionTimer % 8 == 7) {
        play_sound(SOUND_ACTION_SPIN, m->marioObj->header.gfx.cameraToObject);
    }
    m->actionTimer++;

    const f32 downhill = m->floor->normal.x * sins(m->faceAngle[1]) + m->floor->normal.z * coss(m->faceAngle[1]);
    m->forwardVel += downhill * 4.0f;
    if (downhill < 0.05f) {
        const bool ending = m->actionTimer > ROLL_MIN_TICKS && !(m->input & INPUT_Z_DOWN);
        m->forwardVel *= ending ? 0.9f : 0.992f;
    }
    m->forwardVel = MIN(m->forwardVel, ROLL_MAX_SPEED);
    if (m->input & INPUT_NONZERO_ANALOG) {
        m->faceAngle[1] =
            m->intendedYaw - approach_s32((s16) (m->intendedYaw - m->faceAngle[1]), 0, 0x280, 0x280);
    }
    if (m->forwardVel < ROLL_END_SPEED && m->actionTimer > ROLL_MIN_TICKS) {
        return end_on_ground(m);
    }
    mario_set_forward_vel(m, m->forwardVel);
    m->vel[1] = 0.0f;
    mario_update_moving_sand(m);
    mario_update_windy_ground(m);
    m->particleFlags |= PARTICLE_DUST;
    set_mario_animation(m, MARIO_ANIM_FORWARD_SPINNING);
    switch (perform_ground_step(m)) {
        case GROUND_STEP_LEFT_GROUND:
            return set_next_action(m, ACT_ROLL_AIR, 0);
        case GROUND_STEP_HIT_WALL:
            mario_bonk_reflection(m, TRUE);
            m->particleFlags |= PARTICLE_VERTICAL_STAR;
            m->forwardVel = -16.0f;
            return set_next_action(m, ACT_GROUND_BONK, 0);
    }
    return FALSE;
}

static s32 act_ground_spin(struct MarioState *m) {
    const f32 maxSpeed = 16.0f;
    if (m->input & INPUT_OFF_FLOOR) {
        return leave_ground(m);
    }
    if (should_begin_sliding(m)) {
        return set_mario_action(m, ACT_BEGIN_SLIDING, 0);
    }
    if (m->input & INPUT_A_PRESSED) {
        return set_jumping_action(m, ACT_SPIN_JUMP, 0);
    }
    if (m->input & INPUT_Z_PRESSED) {
        return set_mario_action(m, ACT_CROUCH_SLIDE, 0);
    }
    if (m->actionTimer++ > SPIN_TICKS) {
        return end_on_ground(m);
    }
    modern_moves_steer(m, maxSpeed, 2.0f, 2.0f, 0x0400);
    apply_slope_accel(m);
    set_mario_animation(m, MARIO_ANIM_TWIRL);
    if (m->actionTimer % 12 == 1) {
        play_sound(SOUND_ACTION_SPIN, m->marioObj->header.gfx.cameraToObject);
    }
    if (perform_ground_step(m) == GROUND_STEP_LEFT_GROUND) {
        return set_next_action(m, ACT_FREEFALL, 0);
    }
    return FALSE;
}

/** Sliding on the belly after a dive. */
static s32 act_dive_landing(struct MarioState *m) {
    if (m->input & INPUT_A_PRESSED) {
        return set_jumping_action(m, ACT_JUMP, 0);
    }
    play_mario_landing_sound_once(m, SOUND_ACTION_TERRAIN_BODY_HIT_GROUND);
    if (mario_check_object_grab(m)) {
        mario_grab_used_object(m);
        m->marioBodyState->grabPos = GRAB_POS_LIGHT_OBJ;
        return TRUE;
    }
    m->forwardVel = approach(m->forwardVel, 0.0f, 2.0f);
    if (m->input & INPUT_NONZERO_ANALOG) {
        m->faceAngle[1] =
            m->intendedYaw - approach_s32((s16) (m->intendedYaw - m->faceAngle[1]), 0, 0x200, 0x200);
    }
    if (m->forwardVel < 8.0f) {
        return set_mario_action(m, ACT_STOMACH_SLIDE_STOP, 0);
    }
    apply_slope_accel(m);
    set_mario_animation(m, MARIO_ANIM_DIVE);
    m->particleFlags |= PARTICLE_DUST;
    switch (perform_ground_step(m)) {
        case GROUND_STEP_LEFT_GROUND:
            return set_next_action(m, ACT_FREEFALL, 0);
        case GROUND_STEP_HIT_WALL:
            mario_set_forward_vel(m, 0.0f);
            break;
    }
    return FALSE;
}

// In the air

static void move_in_air(struct MarioState *m, f32 front, f32 back, f32 side) {
    if (check_horizontal_wind(m)) {
        return;
    }
    if (m->input & INPUT_NONZERO_ANALOG) {
        const s16 angle = m->intendedYaw - m->faceAngle[1];
        const f32 mag = m->intendedMag / 32.0f;
        const f32 forward = coss(angle) * mag;
        m->forwardVel += forward * (forward * m->forwardVel < 0.0f ? back : front);
        sSideVel += sins(angle) * mag * side;
    }
    const f32 speed = sqrtf(m->forwardVel * m->forwardVel + sSideVel * sSideVel);
    if (speed > sTopSpeed) {
        m->forwardVel *= sTopSpeed / speed;
        sSideVel *= sTopSpeed / speed;
    }
    m->slideVelX = m->forwardVel * sins(m->faceAngle[1]) + sSideVel * coss(m->faceAngle[1]);
    m->slideVelZ = m->forwardVel * coss(m->faceAngle[1]) - sSideVel * sins(m->faceAngle[1]);
    m->vel[0] = m->slideVelX;
    m->vel[2] = m->slideVelZ;
}

static s32 step_in_air(struct MarioState *m, u32 stepArg) {
    const bool gliding = (m->flags & MARIO_WING_CAP) && m->vel[1] < 0.0f && (m->input & INPUT_A_DOWN);
    f32 gravity = sGravity;
    if (sHoldTicks > 0) {
        if (m->input & INPUT_A_DOWN) {
            sHoldTicks--;
            gravity = 0.0f;
        } else {
            sHoldTicks = 0;
        }
    }
    if (!gliding) {
        modern_moves_set_gravity(gravity, MAX_FALL_SPEED);
    }
    const s32 result = perform_air_step(m, stepArg);
    modern_moves_clear_gravity();
    if (sHoldTicks > 0 && m->vel[1] <= 0.0f) {
        sHoldTicks = 0; // Hit the ceiling
    }
    return result;
}

static bool is_pushing_wall(const struct MarioState *m) {
    return (m->input & INPUT_NONZERO_ANALOG) && coss(m->intendedYaw - sWallYaw) < -0.5f;
}

static bool is_kicked_wall(const struct MarioState *m) {
    const f32 maxOffset = 150.0f;
    const f32 offset = (m->pos[0] - sKickedWall.pos[0]) * sins(sKickedWall.yaw)
                       + (m->pos[2] - sKickedWall.pos[2]) * coss(sKickedWall.yaw);
    return sKickedWall.known && coss(sWallYaw - sKickedWall.yaw) > 0.5f && ABS(offset) < maxOffset;
}

static bool can_hold_wall(const struct MarioState *m) {
    return !is_kicked_wall(m) || m->pos[1] <= sKickedWall.height;
}

static s32 kick_wall(struct MarioState *m) {
    if (!is_kicked_wall(m)) {
        sKickedWall.known = true;
        sKickedWall.height = m->pos[1];
    }
    sKickedWall.yaw = sWallYaw;
    vec3f_copy(sKickedWall.pos, m->pos);
    sWallKickTimer = WALL_KICK_LOCK_TICKS;
    sWallTimer = 0;
    m->faceAngle[1] = sWallYaw;
    return set_mario_action(m, ACT_WALL_KICK_AIR, 0);
}

static void touch_wall(struct MarioState *m) {
    const f32 slideHeight = 100.0f;
    if (m->wall == NULL) {
        mario_set_forward_vel(m, 0.0f);
        return;
    }
    const f32 speed = m->forwardVel;
    sWallYaw = atan2s(m->wall->normal.z, m->wall->normal.x);
    mario_set_forward_vel(m, 0.0f);
    if (!can_hold_wall(m)) {
        return;
    }
    sWallTimer = 5;
    if (m->vel[1] < 0.0f && (is_pushing_wall(m) || speed > 16.0f) && m->pos[1] > m->floorHeight + slideHeight) {
        m->faceAngle[1] = sWallYaw + 0x8000;
        set_mario_action(m, ACT_WALL_SLIDE, 0);
    }
}

/** One tick of any of the jumps. */
static s32 fly(struct MarioState *m, u32 landAction, s32 anim, u32 stepArg) {
    if (m->input & INPUT_Z_PRESSED) {
        return set_mario_action(m, ACT_GROUND_POUND, 0);
    }
    if ((m->input & INPUT_A_PRESSED) && sWallTimer > 0 && can_hold_wall(m)) {
        return kick_wall(m);
    }
    if (m->action == ACT_WALL_KICK_AIR && sWallKickTimer > 0) {
        move_in_air(m, 0.0f, 0.0f, 0.0f);
    } else {
        move_in_air(m, AIR_ACCEL_FRONT, AIR_ACCEL_BACK, AIR_ACCEL_SIDE);
    }
    set_mario_animation(m, anim);
    switch (step_in_air(m, stepArg)) {
        case AIR_STEP_LANDED:
            return set_next_action(m, landAction, 0);
        case AIR_STEP_HIT_WALL:
            touch_wall(m);
            break;
        case AIR_STEP_GRABBED_LEDGE:
            set_mario_animation(m, MARIO_ANIM_IDLE_ON_LEDGE);
            drop_and_set_mario_action(m, ACT_LEDGE_GRAB, 0);
            break;
        case AIR_STEP_GRABBED_CEILING:
            set_mario_action(m, ACT_START_HANGING, 0);
            break;
        case AIR_STEP_HIT_LAVA_WALL:
            lava_boost_on_wall(m);
            break;
    }
    return FALSE;
}

static s32 act_side_flip(struct MarioState *m) {
    play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, 0);
    fly(m, ACT_SIDE_FLIP_LAND, MARIO_ANIM_SLIDEFLIP, AIR_STEP_CHECK_LEDGE_GRAB);
    if (m->action == ACT_SIDE_FLIP) {
        // The animation turns the model around
        m->marioObj->header.gfx.angle[1] += 0x8000;
    }
    return FALSE;
}

static s32 act_cap_throw_air(struct MarioState *m) {
    if (m->actionTimer == 0) {
        play_voice(m, SOUND_MARIO_PUNCH_HOO);
        play_sound(SOUND_ACTION_THROW, m->marioObj->header.gfx.cameraToObject);
    }
    if (m->actionTimer == AIR_THROW_RELEASE_TICK) {
        cappy_throw(m, m->actionArg);
    }
    if (++m->actionTimer > AIR_THROW_END_TICK) {
        return set_mario_action(m, ACT_FREEFALL, 0);
    }
    // Mario stays almost still while he throws
    sGravity = m->vel[1] > -8.0f ? 1.2f : 0.0f;
    const s32 result = fly(m, ACT_FREEFALL_LAND, MARIO_ANIM_AIR_KICK, AIR_STEP_CHECK_LEDGE_GRAB);
    if (m->action != ACT_CAP_THROW_AIR && m->actionTimer <= AIR_THROW_RELEASE_TICK && cappy_is_home()) {
        cappy_throw(m, m->actionArg);
    }
    return result;
}

static s32 act_dive(struct MarioState *m) {
    play_mario_sound(m, SOUND_ACTION_THROW, SOUND_MARIO_HOOHOO);
    set_mario_animation(m, MARIO_ANIM_DIVE);
    if (mario_check_object_grab(m)) {
        mario_grab_used_object(m);
        m->marioBodyState->grabPos = GRAB_POS_LIGHT_OBJ;
        if (m->action != ACT_DIVE) {
            return TRUE;
        }
    }
    move_in_air(m, 0.0f, 1.0f, 0.5f);
    const s32 result = step_in_air(m, 0);
    if (m->vel[1] < 0.0f && m->faceAngle[0] > -0x2AAA) {
        m->faceAngle[0] = MAX(m->faceAngle[0] - 0x200, -0x2AAA);
    }
    m->marioObj->header.gfx.angle[0] = -m->faceAngle[0];
    switch (result) {
        case AIR_STEP_LANDED:
            m->faceAngle[0] = 0;
            return set_next_action(m, m->heldObj == NULL ? ACT_DIVE_SLIDE : ACT_DIVE_PICKING_UP, 0);
        case AIR_STEP_HIT_WALL:
            m->faceAngle[0] = 0;
            mario_bonk_reflection(m, TRUE);
            m->vel[1] = MIN(m->vel[1], 0.0f);
            m->particleFlags |= PARTICLE_VERTICAL_STAR;
            drop_and_set_mario_action(m, ACT_BACKWARD_AIR_KB, 0);
            return FALSE;
        case AIR_STEP_HIT_LAVA_WALL:
            m->faceAngle[0] = 0;
            lava_boost_on_wall(m);
            break;
    }
    return FALSE;
}

static s32 act_roll_air(struct MarioState *m) {
    if (m->input & INPUT_Z_PRESSED) {
        return set_mario_action(m, ACT_GROUND_POUND, 0);
    }
    if ((m->input & INPUT_A_PRESSED) && m->actionTimer < 4) {
        return set_mario_action(m, ACT_JUMP, 0); // Just after leaving the ground
    }
    m->actionTimer++;
    sTopSpeed = ROLL_MAX_SPEED;
    move_in_air(m, 0.0f, 1.0f, 0.5f);
    set_mario_animation(m, MARIO_ANIM_FORWARD_SPINNING);
    switch (step_in_air(m, 0)) {
        case AIR_STEP_LANDED:
            return set_next_action(m, ACT_ROLLING, ROLL_MIN_TICKS / 2);
        case AIR_STEP_HIT_WALL:
            mario_bonk_reflection(m, TRUE);
            m->particleFlags |= PARTICLE_VERTICAL_STAR;
            return set_next_action(m, ACT_BACKWARD_AIR_KB, 0);
        case AIR_STEP_HIT_LAVA_WALL:
            lava_boost_on_wall(m);
            break;
    }
    return FALSE;
}

static s32 act_wall_slide(struct MarioState *m) {
    const f32 gravity = 2.0f, maxSpeed = 20.0f, push = 6.0f;

    if (m->input & INPUT_A_PRESSED) {
        return kick_wall(m);
    }
    const bool leaving = (m->input & INPUT_NONZERO_ANALOG) && coss(m->intendedYaw - sWallYaw) > 0.5f;
    if ((m->input & INPUT_Z_PRESSED) || leaving) {
        m->faceAngle[1] = sWallYaw;
        mario_set_forward_vel(m, 6.0f);
        sWallTimer = 5;
        return set_mario_action(m, ACT_FREEFALL, 0);
    }
    if (m->vel[1] < -maxSpeed) {
        m->vel[1] = approach(m->vel[1], -maxSpeed, 8.0f);
    }
    mario_set_forward_vel(m, push);
    modern_moves_set_gravity(gravity, MAX(maxSpeed, -m->vel[1]));
    const s32 result = perform_air_step(m, 0);
    modern_moves_clear_gravity();
    mario_set_forward_vel(m, 0.0f);
    set_mario_animation(m, MARIO_ANIM_START_WALLKICK);
    if (result == AIR_STEP_LANDED) {
        m->faceAngle[1] = sWallYaw;
        return set_next_action(m, ACT_FREEFALL_LAND, 0);
    }
    if (result == AIR_STEP_HIT_LAVA_WALL) {
        lava_boost_on_wall(m);
        return FALSE;
    }
    if (m->wall == NULL) {
        return set_next_action(m, ACT_FREEFALL, 0);
    }
    sWallYaw = atan2s(m->wall->normal.z, m->wall->normal.x);
    m->faceAngle[1] = sWallYaw + 0x8000;
    m->particleFlags |= PARTICLE_DUST;
    play_sound(SOUND_MOVING_TERRAIN_SLIDE + m->terrainSoundAddend, m->marioObj->header.gfx.cameraToObject);
    return FALSE;
}

/** The bounce belongs to both kinds of movement: other players' caps make anyone jump. */
static s32 act_cap_bounce(struct MarioState *m) {
    if (!sModern && check_kick_or_dive_in_air(m)) {
        return TRUE;
    }
    if (m->actionTimer++ == 0) {
        play_voice(m, SOUND_MARIO_HOOHOO);
        play_sound(SOUND_GENERAL_BOING1, m->marioObj->header.gfx.cameraToObject);
    }
    return fly(m, ACT_FREEFALL_LAND, m->vel[1] > 0.0f ? MARIO_ANIM_DOUBLE_JUMP_RISE : MARIO_ANIM_DOUBLE_JUMP_FALL,
               AIR_STEP_CHECK_LEDGE_GRAB);
}

static s32 execute_air(struct MarioState *m) {
    const u32 grab = AIR_STEP_CHECK_LEDGE_GRAB, hang = grab | AIR_STEP_CHECK_HANG;
    switch (m->action) {
        case ACT_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, 0);
            return fly(m, ACT_JUMP_LAND, MARIO_ANIM_SINGLE_JUMP, hang);
        case ACT_DOUBLE_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, SOUND_MARIO_HOOHOO);
            return fly(m, ACT_DOUBLE_JUMP_LAND,
                       m->vel[1] >= 0.0f ? MARIO_ANIM_DOUBLE_JUMP_RISE : MARIO_ANIM_DOUBLE_JUMP_FALL, hang);
        case ACT_TRIPLE_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, 0);
            play_flip_sounds(m, 2, 8, 20);
            return fly(m, ACT_TRIPLE_JUMP_LAND, MARIO_ANIM_TRIPLE_JUMP, hang);
        case ACT_BACKFLIP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, SOUND_MARIO_YAH_WAH_HOO);
            play_flip_sounds(m, 2, 3, 17);
            return fly(m, ACT_BACKFLIP_LAND, MARIO_ANIM_BACKFLIP, 0);
        case ACT_SIDE_FLIP:
            return act_side_flip(m);
        case ACT_LONG_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, SOUND_MARIO_YAHOO);
            return fly(m, ACT_LONG_JUMP_LAND, MARIO_ANIM_FAST_LONGJUMP, grab);
        case ACT_WALL_KICK_AIR:
            play_mario_jump_sound(m);
            return fly(m, ACT_JUMP_LAND, MARIO_ANIM_SLIDEJUMP, grab);
        case ACT_GROUND_POUND_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, SOUND_MARIO_YAHOO);
            play_flip_sounds(m, 2, 8, 20);
            return fly(m, ACT_JUMP_LAND, MARIO_ANIM_TRIPLE_JUMP, hang);
        case ACT_SPIN_JUMP:
            play_mario_sound(m, SOUND_ACTION_TERRAIN_JUMP, SOUND_MARIO_YAHOO);
            // Slow like a leaf after the top
            if (m->vel[1] < -8.0f) {
                m->vel[1] = -8.0f;
            }
            return fly(m, ACT_FREEFALL_LAND, MARIO_ANIM_TWIRL, grab);
        case ACT_FREEFALL:
            return fly(m, ACT_FREEFALL_LAND, MARIO_ANIM_GENERAL_FALL, grab);
        case ACT_CAP_THROW_AIR:
            return act_cap_throw_air(m);
        case ACT_DIVE:
            return act_dive(m);
        case ACT_ROLL_AIR:
            return act_roll_air(m);
        case ACT_WALL_SLIDE:
            return act_wall_slide(m);
    }
    return FALSE;
}

static bool is_modern_air_action(const struct MarioState *m) {
    switch (m->action) {
        case ACT_JUMP:
        case ACT_DOUBLE_JUMP:
        case ACT_TRIPLE_JUMP:
        case ACT_BACKFLIP:
        case ACT_SIDE_FLIP:
        case ACT_LONG_JUMP:
        case ACT_WALL_KICK_AIR:
        case ACT_FREEFALL:
        case ACT_GROUND_POUND_JUMP:
        case ACT_SPIN_JUMP:
        case ACT_CAP_THROW_AIR:
        case ACT_ROLL_AIR:
        case ACT_WALL_SLIDE:
            return true;
        case ACT_DIVE:
            return m->actionArg == MODERN_DIVE_ARG;
    }
    return false;
}

/** Runs Mario's action if it is one of these. Returns whether it was; *again is what the
 *  game's own functions return, true to run the next action in this same tick. */
s32 headless_execute_action(struct MarioState *m, s32 *again) {
    switch (m->action) {
        case ACT_CAP_REEL:
            *again = cappy_act_reel(m);
            return TRUE;
        case ACT_CAPTURED:
        case ACT_CAPTURED_AIR:
            *again = captures_act(m);
            return TRUE;
        case ACT_CAP_BOUNCE:
            *again = check_common_airborne_cancels(m) || act_cap_bounce(m);
            return TRUE;
    }
    if (is_modern_air_action(m)) {
        const bool own = m->action == ACT_GROUND_POUND_JUMP || m->action == ACT_SPIN_JUMP
                         || m->action == ACT_CAP_THROW_AIR || m->action == ACT_ROLL_AIR
                         || m->action == ACT_WALL_SLIDE || m->action == ACT_DIVE;
        if (!sModern && !own) {
            return FALSE;
        }
        *again = check_common_airborne_cancels(m) || execute_air(m);
        return TRUE;
    }
    s32 (*ground)(struct MarioState *) = NULL;
    switch (m->action) {
        case ACT_CAP_THROW:
            ground = act_cap_throw;
            break;
        case ACT_ROLLING:
            ground = act_rolling;
            break;
        case ACT_GROUND_SPIN:
            ground = act_ground_spin;
            break;
        case ACT_DIVE_SLIDE:
            ground = sModern && !(m->input & INPUT_ABOVE_SLIDE) ? act_dive_landing : NULL;
            break;
    }
    if (ground == NULL) {
        return FALSE;
    }
    *again = check_common_moving_cancels(m) || mario_update_quicksand(m, 0.25f) || ground(m);
    return TRUE;
}

// What the buttons do

/** Follows the stick around. Whether it has gone all the way is in sStickTurn. */
static void update_stick_turn(struct MarioState *m) {
    const s32 maxRest = 6;
    const s16 turned = m->intendedYaw - sStickYaw;

    sStickYaw = m->intendedYaw;
    if (m->intendedMag < 20.0f || turned == -0x8000) {
        sStickTurn = 0;
    } else if (ABS(turned) < 0x200) {
        if (++sStickRest > maxRest) {
            sStickTurn = 0;
        }
    } else {
        sStickRest = 0;
        sStickTurn = (sStickTurn > 0) == (turned > 0) ? sStickTurn + turned : turned;
    }
}

static bool can_start_spin(const struct MarioState *m) {
    switch (m->action) {
        case ACT_IDLE:
        case ACT_WALKING:
        case ACT_DECELERATING:
        case ACT_BRAKING:
        case ACT_TURNING_AROUND:
        case ACT_FINISH_TURNING_AROUND:
            return true;
    }
    return false;
}

static bool is_free(const struct MarioState *m) {
    const u32 group = m->action & ACT_GROUP_MASK;
    return (group == ACT_GROUP_STATIONARY || group == ACT_GROUP_MOVING || group == ACT_GROUP_AIRBORNE)
           && !(m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE | ACT_FLAG_RIDING_SHELL))
           && m->heldObj == NULL && m->riddenObj == NULL && m->action != ACT_FLYING
           && m->action != ACT_SHOT_FROM_CANNON && m->action != ACT_FLYING_TRIPLE_JUMP
           && m->action != ACT_RIDING_HOOT && m->action != ACT_CAPTURED && m->action != ACT_CAPTURED_AIR
           && m->action != ACT_BUTT_STUCK_IN_GROUND && m->action != ACT_HEAD_STUCK_IN_GROUND
           && m->action != ACT_FEET_STUCK_IN_GROUND;
}

static void start_roll(struct MarioState *m) {
    if (sRollTimer > 0) {
        return;
    }
    sRollTimer = ROLL_PUSH_INTERVAL;
    if (m->action == ACT_ROLLING) {
        m->forwardVel = MAX(m->forwardVel, ROLL_BOOST_SPEED);
        m->actionTimer = 0;
        play_sound(SOUND_ACTION_SPIN, m->marioObj->header.gfx.cameraToObject);
        return;
    }
    if (m->input & INPUT_NONZERO_ANALOG) {
        m->faceAngle[1] = m->intendedYaw;
    }
    m->forwardVel = MAX(m->forwardVel, ROLL_SPEED);
    play_voice(m, SOUND_MARIO_HOOHOO);
    set_mario_action(m, ACT_ROLLING, 0);
}

/** Turns Mario to where the stick points. In the air, he keeps moving the way he was. */
static void face_stick(struct MarioState *m) {
    if (m->action & ACT_FLAG_AIR) {
        const s16 turn = m->intendedYaw - m->faceAngle[1];
        const f32 forward = m->forwardVel, side = sSideVel;
        m->forwardVel = forward * coss(turn) + side * sins(turn);
        sSideVel = side * coss(turn) - forward * sins(turn);
    }
    m->faceAngle[1] = m->intendedYaw;
}

/** With Cappy ahead, Mario jumps just far enough to come down on him. */
static void dive(struct MarioState *m) {
    const f32 maxSpeed = 50.0f, above = 30.0f;
    const bool aimed = !sBounceUsed && cappy_meet(m);
    set_mario_action(m, ACT_DIVE, MODERN_DIVE_ARG);
    if (!aimed) {
        return;
    }
    const f32 *target = cappy_get_meeting_point();
    const f32 dx = target[0] - m->pos[0], dz = target[2] - m->pos[2];
    // When his feet pass that height on the way down
    const f32 rise = m->vel[1] + 0.5f * sGravity;
    const f32 left = MAX(rise * rise - 2.0f * sGravity * (target[1] - above - m->pos[1]), 0.0f);
    const f32 ticks = (rise + sqrtf(left)) / sGravity;
    m->faceAngle[1] = atan2s(dz, dx);
    mario_set_forward_vel(m, MIN(sqrtf(dx * dx + dz * dz) / ticks, maxSpeed));
    sTopSpeed = maxSpeed;
}

static void use_cap(struct MarioState *m, s32 kind, bool spinning) {
    if (m->action == ACT_GROUND_POUND && kind == SM64_THROW_FORWARD) {
        if (m->input & INPUT_NONZERO_ANALOG) {
            m->faceAngle[1] = m->intendedYaw;
        }
        dive(m);
        return;
    }
    if (is_on_ground(m) && (m->action == ACT_ROLLING || (m->input & INPUT_Z_DOWN)) && kind == SM64_THROW_FORWARD) {
        start_roll(m);
        return;
    }
    if (!cappy_is_home()) {
        cappy_seek(m);
        return;
    }
    if (m->action == ACT_CAP_THROW || m->action == ACT_CAP_THROW_AIR || m->action == ACT_WALL_SLIDE
        || m->action == ACT_GROUND_POUND || m->action == ACT_DIVE || m->action == ACT_ROLL_AIR) {
        return;
    }
    if (spinning && kind == SM64_THROW_FORWARD) {
        kind = SM64_THROW_SPIN;
    }
    if (m->input & INPUT_NONZERO_ANALOG) {
        face_stick(m);
    }
    set_mario_action(m, m->action & ACT_FLAG_AIR ? ACT_CAP_THROW_AIR : ACT_CAP_THROW, kind);
}

/** Before Mario's action runs, with this tick's input and interactions already known. */
void headless_before_actions(struct MarioState *m) {
    const u16 pressed = sExtraPressed;
    sExtraPressed = 0;
    characters_before_actions(m);

    if ((pressed & SM64_EXTRA_PUNCH) && is_free(m) && is_on_ground(m)) {
        m->input &= ~INPUT_B_PRESSED;
        set_mario_action(m, m->forwardVel > 1.0f ? ACT_MOVE_PUNCHING : ACT_PUNCHING, 0);
        return;
    }
    if (sWallTimer > 0) {
        sWallTimer--;
    }
    if (sWallKickTimer > 0) {
        sWallKickTimer--;
    }
    if (sRollTimer > 0) {
        sRollTimer--;
    }
    if (is_on_ground(m) || (m->action & ACT_GROUP_MASK) > ACT_GROUP_AIRBORNE) {
        sAirThrowUsed = sBounceUsed = false;
        sKickedWall.known = false;
    }
    if (!sModern) {
        return;
    }
    m->peakHeight = m->pos[1]; // No damage from falls
    update_stick_turn(m);
    const bool turned = ABS(sStickTurn) >= FULL_TURN;
    const bool spinning = turned || m->action == ACT_GROUND_SPIN || m->action == ACT_SPIN_JUMP;

    if (m->action == ACT_GROUND_POUND_LAND) {
        sPoundTimer = 0;
    } else if (sPoundTimer < POUND_JUMP_TICKS) {
        sPoundTimer++;
    }
    const bool landing = m->action == ACT_GROUND_POUND_LAND || (m->action == ACT_BUTT_SLIDE_STOP && sPoundTimer < POUND_JUMP_TICKS);
    if (landing && m->framesSinceA <= 3 && !(m->input & INPUT_OFF_FLOOR)) {
        m->input &= ~INPUT_A_PRESSED;
        m->framesSinceA = 0xFF;
        if (m->input & INPUT_NONZERO_ANALOG) {
            m->faceAngle[1] = m->intendedYaw;
        }
        set_mario_action(m, ACT_GROUND_POUND_JUMP, 0);
        return;
    }

    const s32 kind = m->input & INPUT_B_PRESSED          ? SM64_THROW_FORWARD
                     : pressed & SM64_EXTRA_THROW_UP   ? SM64_THROW_UP
                     : pressed & SM64_EXTRA_THROW_DOWN ? SM64_THROW_DOWN
                                                       : -1;
    if (kind >= 0 && (m->action & ACT_GROUP_MASK) == ACT_GROUP_SUBMERGED && !(m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE))
        && m->heldObj == NULL && characters_can_throw(m) && !(m->input & INPUT_INTERACT_OBJ_GRABBABLE)) {
        // The game's own stroke goes on, and still picks things up
        if (cappy_is_home()) {
            cappy_throw(m, SM64_THROW_FORWARD);
        }
        return;
    }
    if (!is_free(m)) {
        return;
    }
    if (kind >= 0 && (m->input & INPUT_INTERACT_OBJ_GRABBABLE) && is_on_ground(m) && mario_check_object_grab(m)) {
        m->input &= ~INPUT_B_PRESSED;
        return;
    }
    if (kind >= 0 && characters_can_throw(m)) {
        m->input &= ~INPUT_B_PRESSED;
        use_cap(m, kind, spinning);
    } else if (turned && can_start_spin(m)) {
        sStickTurn = 0;
        set_mario_action(m, ACT_GROUND_SPIN, 0);
    } else if (turned && m->action == ACT_GROUND_SPIN) {
        sStickTurn = 0;
        m->actionTimer = 1; // Goes on for as long as the stick does
    } else if (turned && (m->action == ACT_JUMP || m->action == ACT_FREEFALL) && !sAirThrowUsed) {
        sStickTurn = 0;
        sAirThrowUsed = true; // One lift per jump, by a throw or by a spin
        const f32 velY = m->vel[1];
        set_mario_action(m, ACT_SPIN_JUMP, 0);
        m->vel[1] = MAX(velY, 12.0f);
    }
}

bool modern_moves_can_bounce(const struct MarioState *m) {
    return !sBounceUsed && is_free(m) && (m->action & ACT_FLAG_AIR || m->forwardVel > 8.0f)
           && m->action != ACT_CAP_THROW && m->action != ACT_CAP_THROW_AIR && m->action != ACT_GROUND_POUND_LAND
           && m->health >= 0x100;
}

void modern_moves_bounce(struct MarioState *m) {
    m->faceAngle[0] = 0;
    set_mario_action(m, ACT_CAP_BOUNCE, 0);
    sBounceUsed = true;
}

int32_t sm64_bridge_receive_cap(void) {
    if (!modern_moves_is_playing()) {
        return 0;
    }
    struct MarioState *m = gMarioState;
    if (!is_free(m) || m->health < 0x100 || m->action == ACT_CAP_BOUNCE) {
        return 0;
    }
    const bool used = sBounceUsed;
    modern_moves_bounce(m);
    sBounceUsed = used; // Somebody else's cap does not spend his own
    return 1;
}
