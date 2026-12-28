// Enemies that Cappy lets Mario control: Goombas, Bob-ombs, Thwomps and Whomps.
//
// Mario keeps moving with his own steps and collision, unseen, and the enemy goes along.
// Its behavior script is held still meanwhile, and goes on from where it was afterwards.

#include <string.h>

#include "characters.h"

#include "audio/external.h"
#include "behavior_data.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/behavior_actions.h"
#include "game/camera.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/mario_step.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "mario_animation_ids.h"
#include "object_constants.h"
#include "object_fields.h"
#include "surface_terrains.h"

#define ENEMY_DYING_ACTION 100 // OBJ_ACT_HORIZONTAL_KNOCKBACK and what comes after it
#define BOBOMB_EXPLODE 3
#define WHOMP_WALK 1
#define WHOMP_FALLING 4
#define WHOMP_FLAT 6
#define WHOMP_DYING 8
#define RELEASE_TICKS 30

/** Waits forever: a BREAK does not move on to the next command. */
static const BehaviorScript sHeldScript[] = { (uintptr_t) 0x0A000000 };

const BehaviorScript *captures_get_held_script(void) {
    return sHeldScript;
}

enum Kind { KIND_GOOMBA, KIND_BOBOMB, KIND_THWOMP, KIND_WHOMP };

struct Body {
    f32 speed;
    f32 accel;
    s16 turn;
    f32 jump;
    f32 gravity;
    f32 headHeight; // at scale 1
    f32 exitHeight; // where Mario comes out
    bool stone;     // nothing hurts it, and it crushes the others
};

static const struct Body sBodies[] = {
    [KIND_GOOMBA] = { 22.0f, 2.0f, 0x0C00, 46.0f, 4.0f, 52.0f, 60.0f, false },
    [KIND_BOBOMB] = { 26.0f, 2.0f, 0x0C00, 40.0f, 4.0f, 90.0f, 60.0f, false },
    [KIND_THWOMP] = { 12.0f, 1.5f, 0x0400, 0.0f, 8.0f, 318.0f, 330.0f, true },
    [KIND_WHOMP] = { 13.0f, 1.0f, 0x0500, 30.0f, 4.0f, 425.0f, 400.0f, true },
};

enum { WHOMP_UPRIGHT, WHOMP_TIPPING, WHOMP_LYING, WHOMP_RISING };

static struct {
    struct Object *obj;
    enum Kind kind;
    bool mounted; // Mario is already in it, and not on the way
    const BehaviorScript *script;
    Vec3f pos;    // before being captured
    s32 oldAction;
    f32 flightTop;
    bool slamming;
    s32 flop;     // WHOMP_*
    s32 flopTimer;
    Vec3f target;
} sCapture;

static bool find_kind(const struct Object *obj, enum Kind *kind) {
    static const struct {
        const BehaviorScript *behavior;
        enum Kind kind;
    } kinds[] = {
        { bhvGoomba, KIND_GOOMBA }, { bhvBobomb, KIND_BOBOMB }, { bhvThwomp, KIND_THWOMP },
        { bhvThwomp2, KIND_THWOMP }, { bhvSmallWhomp, KIND_WHOMP },
    };
    for (s32 i = 0; i < (s32) ARRAY_COUNT(kinds); i++) {
        if (obj->behavior == segmented_to_virtual(kinds[i].behavior)) {
            *kind = kinds[i].kind;
            return true;
        }
    }
    return false;
}

bool captures_is_target(const struct Object *obj) {
    enum Kind kind;
    if (!modern_moves_enabled() || characters_has_tongue() || sCapture.obj != NULL || !find_kind(obj, &kind)
        || (obj->activeFlags & ACTIVE_FLAG_FAR_AWAY) || (obj->header.gfx.node.flags & GRAPH_RENDER_INVISIBLE)
        || obj->oHeldState != HELD_FREE) {
        return false;
    }
    switch (kind) {
        case KIND_GOOMBA:
            return obj->oAction < ENEMY_DYING_ACTION;
        case KIND_BOBOMB:
            return obj->oAction < BOBOMB_EXPLODE;
        case KIND_WHOMP:
            return obj->oAction != WHOMP_DYING;
        default:
            return true;
    }
}

bool captures_active(void) {
    return sCapture.obj != NULL;
}

bool captures_hide_mario(void) {
    return sCapture.obj != NULL && sCapture.mounted
           && (gMarioState->action == ACT_CAPTURED || gMarioState->action == ACT_CAPTURED_AIR);
}

const Vec3f *captures_get_target(void) {
    return (const Vec3f *) &sCapture.target;
}

void captures_reset(void) {
    memset(&sCapture, 0, sizeof(sCapture));
}

static f32 get_head_height(void) {
    return sBodies[sCapture.kind].headHeight * sCapture.obj->header.gfx.scale[1];
}

/** The game's particles come out of the current object. */
static void puff(struct Object *obj, f32 size) {
    struct Object *current = gCurrentObject;
    gCurrentObject = obj;
    spawn_mist_particles_variable(0, 0, size);
    gCurrentObject = current;
}

bool captures_take(struct MarioState *m, struct Object *obj) {
    enum Kind kind;
    if (!find_kind(obj, &kind)) {
        return false;
    }
    captures_reset();
    sCapture.obj = obj;
    sCapture.kind = kind;
    sCapture.script = obj->curBhvCommand;
    sCapture.oldAction = obj->oAction;
    vec3f_copy(sCapture.pos, &obj->oPosX);
    vec3f_copy(sCapture.target, &obj->oPosX);
    obj->curBhvCommand = sHeldScript;
    obj->oIntangibleTimer = -1;
    obj->oForwardVel = obj->oVelY = 0.0f;
    obj->oInteractStatus = 0;
    obj->oFaceAnglePitch = 0;
    play_sound(SOUND_MENU_ENTER_PIPE, gDefaultSoundArgs);
    set_mario_action(m, ACT_CAP_REEL, 0);
    return true;
}

/** Gives the enemy back to its behavior. */
static void let_go(void) {
    struct Object *obj = sCapture.obj;
    if (obj == NULL) {
        return;
    }
    sCapture.obj = NULL;
    Vec3f head;
    vec3f_copy(head, &obj->oPosX);
    head[1] += sBodies[sCapture.kind].headHeight * obj->header.gfx.scale[1];
    cappy_return_from(head);
    if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj->curBhvCommand != sHeldScript) {
        return;
    }
    obj->curBhvCommand = sCapture.script;
    obj->oIntangibleTimer = sBodies[sCapture.kind].stone ? 0 : RELEASE_TICKS;
    obj->oInteractStatus = 0;
    obj->oForwardVel = obj->oVelY = 0.0f;
    obj->oFaceAnglePitch = 0;
    obj->oAngleVelPitch = 0;
    obj->oAction = sCapture.oldAction;
    obj->oTimer = 0;
    obj->oSubAction = 0;
    switch (sCapture.kind) {
        case KIND_THWOMP: // It only goes up and down, so it has to be in its own place
            if (sCapture.mounted) {
                puff(obj, 100.0f);
            }
            vec3f_copy(&obj->oPosX, sCapture.pos);
            break;
        case KIND_WHOMP:
            puppets_animate(obj, 0);
            obj->oAction = WHOMP_WALK;
            break;
        case KIND_BOBOMB:
            obj->oAction = 0;
            obj->oBobombFuseLit = 0;
            break;
        default:
            break;
    }
}

/** Mario jumps out of the enemy. */
static s32 jump_out(struct MarioState *m) {
    struct Surface *ceiling;
    const f32 height = sBodies[sCapture.kind].exitHeight, marioHeight = 160.0f;
    const bool goesHome = sCapture.kind == KIND_THWOMP;

    if (find_ceil(m->pos[0], m->floorHeight + 80.0f, m->pos[2], &ceiling) > m->pos[1] + height + marioHeight
        && !goesHome) {
        m->pos[1] += height;
    }
    let_go();
    m->faceAngle[0] = 0;
    m->forwardVel = m->input & INPUT_NONZERO_ANALOG ? 10.0f : 0.0f;
    m->input &= ~(INPUT_A_PRESSED | INPUT_B_PRESSED | INPUT_Z_PRESSED); // They were for the enemy
    set_mario_action(m, ACT_CAP_BOUNCE, 0);
    m->invincTimer = MAX(m->invincTimer, RELEASE_TICKS);
    return TRUE;
}

static void crush_around(f32 forward, f32 radius) {
    struct MarioState *m = gMarioState;
    const f32 height = 80.0f;
    const Vec3f center = { m->pos[0] + forward * sins(m->faceAngle[1]), m->pos[1] + height,
                           m->pos[2] + forward * coss(m->faceAngle[1]) };
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        struct Object *obj = &gObjectPool[i];
        if ((obj->activeFlags & ACTIVE_FLAG_ACTIVE) && obj != gMarioObject && obj != sCapture.obj
            && obj->oIntangibleTimer == 0 && obj->hitboxRadius > 0.0f && !cappy_is_boss(obj)
            && !(obj->oInteractStatus & INT_STATUS_INTERACTED) && cappy_is_attackable(obj)
            && cappy_overlaps(obj, center, radius, height)) {
            const s16 yaw = atan2s(obj->oPosZ - m->pos[2], obj->oPosX - m->pos[0]);
            cappy_attack(obj, yaw, ATTACK_GROUND_POUND_OR_TWIRL);
        }
    }
}

static void slam(struct MarioState *m, f32 forward, f32 radius) {
    crush_around(forward, radius);
    play_sound(SOUND_OBJ_THWOMP, m->marioObj->header.gfx.cameraToObject);
    set_camera_shake_from_point(SHAKE_POS_SMALL, m->pos[0], m->pos[1], m->pos[2]);
    m->particleFlags |= PARTICLE_MIST_CIRCLE;
}

void captures_begin(struct MarioState *m) {
    sCapture.mounted = true;
    vec3f_copy(m->pos, &sCapture.obj->oPosX);
    m->floorHeight = find_floor(m->pos[0], m->pos[1] + 80.0f, m->pos[2], &m->floor);
    m->faceAngle[0] = 0;
    m->faceAngle[1] = sCapture.obj->oMoveAngleYaw;
    m->vel[1] = 0.0f;
    mario_set_forward_vel(m, 0.0f);
    play_sound(SOUND_MARIO_HERE_WE_GO, m->marioObj->header.gfx.cameraToObject);
    set_mario_action(m, ACT_CAPTURED_AIR, 0);
}

static void explode(struct MarioState *m) {
    struct Object *obj = sCapture.obj;
    jump_out(m);
    obj->oAction = BOBOMB_EXPLODE;
    obj->oIntangibleTimer = 0;
    m->invincTimer = 60;
}

static void walk(struct MarioState *m, const struct Body *body, bool still) {
    if (still) {
        m->forwardVel = 0.0f;
    } else {
        modern_moves_steer(m, body->speed, body->accel, body->accel * 1.5f, body->turn);
    }
    mario_set_forward_vel(m, m->forwardVel);
}

static void fall(struct MarioState *m, const struct Body *body) {
    const f32 maxFall = sCapture.slamming ? 90.0f : 70.0f;
    modern_moves_set_gravity(sCapture.kind == KIND_THWOMP && !sCapture.slamming ? 0.0f : body->gravity, maxFall);
    const s32 result = perform_air_step(m, 0);
    modern_moves_clear_gravity();
    if (result == AIR_STEP_LANDED) {
        if (sCapture.slamming) {
            slam(m, 0.0f, 220.0f);
        }
        sCapture.slamming = false;
        set_mario_action(m, ACT_CAPTURED, 0);
    } else if (result == AIR_STEP_HIT_WALL) {
        mario_set_forward_vel(m, 0.0f);
    } else if (result == AIR_STEP_HIT_LAVA_WALL && !body->stone) {
        jump_out(m);
    }
}

/** Rises while A is held, and drops when it is not. */
static void act_thwomp(struct MarioState *m, const struct Body *body) {
    const f32 riseSpeed = 14.0f, maxRise = 600.0f;
    const bool grounded = m->action == ACT_CAPTURED;

    if (grounded) {
        sCapture.flightTop = m->pos[1] + maxRise;
        if (m->input & INPUT_A_PRESSED) {
            set_mario_action(m, ACT_CAPTURED_AIR, 0);
        } else {
            walk(m, body, false);
            if (perform_ground_step(m) == GROUND_STEP_LEFT_GROUND) {
                sCapture.slamming = true;
                set_mario_action(m, ACT_CAPTURED_AIR, 0);
            }
            return;
        }
    }
    if (!sCapture.slamming && !(m->input & INPUT_A_DOWN)) {
        sCapture.slamming = true;
        m->vel[1] = -10.0f;
    }
    if (sCapture.slamming) {
        crush_around(0.0f, 150.0f);
    } else {
        m->vel[1] = m->pos[1] < sCapture.flightTop ? riseSpeed : 0.0f;
    }
    walk(m, body, sCapture.slamming);
    fall(m, body);
}

/** Falls forward on its face, and gets up. Returns whether it is busy with that. */
static bool update_flop(struct MarioState *m) {
    const s16 flat = 0x4000;
    struct Object *obj = sCapture.obj;

    if (sCapture.flop == WHOMP_UPRIGHT) {
        if (!(m->input & INPUT_B_PRESSED)) {
            return false;
        }
        sCapture.flop = WHOMP_TIPPING;
        sCapture.flopTimer = 0;
        puppets_animate(obj, 1);
    }
    sCapture.flopTimer++;
    switch (sCapture.flop) {
        case WHOMP_TIPPING: {
            const s32 warnTicks = 10;
            if (sCapture.flopTimer > warnTicks) {
                obj->oFaceAnglePitch += 0x100 * (sCapture.flopTimer - warnTicks) * 2;
            }
            if (obj->oFaceAnglePitch >= flat) {
                obj->oFaceAnglePitch = flat;
                sCapture.flop = WHOMP_LYING;
                sCapture.flopTimer = 0;
                slam(m, 220.0f, 260.0f);
            }
            break;
        }
        case WHOMP_LYING:
            if (sCapture.flopTimer > 15) {
                sCapture.flop = WHOMP_RISING;
            }
            break;
        case WHOMP_RISING:
            obj->oFaceAnglePitch = MAX(obj->oFaceAnglePitch - 0x800, 0);
            if (obj->oFaceAnglePitch == 0) {
                sCapture.flop = WHOMP_UPRIGHT;
                puppets_animate(obj, 0);
            }
            break;
    }
    return true;
}

s32 captures_act(struct MarioState *m) {
    const f32 waterDepth = 60.0f, landSpeed = -30.0f;

    if (sCapture.obj == NULL || !sCapture.mounted) {
        return set_mario_action(m, ACT_FREEFALL, 0);
    }
    const struct Body *body = &sBodies[sCapture.kind];
    set_mario_animation(m, MARIO_ANIM_FIRST_PERSON);
    vec3s_set(m->marioObj->header.gfx.angle, 0, m->faceAngle[1], 0);
    if (body->stone) {
        m->invincTimer = MAX(m->invincTimer, 2); // From 3 on, the game makes Mario blink
    }
    if ((m->input & INPUT_Z_PRESSED) || m->health < 0x100 || m->pos[1] < m->waterLevel - waterDepth) {
        return jump_out(m);
    }
    if (sCapture.kind == KIND_BOBOMB && (m->input & INPUT_B_PRESSED)) {
        explode(m);
        return TRUE;
    }
    if (sCapture.kind == KIND_THWOMP) {
        act_thwomp(m, body);
        return FALSE;
    }
    const bool busy = sCapture.kind == KIND_WHOMP && update_flop(m);
    if (m->action == ACT_CAPTURED_AIR) {
        const f32 fallSpeed = m->vel[1];
        walk(m, body, busy);
        fall(m, body);
        if (m->action == ACT_CAPTURED && body->stone && fallSpeed < landSpeed) {
            slam(m, 0.0f, 200.0f);
        }
        return FALSE;
    }
    if (m->input & INPUT_OFF_FLOOR) {
        return set_mario_action(m, ACT_CAPTURED_AIR, 0);
    }
    if ((m->input & INPUT_A_PRESSED) && !busy) {
        m->vel[1] = body->jump;
        play_sound(SOUND_ACTION_TERRAIN_JUMP + m->terrainSoundAddend, m->marioObj->header.gfx.cameraToObject);
        return set_mario_action(m, ACT_CAPTURED_AIR, 0);
    }
    if (!body->stone && mario_update_quicksand(m, 0.25f)) {
        return TRUE;
    }
    walk(m, body, busy);
    if (mario_floor_is_steep(m)) { // They cannot climb what Mario cannot
        const f32 slide = 30.0f;
        m->vel[0] = m->floor->normal.x * slide;
        m->vel[2] = m->floor->normal.z * slide;
    }
    switch (perform_ground_step(m)) {
        case GROUND_STEP_LEFT_GROUND:
            m->vel[1] = 0.0f;
            set_mario_action(m, ACT_CAPTURED_AIR, 0);
            break;
        case GROUND_STEP_HIT_WALL:
            m->forwardVel = 0.0f;
            break;
    }
    return FALSE;
}

static void play_steps(struct Object *obj) {
    static f32 distance = 0.0f;
    const f32 stride = sCapture.kind == KIND_WHOMP ? 220.0f : 90.0f;
    if (gMarioState->action != ACT_CAPTURED || sCapture.kind == KIND_THWOMP) {
        return;
    }
    distance += ABS(gMarioState->forwardVel);
    if (distance > stride) {
        distance = 0.0f;
        play_sound(sCapture.kind == KIND_GOOMBA   ? SOUND_OBJ_GOOMBA_WALK
                   : sCapture.kind == KIND_BOBOMB ? SOUND_OBJ_BOBOMB_WALK
                                                  : SOUND_OBJ_POUNDING1,
                   obj->header.gfx.cameraToObject);
    }
}

/** Takes the enemy to where Mario is now. */
static void carry(struct MarioState *m) {
    struct Object *obj = sCapture.obj;
    const f32 speed = ABS(m->forwardVel);

    vec3f_copy(&obj->oPosX, m->pos);
    obj->oMoveAngleYaw = obj->oFaceAngleYaw = m->faceAngle[1];
    vec3f_copy(obj->header.gfx.pos, m->pos);
    vec3s_set(obj->header.gfx.angle, obj->oFaceAnglePitch, m->faceAngle[1], obj->oFaceAngleRoll);
    if (sCapture.flop == WHOMP_UPRIGHT) {
        const f32 rate = m->action == ACT_CAPTURED_AIR ? 0.5f : speed < 1.0f ? 0.0f : MAX(speed / 8.0f, 0.5f);
        obj->header.gfx.unk38.animAccel = (s32) (rate * 0x10000);
    }
    play_steps(obj);

    // The cap stays on its head, also when it lies down
    const f32 head = get_head_height();
    const s16 pitch = obj->oFaceAnglePitch;
    const Vec3f top = { m->pos[0] + head * sins(pitch) * sins(m->faceAngle[1]), m->pos[1] + head * coss(pitch),
                        m->pos[2] + head * sins(pitch) * coss(m->faceAngle[1]) };
    cappy_set_on_enemy(top, m->faceAngle[1]);
}

void captures_update(void) {
    struct MarioState *m = gMarioState;
    if (sCapture.obj == NULL) {
        return;
    }
    if (!(sCapture.obj->activeFlags & ACTIVE_FLAG_ACTIVE)) {
        let_go();
    } else if (!sCapture.mounted) {
        if (m->action != ACT_CAP_REEL) {
            let_go();
        }
    } else if (m->action == ACT_CAPTURED || m->action == ACT_CAPTURED_AIR) {
        carry(m);
    } else {
        let_go(); // Hurt, in water, through a warp or with a star
    }
}

int32_t sm64_bridge_get_capture(SM64Look *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (gMarioObject == NULL || !captures_hide_mario() || !puppets_describe(sCapture.obj, gMarioState->pos, out)) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    return SM64_BRIDGE_OK;
}
