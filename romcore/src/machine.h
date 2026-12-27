// The console a ROM runs on: an interpreter of its processors and the devices the games use.
// There is no graphics processor: whoever steps the machine reads the display lists.
#ifndef ROMCORE_MACHINE_H
#define ROMCORE_MACHINE_H

#include <stdbool.h>
#include <stdint.h>

#define RAM_SIZE 0x800000u
#define EEPROM_SIZE 2048
#define SRAM_SIZE 0x8000
#define MAX_HOOKS 128
#define HOOK_OPCODE 0x7C000000u // which this processor does not have
// Where the ROM finds this library's own variables, and the stack of whoever called it: far
// above any memory a console has
#define IMAGE_WINDOW 0x01000000u
#define STACK_WINDOW 0x02000000u
#define WINDOW_SIZE 0x01000000u
#define AUDIO_CAPACITY 0x8000 // frames

// What may be pending in MI_INTR
enum { INTR_SP = 1, INTR_SI = 2, INTR_AI = 4, INTR_VI = 8, INTR_PI = 16, INTR_DP = 32 };

enum { EVENT_VI, EVENT_COMPARE, EVENT_PI, EVENT_SI, EVENT_AI, EVENT_SP, EVENT_DP, EVENT_COUNT };

struct TlbEntry {
    uint32_t mask, hi, lo[2];
};

struct Machine {
    // CPU
    uint64_t r[32], hi, lo;
    uint32_t pc, nextPc;
    bool inDelaySlot; // the instruction about to run is in the delay slot of a branch
    uint64_t f[32];
    uint32_t fcr31;
    bool llBit;
    uint32_t cp0[32];
    struct TlbEntry tlb[32];
    uint64_t count; // half of the clock, 46.875 MHz; the register shows the lower half
    uint64_t countOffset;
    uint64_t nextEvent, events[EVENT_COUNT]; // when, or UINT64_MAX
    uint64_t instructions;
    uint32_t cycleHalf;

    // Memory, as words of this computer
    uint32_t *ram;
    uint32_t *rom;
    uint32_t romSize;
    uint32_t sp[0x2000 / 4]; // DMEM and IMEM
    uint32_t pif[16];

    uint32_t miMode, miIntr, miMask;
    uint32_t vi[14], ri[8], rdramRegs[16];
    uint32_t dpStatus, dpStart, dpEnd;
    uint32_t spMemAddr, spDramAddr, spStatus, spPc, spSemaphore;
    uint32_t piDram, piCart, piRegs[13], piStatus;
    uint32_t siDram, siStatus;
    uint32_t aiDram, aiLen[2], aiRate, aiCount;
    bool aiEnabled;
    uint64_t aiEnd;

    // Outside of the console
    uint16_t buttons;
    int8_t stickX, stickY;
    uint8_t eeprom[EEPROM_SIZE], sram[SRAM_SIZE];
    bool bigEeprom; // 16 Kbit; the library of the original game only accepts one of 4
    bool saveChanged;
    uint32_t fields; // vertical blanks so far
    uint32_t displayList, displayLists; // the last one, and how many
    uint32_t microcode; // where the data of the program that draws it is
    bool paused; // a hook asks to go no further
    int16_t audio[AUDIO_CAPACITY][2];
    uint32_t audioWritten, audioRead;
    uint32_t audioTasks;

    struct Hook {
        uint32_t address, original;
        void (*function)(void);
    } hooks[MAX_HOOKS];
    uint32_t hookCount;
    bool hookSkips; // the instruction under the hook is not to be run
    uint32_t callDepth;
    uint32_t callStack; // for calls made while the ROM is stopped
    uint8_t *image, *stackTop; // what the two windows show

    bool failed;
    uint32_t faultCode, faultPc, faultAddress; // the last thing a program should not have done
    char error[256];
};

extern struct Machine gMachine;

bool machine_boot(const uint8_t *rom, uint32_t size);
/** Runs until the game sends a display list, which it does once per step, or until this many
 *  sixtieths of a second went by. Returns whether there is a new display list. */
bool machine_run_frame(uint32_t maxFields);
/** Runs until a hook pauses it. Returns false if that took too long. */
bool machine_run_until_paused(uint32_t maxFields);
/** Has the function called each time the ROM is about to run the instruction at this address. */
bool machine_hook(uint32_t address, void (*function)(void));
/** What the ROM has at an address, under the hooks. */
uint32_t machine_peek(uint32_t address);
/** Puts back the hooks whose code was loaded again. */
void machine_refresh_hooks(void);

// From a hook at the first instruction of a function
/** Leaves the function without running it. */
void machine_return(uint32_t value);
/** Goes on from another instruction. */
void machine_jump(uint32_t address);
/** Runs the rest of the function, and goes on in the hook with what it returned in the registers. */
void machine_run_original(void);

/** Has the ROM run one of its functions, with arguments that are words. Returns $v0, and $f0 in
 *  *real if it is not NULL. Outside of a hook, nothing else of the ROM runs meanwhile. */
uint32_t machine_call(uint32_t address, int count, const uint32_t *arguments, uint32_t floats, uint32_t *real);
void machine_fail(const char *format, ...);

// Devices
uint32_t io_read(uint32_t address);
void io_write(uint32_t address, uint32_t value, uint32_t mask);
void io_run_event(int event);
void io_raise(uint32_t interrupt);
void io_schedule(int event, uint64_t delay);
void io_cancel(int event);

void cpu_reset(uint32_t entry);
void cpu_run(uint32_t untilField, uint32_t untilDisplayList);
void cpu_run_until_paused(uint32_t untilField);
void cpu_call(uint32_t address);
void cpu_run_hooked(uint32_t original);
/** The word an address outside the memory of the console refers to, or NULL. */
uint32_t *machine_window(uint32_t physical);

void rsp_run_task(void);

static inline uint32_t swap32(uint32_t v) {
    return __builtin_bswap32(v);
}

static inline uint8_t *ram_byte(uint32_t address) {
    return (uint8_t *) gMachine.ram + ((address & (RAM_SIZE - 1)) ^ 3);
}

#endif
