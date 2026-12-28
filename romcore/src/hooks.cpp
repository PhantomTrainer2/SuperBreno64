// Where the game built from sm64ex calls headless_*(), the ROM is stopped to make the same calls.
// tools/patches/sm64ex_headless.patch has the other side of each of these.

#include <vector>

#include "recompiled.h"
#include "headless_internal.h"

#define ARGUMENT(i) ((u32) gMachine.r[4 + (i)])
#define RESULT ((u32) gMachine.r[2])

template <class T> static T *get_pointer(s32 i) {
    return (T *) from_guest(ARGUMENT(i));
}

static f32 get_real(u32 word) {
    f32 value;
    memcpy(&value, &word, 4);
    return value;
}

static u32 get_stack(u32 offset) {
    return *(u32 *) from_guest((u32) gMachine.r[29] + offset);
}

static void on_game_loop(void) {
    gMachine.paused = true;
}

// Level scripts

#define LEVEL_SCRIPT_RUNNING 1
#define LEVEL_INTRO_DONE 100
#define SEGMENT_LEVEL_SCRIPTS 0x15
enum { RESULT_ENDING = -1, RESULT_QUIT = -2, RESULT_GAME_OVER = -3 }; // of level_main_scripts_entry

#define sCurrentCmd ROM_WORD(Ptr<const u32>, sCurrentCmd)
#define sRegister ROM_SMALL(s32, sRegister)
#define sScriptStatus ROM_SMALL(s16, sScriptStatus)

static bool sPastIntro;
// "Game over" without the title screen: back to the castle with new lives. The last command is
// the one that loaded the levels
static u32 sGameOverScript[] = {
    0x1B040000, 0x1C040000, 0x04040001, 0x13040000 | LEVEL_CASTLE_GROUNDS, 0, 0, 0, 0,
};

bool rom_is_past_intro(void) {
    return sPastIntro;
}

/** The names of a ROM made from source are written before it is put together for the last time,
 *  which may still move the code of the menus a little. */
static bool is_function(u32 address, Symbol symbol) {
    const u32 slack = rom_is_recompiled() ? 0x20 : 0;
    return has_symbol(symbol) && address + slack >= gSymbols[symbol] && address <= gSymbols[symbol] + slack;
}

/** What the script takes for the choice of file after the title: the first value it asks about. */
static s32 get_intro_answer(const u32 *command) {
    if (!rom_is_recompiled()) {
        return LEVEL_INTRO_DONE;
    }
    if (command[0] >> 24 == 0x11) { // called only once, not until it answers
        return 0;
    }
    for (s32 i = 0; i < 16; i++) {
        command += ((command[0] >> 16) & 0xFF) / 4;
        if (command[0] >> 16 == 0x0C0C && (command[0] >> 8 & 0xFF) == 2) { // JUMP_IF equal
            return command[1];
        }
    }
    return LEVEL_INTRO_DONE;
}

// In hacks made from source, only the triangles that move are all together
static std::vector<u32> sStaticSurfaces;
static bool sHasStaticSurfaces;

static void on_load_terrain(void) {
    sStaticSurfaces.clear();
}

static void on_add_surface(void) {
    if (ARGUMENT(1) == 0) {
        sStaticSurfaces.push_back((u32) gMachine.r[4]);
    }
}

const Surface *rom_get_surface(s32 i) {
    if (!sHasStaticSurfaces) {
        return &((const Surface *) sSurfacePool)[i];
    }
    const s32 fixed = gNumStaticSurfaces;
    if (i < fixed) {
        return i < (s32) sStaticSurfaces.size() ? (const Surface *) from_guest(sStaticSurfaces[i]) : nullptr;
    }
    return &((const Surface *) sSurfacePool)[i - fixed];
}

static s32 sFileToSave; // plus 1

void rom_save_later(s32 file) {
    sFileToSave = file + 1;
}

/** Answers for the screens the program has in the place of the game's. */
static void on_level_call(void) {
    if (sFileToSave != 0) {
        const s32 file = sFileToSave - 1;
        sFileToSave = 0;
        call_rom<void>(SYM_save_file_do_save, file);
    }
    const u32 *command = sCurrentCmd;
    const u32 function = command[1];
    s32 answer;
    if (rom_skips_intro() && is_function(function, SYM_lvl_intro_update)) {
        answer = get_intro_answer(command);
    } else if (rom_skips_intro() && is_function(function, SYM_lvl_update_obj_and_load_file_selected)) {
        answer = 1;
    } else if (is_function(function, SYM_lvl_update_obj_and_load_act_button_actions) && headless_get_forced_act() != 0) {
        answer = gDialogCourseActNum = headless_get_forced_act();
    } else {
        return;
    }
    sRegister = answer;
    sScriptStatus = LEVEL_SCRIPT_RUNNING;
    sCurrentCmd = command + ((command[0] >> 16) & 0xFF) / 4;
    machine_return(0);
}

static void on_level_exit_and_execute(void) {
    const u32 *command = sCurrentCmd;
    if ((command[0] & 0xFFFF) == SEGMENT_LEVEL_SCRIPTS) {
        memcpy(sGameOverScript + 4, command, 16);
        sPastIntro = true;
    } else if (rom_skips_intro() && sPastIntro) {
        if (sRegister == RESULT_ENDING || sRegister == RESULT_QUIT) {
            headless_abort(SM64_BRIDGE_ERR_EXIT_REQUESTED, "the game requested to exit");
        }
        if (sRegister == RESULT_GAME_OVER) {
            sCurrentCmd = sGameOverScript;
            sScriptStatus = LEVEL_SCRIPT_RUNNING;
            machine_return(0);
        }
    }
}

static void on_level_init(void) {
    // The models of the previous level are gone, but the table still points to them
    Ptr<GraphNode> *nodes = gLoadedGraphNodes;
    const u32 free = ROM_WORD(u32, sPoolListHeadL);
    for (s32 i = 0; i < 256; i++) {
        if (nodes[i].address >= free) {
            nodes[i].address = 0;
        }
    }
}

static void on_initiate_warp(void) {
    s16 level = ARGUMENT(0), area = ARGUMENT(1), node = ARGUMENT(2);
    if (headless_lock_warp(&level, &area, &node)) {
        disable_warp_checkpoint();
        gSavedCourseNum = COURSE_NONE;
        sWarpDest.type = 1; // WARP_TYPE_CHANGE_LEVEL
        sWarpDest.levelNum = level;
        sWarpDest.areaIdx = area;
        sWarpDest.nodeId = node;
        sWarpDest.arg = 0;
        machine_return(0);
        return;
    }
    gMachine.r[4] = (s64) level;
    gMachine.r[5] = (s64) area;
    gMachine.r[6] = (s64) node;
}

static void on_play_mode_normal_warp(void) {
    s16 warp[3];
    if (!has_symbol(SYM_play_mode_normal_warp)) { // it is on the function that comes before
        machine_run_original();
    }
    if (sWarpDest.type == 0 && headless_take_warp(warp)) {
        initiate_warp(warp[0], warp[1], warp[2], 0);
        play_transition(WARP_TRANSITION_FADE_INTO_COLOR, 8, 0, 0, 0);
        call_rom<void>(SYM_level_set_transition, 10, gSymbols[SYM_basic_update]);
    }
}

// A hack may not have the area or the entry of the original's levels, which is where the menus
// and the other players' games send Mario. The game would read whatever is at address 0

// The original has 8, and what comes after them is empty
#define AREA_COUNT (rom_is_recompiled() ? 8 : 32)

static bool has_entries(const Area &area) {
    return area.unk04 != NULL && area.objectSpawnInfos != NULL && area.warpNodes != NULL;
}

static void on_warp_level(void) {
    if (sWarpDest.areaIdx < AREA_COUNT && has_entries(gAreaData[sWarpDest.areaIdx])) {
        return;
    }
    for (s32 i = 0; i < AREA_COUNT; i++) {
        if (has_entries(gAreaData[i])) {
            sWarpDest.areaIdx = i;
            return;
        }
    }
}

const ObjectWarpNode *rom_get_next_warp(const ObjectWarpNode *warp) {
    static bool sHasNoObject = false;
    const u32 *words = (const u32 *) warp;
    const u32 pool = to_guest(gObjectPool);
    const bool isObject = words[1] >= pool && words[1] < pool + OBJECT_POOL_CAPACITY * sizeof(Object);
    if (words[1] != 0) {
        sHasNoObject = !isObject;
    }
    const Ptr<ObjectWarpNode> next = { words[sHasNoObject ? 1 : 2] };
    return next;
}

/** Some hacks do not keep the object in the node, but look for where Mario comes out each time. */
static void find_warp_object(void) {
    const u32 getType = recompiled_find_function("get_mario_spawn_type");
    s32 other = -1;
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY && getType != 0; i++) {
        Object *object = &gObjectPool[i];
        const u32 pointer = to_guest(object);
        if (object->activeFlags == ACTIVE_FLAG_DEACTIVATED || machine_call(getType, 1, &pointer, 0, NULL) == 0) {
            continue;
        }
        const s32 id = (object->oBehParams >> 16) & 0xFF;
        if (id == sWarpDest.nodeId) {
            return;
        }
        if (other < 0) {
            other = id;
        }
    }
    if (other >= 0) {
        sWarpDest.nodeId = other;
    }
}

/** The original keeps them in oBehParams, but HackerSM64 has a byte only for them. The function of
 * the spawner, which its script calls, tells which one it is: the only byte it reads. */
u32 rom_get_beaten(const Object *spawner) {
    enum { SCRIPT_WORDS = 16, FUNCTION_WORDS = 48, CALL_NATIVE = 0x0C, OP_LBU = 0x24, OP_JR_RA = 0x03E00008 };
    const u32 script = to_guest(spawner->behavior);
    u32 function = 0;
    for (u32 i = 0; i < SCRIPT_WORDS && function == 0; i++) {
        const u32 word = machine_peek(script + i * 4);
        if (word >> 24 == CALL_NATIVE) { // the address comes after it, or in it
            function = word & 0xFFFFFF ? 0x80000000u | (word & 0xFFFFFF) : machine_peek(script + i * 4 + 4);
        }
    }
    for (u32 i = 0; i < FUNCTION_WORDS && function >> 24 == 0x80; i++) {
        const u32 code = machine_peek(function + i * 4);
        const u32 offset = code & 0xFFFF;
        if (code == OP_JR_RA) {
            break;
        }
        // 0x144 is oBehParams2ndByte, how many there are and how big
        if (code >> 26 == OP_LBU && offset < sizeof(Object) && offset >> 2 != 0x144 >> 2) {
            return machine_peek(to_guest(spawner) + (offset & ~3u)) >> (24 - (offset & 3) * 8) & 0xFF;
        }
    }
    return spawner->oBehParams >> 8 & 0xFF;
}

static void on_init_mario_after_warp(void) {
    const ObjectWarpNode *other = NULL;
    if (gCurrentArea == NULL) {
        return;
    }
    if (rom_is_recompiled() && recompiled_find_function("get_destination_warp_object") != 0) {
        find_warp_object();
        return;
    }
    for (const ObjectWarpNode *node = gCurrentArea->warpNodes; node != NULL; node = node->next) {
        if (node->object != NULL) {
            if (node->id == sWarpDest.nodeId) {
                return;
            }
            if (other == NULL) {
                other = node;
            }
        }
    }
    if (other != NULL) {
        sWarpDest.nodeId = other->id;
    }
}

static void on_course_complete_menu(void) {
    const bool isAsking = has_symbol(SYM_course_complete_menu) || gDialogBoxState == 1; // DIALOG_STATE_VERTICAL
    if (isAsking && headless_skips_save_menu()) {
        gCourseDoneMenuTimer = 111;
        gDialogLineNum = 4; // Continue, don't save
        gPlayer3Controller->buttonPressed |= A_BUTTON;
    }
}

// Mario

static f32 sOldForwardVel;
// The hack has its own set_mario_action() or execute_mario_action(): nothing is known of what is
// inside of them, but only of when they start and of what they call
static bool sActionsChanged;

static void on_set_mario_action(void) {
    MarioState *m = get_pointer<MarioState>(0);
    if (rom_skips_intro() && ARGUMENT(1) == ACT_INTRO_CUTSCENE) {
        gMachine.r[5] = ACT_IDLE;
    }
    sOldForwardVel = m->forwardVel;
    if (!sActionsChanged) {
        return;
    }
    machine_run_original();
    const u64 result = gMachine.r[2];
    const u32 action = m->action;
    m->action = m->prevAction; // as it was while the new one was being chosen
    headless_start_action(m, action, m->actionArg, sOldForwardVel);
    m->action = action;
    gMachine.r[2] = result;
}

static void on_set_mario_action_chosen(void) {
    headless_start_action((MarioState *) from_guest(get_stack(40)), get_stack(44), get_stack(48), sOldForwardVel);
}

static void on_execute_mario_action_begin(void) {
    headless_before_actions(gMarioState);
}

/** Hacks look for L, which the original game never does, inside of the actions that the modern
 *  movement replaces. They run their own in the tick it is pressed. */
static bool is_special_pressed(const MarioState *m) {
    if (m->controller == NULL || !(m->controller->buttonPressed & L_TRIG)) {
        return false;
    }
    switch (m->action) {
        case ACT_JUMP:
        case ACT_DOUBLE_JUMP:
        case ACT_TRIPLE_JUMP:
        case ACT_BACKFLIP:
        case ACT_SIDE_FLIP:
        case ACT_LONG_JUMP:
        case ACT_WALL_KICK_AIR:
        case ACT_FREEFALL:
        case ACT_DIVE:
            return true;
    }
    return false;
}

static void on_execute_mario_action_loop(void) {
    s32 inLoop = TRUE;
    while (!is_special_pressed(gMarioState) && headless_execute_action(gMarioState, &inLoop)) {
        if (!inLoop) {
            machine_jump(gSymbols[SYM_execute_mario_action_end]);
            return;
        }
    }
}

static void on_process_interactions(void) {
    machine_run_original();
    if (gMarioState->floor != NULL) {
        headless_before_actions(gMarioState);
    }
}

/** At the start of each mario_execute_*_action(), which returns whether to go on with another. */
static void on_execute_group(void) {
    s32 again = TRUE;
    MarioState *m = get_pointer<MarioState>(0);
    if (!is_special_pressed(m) && headless_execute_action(m, &again)) {
        machine_return(again);
    }
}

static void on_update_decelerating_speed(void) {
    // The game's own will take 1 more
    MarioState *m = get_pointer<MarioState>(0);
    const f32 more = headless_get_stop_decel() - 1.0f;
    if (more > 0.0f) {
        m->forwardVel = approach_f32(m->forwardVel, 0.0f, more, more);
    }
}

static void on_update_walking_speed(void) {
    if (headless_update_walking_speed(get_pointer<MarioState>(0))) {
        machine_return(0);
    }
}

static void on_begin_braking_action(void) {
    MarioState *m = get_pointer<MarioState>(0);
    if (headless_skips_braking() && m->actionState != 1) {
        mario_drop_held_object(m);
        machine_return(set_mario_action(m, ACT_DECELERATING, 0));
    }
}

static void on_apply_gravity(void) {
    if (headless_apply_gravity(get_pointer<MarioState>(0))) {
        machine_return(0);
    }
}

static void on_able_to_grab_object(void) {
    if (headless_can_pick_up(get_pointer<MarioState>(0))) {
        machine_return(TRUE);
    }
}

// Camera

static void on_update_camera(void) {
    Camera *c = get_pointer<Camera>(0);
    machine_run_original();
    headless_update_camera(c, (sStatusFlags & CAM_FLAG_FRAME_AFTER_CAM_INIT) != 0);
}

static void on_zoom_out(void) {
    headless_place_camera(get_pointer<GraphNodeCamera>(0));
}

// Drawing

static const GraphNodeGenerated *sGenerated; // built a list that is about to be drawn
static s16 sTrueFlags[OBJECT_POOL_CAPACITY];
static bool sPretending[OBJECT_POOL_CAPACITY]; // to be active, so that the game draws it
static bool sDrawingSpawn;

static void on_display_list(void) {
    // Nothing of what the ROM would do with it matters here
    machine_return(0);
    const bool built = ARGUMENT(0) >> 24 == 0;
    if (built && sGenerated != NULL) {
        headless_set_generated(sGenerated);
    }
    headless_on_display_list(segmented_to_virtual((void *) (uintptr_t) ARGUMENT(0)), rom_layer(ARGUMENT(1)), gMatStack[gMatStackIndex]);
    if (built && sGenerated != NULL) {
        headless_set_generated(NULL);
        sGenerated = NULL;
    }
}

/** In hacks that add lists in more ways than one, where all of them meet. */
static void on_append_list(void) {
    s16 layer = 0;
    const bool built = ARGUMENT(1) >> 24 == 0;
    const Gfx *list = recompiled_get_drawn(ARGUMENT(0), ARGUMENT(1), &layer);
    machine_return(0);
    if (list != NULL) {
        if (built && sGenerated != NULL) {
            headless_set_generated(sGenerated);
        }
        headless_on_display_list((void *) list, rom_layer(layer), gMatStack[gMatStackIndex]);
        if (built && sGenerated != NULL) {
            headless_set_generated(NULL);
            sGenerated = NULL;
        }
    }
}

static void on_master_list(void) {
    recompiled_begin_drawing(get_pointer<GraphNode>(0));
}

static void on_generated_list(void) {
    sGenerated = get_pointer<GraphNodeGenerated>(0);
    machine_run_original();
    sGenerated = NULL;
}

static void on_billboard(void) {
    headless_set_billboard(TRUE);
    machine_run_original();
    headless_set_billboard(FALSE);
}

static void on_shadow(void) {
    Vec3f pos = { get_real((u32) gMachine.f[12]), get_real((u32) gMachine.f[14]), get_real(ARGUMENT(2)) };
    headless_on_shadow(pos, (s16) ARGUMENT(3), get_stack(0x10), get_stack(0x14));
    machine_return(0); // no display list
}

/** The newer way, with the position in a vector. */
static void on_shadow_at(void) {
    const f32 *at = get_pointer<f32>(0);
    if (!is_literal(at)) {
        Vec3f pos = { at[0], at[1], at[2] };
        headless_on_shadow(pos, (s16) ARGUMENT(1), (u8) ARGUMENT(2), (s8) ARGUMENT(3));
    }
    machine_return(0);
}

/** Whether a function reads a number from what its first argument points to. */
static bool takes_vector(Symbol function) {
    const u32 *words = (const u32 *) from_guest(gSymbols[function]);
    for (s32 i = 0; i < 40 && has_symbol(function); i++) {
        if ((words[i] & 0xFFE0FFFF) == 0xC4800000) { // lwc1 ..., 0(a0)
            return true;
        }
    }
    return false;
}

static void on_obj_is_in_view(void) {
    GraphNodeObject *node = get_pointer<GraphNodeObject>(0);
    Mat4 *matrix = get_pointer<Mat4>(1);
    const s32 visibility = headless_get_visibility(node);
    if (visibility != HEADLESS_SHOWN_IN_VIEW) {
        machine_return(visibility == HEADLESS_SHOWN);
        return;
    }
    // The game's sides are those of a square screen
    const GraphNode *shape = node->sharedChild;
    const f32 radius = shape != NULL && shape->type == GRAPH_NODE_TYPE_CULLING_RADIUS
                           ? ((const GraphNodeLevelOfDetail *) shape)->minDistance : 300.0f;
    const s16 flags = node->node.flags;
    f32 *x = &(*matrix)[3][0];
    const f32 trueX = *x, distance = absf(trueX);
    if (distance > radius) {
        *x = (distance - radius) / gRomAspectRatio + radius;
    }
    node->node.flags &= ~GRAPH_RENDER_INVISIBLE;
    machine_run_original();
    node->node.flags = flags;
    *x = trueX;
}

static void restore_flags(s32 i) {
    if (sPretending[i]) {
        sPretending[i] = false;
        gObjectPool[i].header.gfx.node.flags = sTrueFlags[i];
    }
}

/** obj_is_in_view() may be a part of this function, so it is told that the object is huge. */
static void draw_if_visible(Object *obj) {
    static GraphNodeLevelOfDetail huge;
    GraphNodeObject *gfx = &obj->header.gfx;
    const s16 flags = gfx->node.flags;
    GraphNode *shape = gfx->sharedChild;
    const s32 visibility = headless_get_visibility(gfx);
    if (visibility != HEADLESS_SHOWN && visibility != HEADLESS_SHOWN_IN_VIEW) {
        gfx->node.flags |= GRAPH_RENDER_INVISIBLE;
        machine_run_original();
    } else {
        gfx->node.flags &= ~GRAPH_RENDER_INVISIBLE;
        if (shape != NULL) {
            huge.node.type = GRAPH_NODE_TYPE_CULLING_RADIUS;
            huge.node.flags = GRAPH_RENDER_ACTIVE;
            huge.node.prev = huge.node.next = &huge.node;
            huge.node.children = shape;
            huge.minDistance = 0x7FFF;
            shape->parent = &huge.node; // some nodes look for the object from there
            gfx->sharedChild = &huge.node;
        }
        machine_run_original();
        if (shape != NULL && gfx->sharedChild == &huge.node) {
            gfx->sharedChild = shape;
            shape->parent = (GraphNode *) NULL;
        }
    }
    gfx->node.flags = (gfx->node.flags & ~GRAPH_RENDER_INVISIBLE) | (flags & GRAPH_RENDER_INVISIBLE);
}

static void on_geo_process_object(void) {
    Object *obj = get_pointer<Object>(0);
    const s64 index = obj - gObjectPool;
    if (index >= 0 && index < OBJECT_POOL_CAPACITY) {
        restore_flags(index);
    }
    if (obj == gMarioObject && obj->header.gfx.throwMatrix != NULL
        && obj->header.gfx.unk18 == gCurGraphNodeRoot->areaIndex) {
        headless_on_mario_matrix(*obj->header.gfx.throwMatrix);
    }
    const bool isFar = !sDrawingSpawn && headless_begin_far_object(obj);
    if (rom_is_recompiled()) {
        draw_if_visible(obj);
    } else if (isFar) {
        machine_run_original();
    }
    if (isFar) {
        headless_end_far_object(obj);
    }
}

// Hacks made from source give the camera to the console apart, and the matrices are of the world
static bool sHasWorldMatrices;

bool rom_has_world_matrices(void) {
    return sHasWorldMatrices;
}

static bool is_identity(const Mat4 matrix) {
    for (s32 i = 0; i < 16; i++) {
        if (absf(matrix[i / 4][i % 4] - (i % 5 == 0 ? 1.0f : 0.0f)) > 1e-3f) {
            return false;
        }
    }
    return true;
}

static void on_geo_process_object_parent(void) {
    sHasWorldMatrices = rom_is_recompiled() && is_identity(gMatStack[gMatStackIndex]);
    machine_run_original();
    s32 i = 0;
    sDrawingSpawn = true;
    for (Object *spawn; (spawn = headless_next_far_spawn(&i)) != NULL;) {
        call_rom<void>(SYM_geo_process_object, spawn);
    }
    sDrawingSpawn = false;
}

static void on_geo_process_root(void) {
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        GraphNode *node = &gObjectPool[i].header.gfx.node;
        if (gObjectPool[i].activeFlags != 0 && !(node->flags & GRAPH_RENDER_ACTIVE) && headless_is_drawn(node)) {
            sPretending[i] = true;
            sTrueFlags[i] = node->flags;
            node->flags |= GRAPH_RENDER_ACTIVE;
        }
    }
    machine_run_original();
    for (s32 i = 0; i < OBJECT_POOL_CAPACITY; i++) {
        restore_flags(i);
    }
}

// Objects that are only too far away

static void on_cur_obj_update(void) {
    machine_run_original();
    if (gCurrentObject->activeFlags & ACTIVE_FLAG_FAR_AWAY) {
        gCurrentObject->header.gfx.node.flags |= GRAPH_RENDER_FAR_AWAY;
    }
}

static void on_hidden_when_far(void) {
    machine_run_original();
    if (!(gCurrentObject->header.gfx.node.flags & GRAPH_RENDER_ACTIVE)) {
        gCurrentObject->header.gfx.node.flags |= GRAPH_RENDER_FAR_AWAY;
    }
}

static void on_piranha_plant(void) {
    machine_run_original();
    if (gCurrLevelNum == LEVEL_WF && gMarioObject->oPosY > 3400.0f) {
        gCurrentObject->header.gfx.node.flags |= GRAPH_RENDER_FAR_HIDDEN;
    }
}

static void on_set_object_visibility(void) {
    Object *obj = get_pointer<Object>(0);
    machine_run_original();
    if (obj->header.gfx.node.flags & GRAPH_RENDER_INVISIBLE) {
        obj->header.gfx.node.flags |= GRAPH_RENDER_FAR_HIDDEN;
    }
}

static void on_hide_if_far_away_y(void) {
    machine_run_original();
    if (RESULT != 0) {
        gCurrentObject->header.gfx.node.flags |= GRAPH_RENDER_FAR_HIDDEN;
    }
}

static void on_disable_rendering(void) {
    gCurrentObject->header.gfx.node.flags &= ~GRAPH_RENDER_FAR_AWAY;
}

static void on_hide(void) {
    gCurrentObject->header.gfx.node.flags &= ~GRAPH_RENDER_FAR_HIDDEN;
}

static void on_unload_object(void) {
    get_pointer<Object>(0)->header.gfx.node.flags &= ~(GRAPH_RENDER_FAR_AWAY | GRAPH_RENDER_FAR_HIDDEN);
}

// The rest

static void hide_star(void) {
    if (headless_is_star_hidden(gCurrentObject->oBehParams)) {
        obj_mark_for_deletion(gCurrentObject);
        machine_return(0);
    }
}

static void on_spawned_star_init(void) {
    Object *o = gCurrentObject;
    if (!(o->oInteractionSubtype & INT_SUBTYPE_NO_EXIT)) {
        o->oBehParams = o->parentObj->oBehParams;
    }
    hide_star();
}

static void on_spawned_star_loop(void) {
    if (gCurrentObject->activeFlags == ACTIVE_FLAG_DEACTIVATED) {
        machine_return(0);
    }
}

static Object sNobody; // for what the game takes for granted

static void on_monty_mole_hide(void) {
    if (gCurrentObject->oMontyMoleCurrentHole == NULL) {
        gCurrentObject->oMontyMoleCurrentHole = &sNobody;
    }
}

static void on_bowser_arena_end(void) {
    Ptr<Object> &focus = ROM_WORD(Ptr<Object>, gSecondCameraFocus);
    if (focus == NULL) { // Mario may have been moved away from Bowser
        focus = &sNobody;
        machine_run_original();
        focus = (Object *) NULL;
    }
}

s32 headless_moving_texture_speed(u32 id, GraphNodeFunc function) {
    const MovtexObject *list = function == geo_movtex_draw_nocolor ? ROM_AT(MovtexObject, gMovtexNonColored)
                               : function == geo_movtex_draw_colored_2_no_update ? ROM_AT(MovtexObject, gMovtexColored2)
                                                                                 : ROM_AT(MovtexObject, gMovtexColored);
    for (; list->movtexVerts != 0; list++) {
        if (list->geoId == id) {
            const Packed<s16> vertices = { to_guest(segmented_to_virtual((void *) (uintptr_t) list->movtexVerts)) };
            return vertices[0];
        }
    }
    return 0;
}

void headless_get_star_select(s32 *visible, s32 *selected) {
    if (rom_is_recompiled() && !recompiled_find_menu()) {
        *visible = 6;
        *selected = 0;
        return;
    }
    *visible = ROM_SMALL(s8, sVisibleStars);
    *selected = ROM_SMALL(s8, sSelectedActIndex);
}

static void on_play_sound(void) {
    if (headless_replace_voice((s32) ARGUMENT(0))) {
        machine_return(0);
    }
}

void rom_install_hooks(void) {
    static const struct {
        Symbol symbol;
        void (*function)(void);
    } hooks[] = {
        { SYM_game_loop, on_game_loop },
        { SYM_play_sound, on_play_sound },
        { SYM_level_cmd_call, on_level_call },
        { SYM_level_cmd_call_loop, on_level_call },
        { SYM_level_cmd_exit_and_execute, on_level_exit_and_execute },
        { SYM_level_cmd_init_level, on_level_init },
        { SYM_initiate_warp, on_initiate_warp },
        { SYM_play_mode_normal_warp, on_play_mode_normal_warp },
        { SYM_warp_level, on_warp_level },
        { SYM_init_mario_after_warp, on_init_mario_after_warp },
        { SYM_course_complete_menu, on_course_complete_menu },
        { SYM_set_mario_action, on_set_mario_action },
        { SYM_set_mario_action_chosen, on_set_mario_action_chosen },
        { SYM_execute_mario_action_begin, on_execute_mario_action_begin },
        { SYM_execute_mario_action_loop, on_execute_mario_action_loop },
        { SYM_update_decelerating_speed, on_update_decelerating_speed },
        { SYM_update_walking_speed, on_update_walking_speed },
        { SYM_begin_braking_action, on_begin_braking_action },
        { SYM_apply_gravity, on_apply_gravity },
        { SYM_able_to_grab_object, on_able_to_grab_object },
        { SYM_update_camera, on_update_camera },
        { SYM_zoom_out_if_paused_and_outside, on_zoom_out },
        { SYM_geo_process_generated_list, on_generated_list },
        { SYM_geo_process_billboard, on_billboard },
        { SYM_geo_process_object, on_geo_process_object },
        { SYM_geo_process_object_parent, on_geo_process_object_parent },
        { SYM_geo_process_root, on_geo_process_root },
        { SYM_cur_obj_update, on_cur_obj_update },
        { SYM_load_object_collision_model, on_hidden_when_far },
        { SYM_king_bobomb_move, on_hidden_when_far },
        { SYM_bhv_piranha_plant_loop, on_piranha_plant },
        { SYM_set_object_visibility, on_set_object_visibility },
        { SYM_cur_obj_hide_if_mario_far_away_y, on_hide_if_far_away_y },
        { SYM_cur_obj_disable_rendering, on_disable_rendering },
        { SYM_cur_obj_hide, on_hide },
        { SYM_unload_object, on_unload_object },
        { SYM_bhv_spawned_star_init, on_spawned_star_init },
        { SYM_bhv_spawned_star_loop, on_spawned_star_loop },
        { SYM_bhv_collect_star_init, hide_star },
        { SYM_bhv_star_spawn_init, hide_star },
        { SYM_monty_mole_hide_in_hole, on_monty_mole_hide },
        { SYM_cutscene_bowser_arena_end, on_bowser_arena_end },
    };
    sPastIntro = false;
    sFileToSave = 0;
    sActionsChanged = !rom_is_unchanged(SYM_set_mario_action) || !rom_is_unchanged(SYM_execute_mario_action);
    if (sActionsChanged) {
        for (Symbol inside : { SYM_set_mario_action_chosen, SYM_execute_mario_action_begin, SYM_execute_mario_action_loop }) {
            gSymbols[inside] = 0;
        }
        machine_hook(gSymbols[SYM_mario_process_interactions], on_process_interactions);
        for (Symbol group : { SYM_mario_execute_stationary_action, SYM_mario_execute_moving_action, SYM_mario_execute_airborne_action,
                              SYM_mario_execute_submerged_action, SYM_mario_execute_cutscene_action,
                              SYM_mario_execute_automatic_action, SYM_mario_execute_object_action }) {
            machine_hook(gSymbols[group], on_execute_group);
        }
    }
    // The points inside of functions that the hack changed, by the ones they call
    static const struct {
        Symbol point, functions[2];
        void (*function)(void);
    } others[] = {
        { SYM_game_loop, { SYM_select_gfx_pool, SYM_config_gfx_pool }, on_game_loop },
        { SYM_play_mode_normal_warp, { SYM_initiate_delayed_warp, SYM_initiate_delayed_warp }, on_play_mode_normal_warp },
        { SYM_course_complete_menu, { SYM_render_course_complete_screen, SYM_render_course_complete_screen }, on_course_complete_menu },
    };
    for (const auto &other : others) {
        if (!has_symbol(other.point)) {
            machine_hook(gSymbols[other.functions[has_symbol(other.functions[0]) ? 0 : 1]], other.function);
        }
    }
    if (has_symbol(SYM_create_shadow_below_xyz)) {
        machine_hook(gSymbols[SYM_create_shadow_below_xyz], takes_vector(SYM_create_shadow_below_xyz) ? on_shadow_at : on_shadow);
    }
    const u32 append = rom_is_recompiled() ? recompiled_find_function("append_dl") : 0;
    machine_hook(append != 0 ? append : gSymbols[SYM_geo_append_display_list], append != 0 ? on_append_list : on_display_list);
    if (append != 0) {
        machine_hook(recompiled_find_function("geo_process_master_list"), on_master_list);
    }
    if (!rom_is_recompiled()) {
        machine_hook(gSymbols[SYM_obj_is_in_view], on_obj_is_in_view);
    }
    const u32 addSurface = rom_is_recompiled() ? recompiled_find_function("add_surface") : 0;
    const u32 loadTerrain = addSurface != 0 ? recompiled_find_function("load_area_terrain") : 0;
    sStaticSurfaces.clear();
    sHasStaticSurfaces = loadTerrain != 0;
    if (sHasStaticSurfaces) {
        machine_hook(addSurface, on_add_surface);
        machine_hook(loadTerrain, on_load_terrain);
    }
    for (const auto &hook : hooks) {
        if (has_symbol(hook.symbol)) {
            machine_hook(gSymbols[hook.symbol], hook.function);
        }
    }
}
