// The signal processor, which runs the sound program that each game brings.
//
// Everything but the instructions only graphics programs use (reciprocals and MPEG): those programs
// are never run, since the display lists are read directly.

#include <string.h>

#include "machine.h"

#define M gMachine
#define MAX_INSTRUCTIONS 20000000u

typedef struct {
    int16_t e[8]; // element 0 is the first in memory
} Vector;

static struct {
    uint32_t r[32], pc, nextPc;
    Vector v[32];
    int64_t acc[8];
    uint8_t carry[8], notEqual[8], less[8], greater[8], extension[8];
} S;

static inline uint8_t *mem_byte(uint32_t address) {
    return (uint8_t *) M.sp + ((address & 0xFFF) ^ 3);
}

static inline uint32_t mem_read(uint32_t address, int size) {
    if (size == 4 && !(address & 3)) {
        return M.sp[(address & 0xFFF) / 4];
    }
    uint32_t v = 0;
    for (int i = 0; i < size; i++) {
        v = v << 8 | *mem_byte(address + i);
    }
    return v;
}

static inline void mem_write(uint32_t address, uint32_t v, int size) {
    for (int i = 0; i < size; i++) {
        *mem_byte(address + i) = v >> ((size - 1 - i) * 8);
    }
}

static inline uint8_t *vector_byte(Vector *v, uint32_t i) {
    return (uint8_t *) v->e + ((i & 15) ^ 1);
}

static inline int16_t clamp16(int64_t v) {
    return v < -32768 ? -32768 : v > 32767 ? 32767 : (int16_t) v;
}

static inline int64_t wrap48(int64_t v) {
    return (int64_t) ((uint64_t) v << 16) >> 16;
}

/** The lower half of the accumulator, clamped as if it were a whole number. */
static inline int16_t clamp_low(int64_t acc) {
    const int64_t high = acc >> 16;
    return high < -32768 ? 0 : high > 32767 ? -1 : (int16_t) acc;
}

static inline int16_t clamp_unsigned(int64_t acc) {
    const int64_t high = acc >> 16;
    return high < 0 ? 0 : high > 32767 ? -1 : (int16_t) high;
}

static inline void set_low(int64_t *acc, int16_t v) {
    *acc = (int64_t) (((uint64_t) *acc & ~0xFFFFull) | (uint16_t) v);
}

static uint32_t pack(const uint8_t *low, const uint8_t *high) {
    uint32_t v = 0;
    for (int i = 0; i < 8; i++) {
        v |= (uint32_t) low[i] << i | (uint32_t) (high != NULL && high[i]) << (i + 8);
    }
    return v;
}

static void unpack(uint32_t v, uint8_t *low, uint8_t *high) {
    for (int i = 0; i < 8; i++) {
        low[i] = (v >> i) & 1;
        if (high != NULL) {
            high[i] = (v >> (i + 8)) & 1;
        }
    }
}

#define EACH for (int i = 0; i < 8; i++)

static bool run_vector(uint32_t op) {
    const int e = (op >> 21) & 15, vt = (op >> 16) & 31, vs = (op >> 11) & 31, vd = (op >> 6) & 31;
    const Vector s = S.v[vs], whole = S.v[vt];
    Vector t, d;
    EACH {
        t.e[i] = whole.e[e < 2 ? i : e < 4 ? (i & ~1) | (e & 1) : e < 8 ? (i & ~3) | (e & 3) : e & 7];
    }
    int64_t *acc = S.acc;
    const int fn = op & 63;
    switch (fn) {
        case 0: case 1:
            EACH {
                acc[i] = (int64_t) s.e[i] * t.e[i] * 2 + 0x8000;
                d.e[i] = fn == 0 ? clamp16(acc[i] >> 16) : clamp_unsigned(acc[i]);
            }
            break;
        case 4: EACH { acc[i] = ((uint32_t) (uint16_t) s.e[i] * (uint16_t) t.e[i]) >> 16; d.e[i] = (int16_t) acc[i]; } break;
        case 5: EACH { acc[i] = (int64_t) s.e[i] * (uint16_t) t.e[i]; d.e[i] = (int16_t) (acc[i] >> 16); } break;
        case 6: EACH { acc[i] = (int64_t) (uint16_t) s.e[i] * t.e[i]; d.e[i] = (int16_t) acc[i]; } break;
        case 7: EACH { acc[i] = (int64_t) s.e[i] * t.e[i] * 65536; d.e[i] = clamp16(acc[i] >> 16); } break;
        case 8: case 9:
            EACH {
                acc[i] = wrap48(acc[i] + (int64_t) s.e[i] * t.e[i] * 2);
                d.e[i] = fn == 8 ? clamp16(acc[i] >> 16) : clamp_unsigned(acc[i]);
            }
            break;
        case 12:
            EACH {
                acc[i] = wrap48(acc[i] + (((uint32_t) (uint16_t) s.e[i] * (uint16_t) t.e[i]) >> 16));
                d.e[i] = clamp_low(acc[i]);
            }
            break;
        case 13: EACH { acc[i] = wrap48(acc[i] + (int64_t) s.e[i] * (uint16_t) t.e[i]); d.e[i] = clamp16(acc[i] >> 16); } break;
        case 14: EACH { acc[i] = wrap48(acc[i] + (int64_t) (uint16_t) s.e[i] * t.e[i]); d.e[i] = clamp_low(acc[i]); } break;
        case 15: EACH { acc[i] = wrap48(acc[i] + (int64_t) s.e[i] * t.e[i] * 65536); d.e[i] = clamp16(acc[i] >> 16); } break;
        case 16: case 17:
            EACH {
                const int32_t v = fn == 16 ? s.e[i] + t.e[i] + S.carry[i] : s.e[i] - t.e[i] - S.carry[i];
                set_low(&acc[i], (int16_t) v);
                d.e[i] = clamp16(v);
                S.carry[i] = S.notEqual[i] = 0;
            }
            break;
        case 19:
            EACH {
                const int32_t v = s.e[i] < 0 ? -t.e[i] : s.e[i] == 0 ? 0 : t.e[i];
                set_low(&acc[i], (int16_t) v);
                d.e[i] = clamp16(v);
            }
            break;
        case 20: case 21:
            EACH {
                const int32_t a = (uint16_t) s.e[i], b = (uint16_t) t.e[i], v = fn == 20 ? a + b : a - b;
                S.carry[i] = (v >> 16) & 1;
                S.notEqual[i] = fn == 21 && v != 0;
                d.e[i] = (int16_t) v;
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 29: EACH { d.e[i] = e >= 8 && e <= 10 ? (int16_t) (acc[i] >> ((10 - e) * 16)) : 0; } break;
        case 32: case 33: case 34: case 35:
            EACH {
                const int16_t a = s.e[i], b = t.e[i];
                const bool both = S.carry[i] && S.notEqual[i];
                const bool pick = fn == 32 ? a < b || (a == b && both) : fn == 33 ? a == b && !S.notEqual[i]
                                : fn == 34 ? a != b || S.notEqual[i] : a > b || (a == b && !both);
                S.less[i] = pick;
                S.greater[i] = S.carry[i] = S.notEqual[i] = 0;
                d.e[i] = pick ? a : b;
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 36:
            EACH {
                const int16_t a = s.e[i], b = t.e[i];
                const uint32_t ua = (uint16_t) a, ub = (uint16_t) b;
                if (S.carry[i]) {
                    if (!S.notEqual[i]) {
                        const uint32_t sum = ua + ub;
                        const bool zero = (sum & 0xFFFF) == 0, over = sum > 0xFFFF;
                        S.less[i] = S.extension[i] ? zero || !over : zero && !over;
                    }
                    d.e[i] = S.less[i] ? (int16_t) -b : a;
                } else {
                    if (!S.notEqual[i]) {
                        S.greater[i] = ua >= ub;
                    }
                    d.e[i] = S.greater[i] ? b : a;
                }
                S.carry[i] = S.notEqual[i] = S.extension[i] = 0;
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 37:
            EACH {
                const int32_t a = s.e[i], b = t.e[i];
                if ((a ^ b) < 0) {
                    S.carry[i] = 1;
                    S.greater[i] = b < 0;
                    S.less[i] = a + b <= 0;
                    S.extension[i] = a + b == -1;
                    S.notEqual[i] = a + b != 0 && a != ~b;
                    d.e[i] = S.less[i] ? (int16_t) -b : (int16_t) a;
                } else {
                    S.carry[i] = 0;
                    S.less[i] = b < 0;
                    S.greater[i] = a - b >= 0;
                    S.extension[i] = 0;
                    S.notEqual[i] = a != b && a != ~b;
                    d.e[i] = (int16_t) (S.greater[i] ? b : a);
                }
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 38:
            EACH {
                const int32_t a = s.e[i], b = t.e[i];
                if ((a ^ b) < 0) {
                    S.greater[i] = b < 0;
                    S.less[i] = a + b + 1 <= 0;
                    d.e[i] = (int16_t) (S.less[i] ? ~b : a);
                } else {
                    S.less[i] = b < 0;
                    S.greater[i] = a - b >= 0;
                    d.e[i] = (int16_t) (S.greater[i] ? b : a);
                }
                S.carry[i] = S.notEqual[i] = S.extension[i] = 0;
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 39:
            EACH {
                d.e[i] = S.less[i] ? s.e[i] : t.e[i];
                S.carry[i] = S.notEqual[i] = 0;
                set_low(&acc[i], d.e[i]);
            }
            break;
        case 40: EACH { d.e[i] = s.e[i] & t.e[i]; set_low(&acc[i], d.e[i]); } break;
        case 41: EACH { d.e[i] = ~(s.e[i] & t.e[i]); set_low(&acc[i], d.e[i]); } break;
        case 42: EACH { d.e[i] = s.e[i] | t.e[i]; set_low(&acc[i], d.e[i]); } break;
        case 43: EACH { d.e[i] = ~(s.e[i] | t.e[i]); set_low(&acc[i], d.e[i]); } break;
        case 44: EACH { d.e[i] = s.e[i] ^ t.e[i]; set_low(&acc[i], d.e[i]); } break;
        case 45: EACH { d.e[i] = ~(s.e[i] ^ t.e[i]); set_low(&acc[i], d.e[i]); } break;
        case 51:
            EACH { set_low(&acc[i], t.e[i]); }
            d = S.v[vd];
            d.e[vs & 7] = t.e[vs & 7];
            break;
        case 55: case 63: return true; // no operation
        default: return false;
    }
    S.v[vd] = d;
    return true;
}

static bool run_vector_load(uint32_t op) {
    const uint32_t base = S.r[(op >> 21) & 31], e = (op >> 7) & 15, kind = (op >> 11) & 31;
    const int32_t offset = (int32_t) (op << 25) >> 25;
    const int vt = (op >> 16) & 31;
    Vector *v = &S.v[vt];
    if (kind < 4) {
        const uint32_t size = 1u << kind, at = base + offset * (int32_t) size;
        for (uint32_t i = 0; i < size && e + i < 16; i++) {
            *vector_byte(v, e + i) = *mem_byte(at + i);
        }
        return true;
    }
    uint32_t at = base + offset * (kind == 6 || kind == 7 ? 8 : 16);
    switch (kind) {
        case 4:
            for (uint32_t i = e; i < 16 && i < 16 + e - (at & 15); i++) {
                *vector_byte(v, i) = *mem_byte(at + i - e);
            }
            return true;
        case 5: {
            const uint32_t start = 16 - (at & 15) + e;
            for (uint32_t i = start; i < 16; i++) {
                *vector_byte(v, i) = *mem_byte((at & ~15u) + i - start);
            }
            return true;
        }
        case 6: case 7: {
            const uint32_t index = (at & 7) - e;
            for (uint32_t i = 0; i < 8; i++) {
                v->e[i] = (int16_t) (*mem_byte((at & ~7u) + ((index + i) & 15)) << (kind == 6 ? 8 : 7));
            }
            return true;
        }
        case 11: {
            const uint32_t begin = at & ~7u;
            uint32_t from = (e + (at & 8)) & 15, slice = e >> 1;
            for (uint32_t i = 0; i < 16; i += 2) {
                Vector *to = &S.v[(vt & ~7) + slice];
                *vector_byte(to, i) = *mem_byte(begin + from);
                *vector_byte(to, i + 1) = *mem_byte(begin + ((from + 1) & 15));
                from = (from + 2) & 15;
                slice = (slice + 1) & 7;
            }
            return true;
        }
    }
    return false;
}

static bool run_vector_store(uint32_t op) {
    const uint32_t base = S.r[(op >> 21) & 31], e = (op >> 7) & 15, kind = (op >> 11) & 31;
    const int32_t offset = (int32_t) (op << 25) >> 25;
    const int vt = (op >> 16) & 31;
    Vector *v = &S.v[vt];
    if (kind < 4) {
        const uint32_t size = 1u << kind, at = base + offset * (int32_t) size;
        for (uint32_t i = 0; i < size; i++) {
            *mem_byte(at + i) = *vector_byte(v, e + i);
        }
        return true;
    }
    const uint32_t at = base + offset * (kind == 6 || kind == 7 ? 8 : 16);
    switch (kind) {
        case 4:
            for (uint32_t i = 0; i < 16 - (at & 15); i++) {
                *mem_byte(at + i) = *vector_byte(v, e + i);
            }
            return true;
        case 5:
            for (uint32_t i = 0; i < (at & 15); i++) {
                *mem_byte((at & ~15u) + i) = *vector_byte(v, e + i + 16 - (at & 15));
            }
            return true;
        case 6: case 7:
            for (uint32_t i = 0; i < 8; i++) {
                const uint32_t from = (e + i) & 15;
                const bool high = (from < 8) == (kind == 6);
                *mem_byte(at + i) = (uint8_t) ((uint16_t) v->e[from & 7] >> (high ? 8 : 7));
            }
            return true;
        case 11: {
            uint32_t from = 16 - (e & ~1u), to = (at & 7) - (e & ~1u);
            for (uint32_t i = 0; i < 8; i++) {
                Vector *slice = &S.v[(vt & ~7) + i];
                *mem_byte((at & ~7u) + (to++ & 15)) = *vector_byte(slice, from++);
                *mem_byte((at & ~7u) + (to++ & 15)) = *vector_byte(slice, from++);
            }
            return true;
        }
    }
    return false;
}

static bool run_vector_move(uint32_t op) {
    const int rt = (op >> 16) & 31, rd = (op >> 11) & 31, e = (op >> 7) & 15;
    if (op & 0x02000000) {
        return run_vector(op);
    }
    switch ((op >> 21) & 31) {
        case 0:
            S.r[rt] = (uint32_t) (int16_t) (*vector_byte(&S.v[rd], e) << 8 | *vector_byte(&S.v[rd], e + 1));
            return true;
        case 2: {
            const uint32_t v = (rd & 3) == 0 ? pack(S.carry, S.notEqual) : (rd & 3) == 1 ? pack(S.less, S.greater)
                                                                                      : pack(S.extension, NULL);
            S.r[rt] = (uint32_t) (int16_t) v;
            return true;
        }
        case 4:
            *vector_byte(&S.v[rd], e) = S.r[rt] >> 8;
            if (e != 15) {
                *vector_byte(&S.v[rd], e + 1) = S.r[rt] & 0xFF;
            }
            return true;
        case 6:
            if ((rd & 3) == 0) unpack(S.r[rt], S.carry, S.notEqual);
            else if ((rd & 3) == 1) unpack(S.r[rt], S.less, S.greater);
            else unpack(S.r[rt], S.extension, NULL);
            return true;
    }
    return false;
}

void rsp_run_task(void) {
    S.pc = M.spPc & 0xFFC;
    S.nextPc = S.pc + 4;
    for (uint32_t n = 0; n < MAX_INSTRUCTIONS; n++) {
        const uint32_t at = S.pc & 0xFFC, op = M.sp[(0x1000 + at) / 4];
        S.pc = S.nextPc;
        S.nextPc += 4;
        const int rs = (op >> 21) & 31, rt = (op >> 16) & 31, rd = (op >> 11) & 31, sa = (op >> 6) & 31;
        const int32_t imm = (int16_t) op;
        const uint32_t target = at + 4 + (uint32_t) imm * 4, address = S.r[rs] + (uint32_t) imm;
        uint32_t *r = S.r;
        bool known = true;
        switch (op >> 26) {
            case 0:
                switch (op & 63) {
                    case 0: r[rd] = r[rt] << sa; break;
                    case 2: r[rd] = r[rt] >> sa; break;
                    case 3: r[rd] = (uint32_t) ((int32_t) r[rt] >> sa); break;
                    case 4: r[rd] = r[rt] << (r[rs] & 31); break;
                    case 6: r[rd] = r[rt] >> (r[rs] & 31); break;
                    case 7: r[rd] = (uint32_t) ((int32_t) r[rt] >> (r[rs] & 31)); break;
                    case 9: S.nextPc = r[rs]; r[rd] = (at + 8) & 0xFFF; break;
                    case 8: S.nextPc = r[rs]; break;
                    case 13: M.spPc = S.pc & 0xFFC; return; // done
                    case 32: case 33: r[rd] = r[rs] + r[rt]; break;
                    case 34: case 35: r[rd] = r[rs] - r[rt]; break;
                    case 36: r[rd] = r[rs] & r[rt]; break;
                    case 37: r[rd] = r[rs] | r[rt]; break;
                    case 38: r[rd] = r[rs] ^ r[rt]; break;
                    case 39: r[rd] = ~(r[rs] | r[rt]); break;
                    case 42: r[rd] = (int32_t) r[rs] < (int32_t) r[rt]; break;
                    case 43: r[rd] = r[rs] < r[rt]; break;
                    default: known = false; break;
                }
                break;
            case 1: {
                const bool taken = (rt & 1) ? (int32_t) r[rs] >= 0 : (int32_t) r[rs] < 0;
                if (rt & 16) r[31] = (at + 8) & 0xFFF;
                if (taken) S.nextPc = target;
                break;
            }
            case 3: r[31] = (at + 8) & 0xFFF; // fallthrough
            case 2: S.nextPc = op << 2; break;
            case 4: if (r[rs] == r[rt]) S.nextPc = target; break;
            case 5: if (r[rs] != r[rt]) S.nextPc = target; break;
            case 6: if ((int32_t) r[rs] <= 0) S.nextPc = target; break;
            case 7: if ((int32_t) r[rs] > 0) S.nextPc = target; break;
            case 8: case 9: r[rt] = address; break;
            case 10: r[rt] = (int32_t) r[rs] < imm; break;
            case 11: r[rt] = r[rs] < (uint32_t) imm; break;
            case 12: r[rt] = r[rs] & (uint16_t) op; break;
            case 13: r[rt] = r[rs] | (uint16_t) op; break;
            case 14: r[rt] = r[rs] ^ (uint16_t) op; break;
            case 15: r[rt] = op << 16; break;
            case 16: {
                const uint32_t reg = ((rd & 8) ? 0x04100000u : 0x04040000u) + (rd & 7) * 4;
                if (rs == 0) {
                    r[rt] = io_read(reg);
                } else if (rs == 4) {
                    io_write(reg, r[rt], 0xFFFFFFFFu);
                } else {
                    known = false;
                }
                break;
            }
            case 18: known = run_vector_move(op); break;
            case 32: r[rt] = (uint32_t) (int8_t) *mem_byte(address); break;
            case 33: r[rt] = (uint32_t) (int16_t) mem_read(address, 2); break;
            case 35: case 39: r[rt] = mem_read(address, 4); break;
            case 36: r[rt] = *mem_byte(address); break;
            case 37: r[rt] = mem_read(address, 2); break;
            case 40: *mem_byte(address) = r[rt] & 0xFF; break;
            case 41: mem_write(address, r[rt], 2); break;
            case 43: mem_write(address, r[rt], 4); break;
            case 50: known = run_vector_load(op); break;
            case 58: known = run_vector_store(op); break;
            default: known = false; break;
        }
        r[0] = 0;
        if (!known) {
            machine_fail("O som usa uma instrucao desconhecida: 0x%08X em 0x%03X.", op, at);
            return;
        }
    }
    machine_fail("O programa de som nao terminou.");
}
