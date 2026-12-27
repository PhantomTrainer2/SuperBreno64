#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "machine.h"

struct Machine gMachine;

void machine_fail(const char *format, ...) {
    va_list args;
    va_start(args, format);
    vsnprintf(gMachine.error, sizeof(gMachine.error), format, args);
    va_end(args);
    gMachine.failed = true;
}

/** The first code of the cartridge loads this much, right after itself, to where the header says. */
#define BOOT_SIZE 0x100000u
#define CODE_START 0x1000u

/** What the console's boot leaves behind, without running it. rom: big endian. */
bool machine_boot(const uint8_t *rom, uint32_t size) {
    struct Machine *m = &gMachine;
    uint8_t eeprom[EEPROM_SIZE], sram[SRAM_SIZE];
    memcpy(eeprom, m->eeprom, sizeof(eeprom));
    memcpy(sram, m->sram, sizeof(sram));
    free(m->ram);
    free(m->rom);
    memset(m, 0, sizeof(*m));
    memcpy(m->eeprom, eeprom, sizeof(eeprom));
    memcpy(m->sram, sram, sizeof(sram));
    if (size < CODE_START + 0x1000) {
        machine_fail("A ROM esta incompleta.");
        return false;
    }
    m->romSize = (size + 3) & ~3u;
    m->ram = calloc(1, RAM_SIZE);
    m->rom = calloc(1, m->romSize);
    if (m->ram == NULL || m->rom == NULL) {
        machine_fail("Falta memoria.");
        return false;
    }
    memcpy(m->rom, rom, size);
    for (uint32_t i = 0; i < m->romSize / 4; i++) {
        m->rom[i] = swap32(m->rom[i]);
    }
    if (m->rom[0] >> 24 != 0x80) {
        machine_fail("Isto nao e uma ROM de Nintendo 64 em formato .z64.");
        return false;
    }
    const uint32_t entry = m->rom[2];
    const uint32_t start = entry & 0x1FFFFFFF;
    if ((entry >> 29) != 4 || start < 0x400 || start + BOOT_SIZE > RAM_SIZE) {
        machine_fail("O ponto de entrada da ROM, 0x%08X, nao e valido.", entry);
        return false;
    }
    for (uint32_t i = 0; i < BOOT_SIZE && CODE_START + i < m->romSize; i += 4) {
        m->ram[(start + i) / 4] = m->rom[(CODE_START + i) / 4];
    }
    memcpy(m->sp, m->rom, CODE_START);

    // Modern hacks write "ED" in the header, and then the kind of save
    const uint32_t cartridge = m->rom[0x3C / 4];
    m->bigEeprom = cartridge >> 16 == 0x4544 && ((cartridge >> 4) & 15) == 2;

    for (int i = 0; i < EVENT_COUNT; i++) {
        m->events[i] = UINT64_MAX;
    }
    m->ri[3] = 0x14;
    m->spStatus = 1;
    m->vi[6] = 0x20D;
    cpu_reset(entry);
    m->r[20] = 1; // NTSC
    m->r[22] = 0x3F;
    m->r[29] = 0xFFFFFFFFA4001FF0ull;
    m->ram[0x300 / 4] = 1;           // osTvType
    m->ram[0x308 / 4] = 0xB0000000u; // osRomBase
    m->ram[0x318 / 4] = RAM_SIZE;    // osMemSize
    m->ram[0x3F0 / 4] = RAM_SIZE;    // the same, for the other kind of cartridge
    io_schedule(EVENT_VI, 46875000 / 60);
    io_schedule(EVENT_COMPARE, 0x100000000ull);
    return true;
}

bool machine_run_frame(uint32_t maxFields) {
    const uint32_t before = gMachine.displayLists;
    machine_refresh_hooks();
    cpu_run(gMachine.fields + maxFields, before + 1);
    return gMachine.displayLists != before;
}

bool machine_run_until_paused(uint32_t maxFields) {
    machine_refresh_hooks();
    cpu_run_until_paused(gMachine.fields + maxFields);
    return gMachine.paused && !gMachine.failed;
}

bool machine_hook(uint32_t address, void (*function)(void)) {
    struct Machine *m = &gMachine;
    if (m->hookCount == MAX_HOOKS || (address & 0xFF800003u) != 0x80000000u) {
        return false;
    }
    uint32_t *at = &m->ram[(address & (RAM_SIZE - 1)) / 4];
    m->hooks[m->hookCount] = (struct Hook) { address, *at, function };
    *at = HOOK_OPCODE | m->hookCount++;
    return true;
}

uint32_t machine_peek(uint32_t address) {
    const struct Machine *m = &gMachine;
    const uint32_t word = m->ram[(address & (RAM_SIZE - 1)) / 4], i = word & 0xFFFF;
    return word >> 16 == HOOK_OPCODE >> 16 && i < m->hookCount && m->hooks[i].address == address ? m->hooks[i].original : word;
}

void machine_refresh_hooks(void) {
    struct Machine *m = &gMachine;
    for (uint32_t i = 0; i < m->hookCount; i++) {
        uint32_t *at = &m->ram[(m->hooks[i].address & (RAM_SIZE - 1)) / 4];
        if (*at != (HOOK_OPCODE | i)) {
            m->hooks[i].original = *at;
            *at = HOOK_OPCODE | i;
        }
    }
}

void machine_return(uint32_t value) {
    struct Machine *m = &gMachine;
    m->r[2] = (uint64_t) (int64_t) (int32_t) value;
    machine_jump((uint32_t) m->r[31]);
}

void machine_jump(uint32_t address) {
    struct Machine *m = &gMachine;
    m->pc = address;
    m->nextPc = m->pc + 4;
    m->inDelaySlot = false;
    m->hookSkips = true;
}

void machine_run_original(void) {
    struct Machine *m = &gMachine;
    const uint64_t back = m->r[31];
    const uint32_t at = m->pc - 4; // the hook runs with the next instruction already set
    for (uint32_t i = 0; i < m->hookCount; i++) {
        if (m->hooks[i].address == at) {
            cpu_run_hooked(m->hooks[i].original);
            break;
        }
    }
    m->r[31] = back;
    m->pc = (uint32_t) back;
    m->nextPc = m->pc + 4;
    m->inDelaySlot = false;
    m->hookSkips = true;
}

/** The registers a function may change go back to what they were: the hooked code does not know. */
uint32_t machine_call(uint32_t address, int count, const uint32_t *arguments, uint32_t floats, uint32_t *real) {
    struct Machine *m = &gMachine;
    uint64_t r[32], f[32];
    const uint64_t hi = m->hi, lo = m->lo;
    const uint32_t fcr31 = m->fcr31, status = m->cp0[12];
    const bool skips = m->hookSkips;
    memcpy(r, m->r, sizeof(r));
    memcpy(f, m->f, sizeof(f));
    if (m->callDepth == 0 && m->callStack != 0) { // Stopped in the middle of who knows what
        m->cp0[12] = (status & ~3u) | 0x20000000u;
        m->r[29] = (uint64_t) (int64_t) (int32_t) m->callStack;
    }
    m->r[29] -= 96;
    bool leading = true; // The first floats go in registers of their own, until something else comes
    for (int i = 0; i < count; i++) {
        const bool isFloat = (floats >> i) & 1;
        leading = leading && isFloat;
        if (leading && i < 2) {
            m->f[12 + i * 2] = (m->f[12 + i * 2] & 0xFFFFFFFF00000000ull) | arguments[i];
        }
        if (i < 4) {
            m->r[4 + i] = (uint64_t) (int64_t) (int32_t) arguments[i];
        }
        m->ram[((m->r[29] + i * 4) & (RAM_SIZE - 1)) / 4] = arguments[i];
    }
    m->callDepth++;
    cpu_call(address);
    m->callDepth--;
    const uint32_t result = (uint32_t) m->r[2];
    if (real != NULL) {
        *real = (uint32_t) m->f[0];
    }
    memcpy(m->r, r, sizeof(r));
    memcpy(m->f, f, sizeof(f));
    m->hi = hi;
    m->lo = lo;
    m->fcr31 = fcr31;
    if (m->callDepth == 0 && m->callStack != 0) {
        m->cp0[12] = status;
    }
    m->hookSkips = skips;
    return result;
}

uint32_t *machine_window(uint32_t physical) {
    const uint32_t offset = physical & (WINDOW_SIZE - 1) & ~3u;
    if (physical - IMAGE_WINDOW < WINDOW_SIZE && gMachine.image != NULL) {
        return (uint32_t *) (gMachine.image + offset);
    }
    if (physical - STACK_WINDOW < WINDOW_SIZE && gMachine.stackTop != NULL) {
        return (uint32_t *) (gMachine.stackTop - WINDOW_SIZE + offset);
    }
    return NULL;
}
