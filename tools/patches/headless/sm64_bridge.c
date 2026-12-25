// Implementation of the public API in gdextension/include/sm64_bridge.h.
// Replaces pc_main.c in the headless build.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "audio/external.h"
#include "engine/graph_node.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/camera.h"
#include "game/game_init.h"
#include "game/ingame_menu.h"
#include "game/level_update.h"
#include "game/main.h"
#include "game/memory.h"
#include "game/object_list_processor.h"
#include "game/segment2.h"
#include "game/thread6.h"
#include "object_fields.h"

#include "../cliopts.h"
#include "../configfile.h"
#include "../gfx/gfx_pc.h"

#include "headless_internal.h"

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

static enum BridgeState sState = BRIDGE_UNUSED;
static void *sMainPool = NULL;

// Audio

#define AUDIO_RING_FRAMES 16384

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

static void step_game(void) {
    const f32 master = (f32) configMasterVolume / 127.0f;
    set_sequence_player_volume(SEQ_PLAYER_LEVEL, (f32) configMusicVolume / 127.0f * master);
    set_sequence_player_volume(SEQ_PLAYER_SFX, (f32) configSfxVolume / 127.0f * master);
    set_sequence_player_volume(SEQ_PLAYER_ENV, (f32) configEnvVolume / 127.0f * master);

    game_loop_one_iteration();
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
    if (gCurrentArea->camera != NULL) {
        out->yaw = gCurrentArea->camera->yaw;
        out->mode = gCurrentArea->camera->mode;
        out->cutscene = gCurrentArea->camera->cutscene;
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

int32_t sm64_bridge_get_model_mesh(int32_t model_id, SM64LevelMesh *out) {
    if (out == NULL || model_id < 0 || model_id >= 256) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    memset(out, 0, sizeof(*out));
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gCurrentArea == NULL || gLoadedGraphNodes[model_id] == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    out->level_num = gCurrLevelNum;
    out->area_index = gCurrentArea->index;
    out->generation = level_mesh_generation();
    level_mesh_get_model(gLoadedGraphNodes[model_id], out);
    return SM64_BRIDGE_OK;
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

int32_t sm64_bridge_get_objects(SM64ObjectSnapshot *out_buf, int32_t max_count) {
    if (max_count < 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }

    int32_t count = 0;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        const struct Object *obj = &gObjectPool[i];
        if (!(obj->activeFlags & ACTIVE_FLAG_ACTIVE)) {
            continue;
        }
        if (out_buf != NULL && count < max_count) {
            const struct GraphNodeObject *gfx = &obj->header.gfx;
            SM64ObjectSnapshot *out = &out_buf[count];
            memset(out, 0, sizeof(*out));
            out->id = i;
            out->behavior_hash = behavior_hash(obj->behavior);
            memcpy(out->pos, gfx->pos, sizeof(out->pos));
            memcpy(out->rot, gfx->angle, sizeof(out->rot));
            memcpy(out->scale, gfx->scale, sizeof(out->scale));
            out->active_flags = obj->activeFlags;
            out->anim_id = gfx->unk38.curAnim != NULL ? gfx->unk38.animID : -1;
            out->anim_frame = gfx->unk38.animFrame;
            out->model_id = find_model_id(gfx->sharedChild);
            out->action = obj->oAction;
            out->beh_params = obj->oBehParams;
            out->visible = (gfx->node.flags & GRAPH_RENDER_ACTIVE)
                           && !(gfx->node.flags & GRAPH_RENDER_INVISIBLE);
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
        out_buf[i].is_gas = p[0] >= 50;
        out_buf[i].min_x = p[1];
        out_buf[i].min_z = p[2];
        out_buf[i].max_x = p[3];
        out_buf[i].max_z = p[4];
        out_buf[i].height = p[5];
    }
    return count;
}

// Interface

int32_t sm64_bridge_get_ui_state(SM64UiState *out) {
    if (out == NULL) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    out->dialog_id = -1;
    out->menu_mode = -1;
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    out->dialog_id = gDialogID;
    out->menu_mode = gMenuMode;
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

int32_t sm64_bridge_get_dialog_text(char *out, int32_t size) {
    if (out == NULL || size <= 0) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    out[0] = '\0';
    if (!has_state()) {
        return SM64_BRIDGE_ERR_NOT_INITIALIZED;
    }
    if (gDialogID < 0) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }
    void **table = segmented_to_virtual(seg2_dialog_table);
    const struct DialogEntry *dialog = segmented_to_virtual(table[gDialogID]);
    if (dialog == NULL) {
        return SM64_BRIDGE_ERR_NOT_AVAILABLE;
    }

    int32_t length = 0;
    for (const u8 *str = segmented_to_virtual(dialog->str); *str != 0xFF; str++) {
        char buffer[16];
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
