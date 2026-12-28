// Objects that are only there to be seen: other players' disguises and captured enemies,
// and this player's own disguise. They are drawn by the game like any other.

#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "behavior_data.h"
#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/level_update.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "game/spawn_object.h"
#include "model_ids.h"
#include "object_constants.h"
#include "object_fields.h"

#include "headless_internal.h"

// From behavior_data.c
#define BHV_WORD(command, value) ((uintptr_t) (((u32) (command) << 24) | ((u32) (value) << 16)))
#define LOAD_ANIMATIONS_WORD BHV_WORD(0x27, 0x26) // into oAnimations
#define GOTO_WORD BHV_WORD(0x04, 0)
#define BEGIN_LOOP_WORD BHV_WORD(0x08, 0)
#define MAX_SCRIPT_WORDS 40

// Moles rarely stand still, so whoever copies one always gets this pose, whose center is
// this far above the feet
#define MOLE_POSE 3
#define MOLE_CENTER 47.0f

// The lid is as flat as the ground it would be in
#define LID_HEIGHT 6.0f

#define MIN_SCALE 0.2f
#define MAX_SCALE 6.0f

/** Does nothing, forever. */
const BehaviorScript gPuppetScript[] = {
    BHV_WORD(0x00, OBJ_LIST_DEFAULT),
    BHV_WORD(0x0A, 0),
};

struct LookKind {
    const BehaviorScript *behavior;
    u16 model;
    u8 animCount; // how many of its animations may be asked for
    bool floats;  // it stays in the air, so its height above the ground is part of the look
};

// Their order goes through the network: only add at the end, and change the program's
// protocol version when doing it.
static const struct LookKind sKinds[] = {
    { bhvGoomba, MODEL_GOOMBA, 1, false },
    { bhvBobomb, MODEL_BLACK_BOBOMB, 1, false },
    { bhvSmallWhomp, MODEL_WHOMP, 2, false },
    { bhvThwomp, MODEL_THWOMP, 0, false },
    { bhvThwomp2, MODEL_THWOMP, 0, false },
    { bhvTree, MODEL_BOB_BUBBLY_TREE, 0, false },
    { bhvTree, MODEL_COURTYARD_SPIKY_TREE, 0, false },
    { bhvTree, MODEL_CCM_SNOW_TREE, 0, false },
    { bhvTree, MODEL_UNKNOWN_TREE_1A, 0, false },
    { bhvTree, MODEL_SSL_PALM_TREE, 0, false },
    { bhvMessagePanel, MODEL_WOODEN_SIGNPOST, 0, false },
    { bhvBreakableBox, MODEL_BREAKABLE_BOX, 0, false },
    { bhvBreakableBoxSmall, MODEL_BREAKABLE_BOX_SMALL, 0, false },
    { bhvHiddenObject, MODEL_BREAKABLE_BOX, 0, false },
    { bhvJumpingBox, MODEL_BREAKABLE_BOX, 0, false },
    { bhvPushableMetalBox, MODEL_METAL_BOX, 0, false },
    { bhvExclamationBox, MODEL_EXCLAMATION_BOX, 0, true },
    { bhvYellowCoin, MODEL_YELLOW_COIN, 0, true },
    { bhvOneCoin, MODEL_YELLOW_COIN, 0, true },
    { bhvRedCoin, MODEL_RED_COIN, 0, true },
    { bhvMovingBlueCoin, MODEL_BLUE_COIN, 0, true },
    { bhvBlueCoinSwitch, MODEL_BLUE_COIN_SWITCH, 0, false },
    { bhvFloorSwitchHiddenObjects, MODEL_PURPLE_SWITCH, 0, false },
    { bhvRecoveryHeart, MODEL_HEART, 0, true },
    { bhvWoodenPost, MODEL_WOODEN_POST, 0, false },
    { bhvBobombBuddy, MODEL_BOBOMB_BUDDY, 1, false },
    { bhvBobombBuddyOpensCannon, MODEL_BOBOMB_BUDDY, 1, false },
    { bhvCannonClosed, MODEL_DL_CANNON_LID, 0, false },
    { bhvKoopa, MODEL_KOOPA_WITH_SHELL, 1, false },
    { bhvKoopa, MODEL_KOOPA_WITHOUT_SHELL, 1, false },
    { bhvPiranhaPlant, MODEL_PIRANHA_PLANT, 1, false },
    { bhvFirePiranhaPlant, MODEL_PIRANHA_PLANT, 1, false },
    { bhvChuckya, MODEL_CHUCKYA, 1, false },
    { bhvHeaveHo, MODEL_HEAVE_HO, 1, false },
    { bhvSmallPenguin, MODEL_PENGUIN, 1, false },
    { bhvSpindrift, MODEL_SPINDRIFT, 1, false },
    { bhvMoneybag, MODEL_MONEYBAG, 1, false },
    { bhvFlyGuy, MODEL_FLYGUY, 1, true },
    { bhvScuttlebug, MODEL_SCUTTLEBUG, 1, false },
    { bhvSmallBully, MODEL_BULLY, 1, false },
    { bhvSnufit, MODEL_SNUFIT, 0, true },
    { bhvCirclingAmp, MODEL_AMP, 1, true },
    { bhvHomingAmp, MODEL_AMP, 1, true },
    { bhvSkeeter, MODEL_SKEETER, 1, false },
    { bhvMontyMole, MODEL_MONTY_MOLE, 4, false },
    { bhvBoo, MODEL_BOO, 0, true },
    { bhvGhostHuntBoo, MODEL_BOO, 0, true },
    { bhvHauntedChair, MODEL_HAUNTED_CHAIR, 1, false },
    { bhvToadMessage, MODEL_TOAD, 1, false },
    { bhv1Up, MODEL_1UP, 0, true },
    { bhvCapSwitch, MODEL_CAP_SWITCH, 0, false },
    { bhvDoor, MODEL_CASTLE_DOOR_0_STARS, 1, false },
    { bhvDoor, MODEL_CASTLE_DOOR_1_STAR, 1, false },
    { bhvDoor, MODEL_CASTLE_DOOR_3_STARS, 1, false },
    { bhvDoor, MODEL_CASTLE_WOODEN_DOOR, 1, false },
    { bhvDoorWarp, MODEL_CASTLE_KEY_DOOR, 1, false },
    { bhvDoorWarp, MODEL_CASTLE_CASTLE_DOOR, 1, false },
    { bhvDoorWarp, MODEL_CASTLE_METAL_DOOR, 1, false },
    { bhvFlame, MODEL_RED_FLAME, 0, true },
    { bhvFlame, MODEL_BLUE_FLAME, 0, true },
};

struct Puppet {
    SM64Puppet state;
    struct Object *obj;
};

static struct Puppet sPuppets[SM64_MAX_PUPPETS];
static s32 sPuppetCount = 0;

static bool is_alive(const struct Puppet *puppet) {
    return puppet->obj != NULL && (puppet->obj->activeFlags & ACTIVE_FLAG_ACTIVE)
           && puppet->obj->behavior == gPuppetScript;
}

static const struct LookKind *get_kind(s32 kind) {
    return kind >= 0 && kind < (s32) ARRAY_COUNT(sKinds) ? &sKinds[kind] : NULL;
}

static struct Animation **find_animations(const BehaviorScript *script) {
    script = segmented_to_virtual(script);
    for (s32 i = 0, words = 0; words < MAX_SCRIPT_WORDS && script[i] != BEGIN_LOOP_WORD; i++, words++) {
        if (script[i] == LOAD_ANIMATIONS_WORD) {
            return (struct Animation **) script[i + 1];
        }
        if (script[i] == GOTO_WORD) { // Doors to other places go on as doors
            script = segmented_to_virtual((const void *) script[i + 1]);
            i = -1;
        }
    }
    return NULL;
}

/** The place of an object in the list, or -1. */
static s32 find_kind(const struct Object *obj) {
    for (s32 i = 0; i < (s32) ARRAY_COUNT(sKinds); i++) {
        if (obj->behavior == segmented_to_virtual(sKinds[i].behavior)
            && obj->header.gfx.sharedChild != NULL
            && obj->header.gfx.sharedChild == gLoadedGraphNodes[sKinds[i].model]) {
            return i;
        }
    }
    return -1;
}

const BehaviorScript *puppets_get_behavior(const struct Object *obj) {
    for (s32 i = 0; i < sPuppetCount; i++) {
        if (sPuppets[i].obj == obj && is_alive(&sPuppets[i])) {
            return sKinds[sPuppets[i].state.look.kind].behavior;
        }
    }
    return obj->behavior;
}

bool puppets_is_puppet(const struct Object *obj) {
    return obj->behavior == gPuppetScript;
}

bool puppets_can_look_like(const struct Object *obj) {
    return !puppets_is_puppet(obj) && find_kind(obj) >= 0;
}

bool puppets_describe(const struct Object *obj, const Vec3f feet, SM64Look *out) {
    const s32 kind = find_kind(obj);
    if (kind < 0) {
        return false;
    }
    memset(out, 0, sizeof(*out));
    out->kind = kind;
    out->scale = obj->header.gfx.scale[1];
    out->height = obj->header.gfx.pos[1] - feet[1];
    out->pitch = obj->header.gfx.angle[0];
    out->anim_id = sKinds[kind].animCount > 0 ? 0 : -1;
    if (sKinds[kind].model == MODEL_MONTY_MOLE) {
        out->anim_id = MOLE_POSE;
    } else if (sKinds[kind].animCount > 1 && obj->oAnimations != NULL) {
        struct Animation **table = segmented_to_virtual(obj->oAnimations);
        for (s32 i = 0; i < sKinds[kind].animCount; i++) {
            if (segmented_to_virtual(table[i]) == obj->header.gfx.unk38.curAnim) {
                out->anim_id = i;
            }
        }
    }
    return true;
}

static void remove_puppet(struct Puppet *puppet) {
    if (is_alive(puppet)) {
        obj_mark_for_deletion(puppet->obj);
    }
    puppet->obj = NULL;
}

static bool is_same_model(const SM64Look *a, const SM64Look *b) {
    return a->kind == b->kind && a->anim_id == b->anim_id;
}

void puppets_animate(struct Object *obj, s32 index) {
    struct Animation **animations = obj->oAnimations;
    geo_obj_init_animation(&obj->header.gfx, &animations[index]);
}

void puppets_load_animation(struct Object *obj, const BehaviorScript *script, s32 index) {
    struct Animation **animations = find_animations(script);
    if (animations != NULL) {
        obj->oAnimations = (void *) animations;
        puppets_animate(obj, index);
    }
}

static void spawn_puppet(struct Puppet *puppet) {
    const SM64Look *look = &puppet->state.look;
    const struct LookKind *kind = get_kind(look->kind);
    if (kind == NULL || gLoadedGraphNodes[kind->model] == NULL) {
        return;
    }
    struct Object *obj = spawn_object_at_origin(gMarioObject, 0, kind->model, gPuppetScript);
    obj->oIntangibleTimer = -1;
    puppet->obj = obj;
    if (look->anim_id >= 0 && look->anim_id < kind->animCount) {
        puppets_load_animation(obj, kind->behavior, look->anim_id);
    }
}

static void place_puppet(struct Puppet *puppet) {
    struct Object *obj = puppet->obj;
    const SM64Look *look = &puppet->state.look;
    Vec3f pos;
    s16 yaw = puppet->state.yaw;

    vec3f_copy(pos, puppet->state.pos);
    if (puppet->state.id == SM64_PUPPET_SELF) {
        vec3f_copy(pos, gMarioObject->header.gfx.pos);
        yaw = gMarioObject->header.gfx.angle[1];
        obj->oRoom = -1;
    }
    pos[1] += look->height;
    const f32 scale = look->scale < MIN_SCALE ? MIN_SCALE : look->scale > MAX_SCALE ? MAX_SCALE : look->scale;
    obj_scale(obj, scale);
    vec3f_copy(&obj->oPosX, pos);
    vec3f_copy(obj->header.gfx.pos, pos);
    vec3s_set(obj->header.gfx.angle, look->pitch, yaw, 0);
}

static bool can_show(void) {
    return gMarioObject != NULL && gCurrentArea != NULL && gCurrentArea->camera != NULL;
}

void puppets_before_step(void) {
    if (!can_show()) {
        return;
    }
    for (s32 i = 0; i < sPuppetCount; i++) {
        if (!is_alive(&sPuppets[i])) { // New, or gone with the previous area
            sPuppets[i].obj = NULL;
            spawn_puppet(&sPuppets[i]);
        }
        if (sPuppets[i].obj != NULL) {
            place_puppet(&sPuppets[i]);
        }
    }
}

/** Mario has moved in this tick, and his disguise goes with him. */
void puppets_follow_mario(void) {
    if (!can_show()) {
        return;
    }
    for (s32 i = 0; i < sPuppetCount; i++) {
        if (sPuppets[i].state.id == SM64_PUPPET_SELF && is_alive(&sPuppets[i])) {
            place_puppet(&sPuppets[i]);
        }
    }
}

bool puppets_hide_mario(void) {
    for (s32 i = 0; i < sPuppetCount; i++) {
        if (sPuppets[i].state.id == SM64_PUPPET_SELF && is_alive(&sPuppets[i])) {
            return true;
        }
    }
    return false;
}

int32_t sm64_bridge_set_puppets(const SM64Puppet *puppets, int32_t count) {
    struct Puppet updated[SM64_MAX_PUPPETS];

    if (count < 0 || count > SM64_MAX_PUPPETS || (puppets == NULL && count > 0)) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    for (s32 i = 0; i < count; i++) {
        if (get_kind(puppets[i].look.kind) == NULL) {
            return SM64_BRIDGE_ERR_INVALID_ARG;
        }
        updated[i] = (struct Puppet) { puppets[i], NULL };
    }
    for (s32 j = 0; j < sPuppetCount; j++) {
        bool kept = false;
        for (s32 i = 0; i < count && !kept; i++) {
            if (updated[i].obj == NULL && updated[i].state.id == sPuppets[j].state.id
                && is_same_model(&updated[i].state.look, &sPuppets[j].state.look)) {
                updated[i].obj = sPuppets[j].obj;
                kept = true;
            }
        }
        if (!kept) {
            remove_puppet(&sPuppets[j]);
        }
    }
    memcpy(sPuppets, updated, count * sizeof(updated[0]));
    sPuppetCount = count;
    return SM64_BRIDGE_OK;
}

/** The ground under an object, which may itself be something to stand on. */
static bool find_ground(const struct Object *obj, f32 *height) {
    const s32 maxOwnFloors = 4;
    const f32 belowFound = 80.0f; // find_floor() also looks up to 78 units above
    struct Surface *floor;
    f32 y = obj->header.gfx.pos[1] + 50.0f;

    for (s32 i = 0; i <= maxOwnFloors; i++) {
        *height = find_floor(obj->header.gfx.pos[0], y, obj->header.gfx.pos[2], &floor);
        if (floor == NULL || floor->object != obj) {
            return floor != NULL;
        }
        y = *height - belowFound;
    }
    return false;
}

/** How far above the feet of whoever copies it an object is drawn. */
static f32 get_height_above_feet(const struct Object *obj) {
    const f32 maxHeight = 200.0f; // whoever is disguised can only be hit near the ground
    f32 ground;
    if (sKinds[find_kind(obj)].floats && find_ground(obj, &ground)) {
        const f32 height = obj->header.gfx.pos[1] - ground;
        return height < 0.0f ? 0.0f : height > maxHeight ? maxHeight : height;
    }
    if (sKinds[find_kind(obj)].model == MODEL_MONTY_MOLE) {
        return MOLE_CENTER * obj->header.gfx.scale[1];
    }
    if (sKinds[find_kind(obj)].model == MODEL_DL_CANNON_LID) {
        return LID_HEIGHT;
    }
    // Even when copied in the middle of a jump, or half inside its hole
    return obj->oGraphYOffset > 0.0f ? obj->oGraphYOffset : 0.0f;
}

int32_t sm64_bridge_find_look(float max_distance, SM64Look *out) {
    if (out == NULL || !(max_distance > 0.0f)) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!can_show()) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    const struct MarioState *m = gMarioState;
    const struct Object *nearest = NULL;
    f32 best = max_distance;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *obj = &gObjectPool[i];
        const s16 visible = obj->header.gfx.node.flags & (GRAPH_RENDER_ACTIVE | GRAPH_RENDER_INVISIBLE);
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || visible != GRAPH_RENDER_ACTIVE
            || obj == m->heldObj || !puppets_can_look_like(obj)) {
            continue;
        }
        const f32 dx = obj->oPosX - m->pos[0], dy = obj->oPosY - m->pos[1], dz = obj->oPosZ - m->pos[2];
        const f32 distance = sqrtf(dx * dx + dy * dy + dz * dz);
        if (distance < best) {
            best = distance;
            nearest = obj;
        }
    }
    if (nearest == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    puppets_describe(nearest, nearest->header.gfx.pos, out);
    out->height = get_height_above_feet(nearest);
    return SM64_BRIDGE_OK;
}
