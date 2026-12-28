// The functions of the game that take most of its time, run by this computer instead. Their
// results are the same to the last bit; SM64_ROM_CHECK in the environment has each one compared
// with what the ROM's own gives. Only for functions the hack did not change.

#include "recompiled.h"
#include "rom.h"

#define ARGUMENT(i) ((u32) gMachine.r[4 + (i)])

template <class T> static T *get_pointer(s32 i) {
    return (T *) from_guest(ARGUMENT(i));
}

static u32 get_stack(u32 offset) {
    return *(u32 *) from_guest((u32) gMachine.r[29] + offset);
}

static bool sChecking;
static u32 sChecks, sDifferences;

/** Runs a function that only writes size bytes at *out, and gives a result. */
template <class F> static void replace(const char *name, void *out, u32 size, F function) {
    if (!sChecking) {
        machine_return(function());
        return;
    }
    u8 before[64], mine[64];
    memcpy(before, out, size);
    const u32 result = function();
    memcpy(mine, out, size);
    memcpy(out, before, size);
    machine_run_original();
    sChecks++;
    if ((memcmp(mine, out, size) != 0 || result != (u32) gMachine.r[2]) && sDifferences++ < 20) {
        fprintf(stderr, "%s deu outro resultado (%08X, e nao %08X)\n", name, result, (u32) gMachine.r[2]);
    }
}

/** As above, when the result does not mean anything. */
template <class F> static void replace_void(const char *name, void *out, u32 size, F function) {
    replace(name, out, size, [&]() -> u32 {
        function();
        return sChecking ? (u32) gMachine.r[2] : 0;
    });
}

template <class F> static void replace_matrix(const char *name, F function) {
    Mat4 *out = get_pointer<Mat4>(0);
    if (!sChecking) {
        function(*out);
        machine_return(0);
        return;
    }
    Mat4 before, mine;
    memcpy(before, *out, sizeof(Mat4));
    function(*out);
    memcpy(mine, *out, sizeof(Mat4));
    memcpy(*out, before, sizeof(Mat4));
    machine_run_original();
    sChecks++;
    if (memcmp(mine, *out, sizeof(Mat4)) != 0 && sDifferences++ < 20) {
        fprintf(stderr, "%s deu outra matriz\n", name);
    }
}

static void fast_copy(void) {
    replace_matrix("mtxf_copy", [](Mat4 out) { mtxf_copy(out, *get_pointer<Mat4>(1)); });
}

static void fast_identity(void) {
    replace_matrix("mtxf_identity", [](Mat4 out) { mtxf_identity(out); });
}

static void fast_mul(void) {
    replace_matrix("mtxf_mul", [](Mat4 out) { mtxf_mul(out, *get_pointer<Mat4>(1), *get_pointer<Mat4>(2)); });
}

static void fast_scale(void) {
    replace_matrix("mtxf_scale_vec3f",
                   [](Mat4 out) { mtxf_scale_vec3f(out, *get_pointer<Mat4>(1), get_pointer<f32>(2)); });
}

static void fast_rotate_zxy(void) {
    replace_matrix("mtxf_rotate_zxy_and_translate", [](Mat4 out) {
        const Packed<s16> angle = { ARGUMENT(2) };
        rotate_zxy_and_translate(out, get_pointer<f32>(1), angle[0], angle[1], angle[2]);
    });
}

static void fast_rotate_xyz(void) {
    replace_matrix("mtxf_rotate_xyz_and_translate", [](Mat4 out) {
        const Packed<s16> angle = { ARGUMENT(2) };
        const f32 *b = get_pointer<f32>(1);
        const f32 sx = sins(angle[0]), cx = coss(angle[0]), sy = sins(angle[1]), cy = coss(angle[1]);
        const f32 sz = sins(angle[2]), cz = coss(angle[2]);
        const Mat4 result = {
            { cy * cz, cy * sz, -sy, 0.0f },
            { sx * sy * cz - cx * sz, sx * sy * sz + cx * cz, sx * cy, 0.0f },
            { cx * sy * cz + sx * sz, cx * sy * sz - sx * cz, cx * cy, 0.0f },
            { b[0], b[1], b[2], 1.0f },
        };
        mtxf_copy(out, result);
    });
}

static void fast_billboard(void) {
    replace_matrix("mtxf_billboard", [](Mat4 out) {
        const Mat4 &m = *get_pointer<Mat4>(1);
        const f32 *p = get_pointer<f32>(2);
        const s16 angle = ARGUMENT(3);
        const f32 sine = sins(angle), cosine = coss(angle);
        const Mat4 result = {
            { cosine, sine, 0.0f, 0.0f },
            { -sine, cosine, 0.0f, 0.0f },
            { 0.0f, 0.0f, 1.0f, 0.0f },
            { m[0][0] * p[0] + m[1][0] * p[1] + m[2][0] * p[2] + m[3][0],
              m[0][1] * p[0] + m[1][1] * p[1] + m[2][1] * p[2] + m[3][1],
              m[0][2] * p[0] + m[1][2] * p[1] + m[2][2] * p[2] + m[3][2], 1.0f },
        };
        mtxf_copy(out, result);
    });
}

/** The matrices the console draws with, which nobody reads here, or its caches, which are not here. */
static void do_nothing(void) {
    machine_return(0);
}

struct SurfaceNode {
    Ptr<SurfaceNode> next;
    Ptr<Surface> surface;
};

static void fast_find_floor_from_list(void) {
    replace("find_floor_from_list", from_guest(get_stack(0x10)), 4, []() -> u32 {
        const s32 x = ARGUMENT(1), y = ARGUMENT(2), z = ARGUMENT(3);
        const bool forCamera = gCheckingSurfaceCollisionsForCamera != 0;
        for (const SurfaceNode *node = get_pointer<SurfaceNode>(0); node != nullptr; node = node->next) {
            const Surface *surf = node->surface;
            const s32 x1 = surf->vertex1[0], z1 = surf->vertex1[2], x2 = surf->vertex2[0], z2 = surf->vertex2[2];
            if ((z1 - z) * (x2 - x1) - (x1 - x) * (z2 - z1) < 0) {
                continue;
            }
            const s32 x3 = surf->vertex3[0], z3 = surf->vertex3[2];
            if ((z2 - z) * (x3 - x2) - (x2 - x) * (z3 - z2) < 0 || (z3 - z) * (x1 - x3) - (x3 - x) * (z1 - z3) < 0) {
                continue;
            }
            if (forCamera ? (surf->flags & SURFACE_FLAG_NO_CAM_COLLISION) != 0 : surf->type == SURFACE_CAMERA_BOUNDARY) {
                continue;
            }
            const f32 nx = surf->normal.x, ny = surf->normal.y, nz = surf->normal.z;
            if (ny == 0.0f) {
                continue;
            }
            const f32 height = -(x * nx + nz * z + surf->originOffset) / ny;
            if (y - (height + -78.0f) < 0.0f) {
                continue;
            }
            *(f32 *) from_guest(get_stack(0x10)) = height;
            return to_guest(surf);
        }
        return 0;
    });
}

/** Unpacks a segment (MIO0). */
static void fast_decompress(void) {
    const Packed<u8> in = { ARGUMENT(0) }, out = { ARGUMENT(1) };
    const u32 *header = get_pointer<u32>(0);
    const u32 size = header[1];
    u32 pairs = header[2], literals = header[3], flags = 0x10;
    if (size == 0 || (ARGUMENT(1) & 0x1FFFFFFF) + (u64) size > RAM_SIZE) {
        machine_run_original();
        return;
    }
    u8 bits = 0;
    for (u32 at = 0, n = 0; at < size; n++) {
        bits = n % 8 == 0 ? (u8) in[flags++] : bits << 1;
        if (bits & 0x80) {
            out[at++] = (u8) in[literals++];
            continue;
        }
        const u32 pair = (u8) in[pairs] << 8 | (u8) in[pairs + 1];
        pairs += 2;
        // As the original, it goes on past the end if the last one does
        for (u32 left = (pair >> 12) + 3, from = at - (pair & 0xFFF) - 1; left > 0; left--) {
            out[at++] = (u8) out[from++];
        }
    }
    machine_return(0);
}

/** How many of the replacements were compared, and how many of those differed. */
extern "C" SM64_BRIDGE_API uint32_t sm64_rom_get_checks(uint32_t *differences) {
    *differences = sDifferences;
    return sChecks;
}

void rom_install_fast_functions(void) {
    static const struct {
        Symbol symbol;
        void (*function)(void);
    } functions[] = {
        { SYM_mtxf_copy, fast_copy },
        { SYM_mtxf_identity, fast_identity },
        { SYM_mtxf_mul, fast_mul },
        { SYM_mtxf_scale_vec3f, fast_scale },
        { SYM_mtxf_rotate_zxy_and_translate, fast_rotate_zxy },
        { SYM_mtxf_rotate_xyz_and_translate, fast_rotate_xyz },
        { SYM_mtxf_billboard, fast_billboard },
        { SYM_mtxf_to_mtx, do_nothing },
        { SYM_find_floor_from_list, fast_find_floor_from_list },
        { SYM_decompress, fast_decompress },
    };
    sChecking = getenv("SM64_ROM_CHECK") != NULL;
    sChecks = sDifferences = 0;
    if (getenv("SM64_ROM_SLOW") != NULL) {
        return;
    }
    for (const auto &entry : functions) {
        if (rom_is_unchanged(entry.symbol)) {
            machine_hook(gSymbols[entry.symbol], entry.function);
        }
    }
    if (rom_is_recompiled()) {
        for (const char *name : { "mtxf_to_mtx_fast", "mtxf_to_mtx", "osWritebackDCache", "osWritebackDCacheAll", "osInvalDCache", "osInvalICache" }) {
            const u32 at = recompiled_find_function(name);
            if (at != 0) {
                machine_hook(at, do_nothing);
            }
        }
    }
}
