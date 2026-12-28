// What Luigi, Peach and Yoshi do that Mario does not, in the air: Luigi jumps higher and comes
// down slowly, Peach floats and Yoshi flutters. Mario never gets here.

#include <string.h>

#include "characters.h"

#include "audio/external.h"
#include "engine/math_util.h"
#include "game/area.h"
#include "game/interaction.h"
#include "game/level_update.h"
#include "game/mario.h"
#include "game/object_list_processor.h"
#include "headless_hooks.h"

#define LUIGI_JUMP 1.04f
#define LUIGI_HIGH_JUMP 1.06f
#define LUIGI_LIFT 0.6f // out of a gravity of 4
#define LUIGI_FASTEST_FALL -60.0f
// The modern jumps hold on to their first speed, where the gravity makes no difference
#define LUIGI_MODERN_JUMP 1.12f
#define LUIGI_MODERN_LOW_JUMP 1.08f
#define LUIGI_MODERN_GRAVITY 0.8f
// From the top of a jump on, he hangs in the air. The high flips are slow enough already
#define LUIGI_HANG_SPEED 14.0f
#define LUIGI_HANG_LIFT 2.0f
#define LUIGI_HANG_GRAVITY 2.0f

#define FLOAT_TICKS 45
#define FLOAT_BRAKE 12.0f // how fast a fall stops

#define FLUTTER_TICKS 28
#define FLUTTER_BRAKE 14.0f
#define FLUTTER_START_SPEED -14.0f
#define FLUTTER_ACCEL 1.25f

#define VOICE_BANK 2
// What Peach says in the scenes, among the voices of Mario
#define PEACH_LETTER 0x28
#define PEACH_FIRST 0x38
#define PEACH_LAST 0x3F
#define MAX_VOICES 4

static s32 sCharacter = SM64_CHARACTER_MARIO;
static bool sOwnVoice;
static u32 sVoices[MAX_VOICES]; // not taken yet
static s32 sVoiceCount;
static s32 sAbility = SM64_ABILITY_NONE;
static s32 sTimer;
static bool sUsed; // once per jump

int32_t sm64_bridge_set_character(int32_t character) {
    if (character < SM64_CHARACTER_MARIO || character > SM64_CHARACTER_YOSHI) {
        return SM64_BRIDGE_ERR_INVALID_ARG;
    }
    if (character != sCharacter) {
        sCharacter = character;
        characters_reset();
        if (gMarioObject != NULL) {
            cappy_reset(); // It is not the same cap
        }
    }
    return SM64_BRIDGE_OK;
}

int32_t sm64_bridge_set_own_voice(int32_t own) {
    sOwnVoice = own != 0;
    if (!sOwnVoice) {
        sVoiceCount = 0;
    }
    return SM64_BRIDGE_OK;
}

uint32_t sm64_bridge_take_voice(void) {
    if (sVoiceCount == 0) {
        return 0;
    }
    const u32 voice = sVoices[0];
    sVoiceCount--;
    memmove(sVoices, sVoices + 1, sVoiceCount * sizeof(sVoices[0]));
    return voice;
}

void characters_say(u32 voice) {
    if (sOwnVoice && sVoiceCount < MAX_VOICES) {
        sVoices[sVoiceCount++] = voice;
    }
}

s32 headless_replace_voice(s32 soundBits) {
    const u32 bits = (u32) soundBits;
    const u32 id = (bits & SOUNDARGS_MASK_SOUNDID) >> SOUNDARGS_SHIFT_SOUNDID;
    if (!sOwnVoice || (bits & SOUNDARGS_MASK_BANK) >> SOUNDARGS_SHIFT_BANK != VOICE_BANK || id == PEACH_LETTER
        || (id >= PEACH_FIRST && id <= PEACH_LAST)) {
        return false;
    }
    characters_say(bits);
    return true;
}

void characters_reset(void) {
    sAbility = SM64_ABILITY_NONE;
    sTimer = 0;
    sUsed = false;
}

bool characters_has_tongue(void) {
    return sCharacter == SM64_CHARACTER_YOSHI;
}

bool characters_can_throw(const struct MarioState *m) {
    return characters_has_tongue() || (m->flags & MARIO_CAP_ON_HEAD);
}

s32 characters_get_ability(void) {
    return sAbility;
}

static bool is_jump(u32 action) {
    switch (action) {
        case ACT_JUMP:
        case ACT_DOUBLE_JUMP:
        case ACT_TRIPLE_JUMP:
        case ACT_SPECIAL_TRIPLE_JUMP:
        case ACT_BACKFLIP:
        case ACT_SIDE_FLIP:
        case ACT_LONG_JUMP:
        case ACT_STEEP_JUMP:
        case ACT_WALL_KICK_AIR:
        case ACT_TOP_OF_POLE_JUMP:
        case ACT_HOLD_JUMP:
        case ACT_GROUND_POUND_JUMP:
        case ACT_SPIN_JUMP:
        case ACT_CAP_BOUNCE:
            return true;
    }
    return false;
}

/** Whether Mario is just moving through the air, and not diving, hurt or doing something else. */
static bool is_airborne(u32 action) {
    return is_jump(action) || action == ACT_FREEFALL || action == ACT_HOLD_FREEFALL;
}

static void end_ability(void) {
    if (sAbility != SM64_ABILITY_NONE) {
        sAbility = SM64_ABILITY_NONE;
        sUsed = true;
    }
}

void characters_before_actions(struct MarioState *m) {
    if ((m->action & ACT_GROUP_MASK) != ACT_GROUP_AIRBORNE) {
        characters_reset();
    } else if (!is_airborne(m->action)) {
        end_ability();
    }
}

static bool is_high_flip(u32 action) {
    return action == ACT_SIDE_FLIP || action == ACT_BACKFLIP;
}

void characters_start_action(struct MarioState *m, u32 action) {
    if (sCharacter == SM64_CHARACTER_LUIGI && is_jump(action) && m->vel[1] > 0.0f) {
        const f32 modern = is_high_flip(action) ? LUIGI_MODERN_JUMP : LUIGI_MODERN_LOW_JUMP;
        const f32 classic = is_high_flip(action) ? LUIGI_HIGH_JUMP : LUIGI_JUMP;
        m->vel[1] *= modern_moves_enabled() ? modern : classic;
    }
}

static f32 approach(f32 value, f32 target, f32 step) {
    return value < target ? MIN(value + step, target) : MAX(value - step, target);
}

static void hover(struct MarioState *m) {
    const bool peach = sCharacter == SM64_CHARACTER_PEACH;
    if (sAbility == SM64_ABILITY_NONE) {
        sAbility = peach ? SM64_ABILITY_FLOAT : SM64_ABILITY_FLUTTER;
        sTimer = 0;
        if (!peach) {
            characters_say(SM64_VOICE_FLUTTER);
        }
    }
    if (peach) {
        m->vel[1] = approach(m->vel[1], sins(sTimer * 0x0B60), FLOAT_BRAKE);
        if (sTimer % 8 == 0) {
            play_sound(SOUND_ACTION_SPIN, m->marioObj->header.gfx.cameraToObject);
        }
    } else {
        m->vel[1] = approach(m->vel[1], FLUTTER_START_SPEED + FLUTTER_ACCEL * sTimer, FLUTTER_BRAKE);
        if (sTimer % 6 == 0) {
            play_sound(SOUND_ACTION_SIDE_FLIP_UNK, m->marioObj->header.gfx.cameraToObject);
        }
    }
    m->peakHeight = m->pos[1]; // The fall starts over from here
    if (++sTimer >= (peach ? FLOAT_TICKS : FLUTTER_TICKS)) {
        end_ability();
    }
}

bool characters_apply_gravity(struct MarioState *m, f32 gravity, f32 maxFallSpeed) {
    const bool holding = (m->input & INPUT_A_DOWN) != 0;
    if (sCharacter == SM64_CHARACTER_MARIO || !is_airborne(m->action)) {
        return false;
    }
    if (sCharacter == SM64_CHARACTER_LUIGI) {
        const bool hanging = m->vel[1] < LUIGI_HANG_SPEED && !is_high_flip(m->action);
        if (maxFallSpeed != 0.0f) {
            gravity *= LUIGI_MODERN_GRAVITY;
            if (hanging) {
                gravity = MIN(gravity, LUIGI_HANG_GRAVITY);
            }
            m->vel[1] = MAX(m->vel[1] - gravity, -maxFallSpeed * LUIGI_MODERN_GRAVITY);
            return true;
        }
        // The game's own comes next, whatever it is: a hack may have changed it. Letting go of A
        // cuts his jumps short like Mario's, and the wing cap glides the same
        const bool cut = !holding && m->vel[1] > 20.0f && (m->action & ACT_FLAG_CONTROL_JUMP_HEIGHT);
        const bool gliding = (m->flags & MARIO_WING_CAP) && m->vel[1] < 0.0f && holding;
        if (!cut && !gliding) {
            const f32 lift = m->action == ACT_LONG_JUMP ? 0.5f * LUIGI_LIFT : hanging ? LUIGI_HANG_LIFT : LUIGI_LIFT;
            m->vel[1] = MAX(m->vel[1] + lift, LUIGI_FASTEST_FALL);
        }
        return false;
    }
    const bool active = sAbility != SM64_ABILITY_NONE;
    if (holding && !sUsed && (active || m->vel[1] <= 0.0f)) {
        hover(m);
        return true;
    }
    if (active) {
        end_ability();
    }
    return false;
}
