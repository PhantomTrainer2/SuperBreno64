#ifndef HEADLESS_INTERNAL_H
#define HEADLESS_INTERNAL_H

#include <stdbool.h>

#include "sm64_bridge.h"

struct GraphNode;

// headless_platform.c

/** Runs fn. Returns false if it was aborted by headless_abort(). */
bool headless_run_guarded(void (*fn)(void));
/** Records the message and unwinds to headless_run_guarded(). */
void headless_abort(int32_t code, const char *fmt, ...) __attribute__((noreturn, format(printf, 2, 3)));
void headless_set_error(int32_t code, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
int32_t headless_error_code(void);
const char *headless_error_message(void);

/** Points the filesystem layer at the given save directory, creating it if needed. */
bool headless_fs_init(const char *saveDir);
void headless_set_pad(s8 stickX, s8 stickY, u16 buttons);

// headless_entry.c

extern s32 gHeadlessSkipIntro;

// level_mesh.c

/** Finds the first node of a type in the scene graph, ignoring objects. */
struct GraphNode *headless_find_node(struct GraphNode *first, s16 type);
/** Detects area changes; call once after every step. */
void level_mesh_update(void);
uint32_t level_mesh_generation(void);
void level_mesh_get(SM64LevelMesh *out);
void level_mesh_get_view(SM64LevelInfo *out);
void level_mesh_get_model(struct GraphNode *model, SM64LevelMesh *out);
void level_mesh_free(void);

#endif // HEADLESS_INTERNAL_H
