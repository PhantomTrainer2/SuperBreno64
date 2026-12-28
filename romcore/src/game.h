// The game as the headless sources see it, except that everything lives in the memory of the ROM.
// Included before each of them: their own includes of the game's headers find nothing left to add.
//
// Memory is kept as words of this computer, so floats, integers and pointers are in place, but
// the two halves of a word, and its four bytes, are swapped. FIELD16 and FIELD8 place them.
#ifndef ROMCORE_GAME_H
#define ROMCORE_GAME_H

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <type_traits>

extern "C" {
#include "machine.h"
}

typedef int8_t s8;
typedef int16_t s16;
typedef int32_t s32;
typedef int64_t s64;
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
typedef float f32;
typedef double f64;

#define _Static_assert static_assert

#include "constants.h" // Generated; only what the game's headers define by name

// Symbols

enum Symbol {
#define FUNCTION(name, address, size, signature) SYM_##name,
#define VARIABLE(name, address) SYM_##name,
#define POINT(name, function, offset) SYM_##name,
#define BEHAVIOR(name, offset) SYM_##name,
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR
    SYM_COUNT
};

/** Where each one is in this ROM, or 0 if it was not found. */
extern u32 gSymbols[SYM_COUNT];

static inline bool has_symbol(Symbol symbol) {
    return gSymbols[symbol] != 0;
}

// Addresses

[[noreturn]] void rom_bad_pointer(const void *pointer);

/** Pointers that are not to memory at all: a segment and an offset, as the ROM's data has them. */
static inline bool is_literal(const volatile void *pointer) {
    return (uintptr_t) pointer <= 0xFFFFFFFFu;
}

static inline u32 to_guest(const volatile void *pointer) {
    const uintptr_t at = (uintptr_t) pointer;
    if (is_literal(pointer)) {
        return (u32) at;
    }
    const uintptr_t ram = at - (uintptr_t) gMachine.ram;
    if (ram < RAM_SIZE) {
        return 0x80000000u | (u32) ram;
    }
    const uintptr_t image = at - (uintptr_t) gMachine.image;
    if (image < WINDOW_SIZE) {
        return 0x80000000u | IMAGE_WINDOW | (u32) image;
    }
    const uintptr_t stack = at - ((uintptr_t) gMachine.stackTop - WINDOW_SIZE);
    if (stack < WINDOW_SIZE) {
        return 0x80000000u | STACK_WINDOW | (u32) stack;
    }
    rom_bad_pointer((const void *) pointer);
}

static inline void *from_guest(u32 address) {
    if (address >> 30 != 2) {
        return (void *) (uintptr_t) address;
    }
    const u32 physical = address & 0x1FFFFFFF;
    if (physical < RAM_SIZE) {
        return (u8 *) gMachine.ram + physical;
    }
    if (physical - IMAGE_WINDOW < WINDOW_SIZE) {
        return gMachine.image + (physical - IMAGE_WINDOW);
    }
    if (physical - STACK_WINDOW < WINDOW_SIZE) {
        return gMachine.stackTop - WINDOW_SIZE + (physical - STACK_WINDOW);
    }
    return (void *) (uintptr_t) address;
}

u32 rom_segment_base(u32 segment);

/** In hacks made from source, where each script of segment 0x13 of the original is, by its word. */
extern const u32 *gScripts;
u32 recompiled_get_script(u32 original);

static inline void *segmented_to_virtual(const volatile void *address) {
    if (!is_literal(address) || address == nullptr) {
        return (void *) address;
    }
    const u32 at = (u32) (uintptr_t) address;
    if (gScripts != nullptr && at >> 24 == 0x13) {
        return from_guest(gScripts[(at & 0x7FFF) / 4]);
    }
    return from_guest(0x80000000u | ((rom_segment_base(at >> 24) + (at & 0xFFFFFF)) & 0x1FFFFFFF));
}

/** A pointer in the memory of the ROM. */
template <class T> struct Ptr {
    u32 address;

    operator T *() const { return (T *) from_guest(address); }
    template <class U> explicit operator U *() const { return (U *) from_guest(address); }
    T *operator->() const { return (T *) from_guest(address); }
    Ptr &operator=(T *pointer) {
        address = to_guest(pointer);
        return *this;
    }
    template <class U> friend bool operator==(const Ptr &a, U *b) { return a.address == to_guest((const volatile void *) b); }
    friend bool operator==(const Ptr &a, std::nullptr_t) { return a.address == 0; }
    friend bool operator==(const Ptr &a, const Ptr &b) { return a.address == b.address; }
};

/** The same, to something that the game only converts from a segment when it uses it. */
template <class T> struct SegmentPtr {
    u32 address;
    operator T *() const { return (T *) segmented_to_virtual((void *) (uintptr_t) address); }
};

/** Halves and bytes one after another, which are not so in this memory. */
template <class T> struct Packed {
    u32 address;
    static constexpr u32 flip = 4 - sizeof(T);
    T &operator[](s32 i) const {
        const u32 at = address + i * sizeof(T);
        return *(T *) ((u8 *) from_guest(at & ~3u) + ((at & 3) ^ flip));
    }
    T &operator*() const { return (*this)[0]; }
    Packed operator++(int) {
        const Packed old = *this;
        address += sizeof(T);
        return old;
    }
    Packed &operator+=(s32 count) {
        address += count * sizeof(T);
        return *this;
    }
};

/** An array of them inside of a struct, from this offset inside of a word. */
template <class T, int N, int OFFSET> struct PackedField {
    static constexpr int FLIP = 4 - sizeof(T);
    u8 bytes[(OFFSET + N * sizeof(T) + 3) & ~3];
    T &operator[](s32 i) { return *(T *) (bytes + ((OFFSET + i * sizeof(T)) ^ FLIP)); }
    const T &operator[](s32 i) const { return *(const T *) (bytes + ((OFFSET + i * sizeof(T)) ^ FLIP)); }
};

template <class T, int N, int OFFSET>
static inline void memcpy(void *out, const PackedField<T, N, OFFSET> &in, size_t size) {
    for (size_t i = 0; i < size / sizeof(T); i++) {
        ((T *) out)[i] = in[i];
    }
}

#define FIELD_CONCAT_(a, b) a##b
#define FIELD_CONCAT(a, b) FIELD_CONCAT_(a, b)
#define FIELD(offset, type, name) \
    struct { \
        u8 FIELD_CONCAT(pad_, name)[offset]; \
        type name; \
    };
#define FIELD16(offset, type, name) FIELD((offset) ^ 2, type, name)
#define FIELD8(offset, type, name) FIELD((offset) ^ 3, type, name)
#define FIELD_ARRAY(offset, type, count, name) \
    struct { \
        u8 FIELD_CONCAT(pad_, name)[(offset) & ~3]; \
        PackedField<type, count, (offset) & 3> name; \
    };
/** Fields that a hack made from source may have elsewhere, and where the original has them. */
#define MOVED_FIELDS(X) \
    X(AREA_WARP_NODES, 0x14) \
    X(AREA_PAINTING_WARPS, 0x18) \
    X(AREA_SPAWN_INFOS, 0x20) \
    X(AREA_CAMERA, 0x24) \
    X(PERSPECTIVE_FOV, 0x1C) \
    X(SWITCH_CASES, 0x1C) \
    X(SWITCH_SELECTED, 0x1E) \
    X(BACKGROUND_ID, 0x1C) \
    X(HELD_OBJECT, 0x1C)
enum MovedFieldId {
#define X(id, offset) FIELD_##id,
    MOVED_FIELDS(X)
#undef X
    FIELD_COUNT
};
extern u32 gFieldOffsets[FIELD_COUNT];

/** One of them. It is at the start of the struct, so it knows where the rest is. */
template <class T, int ID> struct Moved {
    T &get() const { return *(T *) ((u8 *) this + (gFieldOffsets[ID] ^ (sizeof(T) == 2 ? 2 : 0))); }
    operator T() const { return get(); }
    template <class U> requires std::is_convertible_v<T, U *> operator U *() const { return get(); }
    const T &operator->() const { return get(); }
    Moved &operator=(const T &value) {
        get() = value;
        return *this;
    }
    bool operator==(long long other) const requires requires(T value) { value.address; } { return get().address == other; } // NULL
};
#define FIELD_MOVED(type, name, id) Moved<type, FIELD_##id> name;

/** What a node of the scene is. Hacks made from source count them in another way. */
extern const s16 *gNodeTypes; // by theirs, or NULL
struct NodeType {
    s16 raw;
    operator s16() const { return gNodeTypes != nullptr ? gNodeTypes[raw & 0xFF] : raw; }
    NodeType &operator=(s16 type) {
        raw = type;
        for (s16 i = 0; gNodeTypes != nullptr && i < 256; i++) {
            if (gNodeTypes[i] == type) {
                raw = i;
                break;
            }
        }
        return *this;
    }
};

#define FIELD_VEC3S(offset, name) FIELD_ARRAY(offset, s16, 3, name)
#define LAYOUT(name, size) \
    struct name { \
        union { \
            u32 words[(size) / 4];
#define LAYOUT_END \
        }; \
    };

typedef f32 Vec3f[3];
typedef f32 Mat4[4][4];
typedef u32 BehaviorScript;
typedef u32 LevelScript;

typedef struct {
    u8 col[3], pad1, colc[3], pad2;
    s8 dir[3], pad3;
} Light_t;

struct Object;
struct GraphNode;
struct Surface;
struct Area;
struct Camera;

typedef struct {
    struct { u32 w0, w1; } words;
} Gfx;

struct GraphNodeFunc {
    u32 address;
    Gfx *operator()(s32 context, struct GraphNode *node, void *matrix) const;
    friend bool operator==(GraphNodeFunc a, GraphNodeFunc b) { return a.address == b.address && a.address != 0; }
    friend bool operator==(GraphNodeFunc a, std::nullptr_t) { return a.address == 0; }
};

// Structures

LAYOUT(Animation, 0x18)
    FIELD16(0x00, s16, flags)
    FIELD16(0x06, s16, unk06)
    FIELD16(0x08, s16, unk08)
LAYOUT_END

LAYOUT(GraphNode, 0x14)
    FIELD16(0x00, NodeType, type)
    FIELD16(0x02, s16, flags)
    FIELD(0x04, Ptr<GraphNode>, prev)
    FIELD(0x08, Ptr<GraphNode>, next)
    FIELD(0x0C, Ptr<GraphNode>, parent)
    FIELD(0x10, Ptr<GraphNode>, children)
LAYOUT_END

LAYOUT(FnGraphNode, 0x18)
    FIELD(0x00, GraphNode, node)
    FIELD(0x14, GraphNodeFunc, func)
LAYOUT_END

LAYOUT(GraphNodeObject_sub, 0x14)
    FIELD16(0x00, s16, animID)
    FIELD16(0x02, s16, animYTrans)
    FIELD(0x04, Ptr<Animation>, curAnim)
    FIELD16(0x08, s16, animFrame)
    FIELD16(0x0A, u16, animTimer)
    FIELD(0x0C, s32, animFrameAccelAssist)
    FIELD(0x10, s32, animAccel)
LAYOUT_END

LAYOUT(GraphNodeObject, 0x60)
    FIELD(0x00, GraphNode, node)
    FIELD(0x14, Ptr<GraphNode>, sharedChild)
    FIELD8(0x18, s8, unk18)
    FIELD8(0x19, s8, unk19)
    FIELD_VEC3S(0x1A, angle)
    FIELD(0x20, Vec3f, pos)
    FIELD(0x2C, Vec3f, scale)
    FIELD(0x38, GraphNodeObject_sub, unk38)
    FIELD(0x50, Ptr<Mat4>, throwMatrix)
    FIELD(0x54, Vec3f, cameraToObject)
LAYOUT_END

struct ObjectNode {
    GraphNodeObject gfx;
    Ptr<ObjectNode> next, prev;
};

struct ObjectHalves {
    u8 bytes[0x50][4];
    struct Pair {
        s16 *word;
        s16 &operator[](s32 i) const { return word[i ^ 1]; }
    };
    Pair operator[](s32 i) const { return { (s16 *) bytes[i] }; }
};

LAYOUT(Object, 0x260)
    FIELD(0x000, ObjectNode, header)
    FIELD(0x068, Ptr<Object>, parentObj)
    FIELD16(0x074, s16, activeFlags)
    FIELD(0x088, union {
        u32 asU32[0x50];
        s32 asS32[0x50];
        f32 asF32[0x50];
        ObjectHalves asS16;
        Ptr<Object> asObject[0x50];
        Ptr<void> asVoidPtr[0x50];
        Ptr<Ptr<Animation>> asAnimations[0x50];
    }, rawData)
    FIELD(0x1CC, Ptr<const BehaviorScript>, curBhvCommand)
    FIELD(0x1F8, f32, hitboxRadius)
    FIELD(0x1FC, f32, hitboxHeight)
    FIELD(0x208, f32, hitboxDownOffset)
    FIELD(0x20C, Ptr<const BehaviorScript>, behavior)
LAYOUT_END
static_assert(sizeof(Object) == 0x260);

#undef OBJECT_FIELD_ANIMS
#undef OBJECT_FIELD_OBJ
#undef OBJECT_FIELD_VPTR
#define OBJECT_FIELD_ANIMS(index) rawData.asAnimations[index]
#define OBJECT_FIELD_OBJ(index) rawData.asObject[index]
#define OBJECT_FIELD_VPTR(index) rawData.asVoidPtr[index]

struct Normal { f32 x, y, z; };

LAYOUT(Surface, 0x30)
    FIELD16(0x00, s16, type)
    FIELD16(0x02, s16, force)
    FIELD8(0x04, s8, flags)
    FIELD8(0x05, s8, room)
    FIELD_VEC3S(0x0A, vertex1)
    FIELD_VEC3S(0x10, vertex2)
    FIELD_VEC3S(0x16, vertex3)
    FIELD(0x1C, Normal, normal)
    FIELD(0x28, f32, originOffset)
    FIELD(0x2C, Ptr<Object>, object)
LAYOUT_END

struct WallCollisionData {
    f32 x, y, z, offsetY, radius;
    s16 numWalls, unk14;
    Ptr<Surface> walls[4];
};

struct FloorGeometry {
    f32 unused[4];
    f32 normalX, normalY, normalZ, originOffset;
};

LAYOUT(Controller, 0x1C)
    FIELD16(0x00, s16, rawStickX)
    FIELD16(0x02, s16, rawStickY)
    FIELD(0x04, f32, stickX)
    FIELD(0x08, f32, stickY)
    FIELD(0x0C, f32, stickMag)
    FIELD16(0x10, u16, buttonDown)
    FIELD16(0x12, u16, buttonPressed)
LAYOUT_END

LAYOUT(MarioBodyState, 0x28)
    FIELD(0x00, u32, action)
    FIELD8(0x04, s8, capState)
    FIELD8(0x05, s8, eyeState)
    FIELD8(0x06, s8, handState)
    FIELD8(0x07, s8, wingFlutter)
    FIELD8(0x0A, s8, grabPos)
    FIELD8(0x0B, u8, punchState)
    FIELD_VEC3S(0x0C, torsoAngle)
    FIELD_VEC3S(0x12, headAngle)
LAYOUT_END

LAYOUT(MarioState, 0xC8)
    FIELD16(0x02, u16, input)
    FIELD(0x04, u32, flags)
    FIELD(0x08, u32, particleFlags)
    FIELD(0x0C, u32, action)
    FIELD(0x10, u32, prevAction)
    FIELD(0x14, u32, terrainSoundAddend)
    FIELD16(0x18, u16, actionState)
    FIELD16(0x1A, u16, actionTimer)
    FIELD(0x1C, u32, actionArg)
    FIELD(0x20, f32, intendedMag)
    FIELD16(0x24, s16, intendedYaw)
    FIELD16(0x26, s16, invincTimer)
    FIELD8(0x28, u8, framesSinceA)
    FIELD8(0x29, u8, framesSinceB)
    FIELD8(0x2A, u8, wallKickTimer)
    FIELD8(0x2B, u8, doubleJumpTimer)
    FIELD_VEC3S(0x2C, faceAngle)
    FIELD_VEC3S(0x32, angleVel)
    FIELD16(0x38, s16, slideYaw)
    FIELD16(0x3A, s16, twirlYaw)
    FIELD(0x3C, Vec3f, pos)
    FIELD(0x48, Vec3f, vel)
    FIELD(0x54, f32, forwardVel)
    FIELD(0x58, f32, slideVelX)
    FIELD(0x5C, f32, slideVelZ)
    FIELD(0x60, Ptr<Surface>, wall)
    FIELD(0x64, Ptr<Surface>, ceil)
    FIELD(0x68, Ptr<Surface>, floor)
    FIELD(0x6C, f32, ceilHeight)
    FIELD(0x70, f32, floorHeight)
    FIELD16(0x74, s16, floorAngle)
    FIELD16(0x76, s16, waterLevel)
    FIELD(0x78, Ptr<Object>, interactObj)
    FIELD(0x7C, Ptr<Object>, heldObj)
    FIELD(0x80, Ptr<Object>, usedObj)
    FIELD(0x84, Ptr<Object>, riddenObj)
    FIELD(0x88, Ptr<Object>, marioObj)
    FIELD(0x90, Ptr<Area>, area)
    FIELD(0x98, Ptr<MarioBodyState>, marioBodyState)
    FIELD(0x9C, Ptr<Controller>, controller)
    FIELD(0xA4, u32, collidedObjInteractTypes)
    FIELD16(0xA8, s16, numCoins)
    FIELD16(0xAA, s16, numStars)
    FIELD8(0xAD, s8, numLives)
    FIELD16(0xAE, s16, health)
    FIELD8(0xB2, u8, hurtCounter)
    FIELD8(0xB3, u8, healCounter)
    FIELD8(0xB4, u8, squishTimer)
    FIELD16(0xB6, u16, capTimer)
    FIELD(0xBC, f32, peakHeight)
    FIELD(0xC0, f32, quicksandDepth)
LAYOUT_END

LAYOUT(GraphNodeRoot, 0x24)
    FIELD(0x00, GraphNode, node)
    FIELD8(0x14, u8, areaIndex)
LAYOUT_END

LAYOUT(ObjectWarpNode, 0x0C)
    FIELD8(0x00, u8, id)
    FIELD8(0x01, u8, destLevel)
    FIELD(0x04, Ptr<Object>, object)
    FIELD(0x08, Ptr<ObjectWarpNode>, next)
LAYOUT_END

LAYOUT(Area, 0x3C)
    FIELD8(0x00, s8, index)
    FIELD8(0x01, s8, flags)
    FIELD16(0x02, u16, terrainType)
    FIELD(0x04, Ptr<GraphNodeRoot>, unk04)
    FIELD(0x08, Ptr<s16>, terrainData)
    FIELD_MOVED(Ptr<ObjectWarpNode>, warpNodes, AREA_WARP_NODES)
    FIELD_MOVED(Ptr<void>, paintingWarpNodes, AREA_PAINTING_WARPS)
    FIELD_MOVED(Ptr<void>, objectSpawnInfos, AREA_SPAWN_INFOS)
    FIELD_MOVED(Ptr<Camera>, camera, AREA_CAMERA)
LAYOUT_END

LAYOUT(Camera, 0x6C)
    FIELD8(0x00, u8, mode)
    FIELD8(0x01, u8, defMode)
    FIELD16(0x02, s16, yaw)
    FIELD(0x04, Vec3f, focus)
    FIELD(0x10, Vec3f, pos)
    FIELD8(0x30, u8, cutscene)
    FIELD16(0x3A, s16, nextYaw)
LAYOUT_END

LAYOUT(LakituState, 0xC0)
    FIELD16(0x7A, s16, roll)
    FIELD16(0x7C, s16, yaw)
    FIELD(0x80, Vec3f, focus)
    FIELD(0x8C, Vec3f, pos)
LAYOUT_END

LAYOUT(GraphNodePerspective, 0x24)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD_MOVED(f32, fov, PERSPECTIVE_FOV)
LAYOUT_END

LAYOUT(GraphNodeLevelOfDetail, 0x18)
    FIELD(0x00, GraphNode, node)
    FIELD16(0x14, s16, minDistance)
    FIELD16(0x16, s16, maxDistance)
LAYOUT_END

LAYOUT(GraphNodeSwitchCase, 0x20)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD_MOVED(s16, numCases, SWITCH_CASES)
    FIELD_MOVED(s16, selectedCase, SWITCH_SELECTED)
LAYOUT_END

struct CameraConfig { Ptr<Camera> camera; };

LAYOUT(GraphNodeCamera, 0x3C)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD(0x18, CameraConfig, config)
    FIELD(0x1C, Vec3f, pos)
    FIELD(0x28, Vec3f, focus)
    FIELD(0x34, Ptr<Mat4>, matrixPtr)
    FIELD16(0x38, s16, roll)
    FIELD16(0x3A, s16, rollScreen)
LAYOUT_END

#define LIST_NODE(name, size, ...) \
    LAYOUT(name, size) \
        FIELD(0x00, GraphNode, node) \
        FIELD(0x14, SegmentPtr<void>, displayList) \
        __VA_ARGS__ \
    LAYOUT_END

LIST_NODE(GraphNodeTranslationRotation, 0x24, FIELD_VEC3S(0x18, translation) FIELD_VEC3S(0x1E, rotation))
LIST_NODE(GraphNodeTranslation, 0x20, FIELD_VEC3S(0x18, translation))
LIST_NODE(GraphNodeRotation, 0x20, FIELD_VEC3S(0x18, rotation))
LIST_NODE(GraphNodeAnimatedPart, 0x20, FIELD_VEC3S(0x18, translation))
LIST_NODE(GraphNodeBillboard, 0x20, FIELD_VEC3S(0x18, translation))
LIST_NODE(GraphNodeDisplayList, 0x18)
LIST_NODE(GraphNodeScale, 0x1C, FIELD(0x18, f32, scale))

LAYOUT(GraphNodeGenerated, 0x1C)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD(0x18, u32, parameter)
LAYOUT_END

LAYOUT(GraphNodeBackground, 0x20)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD_MOVED(s32, background, BACKGROUND_ID)
LAYOUT_END

LAYOUT(GraphNodeHeldObject, 0x28)
    FIELD(0x00, FnGraphNode, fnNode)
    FIELD_MOVED(Ptr<Object>, objNode, HELD_OBJECT)
LAYOUT_END

LAYOUT(WarpDest, 8)
    FIELD8(0, u8, type)
    FIELD8(1, u8, levelNum)
    FIELD8(2, u8, areaIdx)
    FIELD8(3, u8, nodeId)
    FIELD(4, u32, arg)
LAYOUT_END

LAYOUT(HudDisplay, 0x10)
    FIELD16(0x00, s16, lives)
    FIELD16(0x02, s16, coins)
    FIELD16(0x04, s16, stars)
    FIELD16(0x06, s16, wedges)
    FIELD16(0x08, s16, keys)
    FIELD16(0x0A, s16, flags)
    FIELD16(0x0C, u16, timer)
LAYOUT_END

LAYOUT(SaveFile, 0x38)
    FIELD(0x08, u32, flags)
    FIELD_ARRAY(0x0C, u8, 25, courseStars)
    FIELD_ARRAY(0x25, u8, 15, courseCoinScores)
LAYOUT_END

struct SaveBuffer {
    SaveFile files[4][2];
};

LAYOUT(DialogEntry, 0x10)
    FIELD8(0x04, s8, linesPerBox)
    FIELD(0x0C, u32, str)
LAYOUT_END

LAYOUT(Painting, 0x78)
    FIELD16(0x00, s16, id)
    FIELD8(0x02, s8, imageCount)
    FIELD8(0x03, s8, textureType)
    FIELD8(0x07, s8, state)
    FIELD(0x08, f32, pitch)
    FIELD(0x0C, f32, yaw)
    FIELD(0x10, f32, posX)
    FIELD(0x14, f32, posY)
    FIELD(0x18, f32, posZ)
    FIELD(0x1C, f32, currRippleMag)
    FIELD(0x34, f32, currRippleRate)
    FIELD(0x40, f32, dispersionFactor)
    FIELD(0x4C, f32, rippleTimer)
    FIELD(0x50, f32, rippleX)
    FIELD(0x54, f32, rippleY)
    FIELD(0x58, SegmentPtr<const Gfx>, normalDisplayList)
    FIELD(0x60, SegmentPtr<Ptr<u8>>, textureArray)
    FIELD(0x74, f32, size)
LAYOUT_END

struct MovtexObject {
    u32 geoId;
    s32 textureId, vtxCount;
    u32 movtexVerts;
    u32 lists[3];
    u32 color;
    s32 layer;
};

struct GfxPool {
    u8 bytes[6400 * 8 + 0x50];
};

// Variables

#define ROM_AT(type, name) ((type *) from_guest(gSymbols[SYM_##name]))
#define ROM_WORD(type, name) (*ROM_AT(type, name))
#define ROM_PACKED(type, name) (Packed<type> { gSymbols[SYM_##name] })
#define ROM_SMALL(type, name) (Number<type> { SYM_##name })

/** How many bytes a variable has: a hack made from source may have changed it. */
u32 rom_width_of(Symbol variable, u32 usual);

/** A variable that is a number. */
template <class T> struct Number {
    Symbol symbol;

    operator T() const {
        const u32 at = gSymbols[symbol];
        switch (rom_width_of(symbol, sizeof(T))) {
            case 1:
                return (T) (std::make_signed_t<T>) Packed<s8> { at }[0];
            case 2:
                return (T) Packed<s16> { at }[0];
            default:
                return (T) Packed<s32> { at }[0];
        }
    }
    const Number &operator=(T value) const {
        const u32 at = gSymbols[symbol];
        switch (rom_width_of(symbol, sizeof(T))) {
            case 1:
                Packed<s8> { at }[0] = (s8) value;
                break;
            case 2:
                Packed<s16> { at }[0] = (s16) value;
                break;
            default:
                Packed<s32> { at }[0] = (s32) value;
        }
        return *this;
    }
    const Number &operator=(const Number &other) const { return *this = (T) other; }
};

#define gMarioState ROM_WORD(Ptr<MarioState>, gMarioState)
#define gMarioStates ROM_AT(MarioState, gMarioStates)
#define gMarioObject ROM_WORD(Ptr<Object>, gMarioObject)
#define gCurrentObject ROM_WORD(Ptr<Object>, gCurrentObject)
#define gCurrentArea ROM_WORD(Ptr<Area>, gCurrentArea)
#define gAreaData (AreaTable {})
#define gObjectPool ROM_AT(Object, gObjectPool)
#define gLoadedGraphNodes ROM_WORD(Ptr<Ptr<GraphNode>>, gLoadedGraphNodes)
#define gCurrLevelNum ROM_SMALL(s16, gCurrLevelNum)
#define gCurrCourseNum ROM_SMALL(s16, gCurrCourseNum)
#define gCurrActNum ROM_SMALL(s16, gCurrActNum)
#define gCurrSaveFileNum ROM_SMALL(s16, gCurrSaveFileNum)
#define gSavedCourseNum ROM_SMALL(s16, gSavedCourseNum)
#define gTimeStopState ROM_SMALL(u32, gTimeStopState)
#define gMenuMode ROM_SMALL(s16, gMenuMode)
#define gDialogID ROM_SMALL(s16, gDialogID)
#define gDialogVariable ROM_SMALL(s32, gDialogVariable)
#define gDialogBoxState ROM_SMALL(s8, gDialogBoxState)
#define gDialogTextPos ROM_SMALL(s16, gDialogTextPos)
#define gLastDialogPageStrPos ROM_SMALL(s16, gLastDialogPageStrPos)
#define gDialogLineNum ROM_SMALL(s8, gDialogLineNum)
#define gLastDialogResponse ROM_SMALL(s8, gLastDialogResponse)
#define gDialogCameraAngleIndex ROM_SMALL(s8, gDialogCameraAngleIndex)
#define gDialogCourseActNum ROM_SMALL(s8, gDialogCourseActNum)
#define gRedCoinsCollected ROM_SMALL(s8, gRedCoinsCollected)
#define gCourseCompleteCoins ROM_SMALL(s32, gCourseCompleteCoins)
#define gCourseDoneMenuTimer ROM_SMALL(s32, gCourseDoneMenuTimer)
#define gLastCompletedCourseNum ROM_SMALL(u8, gLastCompletedCourseNum)
#define gLastCompletedStarNum ROM_SMALL(u8, gLastCompletedStarNum)
#define gHudDisplay ROM_WORD(HudDisplay, gHudDisplay)
#define gSaveBuffer ROM_WORD(SaveBuffer, gSaveBuffer)
#define gSaveFileModified ROM_SMALL(u8, gSaveFileModified)
#define sWarpDest ROM_WORD(WarpDest, sWarpDest)
#define gGlobalTimer ROM_SMALL(u32, gGlobalTimer)
#define gAreaUpdateCounter ROM_SMALL(u16, gAreaUpdateCounter)
#define gLakituState ROM_WORD(LakituState, gLakituState)
#define sStatusFlags ROM_SMALL(s16, sStatusFlags)
#define gEnvironmentRegions ROM_WORD(Packed<s16>, gEnvironmentRegions)
#define sSurfacePool ROM_WORD(Ptr<Surface>, sSurfacePool)
#define gNumStaticSurfaces ROM_SMALL(s32, gNumStaticSurfaces)
#define gCurGraphNodeObject ROM_WORD(Ptr<GraphNodeObject>, gCurGraphNodeObject)
#define gCurGraphNodeHeldObject ROM_WORD(Ptr<GraphNodeHeldObject>, gCurGraphNodeHeldObject)
#define gCurGraphNodeCamera ROM_WORD(Ptr<GraphNodeCamera>, gCurGraphNodeCamera)
#define gCurGraphNodeRoot ROM_WORD(Ptr<GraphNodeRoot>, gCurGraphNodeRoot)
#define gMatStack ROM_AT(Mat4, gMatStack)
#define gMatStackIndex ROM_SMALL(s16, gMatStackIndex)
#define gGfxPool ROM_WORD(Ptr<GfxPool>, gGfxPool)
/** Some hacks have both as bits of the same variable. */
extern bool gHasCollisionFlags;
template <Symbol SYMBOL, s32 BIT> struct CollisionFlag {
    operator s16() const {
        const Number<s16> flags = { SYM_gCheckingSurfaceCollisionsForCamera };
        return gHasCollisionFlags ? (flags & BIT) != 0 : Number<s16> { SYMBOL };
    }
    const CollisionFlag &operator=(s32 on) const {
        const Number<s16> flags = { SYM_gCheckingSurfaceCollisionsForCamera };
        if (gHasCollisionFlags) {
            flags = (s16) (on ? flags | BIT : flags & ~BIT);
        } else {
            Number<s16> { SYMBOL } = (s16) on;
        }
        return *this;
    }
};
#define gFindFloorIncludeSurfaceIntangible (CollisionFlag<SYM_gFindFloorIncludeSurfaceIntangible, 8> {})
#define gCheckingSurfaceCollisionsForCamera (CollisionFlag<SYM_gCheckingSurfaceCollisionsForCamera, 4> {})
#define gMarioCurrentRoom ROM_SMALL(s16, gMarioCurrentRoom)
#define gDefaultSoundArgs ROM_AT(f32, gDefaultSoundArgs)
#define gVec3fZero ROM_AT(f32, gVec3fZero)
#define gVec3sZero ROM_AT(s16, gVec3sZero)
#define gSineTable ROM_AT(f32, gSineTable)
#undef gCosineTable
#define gCosineTable (gSineTable + 0x400)
#define gFlyingCarpetState ROM_SMALL(s8, gFlyingCarpetState)
#define gMovtexCounter ROM_SMALL(s16, gMovtexCounter)
#define gMovtexCounterPrev ROM_SMALL(s16, gMovtexCounterPrev)
#define gPlayer3Controller ROM_WORD(Ptr<Controller>, gPlayer3Controller)
#define sPaintingGroups ROM_AT(Ptr<Ptr<Painting>>, sPaintingGroups)
#define seg2_dialog_table ((const void *) (uintptr_t) gSymbols[SYM_seg2_dialog_table])
#define seg2_course_name_table ((const void *) (uintptr_t) gSymbols[SYM_seg2_course_name_table])
#define seg2_act_name_table ((const void *) (uintptr_t) gSymbols[SYM_seg2_act_name_table])

/** The areas of the level, which in some hacks are not as big. */
extern u32 gAreaSize;
struct AreaTable {
    Area &operator[](s32 i) const { return *(Area *) from_guest(gSymbols[SYM_gAreaData] + i * gAreaSize); }
};

struct DoorRooms {
    Packed<s8> operator[](s32 room) const { return { gSymbols[SYM_gDoorAdjacentRooms] + room * 2 }; }
};
#define gDoorAdjacentRooms (DoorRooms {})

// Behaviors, as offsets in their segment

#define FUNCTION(name, address, size, signature)
#define VARIABLE(name, address)
#define POINT(name, function, offset)
#define BEHAVIOR(name, offset) inline const BehaviorScript *const name = (const BehaviorScript *) (uintptr_t) (0x13000000u + (offset));
#include "symbols.inc"
#undef FUNCTION
#undef VARIABLE
#undef POINT
#undef BEHAVIOR

// Functions

struct Arguments {
    u32 words[8], floats = 0;
    int count = 0;

    void add(f32 value) {
        floats |= 1u << count;
        memcpy(&words[count++], &value, 4);
    }
    template <class T> void add(T *value) { words[count++] = to_guest((const volatile void *) value); }
    template <class T> void add(const Ptr<T> &value) { words[count++] = value.address; }
    template <class T, int N, int OFFSET> void add(const PackedField<T, N, OFFSET> &value) {
        words[count++] = to_guest(value.bytes) + OFFSET;
    }
    template <class T> requires std::is_integral_v<T> || std::is_enum_v<T> void add(T value) { words[count++] = (u32) (s32) value; }
};

template <class R> static inline R call_address(u32 address, const Arguments &arguments) {
    u32 real;
    const u32 word = machine_call(address, arguments.count, arguments.words, arguments.floats, &real);
    if constexpr (std::is_same_v<R, f32>) {
        f32 value;
        memcpy(&value, &real, 4);
        return value;
    } else if constexpr (std::is_pointer_v<R>) {
        return (R) from_guest(word);
    } else {
        return (R) word;
    }
}

template <class R, class... A> static inline R call_rom(Symbol symbol, const A &...values) {
    Arguments arguments;
    (arguments.add(values), ...);
    return call_address<R>(gSymbols[symbol], arguments);
}

inline Gfx *GraphNodeFunc::operator()(s32 context, struct GraphNode *node, void *matrix) const {
    Arguments arguments;
    arguments.add(context);
    arguments.add(node);
    arguments.add(matrix);
    return call_address<Gfx *>(address, arguments);
}

#define ROM_FUNCTION(result, name, parameters, ...) \
    inline result name parameters { \
        return call_rom<result>(SYM_##name, ##__VA_ARGS__); \
    }

// mario.c, mario_step.c and mario_actions_*.c
ROM_FUNCTION(u32, set_mario_action, (MarioState *m, u32 action, u32 arg), m, action, arg)
ROM_FUNCTION(s32, drop_and_set_mario_action, (MarioState *m, u32 action, u32 arg), m, action, arg)
ROM_FUNCTION(void, mario_drop_held_object, (MarioState *m), m)
ROM_FUNCTION(s16, set_mario_animation, (MarioState *m, s32 id), m, id)
ROM_FUNCTION(s32, set_jump_from_landing, (MarioState *m), m)
ROM_FUNCTION(s32, set_jumping_action, (MarioState *m, u32 action, u32 arg), m, action, arg)
ROM_FUNCTION(void, mario_set_forward_vel, (MarioState *m, f32 vel), m, vel)
ROM_FUNCTION(void, play_mario_sound, (MarioState *m, s32 a, s32 b), m, a, b)
ROM_FUNCTION(void, play_mario_jump_sound, (MarioState *m), m)
ROM_FUNCTION(void, play_mario_landing_sound_once, (MarioState *m, u32 sound), m, sound)
ROM_FUNCTION(s32, perform_air_step, (MarioState *m, u32 arg), m, arg)
ROM_FUNCTION(s32, perform_ground_step, (MarioState *m), m)
ROM_FUNCTION(void, mario_bonk_reflection, (MarioState *m, u32 negate), m, negate)
ROM_FUNCTION(u32, mario_update_moving_sand, (MarioState *m), m)
ROM_FUNCTION(u32, mario_update_windy_ground, (MarioState *m), m)
ROM_FUNCTION(u32, mario_update_quicksand, (MarioState *m, f32 speed), m, speed)
ROM_FUNCTION(s32, mario_floor_is_steep, (MarioState *m), m)
ROM_FUNCTION(s32, lava_boost_on_wall, (MarioState *m), m)
ROM_FUNCTION(s32, check_horizontal_wind, (MarioState *m), m)
ROM_FUNCTION(s32, check_common_airborne_cancels, (MarioState *m), m)
ROM_FUNCTION(s32, check_kick_or_dive_in_air, (MarioState *m), m)
ROM_FUNCTION(void, play_flip_sounds, (MarioState *m, s16 a, s16 b, s16 c), m, a, b, c)
ROM_FUNCTION(s32, check_common_moving_cancels, (MarioState *m), m)
ROM_FUNCTION(s32, should_begin_sliding, (MarioState *m), m)
ROM_FUNCTION(void, apply_slope_accel, (MarioState *m), m)
ROM_FUNCTION(void, update_mario_sound_and_camera, (MarioState *m), m)
// interaction.c
ROM_FUNCTION(u32, mario_check_object_grab, (MarioState *m), m)
ROM_FUNCTION(void, mario_grab_used_object, (MarioState *m), m)
ROM_FUNCTION(u32, interact_coin, (MarioState *m, u32 type, Object *o), m, type, o)
ROM_FUNCTION(u32, interact_cap, (MarioState *m, u32 type, Object *o), m, type, o)
ROM_FUNCTION(u32, determine_interaction, (MarioState *m, Object *o), m, o)
ROM_FUNCTION(u32, determine_knockback_action, (MarioState *m, s32 arg), m, arg)
ROM_FUNCTION(u32, take_damage_from_interact_object, (MarioState *m), m)
ROM_FUNCTION(u32, take_damage_and_knock_back, (MarioState *m, Object *o), m, o)
ROM_FUNCTION(void, bounce_off_object, (MarioState *m, Object *o, f32 vel), m, o, vel)
ROM_FUNCTION(void, bounce_back_from_attack, (MarioState *m, u32 interaction), m, interaction)
// Collision
ROM_FUNCTION(s32, find_wall_collisions, (WallCollisionData *data), data)
ROM_FUNCTION(f32, find_water_level, (f32 x, f32 z), x, z)
ROM_FUNCTION(s32, f32_find_wall_collision, (f32 *x, f32 *y, f32 *z, f32 offset, f32 radius), x, y, z, offset, radius)

template <class S> static inline f32 find_surface(Symbol function, f32 x, f32 y, f32 z, S &out) {
    Ptr<Surface> found = { 0 };
    const f32 height = call_rom<f32>(function, x, y, z, &found);
    out = (Surface *) found;
    return height;
}
static inline f32 find_floor(f32 x, f32 y, f32 z, Surface **out) { return find_surface(SYM_find_floor, x, y, z, *out); }
static inline f32 find_floor(f32 x, f32 y, f32 z, Ptr<Surface> *out) { return find_surface(SYM_find_floor, x, y, z, *out); }
static inline f32 find_ceil(f32 x, f32 y, f32 z, Surface **out) { return find_surface(SYM_find_ceil, x, y, z, *out); }

/** The game's own keeps what it found in one variable of its own; here, too. */
static inline f32 find_floor_height_and_data(f32 x, f32 y, f32 z, FloorGeometry **out) {
    static FloorGeometry geometry;
    Surface *floor;
    const f32 height = find_floor(x, y, z, &floor);
    *out = nullptr;
    if (floor != nullptr) {
        geometry = { {}, floor->normal.x, floor->normal.y, floor->normal.z, floor->originOffset };
        *out = &geometry;
    }
    return height;
}
void find_surface_on_ray(Vec3f origin, Vec3f direction, Surface **out, Vec3f hit);

// Objects
ROM_FUNCTION(void, geo_obj_init_animation, (GraphNodeObject *node, void *animation), node, animation)
ROM_FUNCTION(void, geo_obj_init, (GraphNodeObject *node, void *child, const f32 *pos, const s16 *angle), node, child, pos, angle)
ROM_FUNCTION(void, obj_mark_for_deletion, (Object *obj), obj)
/** The game only takes a script from a segment: one of this library is put in later. */
static inline Object *spawn_object_at_origin(Object *parent, s32 unused, u32 model, const BehaviorScript *script) {
    const BehaviorScript *known = is_literal(script) ? script : (const BehaviorScript *) (uintptr_t) gSymbols[SYM_bhvStaticObject];
    const u32 argument = gScripts != nullptr ? recompiled_get_script((u32) (uintptr_t) known) : (u32) (uintptr_t) known;
    Object *obj = call_rom<Object *>(SYM_spawn_object_at_origin, parent, unused, model, argument);
    if (known != script) {
        obj->behavior = script;
        obj->curBhvCommand = script;
    }
    return obj;
}
ROM_FUNCTION(void, obj_copy_pos_and_angle, (Object *to, Object *from), to, from)
ROM_FUNCTION(void, obj_set_parent_relative_pos, (Object *obj, s16 x, s16 y, s16 z), obj, x, y, z)
ROM_FUNCTION(void, obj_build_transform_from_pos_and_angle, (Object *obj, s16 pos, s16 angle), obj, pos, angle)
ROM_FUNCTION(void, obj_translate_local, (Object *obj, s16 pos, s16 translation), obj, pos, translation)
ROM_FUNCTION(void, spawn_mist_particles_variable, (s32 count, s32 offset, f32 size), count, offset, size)
ROM_FUNCTION(void, set_camera_shake_from_point, (s16 shake, f32 x, f32 y, f32 z), shake, x, y, z)

static inline void obj_scale(Object *obj, f32 scale) {
    obj->header.gfx.scale[0] = obj->header.gfx.scale[1] = obj->header.gfx.scale[2] = scale;
}

// The rest
ROM_FUNCTION(void, play_sound, (s32 sound, const f32 *pos), sound, pos)
ROM_FUNCTION(s16, atan2s, (f32 y, f32 x), y, x)
ROM_FUNCTION(void, disable_time_stop, ())
ROM_FUNCTION(void, reset_dialog_render_state, ())
ROM_FUNCTION(void, change_area, (s32 index), index)
ROM_FUNCTION(void, warp_camera, (f32 x, f32 y, f32 z), x, y, z)
ROM_FUNCTION(void, initiate_warp, (s16 level, s16 area, s16 node, s32 arg), level, area, node, arg)
ROM_FUNCTION(void, play_transition, (s16 type, s16 time, u8 r, u8 g, u8 b), type, time, r, g, b)
ROM_FUNCTION(void, disable_warp_checkpoint, ())
/** Writing waits for the cartridge. In hacks made from source the game is stopped while it already
 * waits for the controllers, which answer in the same place: there it is left for later. */
void rom_save_later(s32 file);
bool rom_is_recompiled(void);
/** Which of the ones that a spawner of three Goombas made were already beaten, a bit for each. */
u32 rom_get_beaten(const struct Object *spawner);
static inline void save_file_do_save(s32 file) {
    if (rom_is_recompiled() && gMachine.callDepth == 0) {
        rom_save_later(file);
    } else {
        call_rom<void>(SYM_save_file_do_save, file);
    }
}
ROM_FUNCTION(u32, save_file_get_star_flags, (s32 file, s32 course), file, course)
ROM_FUNCTION(s32, save_file_get_course_coin_score, (s32 file, s32 course), file, course)
ROM_FUNCTION(s32, save_file_get_total_star_count, (s32 file, s32 first, s32 last), file, first, last)
ROM_FUNCTION(u32, save_file_get_flags, ())
ROM_FUNCTION(void, save_file_set_flags, (u32 flags), flags)
ROM_FUNCTION(void, save_file_clear_flags, (u32 flags), flags)
ROM_FUNCTION(void, save_file_set_star_flags, (s32 file, s32 course, u32 stars), file, course, stars)

static inline s16 get_dialog_id() {
    return gDialogID;
}

#define ROM_NODE_FUNCTION(name) \
    inline GraphNodeFunc FIELD_CONCAT(get_, name)() { return { gSymbols[SYM_##name] }; }
ROM_NODE_FUNCTION(geo_movtex_draw_nocolor)
ROM_NODE_FUNCTION(geo_movtex_draw_colored)
ROM_NODE_FUNCTION(geo_movtex_draw_colored_no_update)
ROM_NODE_FUNCTION(geo_movtex_draw_colored_2_no_update)
ROM_NODE_FUNCTION(geo_exec_flying_carpet_create)
ROM_NODE_FUNCTION(geo_exec_inside_castle_light)
ROM_NODE_FUNCTION(geo_painting_draw)
ROM_NODE_FUNCTION(geo_switch_area)
#define geo_movtex_draw_nocolor get_geo_movtex_draw_nocolor()
#define geo_movtex_draw_colored get_geo_movtex_draw_colored()
#define geo_movtex_draw_colored_no_update get_geo_movtex_draw_colored_no_update()
#define geo_movtex_draw_colored_2_no_update get_geo_movtex_draw_colored_2_no_update()
#define geo_exec_flying_carpet_create get_geo_exec_flying_carpet_create()
#define geo_exec_inside_castle_light get_geo_exec_inside_castle_light()
#define geo_painting_draw get_geo_painting_draw()
#define geo_switch_area get_geo_switch_area()

// Mathematics, which need not go through the ROM

static inline void *vec3f_copy(f32 *out, const f32 *in) {
    out[0] = in[0];
    out[1] = in[1];
    out[2] = in[2];
    return out;
}
static inline void *vec3f_set(f32 *out, f32 x, f32 y, f32 z) {
    out[0] = x;
    out[1] = y;
    out[2] = z;
    return out;
}
template <class V> static inline void vec3s_set(V &out, s16 x, s16 y, s16 z) {
    out[0] = x;
    out[1] = y;
    out[2] = z;
}
template <class V> static inline void vec3s_to_vec3f(f32 *out, const V &in) {
    vec3f_set(out, in[0], in[1], in[2]);
}
static inline f32 absf(f32 value) {
    return value < 0.0f ? -value : value;
}
void vec3f_normalize(f32 *v);
void vec3f_get_dist_and_angle(const f32 *from, const f32 *to, f32 *distance, s16 *pitch, s16 *yaw);
void vec3f_set_dist_and_angle(const f32 *from, f32 *to, f32 distance, s16 pitch, s16 yaw);
s32 approach_s32(s32 current, s32 target, s32 up, s32 down);
f32 approach_f32(f32 current, f32 target, f32 up, f32 down);
void mtxf_identity(Mat4 out);
void mtxf_copy(Mat4 out, const Mat4 in);
void mtxf_mul(Mat4 out, const Mat4 a, const Mat4 b);
void mtxf_scale_vec3f(Mat4 out, const Mat4 in, const f32 *scale);
void rotate_zxy_and_translate(Mat4 out, const f32 *translation, s16 pitch, s16 yaw, s16 roll);
template <class V> static inline void mtxf_rotate_zxy_and_translate(Mat4 out, const f32 *translation, const V &angles) {
    rotate_zxy_and_translate(out, translation, angles[0], angles[1], angles[2]);
}

// Drawing, in microcode.cpp

/** A command as the newest microcode of the game's time has it, whichever the ROM uses. */
Gfx rom_translate(const Gfx *&command, u32 &part);
void rom_read_matrix(const void *address, Mat4 out);
/** The bytes in the order the console has them; the copy is never freed. */
const u8 *rom_get_texture(const void *address, u32 size, u64 *hash);
void rom_forget_textures(void);
/** To be told of every command, for the palettes of the next one. */
void rom_watch_palette(const Gfx *command);
/** Makes a texture that has a palette one that has not. */
const u8 *rom_unpack_texture(struct SM64MeshMaterial *material, const void *address);

#endif
