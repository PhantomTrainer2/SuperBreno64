// The devices, as far as games can tell.

#include <math.h>
#include <string.h>

#include "machine.h"

#define COUNTS_PER_SECOND 46875000u
#define COUNTS_PER_FIELD (COUNTS_PER_SECOND / 60)
#define VIDEO_CLOCK 48681812u

#define SP_HALT 0x001
#define SP_BROKE 0x002
#define SP_INTR_BREAK 0x040
#define SP_SIG2 0x200
#define DP_XBUS 0x001
#define TASK 0xFC0 // in DMEM

#define M gMachine

void io_schedule(int event, uint64_t delay) {
    M.events[event] = M.count + delay;
    if (M.events[event] < M.nextEvent) {
        M.nextEvent = M.events[event];
    }
}

void io_cancel(int event) {
    M.events[event] = UINT64_MAX;
}

static void update_interrupts(void) {
    if (M.miIntr & M.miMask) {
        M.cp0[13] |= 0x400;
    } else {
        M.cp0[13] &= ~0x400u;
    }
    M.nextEvent = 0; // so that the processor looks at it now
}

void io_raise(uint32_t interrupt) {
    M.miIntr |= interrupt;
    update_interrupts();
}

static void lower(uint32_t interrupt) {
    M.miIntr &= ~interrupt;
    update_interrupts();
}

static uint32_t read_rom(uint32_t offset) {
    return offset < M.romSize ? M.rom[offset / 4] : (offset & 0xFFFC) * 0x10001u;
}

static uint8_t rom_byte(uint32_t offset) {
    return read_rom(offset & ~3u) >> (24 - (offset & 3) * 8);
}

// Cartridge

static void copy_from_cartridge(uint32_t length) {
    const uint32_t cart = M.piCart & ~1u;
    const uint32_t ram = M.piDram & 0xFFFFFE;
    if (cart >= 0x10000000 && cart < 0x1FC00000) {
        const uint32_t offset = cart - 0x10000000;
        if (((offset | ram) & 3) == 0 && offset + length + 4 <= M.romSize && ram + length + 4 <= RAM_SIZE) {
            memcpy(&M.ram[ram / 4], &M.rom[offset / 4], length & ~3u);
            for (uint32_t i = length & ~3u; i < length; i++) {
                *ram_byte(ram + i) = rom_byte(offset + i);
            }
        } else {
            for (uint32_t i = 0; i < length && ram + i < RAM_SIZE; i++) {
                *ram_byte(ram + i) = rom_byte(offset + i);
            }
        }
    } else if (cart >= 0x08000000 && cart < 0x10000000) {
        for (uint32_t i = 0; i < length && ram + i < RAM_SIZE; i++) {
            *ram_byte(ram + i) = M.sram[(cart + i) & (SRAM_SIZE - 1)];
        }
    }
}

static void copy_to_cartridge(uint32_t length) {
    const uint32_t cart = M.piCart & ~1u;
    if (cart >= 0x08000000 && cart < 0x10000000) {
        for (uint32_t i = 0; i < length; i++) {
            M.sram[(cart + i) & (SRAM_SIZE - 1)] = *ram_byte(M.piDram + i);
        }
        M.saveChanged = true;
    }
}

static void finish_cartridge_copy(uint32_t length) {
    M.piDram += length;
    M.piCart += length;
    M.piStatus |= 1;
    io_schedule(EVENT_PI, 100 + length / 8);
}

// Controllers and save

static uint8_t *pif_byte(uint32_t i) {
    return (uint8_t *) M.pif + (i ^ 3);
}

static void run_pif_command(int channel, uint32_t send, uint32_t receive, uint32_t at) {
    // at: the command; its answer comes after the bytes sent
    const uint32_t answer = at + send;
    const uint8_t command = *pif_byte(at);
    uint8_t *error = pif_byte(at - 1);
    if (channel == 4) {
        const uint32_t block = send > 1 ? *pif_byte(at + 1) * 8u % EEPROM_SIZE : 0;
        if (command == 0 || command == 0xFF) {
            const uint8_t type[3] = { 0x00, M.bigEeprom ? 0xC0 : 0x80, 0x00 };
            for (uint32_t i = 0; i < receive && i < 3; i++) {
                *pif_byte(answer + i) = type[i];
            }
        } else if (command == 4) {
            for (uint32_t i = 0; i < receive && i < 8; i++) {
                *pif_byte(answer + i) = M.eeprom[block + i];
            }
        } else if (command == 5) {
            for (uint32_t i = 0; i < 8 && i + 2 < send; i++) {
                M.eeprom[block + i] = *pif_byte(at + 2 + i);
            }
            if (receive > 0) {
                *pif_byte(answer) = 0;
            }
            M.saveChanged = true;
        } else {
            *error |= 0x80;
        }
    } else if (channel == 0 && (command == 0 || command == 0xFF)) {
        const uint8_t type[3] = { 0x05, 0x00, 0x02 }; // a controller with nothing plugged into it
        for (uint32_t i = 0; i < receive && i < 3; i++) {
            *pif_byte(answer + i) = type[i];
        }
    } else if (channel == 0 && command == 1) {
        const uint8_t state[4] = { M.buttons >> 8, M.buttons & 0xFF, (uint8_t) M.stickX, (uint8_t) M.stickY };
        for (uint32_t i = 0; i < receive && i < 4; i++) {
            *pif_byte(answer + i) = state[i];
        }
    } else {
        *error |= 0x80;
    }
}

static void run_pif(void) {
    int channel = 0;
    for (uint32_t i = 0; i < 63 && channel < 6;) {
        const uint8_t send = *pif_byte(i);
        if (send == 0xFE) {
            break;
        }
        if (send == 0xFF || send == 0xFD) {
            i++;
            continue;
        }
        if (send == 0) {
            channel++;
            i++;
            continue;
        }
        const uint32_t tx = send & 0x3F, rx = *pif_byte(i + 1) & 0x3F;
        if (i + 2 + tx + rx > 64) {
            break;
        }
        *pif_byte(i + 1) &= 0x3F;
        run_pif_command(channel, tx, rx, i + 2);
        i += 2 + tx + rx;
        channel++;
    }
}

// Sound

static uint32_t get_audio_rate(void) {
    return VIDEO_CLOCK / (M.aiRate + 1);
}

static void start_audio_buffer(void) {
    const uint32_t frames = M.aiLen[0] / 4;
    const uint64_t length = (uint64_t) frames * COUNTS_PER_SECOND / get_audio_rate();
    M.aiEnd = M.count + length;
    io_schedule(EVENT_AI, length);
}

static void write_audio(uint32_t length) {
    if (length == 0 || M.aiCount == 2) {
        return;
    }
    for (uint32_t i = 0; i < length / 4; i++) {
        const uint32_t both = M.ram[((M.aiDram + i * 4) & (RAM_SIZE - 1)) / 4];
        int16_t *frame = M.audio[M.audioWritten++ % AUDIO_CAPACITY];
        frame[0] = both >> 16;
        frame[1] = both & 0xFFFF;
    }
    M.aiLen[M.aiCount++] = length;
    if (M.aiCount == 1) {
        start_audio_buffer();
        io_raise(INTR_AI);
    }
}

// The signal processor

static uint32_t spWord(uint32_t offset) {
    return M.sp[offset / 4];
}

static void start_task(void) {
    const uint32_t type = spWord(TASK);
    if (type == 1) {
        M.displayList = spWord(TASK + 0x30);
        M.microcode = spWord(TASK + 0x18);
        M.displayLists++;
        io_schedule(EVENT_DP, 2000);
        io_schedule(EVENT_SP, 1000);
    } else {
        rsp_run_task();
        M.audioTasks++;
        io_schedule(EVENT_SP, 1000);
    }
}

static void write_sp_status(uint32_t v) {
    const bool wasHalted = (M.spStatus & SP_HALT) != 0;
    if ((v & 1) && !(v & 2)) M.spStatus &= ~SP_HALT;
    if ((v & 2) && !(v & 1)) M.spStatus |= SP_HALT;
    if (v & 4) M.spStatus &= ~SP_BROKE;
    if ((v & 8) && !(v & 0x10)) lower(INTR_SP);
    if ((v & 0x10) && !(v & 8)) io_raise(INTR_SP);
    for (int bit = 0; bit < 10; bit++) { // single step, interrupt on break and the eight signals
        const uint32_t clear = 0x20u << (bit * 2), set = 0x40u << (bit * 2);
        if ((v & clear) && !(v & set)) M.spStatus &= ~(0x20u << bit);
        if ((v & set) && !(v & clear)) M.spStatus |= 0x20u << bit;
    }
    if (wasHalted && !(M.spStatus & SP_HALT)) {
        start_task();
    }
}

static void copy_sp(uint32_t length, bool toSp) {
    const uint32_t bytes = ((length & 0xFFF) | 7) + 1, rows = ((length >> 12) & 0xFF) + 1, skip = (length >> 20) & 0xFF8;
    uint32_t mem = M.spMemAddr & 0xFF8, ram = M.spDramAddr & 0xFFFFF8;
    const uint32_t bank = M.spMemAddr & 0x1000;
    for (uint32_t row = 0; row < rows; row++) {
        for (uint32_t i = 0; i < bytes; i += 4) {
            uint32_t *inside = &M.sp[(bank | ((mem + i) & 0xFFF)) / 4], *outside = &M.ram[((ram + i) & (RAM_SIZE - 1)) / 4];
            if (toSp) {
                *inside = *outside;
            } else {
                *outside = *inside;
            }
        }
        mem += bytes;
        ram += bytes + skip;
    }
    M.spMemAddr = bank | (mem & 0xFFF);
    M.spDramAddr = ram;
}

// Registers

uint32_t io_read(uint32_t a) {
    if (a >= 0x10000000 && a < 0x1FC00000) {
        return read_rom(a - 0x10000000);
    }
    if (a >= 0x1FC007C0 && a < 0x1FC00800) {
        return M.pif[(a - 0x1FC007C0) / 4];
    }
    if (a >= 0x08000000 && a < 0x10000000) {
        const uint32_t at = a & (SRAM_SIZE - 4);
        return (uint32_t) M.sram[at] << 24 | M.sram[at + 1] << 16 | M.sram[at + 2] << 8 | M.sram[at + 3];
    }
    const uint32_t reg = (a & 0xFFFFF) / 4;
    switch (a >> 20) {
        case 0x03F: return M.rdramRegs[reg & 15];
        case 0x040:
            if (a < 0x04040000) {
                return M.sp[(a & 0x1FFF) / 4];
            }
            if ((a & 0xFFFFF) == 0x80000) {
                return M.spPc;
            }
            switch (reg & 7) {
                case 0: return M.spMemAddr;
                case 1: return M.spDramAddr;
                case 4: return M.spStatus;
                case 7: {
                    const uint32_t before = M.spSemaphore;
                    M.spSemaphore = 1;
                    return before;
                }
                default: return 0; // never busy
            }
        case 0x041:
            switch (reg) {
                case 0: return M.dpStart;
                case 1: case 2: return M.dpEnd;
                case 3: return M.dpStatus;
                default: return 0;
            }
        case 0x043:
            switch (reg & 3) {
                case 0: return M.miMode;
                case 1: return 0x02020102;
                case 2: return M.miIntr;
                default: return M.miMask;
            }
        case 0x044:
            if (reg == 4) {
                const uint64_t left = M.events[EVENT_VI] - M.count;
                const uint32_t lines = (M.vi[6] & 0x3FF) + 1;
                return left < COUNTS_PER_FIELD ? (uint32_t) ((COUNTS_PER_FIELD - left) * lines / COUNTS_PER_FIELD) & ~1u : 0;
            }
            return reg < 14 ? M.vi[reg] : 0;
        case 0x045:
            if (reg == 1) {
                return M.aiCount > 0 && M.aiEnd > M.count
                    ? (uint32_t) ((M.aiEnd - M.count) * get_audio_rate() / COUNTS_PER_SECOND) * 4 & ~7u : 0;
            }
            return reg == 3 ? (M.aiCount == 2 ? 0x80000001u : 0) | (M.aiCount > 0 ? 0x40000000u : 0) | 0x01100000u : 0;
        case 0x046:
            switch (reg) {
                case 0: return M.piDram;
                case 1: return M.piCart;
                case 4: return M.piStatus;
                default: return reg < 13 ? M.piRegs[reg] : 0;
            }
        case 0x047: return M.ri[reg & 7];
        case 0x048: return reg == 6 ? M.siStatus : reg == 0 ? M.siDram : 0;
        default: return 0;
    }
}

void io_write(uint32_t a, uint32_t v, uint32_t mask) {
    if (a >= 0x1FC007C0 && a < 0x1FC00800) {
        uint32_t *word = &M.pif[(a - 0x1FC007C0) / 4];
        *word = (*word & ~mask) | (v & mask);
        M.siStatus |= 0x1000;
        io_raise(INTR_SI);
        return;
    }
    if (a >= 0x05000000) {
        return;
    }
    const uint32_t reg = (a & 0xFFFFF) / 4;
    switch (a >> 20) {
        case 0x03F: M.rdramRegs[reg & 15] = v; break;
        case 0x040:
            if (a < 0x04040000) {
                uint32_t *word = &M.sp[(a & 0x1FFF) / 4];
                *word = (*word & ~mask) | (v & mask);
            } else if ((a & 0xFFFFF) == 0x80000) {
                M.spPc = v & 0xFFC;
            } else {
                switch (reg & 7) {
                    case 0: M.spMemAddr = v & 0x1FF8; break;
                    case 1: M.spDramAddr = v & 0xFFFFF8; break;
                    case 2: copy_sp(v, true); break;
                    case 3: copy_sp(v, false); break;
                    case 4: write_sp_status(v); break;
                    case 7: M.spSemaphore = 0; break;
                }
            }
            break;
        case 0x041:
            if (reg == 0) {
                M.dpStart = v & 0xFFFFF8;
            } else if (reg == 1) {
                M.dpEnd = v & 0xFFFFF8;
                io_schedule(EVENT_DP, 1000);
            } else if (reg == 3) {
                for (int bit = 0; bit < 3; bit++) {
                    if (v & (1u << (bit * 2))) M.dpStatus &= ~(DP_XBUS << bit);
                    if (v & (2u << (bit * 2))) M.dpStatus |= DP_XBUS << bit;
                }
            }
            break;
        case 0x043:
            if ((reg & 3) == 0) {
                M.miMode = (M.miMode & ~0x7Fu) | (v & 0x7F);
                if (v & 0x800) {
                    lower(INTR_DP);
                }
            } else if ((reg & 3) == 3) {
                for (int bit = 0; bit < 6; bit++) {
                    if (v & (1u << (bit * 2))) M.miMask &= ~(1u << bit);
                    if (v & (2u << (bit * 2))) M.miMask |= 1u << bit;
                }
                update_interrupts();
            }
            break;
        case 0x044:
            if (reg == 4) {
                lower(INTR_VI);
            } else if (reg < 14) {
                M.vi[reg] = v;
            }
            break;
        case 0x045:
            switch (reg) {
                case 0: M.aiDram = v & 0xFFFFF8; break;
                case 1: write_audio(v & 0x3FFF8); break;
                case 2: M.aiEnabled = v & 1; break;
                case 3: lower(INTR_AI); break;
                case 4: M.aiRate = v & 0x3FFF; break;
            }
            break;
        case 0x046:
            switch (reg) {
                case 0: M.piDram = v & 0xFFFFFF; break;
                case 1: M.piCart = v; break;
                case 2: copy_to_cartridge((v & 0xFFFFFF) + 1); finish_cartridge_copy((v & 0xFFFFFF) + 1); break;
                case 3: copy_from_cartridge((v & 0xFFFFFF) + 1); finish_cartridge_copy((v & 0xFFFFFF) + 1); break;
                case 4:
                    if (v & 2) {
                        lower(INTR_PI);
                    }
                    if (v & 1) {
                        M.piStatus = 0;
                        io_cancel(EVENT_PI);
                    }
                    break;
                default: if (reg < 13) M.piRegs[reg] = v; break;
            }
            break;
        case 0x047: M.ri[reg & 7] = v; break;
        case 0x048:
            if (reg == 0) {
                M.siDram = v & 0xFFFFF8;
            } else if (reg == 1) { // the answers to RAM
                run_pif();
                memcpy(&M.ram[(M.siDram & (RAM_SIZE - 1)) / 4], M.pif, 64);
                M.siStatus |= 1;
                io_schedule(EVENT_SI, 2000);
            } else if (reg == 4) { // the commands from RAM
                memcpy(M.pif, &M.ram[(M.siDram & (RAM_SIZE - 1)) / 4], 64);
                M.siStatus |= 1;
                io_schedule(EVENT_SI, 2000);
            } else if (reg == 6) {
                M.siStatus &= ~0x1000u;
                lower(INTR_SI);
            }
            break;
    }
}

void io_run_event(int event) {
    io_cancel(event);
    switch (event) {
        case EVENT_VI:
            M.fields++;
            io_schedule(EVENT_VI, COUNTS_PER_FIELD);
            io_raise(INTR_VI);
            break;
        case EVENT_COMPARE:
            io_schedule(EVENT_COMPARE, 0x100000000ull);
            M.cp0[13] |= 0x8000;
            break;
        case EVENT_PI:
            M.piStatus &= ~1u;
            io_raise(INTR_PI);
            break;
        case EVENT_SI:
            M.siStatus = 0x1000;
            io_raise(INTR_SI);
            break;
        case EVENT_AI:
            if (M.aiCount > 0) {
                M.aiLen[0] = M.aiLen[1];
                M.aiCount--;
                if (M.aiCount > 0) {
                    start_audio_buffer();
                    io_raise(INTR_AI);
                }
            }
            break;
        case EVENT_SP:
            M.spStatus |= SP_HALT | SP_BROKE | SP_SIG2;
            if (M.spStatus & SP_INTR_BREAK) {
                io_raise(INTR_SP);
            }
            break;
        case EVENT_DP:
            io_raise(INTR_DP);
            break;
    }
}
