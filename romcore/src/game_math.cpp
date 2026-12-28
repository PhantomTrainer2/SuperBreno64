// The game's mathematics, for the sources that run outside of the ROM.

#include "rom.h"

void vec3f_normalize(f32 *v) {
    const f32 inverse = 1.0f / sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    v[0] *= inverse;
    v[1] *= inverse;
    v[2] *= inverse;
}

void vec3f_get_dist_and_angle(const f32 *from, const f32 *to, f32 *distance, s16 *pitch, s16 *yaw) {
    const f32 x = to[0] - from[0], y = to[1] - from[1], z = to[2] - from[2];
    *distance = sqrtf(x * x + y * y + z * z);
    *pitch = atan2s(sqrtf(x * x + z * z), y);
    *yaw = atan2s(z, x);
}

void vec3f_set_dist_and_angle(const f32 *from, f32 *to, f32 distance, s16 pitch, s16 yaw) {
    to[0] = from[0] + distance * coss(pitch) * sins(yaw);
    to[1] = from[1] + distance * sins(pitch);
    to[2] = from[2] + distance * coss(pitch) * coss(yaw);
}

s32 approach_s32(s32 current, s32 target, s32 up, s32 down) {
    if (current < target) {
        return current + up > target ? target : current + up;
    }
    return current - down < target ? target : current - down;
}

f32 approach_f32(f32 current, f32 target, f32 up, f32 down) {
    if (current < target) {
        return current + up > target ? target : current + up;
    }
    return current - down < target ? target : current - down;
}

void mtxf_copy(Mat4 out, const Mat4 in) {
    memmove(out, in, sizeof(Mat4));
}

void mtxf_identity(Mat4 out) {
    for (s32 i = 0; i < 16; i++) {
        out[i / 4][i % 4] = i % 5 == 0;
    }
}

void mtxf_mul(Mat4 out, const Mat4 a, const Mat4 b) {
    Mat4 result;
    for (s32 row = 0; row < 4; row++) {
        for (s32 column = 0; column < 3; column++) {
            result[row][column] = a[row][0] * b[0][column] + a[row][1] * b[1][column] + a[row][2] * b[2][column];
            if (row == 3) {
                result[row][column] += b[3][column];
            }
        }
        result[row][3] = row == 3;
    }
    mtxf_copy(out, result);
}

void mtxf_scale_vec3f(Mat4 out, const Mat4 in, const f32 *scale) {
    for (s32 i = 0; i < 4; i++) {
        for (s32 row = 0; row < 3; row++) {
            out[row][i] = in[row][i] * scale[row];
        }
        out[3][i] = in[3][i];
    }
}

void rotate_zxy_and_translate(Mat4 out, const f32 *translation, s16 pitch, s16 yaw, s16 roll) {
    const f32 sx = sins(pitch), cx = coss(pitch), sy = sins(yaw), cy = coss(yaw), sz = sins(roll), cz = coss(roll);
    const Mat4 result = {
        { cy * cz + sx * sy * sz, cx * sz, -sy * cz + sx * cy * sz, 0.0f },
        { -cy * sz + sx * sy * cz, cx * cz, sy * sz + sx * cy * cz, 0.0f },
        { cx * sy, -sx, cx * cy, 0.0f },
        { translation[0], translation[1], translation[2], 1.0f },
    };
    mtxf_copy(out, result);
}

/** The first surface that a segment goes through, from its front. The console's game has no such function. */
void find_surface_on_ray(Vec3f origin, Vec3f direction, Surface **out, Vec3f hit) {
    const s32 count = ROM_WORD(s32, gSurfacesAllocated);
    const bool forCamera = gCheckingSurfaceCollisionsForCamera != 0;
    const f32 end = origin[1] + direction[1];
    const f32 top = end > origin[1] ? end : origin[1], bottom = end > origin[1] ? origin[1] : end;
    f32 best = 1.0f;

    *out = nullptr;
    vec3f_set(hit, origin[0] + direction[0], origin[1] + direction[1], origin[2] + direction[2]);
    for (s32 i = 0; i < count; i++) {
        const Surface *surface = rom_get_surface(i);
        if (surface == nullptr) {
            continue;
        }
        const Normal &n = surface->normal;
        const f32 facing = n.x * direction[0] + n.y * direction[1] + n.z * direction[2];
        if (facing >= -1e-4f || (forCamera && (surface->flags & SURFACE_FLAG_NO_CAM_COLLISION))) {
            continue;
        }
        const f32 at = -(n.x * origin[0] + n.y * origin[1] + n.z * origin[2] + surface->originOffset) / facing;
        if (at < 0.0f || at > best) {
            continue;
        }
        const f32 point[3] = { origin[0] + direction[0] * at, origin[1] + direction[1] * at, origin[2] + direction[2] * at };
        const f32 corners[3][3] = {
            { (f32) surface->vertex1[0], (f32) surface->vertex1[1], (f32) surface->vertex1[2] },
            { (f32) surface->vertex2[0], (f32) surface->vertex2[1], (f32) surface->vertex2[2] },
            { (f32) surface->vertex3[0], (f32) surface->vertex3[1], (f32) surface->vertex3[2] },
        };
        if ((corners[0][1] > top && corners[1][1] > top && corners[2][1] > top)
            || (corners[0][1] < bottom && corners[1][1] < bottom && corners[2][1] < bottom)) {
            continue;
        }
        bool inside = true;
        for (s32 c = 0; c < 3 && inside; c++) {
            const f32 *a = corners[c], *b = corners[(c + 1) % 3];
            const f32 edge[3] = { b[0] - a[0], b[1] - a[1], b[2] - a[2] };
            const f32 to[3] = { point[0] - a[0], point[1] - a[1], point[2] - a[2] };
            inside = (edge[1] * to[2] - edge[2] * to[1]) * n.x + (edge[2] * to[0] - edge[0] * to[2]) * n.y
                     + (edge[0] * to[1] - edge[1] * to[0]) * n.z >= 0.0f;
        }
        if (inside) {
            best = at;
            *out = (Surface *) surface;
            vec3f_copy(hit, point);
        }
    }
}
