// What happens to what Yoshi swallows. Each enemy is taken straight to the end of its own way
// of dying, so that it leaves the coins the game gives for it and is counted by whoever counts.

#include <string.h>

#include "characters.h"

#include "audio/external.h"
#include "behavior_data.h"
#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "game/spawn_object.h"
#include "model_ids.h"
#include "object_constants.h"
#include "object_fields.h"

#define BOBOMB_GONE 101 // BOBOMB_ACT_DEATH_PLANE_DEATH: another one comes in its place
#define BULLY_SINKING 100
#define BOO_DYING 3
#define CHUCKYA_THROWN 2
#define MR_I_DYING 3
#define WHOMP_DYING 8
#define KNOCKED_AWAY 100
#define SQUISHED 102
#define MAX_MEALS 4
#define DIGEST_TICKS 6

enum Recipe {
    RECIPE_ATTACK,  // dies at once from any attack
    RECIPE_SQUISH,  // counted when attacked, and then flat on the floor for a while
    RECIPE_KOOPA,
    RECIPE_SPINY,
    RECIPE_BOO,
    RECIPE_BOBOMB,
    RECIPE_BULLY,
    RECIPE_CHUCKYA,
    RECIPE_BLIZZARD,
    RECIPE_PIRANHA,
    RECIPE_FIRE_PIRANHA,
    RECIPE_MR_I,
    RECIPE_WHOMP,
};

static const struct {
    const BehaviorScript *behavior;
    enum Recipe recipe;
    s32 coins; // in case it does not go as expected
} sMenu[] = {
    { bhvGoomba, RECIPE_SQUISH, 1 },         { bhvPokeyBodyPart, RECIPE_SQUISH, 1 },
    { bhvKoopa, RECIPE_KOOPA, 5 },           { bhvBobomb, RECIPE_BOBOMB, 1 },
    { bhvSpindrift, RECIPE_ATTACK, 3 },      { bhvScuttlebug, RECIPE_ATTACK, 3 },
    { bhvSwoop, RECIPE_ATTACK, 1 },          { bhvSnufit, RECIPE_ATTACK, 2 },
    { bhvSkeeter, RECIPE_ATTACK, 3 },        { bhvFlyGuy, RECIPE_ATTACK, 2 },
    { bhvMontyMole, RECIPE_ATTACK, 1 },      { bhvEnemyLakitu, RECIPE_ATTACK, 5 },
    { bhvMoneybag, RECIPE_ATTACK, 5 },       { bhvSpiny, RECIPE_SPINY, 1 },
    { bhvBoo, RECIPE_BOO, 1 },               { bhvMerryGoRoundBoo, RECIPE_BOO, 1 },
    { bhvGhostHuntBoo, RECIPE_BOO, 1 },      { bhvSmallBully, RECIPE_BULLY, 1 },
    { bhvSmallChillBully, RECIPE_BULLY, 1 }, { bhvChuckya, RECIPE_CHUCKYA, 5 },
    { bhvMrBlizzard, RECIPE_BLIZZARD, 3 },   { bhvPiranhaPlant, RECIPE_PIRANHA, 5 },
    { bhvFirePiranhaPlant, RECIPE_FIRE_PIRANHA, 1 },
    { bhvMrI, RECIPE_MR_I, 5 },              { bhvSmallWhomp, RECIPE_WHOMP, 5 },
};

/** Stuck to the tongue */
static struct {
    struct Object *obj;
    s32 dish; // in sMenu
    const BehaviorScript *script;
    Vec3f pos;
} sBite;

/** On the way to its end */
static struct Meal {
    struct Object *obj;
    s32 dish;
    s32 timer;
    Vec3f pos; // where it was when it was caught
} sMeals[MAX_MEALS];

static s32 find_dish(const struct Object *obj) {
    for (s32 i = 0; i < (s32) ARRAY_COUNT(sMenu); i++) {
        if (obj->behavior == segmented_to_virtual(sMenu[i].behavior)) {
            return i;
        }
    }
    return -1;
}

static bool is_koopa_the_quick(const struct Object *obj) {
    return obj->oKoopaMovementType >= KOOPA_BP_KOOPA_THE_QUICK_BASE && obj->oKoopaMovementType != KOOPA_BP_TINY;
}

bool tongue_is_food(const struct Object *obj) {
    const s32 dish = find_dish(obj);
    if (dish < 0 || sBite.obj != NULL || (obj->activeFlags & ACTIVE_FLAG_FAR_AWAY) || obj->oHeldState != HELD_FREE
        || (obj->oIntangibleTimer != 0 && sMenu[dish].recipe != RECIPE_WHOMP) // Which is solid, and only that
        || (obj->header.gfx.node.flags & GRAPH_RENDER_INVISIBLE)) {
        return false;
    }
    switch (sMenu[dish].recipe) {
        case RECIPE_SQUISH:
        case RECIPE_BULLY:
        case RECIPE_BOBOMB:
            return obj->oAction < KNOCKED_AWAY;
        case RECIPE_KOOPA:
            return obj->oAction < KNOCKED_AWAY && !is_koopa_the_quick(obj);
        case RECIPE_SPINY:
            return obj->oAction != SPINY_ACT_HELD_BY_LAKITU;
        case RECIPE_BOO:
            return obj->oAction < BOO_DYING;
        case RECIPE_WHOMP:
            return obj->oAction != WHOMP_DYING;
        default:
            return true;
    }
}

void tongue_reset(void) {
    memset(&sBite, 0, sizeof(sBite));
    memset(sMeals, 0, sizeof(sMeals));
}

bool tongue_is_full(void) {
    return sBite.obj != NULL;
}

void tongue_take(struct Object *obj) {
    sBite.obj = obj;
    sBite.dish = find_dish(obj);
    sBite.script = obj->curBhvCommand;
    vec3f_copy(sBite.pos, &obj->oPosX);
    obj->curBhvCommand = captures_get_held_script();
    obj->oIntangibleTimer = -1;
    obj->oForwardVel = obj->oVelY = 0.0f;
    obj->oInteractStatus = 0;
    play_sound(SOUND_ACTION_BONK, gMarioObject->header.gfx.cameraToObject);
}

static void put_at(struct Object *obj, const Vec3f pos) {
    vec3f_copy(&obj->oPosX, (f32 *) pos);
    vec3f_copy(obj->header.gfx.pos, (f32 *) pos);
}

void tongue_carry(const Vec3f tip) {
    struct Object *obj = sBite.obj;
    if (obj == NULL) {
        return;
    }
    if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE)) {
        sBite.obj = NULL;
        return;
    }
    const Vec3f pos = { tip[0], tip[1] - 0.4f * MIN(obj->hitboxHeight, 150.0f), tip[2] };
    put_at(obj, pos);
}

static bool give_back(void) {
    struct Object *obj = sBite.obj;
    sBite.obj = NULL;
    if (obj == NULL || !(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj->curBhvCommand != captures_get_held_script()) {
        return false;
    }
    obj->curBhvCommand = sBite.script;
    obj->oIntangibleTimer = 0;
    obj->oInteractStatus = 0;
    return true;
}

void tongue_drop(void) {
    struct Object *obj = sBite.obj;
    if (give_back()) {
        put_at(obj, sBite.pos); // Some never leave their place
    }
}

static void set_action(struct Object *obj, s32 action, s32 timer) {
    obj->oAction = obj->oPrevAction = action;
    obj->oTimer = timer;
}

static void spit_coins(const struct Object *from, s32 count) {
    for (s32 i = 0; i < count; i++) {
        struct Object *coin = spawn_object_at_origin(gMarioObject, 0, MODEL_YELLOW_COIN, bhvMovingYellowCoin);
        if (coin == NULL) {
            return;
        }
        put_at(coin, &from->oPosX);
        coin->oForwardVel = 6.0f + 3.0f * i;
        coin->oVelY = 30.0f;
        coin->oMoveAngleYaw = gMarioState->faceAngle[1] + (s16) (0x2000 * i - 0x1000 * (count - 1));
    }
}

static void vanish(struct Object *obj, s32 coins) {
    spit_coins(obj, coins);
    obj_mark_for_deletion(obj);
}

/** As soon as it is in the mouth. */
static void start_digesting(struct Object *obj, s32 dish) {
    switch (sMenu[dish].recipe) {
        case RECIPE_ATTACK:
            cappy_attack(obj, gMarioState->faceAngle[1], ATTACK_PUNCH);
            break;
        case RECIPE_SQUISH:
            cappy_attack(obj, gMarioState->faceAngle[1], ATTACK_GROUND_POUND_OR_TWIRL);
            break;
        case RECIPE_KOOPA:
            obj->oKoopaMovementType = KOOPA_BP_UNSHELLED;
            set_action(obj, SQUISHED, 0);
            break;
        case RECIPE_SPINY:
            if (obj->parentObj != obj && obj->parentObj != NULL) {
                obj->parentObj->oEnemyLakituNumSpinies -= 1; // The one that threw it can throw another
            }
            vanish(obj, sMenu[dish].coins);
            break;
        case RECIPE_BOO:
            set_action(obj, BOO_DYING, 0);
            break;
        case RECIPE_BOBOMB:
            if (((obj->oBehParams >> 8) & 1) == 0) {
                spit_coins(obj, 1);
                obj->oBehParams = 0x100; // The next one has none
            }
            set_action(obj, BOBOMB_GONE, 0);
            break;
        case RECIPE_BULLY:
            set_action(obj, BULLY_SINKING, 31);
            break;
        case RECIPE_CHUCKYA:
            set_action(obj, CHUCKYA_THROWN, 0);
            obj->oMoveFlags |= OBJ_MOVE_LANDED;
            break;
        case RECIPE_BLIZZARD:
            set_action(obj, MR_BLIZZARD_ACT_DEATH, 31);
            obj->oMrBlizzardScale = 0.01f;
            break;
        case RECIPE_PIRANHA:
            set_action(obj, PIRANHA_PLANT_ACT_SHRINK_AND_DIE, 1);
            obj->oPiranhaPlantScale = 0.0f;
            break;
        case RECIPE_FIRE_PIRANHA:
            if ((u16) (obj->oBehParams >> 16) == 0) {
                spit_coins(obj, 1); // The small ones only hide
            }
            obj->oHealth = 0;
            obj->oFirePiranhaPlantDeathSpinTimer = 0;
            obj->oFirePiranhaPlantScale = 0.0f;
            set_action(obj, FIRE_PIRANHA_PLANT_ACT_HIDE, 0);
            break;
        case RECIPE_MR_I:
            set_action(obj, MR_I_DYING, 104);
            break;
        case RECIPE_WHOMP:
            spit_coins(obj, sMenu[dish].coins);
            set_action(obj, WHOMP_DYING, 0);
            break;
    }
}

/** These stay in the level, and come out again later. */
static bool is_rooted(const struct Object *obj, s32 dish) {
    switch (sMenu[dish].recipe) {
        case RECIPE_BLIZZARD:
        case RECIPE_PIRANHA:
            return true;
        case RECIPE_FIRE_PIRANHA:
            return (u16) (obj->oBehParams >> 16) == 0;
        default:
            return false;
    }
}

static bool is_dying(const struct Object *obj, s32 dish) {
    switch (sMenu[dish].recipe) {
        case RECIPE_MR_I:
            return obj->oAction == MR_I_DYING;
        case RECIPE_BOO:
            return obj->oAction >= BOO_DYING;
        default:
            return false;
    }
}

void tongue_swallow(struct MarioState *m) {
    struct Object *obj = sBite.obj;
    const s32 dish = sBite.dish;
    struct Meal *meal = NULL;
    if (!give_back()) {
        return;
    }
    const f32 ahead = 60.0f;
    const Vec3f mouth = { m->pos[0] + ahead * sins(m->faceAngle[1]), m->pos[1] + 40.0f, m->pos[2] + ahead * coss(m->faceAngle[1]) };
    put_at(obj, mouth);
    obj->oFaceAnglePitch = obj->oFaceAngleRoll = 0;
    for (s32 i = 0; i < MAX_MEALS && meal == NULL; i++) {
        meal = sMeals[i].obj == NULL ? &sMeals[i] : NULL;
    }
    play_sound(SOUND_ACTION_PAT_BACK, m->marioObj->header.gfx.cameraToObject);
    characters_say(SM64_VOICE_SWALLOW);
    if (meal == NULL) {
        vanish(obj, sMenu[dish].coins);
        return;
    }
    meal->obj = obj;
    meal->dish = dish;
    meal->timer = 0;
    vec3f_copy(meal->pos, sBite.pos);
    obj->header.gfx.node.flags |= GRAPH_RENDER_INVISIBLE;
    start_digesting(obj, dish);
    obj->oIntangibleTimer = -1;
}

static void digest(struct Meal *meal) {
    struct Object *obj = meal->obj;
    const enum Recipe recipe = sMenu[meal->dish].recipe;

    if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || find_dish(obj) != meal->dish) {
        meal->obj = NULL;
        return;
    }
    meal->timer++;
    obj->oIntangibleTimer = -1; // From inside, it hurts nobody, whatever it does next
    if (recipe == RECIPE_SQUISH || recipe == RECIPE_KOOPA) {
        if (obj->oAction >= KNOCKED_AWAY && obj->oTimer < 16) { // Flat already
            set_action(obj, SQUISHED, 30);
            obj->header.gfx.scale[1] = 0.3f * obj->header.gfx.scale[0];
        }
    } else if (recipe == RECIPE_BOO && obj->oAction == BOO_DYING && obj->oTimer < 31) {
        set_action(obj, BOO_DYING, 31);
    }
    if (meal->timer < DIGEST_TICKS) {
        return;
    }
    if (is_rooted(obj, meal->dish)) {
        put_at(obj, meal->pos);
        obj->header.gfx.node.flags &= ~GRAPH_RENDER_INVISIBLE;
        obj->oIntangibleTimer = 0;
    } else if (!is_dying(obj, meal->dish)) {
        vanish(obj, sMenu[meal->dish].coins);
    }
    meal->obj = NULL;
}

void tongue_digest(void) {
    for (s32 i = 0; i < MAX_MEALS; i++) {
        if (sMeals[i].obj != NULL) {
            digest(&sMeals[i]);
        }
    }
}
