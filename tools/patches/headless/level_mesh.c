// Extracts the current area's static geometry: the collision surfaces exactly
// as the physics uses them, and the triangles of the scene graph's display
// lists. The display list interpretation mirrors gfx_pc.c.

#include <stdlib.h>
#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_load.h"
#include "game/area.h"
#include "game/geo_misc.h"
#include "game/level_update.h"
#include "game/moving_texture.h"
#include "game/object_helpers.h"
#include "game/object_list_processor.h"
#include "game/paintings.h"
#include "game/rendering_graph_node.h"
#include "game/save_file.h"

#include "headless_internal.h"

#define MAX_VERTICES 64
#define MAX_LIGHTS 7
#define MAX_DL_DEPTH 18
#define MAX_MTX_DEPTH 11

// Growable arrays

struct Array {
    void *data;
    s32 count;
    s32 capacity;
};

static void *array_push(struct Array *arr, size_t itemSize) {
    if (arr->count == arr->capacity) {
        const s32 capacity = arr->capacity ? arr->capacity * 2 : 256;
        void *data = realloc(arr->data, capacity * itemSize);
        if (data == NULL) {
            return NULL;
        }
        arr->data = data;
        arr->capacity = capacity;
    }
    void *item = (u8 *) arr->data + arr->count++ * itemSize;
    memset(item, 0, itemSize);
    return item;
}

static void array_free(struct Array *arr) {
    free(arr->data);
    memset(arr, 0, sizeof(*arr));
}

static struct Array sCollision; // SM64CollisionTriangle
static struct Array sVisual;    // SM64VisualTriangle
static struct Array sMaterials; // SM64MeshMaterial
static struct Array sDrawList;  // struct DrawEntry
static struct Array sTextures;  // struct TextureHash
extern s16 gMovtexCounter;
extern s16 gMovtexCounterPrev;

static struct Array sPaintings; // struct Painting *
static struct Array sParts;     // const struct GraphNode *, that the game shows and hides

// Hashing

#define HASH_SEED 0xCBF29CE484222325ULL

static u64 hash_bytes(u64 hash, const void *data, size_t size) {
    const u8 *bytes = data;
    for (size_t i = 0; i < size; i++) {
        hash = (hash ^ bytes[i]) * 0x100000001B3ULL;
    }
    return hash;
}

struct TextureHash {
    const void *addr;
    u32 size;
    u64 hash;
};

// Hashing the contents keeps the id independent of load addresses and builds
static u64 hash_texture(const void *addr, u32 size) {
    struct TextureHash *entries = sTextures.data;
    for (s32 i = 0; i < sTextures.count; i++) {
        if (entries[i].addr == addr && entries[i].size == size) {
            return entries[i].hash;
        }
    }
    const u64 hash = hash_bytes(HASH_SEED, addr, size);
    struct TextureHash *entry = array_push(&sTextures, sizeof(*entry));
    if (entry != NULL) {
        entry->addr = addr;
        entry->size = size;
        entry->hash = hash;
    }
    return hash;
}

// Display list interpreter

struct DrawEntry {
    const Gfx *displayList;
    Mat4 mtx;
    s16 layer;
    s16 room;
    u8 painting; // Index in sPaintings + 1
    f32 scroll;
    const u8 *envMap; // Texture that reflects the surroundings, or NULL
};

struct LoadedVertex {
    f32 pos[3];
    f32 normal[3];
    s16 uv[2];
    u8 color[4];
    bool lit;
};

static struct {
    // RSP
    struct LoadedVertex vertices[MAX_VERTICES];
    Mat4 mtx[MAX_MTX_DEPTH];
    s32 mtxDepth;
    u32 geometryMode;
    u16 texScaleS, texScaleT;
    Light_t lights[MAX_LIGHTS + 1];
    s32 numLights; // directional ones; the ambient light follows them

    // RDP
    const void *imageAddr;
    u32 imageSiz;
    s32 loadSlot;
    struct {
        const void *addr;
        u32 size;
    } loaded[2];
    u8 tileFmt, tileSiz, tileCms, tileCmt;
    u16 uls, ult, lrs, lrt;
    u32 combine[2];
    u8 envColor[4];

    // Current draw entry
    s16 layer;
    s16 room;
    u8 painting;
    f32 scroll;
    bool silent; // Only track the state, without adding triangles
} sState;

#define C0(pos, width) ((u32) (cmd->words.w0 >> (pos)) & ((1U << (width)) - 1))
#define C1(pos, width) ((u32) (cmd->words.w1 >> (pos)) & ((1U << (width)) - 1))

static bool normalize(f32 *v) {
    const f32 mag = sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    if (mag < 1e-6f) {
        return false;
    }
    v[0] /= mag;
    v[1] /= mag;
    v[2] /= mag;
    return true;
}

static void load_vertices(s32 count, s32 dest, const Vtx *src) {
    Mat4 *m = &sState.mtx[sState.mtxDepth];

    for (s32 i = 0; i < count; i++, dest++) {
        if (dest < 0 || dest >= MAX_VERTICES) {
            continue;
        }
        const Vtx_t *v = &src[i].v;
        const Vtx_tn *vn = &src[i].n;
        struct LoadedVertex *d = &sState.vertices[dest];

        d->lit = (sState.geometryMode & G_LIGHTING) != 0;
        for (s32 axis = 0; axis < 3; axis++) {
            d->pos[axis] = v->ob[0] * (*m)[0][axis] + v->ob[1] * (*m)[1][axis]
                           + v->ob[2] * (*m)[2][axis] + (*m)[3][axis];
            d->normal[axis] = vn->n[0] * (*m)[0][axis] + vn->n[1] * (*m)[1][axis]
                              + vn->n[2] * (*m)[2][axis];
        }
        d->uv[0] = v->tc[0] * sState.texScaleS >> 16;
        d->uv[1] = v->tc[1] * sState.texScaleT >> 16;
        if (d->lit) {
            memcpy(d->color, sState.lights[0].col, 3);
        } else {
            memcpy(d->color, v->cn, 3);
        }
        d->color[3] = v->cn[3];
    }
}

// Combiner inputs that select TEXEL0 (the value is 1 in every slot)
static bool combiner_uses_texture_color(void) {
    const u32 w0 = sState.combine[0], w1 = sState.combine[1];
    return ((w0 >> 20) & 15) == G_CCMUX_TEXEL0 || ((w1 >> 28) & 15) == G_CCMUX_TEXEL0
           || ((w0 >> 15) & 31) == G_CCMUX_TEXEL0 || ((w1 >> 15) & 7) == G_CCMUX_TEXEL0;
}

static bool combiner_uses_texture_alpha(void) {
    const u32 w0 = sState.combine[0], w1 = sState.combine[1];
    return ((w0 >> 12) & 7) == G_ACMUX_TEXEL0 || ((w1 >> 12) & 7) == G_ACMUX_TEXEL0
           || ((w0 >> 9) & 7) == G_ACMUX_TEXEL0 || ((w1 >> 9) & 7) == G_ACMUX_TEXEL0;
}

// What the combiner multiplies the texture by, when that is not the vertex color:
// the environment color, set by the display list itself, or nothing
static void apply_combiner_color(u8 color[4]) {
    const u32 w0 = sState.combine[0], w1 = sState.combine[1];
    const u32 rgb[4] = { (w0 >> 20) & 15, (w1 >> 28) & 15, (w0 >> 15) & 31, (w1 >> 15) & 7 };
    const u32 alpha[4] = { (w0 >> 12) & 7, (w1 >> 12) & 7, (w0 >> 9) & 7, (w1 >> 9) & 7 };
    bool shade = false, env = false;
    for (s32 i = 0; i < 4; i++) {
        shade |= rgb[i] == G_CCMUX_SHADE;
        env |= rgb[i] == G_CCMUX_ENVIRONMENT;
    }
    if (!shade) {
        memset(color, 255, 3);
        if (env) {
            memcpy(color, sState.envColor, 3);
        }
    }
    shade = env = false;
    for (s32 i = 0; i < 4; i++) {
        shade |= alpha[i] == G_ACMUX_SHADE;
        env |= alpha[i] == G_ACMUX_ENVIRONMENT;
    }
    if (!shade) {
        color[3] = env ? sState.envColor[3] : 255;
    }
}

static s32 find_or_add_material(bool lit) {
    SM64MeshMaterial mat;
    const bool texColor = combiner_uses_texture_color();
    const bool texAlpha = combiner_uses_texture_alpha();

    memset(&mat, 0, sizeof(mat));
    mat.layer = sState.layer;
    mat.painting = sState.painting;
    mat.scroll = sState.scroll;
    mat.combine[0] = sState.combine[0];
    mat.combine[1] = sState.combine[1];
    memcpy(mat.env_color, sState.envColor, sizeof(mat.env_color));
    if (sState.geometryMode & G_CULL_BACK) {
        mat.flags |= SM64_MATERIAL_CULL_BACK;
    }
    if (sState.geometryMode & G_FOG) {
        mat.flags |= SM64_MATERIAL_FOG;
    }
    if (lit) {
        mat.flags |= SM64_MATERIAL_LIT;
        memcpy(mat.ambient, sState.lights[sState.numLights].col, 3);
        mat.ambient[3] = 255;
        if (sState.geometryMode & G_TEXTURE_GEN) {
            mat.flags |= SM64_MATERIAL_TEXTURE_GEN;
        }
    }
    if ((texColor || texAlpha) && sState.loaded[0].addr != NULL) {
        mat.flags |= SM64_MATERIAL_TEXTURED;
        if (texAlpha) {
            mat.flags |= SM64_MATERIAL_TEXTURE_ALPHA;
        }
        mat.texture_size_bytes = sState.loaded[0].size;
        mat.texture_width = (sState.lrs - sState.uls + 4) / 4;
        mat.texture_height = (sState.lrt - sState.ult + 4) / 4;
        mat.texture_format = sState.tileFmt;
        mat.texture_siz = sState.tileSiz;
        mat.wrap_s = sState.tileCms;
        mat.wrap_t = sState.tileCmt;
        mat.texture_id = hash_texture(sState.loaded[0].addr, sState.loaded[0].size);
    }

    // The address is left out of the id, which must survive ASLR
    mat.id = hash_bytes(HASH_SEED, &mat, sizeof(mat));
    if (mat.flags & SM64_MATERIAL_TEXTURED) {
        mat.texture_data = sState.loaded[0].addr;
    }

    SM64MeshMaterial *materials = sMaterials.data;
    for (s32 i = sMaterials.count - 1; i >= 0; i--) {
        if (materials[i].id == mat.id) {
            return i;
        }
    }
    SM64MeshMaterial *added = array_push(&sMaterials, sizeof(*added));
    if (added == NULL) {
        return -1;
    }
    *added = mat;
    return sMaterials.count - 1;
}

static void add_triangle(u32 i0, u32 i1, u32 i2) {
    if (sState.silent || i0 >= MAX_VERTICES || i1 >= MAX_VERTICES || i2 >= MAX_VERTICES) {
        return;
    }
    const struct LoadedVertex *src[3] = { &sState.vertices[i0], &sState.vertices[i1],
                                          &sState.vertices[i2] };
    f32 a[3], b[3], faceNormal[3];
    for (s32 i = 0; i < 3; i++) {
        a[i] = src[1]->pos[i] - src[0]->pos[i];
        b[i] = src[2]->pos[i] - src[0]->pos[i];
    }
    faceNormal[0] = a[1] * b[2] - a[2] * b[1];
    faceNormal[1] = a[2] * b[0] - a[0] * b[2];
    faceNormal[2] = a[0] * b[1] - a[1] * b[0];
    if (!normalize(faceNormal)) {
        return; // Degenerate, never visible
    }

    const s32 material = find_or_add_material(src[0]->lit);
    if (material < 0) {
        return;
    }
    const SM64MeshMaterial *mat = &((SM64MeshMaterial *) sMaterials.data)[material];
    SM64VisualTriangle *tri = array_push(&sVisual, sizeof(*tri));
    if (tri == NULL) {
        return;
    }
    tri->material = material;
    tri->room = sState.room;

    for (s32 i = 0; i < 3; i++) {
        SM64MeshVertex *v = &tri->v[i];
        memcpy(v->pos, src[i]->pos, sizeof(v->pos));
        memcpy(v->normal, src[i]->normal, sizeof(v->normal));
        if (!src[i]->lit || !normalize(v->normal)) {
            memcpy(v->normal, faceNormal, sizeof(v->normal));
        }
        memcpy(v->color, src[i]->color, sizeof(v->color));
        apply_combiner_color(v->color);
        if ((mat->flags & SM64_MATERIAL_TEXTURED) && !(mat->flags & SM64_MATERIAL_TEXTURE_GEN)) {
            v->uv[0] = (src[i]->uv[0] - sState.uls * 8) / 32.0f / mat->texture_width;
            v->uv[1] = (src[i]->uv[1] - sState.ult * 8) / 32.0f / mat->texture_height;
        }
    }
}

static void apply_matrix(u32 params, const void *addr) {
    Mat4 mtx;
    if (params & G_MTX_PROJECTION) {
        return;
    }
    // Matrices are stored as floats in this port (see gfx_sp_matrix)
    memcpy(mtx, addr, sizeof(mtx));
    if ((params & G_MTX_PUSH) && sState.mtxDepth < MAX_MTX_DEPTH - 1) {
        mtxf_copy(sState.mtx[sState.mtxDepth + 1], sState.mtx[sState.mtxDepth]);
        sState.mtxDepth++;
    }
    if (params & G_MTX_LOAD) {
        mtxf_copy(sState.mtx[sState.mtxDepth], mtx);
    } else {
        mtxf_mul(sState.mtx[sState.mtxDepth], mtx, sState.mtx[sState.mtxDepth]);
    }
}

static void run_display_list(const Gfx *cmd, s32 depth) {
    if (cmd == NULL || depth > MAX_DL_DEPTH) {
        return;
    }
    for (;; cmd++) {
        const void *addr = (const void *) cmd->words.w1;

        switch ((u8) (cmd->words.w0 >> 24)) {
            case (u8) G_ENDDL:
                return;
            case (u8) G_DL:
                if (C0(16, 1) == 0) {
                    run_display_list(addr, depth + 1);
                } else {
                    cmd = (const Gfx *) addr - 1; // Incremented by the loop
                }
                break;
            case (u8) G_MTX:
                apply_matrix(C0(0, 8) ^ G_MTX_PUSH, addr);
                break;
            case (u8) G_POPMTX:
                sState.mtxDepth -= (s32) (cmd->words.w1 / 64);
                if (sState.mtxDepth < 0) {
                    sState.mtxDepth = 0;
                }
                break;
            case (u8) G_GEOMETRYMODE:
                sState.geometryMode = (sState.geometryMode & C0(0, 24)) | (u32) cmd->words.w1;
                break;
            case (u8) G_TEXTURE:
                sState.texScaleS = C1(16, 16);
                sState.texScaleT = C1(0, 16);
                break;
            case (u8) G_MOVEWORD:
                if (C0(16, 8) == G_MW_NUMLIGHT) {
                    const u32 num = (u32) cmd->words.w1 / 24;
                    sState.numLights = num <= MAX_LIGHTS ? num : MAX_LIGHTS;
                }
                break;
            case (u8) G_MOVEMEM:
                if (C0(0, 8) == G_MV_LIGHT) {
                    const s32 index = (s32) (C0(8, 8) * 8) / 24 - 2; // The first two are the LookAt
                    if (index >= 0 && index <= MAX_LIGHTS) {
                        // An ambient light is shorter than a Light_t: only read the color
                        memcpy(sState.lights[index].col, ((const Light_t *) addr)->col, 3);
                    }
                }
                break;
            case (u8) G_VTX:
                load_vertices(C0(12, 8), (s32) C0(1, 7) - (s32) C0(12, 8), addr);
                break;
            case (u8) G_TRI1:
                add_triangle(C0(16, 8) / 2, C0(8, 8) / 2, C0(0, 8) / 2);
                break;
            case (u8) G_TRI2:
                add_triangle(C0(16, 8) / 2, C0(8, 8) / 2, C0(0, 8) / 2);
                add_triangle(C1(16, 8) / 2, C1(8, 8) / 2, C1(0, 8) / 2);
                break;
            case (u8) G_SETTIMG:
                sState.imageAddr = addr;
                sState.imageSiz = C0(19, 2);
                break;
            case (u8) G_LOADBLOCK:
            case (u8) G_LOADTILE:
                if (C1(24, 3) == G_TX_LOADTILE && sState.loadSlot < 2) {
                    const s32 shift = sState.imageSiz == G_IM_SIZ_32b   ? 2
                                      : sState.imageSiz == G_IM_SIZ_16b ? 1
                                                                        : 0;
                    u32 texels = C1(12, 12) + 1;
                    if ((u8) (cmd->words.w0 >> 24) == (u8) G_LOADTILE) {
                        texels = ((C1(12, 12) >> G_TEXTURE_IMAGE_FRAC) + 1)
                                 * ((C1(0, 12) >> G_TEXTURE_IMAGE_FRAC) + 1);
                    }
                    sState.loaded[sState.loadSlot].addr = sState.imageAddr;
                    sState.loaded[sState.loadSlot].size = texels << shift;
                }
                break;
            case (u8) G_SETTILE:
                if (C1(24, 3) == G_TX_RENDERTILE) {
                    sState.tileFmt = C0(21, 3);
                    sState.tileSiz = C0(19, 2);
                    sState.tileCmt = C1(18, 2);
                    sState.tileCms = C1(8, 2);
                } else if (C1(24, 3) == G_TX_LOADTILE) {
                    sState.loadSlot = C0(0, 9) / 256;
                }
                break;
            case (u8) G_SETTILESIZE:
                if (C1(24, 3) == G_TX_RENDERTILE) {
                    sState.uls = C0(12, 12);
                    sState.ult = C0(0, 12);
                    sState.lrs = C1(12, 12);
                    sState.lrt = C1(0, 12);
                }
                break;
            case (u8) G_SETCOMBINE:
                sState.combine[0] = C0(0, 24);
                sState.combine[1] = (u32) cmd->words.w1;
                break;
            case (u8) G_SETENVCOLOR:
                sState.envColor[0] = C1(24, 8);
                sState.envColor[1] = C1(16, 8);
                sState.envColor[2] = C1(8, 8);
                sState.envColor[3] = C1(0, 8);
                break;
            // These span several commands with the extended (2E) microcode
            case (u8) G_TEXRECT:
            case (u8) G_TEXRECTFLIP:
                cmd += 2;
                break;
            case (u8) G_FILLRECT:
                cmd += 1;
                break;
        }
    }
}

// Scene graph

static struct DrawEntry *queue_display_list(const struct GraphNode *node, void *displayList, Mat4 mtx,
                                            s16 room) {
    if (displayList == NULL) {
        return NULL;
    }
    struct DrawEntry *entry = array_push(&sDrawList, sizeof(*entry));
    if (entry != NULL) {
        entry->displayList = displayList;
        entry->layer = (node->flags >> 8) & (GFX_NUM_MASTER_LISTS - 1);
        entry->room = room;
        mtxf_copy(entry->mtx, mtx);
    }
    return entry;
}

// Paintings are drawn by code, but at rest they are a plain display list
static void queue_painting(struct GraphNodeGenerated *node, Mat4 parent, s16 room) {
    extern struct Painting **sPaintingGroups[];
    struct Painting *painting =
        segmented_to_virtual(sPaintingGroups[(node->parameter >> 8) & 0xFF][node->parameter & 0xFF]);
    const f32 scale = painting->size / PAINTING_SIZE;
    const f32 pitch = painting->pitch * M_PI / 180.0f, yaw = painting->yaw * M_PI / 180.0f;
    const f32 sx = sinf(pitch), cx = cosf(pitch), sy = sinf(yaw), cy = cosf(yaw);
    // scale * rotY * rotX * translate, as in painting_model_view_transform()
    Mat4 local = {
        { scale * cy, scale * sy * sx, -scale * sy * cx, 0.0f },
        { 0.0f, scale * cx, scale * sx, 0.0f },
        { scale * sy, -scale * cy * sx, scale * cy * cx, 0.0f },
        { painting->posX, painting->posY, painting->posZ, 1.0f },
    };
    Mat4 mtx;

    mtxf_mul(mtx, local, parent);
    struct DrawEntry *entry =
        queue_display_list(&node->fnNode.node, (void *) painting->normalDisplayList, mtx, room);
    struct Painting **added = array_push(&sPaintings, sizeof(*added));
    if (entry != NULL && added != NULL) {
        *added = painting;
        entry->painting = sPaintings.count;
        if (painting->textureType == PAINTING_ENV_MAP) {
            entry->envMap = segmented_to_virtual(((u8 **) segmented_to_virtual(painting->textureArray))[0]);
        }
    }
}

// The liquid metal and the Dire, Dire Docks portal: their list at rest has no texture, which
// the game only loads for the ripples that never stop. See painting_ripple_env_mapped().
static void set_env_map(const u8 *texture) {
    static const Gfx combine[] = { gsDPSetCombineMode(G_CC_DECALRGB, G_CC_DECALRGB) };
    sState.geometryMode |= G_LIGHTING | G_TEXTURE_GEN;
    sState.combine[0] = (u32) combine[0].words.w0 & 0xFFFFFF;
    sState.combine[1] = (u32) combine[0].words.w1;
    sState.loaded[0].addr = texture;
    sState.loaded[0].size = 32 * 32 * 2;
    sState.tileFmt = G_IM_FMT_RGBA;
    sState.tileSiz = G_IM_SIZ_16b;
    sState.tileCms = sState.tileCmt = G_TX_WRAP;
    sState.uls = sState.ult = 0;
    sState.lrs = sState.lrt = 31 << G_TEXTURE_IMAGE_FRAC;
}

// The light in the lobby that hints at the Tower of the Wing Cap
static bool shows_castle_light(void) {
    return gCurrLevelNum == LEVEL_CASTLE && gHudDisplay.stars >= 10
           && !(save_file_get_flags() & SAVE_FLAG_HAVE_WING_CAP);
}

bool level_mesh_is_geometry(const struct GraphNodeGenerated *node) {
    const GraphNodeFunc func = node->fnNode.func;
    return func == (GraphNodeFunc) geo_movtex_draw_nocolor || func == (GraphNodeFunc) geo_movtex_draw_colored
           || func == (GraphNodeFunc) geo_movtex_draw_colored_no_update
           || func == (GraphNodeFunc) geo_movtex_draw_colored_2_no_update
           || func == (GraphNodeFunc) geo_exec_flying_carpet_create;
}

Gfx *level_mesh_generate(const struct GraphNodeGenerated *node, f32 *scroll) {
    Mat4 identity;
    mtxf_identity(identity);
    // The carpet reads the object it is part of, and notes who is on it
    struct GraphNodeObject *object = gCurGraphNodeObject;
    const s8 carpet = gFlyingCarpetState;
    if (node->fnNode.func == (GraphNodeFunc) geo_exec_flying_carpet_create) {
        if (gMarioObject == NULL) {
            return NULL;
        }
        gCurGraphNodeObject = &gMarioObject->header.gfx;
    } else {
        *scroll = headless_moving_texture_speed(node->parameter, node->fnNode.func) / 1024.0f;
    }
    // Equal counters keep the textures where they are
    const s16 counter = gMovtexCounterPrev;
    gMovtexCounterPrev = gMovtexCounter;
    Gfx *list = node->fnNode.func(GEO_CONTEXT_RENDER, (struct GraphNode *) &node->fnNode.node, identity);
    gMovtexCounterPrev = counter;
    gCurGraphNodeObject = object;
    gFlyingCarpetState = carpet;
    return list;
}

// Waterfalls, lava and quicksand: the game rebuilds their vertices every frame to
// scroll the texture. Water is described by the water boxes instead.
static void queue_moving_texture(struct GraphNodeGenerated *node, Mat4 mtx, s16 room) {
    const GraphNodeFunc func = node->fnNode.func;
    if (func == (GraphNodeFunc) geo_exec_inside_castle_light) {
        Gfx *light = func(GEO_CONTEXT_RENDER, &node->fnNode.node, mtx); // Also sets the layer
        queue_display_list(&node->fnNode.node, light, mtx, room);
        return;
    }
    if (!level_mesh_is_geometry(node)) {
        return;
    }
    f32 scroll = 0.0f;
    Gfx *list = level_mesh_generate(node, &scroll);
    struct DrawEntry *entry = queue_display_list(&node->fnNode.node, list, mtx, room);
    if (entry != NULL) {
        entry->scroll = scroll;
    }
}

// Parts of the scenery that come and go, which hacks use to draw only what is near Mario. All
// of them are exported and tagged, like the rooms.

static bool is_scenery(const struct GraphNode *node) {
    switch (node->type) {
        case GRAPH_NODE_TYPE_TRANSLATION_ROTATION:
        case GRAPH_NODE_TYPE_ANIMATED_PART:
        case GRAPH_NODE_TYPE_TRANSLATION:
        case GRAPH_NODE_TYPE_ROTATION:
        case GRAPH_NODE_TYPE_SCALE:
        case GRAPH_NODE_TYPE_DISPLAY_LIST:
            return true;
    }
    return false;
}

static bool comes_and_goes(const struct GraphNode *node) {
    return !(node->flags & GRAPH_RENDER_ACTIVE);
}

static void find_parts(const struct GraphNode *first) {
    const struct GraphNode *node = first;
    if (node == NULL) {
        return;
    }
    do {
        if (is_scenery(node) && comes_and_goes(node)) {
            const struct GraphNode **part =
                sParts.count < SM64_MAX_PARTS ? array_push(&sParts, sizeof(*part)) : NULL;
            if (part != NULL) {
                *part = node;
            }
        } else if (node->type != GRAPH_NODE_TYPE_OBJECT_PARENT && node->type != GRAPH_NODE_TYPE_OBJECT) {
            find_parts(node->children);
        }
    } while ((node = node->next) != NULL && node != first);
}

static s16 get_part_room(const struct GraphNode *node) {
    const struct GraphNode *const *parts = sParts.data;
    for (s32 i = 0; i < sParts.count; i++) {
        if (parts[i] == node) {
            return SM64_FIRST_PART + i;
        }
    }
    return 0;
}

static void walk_nodes(struct GraphNode *first, Mat4 parent, s16 room);

static void walk_node(struct GraphNode *node, Mat4 parent, s16 room) {
    Mat4 mtx, local;
    Vec3f translation;

    const s16 part = get_part_room(node);
    if (part != 0) {
        room = part;
    } else if (!(node->flags & GRAPH_RENDER_ACTIVE)) {
        return;
    }
    mtxf_copy(mtx, parent);

    switch (node->type) {
        // Not part of the static world
        case GRAPH_NODE_TYPE_ORTHO_PROJECTION:
        case GRAPH_NODE_TYPE_OBJECT_PARENT:
        case GRAPH_NODE_TYPE_OBJECT:
        case GRAPH_NODE_TYPE_BACKGROUND:
        case GRAPH_NODE_TYPE_HELD_OBJ:
        case GRAPH_NODE_TYPE_BILLBOARD:
        case GRAPH_NODE_TYPE_SHADOW:
            return;

        case GRAPH_NODE_TYPE_LEVEL_OF_DETAIL: {
            // Same choice as the PC renderer: always the closest variant
            struct GraphNodeLevelOfDetail *lod = (struct GraphNodeLevelOfDetail *) node;
            if (lod->minDistance > 0 || lod->maxDistance <= 0) {
                return;
            }
            break;
        }
        case GRAPH_NODE_TYPE_SWITCH_CASE: {
            struct GraphNodeSwitchCase *sw = (struct GraphNodeSwitchCase *) node;
            const bool isRoomSwitch = sw->fnNode.func == (GraphNodeFunc) geo_switch_area;
            struct GraphNode *child = node->children;
            s16 index = 0;
            if (child != NULL) {
                do {
                    // Rooms are all exported and tagged, so the host can toggle them
                    if (isRoomSwitch) {
                        walk_node(child, mtx, index + 1);
                    } else if (index == sw->selectedCase) {
                        walk_node(child, mtx, room);
                    }
                    index++;
                } while ((child = child->next) != node->children);
            }
            return;
        }
        case GRAPH_NODE_TYPE_TRANSLATION_ROTATION: {
            struct GraphNodeTranslationRotation *n = (struct GraphNodeTranslationRotation *) node;
            vec3s_to_vec3f(translation, n->translation);
            mtxf_rotate_zxy_and_translate(local, translation, n->rotation);
            mtxf_mul(mtx, local, parent);
            queue_display_list(node, n->displayList, mtx, room);
            break;
        }
        case GRAPH_NODE_TYPE_ANIMATED_PART: {
            struct GraphNodeAnimatedPart *n = (struct GraphNodeAnimatedPart *) node;
            vec3s_to_vec3f(translation, n->translation);
            mtxf_rotate_zxy_and_translate(local, translation, gVec3sZero);
            mtxf_mul(mtx, local, parent);
            queue_display_list(node, n->displayList, mtx, room);
            break;
        }
        case GRAPH_NODE_TYPE_TRANSLATION: {
            struct GraphNodeTranslation *n = (struct GraphNodeTranslation *) node;
            vec3s_to_vec3f(translation, n->translation);
            mtxf_rotate_zxy_and_translate(local, translation, gVec3sZero);
            mtxf_mul(mtx, local, parent);
            queue_display_list(node, n->displayList, mtx, room);
            break;
        }
        case GRAPH_NODE_TYPE_ROTATION: {
            struct GraphNodeRotation *n = (struct GraphNodeRotation *) node;
            mtxf_rotate_zxy_and_translate(local, gVec3fZero, n->rotation);
            mtxf_mul(mtx, local, parent);
            queue_display_list(node, n->displayList, mtx, room);
            break;
        }
        case GRAPH_NODE_TYPE_SCALE: {
            struct GraphNodeScale *n = (struct GraphNodeScale *) node;
            Vec3f scale = { n->scale, n->scale, n->scale };
            mtxf_scale_vec3f(mtx, parent, scale);
            queue_display_list(node, n->displayList, mtx, room);
            break;
        }
        case GRAPH_NODE_TYPE_GENERATED_LIST:
            if (((struct GraphNodeGenerated *) node)->fnNode.func == (GraphNodeFunc) geo_painting_draw) {
                queue_painting((struct GraphNodeGenerated *) node, mtx, room);
            } else {
                queue_moving_texture((struct GraphNodeGenerated *) node, mtx, room);
            }
            break;
        case GRAPH_NODE_TYPE_DISPLAY_LIST:
            queue_display_list(node, ((struct GraphNodeDisplayList *) node)->displayList, mtx, room);
            break;
    }

    if (node->children != NULL) {
        walk_nodes(node->children, mtx, room);
    }
}

static void walk_nodes(struct GraphNode *first, Mat4 parent, s16 room) {
    struct GraphNode *node = first;
    do {
        walk_node(node, parent, room);
    } while ((node = node->next) != first);
}

struct GraphNode *headless_find_node(struct GraphNode *first, s16 type) {
    struct GraphNode *node = first;
    if (node == NULL) {
        return NULL;
    }
    do {
        if (node->type == type) {
            return node;
        }
        struct GraphNode *found = headless_find_node(node->children, type);
        if (found != NULL) {
            return found;
        }
    } while ((node = node->next) != NULL && node != first);
    return NULL;
}

// Building

static void begin_visual_mesh(void) {
    sVisual.count = 0;
    sMaterials.count = 0;
    sDrawList.count = 0;
    memset(&sState, 0, sizeof(sState));
    memset(sState.envColor, 255, sizeof(sState.envColor));

    // Defaults set by my_rsp_init()/my_rdp_init()
    sState.geometryMode = G_SHADE | G_SHADING_SMOOTH | G_CULL_BACK | G_LIGHTING;
    sState.numLights = 1;
    memset(sState.lights[0].col, 255, 3);
    memset(sState.lights[1].col, 127, 3);
    // Without its own combiner a part takes the color of its light, not white
    static const Gfx combine[] = { gsDPSetCombineMode(G_CC_SHADE, G_CC_SHADE) };
    sState.combine[0] = (u32) combine[0].words.w0 & 0xFFFFFF;
    sState.combine[1] = (u32) combine[0].words.w1;
}

static void build_visual_mesh(struct GraphNode *root) {
    Mat4 identity;

    begin_visual_mesh();
    sPaintings.count = 0;
    if (root == NULL) {
        return;
    }
    mtxf_identity(identity);
    walk_node(root, identity, 0);

    // State leaks from one display list into the next, so keep the drawing order
    const struct DrawEntry *entries = sDrawList.data;
    for (s32 layer = 0; layer < GFX_NUM_MASTER_LISTS; layer++) {
        for (s32 i = 0; i < sDrawList.count; i++) {
            if (entries[i].layer == layer) {
                sState.mtxDepth = 0;
                memcpy(sState.mtx[0], entries[i].mtx, sizeof(Mat4));
                sState.layer = layer;
                sState.room = entries[i].room;
                sState.painting = entries[i].painting;
                sState.scroll = entries[i].scroll;
                if (entries[i].envMap != NULL) {
                    const u32 mode = sState.geometryMode;
                    const u32 combine[2] = { sState.combine[0], sState.combine[1] };
                    set_env_map(entries[i].envMap);
                    run_display_list(entries[i].displayList, 0);
                    sState.geometryMode = mode;
                    memcpy(sState.combine, combine, sizeof(combine));
                    continue;
                }
                run_display_list(entries[i].displayList, 0);
            }
        }
    }
}

static void build_collision_mesh(void) {
    sCollision.count = 0;
    if (gCurrentArea->terrainData == NULL) {
        return;
    }
    // Static surfaces come first in the pool; dynamic ones are rebuilt after them
    for (s32 i = 0; i < gNumStaticSurfaces; i++) {
        const struct Surface *surf = &sSurfacePool[i];
        SM64CollisionTriangle *tri = array_push(&sCollision, sizeof(*tri));
        if (tri == NULL) {
            return;
        }
        for (s32 axis = 0; axis < 3; axis++) {
            tri->pos[0][axis] = surf->vertex1[axis];
            tri->pos[1][axis] = surf->vertex2[axis];
            tri->pos[2][axis] = surf->vertex3[axis];
        }
        tri->normal[0] = surf->normal.x;
        tri->normal[1] = surf->normal.y;
        tri->normal[2] = surf->normal.z;
        tri->surface_type = surf->type;
        tri->force = surf->force;
        tri->flags = surf->flags;
        tri->room = surf->room;
    }
}

static const struct GraphNodeSwitchCase *find_room_switch(const struct GraphNode *first) {
    const struct GraphNode *node = first;
    if (node == NULL) {
        return NULL;
    }
    do {
        const struct GraphNodeSwitchCase *sw = (const struct GraphNodeSwitchCase *) node;
        if (node->type == GRAPH_NODE_TYPE_SWITCH_CASE
            && sw->fnNode.func == (GraphNodeFunc) geo_switch_area) {
            return sw;
        }
        sw = find_room_switch(node->children);
        if (sw != NULL) {
            return sw;
        }
    } while ((node = node->next) != NULL && node != first);
    return NULL;
}

void level_mesh_get_view(SM64LevelInfo *out) {
    if (gCurrentArea == NULL || gCurrentArea->unk04 == NULL) {
        return;
    }
    struct GraphNode *root = &gCurrentArea->unk04->node;
    const struct GraphNodeSwitchCase *rooms = find_room_switch(root);
    if (rooms != NULL) {
        const s32 room = far_objects_get_view_room();
        out->visible_room = room > 0 ? room : rooms->selectedCase + 1;
    }
    const struct GraphNode *const *parts = sParts.data;
    for (s32 i = 0; i < sParts.count; i++) {
        if (far_objects_has_view() || (parts[i]->flags & GRAPH_RENDER_ACTIVE)) {
            out->visible_parts |= 1ULL << i;
        }
    }
    const struct GraphNodeBackground *bg =
        (struct GraphNodeBackground *) headless_find_node(root, GRAPH_NODE_TYPE_BACKGROUND);
    if (bg != NULL) {
        out->background_type = bg->fnNode.func != NULL ? SM64_BACKGROUND_SKYBOX : SM64_BACKGROUND_COLOR;
        // The node repeats the 16-bit value in the upper half, ready for a fill command
        out->background = bg->background & 0xFFFF;
    }
}

struct AreaKey {
    const struct Area *area;
    const void *root;
    const void *terrain;
    s32 levelNum;
    s32 light; // shows_castle_light(), which can change without leaving the castle
};

static struct AreaKey sAreaKey;
static u32 sGeneration = 0;
static bool sDirty = true;

void level_mesh_update(void) {
    struct AreaKey key;
    memset(&key, 0, sizeof(key)); // Compared with memcmp, padding included
    if (gCurrentArea != NULL) {
        key.area = gCurrentArea;
        key.root = gCurrentArea->unk04;
        key.terrain = gCurrentArea->terrainData;
        key.levelNum = gCurrLevelNum;
        key.light = shows_castle_light();
    }
    if (memcmp(&key, &sAreaKey, sizeof(key)) != 0) {
        sAreaKey = key;
        sGeneration++;
        sDirty = true;
        sPaintings.count = 0;
        sParts.count = 0;
        if (gCurrentArea != NULL && gCurrentArea->unk04 != NULL) {
            find_parts(&gCurrentArea->unk04->node);
        }
        object_draws_reset();
    }
}

uint32_t level_mesh_generation(void) {
    return sGeneration;
}

static void set_visual(SM64LevelMesh *out) {
    out->visual = sVisual.data;
    out->visual_count = sVisual.count;
    out->materials = sMaterials.data;
    out->material_count = sMaterials.count;
}

static bool sets_own_state(const Gfx *cmd) {
    for (;; cmd++) {
        switch ((u8) (cmd->words.w0 >> 24)) {
            case (u8) G_SETCOMBINE:
            case (u8) G_ENDDL:
                return true;
            case (u8) G_DL:
                return true; // Every nested list seen in the game sets its state
            case (u8) G_TRI1:
            case (u8) G_TRI2:
                return false;
        }
    }
}

void level_mesh_get_lists(const Gfx *const *lists, s32 count, s16 layer, f32 scroll,
                          SM64LevelMesh *out) {
    // Shares the arrays with the area, which has to be extracted again if needed
    sDirty = true;
    begin_visual_mesh();
    s32 first = 0;
    while (first < count - 1 && !sets_own_state(lists[first])) {
        first++;
    }
    for (s32 i = first; i >= 0; i--) {
        sState.silent = i > 0;
        sState.scroll = i > 0 ? 0.0f : scroll;
        sState.layer = layer;
        sState.mtxDepth = 0;
        mtxf_identity(sState.mtx[0]);
        run_display_list(lists[i], 0);
    }
    set_visual(out);
}

int32_t level_mesh_get_paintings(SM64PaintingState *out, int32_t max) {
    for (s32 i = 0; out != NULL && i < sPaintings.count && i < max; i++) {
        const struct Painting *painting = ((struct Painting **) sPaintings.data)[i];
        const bool rippling = painting->state != 0;
        out[i] = (SM64PaintingState){
            .pos = { painting->posX, painting->posY, painting->posZ },
            .pitch = painting->pitch,
            .yaw = painting->yaw,
            .size = painting->size,
            .ripple_magnitude = rippling ? painting->currRippleMag : 0.0f,
            .ripple_rate = painting->currRippleRate,
            .ripple_timer = painting->rippleTimer,
            .ripple_dispersion = painting->dispersionFactor,
            .ripple_origin = { painting->rippleX, painting->rippleY },
        };
    }
    return sPaintings.count;
}

void level_mesh_get(SM64LevelMesh *out) {
    if (sDirty) {
        build_collision_mesh();
        build_visual_mesh(gCurrentArea->unk04 != NULL ? &gCurrentArea->unk04->node : NULL);
        sDirty = false;
    }
    out->collision = sCollision.data;
    out->collision_count = sCollision.count;
    set_visual(out);
}

void level_mesh_free(void) {
    array_free(&sCollision);
    array_free(&sVisual);
    array_free(&sMaterials);
    array_free(&sDrawList);
    array_free(&sTextures);
    array_free(&sPaintings);
    array_free(&sParts);
}
