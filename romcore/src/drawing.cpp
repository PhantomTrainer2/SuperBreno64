// How hacks that were built again from source draw: with other layers, and with lists that share
// their materials ("batches"), which this puts back together.

#include <map>
#include <tuple>

#include "recompiled.h"

#define USUAL_LAYERS 8
#define MAX_LAYERS 16
#define MASTER_LISTS 20 // where a master list has the first and the last of each layer, with batches

static u8 sLayers[MAX_LAYERS]; // what each layer is in the original
static u32 sLayerCount;
static u32 sBatchType, sBatchField; // of the nodes that have a list and which batch it is in
static std::map<std::tuple<u32, u32, u32>, Gfx *> sJoined; // never freed: something may still draw them
static const GraphNode *sMasterList; // being drawn
static u32 sPool, sPoolSize;

/** From the way the game blends each one, with depth. */
static u8 find_layer(u32 index, u32 mode) {
    const u32 depth = mode >> 10 & 3; // opaque, inter, translucent, decal
    if (mode & 0x4000) {
        return depth == 3 ? 6 : depth == 1 ? 7 : 5;
    }
    return mode & 0x1000 ? 4 : depth == 3 ? 2 : depth == 1 ? 3 : index == 0 ? 0 : 1;
}

/** Their table: every layer without depth and then every one with it. */
static void find_layers(void) {
    for (u32 at = MAX_LAYERS; at + MAX_LAYERS < RAM_SIZE / 4; at++) {
        const u32 *modes = gMachine.ram + at;
        if ((modes[0] & 0xFFFF) != 0x2230 || (modes[-1] & 0x10) != 0) {
            continue;
        }
        u32 count = 0;
        bool isTable = false;
        while (count < MAX_LAYERS && (modes[count] & 0x10) != 0
               && modes[count] >> 24 == modes[0] >> 24) {
            isTable |= (modes[count] & 0xFFFF) == 0x49D8; // the usual translucent surface
            count++;
        }
        if (!isTable || count < USUAL_LAYERS) {
            continue;
        }
        sLayerCount = count;
        for (u32 i = 0; i < count; i++) {
            sLayers[i] = find_layer(i, modes[i]);
        }
        return;
    }
}

void recompiled_find_drawing(u32 batchType, u32 batchField) {
    sLayerCount = 0;
    sBatchType = batchType;
    sBatchField = batchField;
    sMasterList = NULL;
    sPool = sPoolSize = 0;
    find_layers();
    if (getenv("SM64_ROM_SYMBOLS") != NULL) {
        fprintf(stderr, "camadas:");
        for (u32 i = 0; i < sLayerCount; i++) {
            fprintf(stderr, " %d", sLayers[i]);
        }
        fprintf(stderr, " | lotes: tipo %X em %X\n", batchType, batchField);
    }
}

void recompiled_forget_drawing(void) {
    sLayerCount = 0;
    sBatchType = 0;
}

s16 rom_layer(s32 layer) {
    return sLayerCount != 0 && (u32) layer < sLayerCount ? sLayers[layer] : layer & (USUAL_LAYERS - 1);
}

/** What the list has of the batch before and after it: what it is made of. */
static const Gfx *join_batch(u32 list, u32 start, u32 end) {
    Gfx *&joined = sJoined[{ list, start, end }];
    if (joined == NULL) {
        joined = (Gfx *) calloc(4, sizeof(Gfx));
        u32 count = 0;
        for (u32 part : { start, list, end }) {
            if (part != 0) {
                joined[count++] = { { 0xDE000000u, part } };
            }
        }
        joined[count] = { { 0xDF000000u, 0 } };
    }
    return joined;
}

/** The batches of a layer: how many, their two lists each, and then the lists to draw in each. */
static const u32 *get_batches(const GraphNode *masterList, u32 layer) {
    const u32 *words = (const u32 *) masterList;
    const u32 count = sLayerCount != 0 ? sLayerCount : USUAL_LAYERS;
    if (words == NULL || layer >= count) {
        return NULL;
    }
    const u32 batches = words[(MASTER_LISTS + 8) / 4 + layer * 3];
    return batches >> 24 == 0x80 ? (const u32 *) from_guest(batches) : NULL;
}

static const Gfx *join_from(const u32 *batches, u32 index, u32 list) {
    const u32 *ends = (const u32 *) from_guest(batches[1]);
    return join_batch(list, ends[index * 2], ends[index * 2 + 1]);
}

const Gfx *rom_node_list(const GraphNode *node) {
    const u32 list = ((const u32 *) node)[0x14 / 4];
    if (sBatchType == 0 || (u32) (u16) node->type.raw != sBatchType || list == 0) {
        return ((const GraphNodeDisplayList *) node)->displayList;
    }
    const GraphNode *master = node;
    while (master != NULL && master->type != GRAPH_NODE_TYPE_MASTER_LIST) {
        master = master->parent;
    }
    const u32 *batches = get_batches(master, (u16) node->flags >> 8);
    const u32 index = ((const u32 *) node)[sBatchField / 4];
    return batches != NULL && index < batches[0] ? join_from(batches, index, list)
                                                 : ((const GraphNodeDisplayList *) node)->displayList;
}

const Gfx *recompiled_get_drawn(u32 where, u32 list, s16 *layer) {
    const u32 lists = to_guest(sMasterList) + MASTER_LISTS, count = sLayerCount != 0 ? sLayerCount : USUAL_LAYERS;
    if (sMasterList == NULL) {
        return NULL;
    }
    if (where >= lists && where < lists + count * 12) {
        *layer = (where - lists) / 12;
        return (const Gfx *) segmented_to_virtual((void *) (uintptr_t) list);
    }
    for (u32 i = 0; i < count; i++) {
        const u32 *batches = get_batches(sMasterList, i);
        const u32 first = batches != NULL ? to_guest(batches) + 8 : 0;
        if (batches != NULL && where >= first && where < first + batches[0] * 8) {
            *layer = i;
            return join_from(batches, (where - first) / 8, list);
        }
    }
    return NULL;
}

void recompiled_begin_drawing(const GraphNode *masterList) {
    sMasterList = masterList;
}

bool rom_is_in_pool(const void *address) {
    const u8 *start = (const u8 *) (GfxPool *) gGfxPool;
    const u32 pool = to_guest(start);
    if (rom_is_recompiled() && pool != sPool) { // there are two, one after the other
        const u32 apart = pool > sPool ? pool - sPool : sPool - pool;
        if (sPool != 0 && apart < 0x100000) {
            sPoolSize = apart;
        }
        sPool = pool;
    }
    return address >= start && address < start + (sPoolSize != 0 ? sPoolSize : (u32) sizeof(GfxPool));
}
