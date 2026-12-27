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
    const Gfx *displayList; // Or the node, if it builds the list every frame
    const struct GraphNodeGenerated *generated;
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
static const struct GraphNodeGenerated *sGenerated;

void object_draws_begin_frame(void) {
    sNumDraws = 0;
    sNumShadows = 0;
    sLastObject = NULL;
}

void object_draws_reset(void) {
    object_draws_begin_frame();
    sNumMeshes = 0;
}

/** SM64ObjectSnapshot.id, or -1 */
static s32 get_id(const struct Object *obj) {
    if (obj >= &gObjectPool[0] && obj < &gObjectPool[OBJECT_POOL_CAPACITY]) {
        return obj - gObjectPool;
    }
    // The mirror image of Mario is neither of these
    const s32 spawn = far_objects_find_spawn(obj);
    return spawn >= 0 ? SM64_FAR_OBJECT_ID + spawn : -1;
}

static const struct Object *current_object(void) {
    const struct Object *obj = (const struct Object *) gCurGraphNodeObject;
    if (obj != NULL && gCurGraphNodeHeldObject != NULL) {
        obj = gCurGraphNodeHeldObject->objNode;
    }
    return obj != NULL && get_id(obj) >= 0 ? obj : NULL;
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
    sMeshes[sNumMeshes] = (struct DrawMesh){ displayList, sGenerated, layer, previous };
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
    if (sGenerated != NULL) {
        displayList = (void *) sGenerated;
    } else if (read_dynamic_list(displayList)) {
        return;
    }
    if (sNumDraws == MAX_DRAWS) {
        return;
    }
    const s32 mesh = find_or_add_mesh(displayList, layer, sLastMesh);
    if (mesh < 0) {
        return;
    }
    sLastMesh = mesh;

    SM64ObjectDraw *draw = &sDraws[sNumDraws++];
    draw->object_id = get_id(obj);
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

void headless_set_generated(const struct GraphNodeGenerated *node) {
    sGenerated = node != NULL && level_mesh_is_geometry(node) ? node : NULL;
}

void headless_on_shadow(Vec3f pos, f32 scale, u8 solidity, s8 type) {
    const struct Object *obj = current_object();
    if (obj == NULL || obj == gMarioObject || sNumShadows == MAX_SHADOWS) {
        return;
    }
    SM64ObjectShadow *shadow = &sShadows[sNumShadows++];
    shadow->object_id = get_id(obj);
    vec3f_copy(shadow->pos, pos);
    shadow->size = scale;
    shadow->opacity = solidity;
    shadow->is_square = type >= 10; // SHADOW_SQUARE_PERMANENT and the rectangles
}

static void add_nodes(struct GraphNode *first, s32 *previous) {
    struct GraphNode *node = first;
    do {
        const Gfx *list = NULL;
        switch (node->type) {
            case GRAPH_NODE_TYPE_OBJECT_PARENT:
            case GRAPH_NODE_TYPE_OBJECT:
                continue;
            case GRAPH_NODE_TYPE_TRANSLATION_ROTATION:
                list = ((struct GraphNodeTranslationRotation *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_ANIMATED_PART:
                list = ((struct GraphNodeAnimatedPart *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_TRANSLATION:
                list = ((struct GraphNodeTranslation *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_ROTATION:
                list = ((struct GraphNodeRotation *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_SCALE:
                list = ((struct GraphNodeScale *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_BILLBOARD:
                list = ((struct GraphNodeBillboard *) node)->displayList;
                break;
            case GRAPH_NODE_TYPE_DISPLAY_LIST:
                list = ((struct GraphNodeDisplayList *) node)->displayList;
                break;
        }
        if (list != NULL) {
            const s32 mesh = find_or_add_mesh(list, node->flags >> 8, *previous);
            *previous = mesh >= 0 ? mesh : *previous;
        }
        if (node->children != NULL) {
            add_nodes(node->children, previous);
        }
    } while ((node = node->next) != first);
}

// API

int32_t object_draws_add_models(void) {
    sGenerated = NULL;
    for (s32 i = 0; i < 256; i++) {
        s32 previous = -1;
        if (gLoadedGraphNodes[i] != NULL) {
            add_nodes(gLoadedGraphNodes[i], &previous);
        }
    }
    return sNumMeshes;
}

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
    f32 scroll = 0.0f;
    if (mesh_id < 0 || mesh_id >= sNumMeshes) {
        return false;
    }
    for (s32 i = mesh_id; i >= 0 && count < 8; i = sMeshes[i].previous) {
        // A generated list sets everything it needs, and leaves the state as it was
        if (sMeshes[i].generated != NULL) {
            if (i == mesh_id) {
                lists[count++] = level_mesh_generate(sMeshes[i].generated, &scroll);
                break;
            }
            continue;
        }
        lists[count++] = sMeshes[i].displayList;
    }
    if (lists[0] == NULL) {
        return false;
    }
    level_mesh_get_lists(lists, count, sMeshes[mesh_id].layer, scroll, out);
    return true;
}
