// Free camera that orbits Mario, in the style of Super Mario Odyssey. The game's own
// camera keeps running underneath, untouched, and is shown again for cutscenes, first
// person and cannons; the classic mode never gets here.

#include <string.h>

#include <ultra64.h>
#include "sm64.h"

#include "engine/graph_node.h"
#include "engine/math_util.h"
#include "engine/surface_collision.h"
#include "game/area.h"
#include "game/camera.h"
#include "game/level_update.h"
#include "game/object_list_processor.h"
#include "level_table.h"

#include "headless_internal.h"

#define FOCUS_HEIGHT 120.0f
#define DISTANCE 1000.0f
#define BOSS_DISTANCE 1500.0f
#define MIN_DISTANCE 60.0f
#define WALL_GAP 40.0f     // how far from the walls the camera and its corners stay
#define MAX_JUMP_LAG 280.0f // how far Mario may jump before the camera follows him up
#define DEFAULT_PITCH 0x0A00
#define MIN_PITCH (-0x1400)
#define MAX_PITCH 0x3200
#define TELEPORT_DISTANCE 400.0f
#define BLEND_TICKS 10
#define MAX_BLEND_DISTANCE 2500.0f
#define MANUAL_TICKS 24    // how long the camera obeys only the player after being moved
#define TRAIL 0.35f        // how much it drags behind when Mario runs sideways

static SM64CameraControl sControl;

// The view of this tick, and the camera it was made for
static struct Camera *sOwner = NULL;
static Vec3f sPos, sFocus;

static bool sFree = false;  // orbiting; otherwise showing the game's view
static s16 sYaw, sPitch;    // of the camera, seen from Mario
static f32 sFocusY;
static f32 sReach;          // current distance, shorter near walls
static Vec3f sMarioPos;
static s32 sManual = 0;
static bool sCentering = false;

// What is left of the difference to the previous kind of view
static Vec3f sBlendPos, sBlendFocus;
static s32 sBlendLeft = 0;

int32_t sm64_bridge_set_camera(const SM64CameraControl *control) {
    if (control == NULL || control->mode < SM64_CAMERA_CLASSIC || control->mode > SM64_CAMERA_MODERN) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    sControl = *control;
    if (control->mode == SM64_CAMERA_CLASSIC) {
        sOwner = NULL;
        sFree = false;
    }
    return SM64_BRIDGE_OK;
}

bool modern_camera_is_free(void) {
    return sFree;
}

static s16 approach_angle(s16 current, s16 target, f32 rate) {
    return current + (s16) ((s16) (target - current) * rate);
}

static bool is_free_view(struct Camera *c) {
    return c->cutscene == 0 && c->mode != CAMERA_MODE_C_UP && c->mode != CAMERA_MODE_INSIDE_CANNON
           && gMarioState->marioObj != NULL && gMarioState->action != ACT_IN_CANNON
           && gMarioState->action != ACT_DISAPPEARED;
}

/** Actions steered from Mario's back, where the stick does not follow the camera. */
static f32 get_follow_rate(const struct MarioState *m) {
    switch (m->action) {
        case ACT_FLYING:
        case ACT_SHOT_FROM_CANNON:
        case ACT_FLYING_TRIPLE_JUMP:
            return 0.12f;
        case ACT_BUTT_SLIDE:
        case ACT_HOLD_BUTT_SLIDE:
        case ACT_STOMACH_SLIDE:
        case ACT_HOLD_STOMACH_SLIDE:
        case ACT_DIVE_SLIDE:
        case ACT_RIDING_SHELL_GROUND:
        case ACT_RIDING_SHELL_JUMP:
        case ACT_RIDING_SHELL_FALL:
            return m->forwardVel > 16.0f ? 0.07f : 0.0f;
        case ACT_RIDING_HOOT:
            return 0.08f;
    }
    return (m->action & ACT_GROUP_MASK) == ACT_GROUP_SUBMERGED && m->forwardVel > 6.0f ? 0.05f : 0.0f;
}

/** How far along dir, from 0 to 1, a ray from origin gets before touching something. */
static f32 cast_ray(Vec3f origin, const Vec3f dir) {
    // find_surface_on_ray() may skip the last grid cell, so look further and ignore the excess
    const f32 excess = 1.5f;
    struct Surface *surface;
    Vec3f longer, hit;
    vec3f_set(longer, dir[0] * excess, dir[1] * excess, dir[2] * excess);
    find_surface_on_ray(origin, longer, &surface, hit);
    if (surface == NULL) {
        return 1.0f;
    }
    const f32 dx = hit[0] - origin[0], dy = hit[1] - origin[1], dz = hit[2] - origin[2];
    const f32 length = sqrtf(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
    const f32 reached = sqrtf(dx * dx + dy * dy + dz * dz) / length;
    return reached < 1.0f ? reached : 1.0f;
}

/** Distance the camera can keep from Mario in the current direction. */
static f32 get_clear_distance(Vec3f origin, f32 wanted) {
    Vec3f end;
    vec3f_set_dist_and_angle(origin, end, wanted + WALL_GAP, sPitch, sYaw);
    f32 clear = 1.0f;
    const s16 savedFlag = gCheckingSurfaceCollisionsForCamera;
    gCheckingSurfaceCollisionsForCamera = TRUE;
    for (s32 i = 0; i < 5; i++) {
        // The center and the four corners of what the lens needs
        const f32 side = i == 0 ? 0.0f : (i & 1) ? WALL_GAP : -WALL_GAP;
        const f32 up = i == 0 ? 0.0f : i > 2 ? WALL_GAP : -WALL_GAP;
        Vec3f dir;
        vec3f_set(dir, end[0] - origin[0] + coss(sYaw) * side, end[1] - origin[1] + up,
                  end[2] - origin[2] - sins(sYaw) * side);
        const f32 reached = cast_ray(origin, dir);
        clear = reached < clear ? reached : clear;
    }
    gCheckingSurfaceCollisionsForCamera = savedFlag;
    const f32 distance = clear * (wanted + WALL_GAP) - WALL_GAP;
    return distance > MIN_DISTANCE ? distance : MIN_DISTANCE;
}

static f32 get_wanted_distance(void) {
    f32 distance = DISTANCE;
    if (gCurrLevelNum == LEVEL_BOWSER_1 || gCurrLevelNum == LEVEL_BOWSER_2 || gCurrLevelNum == LEVEL_BOWSER_3) {
        distance = BOSS_DISTANCE;
    }
    // Closer to the ground when looking up, further away when looking from above
    if (sPitch < DEFAULT_PITCH) {
        return distance * (1.0f - 0.45f * (DEFAULT_PITCH - sPitch) / (f32) (DEFAULT_PITCH - MIN_PITCH));
    }
    return distance * (1.0f + 0.3f * (sPitch - DEFAULT_PITCH) / (f32) (MAX_PITCH - DEFAULT_PITCH));
}

static void update_angles(const struct MarioState *m) {
    const f32 follow = get_follow_rate(m);
    const s16 behind = m->faceAngle[1] + 0x8000;
    if (sControl.yaw != 0 || sControl.pitch != 0) {
        sManual = MANUAL_TICKS;
        sCentering = false;
    } else if (sManual > 0) {
        sManual--;
    }
    if (sControl.recenter) {
        sCentering = true;
    }
    // Looking to the right takes the camera to the left of Mario
    sYaw -= sControl.yaw;
    s32 pitch = sPitch - sControl.pitch;

    if (sCentering) {
        sYaw = approach_angle(sYaw, behind, 0.3f);
        pitch = approach_angle(pitch, DEFAULT_PITCH, 0.3f);
        sCentering = ABS((s16) (behind - sYaw)) > 0x100;
    } else if (sManual == 0 && follow > 0.0f) {
        sYaw = approach_angle(sYaw, behind, follow);
        if (follow > 0.1f) {
            pitch = approach_angle(pitch, DEFAULT_PITCH - m->faceAngle[0] * 3 / 4, 0.08f);
        }
    } else if (sManual == 0 && m->forwardVel > 4.0f && !(m->action & ACT_FLAG_ON_POLE)) {
        // As if pulled by a loose rope
        const f32 dx = sMarioPos[0] + sins(sYaw) * DISTANCE - m->pos[0];
        const f32 dz = sMarioPos[2] + coss(sYaw) * DISTANCE - m->pos[2];
        sYaw = approach_angle(sYaw, atan2s(dz, dx), TRAIL);
    }
    sPitch = pitch < MIN_PITCH ? MIN_PITCH : pitch > MAX_PITCH ? MAX_PITCH : pitch;
}

/** Jumps do not shake the camera: it only goes up when Mario lands, or goes too high. */
static void update_focus_height(const struct MarioState *m) {
    const bool rising = (m->action & ACT_FLAG_AIR) && get_follow_rate(m) == 0.0f && m->pos[1] > sFocusY;
    f32 target = m->pos[1];
    if (rising) {
        target = m->pos[1] - sFocusY > MAX_JUMP_LAG ? m->pos[1] - MAX_JUMP_LAG : sFocusY;
    }
    sFocusY += (target - sFocusY) * 0.25f;
    if (m->pos[1] - sFocusY > MAX_JUMP_LAG + 100.0f) {
        sFocusY = m->pos[1] - MAX_JUMP_LAG - 100.0f;
    } else if (sFocusY - m->pos[1] > MAX_JUMP_LAG) {
        sFocusY = m->pos[1] + MAX_JUMP_LAG;
    }
}

static void start_blend(const Vec3f pos, const Vec3f focus) {
    f32 distance = 0.0f;
    for (s32 i = 0; i < 3; i++) {
        sBlendPos[i] = sPos[i] - pos[i];
        sBlendFocus[i] = sFocus[i] - focus[i];
        distance += sBlendPos[i] * sBlendPos[i];
    }
    sBlendLeft = distance < MAX_BLEND_DISTANCE * MAX_BLEND_DISTANCE ? BLEND_TICKS : 0;
}

void headless_update_camera(struct Camera *c, s32 justCreated) {
    if (sControl.mode != SM64_CAMERA_MODERN || gMarioState == NULL) {
        return;
    }
    struct MarioState *m = gMarioState;
    const bool wasFree = sFree;
    const bool cut = justCreated || sOwner == NULL;
    if (cut) {
        vec3f_copy(sPos, gLakituState.pos);
        vec3f_copy(sFocus, gLakituState.focus);
        sBlendLeft = 0;
        sFocusY = m->pos[1];
        vec3f_copy(sMarioPos, m->pos);
    }
    sOwner = c;
    sFree = is_free_view(c);

    // The endless stairs and other places that move Mario without a fade
    const f32 moved[3] = { m->pos[0] - sMarioPos[0], m->pos[1] - sMarioPos[1], m->pos[2] - sMarioPos[2] };
    if (moved[0] * moved[0] + moved[1] * moved[1] + moved[2] * moved[2] > TELEPORT_DISTANCE * TELEPORT_DISTANCE) {
        sFocusY += moved[1];
        vec3f_copy(sMarioPos, m->pos);
    }

    Vec3f pos, focus;
    if (sFree) {
        if (justCreated) {
            sYaw = m->faceAngle[1] + 0x8000;
            sPitch = DEFAULT_PITCH;
            sReach = DISTANCE;
            sManual = 0;
            sCentering = false;
        } else if (!wasFree) {
            // Goes on from wherever the game's camera was
            Vec3f from;
            s16 pitch;
            vec3f_set(from, m->pos[0], m->pos[1] + FOCUS_HEIGHT, m->pos[2]);
            vec3f_get_dist_and_angle(from, sPos, &sReach, &pitch, &sYaw);
            sReach = sReach > DISTANCE ? DISTANCE : sReach < MIN_DISTANCE ? MIN_DISTANCE : sReach;
            sPitch = pitch < 0 ? DEFAULT_PITCH : pitch > DEFAULT_PITCH * 2 ? DEFAULT_PITCH * 2 : pitch;
            sFocusY = m->pos[1];
        }
        update_angles(m);
        update_focus_height(m);

        // The walls are looked for from Mario, who is never inside one
        Vec3f origin;
        vec3f_set(origin, m->pos[0], m->pos[1] + FOCUS_HEIGHT, m->pos[2]);
        const f32 wanted = get_wanted_distance();
        const f32 clear = get_clear_distance(origin, wanted);
        sReach = clear < sReach ? clear : sReach + (clear - sReach) * 0.15f;
        // Up against a wall, the late height could still cross the floor or the ceiling
        const f32 lag = (sFocusY - m->pos[1]) * (sReach / wanted);
        vec3f_copy(focus, origin);
        vec3f_set_dist_and_angle(origin, pos, sReach, sPitch, sYaw);
        focus[1] += lag;
        pos[1] += lag;
    } else {
        vec3f_copy(pos, gLakituState.pos);
        vec3f_copy(focus, gLakituState.focus);
        sManual = 0;
    }

    if (!cut && sFree != wasFree) {
        start_blend(pos, focus);
    }
    if (sBlendLeft > 0) {
        const f32 t = (f32) (--sBlendLeft) / BLEND_TICKS;
        const f32 weight = t * t * (3.0f - 2.0f * t);
        for (s32 i = 0; i < 3; i++) {
            pos[i] += sBlendPos[i] * weight;
            focus[i] += sBlendFocus[i] * weight;
        }
    }
    vec3f_copy(sPos, pos);
    vec3f_copy(sFocus, focus);
    vec3f_copy(sMarioPos, m->pos);
    if (sFree) {
        // Where the stick points to; the game's camera reloads its own value every tick
        c->yaw = sYaw;
    }
}

void headless_place_camera(struct GraphNodeCamera *node) {
    if (sOwner != NULL && node->config.camera == sOwner) {
        vec3f_copy(node->pos, sPos);
        vec3f_copy(node->focus, sFocus);
    }
}
