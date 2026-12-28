// Cappy: how he flies, what he hits and how he pulls Mario to what he caught.
// He is not an object of the game: he touches them the way Mario's own attacks do.

#include <string.h>

#include "characters.h"

#include "audio/external.h"
#include "behavior_data.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/mario_step.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "mario_animation_ids.h"
#include "object_constants.h"
#include "object_fields.h"

u32 interact_coin(struct MarioState *m, u32 interactType, struct Object *o); // interaction.c

#define CAP_RADIUS 40.0f
#define CAP_HALF_HEIGHT 35.0f
#define RETURN_HALF_HEIGHT 70.0f // he comes back at any angle
#define STEP_LENGTH 32.0f
#define THROW_HEIGHT 70.0f
#define THROW_SPEED 64.0f
#define SEEK_SPEED 128.0f
#define ROLL_SPEED 60.0f
#define THROW_DISTANCE 500.0f
#define THROW_UP_DISTANCE 400.0f
#define ROLL_DISTANCE 1000.0f
#define SEEK_DISTANCE 900.0f
#define BRAKE_TICKS 5
#define MIN_WAIT_TICKS 10
#define MAX_WAIT_TICKS 60
#define RETURN_ACCEL 36.0f
#define RETURN_SPEED 160.0f
#define HEAD_HEIGHT 130.0f
#define SPIN_TURN 0x1800
#define SPIN_TICKS 40
#define SPIN_MIN_RADIUS 120.0f
#define SPIN_MAX_RADIUS 450.0f
#define MAX_HITS 12
#define RIVAL_RADIUS 60.0f
#define RIVAL_HEIGHT 160.0f

#define MOUTH_HEIGHT 95.0f
#define TONGUE_LENGTH 480.0f
#define TONGUE_SPEED 100.0f
#define TONGUE_RETURN_SPEED 100.0f
#define TONGUE_OUT_TICKS 6

enum Contact { CONTACT_NONE, CONTACT_PASS, CONTACT_STOP, CONTACT_TAKEN };

static struct {
    s32 state; // SM64_CAP_*
    s32 kind;  // SM64_THROW_*
    Vec3f pos;
    Vec3f dir;
    s16 yaw;
    f32 speed;
    f32 left;     // distance still to go
    s32 timer;    // in this state
    s32 airTicks; // since the throw
    bool sought;
    bool meeting;   // stays put for Mario, who is diving at him
    Vec3f meetingPoint;
    bool harmless;  // on the way back from something he let go of
    bool leftMario; // has been away from him, so touching him again counts
    struct Object *hits[MAX_HITS];
    s32 hitCount;
    s16 spinAngle;
} sCap;

static u32 sGeneration;
static struct Object *sGrabTarget;
static struct Object *sGrabPoint; // where to go to grab it: Bowser's tail is an object of its own
static bool sPulling;

bool cappy_is_home(void) {
    return sCap.state == SM64_CAP_WORN;
}

void cappy_reset(void) {
    memset(&sCap, 0, sizeof(sCap));
    sGrabTarget = sGrabPoint = NULL;
    sPulling = false;
    tongue_drop();
}

static void enter(s32 state) {
    sCap.state = state;
    sCap.timer = 0;
}

static void play_cap_sound(s32 sound) {
    play_sound(sound, gMarioObject->header.gfx.cameraToObject);
}

static bool is_behavior(const struct Object *obj, const BehaviorScript *behavior) {
    return obj->behavior == segmented_to_virtual(behavior);
}

bool cappy_is_boss(const struct Object *obj) {
    static const BehaviorScript *const bosses[] = {
        bhvBowser, bhvBowserBodyAnchor, bhvBowserTailAnchor, bhvKingBobomb, bhvWhompKingBoss,
        bhvWigglerHead, bhvWigglerBody, bhvEyerokHand, bhvEyerokBoss, bhvBalconyBigBoo,
        bhvMerryGoRoundBigBoo, bhvGhostHuntBigBoo, bhvBigBully, bhvBigBullyWithMinions, bhvBigChillBully,
    };
    for (s32 i = 0; i < (s32) ARRAY_COUNT(bosses); i++) {
        if (is_behavior(obj, bosses[i])) {
            return true;
        }
    }
    return false;
}

bool cappy_is_attackable(const struct Object *obj) {
    const u32 attackable = INTERACT_KOOPA | INTERACT_BREAKABLE | INTERACT_BOUNCE_TOP | INTERACT_BOUNCE_TOP2
                           | INTERACT_BULLY | INTERACT_MR_BLIZZARD | INTERACT_HIT_FROM_BELOW;
    return (obj->oInteractType & attackable) != 0
           || ((obj->oInteractType & INTERACT_GRABBABLE) && (obj->oInteractionSubtype & INT_SUBTYPE_KICKABLE));
}

void cappy_attack(struct Object *obj, s16 yaw, s32 attack) {
    if (obj->oInteractType & INTERACT_BULLY) {
        obj->oMoveAngleYaw = yaw; // The same push as in interact_bully()
        obj->oForwardVel = 3392.0f / obj->hitboxRadius;
    }
    obj->oInteractStatus = attack | INT_STATUS_INTERACTED | INT_STATUS_WAS_ATTACKED;
}

bool cappy_overlaps(const struct Object *obj, const Vec3f pos, f32 radius, f32 halfHeight) {
    const f32 bottom = obj->oPosY - obj->hitboxDownOffset;
    const f32 dx = obj->oPosX - pos[0], dz = obj->oPosZ - pos[2];
    const f32 reach = obj->hitboxRadius + radius;
    return dx * dx + dz * dz < reach * reach && pos[1] + halfHeight > bottom
           && pos[1] - halfHeight < bottom + obj->hitboxHeight;
}

/** Whether the game lets this be picked up from where Mario is. */
static bool is_grabbable(const struct MarioState *m, const struct Object *obj) {
    if (!(obj->oInteractType & INTERACT_GRABBABLE) || (obj->oInteractionSubtype & INT_SUBTYPE_NOT_GRABBABLE)
        || (obj->activeFlags & ACTIVE_FLAG_FAR_AWAY) || obj->oHeldState != HELD_FREE) {
        return false;
    }
    if (obj->oInteractionSubtype & INT_SUBTYPE_GRABS_MARIO) { // Only from behind
        const s16 toMario = atan2s(m->pos[2] - obj->oPosZ, m->pos[0] - obj->oPosX);
        return ABS((s16) (toMario - obj->oMoveAngleYaw)) > 0x5555;
    }
    return true;
}

static bool can_pull(const struct MarioState *m) {
    return modern_moves_enabled() && m->heldObj == NULL && m->riddenObj == NULL && m->health >= 0x100
           && (m->action & ACT_GROUP_MASK) != ACT_GROUP_SUBMERGED
           && !(m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE));
}

static void pull_to(struct MarioState *m, struct Object *target, struct Object *point) {
    sGrabTarget = target;
    sGrabPoint = point;
    set_mario_action(m, ACT_CAP_REEL, 0);
}

static s16 get_heading(void) {
    return sCap.state == SM64_CAP_RETURNING ? atan2s(sCap.dir[2], sCap.dir[0]) : sCap.yaw;
}

static enum Contact touch_object(struct Object *obj) {
    struct MarioState *m = gMarioState;
    if (sCap.state != SM64_CAP_RETURNING) {
        rules_check_target(obj); // Or he would tell who is in disguise for free
    }
    if (captures_is_target(obj) && can_pull(m) && captures_take(m, obj)) {
        return CONTACT_TAKEN;
    }
    if (characters_has_tongue() && tongue_is_food(obj)) {
        tongue_take(obj);
        return CONTACT_TAKEN;
    }
    if (obj->oInteractType & INTERACT_COIN) {
        if (!(obj->oInteractStatus & INT_STATUS_INTERACTED)) {
            interact_coin(m, INTERACT_COIN, obj);
        }
        return CONTACT_PASS;
    }
    if (is_behavior(obj, bhvBowserTailAnchor)) {
        struct Object *bowser = obj->parentObj;
        if (can_pull(m) && bowser->oHeldState == HELD_FREE && bowser->oAction != 4) {
            pull_to(m, bowser, obj);
            return CONTACT_TAKEN;
        }
        return CONTACT_STOP;
    }
    if (is_grabbable(m, obj)) {
        if (!can_pull(m)) {
            return CONTACT_STOP;
        }
        pull_to(m, obj, obj);
        return CONTACT_TAKEN;
    }
    if (cappy_is_boss(obj)) {
        return CONTACT_STOP;
    }
    if (cappy_is_attackable(obj)) {
        cappy_attack(obj, get_heading(), ATTACK_PUNCH);
        return CONTACT_STOP;
    }
    return CONTACT_NONE;
}

static bool was_hit(const struct Object *obj) {
    for (s32 i = 0; i < sCap.hitCount; i++) {
        if (sCap.hits[i] == obj) {
            return true;
        }
    }
    return false;
}

static enum Contact touch_objects(void) {
    const f32 halfHeight = sCap.state == SM64_CAP_RETURNING ? RETURN_HALF_HEIGHT : CAP_HALF_HEIGHT;
    enum Contact result = CONTACT_NONE;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        struct Object *obj = &gObjectPool[i];
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj == gMarioObject || obj == gMarioState->heldObj
            || obj->oIntangibleTimer != 0 || obj->hitboxRadius <= 0.0f || was_hit(obj)
            || !cappy_overlaps(obj, sCap.pos, CAP_RADIUS, halfHeight)) {
            continue;
        }
        const enum Contact contact = touch_object(obj);
        if (contact == CONTACT_NONE) {
            continue;
        }
        if (sCap.hitCount < MAX_HITS) {
            sCap.hits[sCap.hitCount++] = obj;
        }
        if (contact == CONTACT_TAKEN) {
            return contact;
        }
        result = MAX(result, contact);
    }
    return result;
}

static void touch_rivals(void) {
    const f32 reach = CAP_RADIUS + RIVAL_RADIUS;
    s32 id;
    const f32 *pos;
    if (sCap.state == SM64_CAP_RETURNING) {
        return;
    }
    for (s32 i = 0; (pos = rules_get_rival(i, &id)) != NULL; i++) {
        const f32 dx = pos[0] - sCap.pos[0], dz = pos[2] - sCap.pos[2];
        if (dx * dx + dz * dz < reach * reach && sCap.pos[1] > pos[1] - CAP_HALF_HEIGHT
            && sCap.pos[1] < pos[1] + RIVAL_HEIGHT + CAP_HALF_HEIGHT && rules_cap_hit(id)) {
            enter(SM64_CAP_RETURNING);
            play_cap_sound(SOUND_ACTION_BONK);
            return;
        }
    }
}

/** Moves by one short step. Returns whether there was room. */
static bool move_by(const Vec3f delta) {
    struct WallCollisionData walls = { 0 };
    struct Surface *floor, *ceiling;
    const f32 maxClimb = 60.0f, hover = 35.0f;

    walls.x = sCap.pos[0] + delta[0];
    walls.y = sCap.pos[1] + delta[1];
    walls.z = sCap.pos[2] + delta[2];
    walls.radius = CAP_RADIUS;
    if (find_wall_collisions(&walls) > 0) {
        for (s32 i = 0; i < walls.numWalls; i++) {
            struct Object *obj = walls.walls[i]->object;
            if (obj != NULL && !was_hit(obj)) {
                if (sCap.hitCount < MAX_HITS) {
                    sCap.hits[sCap.hitCount++] = obj;
                }
                if (touch_object(obj) == CONTACT_TAKEN) {
                    return true;
                }
            }
        }
        // Grazing it along is not hitting it
        const f32 facing = walls.walls[0]->normal.x * delta[0] + walls.walls[0]->normal.z * delta[2];
        const f32 length = sqrtf(delta[0] * delta[0] + delta[2] * delta[2]);
        if (facing < -0.35f * length) {
            return false;
        }
    }
    f32 y = walls.y;
    const f32 height = find_floor(walls.x, y + maxClimb, walls.z, &floor);
    if (floor == NULL) {
        return false;
    }
    if (y < height + hover) {
        if (height + hover - y > maxClimb) {
            return false;
        }
        y = height + hover;
    } else if (sCap.kind == SM64_THROW_DOWN && !sCap.sought) {
        y = MAX(height + hover, y - 24.0f); // Follows the ground
    }
    if (find_ceil(walls.x, y - 20.0f, walls.z, &ceiling) < y + 20.0f && ceiling != NULL && delta[1] > 0.0f) {
        return false;
    }
    vec3f_set(sCap.pos, walls.x, y, walls.z);
    return true;
}

/** Goes that far in the current direction, hitting whatever is on the way. */
static bool fly(f32 distance) {
    while (distance > 0.0f) {
        const f32 length = MIN(distance, STEP_LENGTH);
        const Vec3f delta = { sCap.dir[0] * length, sCap.dir[1] * length, sCap.dir[2] * length };
        const enum Contact contact = touch_objects();
        if (contact == CONTACT_TAKEN) {
            return true;
        }
        if (contact == CONTACT_STOP || !move_by(delta)) {
            return false;
        }
        if (sCap.state != SM64_CAP_FLYING) {
            return true;
        }
        distance -= length;
    }
    return true;
}

static bool is_held(void) {
    return modern_moves_holds_throw();
}

static void get_head(const struct MarioState *m, Vec3f out) {
    vec3f_copy(out, (f32 *) m->pos);
    out[1] += HEAD_HEIGHT;
}

/** The tongue starts in Yoshi's mouth and goes along with him. */
static void get_mouth(const struct MarioState *m, Vec3f out) {
    const f32 ahead = 40.0f;
    vec3f_set(out, m->pos[0] + ahead * sins(m->faceAngle[1]), m->pos[1] + MOUTH_HEIGHT,
              m->pos[2] + ahead * coss(m->faceAngle[1]));
}

static bool attracts_tongue(const struct Object *obj) {
    if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj == gMarioObject || obj == gMarioState->heldObj) {
        return false;
    }
    return tongue_is_food(obj)
           || (obj->oIntangibleTimer == 0 && obj->hitboxRadius > 0.0f
               && ((obj->oInteractType & INTERACT_COIN) || is_behavior(obj, bhvBowserTailAnchor)
                   || is_grabbable(gMarioState, obj) || (cappy_is_attackable(obj) && !cappy_is_boss(obj))));
}

/** Points it at the nearest thing ahead worth licking. */
static void aim_tongue(void) {
    const f32 minAim = 0.8f, maxHeight = 260.0f, coinHandicap = 150.0f;
    f32 best = TONGUE_LENGTH;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *obj = &gObjectPool[i];
        if (!attracts_tongue(obj)) {
            continue;
        }
        const f32 bottom = obj->oPosY - obj->hitboxDownOffset;
        const f32 y = MAX(bottom + 10.0f, MIN(sCap.pos[1], bottom + 0.6f * obj->hitboxHeight));
        const f32 dx = obj->oPosX - sCap.pos[0], dy = y - sCap.pos[1], dz = obj->oPosZ - sCap.pos[2];
        const f32 distance = sqrtf(dx * dx + dy * dy + dz * dz);
        const f32 cost = MAX(distance - obj->hitboxRadius, 0.0f) + (obj->oInteractType & INTERACT_COIN ? coinHandicap : 0.0f);
        if (distance > 1.0f && cost < best && ABS(dy) < maxHeight
            && coss(atan2s(dz, dx) - gMarioState->faceAngle[1]) > minAim) {
            best = cost;
            vec3f_set(sCap.dir, dx / distance, dy / distance, dz / distance);
        }
    }
}

static void throw_tongue(const struct MarioState *m) {
    get_mouth(m, sCap.pos);
    sCap.left = 0.0f; // How long it is
    if (sCap.kind == SM64_THROW_UP) {
        vec3f_set(sCap.dir, 0.0f, 1.0f, 0.0f);
    } else if (sCap.kind == SM64_THROW_DOWN && (m->action & ACT_FLAG_AIR)) {
        vec3f_set(sCap.dir, 0.6f * sins(sCap.yaw), -0.8f, 0.6f * coss(sCap.yaw));
    } else {
        aim_tongue();
    }
}

static void update_tongue(struct MarioState *m) {
    Vec3f mouth;
    get_mouth(m, mouth);
    if (sCap.state == SM64_CAP_FLYING) {
        sCap.left = MIN(sCap.left + TONGUE_SPEED, TONGUE_LENGTH);
        Vec3f way = { mouth[0] + sCap.dir[0] * sCap.left - sCap.pos[0], mouth[1] + sCap.dir[1] * sCap.left - sCap.pos[1],
                      mouth[2] + sCap.dir[2] * sCap.left - sCap.pos[2] };
        const f32 length = sqrtf(way[0] * way[0] + way[1] * way[1] + way[2] * way[2]);
        enum Contact contact = touch_objects();
        bool clear = true;
        for (f32 left = length; left > 0.0f && clear && contact < CONTACT_STOP; left -= STEP_LENGTH) {
            const f32 part = MIN(left, STEP_LENGTH) / length;
            const Vec3f delta = { way[0] * part, way[1] * part, way[2] * part };
            clear = move_by(delta);
            if (!tongue_is_full() && m->action != ACT_CAP_REEL) {
                contact = touch_objects();
            }
        }
        if (m->action == ACT_CAP_REEL) {
            return;
        }
        if (!clear || contact == CONTACT_STOP) {
            play_cap_sound(SOUND_ACTION_BONK);
        }
        if (!clear || contact >= CONTACT_STOP || tongue_is_full() || ++sCap.timer > TONGUE_OUT_TICKS) {
            enter(SM64_CAP_RETURNING);
        }
        tongue_carry(sCap.pos);
        return;
    }
    const Vec3f away = { sCap.pos[0] - mouth[0], sCap.pos[1] - mouth[1], sCap.pos[2] - mouth[2] };
    const f32 length = sqrtf(away[0] * away[0] + away[1] * away[1] + away[2] * away[2]);
    if (length <= TONGUE_RETURN_SPEED || ++sCap.timer > 20) {
        const bool ate = tongue_is_full();
        tongue_swallow(m);
        cappy_reset();
        if (ate) {
            play_sound(SOUND_MENU_ENTER_PIPE, gDefaultSoundArgs);
        }
        return;
    }
    for (s32 i = 0; i < 3; i++) {
        sCap.pos[i] = mouth[i] + away[i] * (length - TONGUE_RETURN_SPEED) / length;
    }
    tongue_carry(sCap.pos);
}

bool cappy_throw(struct MarioState *m, s32 kind) {
    if (!cappy_is_home()) {
        return false;
    }
    memset(&sCap, 0, sizeof(sCap));
    enter(SM64_CAP_FLYING);
    if (characters_has_tongue()) {
        characters_say(SM64_VOICE_TONGUE);
    }
    sCap.kind = kind;
    sCap.yaw = sCap.spinAngle = m->faceAngle[1];
    vec3f_copy(sCap.pos, (f32 *) m->pos);
    sCap.pos[1] += THROW_HEIGHT;
    vec3f_set(sCap.dir, sins(sCap.yaw), 0.0f, coss(sCap.yaw));
    sCap.speed = THROW_SPEED;
    sCap.left = THROW_DISTANCE;
    if (kind == SM64_THROW_UP) {
        vec3f_set(sCap.dir, 0.0f, 1.0f, 0.0f);
        sCap.left = THROW_UP_DISTANCE;
    } else if (kind == SM64_THROW_DOWN) {
        sCap.speed = ROLL_SPEED;
        if (m->action & ACT_FLAG_AIR) {
            vec3f_set(sCap.dir, 0.0f, -1.0f, 0.0f);
            sCap.left = THROW_DISTANCE;
        } else {
            sCap.left = ROLL_DISTANCE;
        }
    }
    if (characters_has_tongue()) {
        throw_tongue(m);
    }
    play_cap_sound(characters_has_tongue() ? SOUND_ACTION_THROW : SOUND_ACTION_SPIN);
    return true;
}

void cappy_seek(struct MarioState *m) {
    if (characters_has_tongue() || sCap.sought || (sCap.state != SM64_CAP_FLYING && sCap.state != SM64_CAP_WAITING)) {
        return;
    }
    const struct Object *nearest = NULL;
    f32 best = SEEK_DISTANCE;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *obj = &gObjectPool[i];
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj == gMarioObject || was_hit(obj) || cappy_is_boss(obj)) {
            continue;
        }
        const bool touchable = obj->oIntangibleTimer == 0 && obj->hitboxRadius > 0.0f
                               && ((obj->oInteractType & INTERACT_COIN) || cappy_is_attackable(obj));
        if (!touchable && !captures_is_target(obj)) {
            continue;
        }
        const f32 dx = obj->oPosX - sCap.pos[0], dy = obj->oPosY + 40.0f - sCap.pos[1], dz = obj->oPosZ - sCap.pos[2];
        const f32 distance = sqrtf(dx * dx + dy * dy + dz * dz);
        if (distance > 1.0f && distance < best) {
            best = distance;
            nearest = obj;
            vec3f_set(sCap.dir, dx / distance, dy / distance, dz / distance);
        }
    }
    if (nearest == NULL) {
        vec3f_set(sCap.dir, sins(m->faceAngle[1]), 0.0f, coss(m->faceAngle[1]));
        best = 0.5f * THROW_DISTANCE;
    }
    sCap.sought = true;
    sCap.speed = SEEK_SPEED;
    sCap.left = best + 80.0f;
    enter(SM64_CAP_FLYING);
    play_cap_sound(SOUND_ACTION_SPIN);
}

bool cappy_meet(struct MarioState *m) {
    const f32 maxDistance = 800.0f, minDistance = 60.0f;
    Vec3f point;

    if ((sCap.state != SM64_CAP_FLYING && sCap.state != SM64_CAP_WAITING && sCap.state != SM64_CAP_RETURNING)
        || sCap.harmless || characters_has_tongue()) {
        return false;
    }
    const bool arriving = sCap.state == SM64_CAP_FLYING && (sCap.kind != SM64_THROW_SPIN || sCap.sought);
    for (s32 i = 0; i < 3; i++) {
        point[i] = sCap.pos[i] + (arriving ? sCap.dir[i] * sCap.left : 0.0f);
    }
    const f32 dx = point[0] - m->pos[0], dz = point[2] - m->pos[2];
    const f32 distance = sqrtf(dx * dx + dz * dz);
    if (distance > maxDistance || distance < minDistance || coss(atan2s(dz, dx) - m->faceAngle[1]) < 0.5f) {
        return false;
    }
    sCap.meeting = true;
    vec3f_copy(sCap.meetingPoint, point);
    if (!arriving) {
        enter(SM64_CAP_WAITING);
    }
    return true;
}

const f32 *cappy_get_meeting_point(void) {
    return sCap.meetingPoint;
}

static void update_flight(void) {
    if (sCap.kind == SM64_THROW_SPIN && !sCap.sought) {
        // Around Mario, wider and wider
        const f32 radius = SPIN_MIN_RADIUS + (SPIN_MAX_RADIUS - SPIN_MIN_RADIUS) * sCap.timer / SPIN_TICKS;
        sCap.spinAngle += SPIN_TURN;
        Vec3f delta = { gMarioState->pos[0] + radius * sins(sCap.spinAngle) - sCap.pos[0],
                        gMarioState->pos[1] + THROW_HEIGHT - sCap.pos[1],
                        gMarioState->pos[2] + radius * coss(sCap.spinAngle) - sCap.pos[2] };
        const f32 length = sqrtf(delta[0] * delta[0] + delta[1] * delta[1] + delta[2] * delta[2]);
        if (length > 1.0f) {
            vec3f_set(sCap.dir, delta[0] / length, delta[1] / length, delta[2] / length);
            fly(length); // Enemies are knocked away, and he goes on
        }
        if (sCap.state == SM64_CAP_FLYING && ++sCap.timer > SPIN_TICKS) {
            enter(SM64_CAP_RETURNING);
        }
        return;
    }
    const f32 brakeDistance = sCap.speed * BRAKE_TICKS * 0.5f;
    f32 distance = sCap.speed;
    if (sCap.left < brakeDistance) {
        distance = MAX(sCap.speed * sCap.left / brakeDistance, 6.0f);
    }
    distance = MIN(distance, sCap.left);
    sCap.left -= distance;
    const bool clear = fly(distance);
    if (sCap.state != SM64_CAP_FLYING) {
        return;
    }
    if (!clear) {
        play_cap_sound(SOUND_ACTION_BONK);
        enter(sCap.meeting ? SM64_CAP_WAITING : SM64_CAP_RETURNING);
    } else if (sCap.left <= 0.0f) {
        enter(SM64_CAP_WAITING);
    }
}

static void update_wait(void) {
    sCap.timer++;
    const enum Contact contact = touch_objects();
    if (contact == CONTACT_TAKEN) {
        return;
    }
    if (sCap.meeting) {
        sCap.meeting = gMarioState->action == ACT_DIVE;
    } else if (contact == CONTACT_STOP || sCap.timer > MAX_WAIT_TICKS || (sCap.timer > MIN_WAIT_TICKS && !is_held())) {
        enter(SM64_CAP_RETURNING);
    } else if (sCap.timer % 10 == 1) {
        play_cap_sound(SOUND_ACTION_SPIN);
    }
}

static void update_return(void) {
    const f32 rising = 250.0f; // As low as when he left, and up to the head at the end
    Vec3f head;
    get_head(gMarioState, head);
    const f32 dx = head[0] - sCap.pos[0], dz = head[2] - sCap.pos[2];
    if (dx * dx + dz * dz > rising * rising) {
        head[1] = gMarioState->pos[1] + THROW_HEIGHT;
    }
    const f32 dy = head[1] - sCap.pos[1];
    const f32 distance = sqrtf(dx * dx + dy * dy + dz * dz);

    sCap.timer++;
    const f32 speed = MIN(RETURN_ACCEL * sCap.timer, RETURN_SPEED);
    if (distance <= speed + CAP_RADIUS || sCap.timer > 90) {
        cappy_reset();
        play_cap_sound(SOUND_ACTION_PAT_BACK);
        return;
    }
    vec3f_set(sCap.dir, dx / distance, dy / distance, dz / distance);
    for (f32 left = speed; left > 0.0f; left -= STEP_LENGTH) {
        const f32 length = MIN(left, STEP_LENGTH);
        if (!sCap.harmless && touch_objects() == CONTACT_TAKEN) {
            return;
        }
        for (s32 i = 0; i < 3; i++) {
            sCap.pos[i] += sCap.dir[i] * length;
        }
    }
}

/** Jumping on him makes Mario bounce. */
static void check_mario(struct MarioState *m) {
    const f32 reach = 95.0f;
    const f32 dx = m->pos[0] - sCap.pos[0], dz = m->pos[2] - sCap.pos[2];
    const f32 above = sCap.pos[1] - m->pos[1];
    const bool touching = dx * dx + dz * dz < reach * reach && above > -60.0f && above < 190.0f;

    if (!touching) {
        sCap.leftMario = true;
    } else if (sCap.leftMario && sCap.state != SM64_CAP_RETURNING && modern_moves_can_bounce(m)) {
        modern_moves_bounce(m);
        enter(SM64_CAP_RETURNING);
    }
}

void cappy_set_on_enemy(const Vec3f pos, s16 yaw) {
    if (sCap.state != SM64_CAP_ON_ENEMY) {
        enter(SM64_CAP_ON_ENEMY);
    }
    vec3f_copy(sCap.pos, (f32 *) pos);
    sCap.yaw = yaw;
}

void cappy_return_from(const Vec3f pos) {
    vec3f_copy(sCap.pos, (f32 *) pos);
    sCap.harmless = true; // Or he would catch the next one before Mario could get away
    enter(SM64_CAP_RETURNING);
}

void cappy_update(void) {
    const u32 generation = level_mesh_generation();
    if (generation != sGeneration || gMarioObject == NULL) {
        sGeneration = generation;
        tongue_reset(); // What it had is gone with the level
        cappy_reset();
        captures_reset();
        modern_moves_reset();
        return;
    }
    if (!modern_moves_is_playing()) {
        return;
    }
    struct MarioState *m = gMarioState;
    captures_update();
    tongue_digest();
    const bool busy = (m->action & ACT_GROUP_MASK) == ACT_GROUP_CUTSCENE || !characters_can_throw(m);
    if (cappy_is_home() || sCap.state == SM64_CAP_ON_ENEMY) {
        return;
    }
    if (busy) {
        cappy_reset();
        return;
    }
    if (m->action == ACT_CAP_REEL) {
        return; // Waits for Mario where he is
    }
    sCap.airTicks++;
    if (characters_has_tongue()) {
        update_tongue(m);
        if (!cappy_is_home()) {
            touch_rivals(); // Friends are not on the menu: they bounce, as on Cappy
        }
        return;
    }
    switch (sCap.state) {
        case SM64_CAP_FLYING:
            update_flight();
            break;
        case SM64_CAP_WAITING:
            update_wait();
            break;
        case SM64_CAP_RETURNING:
            update_return();
            break;
    }
    if (!cappy_is_home() && sCap.state != SM64_CAP_ON_ENEMY && m->action != ACT_CAP_REEL) {
        check_mario(m);
        touch_rivals();
    }
}

int32_t sm64_bridge_get_cap_state(SM64CapSnapshot *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (gMarioObject == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    out->state = sCap.state;
    out->throw_kind = sCap.kind;
    memcpy(out->pos, sCap.pos, sizeof(out->pos));
    out->yaw = sCap.yaw;
    return SM64_BRIDGE_OK;
}

// Being pulled to what he caught

static s32 stop_pulling(struct MarioState *m) {
    sGrabTarget = sGrabPoint = NULL;
    if (!cappy_is_home()) {
        sCap.harmless = true;
        enter(SM64_CAP_RETURNING);
    }
    mario_set_forward_vel(m, 0.0f);
    m->vel[1] = 0.0f;
    return set_mario_action(m, ACT_FREEFALL, 0);
}

static s32 grab_target(struct MarioState *m) {
    struct Object *target = sGrabTarget;
    const f32 maxDrop = 300.0f;
    if (m->floor == NULL || m->pos[1] - m->floorHeight > maxDrop) {
        return stop_pulling(m);
    }
    m->pos[1] = m->floorHeight;
    mario_set_forward_vel(m, 0.0f);
    m->vel[1] = 0.0f;
    m->interactObj = m->usedObj = target;
    if (is_behavior(target, bhvBowser)) {
        m->faceAngle[1] = target->oMoveAngleYaw;
        target->oIntangibleTimer = 0; // What touching the tail does
        sGrabPoint->oAction = 2;
        set_mario_action(m, ACT_PICKING_UP_BOWSER, 0);
    } else {
        set_mario_action(m, ACT_PICKING_UP, 0);
    }
    sGrabTarget = sGrabPoint = NULL;
    cappy_reset();
    return FALSE;
}

s32 cappy_act_reel(struct MarioState *m) {
    const f32 speed = 80.0f;
    const s32 maxTicks = 20;
    const bool capturing = captures_active();
    struct Object *point = sGrabPoint;
    Vec3f target;
    f32 stop = 5.0f;

    if (capturing) {
        vec3f_copy(target, (f32 *) *captures_get_target());
    } else {
        if (point == NULL || !(point->activeFlags & ACTIVE_FLAG_ACTIVE) || sGrabTarget == NULL
            || !(sGrabTarget->activeFlags & ACTIVE_FLAG_ACTIVE) || sGrabTarget->oHeldState != HELD_FREE) {
            return stop_pulling(m);
        }
        vec3f_copy(target, &point->oPosX);
        stop = MIN(point->hitboxRadius, 150.0f) + 30.0f;
    }
    const f32 dx = target[0] - m->pos[0], dy = target[1] - m->pos[1], dz = target[2] - m->pos[2];
    const f32 distance = sqrtf(dx * dx + dy * dy + dz * dz);
    const f32 length = MIN(speed, MAX(distance - stop, 0.0f));

    if (m->actionTimer++ == 0) {
        play_sound(SOUND_MARIO_WHOA, m->marioObj->header.gfx.cameraToObject);
    }
    if (distance > 1.0f) {
        m->faceAngle[1] = atan2s(dz, dx);
        const Vec3f next = { m->pos[0] + dx / distance * length, m->pos[1] + dy / distance * length,
                             m->pos[2] + dz / distance * length };
        struct Surface *floor;
        const f32 height = find_floor(next[0], next[1] + 80.0f, next[2], &floor);
        if (floor != NULL) {
            vec3f_copy(m->pos, (f32 *) next);
            m->floor = floor;
            m->floorHeight = height;
        }
    }
    set_mario_animation(m, MARIO_ANIM_DIVE);
    vec3f_copy(m->marioObj->header.gfx.pos, m->pos);
    vec3s_set(m->marioObj->header.gfx.angle, 0, m->faceAngle[1], 0);
    if (distance - length <= stop + 1.0f || m->actionTimer > maxTicks) {
        if (capturing) {
            captures_begin(m);
            return FALSE;
        }
        return grab_target(m);
    }
    return FALSE;
}
