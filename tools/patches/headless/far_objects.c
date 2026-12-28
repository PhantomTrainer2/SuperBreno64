// Shows what the game hides, or has not created yet, only because Mario is far away. This is
// drawing alone: nothing here changes what the objects do, and what drawing one changes in it
// is put back afterwards.

#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "behavior_data.h"
#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/game_init.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "game/rendering_graph_node.h"
#include "model_ids.h"
#include "object_constants.h"
#include "object_fields.h"

#include "headless_hooks.h"
#include "headless_internal.h"

#define MAX_SPAWNS 200
#define MAX_PER_OWNER 8

/** Something an object will create when Mario gets close. */
struct Spawn {
    struct Object obj;
    const struct Object *owner; // NULL if free
    const BehaviorScript *ownerBehavior;
    s32 index;
    bool wanted;
    bool exists; // the game would really create it there
};

static struct Spawn sSpawns[MAX_SPAWNS];
static bool sUpdated = false; // in this step

// What drawing an object changes in it
static struct GraphNodeObject_sub sSavedAnim;
static Vec3f sSavedToCamera;
static s32 sSavedAnimState;

// Where the player looks from, when it is not from where the game does
static bool sHasView = false;
static s32 sViewRoom = 0;

static bool is_behavior(const struct Object *obj, const BehaviorScript *script) {
    return obj->behavior == segmented_to_virtual(script);
}

static bool is_other_room(const struct Object *obj) {
    if (!sHasView || sViewRoom == 0 || obj->oRoom == -1) {
        return (obj->activeFlags & ACTIVE_FLAG_IN_DIFFERENT_ROOM) != 0;
    }
    return obj->oRoom != sViewRoom && gDoorAdjacentRooms[sViewRoom][0] != obj->oRoom
           && gDoorAdjacentRooms[sViewRoom][1] != obj->oRoom;
}

/** These hide until Mario is close, by their own means. */
static bool is_waiting(const struct Object *obj) {
    if (is_behavior(obj, bhvWaterBombCannon)) {
        return obj->oAction != 1;
    }
    if (obj->oAction != 0) {
        return false;
    }
    return is_behavior(obj, bhvChainChomp) || is_behavior(obj, bhvEnemyLakitu) || is_behavior(obj, bhvWhirlpool)
           || (is_behavior(obj, bhvHeaveHo) && find_water_level(obj->oPosX, obj->oPosZ) < obj->oPosY);
}

bool far_objects_is_shown(const struct Object *obj) {
    const s16 flags = obj->header.gfx.node.flags;
    if (rules_hides(obj)) {
        return false;
    }
    if (sHasView && obj->oRoom != -1 && is_other_room(obj)) {
        return false;
    }
    if ((flags & GRAPH_RENDER_ACTIVE) && !(flags & GRAPH_RENDER_INVISIBLE)) {
        return true;
    }
    if (is_other_room(obj) || obj->oHeldState != HELD_FREE) {
        return false;
    }
    return ((flags & (GRAPH_RENDER_ACTIVE | GRAPH_RENDER_FAR_AWAY)) || (obj->activeFlags & ACTIVE_FLAG_IN_DIFFERENT_ROOM))
           && (!(flags & GRAPH_RENDER_INVISIBLE) || (flags & GRAPH_RENDER_FAR_HIDDEN) || is_waiting(obj));
}

static bool is_far(const struct Object *obj) {
    const s16 flags = obj->header.gfx.node.flags;
    return !(flags & GRAPH_RENDER_ACTIVE) || (flags & GRAPH_RENDER_INVISIBLE);
}

s16 far_objects_get_anim_frame(const struct Object *obj) {
    const struct Animation *anim = obj->header.gfx.unk38.curAnim;
    const s32 length = anim != NULL ? anim->unk08 - anim->unk06 : 0;
    if (length <= 0 || !is_far(obj)) {
        return obj->header.gfx.unk38.animFrame;
    }
    // Not all in step with each other
    return anim->unk06 + (gGlobalTimer + (u32) ((uintptr_t) obj / sizeof(struct Object)) * 7) % length;
}

s32 headless_is_drawn(const struct GraphNode *node) {
    if (node->type != GRAPH_NODE_TYPE_OBJECT) {
        return node->flags & GRAPH_RENDER_ACTIVE;
    }
    const struct Object *obj = (const struct Object *) node;
    // The game itself skips the invisible ones, after updating their animation
    return (node->flags & GRAPH_RENDER_ACTIVE) || far_objects_is_shown(obj);
}

s32 headless_get_visibility(const struct GraphNodeObject *node) {
    const struct Object *obj = (const struct Object *) node;
    if (obj != gMarioObject && !far_objects_is_shown(obj)) {
        return HEADLESS_NOT_SHOWN;
    }
    return sHasView ? HEADLESS_SHOWN : HEADLESS_SHOWN_IN_VIEW;
}

s32 headless_begin_far_object(struct Object *obj) {
    if (!is_far(obj) || !far_objects_is_shown(obj)) {
        return FALSE;
    }
    struct GraphNodeObject *gfx = &obj->header.gfx;
    sSavedAnim = gfx->unk38;
    vec3f_copy(sSavedToCamera, gfx->cameraToObject);
    sSavedAnimState = obj->oAnimState;
    gfx->unk38.animFrame = far_objects_get_anim_frame(obj);
    gfx->unk38.animTimer = gAreaUpdateCounter; // so that the frame above is the one drawn
    return TRUE;
}

void headless_end_far_object(struct Object *obj) {
    struct GraphNodeObject *gfx = &obj->header.gfx;
    gfx->unk38 = sSavedAnim;
    vec3f_copy(gfx->cameraToObject, sSavedToCamera);
    gfx->throwMatrix = NULL; // As the game leaves the ones it skips: it only lasts one frame
    obj->oAnimState = sSavedAnimState;
}

// Things that do not exist yet

/** As spawn_object_relative() does, without an object of the game. */
static void place_spawn(struct Spawn *spawn, const struct Object *owner, u32 model, const BehaviorScript *behavior,
                        f32 scale, s16 x, s16 y, s16 z) {
    struct Object *obj = &spawn->obj;
    memset(obj, 0, sizeof(*obj));
    obj->header.gfx.node.type = GRAPH_NODE_TYPE_OBJECT;
    obj->header.gfx.node.prev = obj->header.gfx.node.next = &obj->header.gfx.node;
    obj->header.gfx.unk18 = owner->header.gfx.unk18;
    obj->header.gfx.unk19 = owner->header.gfx.unk19;
    geo_obj_init(&obj->header.gfx, gLoadedGraphNodes[model], gVec3fZero, gVec3sZero);
    obj->behavior = segmented_to_virtual(behavior);
    obj->activeFlags = ACTIVE_FLAG_ACTIVE;
    obj->oRoom = -1;
    obj_copy_pos_and_angle(obj, (struct Object *) owner);
    obj_set_parent_relative_pos(obj, x, y, z);
    obj_build_transform_from_pos_and_angle(obj, O_PARENT_RELATIVE_POS_INDEX, O_FACE_ANGLE_INDEX);
    obj_translate_local(obj, O_POS_INDEX, O_PARENT_RELATIVE_POS_INDEX);
    obj_scale(obj, scale);
}

static f32 get_floor(const struct Object *obj, f32 above) {
    struct Surface *floor;
    const f32 height = find_floor(obj->oPosX, obj->oPosY + above, obj->oPosZ, &floor);
    return floor != NULL ? height : -11000.0f;
}

/** bhv_coin_formation_loop(), spawn_coin_in_formation() and bhv_coin_formation_spawn_loop() */
static bool make_coin(struct Spawn *spawn, const struct Object *owner, s32 i) {
    static const s16 arrow[8][2] = { { 0, -150 },    { 0, -50 },     { 0, 50 },    { 0, 150 },
                                     { -50, 100 },   { -100, 50 },   { 50, 100 },  { 100, 50 } };
    const s32 shape = owner->oBehParams2ndByte;
    s32 pos[3] = { 0, 0, 0 };
    bool onFloor = !(shape & 0x10);

    if (owner->oCoinUnkF4 & (1 << i)) {
        return false; // Already collected
    }
    switch (shape & 7) {
        case 0:
            pos[2] = 160 * (i - 2);
            break;
        case 1:
            onFloor = false;
            pos[1] = 128 * i;
            break;
        case 2:
            pos[0] = sins(i << 13) * 300.0f;
            pos[2] = coss(i << 13) * 300.0f;
            break;
        case 3:
            onFloor = false;
            pos[0] = coss(i << 13) * 200.0f;
            pos[1] = sins(i << 13) * 200.0f + 200.0f;
            break;
        case 4:
            pos[0] = arrow[i][0];
            pos[2] = arrow[i][1];
            break;
    }
    if ((shape & 7) <= 1 && i > 4) {
        return false;
    }
    place_spawn(spawn, owner, MODEL_YELLOW_COIN, bhvYellowCoin, 1.0f, pos[0], pos[1], pos[2]);
    spawn->obj.oInteractType = INTERACT_COIN;
    spawn->obj.header.gfx.node.flags |= GRAPH_RENDER_BILLBOARD;
    if (onFloor) {
        const f32 height = get_floor(&spawn->obj, 300.0f);
        if (height < -10000.0f || spawn->obj.oPosY + 300.0f < height) {
            return false;
        }
        spawn->obj.oPosY = height;
    } else if (absf(spawn->obj.oPosY - get_floor(&spawn->obj, 0.0f)) > 250.0f) {
        spawn->obj.header.gfx.sharedChild = gLoadedGraphNodes[MODEL_YELLOW_COIN_NO_SHADOW];
    }
    return true;
}

/** Which of the ones a spawner made were already beaten, a bit for each. */
static u32 get_beaten(const struct Object *owner) {
    return owner->oBehParams >> 8;
}

/** bhv_goomba_triplet_spawner_update() */
static bool make_goomba(struct Spawn *spawn, const struct Object *owner, s32 i) {
    static const f32 scales[] = { 1.5f, 3.5f, 0.5f, 1.5f };
    const s32 count = ((owner->oBehParams2ndByte & 0xFC) >> 2) + 3;
    const s32 angle = i * (0x10000 / count);

    if (i >= count || (get_beaten(owner) & (1 << i))) {
        return false;
    }
    place_spawn(spawn, owner, MODEL_GOOMBA, bhvGoomba, scales[owner->oBehParams2ndByte & 3], 500.0f * coss(angle), 0,
                500.0f * sins(angle));
    const f32 height = get_floor(&spawn->obj, 200.0f);
    spawn->obj.oPosY = height > -10000.0f ? height : spawn->obj.oPosY;
    puppets_load_animation(&spawn->obj, bhvGoomba, 0);
    return true;
}

/** pokey_act_uninitialized() */
static bool make_pokey_part(struct Spawn *spawn, const struct Object *owner, s32 i) {
    if (i >= 5) {
        return false;
    }
    place_spawn(spawn, owner, i == 0 ? MODEL_POKEY_HEAD : MODEL_POKEY_BODY_PART, bhvPokeyBodyPart, 3.0f, 0, 480 - 120 * i, 0);
    spawn->obj.oGraphYOffset = 3.0f * 22.0f;
    spawn->obj.header.gfx.node.flags |= GRAPH_RENDER_BILLBOARD;
    return true;
}

/** bhv_lll_floating_wood_bridge_loop() */
static bool make_wood_piece(struct Spawn *spawn, const struct Object *owner, s32 i) {
    if (i >= 3) {
        return false;
    }
    place_spawn(spawn, owner, MODEL_LLL_WOOD_BRIDGE, bhvLllWoodPiece, 1.0f, (i - 1) * 300, -100, 0);
    return true;
}

/** fire_bar_spawn_flames(), before the bars start turning */
static bool make_flame(struct Spawn *spawn, const struct Object *owner, s32 i) {
    const s32 each = owner->oBehParams2ndByte == 0 ? 4 : 3;
    if (i >= each * 2) {
        return false;
    }
    place_spawn(spawn, owner, MODEL_RED_FLAME, bhvLllRotatingHexFlame, 6.0f, 0, 0, 0);
    spawn->obj.oPosY = owner->oPosY + 100.0f;
    spawn->obj.oPosZ = owner->oPosZ + (i < each ? 1.0f : -1.0f) * (200.0f + 150.0f * (i % each));
    spawn->obj.header.gfx.node.flags |= GRAPH_RENDER_BILLBOARD;
    return true;
}

/** water_bomb_cannon_act_0(): the barrel points up until the cannon first aims */
static bool make_barrel(struct Spawn *spawn, const struct Object *owner, s32 i) {
    if (i >= 1) {
        return false;
    }
    place_spawn(spawn, owner, MODEL_CANNON_BARREL, bhvCannonBarrelBubbles, 1.0f, 0, 0, 0);
    spawn->obj.oFaceAnglePitch = 0x1C00;
    return true;
}

/** cloud_act_spawn_parts() and bhv_cloud_part_update(), for the cloud that blows */
static bool make_cloud_part(struct Spawn *spawn, const struct Object *owner, s32 i) {
    static const s8 heights[] = { 11, 8, 12, 8, 9, 9 };
    const s32 face = 5;
    if (i > face || owner->oBehParams2ndByte != CLOUD_BP_FWOOSH) {
        return false;
    }
    const f32 size = 2.0f; // two thirds of its scale, 3
    const s16 angle = owner->oFaceAngleYaw + 0x10000 / 5 * i;
    place_spawn(spawn, owner, i == face ? MODEL_FWOOSH : MODEL_MIST, bhvCloudPart, size, 0, 0, 0);
    spawn->obj.oPosX = owner->oHomeX + 25.0f * size * sins(angle);
    spawn->obj.oPosY = owner->oHomeY + size * heights[i];
    spawn->obj.oPosZ = owner->oHomeZ + 25.0f * size * coss(angle);
    spawn->obj.oOpacity = 240;
    if (i != face) {
        spawn->obj.header.gfx.node.flags |= GRAPH_RENDER_BILLBOARD;
    }
    return true;
}

static const struct {
    const BehaviorScript *owner;
    bool (*make)(struct Spawn *spawn, const struct Object *owner, s32 i);
    s8 awayActions; // bit N: in action N, they do not exist
    u16 model;
    bool turns; // coins turn and flames flicker
} sSpawners[] = {
    { bhvCoinFormation, make_coin, 1 << 0 | 1 << 2, MODEL_YELLOW_COIN, true },
    { bhvGoombaTripletSpawner, make_goomba, 1 << 0, MODEL_GOOMBA, false },
    { bhvPokey, make_pokey_part, 1 << 0 | 1 << 2, MODEL_POKEY_HEAD, false },
    { bhvLllFloatingWoodBridge, make_wood_piece, 1 << 0 | 1 << 2, MODEL_LLL_WOOD_BRIDGE, false },
    { bhvLllRotatingBlockWithFireBars, make_flame, 1 << 0 | 1 << 1 | 1 << 3, MODEL_RED_FLAME, true },
    { bhvWaterBombCannon, make_barrel, 1 << 0 | 1 << 2, MODEL_CANNON_BARREL, false },
    { bhvCloud, make_cloud_part, 1 << CLOUD_ACT_FWOOSH_HIDDEN, MODEL_FWOOSH, false },
};

static struct Spawn *find_spawn(const struct Object *owner, s32 index) {
    struct Spawn *unused = NULL;
    for (s32 i = 0; i < MAX_SPAWNS; i++) {
        if (sSpawns[i].owner == owner && sSpawns[i].index == index) {
            return &sSpawns[i];
        }
        if (unused == NULL && sSpawns[i].owner == NULL) {
            unused = &sSpawns[i];
        }
    }
    return unused;
}

static void update_owner(const struct Object *owner, s32 kind) {
    for (s32 i = 0; i < MAX_PER_OWNER; i++) {
        struct Spawn *spawn = find_spawn(owner, i);
        if (spawn == NULL) {
            return;
        }
        if (spawn->owner == NULL || spawn->ownerBehavior != owner->behavior) {
            spawn->owner = owner;
            spawn->ownerBehavior = owner->behavior;
            spawn->index = i;
            spawn->exists = sSpawners[kind].make(spawn, owner, i);
            struct Object *obj = &spawn->obj;
            vec3f_set(obj->header.gfx.pos, obj->oPosX, obj->oPosY + obj->oGraphYOffset, obj->oPosZ);
            vec3s_set(obj->header.gfx.angle, obj->oFaceAnglePitch, obj->oFaceAngleYaw, obj->oFaceAngleRoll);
        }
        spawn->wanted = true;
        if (sSpawners[kind].turns) {
            spawn->obj.oAnimState++;
        }
    }
}

static void update_spawns(void) {
    for (s32 i = 0; i < MAX_SPAWNS; i++) {
        sSpawns[i].wanted = false;
    }
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *owner = &gObjectPool[i];
        if (!(owner->activeFlags & ACTIVE_FLAG_ACTIVE) || is_other_room(owner)) {
            continue;
        }
        for (s32 kind = 0; kind < (s32) ARRAY_COUNT(sSpawners); kind++) {
            if (is_behavior(owner, sSpawners[kind].owner) && owner->oAction >= 0 && owner->oAction < 7
                && (sSpawners[kind].awayActions & (1 << owner->oAction))
                && gLoadedGraphNodes[sSpawners[kind].model] != NULL) {
                update_owner(owner, kind);
            }
        }
    }
    for (s32 i = 0; i < MAX_SPAWNS; i++) {
        if (!sSpawns[i].wanted) {
            sSpawns[i].owner = NULL;
            sSpawns[i].exists = false;
        }
    }
    sUpdated = true;
}

void far_objects_begin_frame(void) {
    sUpdated = false;
}

struct Object *headless_next_far_spawn(s32 *index) {
    if (*index == 0) {
        update_spawns();
    }
    while (*index < MAX_SPAWNS) {
        struct Spawn *spawn = &sSpawns[(*index)++];
        if (spawn->exists && !rules_hides(&spawn->obj)) {
            return &spawn->obj;
        }
    }
    return NULL;
}

const struct Object *far_objects_get_spawn(s32 index) {
    if (!sUpdated || index < 0 || index >= MAX_SPAWNS || !sSpawns[index].exists || rules_hides(&sSpawns[index].obj)) {
        return NULL;
    }
    return &sSpawns[index].obj;
}

s32 far_objects_find_spawn(const struct Object *obj) {
    const uintptr_t offset = (uintptr_t) obj - (uintptr_t) sSpawns;
    return (uintptr_t) obj >= (uintptr_t) sSpawns && offset < sizeof(sSpawns) ? (s32) (offset / sizeof(sSpawns[0])) : -1;
}

bool far_objects_has_view(void) {
    return sHasView;
}

s32 far_objects_get_view_room(void) {
    return sHasView ? sViewRoom : 0;
}

int32_t sm64_bridge_set_view(const float pos[3]) {
    struct Surface *floor;
    if (pos == NULL || gCurrentArea == NULL) {
        sHasView = false;
        sViewRoom = 0;
        return SM64_BRIDGE_OK;
    }
    sHasView = true;
    gFindFloorIncludeSurfaceIntangible = TRUE;
    find_floor(pos[0], pos[1], pos[2], &floor);
    if (floor != NULL && floor->room > 0) {
        sViewRoom = floor->room;
    } else if (sViewRoom == 0) {
        sViewRoom = gMarioCurrentRoom;
    }
    return SM64_BRIDGE_OK;
}

s32 far_objects_get_capacity(void) {
    return MAX_SPAWNS;
}
