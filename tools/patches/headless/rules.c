// Rules for matches between players: fights, one star at a time, a level nobody leaves
// and spectators. Everything that happens to Mario goes through the game's own functions.

#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "audio/external.h"
#include "behavior_data.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "engine/surface_load.h"
#include "game/area.h"
#include "game/ingame_menu.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "level_table.h"
#include "object_fields.h"
#include "surface_terrains.h"

#include "headless_hooks.h"
#include "headless_internal.h"

extern s16 gMenuMode; // ingame_menu.c
extern s16 gDialogID;
// interaction.c
u32 determine_interaction(struct MarioState *m, struct Object *o);
u32 determine_knockback_action(struct MarioState *m, s32 arg);
u32 take_damage_from_interact_object(struct MarioState *m);
u32 take_damage_and_knock_back(struct MarioState *m, struct Object *o);
u32 interact_cap(struct MarioState *m, u32 interactType, struct Object *o);
void bounce_off_object(struct MarioState *m, struct Object *o, f32 velY);
void bounce_back_from_attack(struct MarioState *m, u32 interaction);

// What determine_interaction() returns; private to interaction.c
#define INT_GROUND_POUND_OR_TWIRL (1 << 0)
#define INT_SLIDE_KICK (1 << 4)
#define INT_FAST_ATTACK_OR_SHELL (1 << 5)
#define INT_HIT_FROM_ABOVE (1 << 6)
#define INT_HIT_FROM_BELOW (1 << 7)

#define MARIO_RADIUS 37.0f
#define MARIO_HEIGHT 160.0f
// Enemies have wider hitboxes than Mario; with his own, a punch would only land inside the rival
#define RIVAL_RADIUS 85.0f
#define TOUCH_REACH 100.0f
#define STOMP_MIN_HEIGHT 70.0f
#define HIT_COOLDOWN 15
// Trees and signs have hitboxes of their own; things without one still have a size
#define CLAMP_RADIUS(radius) ((radius) < 60.0f ? 60.0f : (radius) > 160.0f ? 160.0f : (radius))
#define FULL_HEALTH 0x880
// What a floor behind a painting becomes in a closed level; the game only reads this
// number in the types of floor that push Mario
#define CLOSED_FORCE 0x5C1D
#define LAST_PAINTING_WARP 0xFD
#define CLOSED_MARGIN 50.0f // Mario's own radius for walls
#define CLOSED_DROP 400.0f
#define CLOSED_MAX_RADIUS 1000.0f // wider ones cover a whole level
#define DEATH_TICKS 75 // from the fatal hit until Mario is taken off the level, before the game restarts it

struct Rival {
    SM64Rival state;
    s32 cooldown;
    s32 capCooldown;
};

static SM64Rules sRules = { .star = SM64_STAR_ANY };
static struct Rival sRivals[SM64_MAX_RIVALS];
static s32 sRivalCount = 0;
static SM64Hit sHits[SM64_MAX_RIVALS];
static s32 sHitCount = 0;
static s32 sCapHits[SM64_MAX_RIVALS];
static s32 sCapHitCount = 0;
static s32 sPenaltyTimer = 0; // until hitting an object may cost health again
static s32 sDeathTimer = 0;
static s32 sPendingCap = 0;
static s32 sMisses = 0; // attacks on the wrong target, whose cost nothing gives back
static bool sMoonJump = false;
// Stand-ins for the other players, which the game's functions expect as objects
static struct Object sRivalObject;
static struct Object sAttacker;

// In a closed level, where Mario was before touching what would take him out of it
static Vec3f sOpenPos;
static const struct Area *sOpenArea = NULL;
static s32 sOpenLevel = 0;

// The coins Mario could take before, by their behaviors
static const BehaviorScript *sHiddenCoins[OBJECT_POOL_CAPACITY];

bool rules_hides(const struct Object *obj) {
    return (sRules.flags & SM64_RULE_NO_COINS) && (obj->oInteractType & INTERACT_COIN) != 0;
}

static bool has_mario(void) {
    return gMarioObject != NULL && gCurrentArea != NULL && gCurrentArea->camera != NULL
           && gMarioState->action != ACT_UNINITIALIZED;
}

static bool is_spectating(void) {
    return (sRules.flags & SM64_RULE_SPECTATE) != 0;
}

static s32 get_damage(u32 interaction) {
    if (interaction & INT_GROUND_POUND_OR_TWIRL) {
        return 3;
    }
    return interaction & (INT_SLIDE_KICK | INT_FAST_ATTACK_OR_SHELL) ? 2 : 1;
}

static void check_rival(struct Rival *rival) {
    struct MarioState *m = gMarioState;
    const f32 dx = rival->state.pos[0] - m->pos[0], dz = rival->state.pos[2] - m->pos[2];
    const f32 distance = sqrtf(dx * dx + dz * dz);
    const f32 above = m->pos[1] - rival->state.pos[1];

    if (rival->cooldown > 0) {
        rival->cooldown--;
        return;
    }
    if (above > MARIO_HEIGHT || above < -MARIO_HEIGHT) {
        return;
    }
    s32 damage = 0;
    if ((sRules.flags & SM64_RULE_TOUCH) && distance < TOUCH_REACH) {
        damage = SM64_FATAL_DAMAGE;
    } else if ((sRules.flags & (SM64_RULE_FIGHT | SM64_RULE_HUNT)) && distance < MARIO_RADIUS + RIVAL_RADIUS
               && !(m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE))) {
        vec3f_copy(&sRivalObject.oPosX, rival->state.pos);
        sRivalObject.hitboxHeight = MARIO_HEIGHT;
        const u32 interaction = determine_interaction(m, &sRivalObject);
        if (interaction == 0 || (interaction & INT_HIT_FROM_BELOW)
            || ((interaction & INT_HIT_FROM_ABOVE) && above < STOMP_MIN_HEIGHT)) {
            return;
        }
        damage = sRules.flags & SM64_RULE_HUNT ? SM64_FATAL_DAMAGE : get_damage(interaction);
        bounce_back_from_attack(m, interaction);
        if (interaction & INT_HIT_FROM_ABOVE) {
            bounce_off_object(m, &sRivalObject, 30.0f);
        }
    }
    if (damage > 0 && sHitCount < SM64_MAX_RIVALS) {
        rival->cooldown = HIT_COOLDOWN;
        sHits[sHitCount++] = (SM64Hit) { rival->state.id, damage };
    }
}

/** With SM64_RULE_HUNT, a hit on something that only looks like a player costs health. */
void rules_check_target(const struct Object *obj) {
    const s32 slice = 4, waitTicks = 30; // hurtCounter goes down by 1 for each quarter of a slice

    if (!(sRules.flags & SM64_RULE_HUNT) || sPenaltyTimer > 0 || (obj->oInteractType & INTERACT_COIN)
        || !puppets_can_look_like(obj)) {
        return;
    }
    gMarioState->hurtCounter += slice;
    sMisses++;
    sPenaltyTimer = waitTicks;
    play_sound(SOUND_MARIO_ATTACKED, gMarioObject->header.gfx.cameraToObject);
}

static void check_wrong_target(struct MarioState *m) {
    const f32 reach = 30.0f;

    if (sPenaltyTimer > 0) {
        sPenaltyTimer--;
        return;
    }
    if (sHitCount > 0 || (m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE))) {
        return;
    }
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        struct Object *obj = &gObjectPool[i];
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || (obj->oInteractType & INTERACT_COIN)
            || !puppets_can_look_like(obj)) {
            continue;
        }
        const f32 radius = CLAMP_RADIUS(obj->hitboxRadius);
        const f32 dx = obj->oPosX - m->pos[0], dz = obj->oPosZ - m->pos[2];
        const f32 above = m->pos[1] - obj->oPosY;
        const f32 distance = MARIO_RADIUS + radius + reach;
        if (dx * dx + dz * dz > distance * distance || above > MARIO_HEIGHT || above < -MARIO_HEIGHT) {
            continue;
        }
        const u32 interaction = determine_interaction(m, obj);
        if (interaction == 0 || (interaction & (INT_HIT_FROM_ABOVE | INT_HIT_FROM_BELOW))) {
            continue;
        }
        rules_check_target(obj);
        return;
    }
}

const f32 *rules_get_rival(s32 index, s32 *id) {
    if (!(sRules.flags & SM64_RULE_CAP_BOUNCE) || is_spectating() || index >= sRivalCount) {
        return NULL;
    }
    *id = sRivals[index].state.id;
    return sRivals[index].state.pos;
}

bool rules_cap_hit(s32 id) {
    for (s32 i = 0; i < sRivalCount; i++) {
        if (sRivals[i].state.id == id && sRivals[i].capCooldown == 0 && sCapHitCount < SM64_MAX_RIVALS) {
            sRivals[i].capCooldown = HIT_COOLDOWN;
            sCapHits[sCapHitCount++] = id;
            return true;
        }
    }
    return false;
}

/** Coins stay in their places, where the game counts them, but nobody sees or touches them. */
static void hide_coins(void) {
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        struct Object *obj = &gObjectPool[i];
        const bool hidden = (obj->activeFlags & ACTIVE_FLAG_ACTIVE) && rules_hides(obj);
        if (hidden && obj->oIntangibleTimer != -1) {
            obj->oIntangibleTimer = -1;
            sHiddenCoins[i] = obj->behavior;
        } else if (!hidden && sHiddenCoins[i] != NULL) {
            if ((obj->activeFlags & ACTIVE_FLAG_ACTIVE) && obj->behavior == sHiddenCoins[i]) {
                obj->oIntangibleTimer = 0;
            }
            sHiddenCoins[i] = NULL;
        }
    }
}

/** With SM64_RULE_HUNT, hearts and water heal what enemies did, but not the misses. */
static void limit_healing(struct MarioState *m) {
    const s32 limit = FULL_HEALTH - 0x100 * sMisses;
    if (m->hurtCounter == 0 && m->health > limit) {
        m->health = limit;
        m->healCounter = 0;
    }
}

static bool is_closed(void) {
    return (sRules.flags & SM64_RULE_CLOSED) && sRules.level_num == gCurrLevelNum;
}

/** Whether an object takes Mario to another level. */
static bool leads_out(const struct Object *obj) {
    const s32 id = (obj->oBehParams >> 16) & 0xFF;
    for (const struct ObjectWarpNode *warp = gCurrentArea->warpNodes; warp != NULL; warp = warp->next) {
        if (warp->node.id == id) {
            return (warp->node.destLevel & 0x7F) != gCurrLevelNum;
        }
    }
    return false;
}

/** Doors to other levels stay locked, and paintings are only paintings. */
static void close_level(void) {
    gCurrentArea->paintingWarpNodes = NULL;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        struct Object *obj = &gObjectPool[i];
        if ((obj->activeFlags & ACTIVE_FLAG_ACTIVE) && (obj->oInteractType & (INTERACT_WARP | INTERACT_WARP_DOOR))
            && leads_out(obj)) {
            obj->oInteractType = 0;
        }
    }
    for (s32 i = 0; i < gNumStaticSurfaces; i++) {
        struct Surface *surface = &sSurfacePool[i];
        if (surface->type >= SURFACE_PAINTING_WOBBLE_A6 && surface->type <= LAST_PAINTING_WARP) {
            surface->force = surface->type >= SURFACE_PAINTING_WARP_D3 ? CLOSED_FORCE : 0;
            surface->type = SURFACE_DEFAULT;
        } else if (surface->type == SURFACE_LOOK_UP_WARP) {
            surface->type = SURFACE_DEFAULT;
        }
    }
}

// Those that move bring floors of their own, which are rebuilt in every tick
static bool belongs_to_painting(const struct Surface *floor) {
    return (floor->type == SURFACE_DEFAULT && floor->force == CLOSED_FORCE)
           || (floor->type >= SURFACE_PAINTING_WARP_D3 && floor->type <= LAST_PAINTING_WARP);
}

static bool is_behind_painting(const Vec3f pos) {
    for (s32 i = 0; i < 9; i++) { // here and all around
        struct Surface *floor = NULL;
        const f32 x = pos[0] + CLOSED_MARGIN * (i % 3 - 1), z = pos[2] + CLOSED_MARGIN * (i / 3 - 1);
        const f32 height = find_floor(x, pos[1], z, &floor);
        if (floor != NULL && belongs_to_painting(floor) && pos[1] - height < CLOSED_DROP) {
            return true;
        }
    }
    return false;
}

static bool is_in_closed_hole(const Vec3f pos) {
    const BehaviorScript *hole = segmented_to_virtual(bhvWarp);
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *obj = &gObjectPool[i];
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE) || obj->behavior != hole || obj->oInteractType != 0
            || obj->hitboxRadius > CLOSED_MAX_RADIUS) {
            continue;
        }
        const f32 dx = pos[0] - obj->oPosX, dz = pos[2] - obj->oPosZ, above = pos[1] - obj->oPosY;
        const f32 radius = obj->hitboxRadius + MARIO_RADIUS;
        if (dx * dx + dz * dz < radius * radius && above > -MARIO_HEIGHT && above < CLOSED_DROP) {
            return true;
        }
    }
    return false;
}

static bool is_out(const Vec3f pos) {
    return is_behind_painting(pos) || is_in_closed_hole(pos);
}

/** What leads out of a closed level is like a wall. */
static void keep_inside(struct MarioState *m) {
    struct Surface *floor = NULL;
    Vec3f pos;

    if (sOpenArea != gCurrentArea || sOpenLevel != gCurrLevelNum) {
        sOpenArea = NULL;
    }
    if (!is_out(m->pos)) {
        vec3f_copy(sOpenPos, m->pos);
        sOpenArea = gCurrentArea;
        sOpenLevel = gCurrLevelNum;
        return;
    }
    if (sOpenArea == NULL) {
        return; // He started there
    }
    vec3f_set(pos, m->pos[0], m->pos[1], sOpenPos[2]);
    if (is_out(pos)) {
        vec3f_set(pos, sOpenPos[0], m->pos[1], m->pos[2]);
        if (is_out(pos)) {
            vec3f_set(pos, sOpenPos[0], m->pos[1], sOpenPos[2]);
        }
    }
    const f32 height = find_floor(pos[0], pos[1] > sOpenPos[1] ? pos[1] : sOpenPos[1], pos[2], &floor);
    if (floor == NULL) {
        return;
    }
    if (pos[1] < height) {
        pos[1] = height;
    }
    vec3f_copy(m->pos, pos);
    vec3f_copy(sOpenPos, pos);
    m->floor = floor;
    m->floorHeight = height;
    m->forwardVel = 0.0f;
    m->vel[0] = m->vel[2] = 0.0f;
    vec3f_copy(&m->marioObj->oPosX, pos);
    vec3f_copy(m->marioObj->header.gfx.pos, pos);
}

static bool can_cheat(struct MarioState *m) {
    return gMenuMode == -1 && gDialogID == -1 && m->health >= 0x100 && !(m->action & ACT_FLAG_INTANGIBLE)
           && (m->action & ACT_GROUP_MASK) != ACT_GROUP_CUTSCENE;
}

// As if Mario had touched the cap that comes out of a block
static void put_on_cap(struct MarioState *m) {
    static const BehaviorScript *const caps[] = { NULL, bhvWingCap, bhvMetalCap, bhvVanishCap };
    static struct Object cap;
    cap.behavior = caps[sPendingCap];
    sPendingCap = 0;
    m->flags &= ~(MARIO_VANISH_CAP | MARIO_METAL_CAP | MARIO_WING_CAP);
    m->capTimer = 0;
    interact_cap(m, INTERACT_CAP, &cap);
}

static void update_cheats(struct MarioState *m) {
    if (!can_cheat(m)) {
        return;
    }
    if (sPendingCap != 0) {
        put_on_cap(m);
    }
    if (sMoonJump && (m->action & ACT_FLAG_AIR)) {
        m->peakHeight = m->pos[1]; // No fall damage
        if (m->controller != NULL && (m->controller->buttonDown & A_BUTTON)) {
            m->vel[1] = 25.0f; // The same as sm64ex's own moon jump
        }
    }
}

void rules_before_step(void) {
    if (!has_mario()) {
        return;
    }
    struct MarioState *m = gMarioState;
    update_cheats(m);
    hide_coins();
    if (is_closed()) {
        close_level();
    }
    if (sRules.level_num != 0 && m->numLives < 4) {
        m->numLives = 4;
    }
    if ((sRules.flags & SM64_RULE_SAFE) && m->health >= 0x100) {
        m->health = FULL_HEALTH;
        m->hurtCounter = 0;
        if (m->invincTimer < 2) {
            m->invincTimer = 2; // From 3 on, the game makes Mario blink
        }
    }
    if (sDeathTimer > 0) {
        sDeathTimer--;
    } else if (is_spectating()) {
        m->health = FULL_HEALTH;
        m->hurtCounter = 0;
        if (m->action != ACT_DISAPPEARED) {
            drop_and_set_mario_action(m, ACT_DISAPPEARED, 0);
        }
    }
}

void rules_after_step(void) {
    // The attack flags stay set while the game is paused
    if (!has_mario() || gMenuMode != -1 || is_spectating() || gMarioState->health < 0x100) {
        return;
    }
    if (is_closed()) {
        keep_inside(gMarioState);
    }
    for (s32 i = 0; i < sRivalCount; i++) {
        if (sRivals[i].capCooldown > 0) {
            sRivals[i].capCooldown--;
        }
        check_rival(&sRivals[i]);
    }
    if (sRules.flags & SM64_RULE_HUNT) {
        limit_healing(gMarioState);
        check_wrong_target(gMarioState);
    }
}

s32 rules_get_act(void) {
    return sRules.level_num != 0 && sRules.level_num == gCurrLevelNum ? sRules.act : 0;
}

s32 headless_lock_warp(s16 *level, s16 *area, s16 *node) {
    if (sRules.level_num == 0 || *level == sRules.level_num) {
        return FALSE;
    }
    *level = sRules.level_num;
    *area = SM64_ENTRY_AREA;
    *node = *level == LEVEL_CASTLE ? SM64_ENTRY_NODE_CASTLE
            : *level == LEVEL_CASTLE_GROUNDS ? SM64_ENTRY_NODE_GROUNDS : SM64_ENTRY_NODE;
    gMarioState->health = FULL_HEALTH;
    gMarioState->hurtCounter = 0;
    gMarioState->healCounter = 0;
    return TRUE;
}

s32 headless_skips_save_menu(void) {
    return (sRules.flags & SM64_RULE_SKIP_SAVE) != 0;
}

s32 headless_is_star_hidden(u32 behParams) {
    return sRules.level_num != 0 && sRules.star != SM64_STAR_ANY
           && (s32) ((behParams >> 24) & 0x1F) != sRules.star;
}

int32_t sm64_bridge_set_rules(const SM64Rules *rules) {
    if (rules == NULL || rules->level_num < 0 || rules->act < 0 || rules->act > 6
        || rules->star < SM64_STAR_NONE || rules->star > 6
        || (rules->level_num != 0 && rules->act == 0)) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    sRules = *rules;
    if (!(sRules.flags & SM64_RULE_HUNT)) {
        sMisses = 0;
    }
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_give_cap(int32_t cap) {
    if (cap < SM64_CAP_WING || cap > SM64_CAP_VANISH) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    sPendingCap = cap;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_set_moon_jump(int32_t enabled) {
    sMoonJump = enabled != 0;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_set_rivals(const SM64Rival *rivals, int32_t count) {
    struct Rival updated[SM64_MAX_RIVALS];

    if (count < 0 || count > SM64_MAX_RIVALS || (rivals == NULL && count > 0)) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    for (s32 i = 0; i < count; i++) {
        updated[i] = (struct Rival) { rivals[i], 0, 0 };
        for (s32 j = 0; j < sRivalCount; j++) {
            if (sRivals[j].state.id == rivals[i].id) {
                updated[i].cooldown = sRivals[j].cooldown;
                updated[i].capCooldown = sRivals[j].capCooldown;
            }
        }
    }
    memcpy(sRivals, updated, count * sizeof(updated[0]));
    sRivalCount = count;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_take_hits(SM64Hit *out_buf, int32_t max_count) {
    if (out_buf == NULL || max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    const s32 count = sHitCount < max_count ? sHitCount : max_count;
    memcpy(out_buf, sHits, count * sizeof(sHits[0]));
    sHitCount = 0;
    return count;
}

int32_t sm64_bridge_take_cap_hits(int32_t *out_ids, int32_t max_count) {
    if (out_ids == NULL || max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    const s32 count = sCapHitCount < max_count ? sCapHitCount : max_count;
    memcpy(out_ids, sCapHits, count * sizeof(sCapHits[0]));
    sCapHitCount = 0;
    return count;
}

int32_t sm64_bridge_receive_hit(const float from[3], int32_t damage) {
    if (from == NULL || damage < 1) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    struct MarioState *m = gMarioState;
    if (!has_mario() || m->health < 0x100 || is_spectating() || (sRules.flags & SM64_RULE_SAFE)) {
        return 0;
    }
    memcpy(&sAttacker.oPosX, from, 3 * sizeof(f32));
    sAttacker.oDamageOrCoinValue = damage;
    sAttacker.oInteractionSubtype = 0;
    if (damage < SM64_FATAL_DAMAGE) {
        if ((m->action & (ACT_FLAG_INVULNERABLE | ACT_FLAG_INTANGIBLE)) || m->invincTimer != 0) {
            return 0;
        }
        return take_damage_and_knock_back(m, &sAttacker) != 0;
    }
    // Nothing protects from being caught, not even a cap or a sign being read
    reset_dialog_render_state();
    disable_time_stop();
    m->flags &= ~(MARIO_VANISH_CAP | MARIO_METAL_CAP);
    m->healCounter = 0; // Coins heal for a while after being collected
    m->interactObj = &sAttacker;
    take_damage_from_interact_object(m);
    play_sound(SOUND_MARIO_ATTACKED, m->marioObj->header.gfx.cameraToObject);
    update_mario_sound_and_camera(m);
    drop_and_set_mario_action(m, determine_knockback_action(m, damage), damage);
    sDeathTimer = DEATH_TICKS;
    return 1;
}
