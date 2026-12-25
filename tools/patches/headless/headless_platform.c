// Platform layer of the headless build: replaces platform.c, the controller
// backends and every way the game has of terminating (or hanging) the process.

#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <ultra64.h>
#include "macros.h"

#include "../fs/fs.h"
#include "../pc_main.h"
#include "../platform.h"

#include "headless_internal.h"

// Errors

static char sErrorMessage[1024];
static int32_t sErrorCode = SM64_BRIDGE_OK;
static bool sGuarded = false;
static void *sJumpBuffer[5];

static void set_error_va(int32_t code, const char *fmt, va_list args) {
    sErrorCode = code;
    vsnprintf(sErrorMessage, sizeof(sErrorMessage), fmt, args);
    // Game messages often end in a newline
    for (size_t len = strlen(sErrorMessage); len > 0 && sErrorMessage[len - 1] == '\n'; len--) {
        sErrorMessage[len - 1] = '\0';
    }
}

void headless_set_error(int32_t code, const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    set_error_va(code, fmt, args);
    va_end(args);
}

int32_t headless_error_code(void) {
    return sErrorCode;
}

const char *headless_error_message(void) {
    return sErrorMessage;
}

// The builtins do not go through SEH unwinding, unlike msvcrt's longjmp.
__attribute__((noinline)) bool headless_run_guarded(void (*fn)(void)) {
    if (__builtin_setjmp(sJumpBuffer) == 0) {
        sGuarded = true;
        fn();
        sGuarded = false;
        return true;
    }
    sGuarded = false;
    return false;
}

static __attribute__((noinline, noreturn)) void unwind(void) {
    if (!sGuarded) {
        // Unreachable: game code only runs inside headless_run_guarded().
        fprintf(stderr, "sm64_core: %s\n", sErrorMessage);
        abort();
    }
    __builtin_longjmp(sJumpBuffer, 1);
}

void headless_abort(int32_t code, const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    set_error_va(code, fmt, args);
    va_end(args);
    unwind();
}

void sys_fatal(const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    set_error_va(SM64_BRIDGE_ERR_FATAL, fmt, args);
    va_end(args);
    unwind();
}

void game_deinit(void) {
}

void game_exit(void) {
    headless_abort(SM64_BRIDGE_ERR_EXIT_REQUESTED, "the game requested to exit");
}

// Goddard's fatal errors end in an infinite loop, which would freeze the host.
// The linker redirects them here (see --wrap in the Makefile).

void __wrap_fatal_print(const char *str) {
    headless_abort(SM64_BRIDGE_ERR_FATAL, "goddard: %s", str);
}

void __wrap_fatal_printf(const char *fmt, ...) {
    char msg[512];
    va_list args;
    va_start(args, fmt);
    vsnprintf(msg, sizeof(msg), fmt, args);
    va_end(args);
    headless_abort(SM64_BRIDGE_ERR_FATAL, "goddard: %s", msg);
}

void __wrap_gd_exit(s32 code) {
    headless_abort(SM64_BRIDGE_ERR_FATAL, "goddard: gd_exit(%d)", (int) code);
}

// Paths and strings

static char sSaveDir[SYS_MAX_PATH];

// No read-only data paths: every asset is linked into the library.
const char *sys_ropaths[] = { NULL };

const char *sys_user_path(void) {
    return sSaveDir;
}

const char *sys_exe_path(void) {
    return ".";
}

char *sys_strlwr(char *src) {
    for (unsigned char *p = (unsigned char *) src; *p; p++) {
        *p = tolower(*p);
    }
    return src;
}

char *sys_strdup(const char *src) {
    const size_t len = strlen(src) + 1;
    char *copy = malloc(len);
    if (copy != NULL) {
        memcpy(copy, src, len);
    }
    return copy;
}

int sys_strcasecmp(const char *s1, const char *s2) {
    const unsigned char *p1 = (const unsigned char *) s1;
    const unsigned char *p2 = (const unsigned char *) s2;
    while (*p1 != '\0' && tolower(*p1) == tolower(*p2)) {
        p1++;
        p2++;
    }
    return tolower(*p1) - tolower(*p2);
}

const char *sys_file_name(const char *fpath) {
    const char *name = fpath;
    for (const char *p = fpath; *p; p++) {
        if (*p == '/' || *p == '\\') {
            name = p + 1;
        }
    }
    return name;
}

const char *sys_file_extension(const char *fpath) {
    const char *fname = sys_file_name(fpath);
    const char *dot = strrchr(fname, '.');
    if (dot == NULL || dot == fname || dot[1] == '\0') {
        return NULL;
    }
    return dot + 1;
}

void sys_sleep(const uint64_t us) {
    usleep(us);
}

bool headless_fs_init(const char *saveDir) {
    size_t len = strlen(saveDir);

    // The fs layer appends file names to this path in fixed-size buffers
    if (len + 64 > sizeof(sSaveDir)) {
        headless_set_error(SM64_BRIDGE_ERR_INVALID_ARG, "save_dir is too long");
        return false;
    }
    memcpy(sSaveDir, saveDir, len + 1);
    for (char *p = sSaveDir; *p; p++) {
        if (*p == '\\') {
            *p = '/';
        }
    }
    while (len > 1 && sSaveDir[len - 1] == '/' && sSaveDir[len - 2] != ':') {
        sSaveDir[--len] = '\0';
    }

    // Create every missing component
    for (char *p = sSaveDir + 1; *p; p++) {
        if (*p == '/' && p[-1] != ':' && p[-1] != '/') {
            *p = '\0';
            if (!fs_sys_dir_exists(sSaveDir)) {
                fs_sys_mkdir(sSaveDir);
            }
            *p = '/';
        }
    }
    if (!fs_sys_dir_exists(sSaveDir)) {
        fs_sys_mkdir(sSaveDir);
    }
    if (!fs_sys_dir_exists(sSaveDir)) {
        headless_set_error(SM64_BRIDGE_ERR_INVALID_ARG, "could not create save_dir '%s'", sSaveDir);
        return false;
    }

    return fs_init(sys_ropaths, FS_BASEDIR, sSaveDir);
}

// Controller

static OSContPad sPad;

void headless_set_pad(s8 stickX, s8 stickY, u16 buttons) {
    sPad.stick_x = stickX;
    sPad.stick_y = stickY;
    sPad.button = buttons;
}

s32 osContInit(UNUSED OSMesgQueue *mq, u8 *controllerBits, UNUSED OSContStatus *status) {
    *controllerBits = 1;
    return 0;
}

s32 osContStartReadData(UNUSED OSMesgQueue *mesg) {
    return 0;
}

void osContGetReadData(OSContPad *pad) {
    *pad = sPad;
}

s32 osMotorStart(UNUSED void *pfs) {
    return 0;
}

s32 osMotorStop(UNUSED void *pfs) {
    return 0;
}

u32 osMotorInit(UNUSED OSMesgQueue *mq, UNUSED void *pfs, UNUSED s32 port) {
    return 0;
}
