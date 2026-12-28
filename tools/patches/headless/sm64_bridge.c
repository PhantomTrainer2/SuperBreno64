// Implementation of the public API in gdextension/include/sm64_bridge.h.
// Replaces pc_main.c in the headless build.

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "audio/external.h"
#include "engine/graph_node.h"
#include "engine/surface_collision.h"
#include "game/mario.h"
#include "engine/math_util.h"
#include "game/area.h"
#include "game/camera.h"
#include "game/game_init.h"
#include "game/ingame_menu.h"
#include "game/level_update.h"
#include "game/main.h"
#include "game/memory.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "game/save_file.h"
#include "game/segment2.h"
#include "game/thread6.h"
#include "behavior_data.h"
#include "course_table.h"
#include "dialog_ids.h"
#include "level_table.h"
#include "object_fields.h"
#include "surface_terrains.h"
#include "text_strings.h"

#include "../cliopts.h"
#include "../configfile.h"
#include "../gfx/gfx_pc.h"

#include "headless_internal.h"

extern struct SaveBuffer gSaveBuffer; // save_file.c

_Static_assert(SM64_BUTTON_A == A_BUTTON && SM64_BUTTON_B == B_BUTTON && SM64_BUTTON_Z == Z_TRIG
                   && SM64_BUTTON_START == START_BUTTON && SM64_BUTTON_L == L_TRIG
                   && SM64_BUTTON_R == R_TRIG && SM64_BUTTON_D_UP == U_JPAD
                   && SM64_BUTTON_D_DOWN == D_JPAD && SM64_BUTTON_D_LEFT == L_JPAD
                   && SM64_BUTTON_D_RIGHT == R_JPAD && SM64_BUTTON_C_UP == U_CBUTTONS
                   && SM64_BUTTON_C_DOWN == D_CBUTTONS && SM64_BUTTON_C_LEFT == L_CBUTTONS
                   && SM64_BUTTON_C_RIGHT == R_CBUTTONS,
               "button masks must match the game's");

// Globals that pc_main.c and gfx_pc.c define in the regular build

OSMesg D_80339BEC;
OSMesgQueue gSIEventMesgQueue;

s8 gResetTimer;
s8 D_8032C648;
s8 gDebugLevelSelect;
s8 gShowProfiler;
s8 gShowDebugText;

s32 gRumblePakPfs;
struct RumbleData gRumbleDataQueue[3];
struct StructSH8031D9B0 gCurrRumbleSettings;

struct GfxDimensions gfx_current_dimensions;

extern void thread5_game_loop(void *arg);
extern void game_loop_one_iteration(void);
extern void create_next_audio_buffer(s16 *samples, u32 num_samples);
extern s16 gDialogID;
extern s16 gMenuMode;
extern s32 gDialogVariable;
extern s8 gDialogBoxState;
// From ingame_menu.c
enum { DIALOG_STATE_OPENING, DIALOG_STATE_VERTICAL, DIALOG_STATE_HORIZONTAL, DIALOG_STATE_CLOSING };
extern s16 gDialogTextPos;
extern s16 gLastDialogPageStrPos;
extern s8 gDialogLineNum;
extern s8 gLastDialogResponse;
extern s8 gDialogCameraAngleIndex;
extern s8 gDialogCourseActNum;
extern s8 gRedCoinsCollected;
extern s32 gCourseCompleteCoins;

void dispatch_audio_sptask(UNUSED struct SPTask *spTask) {
}

void set_vblank_handler(UNUSED s32 index, UNUSED struct VblankHandler *handler,
                        UNUSED OSMesgQueue *queue, UNUSED OSMesg *msg) {
}

// The scene graph still runs in full, since it updates the FOV and parts of
// Mario's state. Only its output, the display list, is dropped.
void send_display_list(UNUSED struct SPTask *spTask) {
}

// Lifecycle

enum BridgeState { BRIDGE_UNUSED, BRIDGE_RUNNING, BRIDGE_STOPPED, BRIDGE_SHUT_DOWN };

// Where Mario's head points, as the renderer last drew him
static Vec3f sMarioUp = { 0.0f, 1.0f, 0.0f };
static enum BridgeState sState = BRIDGE_UNUSED;
static void *sMainPool = NULL;

// Audio

#define AUDIO_RING_FRAMES 16384
#define SOUND_BANKS 10

static s16 sAudioRing[AUDIO_RING_FRAMES][SM64_BRIDGE_AUDIO_CHANNELS];
static u32 sAudioRead = 0;
static u32 sAudioWrite = 0;
static u32 sAudioPhase = 0;

static void push_audio(const s16 *samples, u32 frames) {
    for (u32 i = 0; i < frames; i++) {
        s16 *dst = sAudioRing[sAudioWrite++ % AUDIO_RING_FRAMES];
        dst[0] = samples[i * 2];
        dst[1] = samples[i * 2 + 1];
    }
    if (sAudioWrite - sAudioRead > AUDIO_RING_FRAMES) {
        sAudioRead = sAudioWrite - AUDIO_RING_FRAMES;
    }
}

static void produce_audio(void) {
    // The console picks 528 or 544 samples based on how full its buffer is. A
    // fixed 544, 528, 528 cycle averages exactly 32000 Hz (two buffers per
    // tick) and does not depend on when the host reads.
    const u32 frames = (sAudioPhase++ % 3 == 0) ? 544 : 528;
    s16 buffer[544 * SM64_BRIDGE_AUDIO_CHANNELS];

    for (s32 i = 0; i < 2; i++) {
        create_next_audio_buffer(buffer, frames);
        push_audio(buffer, frames);
    }
}

static void boot_game(void) {
    sMainPool = calloc(1, DEFAULT_POOL_SIZE);
    if (sMainPool == NULL) {
        headless_abort(SM64_BRIDGE_ERR_FATAL, "could not allocate the main pool");
    }
    main_pool_init(sMainPool, (u8 *) sMainPool + DEFAULT_POOL_SIZE);
    gEffectsMemoryPool = mem_pool_init(0x4000, MEMORY_POOL_LEFT);

    audio_init();
    sound_init();
    thread5_game_loop(NULL);
}

static f32 sPlacement[3];
static bool sPendingPlacement = false;

static void apply_placement(void) {
    if (!sPendingPlacement) {
        return;
    }
    sPendingPlacement = false;
    if (gMarioObject == NULL || gCurrentArea == NULL) {
        return;
    }
    // Out of the level there is no floor, and the game assumes one
    struct Surface *floor;
    find_floor(sPlacement[0], sPlacement[1], sPlacement[2], &floor);
    if (floor == NULL) {
        return;
    }
    vec3f_copy(gMarioState->pos, sPlacement);
    vec3f_copy(gMarioObject->header.gfx.pos, sPlacement);
    vec3f_copy(&gMarioObject->oPosX, sPlacement);
    vec3f_set(gMarioState->vel, 0.0f, 0.0f, 0.0f);
    gMarioState->forwardVel = 0.0f;
    gMarioState->peakHeight = sPlacement[1];
    set_mario_action(gMarioState, ACT_FREEFALL, 0);
}

// Joining another player

#define WARP_TYPE_NOT_WARPING 0 // level_update.c
// Positions come from the network, and collision code turns them into s16
#define MAX_JOIN_COORDINATE 32000.0f

static s16 sPendingWarp[3];
static bool sIsTraveling = false; // to where sPendingWarp said
static SM64Location sJoin;
static f32 sJoinPos[3];
static s32 sJoinTimer = 0; // ticks left to get there; 0 = not joining

// Beside the other player rather than inside them, if there is room. Returns
// false if they are above the void.
static bool find_join_spot(Vec3f out) {
    const f32 distance = 150.0f, maxStep = 80.0f;
    struct Surface *floor;
    const f32 height = find_floor(sJoinPos[0], sJoinPos[1] + 80.0f, sJoinPos[2], &floor);

    if (floor == NULL || floor->type == SURFACE_DEATH_PLANE) {
        return false;
    }
    vec3f_copy(out, sJoinPos);
    for (s32 i = 0; i < 8; i++) {
        const s16 angle = (i + sJoin.side) * 0x2000;
        f32 x = sJoinPos[0] + distance * coss(angle);
        f32 y = height;
        f32 z = sJoinPos[2] + distance * sins(angle);
        struct Surface *spotFloor;
        if (f32_find_wall_collision(&x, &y, &z, 60.0f, 50.0f) != 0) {
            continue;
        }
        const f32 spotHeight = find_floor(x, height + maxStep, z, &spotFloor);
        if (spotFloor != NULL && spotFloor->type != SURFACE_DEATH_PLANE && ABS(spotHeight - height) < maxStep) {
            vec3f_set(out, x, spotHeight, z);
            break;
        }
    }
    return true;
}

static void apply_join(void) {
    if (sJoinTimer == 0) {
        return;
    }
    sJoinTimer--;
    if (sPendingWarp[0] != 0 || sWarpDest.type != WARP_TYPE_NOT_WARPING || gCurrLevelNum != sJoin.level_num
        || gCurrentArea == NULL || gCurrentArea->camera == NULL || gMarioObject == NULL
        || gMarioState->action == ACT_UNINITIALIZED) {
        return;
    }
    sJoinTimer = 0;
    if (gAreaData[sJoin.area_index].unk04 == NULL) {
        return; // This level has no such area
    }
    if (gCurrentArea->index != sJoin.area_index) {
        // The other player got here through an instant warp; see check_instant_warp()
        change_area(sJoin.area_index);
        gMarioState->area = gCurrentArea;
    }
    Vec3f start;
    vec3f_copy(start, gMarioState->pos);
    if (!find_join_spot(sPlacement)) {
        return;
    }
    sPendingPlacement = true;
    apply_placement();
    warp_camera(gMarioState->pos[0] - start[0], gMarioState->pos[1] - start[1], gMarioState->pos[2] - start[2]);
}

s32 headless_get_forced_act(void) {
    return sJoinTimer > 0 && gCurrLevelNum == sJoin.level_num ? sJoin.act : rules_get_act();
}

/** A sign that opens on the way would stop the game for good in some hacks. */
static void close_dialog_to_travel(void) {
    if (sWarpDest.type == WARP_TYPE_NOT_WARPING) {
        sIsTraveling = false;
    }
    if ((sIsTraveling || sPendingWarp[0] != 0) && gMarioObject != NULL && get_dialog_id() >= 0) {
        reset_dialog_render_state();
        disable_time_stop();
    }
}

static void step_game(void) {
    close_dialog_to_travel();
    apply_join();
    apply_placement();
    rules_before_step();
    puppets_before_step();
    const f32 master = (f32) configMasterVolume / 127.0f;
    set_sequence_player_volume(SEQ_PLAYER_LEVEL, (f32) configMusicVolume / 127.0f * master);
    set_sequence_player_volume(SEQ_PLAYER_SFX, (f32) configSfxVolume / 127.0f * master);
    set_sequence_player_volume(SEQ_PLAYER_ENV, (f32) configEnvVolume / 127.0f * master);

    game_loop_one_iteration();
    rules_after_step();
    cappy_update();
    puppets_follow_mario();
    thread6_rumble_loop(NULL);
    produce_audio();
}

int32_t sm64_bridge_get_api_version(void) {
    return SM64_BRIDGE_API_VERSION;
}

int32_t sm64_bridge_init(const SM64BridgeConfig *cfg) {
    static const SM64BridgeConfig defaults = { 0 };

    if (sState != BRIDGE_UNUSED) {
        headless_set_error(SM64_BRIDGE_ERR_ALREADY_USED,
                           "the core can only be initialized once; reload the library");
        return SM64_BRIDGE_ERR_ALREADY_USED;
    }
    if (cfg == NULL) {
        cfg = &defaults;
    }

    const char *saveDir = (cfg->save_dir != NULL && cfg->save_dir[0] != '\0') ? cfg->save_dir
                                                                               : "sm64_core_save";
    if (!headless_fs_init(saveDir)) {
        return headless_error_code();
    }

    const f32 aspect = cfg->aspect_ratio > 0.0f ? cfg->aspect_ratio : 16.0f / 9.0f;
    gfx_current_dimensions.height = SCREEN_HEIGHT;
    gfx_current_dimensions.width = (u32) (SCREEN_HEIGHT * aspect + 0.5f);
    gfx_current_dimensions.aspect_ratio = aspect;

    gHeadlessSkipIntro = cfg->skip_intro != 0;
    gCLIOpts.SkipIntro = gHeadlessSkipIntro;

    if (!headless_run_guarded(boot_game)) {
        sState = BRIDGE_STOPPED;
        return headless_error_code();
    }
    sState = BRIDGE_RUNNING;
    return SM64_BRIDGE_OK;
}

void sm64_bridge_shutdown(void) {
    if (sState == BRIDGE_UNUSED || sState == BRIDGE_SHUT_DOWN) {
        return;
    }
    level_mesh_free();
    free(sMainPool);
    sMainPool = NULL;
    sAudioRead = sAudioWrite;
    sState = BRIDGE_SHUT_DOWN;
}

int32_t sm64_bridge_step_frame(void) {
    if (sState == BRIDGE_STOPPED) {
        return headless_error_code();
    }
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    object_draws_begin_frame();
    far_objects_begin_frame();
    vec3f_set(sMarioUp, 0.0f, 1.0f, 0.0f);
    if (!headless_run_guarded(step_game)) {
        sState = BRIDGE_STOPPED;
        return headless_error_code();
    }
    level_mesh_update();
    return SM64_BRIDGE_OK;
}

const char *sm64_bridge_get_last_error(void) {
    return headless_error_message();
}

int32_t sm64_bridge_set_input(const SM64Input *input) {
    if (input == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    s8 x = input->stick_x > 80 ? 80 : input->stick_x < -80 ? -80 : input->stick_x;
    s8 y = input->stick_y > 80 ? 80 : input->stick_y < -80 ? -80 : input->stick_y;
    headless_set_pad(x, y, input->buttons);
    modern_moves_set_extra(input->extra);
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_play_sound(uint32_t sound) {
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if ((sound & SOUNDARGS_MASK_BANK) >> SOUNDARGS_SHIFT_BANK >= SOUND_BANKS) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    play_sound(sound, gDefaultSoundArgs);
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_audio_available(void) {
    return (int32_t) (sAudioWrite - sAudioRead);
}

int32_t sm64_bridge_read_audio(int16_t *out, int32_t max_frames) {
    if (out == NULL || max_frames < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    int32_t count = 0;
    while (count < max_frames && sAudioRead != sAudioWrite) {
        const s16 *src = sAudioRing[sAudioRead++ % AUDIO_RING_FRAMES];
        out[count * 2] = src[0];
        out[count * 2 + 1] = src[1];
        count++;
    }
    return count;
}

// Snapshots. Once stopped, the last simulated state can still be read.


void headless_on_mario_matrix(Mat4 mtx) {
    vec3f_copy(sMarioUp, mtx[1]);
    vec3f_normalize(sMarioUp);
}

static bool has_state(void) {
    return sState == BRIDGE_RUNNING || sState == BRIDGE_STOPPED;
}

int32_t sm64_bridge_get_mario_state(SM64MarioSnapshot *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }

    const struct MarioState *m = gMarioState;
    // marioObj is only cleared when the level is, so check the area as well
    if (gCurrentArea == NULL || gMarioObject == NULL || m->marioObj != gMarioObject
        || m->action == ACT_UNINITIALIZED) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }

    const struct GraphNodeObject *gfx = &gMarioObject->header.gfx;
    memcpy(out->pos, m->pos, sizeof(out->pos));
    memcpy(out->vel, m->vel, sizeof(out->vel));
    out->forward_vel = m->forwardVel;
    memcpy(out->face_angle, m->faceAngle, sizeof(out->face_angle));
    out->health = m->health;
    out->action = m->action;
    out->prev_action = m->prevAction;
    out->action_arg = m->actionArg;
    out->action_state = m->actionState;
    out->action_timer = m->actionTimer;
    out->flags = m->flags;
    out->anim_id = gfx->unk38.animID;
    out->anim_frame = gfx->unk38.animFrame;
    out->coins = m->numCoins;
    out->stars = m->numStars;
    out->lives = m->numLives;
    out->invinc_timer = m->invincTimer;
    memcpy(out->gfx_pos, gfx->pos, sizeof(out->gfx_pos));
    memcpy(out->gfx_angle, gfx->angle, sizeof(out->gfx_angle));

    out->ability = characters_get_ability();
    memcpy(out->up, sMarioUp, sizeof(out->up));
    out->visible = (gfx->node.flags & GRAPH_RENDER_ACTIVE) != 0 && !captures_hide_mario()
                   && !puppets_hide_mario();

    // Same query the game makes to place Mario's shadow
    struct FloorGeometry *floor = NULL;
    const f32 floor_height = find_floor_height_and_data(gfx->pos[0], gfx->pos[1], gfx->pos[2], &floor);
    if (floor != NULL) {
        out->has_floor = 1;
        out->floor_height = floor_height;
        out->floor_normal[0] = floor->normalX;
        out->floor_normal[1] = floor->normalY;
        out->floor_normal[2] = floor->normalZ;
    }
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_camera_state(SM64CameraSnapshot *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gCurrentArea->unk04 == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }

    // Read the nodes rather than gLakituState: they hold what is actually drawn
    struct GraphNode *root = &gCurrentArea->unk04->node;
    const struct GraphNodePerspective *persp =
        (struct GraphNodePerspective *) headless_find_node(root, GRAPH_NODE_TYPE_PERSPECTIVE);
    const struct GraphNodeCamera *cam =
        (struct GraphNodeCamera *) headless_find_node(root, GRAPH_NODE_TYPE_CAMERA);
    if (persp == NULL || cam == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }

    memcpy(out->pos, cam->pos, sizeof(out->pos));
    memcpy(out->focus, cam->focus, sizeof(out->focus));
    out->fov = persp->fov;
    out->roll = cam->roll + cam->rollScreen;
    // Screens without a camera function, such as the star select one, leave
    // something else in this pointer
    if (cam->fnNode.func != NULL && gCurrentArea->camera != NULL) {
        out->yaw = gCurrentArea->camera->yaw;
        out->mode = gCurrentArea->camera->mode;
        out->cutscene = gCurrentArea->camera->cutscene;
        out->flags = (modern_camera_is_free() ? SM64_CAMERA_FREE : 0)
                     | (out->mode == CAMERA_MODE_C_UP ? SM64_CAMERA_FIRST_PERSON : 0);
    }
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_level_info(SM64LevelInfo *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    out->area_index = -1;
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    out->level_num = gCurrLevelNum;
    out->generation = level_mesh_generation();
    out->global_timer = gGlobalTimer;
    if (gCurrentArea != NULL) {
        out->area_index = gCurrentArea->index;
        level_mesh_get_view(out);
    }
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_level_mesh(SM64LevelMesh *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    out->area_index = -1;
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    out->level_num = gCurrLevelNum;
    out->generation = level_mesh_generation();
    if (gCurrentArea == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    out->area_index = gCurrentArea->index;
    level_mesh_get(out);
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_paintings(SM64PaintingState *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    return has_state() ? level_mesh_get_paintings(out_buf, max_count) : SM64_BRIDGE_ERR_NOT_INITIALIZED;
}

int32_t sm64_bridge_get_object_draws(SM64ObjectDraw *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    return has_state() ? object_draws_get(out_buf, max_count) : SM64_BRIDGE_ERR_NOT_INITIALIZED;
}

int32_t sm64_bridge_get_object_shadows(SM64ObjectShadow *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    return gCurrentArea != NULL ? object_shadows_get(out_buf, max_count) : 0;
}

int32_t sm64_bridge_add_model_meshes(void) {
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    return gCurrentArea != NULL ? object_draws_add_models() : 0;
}

int32_t sm64_bridge_get_draw_mesh(int32_t mesh_id, SM64LevelMesh *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    out->level_num = gCurrLevelNum;
    out->area_index = gCurrentArea != NULL ? gCurrentArea->index : -1;
    out->generation = level_mesh_generation();
    return object_draws_get_mesh(mesh_id, out) ? SM64_BRIDGE_OK : SM64_BRIDGE_ERR_NOT_AVAILABLE;
}

// Objects

struct BehaviorName {
    const BehaviorScript *script;
    const char *name;
    u32 hash;
};

// behavior_data.h does not declare all of them
#define BHV(name) extern const BehaviorScript name[];
#include "behavior_table.inc.c"
#undef BHV

static struct BehaviorName sBehaviors[] = {
#define BHV(name) { name, #name, 0 },
#include "behavior_table.inc.c"
#undef BHV
};

static u32 hash_name(const char *name) {
    u32 hash = 0x811C9DC5;
    for (; *name != '\0'; name++) {
        hash = (hash ^ (u8) *name) * 0x01000193;
    }
    return hash;
}

static void init_behavior_hashes(void) {
    if (sBehaviors[0].hash == 0) {
        for (size_t i = 0; i < ARRAY_COUNT(sBehaviors); i++) {
            sBehaviors[i].hash = hash_name(sBehaviors[i].name);
        }
    }
}

static u32 behavior_hash(const BehaviorScript *script) {
    init_behavior_hashes();
    for (size_t i = 0; i < ARRAY_COUNT(sBehaviors); i++) {
        if (sBehaviors[i].script == script) {
            return sBehaviors[i].hash;
        }
    }
    return 0;
}

const char *sm64_bridge_get_behavior_name(uint32_t hash) {
    init_behavior_hashes();
    for (size_t i = 0; i < ARRAY_COUNT(sBehaviors); i++) {
        if (sBehaviors[i].hash == hash) {
            return sBehaviors[i].name;
        }
    }
    return NULL;
}

static s32 find_model_id(const struct GraphNode *model) {
    if (model != NULL) {
        for (s32 i = 0; i < 256; i++) {
            if (gLoadedGraphNodes[i] == model) {
                return i;
            }
        }
    }
    return -1;
}

// The game keeps the number of the animation only for Mario; for the others it is the place
// of the current one in their table. The tables have no size, and the longest has 27.
static s32 find_anim_id(const struct Object *obj) {
    const struct Animation *current = obj->header.gfx.unk38.curAnim;
    if (current == NULL) {
        return -1;
    }
    if (obj != gMarioObject && obj->oAnimations != NULL) {
        struct Animation **table = segmented_to_virtual(obj->oAnimations);
        for (s32 i = 0; i < 27; i++) {
            if (segmented_to_virtual(table[i]) == current) {
                return i;
            }
        }
    }
    return obj->header.gfx.unk38.animID;
}

static void describe_object(const struct Object *obj, s32 id, SM64ObjectSnapshot *out) {
    const struct GraphNodeObject *gfx = &obj->header.gfx;
    memset(out, 0, sizeof(*out));
    out->id = id;
    out->behavior_hash = behavior_hash(puppets_get_behavior(obj));
    memcpy(out->pos, gfx->pos, sizeof(out->pos));
    memcpy(out->rot, gfx->angle, sizeof(out->rot));
    memcpy(out->scale, gfx->scale, sizeof(out->scale));
    out->active_flags = obj->activeFlags;
    out->anim_id = find_anim_id(obj);
    out->anim_frame = far_objects_get_anim_frame(obj);
    out->model_id = find_model_id(gfx->sharedChild);
    out->action = obj->oAction;
    out->beh_params = obj->oBehParams;
    out->visible = far_objects_is_shown(obj);
}

int32_t sm64_bridge_get_objects(SM64ObjectSnapshot *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }

    int32_t count = 0;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY + far_objects_get_capacity(); i++) {
        const struct Object *obj = i < OBJECT_POOL_CAPACITY ? &gObjectPool[i] : far_objects_get_spawn(i - OBJECT_POOL_CAPACITY);
        if (obj == NULL || !(obj->activeFlags & ACTIVE_FLAG_ACTIVE)) {
            continue;
        }
        if (out_buf != NULL && count < max_count) {
            describe_object(obj, i, &out_buf[count]);
        }
        count++;
    }
    return count;
}

int32_t sm64_bridge_get_water_boxes(SM64WaterBox *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gEnvironmentRegions == NULL) {
        return 0;
    }

    // Same layout and rule as find_water_level() and find_poison_gas_level()
    const s16 *p = gEnvironmentRegions;
    const s32 count = *p++;
    for (s32 i = 0; i < count && out_buf != NULL && i < max_count; i++, p += 6) {
        out_buf[i].id = p[0];
        out_buf[i].kind = p[0] < 50 ? SM64_WATER_NORMAL : p[0] % 10 == 0 ? SM64_WATER_GAS : SM64_WATER_MIST;
        // The box in the volcano is there for the lava that geo_movtex_draw_water_regions() draws
        if (gCurrLevelNum == LEVEL_LLL && out_buf[i].kind == SM64_WATER_NORMAL) {
            out_buf[i].kind = SM64_WATER_LAVA;
        }
        // Same rule as geo_movtex_draw_water_regions()
        out_buf[i].visible = gCurrLevelNum != LEVEL_JRB || out_buf[i].kind != SM64_WATER_MIST
                             || !(save_file_get_star_flags(gCurrSaveFileNum - 1, COURSE_JRB - 1) & 1);
        out_buf[i].min_x = p[1];
        out_buf[i].min_z = p[2];
        out_buf[i].max_x = p[3];
        out_buf[i].max_z = p[4];
        out_buf[i].height = p[5];
    }
    return count;
}

_Static_assert(SM64_FAR_OBJECT_ID == OBJECT_POOL_CAPACITY, "the far objects come after the pool");

// Interface

static bool has_object(const BehaviorScript *behavior) {
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        if ((gObjectPool[i].activeFlags & ACTIVE_FLAG_ACTIVE) && gObjectPool[i].behavior == behavior) {
            return true;
        }
    }
    return false;
}

int32_t sm64_bridge_set_pause_option(int32_t selection, int32_t camera_option) {
    SM64UiState ui;
    const int32_t result = sm64_bridge_get_ui_state(&ui);
    if (result != SM64_BRIDGE_OK) {
        return result;
    }
    if (ui.menu != SM64_MENU_PAUSE_COURSE) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    if (selection < 1 || selection > (ui.option_count > 0 ? ui.option_count : 1) || camera_option < 1 || camera_option > 2) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    gDialogLineNum = selection;
    gDialogCameraAngleIndex = camera_option;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_get_ui_state(SM64UiState *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    out->dialog_id = -1;
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    out->hud_flags = gHudDisplay.flags;
    out->health = gHudDisplay.wedges;
    out->coins = gHudDisplay.coins;
    out->stars = gHudDisplay.stars;
    out->lives = gHudDisplay.lives;
    out->keys = gHudDisplay.keys;
    out->timer = gHudDisplay.timer;
    out->red_coins = gRedCoinsCollected;
    out->course = gCurrCourseNum;
    out->act = gDialogCourseActNum;

    if (gCurrentArea != NULL && gMarioObject == NULL && has_object(bhvActSelector)
        && headless_get_forced_act() == 0) {
        s32 visible, selected;
        headless_get_star_select(&visible, &selected);
        out->menu = SM64_MENU_STAR_SELECT;
        out->selection = selected;
        out->option_count = out->star_count = visible;
        return SM64_BRIDGE_OK;
    }
    // Same cases as render_menus_and_dialogs()
    if (gMenuMode == 0 || gMenuMode == 1) {
        out->selection = gDialogLineNum;
        out->camera_option = gDialogCameraAngleIndex;
        if (gDialogBoxState == DIALOG_STATE_VERTICAL) {
            out->menu = SM64_MENU_PAUSE_COURSE;
            out->option_count = (gMarioStates[0].action & ACT_FLAG_PAUSE_EXIT) ? 3 : 0;
        } else if (gDialogBoxState == DIALOG_STATE_HORIZONTAL) {
            out->menu = SM64_MENU_PAUSE_CASTLE;
        }
    } else if (gMenuMode == 2 || gMenuMode == 3) {
        const bool choosing = gDialogBoxState == DIALOG_STATE_VERTICAL && !headless_skips_save_menu();
        out->menu = choosing ? SM64_MENU_SAVE : SM64_MENU_COURSE_COMPLETE;
        out->selection = gDialogLineNum;
        out->option_count = choosing ? 4 : 0;
        out->course = gLastCompletedCourseNum;
        out->act = gLastCompletedStarNum;
        out->coins = gCourseCompleteCoins;
    } else if (gDialogID >= 0 && gDialogBoxState != DIALOG_STATE_CLOSING) {
        const bool lastPage = gLastDialogPageStrPos == -1;
        out->dialog_id = gDialogID;
        out->dialog_choice = lastPage && gLastDialogResponse == 1 ? gDialogLineNum : 0;
        out->dialog_has_more = !lastPage;
    }
    return SM64_BRIDGE_OK;
}

// See charmap.txt
static const char *decode_dialog_char(u8 c, char *buffer, size_t size) {
    static const struct {
        u8 code;
        const char *text;
    } symbols[] = {
        { 0x3E, "'" },  { 0x3F, "." }, { 0x50, "\u2191" }, { 0x51, "\u2193" }, { 0x52, "\u2190" },
        { 0x53, "\u2192" }, { 0x54, "[A]" }, { 0x55, "[B]" }, { 0x56, "[C]" }, { 0x57, "[Z]" },
        { 0x58, "[R]" }, { 0x6F, "," }, { 0x9E, " " }, { 0x9F, "-" }, { 0xD0, " " }, { 0xD1, "the" },
        { 0xD2, "you" }, { 0xE1, "(" }, { 0xE2, ")(" }, { 0xE3, ")" }, { 0xE4, "+" },
        { 0xE5, "&" }, { 0xE6, ":" }, { 0xF2, "!" }, { 0xF3, "%" }, { 0xF4, "?" }, { 0xF5, "\"" },
        { 0xF6, "\"" }, { 0xF7, "~" }, { 0xF9, "\u25CF" }, { 0xFA, "\u2605" }, { 0xFB, "\u00D7" },
        { 0xFD, "\u2606" }, { 0xFE, "\n" },
    };

    if (c == 0xE0) { // Number that depends on the dialog, such as missing stars
        snprintf(buffer, size, "%d", (int) gDialogVariable);
        return buffer;
    }
    buffer[0] = c < 10 ? '0' + c : c < 36 ? 'A' + (c - 10) : 'a' + (c - 36);
    buffer[1] = '\0';
    if (c < 62) {
        return buffer;
    }
    for (size_t i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
        if (symbols[i].code == c) {
            return symbols[i].text;
        }
    }
    return "";
}

// Decodes up to maxLines lines
static int32_t decode_text(const u8 *str, s32 maxLines, char *out, int32_t size) {
    int32_t length = 0;
    out[0] = '\0';
    for (; *str != DIALOG_CHAR_TERMINATOR; str++) {
        char buffer[16];
        if (*str == DIALOG_CHAR_NEWLINE && --maxLines == 0) {
            break;
        }
        const char *text = decode_dialog_char(*str, buffer, sizeof(buffer));
        const int32_t textLength = strlen(text);
        if (length + textLength >= size) {
            break;
        }
        memcpy(out + length, text, textLength + 1);
        length += textLength;
    }
    return length;
}

static const u8 *table_text(const void *table, s32 index) {
    return segmented_to_virtual(((void **) segmented_to_virtual(table))[index]);
}

int32_t sm64_bridge_get_text(int32_t kind, int32_t index, char *out, int32_t size) {
    static const u8 menuTexts[SM64_MENU_TEXT_COUNT][32] = {
        { TEXT_CONTINUE },       { TEXT_EXIT_COURSE },   { TEXT_CAMERA_ANGLE_R },
        { TEXT_LAKITU_MARIO },   { TEXT_LAKITU_STOP },   { TEXT_SAVE_AND_CONTINUE },
        { TEXT_SAVE_AND_QUIT },  { TEXT_SAVE_EXIT_GAME }, { TEXT_CONTINUE_WITHOUT_SAVING },
        { TEXT_PAUSE },          { TEXT_COURSE },        { TEXT_MY_SCORE },
    };
    const s32 anyLines = 1000;

    if (out == NULL || size <= 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    out[0] = '\0';
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    switch (kind) {
        case SM64_TEXT_DIALOG_PAGE: {
            if (gDialogID < 0) {
                return SM64_BRIDGE_ERR_NOT_AVAILABLE;
            }
            const struct DialogEntry *dialog =
                (const struct DialogEntry *) table_text(seg2_dialog_table, gDialogID);
            if (dialog == NULL) {
                return SM64_BRIDGE_ERR_NOT_AVAILABLE;
            }
            // Peach's letter is shown whole, by code of its own
            const bool letter = gDialogID == 20;
            return decode_text((const u8 *) segmented_to_virtual(dialog->str) + (letter ? 0 : gDialogTextPos),
                               letter ? anyLines : dialog->linesPerBox, out, size);
        }
        case SM64_TEXT_COURSE:
            if (index >= 1 && index <= COURSE_MAX + 1) {
                return decode_text(table_text(seg2_course_name_table, index - 1), anyLines, out, size);
            }
            break;
        case SM64_TEXT_ACT:
            if (index >= 0 && index < COURSE_STAGES_MAX * 6 + 2) {
                return decode_text(table_text(seg2_act_name_table, index), anyLines, out, size);
            }
            break;
        case SM64_TEXT_MENU:
            if (index >= 0 && index < SM64_MENU_TEXT_COUNT) {
                return decode_text(menuTexts[index], anyLines, out, size);
            }
            break;
    }
    return SM64_BRIDGE_ERR_INVALID_ARG;
}

int32_t sm64_bridge_get_course_progress(int32_t course, int32_t *star_flags, int32_t *coin_score) {
    if (course < COURSE_MIN || course > COURSE_STAGES_MAX || star_flags == NULL || coin_score == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    *star_flags = save_file_get_star_flags(gCurrSaveFileNum - 1, course - 1);
    *coin_score = save_file_get_course_coin_score(gCurrSaveFileNum - 1, course - 1);
    return SM64_BRIDGE_OK;
}

// Playing together

// Each player loses and finds their own cap
#define SHARED_SAVE_FLAGS \
    (~(u32) (SAVE_FLAG_CAP_ON_GROUND | SAVE_FLAG_CAP_ON_KLEPTO | SAVE_FLAG_CAP_ON_UKIKI | SAVE_FLAG_CAP_ON_MR_BLIZZARD))

_Static_assert(SM64_PROGRESS_COURSES == COURSE_COUNT && SM64_PROGRESS_SCORES == COURSE_STAGES_COUNT,
               "SM64Progress must match the save file");

int32_t sm64_bridge_get_progress(SM64Progress *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    const struct SaveFile *file = &gSaveBuffer.files[gCurrSaveFileNum - 1][0];
    out->flags = file->flags & SHARED_SAVE_FLAGS;
    memcpy(out->course_stars, file->courseStars, sizeof(out->course_stars));
    memcpy(out->coin_scores, file->courseCoinScores, sizeof(out->coin_scores));
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_merge_progress(const SM64Progress *in) {
    if (in == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    struct SaveFile *file = &gSaveBuffer.files[gCurrSaveFileNum - 1][0];
    const struct SaveFile before = *file;

    file->flags |= in->flags & SHARED_SAVE_FLAGS;
    // A key is spent when it opens its door
    if (file->flags & SAVE_FLAG_UNLOCKED_BASEMENT_DOOR) {
        file->flags &= ~SAVE_FLAG_HAVE_KEY_1;
    }
    if (file->flags & SAVE_FLAG_UNLOCKED_UPSTAIRS_DOOR) {
        file->flags &= ~SAVE_FLAG_HAVE_KEY_2;
    }
    for (s32 i = 0; i < COURSE_COUNT; i++) {
        file->courseStars[i] |= in->course_stars[i];
    }
    for (s32 i = 0; i < COURSE_STAGES_COUNT; i++) {
        if (in->coin_scores[i] > file->courseCoinScores[i]) {
            file->courseCoinScores[i] = in->coin_scores[i];
        }
    }
    if (memcmp(&before, file, sizeof(before)) == 0) {
        return 0;
    }
    file->flags |= SAVE_FLAG_FILE_EXISTS;
    gMarioState->numStars =
        save_file_get_total_star_count(gCurrSaveFileNum - 1, COURSE_MIN - 1, COURSE_MAX - 1);
    gSaveFileModified = TRUE;
    save_file_do_save(gCurrSaveFileNum - 1);
    return 1;
}

int32_t sm64_bridge_get_location(SM64Location *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gMarioObject == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    // The game starts without going through a warp; every level has this node
    const s32 defaultNode = 0x0A;
    const bool warped = sWarpDest.levelNum == gCurrLevelNum;
    out->level_num = gCurrLevelNum;
    out->area_index = gCurrentArea->index;
    out->act = gCurrCourseNum >= COURSE_MIN && gCurrCourseNum <= COURSE_STAGES_MAX ? gCurrActNum : 0;
    out->entry_area = warped ? sWarpDest.areaIdx : 1;
    out->entry_node = warped ? sWarpDest.nodeId : defaultNode;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_join(const SM64Location *location, const float pos[3]) {
    if (location == NULL || pos == NULL || location->area_index < 0 || location->area_index >= 8
        || location->act < 0 || location->act > 6 || location->side < 0 || location->side > 7
        || location->entry_area < 1 || location->entry_area >= 8 || !isfinite(pos[0]) || !isfinite(pos[1])
        || !isfinite(pos[2]) || fabsf(pos[0]) > MAX_JOIN_COORDINATE || fabsf(pos[1]) > MAX_JOIN_COORDINATE
        || fabsf(pos[2]) > MAX_JOIN_COORDINATE) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    const int32_t result = sm64_bridge_warp(location->level_num, location->entry_area, location->entry_node);
    if (result == SM64_BRIDGE_OK) {
        const s32 timeout = 30 * 20;
        if (gMenuMode == 0 || gMenuMode == 1) {
            gDialogLineNum = 1; // Closing the pause screen must not pick "exit course"
        }
        sJoin = *location;
        memcpy(sJoinPos, pos, sizeof(sJoinPos));
        sJoinTimer = timeout;
    }
    return result;
}

int32_t sm64_bridge_step_aside(int32_t side) {
    if (side < 0 || side > 7) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gMarioObject == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    sJoin = (SM64Location) { .level_num = gCurrLevelNum, .area_index = gCurrentArea->index, .side = side };
    memcpy(sJoinPos, gMarioState->pos, sizeof(sJoinPos));
    sJoinTimer = 1;
    return SM64_BRIDGE_OK;
}

// Tests

// Landing in a level opens its first text. If that happened while leaving, the text
// would stay open in the next level, with nobody there to close it.
static bool is_arriving(void) {
    switch (gMarioState->action) {
        case ACT_SPAWN_SPIN_AIRBORNE:
        case ACT_SPAWN_SPIN_LANDING:
        case ACT_SPAWN_NO_SPIN_AIRBORNE:
        case ACT_SPAWN_NO_SPIN_LANDING:
            return true;
        default:
            return false;
    }
}

s32 headless_take_warp(s16 warp[3]) {
    if (sPendingWarp[0] == 0 || is_arriving()) {
        return 0;
    }
    memcpy(warp, sPendingWarp, sizeof(sPendingWarp));
    sIsTraveling = true;
    sPendingWarp[0] = 0;
    return warp[0] != 0;
}

int32_t sm64_bridge_place_mario(const float pos[3]) {
    if (pos == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    memcpy(sPlacement, pos, sizeof(sPlacement));
    sPendingPlacement = true;
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_warp(int32_t level_num, int32_t area_index, int32_t node) {
    if (level_num < 1 || level_num >= LEVEL_COUNT) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (sState != BRIDGE_RUNNING) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gMarioObject == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    sPendingWarp[0] = level_num;
    sPendingWarp[1] = area_index;
    sPendingWarp[2] = node;
    return SM64_BRIDGE_OK;
}
