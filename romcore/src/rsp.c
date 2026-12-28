// The signal processor, which runs the sound program that each game brings.
//
// Everything but the instructions only graphics programs use (reciprocals and MPEG): those programs
// are never run, since the display lists are read directly.

#include <smmintrin.h> // SSE 4.1, which Godot needs as well
#include <string.h>

#include "machine.h"

#define M gMachine
#define MAX_INSTRUCTIONS 20000000u

typedef union {
    int16_t e[8]; // element 0 is the first in memory
    __m128i all;
} Vector;

static struct {
    uint32_t r[32], pc, nextPc;
    Vector v[32];
    Vector high, middle, low; // of the accumulator, which has 48 bits
    Vector carry, notEqual, less, greater, extension; // each element is 0 or -1
} S;

static inline uint8_t *mem_byte(uint32_t address) {
    return (uint8_t *) M.sp + ((address & 0xFFF) ^ 3);
}

static inline uint16_t *mem_half(uint32_t address) {
    return (uint16_t *) M.sp + ((address & 0xFFF) / 2 ^ 1);
}

static inline uint32_t mem_read(uint32_t address, int size) {
    if (size == 4 && !(address & 3)) {
        return M.sp[(address & 0xFFF) / 4];
    }
    if (size == 2 && !(address & 1)) {
        return *mem_half(address);
    }
    uint32_t v = 0;
    for (int i = 0; i < size; i++) {
        v = v << 8 | *mem_byte(address + i);
    }
    return v;
}

static inline void mem_write(uint32_t address, uint32_t v, int size) {
    if (size == 4 && !(address & 3)) {
        M.sp[(address & 0xFFF) / 4] = v;
        return;
    }
    if (size == 2 && !(address & 1)) {
        *mem_half(address) = v;
        return;
    }
    for (int i = 0; i < size; i++) {
        *mem_byte(address + i) = v >> ((size - 1 - i) * 8);
    }
}

static inline uint8_t *vector_byte(Vector *v, uint32_t i) {
    return (uint8_t *) v->e + ((i & 15) ^ 1);
}

// The arithmetic of the accumulator, eight elements at a time

#define ZERO _mm_setzero_si128()
#define ONES _mm_set1_epi16(-1)
#define NOT(v) _mm_xor_si128(v, ONES)
#define SIGN(v) _mm_srai_epi16(v, 15)

static inline void set_acc(__m128i high, __m128i middle, __m128i low) {
    S.high.all = high;
    S.middle.all = middle;
    S.low.all = low;
}

static inline void add_acc(__m128i high, __m128i middle, __m128i low) {
    const __m128i newLow = _mm_add_epi16(S.low.all, low);
    const __m128i lowCarry = NOT(_mm_cmpeq_epi16(_mm_adds_epu16(S.low.all, low), newLow));
    const __m128i sum = _mm_add_epi16(S.middle.all, middle);
    const __m128i sumCarry = NOT(_mm_cmpeq_epi16(_mm_adds_epu16(S.middle.all, middle), sum));
    const __m128i newMiddle = _mm_sub_epi16(sum, lowCarry);
    const __m128i again = _mm_and_si128(lowCarry, _mm_cmpeq_epi16(newMiddle, ZERO));
    set_acc(_mm_sub_epi16(_mm_sub_epi16(_mm_add_epi16(S.high.all, high), sumCarry), again), newMiddle, newLow);
}

/** The upper 32 bits, clamped to 16. */
static inline __m128i get_clamped(void) {
    return _mm_packs_epi32(_mm_unpacklo_epi16(S.middle.all, S.high.all), _mm_unpackhi_epi16(S.middle.all, S.high.all));
}

static inline __m128i get_fitting(void) {
    return _mm_cmpeq_epi16(S.high.all, SIGN(S.middle.all));
}

/** The lower 16 bits, clamped as if it were a whole number. */
static inline __m128i get_clamped_low(void) {
    return _mm_blendv_epi8(NOT(SIGN(S.high.all)), S.low.all, get_fitting());
}

static inline __m128i get_clamped_unsigned(void) {
    const __m128i positive = _mm_blendv_epi8(ONES, S.middle.all, get_fitting());
    return _mm_andnot_si128(SIGN(S.high.all), positive);
}

static uint32_t pack(const Vector *low, const Vector *high) {
    return (uint32_t) _mm_movemask_epi8(_mm_packs_epi16(low->all, high != NULL ? high->all : ZERO));
}

static void unpack(uint32_t v, Vector *low, Vector *high) {
    for (int i = 0; i < 8; i++) {
        low->e[i] = -(int) (v >> i & 1);
        if (high != NULL) {
            high->e[i] = -(int) (v >> (i + 8) & 1);
        }
    }
}

#define EACH for (int i = 0; i < 8; i++)

/** Which bytes each way of repeating the elements of the second operand takes. */
static const uint8_t SHUFFLES[16][16] = {
#define E(a, b, c, d, e, f, g, h) \
    { a * 2, a * 2 + 1, b * 2, b * 2 + 1, c * 2, c * 2 + 1, d * 2, d * 2 + 1, \
      e * 2, e * 2 + 1, f * 2, f * 2 + 1, g * 2, g * 2 + 1, h * 2, h * 2 + 1 }
    E(0, 1, 2, 3, 4, 5, 6, 7), E(0, 1, 2, 3, 4, 5, 6, 7), E(0, 0, 2, 2, 4, 4, 6, 6), E(1, 1, 3, 3, 5, 5, 7, 7),
    E(0, 0, 0, 0, 4, 4, 4, 4), E(1, 1, 1, 1, 5, 5, 5, 5), E(2, 2, 2, 2, 6, 6, 6, 6), E(3, 3, 3, 3, 7, 7, 7, 7),
    E(0, 0, 0, 0, 0, 0, 0, 0), E(1, 1, 1, 1, 1, 1, 1, 1), E(2, 2, 2, 2, 2, 2, 2, 2), E(3, 3, 3, 3, 3, 3, 3, 3),
    E(4, 4, 4, 4, 4, 4, 4, 4), E(5, 5, 5, 5, 5, 5, 5, 5), E(6, 6, 6, 6, 6, 6, 6, 6), E(7, 7, 7, 7, 7, 7, 7, 7),
#undef E
};

static bool run_vector(uint32_t op) {
    const int e = (op >> 21) & 15, vt = (op >> 16) & 31, vs = (op >> 11) & 31, vd = (op >> 6) & 31;
    const Vector s = S.v[vs];
    Vector t, d;
    const __m128i a = s.all, b = _mm_shuffle_epi8(S.v[vt].all, _mm_loadu_si128((const __m128i *) SHUFFLES[e]));
    t.all = b;
    const int fn = op & 63;
    switch (fn) {
        case 0: case 1: case 8: case 9: {
            // Twice the product; only -32768 by itself needs the 33rd bit
            const __m128i low = _mm_mullo_epi16(a, b), high = _mm_mulhi_epi16(a, b);
            const __m128i low2 = _mm_add_epi16(low, low);
            const __m128i middle2 = _mm_or_si128(_mm_add_epi16(high, high), _mm_srli_epi16(low, 15));
            if (fn < 8) {
                set_acc(ZERO, ZERO, _mm_set1_epi16(-32768));
            }
            add_acc(SIGN(high), middle2, low2);
            d.all = fn & 1 ? get_clamped_unsigned() : get_clamped();
            break;
        }
        case 4: set_acc(ZERO, ZERO, _mm_mulhi_epu16(a, b)); d = S.low; break;
        case 12: add_acc(ZERO, ZERO, _mm_mulhi_epu16(a, b)); d.all = get_clamped_low(); break;
        case 5: case 13: {
            const __m128i high = _mm_sub_epi16(_mm_mulhi_epu16(a, b), _mm_and_si128(b, SIGN(a)));
            if (fn == 5) {
                set_acc(SIGN(high), high, _mm_mullo_epi16(a, b));
                d.all = high;
            } else {
                add_acc(SIGN(high), high, _mm_mullo_epi16(a, b));
                d.all = get_clamped();
            }
            break;
        }
        case 6: case 14: {
            const __m128i high = _mm_sub_epi16(_mm_mulhi_epu16(a, b), _mm_and_si128(a, SIGN(b)));
            if (fn == 6) {
                set_acc(SIGN(high), high, _mm_mullo_epi16(a, b));
                d = S.low;
            } else {
                add_acc(SIGN(high), high, _mm_mullo_epi16(a, b));
                d.all = get_clamped_low();
            }
            break;
        }
        case 7: set_acc(_mm_mulhi_epi16(a, b), _mm_mullo_epi16(a, b), ZERO); d.all = get_clamped(); break;
        case 15: add_acc(_mm_mulhi_epi16(a, b), _mm_mullo_epi16(a, b), ZERO); d.all = get_clamped(); break;
        case 16:
            S.low.all = _mm_sub_epi16(_mm_add_epi16(a, b), S.carry.all);
            d.all = _mm_adds_epi16(_mm_subs_epi16(_mm_min_epi16(a, b), S.carry.all), _mm_max_epi16(a, b));
            S.carry.all = S.notEqual.all = ZERO;
            break;
        case 17: {
            const __m128i next = _mm_sub_epi16(b, S.carry.all), clamped = _mm_subs_epi16(b, S.carry.all);
            S.low.all = _mm_sub_epi16(a, next);
            d.all = _mm_adds_epi16(_mm_subs_epi16(a, clamped), _mm_cmpgt_epi16(clamped, next));
            S.carry.all = S.notEqual.all = ZERO;
            break;
        }
        case 19: {
            const __m128i negative = SIGN(a), zero = _mm_cmpeq_epi16(a, ZERO), v = _mm_xor_si128(b, negative);
            S.low.all = _mm_andnot_si128(zero, _mm_sub_epi16(v, negative));
            d.all = _mm_andnot_si128(zero, _mm_subs_epi16(v, negative));
            break;
        }
        case 20:
            d.all = S.low.all = _mm_add_epi16(a, b);
            S.carry.all = NOT(_mm_cmpeq_epi16(_mm_adds_epu16(a, b), d.all));
            S.notEqual.all = ZERO;
            break;
        case 21:
            d.all = S.low.all = _mm_sub_epi16(a, b);
            S.carry.all = NOT(_mm_cmpeq_epi16(_mm_subs_epu16(b, a), ZERO));
            S.notEqual.all = NOT(_mm_cmpeq_epi16(d.all, ZERO));
            break;
        case 29: d.all = e == 8 ? S.high.all : e == 9 ? S.middle.all : e == 10 ? S.low.all : ZERO; break;
        case 32: case 33: case 34: case 35: {
            const __m128i equal = _mm_cmpeq_epi16(a, b), both = _mm_and_si128(S.carry.all, S.notEqual.all);
            const __m128i pick =
                fn == 32   ? _mm_or_si128(_mm_cmplt_epi16(a, b), _mm_and_si128(equal, both))
                : fn == 33 ? _mm_andnot_si128(S.notEqual.all, equal)
                : fn == 34 ? _mm_or_si128(S.notEqual.all, NOT(equal))
                           : _mm_or_si128(_mm_cmpgt_epi16(a, b), _mm_andnot_si128(both, equal));
            S.less.all = pick;
            S.greater.all = S.carry.all = S.notEqual.all = ZERO;
            d.all = S.low.all = _mm_blendv_epi8(b, a, pick);
            break;
        }
        case 36:
            EACH {
                const int16_t a = s.e[i], b = t.e[i];
                const uint32_t ua = (uint16_t) a, ub = (uint16_t) b;
                if (S.carry.e[i]) {
                    if (!S.notEqual.e[i]) {
                        const uint32_t sum = ua + ub;
                        const bool zero = (sum & 0xFFFF) == 0, over = sum > 0xFFFF;
                        S.less.e[i] = -(S.extension.e[i] ? zero || !over : zero && !over);
                    }
                    d.e[i] = S.less.e[i] ? (int16_t) -b : a;
                } else {
                    if (!S.notEqual.e[i]) {
                        S.greater.e[i] = -(ua >= ub);
                    }
                    d.e[i] = S.greater.e[i] ? b : a;
                }
                S.carry.e[i] = S.notEqual.e[i] = S.extension.e[i] = 0;
                S.low.e[i] = d.e[i];
            }
            break;
        case 37:
            EACH {
                const int32_t a = s.e[i], b = t.e[i];
                if ((a ^ b) < 0) {
                    S.carry.e[i] = -(1);
                    S.greater.e[i] = -(b < 0);
                    S.less.e[i] = -(a + b <= 0);
                    S.extension.e[i] = -(a + b == -1);
                    S.notEqual.e[i] = -(a + b != 0 && a != ~b);
                    d.e[i] = S.less.e[i] ? (int16_t) -b : (int16_t) a;
                } else {
                    S.carry.e[i] = 0;
                    S.less.e[i] = -(b < 0);
                    S.greater.e[i] = -(a - b >= 0);
                    S.extension.e[i] = 0;
                    S.notEqual.e[i] = -(a != b && a != ~b);
                    d.e[i] = (int16_t) (S.greater.e[i] ? b : a);
                }
                S.low.e[i] = d.e[i];
            }
            break;
        case 38:
            EACH {
                const int32_t a = s.e[i], b = t.e[i];
                if ((a ^ b) < 0) {
                    S.greater.e[i] = -(b < 0);
                    S.less.e[i] = -(a + b + 1 <= 0);
                    d.e[i] = (int16_t) (S.less.e[i] ? ~b : a);
                } else {
                    S.less.e[i] = -(b < 0);
                    S.greater.e[i] = -(a - b >= 0);
                    d.e[i] = (int16_t) (S.greater.e[i] ? b : a);
                }
                S.carry.e[i] = S.notEqual.e[i] = S.extension.e[i] = 0;
                S.low.e[i] = d.e[i];
            }
            break;
        case 39:
            d.all = S.low.all = _mm_blendv_epi8(b, a, S.less.all);
            S.carry.all = S.notEqual.all = ZERO;
            break;
        case 40: d.all = S.low.all = _mm_and_si128(a, b); break;
        case 41: d.all = S.low.all = NOT(_mm_and_si128(a, b)); break;
        case 42: d.all = S.low.all = _mm_or_si128(a, b); break;
        case 43: d.all = S.low.all = NOT(_mm_or_si128(a, b)); break;
        case 44: d.all = S.low.all = _mm_xor_si128(a, b); break;
        case 45: d.all = S.low.all = NOT(_mm_xor_si128(a, b)); break;
        case 51:
            S.low.all = b;
            d = S.v[vd];
            d.e[vs & 7] = t.e[vs & 7];
            break;
        case 55: case 63: return true; // no operation
        default: return false;
    }
    S.v[vd] = d;
    return true;
}

/** Between the order in the vectors and that of words of this computer. */
static inline __m128i swap_pairs(__m128i v) {
    return _mm_shufflehi_epi16(_mm_shufflelo_epi16(v, 0xB1), 0xB1);
}

static bool run_vector_load(uint32_t op) {
    const uint32_t base = S.r[(op >> 21) & 31], e = (op >> 7) & 15, kind = (op >> 11) & 31;
    const int32_t offset = (int32_t) (op << 25) >> 25;
    const int vt = (op >> 16) & 31;
    Vector *v = &S.v[vt];
    if (kind < 4) {
        const uint32_t size = 1u << kind, at = base + offset * (int32_t) size;
        if (kind != 0 && !((at | e) & 1) && e + size <= 16) {
            for (uint32_t i = 0; i < size / 2; i++) {
                v->e[e / 2 + i] = (int16_t) *mem_half(at + i * 2);
            }
            return true;
        }
        for (uint32_t i = 0; i < size && e + i < 16; i++) {
            *vector_byte(v, e + i) = *mem_byte(at + i);
        }
        return true;
    }
    uint32_t at = base + offset * (kind == 6 || kind == 7 ? 8 : 16);
    switch (kind) {
        case 4:
            if (((at & 15) | e) == 0) {
                v->all = swap_pairs(_mm_loadu_si128((const __m128i *) &M.sp[(at & 0xFFF) / 4]));
                return true;
            }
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
        if (kind != 0 && !((at | e) & 1)) {
            for (uint32_t i = 0; i < size / 2; i++) {
                *mem_half(at + i * 2) = (uint16_t) v->e[(e / 2 + i) & 7];
            }
            return true;
        }
        for (uint32_t i = 0; i < size; i++) {
            *mem_byte(at + i) = *vector_byte(v, e + i);
        }
        return true;
    }
    const uint32_t at = base + offset * (kind == 6 || kind == 7 ? 8 : 16);
    switch (kind) {
        case 4:
            if (((at & 15) | e) == 0) {
                _mm_storeu_si128((__m128i *) &M.sp[(at & 0xFFF) / 4], swap_pairs(v->all));
                return true;
            }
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
            const uint32_t v = (rd & 3) == 0 ? pack(&S.carry, &S.notEqual) : (rd & 3) == 1 ? pack(&S.less, &S.greater)
                                                                                      : pack(&S.extension, NULL);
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
            if ((rd & 3) == 0) unpack(S.r[rt], &S.carry, &S.notEqual);
            else if ((rd & 3) == 1) unpack(S.r[rt], &S.less, &S.greater);
            else unpack(S.r[rt], &S.extension, NULL);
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
