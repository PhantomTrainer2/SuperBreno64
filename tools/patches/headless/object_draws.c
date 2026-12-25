// Records what the scene graph draws for each object: the display list and the
// matrix of every animated part. Called from game/rendering_graph_node.c.

#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/game_init.h"
#include "game/mario_misc.h"
#include "game/object_list_processor.h"
#include "game/rendering_graph_node.h"

#include "headless_internal.h"

#define MAX_DRAWS 4096
#define MAX_SHADOWS OBJECT_POOL_CAPACITY
#define MAX_MESHES 1024

struct DrawMesh {
    const Gfx *displayList;
    s16 layer;
    s16 previous; // Drawn just before this one, or -1
};

static struct DrawMesh sMeshes[MAX_MESHES];
static s32 sNumMeshes = 0;

static SM64ObjectDraw sDraws[MAX_DRAWS];
static s32 sNumDraws = 0;
static SM64ObjectShadow sShadows[MAX_SHADOWS];
static s32 sNumShadows = 0;

static const struct Object *sLastObject;
static s32 sLastMesh;
static u8 sEnvColor[4];
static bool sBillboard;

void object_draws_begin_frame(void) {
    sNumDraws = 0;
    sNumShadows = 0;
    sLastObject = NULL;
}

void object_draws_reset(void) {
    object_draws_begin_frame();
    sNumMeshes = 0;
}

static const struct Object *current_object(void) {
    const struct Object *obj = (const struct Object *) gCurGraphNodeObject;
    if (obj != NULL && gCurGraphNodeHeldObject != NULL) {
        obj = gCurGraphNodeHeldObject->objNode;
    }
    // The mirror image of Mario is not in the pool
    if (obj < &gObjectPool[0] || obj >= &gObjectPool[OBJECT_POOL_CAPACITY]) {
        return NULL;
    }
    return obj;
}

static s32 find_or_add_mesh(const Gfx *displayList, s16 layer, s32 previous) {
    for (s32 i = 0; i < sNumMeshes; i++) {
        if (sMeshes[i].displayList == displayList && sMeshes[i].layer == layer) {
            return i;
        }
    }
    if (sNumMeshes == MAX_MESHES) {
        return -1;
    }
    sMeshes[sNumMeshes] = (struct DrawMesh){ displayList, layer, previous };
    return sNumMeshes++;
}

// Lists built during the frame only carry state for the ones that follow
static bool read_dynamic_list(const Gfx *cmd) {
    if ((const u8 *) cmd < (const u8 *) gGfxPool || (const u8 *) cmd >= (const u8 *) (gGfxPool + 1)) {
        return false;
    }
    for (s32 i = 0; i < 8 && (u8) (cmd->words.w0 >> 24) != (u8) G_ENDDL; i++, cmd++) {
        if ((u8) (cmd->words.w0 >> 24) == (u8) G_SETENVCOLOR) {
            for (s32 channel = 0; channel < 4; channel++) {
                sEnvColor[channel] = (u8) (cmd->words.w1 >> (24 - channel * 8));
            }
        }
    }
    return true;
}

// Both matrices are in the camera's space, and the camera's has no scale
static void to_world(f32 out[4][3], Mat4 mtx, Mat4 camera) {
    for (s32 row = 0; row < 4; row++) {
        f32 v[3];
        for (s32 i = 0; i < 3; i++) {
            v[i] = mtx[row][i] - (row == 3 ? camera[3][i] : 0.0f);
        }
        for (s32 i = 0; i < 3; i++) {
            out[row][i] = v[0] * camera[i][0] + v[1] * camera[i][1] + v[2] * camera[i][2];
        }
    }
}

void headless_on_display_list(void *displayList, s16 layer, Mat4 mtx) {
    const struct Object *obj = current_object();
    if (obj == NULL || obj == gMarioObject || gCurGraphNodeCamera == NULL) {
        return;
    }
    if (obj != sLastObject) {
        sLastObject = obj;
        sLastMesh = -1;
        memset(sEnvColor, 255, sizeof(sEnvColor));
    }
    if (read_dynamic_list(displayList) || sNumDraws == MAX_DRAWS) {
        return;
    }
    const s32 mesh = find_or_add_mesh(displayList, layer, sLastMesh);
    if (mesh < 0) {
        return;
    }
    sLastMesh = mesh;

    SM64ObjectDraw *draw = &sDraws[sNumDraws++];
    draw->object_id = obj - gObjectPool;
    draw->mesh_id = mesh;
    const bool billboard = sBillboard || (obj->header.gfx.node.flags & (GRAPH_RENDER_BILLBOARD | GRAPH_RENDER_CYLBOARD));
    draw->flags = (billboard ? SM64_DRAW_BILLBOARD : 0)
                  | (gCurGraphNodeHeldObject != NULL ? SM64_DRAW_HELD : 0);
    memcpy(draw->env_color, sEnvColor, sizeof(sEnvColor));
    to_world(draw->matrix, mtx, *gCurGraphNodeCamera->matrixPtr);
}

void headless_set_billboard(s32 active) {
    sBillboard = active;
}

void headless_on_shadow(Vec3f pos, f32 scale, u8 solidity, s8 type) {
    const struct Object *obj = current_object();
    if (obj == NULL || obj == gMarioObject || sNumShadows == MAX_SHADOWS) {
        return;
    }
    SM64ObjectShadow *shadow = &sShadows[sNumShadows++];
    shadow->object_id = obj - gObjectPool;
    vec3f_copy(shadow->pos, pos);
    shadow->size = scale;
    shadow->opacity = solidity;
    shadow->is_square = type >= 10; // SHADOW_SQUARE_PERMANENT and the rectangles
}

// API

int32_t object_draws_get(SM64ObjectDraw *out, int32_t max) {
    if (out != NULL) {
        memcpy(out, sDraws, (sNumDraws < max ? sNumDraws : max) * sizeof(*out));
    }
    return sNumDraws;
}

int32_t object_shadows_get(SM64ObjectShadow *out, int32_t max) {
    for (s32 i = 0; out != NULL && i < sNumShadows && i < max; i++) {
        struct FloorGeometry *floor = NULL;
        out[i] = sShadows[i];
        const f32 height = find_floor_height_and_data(out[i].pos[0], out[i].pos[1], out[i].pos[2], &floor);
        if (floor == NULL) {
            out[i].opacity = 0;
            continue;
        }
        out[i].height = out[i].pos[1] - height;
        out[i].pos[1] = height;
        out[i].normal[0] = floor->normalX;
        out[i].normal[1] = floor->normalY;
        out[i].normal[2] = floor->normalZ;
    }
    return sNumShadows;
}

bool object_draws_get_mesh(int32_t mesh_id, SM64LevelMesh *out) {
    // Parts that rely on the state left by the one before are rare and shallow
    const Gfx *lists[8];
    s32 count = 0;
    if (mesh_id < 0 || mesh_id >= sNumMeshes) {
        return false;
    }
    for (s32 i = mesh_id; i >= 0 && count < 8; i = sMeshes[i].previous) {
        lists[count++] = sMeshes[i].displayList;
    }
    level_mesh_get_lists(lists, count, sMeshes[mesh_id].layer, out);
    return true;
}
