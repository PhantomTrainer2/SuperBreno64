// The main processor (VR4300), one instruction at a time.
//
// Lenient where consoles are not: floating point never raises exceptions, as in the emulators
// most hacks were made with.

#include <math.h>
#include <string.h>

#include "machine.h"

#define M gMachine
#define STATUS M.cp0[12]
#define CAUSE M.cp0[13]
#define EPC M.cp0[14]

enum { CP0_INDEX, CP0_RANDOM, CP0_ENTRY_LO0, CP0_ENTRY_LO1, CP0_CONTEXT, CP0_PAGE_MASK, CP0_WIRED, CP0_BAD_ADDRESS = 8,
       CP0_COUNT, CP0_ENTRY_HI, CP0_COMPARE, CP0_STATUS, CP0_CAUSE, CP0_EPC, CP0_PRID, CP0_CONFIG, CP0_LL_ADDRESS };
enum { EXC_INTERRUPT = 0, EXC_MODIFIED = 1, EXC_LOAD = 2, EXC_STORE = 3, EXC_SYSCALL = 8, EXC_BREAK = 9, EXC_ILLEGAL = 10,
       EXC_COPROCESSOR = 11, EXC_OVERFLOW = 12, EXC_TRAP = 13 };

static uint32_t sCurrent;   // the instruction being run
static bool sCurrentInSlot; // it is in the delay slot of a branch

static void enter_exception(uint32_t code, uint32_t vector, uint32_t at, bool inSlot) {
    if (!(STATUS & 2)) {
        EPC = inSlot ? at - 4 : at;
        CAUSE = inSlot ? CAUSE | 0x80000000u : CAUSE & 0x7FFFFFFFu;
    } else {
        vector = 0x180;
    }
    CAUSE = (CAUSE & ~0x7Cu) | (code << 2);
    STATUS |= 2;
    M.pc = 0x80000000u + vector;
    M.nextPc = M.pc + 4;
    M.inDelaySlot = false;
}

static void raise(uint32_t code) {
    if (code != EXC_SYSCALL && code != EXC_BREAK && code != EXC_COPROCESSOR) {
        M.faultCode = code;
        M.faultPc = sCurrent;
        M.faultAddress = 0;
    }
    enter_exception(code, 0x180, sCurrent, sCurrentInSlot);
}

static void raise_coprocessor(uint32_t unit) {
    raise(EXC_COPROCESSOR);
    CAUSE = (CAUSE & ~0x30000000u) | (unit << 28);
}

static void raise_tlb(uint32_t address, bool write, bool refill, bool modified) {
    M.faultCode = modified ? EXC_MODIFIED : write ? EXC_STORE : EXC_LOAD;
    M.faultPc = sCurrent;
    M.faultAddress = address;
    M.cp0[CP0_BAD_ADDRESS] = address;
    M.cp0[CP0_CONTEXT] = (M.cp0[CP0_CONTEXT] & 0xFF800000u) | ((address >> 13) << 4);
    M.cp0[CP0_ENTRY_HI] = (address & 0xFFFFE000u) | (M.cp0[CP0_ENTRY_HI] & 0xFF);
    enter_exception(modified ? EXC_MODIFIED : write ? EXC_STORE : EXC_LOAD, refill ? 0x000 : 0x180, sCurrent, sCurrentInSlot);
}

static bool translate_mapped(uint32_t address, bool write, uint32_t *out) {
    for (int i = 0; i < 32; i++) {
        const struct TlbEntry *e = &M.tlb[i];
        const uint32_t mask = e->mask | 0x1FFF;
        const bool global = e->lo[0] & e->lo[1] & 1;
        if ((address & ~mask) != (e->hi & ~mask) || (!global && (e->hi & 0xFF) != (M.cp0[CP0_ENTRY_HI] & 0xFF))) {
            continue;
        }
        const uint32_t half = (mask + 1) >> 1;
        const uint32_t lo = e->lo[(address & half) != 0];
        if (!(lo & 2)) {
            raise_tlb(address, write, false, false);
            return false;
        }
        if (write && !(lo & 4)) {
            raise_tlb(address, write, false, true);
            return false;
        }
        *out = (((lo >> 6) << 12) & ~(half - 1)) | (address & (half - 1));
        return true;
    }
    raise_tlb(address, write, true, false);
    return false;
}

static inline bool translate(uint32_t address, bool write, uint32_t *out) {
    if ((address & 0xC0000000u) == 0x80000000u) {
        *out = address & 0x1FFFFFFFu;
        return true;
    }
    return translate_mapped(address, write, out);
}

static inline bool load32(uint32_t address, uint32_t *out) {
    uint32_t at;
    if (!translate(address, false, &at)) {
        return false;
    }
    if (__builtin_expect(at < RAM_SIZE, 1)) {
        *out = M.ram[at / 4];
    } else if (at < 0x03F00000) {
        const uint32_t *word = machine_window(at);
        *out = word != NULL ? *word : 0;
    } else {
        *out = io_read(at & ~3u);
    }
    return true;
}

static inline bool store32(uint32_t address, uint32_t value, uint32_t mask) {
    uint32_t at;
    if (!translate(address, true, &at)) {
        return false;
    }
    if (at < RAM_SIZE) {
        M.ram[at / 4] = (M.ram[at / 4] & ~mask) | (value & mask);
    } else if (at >= 0x03F00000) {
        io_write(at & ~3u, value, mask);
    } else {
        uint32_t *word = machine_window(at);
        if (word != NULL) {
            *word = (*word & ~mask) | (value & mask);
        }
    }
    return true;
}

static inline bool load64(uint32_t address, uint64_t *out) {
    uint32_t high, low;
    if (!load32(address, &high) || !load32(address + 4, &low)) {
        return false;
    }
    *out = (uint64_t) high << 32 | low;
    return true;
}

static inline bool store64(uint32_t address, uint64_t value, uint64_t mask) {
    return ((uint32_t) (mask >> 32) == 0 || store32(address, value >> 32, mask >> 32))
           && ((uint32_t) mask == 0 || store32(address + 4, (uint32_t) value, (uint32_t) mask));
}

// Floating point registers

static inline bool has_wide_registers(void) {
    return (STATUS & 0x04000000) != 0;
}

static inline uint32_t get_word(int n) {
    return has_wide_registers() || !(n & 1) ? (uint32_t) M.f[n] : (uint32_t) (M.f[n & ~1] >> 32);
}

static inline void set_word(int n, uint32_t v) {
    if (has_wide_registers() || !(n & 1)) {
        M.f[n] = (M.f[n] & 0xFFFFFFFF00000000ull) | v;
    } else {
        M.f[n & ~1] = (M.f[n & ~1] & 0xFFFFFFFFull) | (uint64_t) v << 32;
    }
}

static inline uint64_t get_long(int n) {
    return M.f[has_wide_registers() ? n : n & ~1];
}

static inline void set_long(int n, uint64_t v) {
    M.f[has_wide_registers() ? n : n & ~1] = v;
}

static inline float get_single(int n) {
    const uint32_t v = get_word(n);
    float out;
    memcpy(&out, &v, 4);
    return out;
}

static inline void set_single(int n, float v) {
    uint32_t bits;
    memcpy(&bits, &v, 4);
    set_word(n, bits);
}

static inline double get_double(int n) {
    const uint64_t v = get_long(n);
    double out;
    memcpy(&out, &v, 8);
    return out;
}

static inline void set_double(int n, double v) {
    uint64_t bits;
    memcpy(&bits, &v, 8);
    set_long(n, bits);
}

static double round_to(double v, int mode) {
    switch (mode) {
        case 0: return nearbyint(v); // this computer always rounds to nearest, even on ties
        case 1: return trunc(v);
        case 2: return ceil(v);
        default: return floor(v);
    }
}

static uint32_t to_word(double v, int mode) {
    v = round_to(v, mode);
    return v >= -2147483648.0 && v <= 2147483647.0 ? (uint32_t) (int32_t) v : 0x80000000u;
}

static uint64_t to_long(double v, int mode) {
    v = round_to(v, mode);
    return v >= -9223372036854775808.0 && v < 9223372036854775808.0 ? (uint64_t) (int64_t) v : 0x8000000000000000ull;
}

static void compare(double a, double b, int condition) {
    const bool unordered = isnan(a) || isnan(b);
    const bool result = ((condition & 1) && unordered) || ((condition & 2) && !unordered && a == b)
                        || ((condition & 4) && !unordered && a < b);
    M.fcr31 = result ? M.fcr31 | 0x800000 : M.fcr31 & ~0x800000u;
}

static bool run_arithmetic(uint32_t op) {
    const int ft = (op >> 16) & 31, fs = (op >> 11) & 31, fd = (op >> 6) & 31, fn = op & 63;
    switch ((op >> 21) & 31) {
        case 16: {
            const float a = get_single(fs);
            if (fn >= 48) {
                compare(a, get_single(ft), fn & 15);
                return true;
            }
            switch (fn) {
                case 0: set_single(fd, a + get_single(ft)); return true;
                case 1: set_single(fd, a - get_single(ft)); return true;
                case 2: set_single(fd, a * get_single(ft)); return true;
                case 3: set_single(fd, a / get_single(ft)); return true;
                case 4: set_single(fd, sqrtf(a)); return true;
                case 5: set_word(fd, get_word(fs) & 0x7FFFFFFF); return true;
                case 6: set_word(fd, get_word(fs)); return true;
                case 7: set_word(fd, get_word(fs) ^ 0x80000000u); return true;
                case 8: case 9: case 10: case 11: set_long(fd, to_long(a, fn & 3)); return true;
                case 12: case 13: case 14: case 15: set_word(fd, to_word(a, fn & 3)); return true;
                case 33: set_double(fd, a); return true;
                case 36: set_word(fd, to_word(a, M.fcr31 & 3)); return true;
                case 37: set_long(fd, to_long(a, M.fcr31 & 3)); return true;
            }
            return false;
        }
        case 17: {
            const double a = get_double(fs);
            if (fn >= 48) {
                compare(a, get_double(ft), fn & 15);
                return true;
            }
            switch (fn) {
                case 0: set_double(fd, a + get_double(ft)); return true;
                case 1: set_double(fd, a - get_double(ft)); return true;
                case 2: set_double(fd, a * get_double(ft)); return true;
                case 3: set_double(fd, a / get_double(ft)); return true;
                case 4: set_double(fd, sqrt(a)); return true;
                case 5: set_long(fd, get_long(fs) & 0x7FFFFFFFFFFFFFFFull); return true;
                case 6: set_long(fd, get_long(fs)); return true;
                case 7: set_long(fd, get_long(fs) ^ 0x8000000000000000ull); return true;
                case 8: case 9: case 10: case 11: set_long(fd, to_long(a, fn & 3)); return true;
                case 12: case 13: case 14: case 15: set_word(fd, to_word(a, fn & 3)); return true;
                case 32: set_single(fd, (float) a); return true;
                case 36: set_word(fd, to_word(a, M.fcr31 & 3)); return true;
                case 37: set_long(fd, to_long(a, M.fcr31 & 3)); return true;
            }
            return false;
        }
        case 20:
            if (fn == 32) { set_single(fd, (float) (int32_t) get_word(fs)); return true; }
            if (fn == 33) { set_double(fd, (int32_t) get_word(fs)); return true; }
            return false;
        case 21:
            if (fn == 32) { set_single(fd, (float) (int64_t) get_long(fs)); return true; }
            if (fn == 33) { set_double(fd, (double) (int64_t) get_long(fs)); return true; }
            return false;
    }
    return false;
}

// System control

static uint32_t read_cp0(int n) {
    switch (n) {
        case CP0_COUNT: return (uint32_t) (M.count + M.countOffset);
        case CP0_RANDOM: return 31 - (uint32_t) (M.instructions % (32 - (M.cp0[CP0_WIRED] & 31)));
        default: return M.cp0[n];
    }
}

static void write_cp0(int n, uint32_t v) {
    switch (n) {
        case CP0_COUNT:
            M.countOffset = v - M.count;
            io_schedule(EVENT_COMPARE, (uint32_t) (M.cp0[CP0_COMPARE] - v) ? (uint32_t) (M.cp0[CP0_COMPARE] - v) : 0x100000000ull);
            break;
        case CP0_COMPARE: {
            const uint32_t left = v - read_cp0(CP0_COUNT);
            M.cp0[n] = v;
            CAUSE &= ~0x8000u;
            io_schedule(EVENT_COMPARE, left ? left : 0x100000000ull);
            break;
        }
        case CP0_STATUS:
            STATUS = v;
            M.nextEvent = 0;
            break;
        case CP0_CAUSE:
            CAUSE = (CAUSE & ~0x300u) | (v & 0x300);
            M.nextEvent = 0;
            break;
        case CP0_CONTEXT: M.cp0[n] = (v & 0xFF800000u) | (M.cp0[n] & 0x7FFFF0); break;
        case CP0_RANDOM: case CP0_BAD_ADDRESS: case CP0_PRID: break;
        default: M.cp0[n] = v; break;
    }
}

static void write_tlb(uint32_t i) {
    struct TlbEntry *e = &M.tlb[i & 31];
    e->mask = M.cp0[CP0_PAGE_MASK] & 0x1FFE000;
    e->hi = M.cp0[CP0_ENTRY_HI];
    e->lo[0] = M.cp0[CP0_ENTRY_LO0];
    e->lo[1] = M.cp0[CP0_ENTRY_LO1];
}

static bool run_control(uint32_t op) {
    const int rs = (op >> 21) & 31, rt = (op >> 16) & 31, rd = (op >> 11) & 31;
    if (rs == 0 || rs == 1) {
        M.r[rt] = (int64_t) (int32_t) read_cp0(rd);
        return true;
    }
    if (rs == 4 || rs == 5) {
        write_cp0(rd, (uint32_t) M.r[rt]);
        return true;
    }
    if (rs < 16) {
        return false;
    }
    switch (op & 63) {
        case 1: { // tlbr
            const struct TlbEntry *e = &M.tlb[M.cp0[CP0_INDEX] & 31];
            M.cp0[CP0_PAGE_MASK] = e->mask;
            M.cp0[CP0_ENTRY_HI] = e->hi;
            M.cp0[CP0_ENTRY_LO0] = e->lo[0];
            M.cp0[CP0_ENTRY_LO1] = e->lo[1];
            return true;
        }
        case 2: write_tlb(M.cp0[CP0_INDEX]); return true;
        case 6: write_tlb(read_cp0(CP0_RANDOM)); return true;
        case 8: // tlbp
            M.cp0[CP0_INDEX] = 0x80000000u;
            for (int i = 0; i < 32; i++) {
                const uint32_t mask = M.tlb[i].mask | 0x1FFF;
                if ((M.tlb[i].hi & ~mask) == (M.cp0[CP0_ENTRY_HI] & ~mask)
                    && ((M.tlb[i].lo[0] & M.tlb[i].lo[1] & 1) || (M.tlb[i].hi & 0xFF) == (M.cp0[CP0_ENTRY_HI] & 0xFF))) {
                    M.cp0[CP0_INDEX] = i;
                    break;
                }
            }
            return true;
        case 24: // eret
            if (STATUS & 4) {
                M.pc = M.cp0[30];
                STATUS &= ~4u;
            } else {
                M.pc = EPC;
                STATUS &= ~2u;
            }
            M.nextPc = M.pc + 4;
            M.inDelaySlot = false;
            M.llBit = false;
            M.nextEvent = 0;
            return true;
    }
    return false;
}

static void handle_events(void) {
    for (int i = 0; i < EVENT_COUNT; i++) {
        if (M.events[i] <= M.count) {
            io_run_event(i);
        }
    }
    M.nextEvent = UINT64_MAX;
    for (int i = 0; i < EVENT_COUNT; i++) {
        if (M.events[i] < M.nextEvent) {
            M.nextEvent = M.events[i];
        }
    }
    if ((STATUS & 7) == 1 && (STATUS & CAUSE & 0xFF00)) {
        enter_exception(EXC_INTERRUPT, 0x180, M.pc, M.inDelaySlot);
    }
}

void cpu_reset(uint32_t entry) {
    memset(M.r, 0, sizeof(M.r));
    memset(M.cp0, 0, sizeof(M.cp0));
    STATUS = 0x34000000;
    M.cp0[CP0_PRID] = 0x0B22;
    M.cp0[CP0_CONFIG] = 0x7006E463;
    M.pc = entry;
    M.nextPc = entry + 4;
    M.inDelaySlot = false;
    for (int i = 0; i < 32; i++) {
        M.tlb[i].hi = 0x80000000u; // never matches
    }
}

#define SX32(v) ((uint64_t) (int64_t) (int32_t) (v))
#define RS M.r[rs]
#define RT M.r[rt]
#define RD M.r[rd]

/** Whether the loop that goes back from this instruction only looks at the memory, and found the
 *  same as in the last time: then only an interrupt can get it out of there. */
static bool is_waiting(uint32_t target) {
    static uint32_t lastLoop;
    static uint64_t lastState, lastTime;
    // Code that goes back a little without being a loop gets here again too, but later
    const bool wentAround = sCurrent == lastLoop && M.instructions - lastTime <= (sCurrent + 8 - target) / 4;
    lastTime = M.instructions;
    for (uint32_t at = target; at != sCurrent + 8; at += 4) {
        const uint32_t op = M.ram[(at & (RAM_SIZE - 1)) / 4], fn = op & 63;
        switch (op >> 26) {
            case 0:
                if (!(fn == 0 || fn == 2 || fn == 3 || fn == 33 || (fn >= 35 && fn <= 39) || fn == 42 || fn == 43)) {
                    return false;
                }
                break;
            case 4: case 5: case 6: case 7: case 9: case 10: case 11: case 12: case 13: case 14:
            case 20: case 21: case 22: case 23:
                break;
            case 15:
                if ((op & 0x1F00) == 0x0400) { // the registers of the console change by themselves
                    return false;
                }
                break;
            case 32: case 33: case 35: case 36: case 37:
                if (((uint32_t) M.r[(op >> 21) & 31] >> 24 & 31) == 4) {
                    return false;
                }
                break;
            default: return false;
        }
    }
    uint64_t state = 0;
    for (int i = 1; i < 32; i++) {
        state = (state ^ M.r[i]) * 0x100000001B3ull;
    }
    const bool same = wentAround && state == lastState;
    // It has to go around again before the next time, as the interrupt comes back to the branch
    lastLoop = same ? 0 : sCurrent;
    lastState = state;
    return same;
}

static inline void branch(bool taken, uint32_t target, bool likely) {
    M.inDelaySlot = true;
    if (taken) {
        if (__builtin_expect(sCurrent - target <= 32, 0) && (STATUS & 1) && M.nextEvent > M.count
            && M.nextEvent != UINT64_MAX && (target == sCurrent || is_waiting(target))) {
            M.count = M.nextEvent; // Nothing happens until then
        }
        M.nextPc = target;
    } else if (likely) {
        M.pc = M.nextPc;
        M.nextPc += 4;
        M.inDelaySlot = false;
    }
}

static bool run_special(uint32_t op) {
    const int rs = (op >> 21) & 31, rt = (op >> 16) & 31, rd = (op >> 11) & 31, sa = (op >> 6) & 31;
    switch (op & 63) {
        case 0: RD = SX32((uint32_t) RT << sa); return true;
        case 2: RD = SX32((uint32_t) RT >> sa); return true;
        case 3: RD = SX32((int64_t) RT >> sa); return true;
        case 4: RD = SX32((uint32_t) RT << (RS & 31)); return true;
        case 6: RD = SX32((uint32_t) RT >> (RS & 31)); return true;
        case 7: RD = SX32((int64_t) RT >> (RS & 31)); return true;
        case 8: branch(true, (uint32_t) RS, false); return true;
        case 9: {
            const uint32_t target = (uint32_t) RS;
            RD = SX32(sCurrent + 8);
            branch(true, target, false);
            return true;
        }
        case 12: raise(EXC_SYSCALL); return true;
        case 13: raise(EXC_BREAK); return true;
        case 15: return true; // sync
        case 16: RD = M.hi; return true;
        case 17: M.hi = RS; return true;
        case 18: RD = M.lo; return true;
        case 19: M.lo = RS; return true;
        case 20: RD = RT << (RS & 63); return true;
        case 22: RD = RT >> (RS & 63); return true;
        case 23: RD = (uint64_t) ((int64_t) RT >> (RS & 63)); return true;
        case 24: {
            const int64_t v = (int64_t) (int32_t) RS * (int32_t) RT;
            M.lo = SX32(v);
            M.hi = SX32(v >> 32);
            return true;
        }
        case 25: {
            const uint64_t v = (uint64_t) (uint32_t) RS * (uint32_t) RT;
            M.lo = SX32(v);
            M.hi = SX32(v >> 32);
            return true;
        }
        case 26: {
            const int32_t a = (int32_t) RS, b = (int32_t) RT;
            if (b == 0) {
                M.lo = a < 0 ? 1 : UINT64_MAX;
                M.hi = SX32(a);
            } else {
                M.lo = SX32((int64_t) a / b);
                M.hi = SX32((int64_t) a % b);
            }
            return true;
        }
        case 27: {
            const uint32_t a = (uint32_t) RS, b = (uint32_t) RT;
            M.lo = b == 0 ? UINT64_MAX : SX32(a / b);
            M.hi = b == 0 ? SX32(a) : SX32(a % b);
            return true;
        }
        case 28: {
            const __int128 v = (__int128) (int64_t) RS * (int64_t) RT;
            M.lo = (uint64_t) v;
            M.hi = (uint64_t) (v >> 64);
            return true;
        }
        case 29: {
            const unsigned __int128 v = (unsigned __int128) RS * RT;
            M.lo = (uint64_t) v;
            M.hi = (uint64_t) (v >> 64);
            return true;
        }
        case 30: {
            const int64_t a = (int64_t) RS, b = (int64_t) RT;
            if (b == 0) {
                M.lo = a < 0 ? 1 : UINT64_MAX;
                M.hi = a;
            } else if (a == INT64_MIN && b == -1) {
                M.lo = a;
                M.hi = 0;
            } else {
                M.lo = a / b;
                M.hi = a % b;
            }
            return true;
        }
        case 31: {
            const uint64_t a = RS, b = RT;
            M.lo = b == 0 ? UINT64_MAX : a / b;
            M.hi = b == 0 ? a : a % b;
            return true;
        }
        case 32: case 34: {
            const int64_t a = (int32_t) RS, b = (int32_t) RT, v = (op & 2) ? a - b : a + b;
            if (v != (int32_t) v) {
                raise(EXC_OVERFLOW);
            } else {
                RD = (uint64_t) v;
            }
            return true;
        }
        case 33: RD = SX32((uint32_t) RS + (uint32_t) RT); return true;
        case 35: RD = SX32((uint32_t) RS - (uint32_t) RT); return true;
        case 36: RD = RS & RT; return true;
        case 37: RD = RS | RT; return true;
        case 38: RD = RS ^ RT; return true;
        case 39: RD = ~(RS | RT); return true;
        case 42: RD = (int64_t) RS < (int64_t) RT; return true;
        case 43: RD = RS < RT; return true;
        case 44: case 45: RD = RS + RT; return true;
        case 46: case 47: RD = RS - RT; return true;
        case 48: if ((int64_t) RS >= (int64_t) RT) raise(EXC_TRAP); return true;
        case 49: if (RS >= RT) raise(EXC_TRAP); return true;
        case 50: if ((int64_t) RS < (int64_t) RT) raise(EXC_TRAP); return true;
        case 51: if (RS < RT) raise(EXC_TRAP); return true;
        case 52: if (RS == RT) raise(EXC_TRAP); return true;
        case 54: if (RS != RT) raise(EXC_TRAP); return true;
        case 56: RD = RT << sa; return true;
        case 58: RD = RT >> sa; return true;
        case 59: RD = (uint64_t) ((int64_t) RT >> sa); return true;
        case 60: RD = RT << (sa + 32); return true;
        case 62: RD = RT >> (sa + 32); return true;
        case 63: RD = (uint64_t) ((int64_t) RT >> (sa + 32)); return true;
    }
    return false;
}

static bool run_register_immediate(uint32_t op) {
    const int rs = (op >> 21) & 31, kind = (op >> 16) & 31;
    const int64_t a = (int64_t) RS, imm = (int16_t) op;
    if (kind >= 8 && kind < 16) {
        const bool trap = kind == 8 ? a >= imm : kind == 9 ? (uint64_t) a >= (uint64_t) imm : kind == 10 ? a < imm
                        : kind == 11 ? (uint64_t) a < (uint64_t) imm : kind == 12 ? a == imm : a != imm;
        if (trap) {
            raise(EXC_TRAP);
        }
        return true;
    }
    if ((kind & 12) != 0) {
        return false;
    }
    if (kind & 16) {
        M.r[31] = SX32(sCurrent + 8);
    }
    branch((kind & 1) ? a >= 0 : a < 0, sCurrent + 4 + (int32_t) imm * 4, (kind & 2) != 0);
    return true;
}

static bool run_fpu(uint32_t op) {
    const int rs = (op >> 21) & 31, rt = (op >> 16) & 31, rd = (op >> 11) & 31;
    if (rs >= 16) {
        return run_arithmetic(op);
    }
    switch (rs) {
        case 0: RT = SX32(get_word(rd)); return true;
        case 1: RT = get_long(rd); return true;
        case 2: RT = rd == 31 ? SX32(M.fcr31) : 0xA00; return true;
        case 4: set_word(rd, (uint32_t) RT); return true;
        case 5: set_long(rd, RT); return true;
        case 6: if (rd == 31) M.fcr31 = (uint32_t) RT & 0x0183FFFF; return true;
        case 8:
            branch(((M.fcr31 & 0x800000) != 0) == ((op & 0x10000) != 0), sCurrent + 4 + (int16_t) op * 4, (op & 0x20000) != 0);
            return true;
    }
    return false;
}

static bool run(uint32_t op);

static bool run_hook(uint32_t op) {
    const uint32_t i = op & 0xFFFF;
    if (i >= M.hookCount || M.hooks[i].address != sCurrent) {
        return false;
    }
    const uint32_t depth = M.callDepth;
    M.hookSkips = false;
    M.callDepth++;
    M.hooks[i].function();
    M.callDepth = depth;
    if (M.hookSkips) {
        M.hookSkips = false;
        return true;
    }
    return run(M.hooks[i].original);
}

static bool run(uint32_t op) {
    const int rs = (op >> 21) & 31, rt = (op >> 16) & 31;
    const int64_t imm = (int16_t) op;
    const uint32_t at = (uint32_t) RS + (uint32_t) imm;
    uint32_t word;
    uint64_t wide;
    switch (op >> 26) {
        case 0: return run_special(op);
        case 1: return run_register_immediate(op);
        case 3: M.r[31] = SX32(sCurrent + 8); // fallthrough
        case 2: branch(true, ((sCurrent + 4) & 0xF0000000u) | (op & 0x3FFFFFF) << 2, false); return true;
        case 4: branch(RS == RT, sCurrent + 4 + (int32_t) imm * 4, false); return true;
        case 5: branch(RS != RT, sCurrent + 4 + (int32_t) imm * 4, false); return true;
        case 6: branch((int64_t) RS <= 0, sCurrent + 4 + (int32_t) imm * 4, false); return true;
        case 7: branch((int64_t) RS > 0, sCurrent + 4 + (int32_t) imm * 4, false); return true;
        case 8: {
            const int64_t v = (int64_t) (int32_t) RS + imm;
            if (v != (int32_t) v) {
                raise(EXC_OVERFLOW);
            } else {
                RT = (uint64_t) v;
            }
            return true;
        }
        case 9: RT = SX32(at); return true;
        case 10: RT = (int64_t) RS < imm; return true;
        case 11: RT = RS < (uint64_t) imm; return true;
        case 12: RT = RS & (uint16_t) op; return true;
        case 13: RT = RS | (uint16_t) op; return true;
        case 14: RT = RS ^ (uint16_t) op; return true;
        case 15: RT = SX32(op << 16); return true;
        case 16: return run_control(op);
        case 17:
            if (!(STATUS & 0x20000000)) {
                raise_coprocessor(1);
                return true;
            }
            return run_fpu(op);
        case 20: branch(RS == RT, sCurrent + 4 + (int32_t) imm * 4, true); return true;
        case 21: branch(RS != RT, sCurrent + 4 + (int32_t) imm * 4, true); return true;
        case 22: branch((int64_t) RS <= 0, sCurrent + 4 + (int32_t) imm * 4, true); return true;
        case 23: branch((int64_t) RS > 0, sCurrent + 4 + (int32_t) imm * 4, true); return true;
        case 24: case 25: RT = RS + (uint64_t) imm; return true;
        case 26: // ldl
            if (load64(at & ~7u, &wide)) {
                const int shift = (at & 7) * 8;
                RT = wide << shift | (shift ? RT & ((1ull << shift) - 1) : 0);
            }
            return true;
        case 27: // ldr
            if (load64(at & ~7u, &wide)) {
                const int shift = (7 - (at & 7)) * 8;
                RT = wide >> shift | (shift ? RT & ~(UINT64_MAX >> shift) : 0);
            }
            return true;
        case 32: if (load32(at & ~3u, &word)) RT = (int64_t) (int8_t) (word >> (24 - (at & 3) * 8)); return true;
        case 33: if (load32(at & ~3u, &word)) RT = (int64_t) (int16_t) (word >> (16 - (at & 2) * 8)); return true;
        case 34: // lwl
            if (load32(at & ~3u, &word)) {
                const int shift = (at & 3) * 8;
                RT = SX32(word << shift | ((uint32_t) RT & ((1u << shift) - 1)));
            }
            return true;
        case 35: if (load32(at, &word)) RT = SX32(word); return true;
        case 36: if (load32(at & ~3u, &word)) RT = (uint8_t) (word >> (24 - (at & 3) * 8)); return true;
        case 37: if (load32(at & ~3u, &word)) RT = (uint16_t) (word >> (16 - (at & 2) * 8)); return true;
        case 38: // lwr
            if (load32(at & ~3u, &word)) {
                const int shift = (3 - (at & 3)) * 8;
                RT = SX32(word >> shift | ((uint32_t) RT & ~(0xFFFFFFFFu >> shift)));
            }
            return true;
        case 39: if (load32(at, &word)) RT = word; return true;
        case 40: store32(at & ~3u, ((uint32_t) RT & 0xFF) * 0x01010101u, 0xFF000000u >> ((at & 3) * 8)); return true;
        case 41: store32(at & ~3u, ((uint32_t) RT & 0xFFFF) * 0x00010001u, 0xFFFF0000u >> ((at & 2) * 8)); return true;
        case 42: store32(at & ~3u, (uint32_t) RT >> ((at & 3) * 8), 0xFFFFFFFFu >> ((at & 3) * 8)); return true;
        case 43: store32(at, (uint32_t) RT, 0xFFFFFFFFu); return true;
        case 44: store64(at & ~7u, RT >> ((at & 7) * 8), UINT64_MAX >> ((at & 7) * 8)); return true;
        case 45: store64(at & ~7u, RT << ((7 - (at & 7)) * 8), UINT64_MAX << ((7 - (at & 7)) * 8)); return true;
        case 46: store32(at & ~3u, (uint32_t) RT << ((3 - (at & 3)) * 8), 0xFFFFFFFFu << ((3 - (at & 3)) * 8)); return true;
        case 47: return true; // cache
        case 48: if (load32(at, &word)) { RT = SX32(word); M.llBit = true; } return true;
        case 52: if (load64(at, &wide)) { RT = wide; M.llBit = true; } return true;
        case 55: if (load64(at, &wide)) RT = wide; return true;
        case 56:
            if (!M.llBit || store32(at, (uint32_t) RT, 0xFFFFFFFFu)) {
                RT = M.llBit;
            }
            return true;
        case 60:
            if (!M.llBit || store64(at, RT, UINT64_MAX)) {
                RT = M.llBit;
            }
            return true;
        case 63: store64(at, RT, UINT64_MAX); return true;
        case HOOK_OPCODE >> 26: return run_hook(op);
        case 49: case 53: case 57: case 61:
            if (!(STATUS & 0x20000000)) {
                raise_coprocessor(1);
                return true;
            }
            switch (op >> 26) {
                case 49: if (load32(at, &word)) set_word(rt, word); break;
                case 53: if (load64(at, &wide)) set_long(rt, wide); break;
                case 57: store32(at, get_word(rt), 0xFFFFFFFFu); break;
                default: store64(at, get_long(rt), UINT64_MAX); break;
            }
            return true;
    }
    return false;
}

static inline __attribute__((always_inline)) void step(void) {
    if (M.count >= M.nextEvent) {
        handle_events();
    }
    uint32_t op;
    sCurrent = M.pc;
    sCurrentInSlot = M.inDelaySlot;
    if (__builtin_expect((sCurrent & 0xDFFFFFFFu) - 0x80000000u < RAM_SIZE, 1)) {
        op = M.ram[(sCurrent & (RAM_SIZE - 1)) / 4];
    } else if (!load32(sCurrent, &op)) {
        return;
    }
    M.pc = M.nextPc;
    M.nextPc += 4;
    M.inDelaySlot = false;
    M.instructions++;
    M.count += M.instructions & 1;
    if (!run(op)) {
        raise(EXC_ILLEGAL);
    }
    M.r[0] = 0;
}

void cpu_run(uint32_t untilField, uint32_t untilDisplayList) {
    while (M.fields != untilField && M.displayLists != untilDisplayList && !M.failed) {
        step();
    }
}

void cpu_run_until_paused(uint32_t untilField) {
    M.paused = false;
    while (!M.paused && M.fields != untilField && !M.failed) {
        step();
    }
}

#define CALL_RETURN 0x80000010u // nothing runs there
#define MAX_CALL 20000000u

/** Goes on until the function returns to nowhere. */
static void run_to_return(uint32_t address) {
    for (uint32_t n = 0; M.pc != CALL_RETURN && !M.failed; n++) {
        if (n == MAX_CALL) {
            if (M.faultCode != 0) { // It is on its own crash screen, waiting for somebody to turn it off
                machine_fail("A propria ROM travou, como travaria em um Nintendo 64 (erro %u em 0x%08X).", M.faultCode, M.faultPc);
            } else {
                machine_fail("A funcao 0x%08X da ROM nao terminou: parou em 0x%08X.", address, M.pc);
            }
        }
        step();
    }
}

void cpu_call(uint32_t address) {
    const uint32_t pc = M.pc, nextPc = M.nextPc, current = sCurrent;
    const bool inDelaySlot = M.inDelaySlot, currentInSlot = sCurrentInSlot;
    M.pc = address;
    M.nextPc = address + 4;
    M.inDelaySlot = false;
    M.r[31] = SX32(CALL_RETURN);
    run_to_return(address);
    M.pc = pc;
    M.nextPc = nextPc;
    M.inDelaySlot = inDelaySlot;
    sCurrent = current;
    sCurrentInSlot = currentInSlot;
}

void cpu_run_hooked(uint32_t original) {
    const uint32_t address = sCurrent;
    M.r[31] = SX32(CALL_RETURN);
    if (!run(original)) {
        raise(EXC_ILLEGAL);
    }
    run_to_return(address);
    sCurrent = address;
}
