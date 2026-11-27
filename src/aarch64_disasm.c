#include "aarch64.h"

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

static const char *reg_name(uint32_t r, bool is64, bool sp_mode, char *buf, size_t sz) {
    r &= 31u;
    if (r == 31) {
        snprintf(buf, sz, "%s", is64 ? (sp_mode ? "sp" : "xzr") : (sp_mode ? "wsp" : "wzr"));
    } else {
        snprintf(buf, sz, "%c%u", is64 ? 'x' : 'w', r);
    }
    return buf;
}

static int64_t sign_ext(uint32_t v, int bits) {
    uint64_t mask = (UINT64_C(1) << bits) - 1;
    uint64_t sign = UINT64_C(1) << (bits - 1);
    uint64_t x = (uint64_t)v & mask;
    if (x & sign) x |= ~mask;
    return (int64_t)x;
}

static const char *const SHIFT_NAMES[4] = { "lsl", "lsr", "asr", "ror" };
static const char *const EXT_NAMES[8]   = { "uxtb", "uxth", "uxtw", "uxtx", "sxtb", "sxth", "sxtw", "sxtx" };

static const char *vec_arr_name(uint32_t q, uint32_t sz) {
    static const char *const tbl[2][4] = {
        { "8b",  "4h", "2s", "1d" },
        { "16b", "8h", "4s", "2d" },
    };
    return tbl[q & 1u][sz & 3u];
}

static double decode_fp_imm8(uint32_t imm8) {
    uint64_t sign = (uint64_t)((imm8 >> 7) & 1u);
    uint64_t b    = (uint64_t)((imm8 >> 6) & 1u);
    uint64_t cd   = (uint64_t)((imm8 >> 4) & 3u);
    uint64_t efgh = (uint64_t)(imm8 & 15u);
    uint64_t exp  = ((b ^ 1u) << 10) | (b ? (0xFFu << 2) : 0u) | cd;
    uint64_t bits = (sign << 63) | (exp << 52) | (efgh << 48);
    double d = 0.0;
    memcpy(&d, &bits, sizeof(d));
    return d;
}

static bool disasm_fp_simd(uint32_t w, uint64_t pc, char *out, size_t cap) {
    char r0[16], r1[16], r2[16];
    uint32_t rd = w & 31u;
    uint32_t rn = (w >> 5) & 31u;
    uint32_t rm = (w >> 16) & 31u;
    uint32_t ra = (w >> 10) & 31u;

    /* 1. FP/SIMD Load literal: ldr s/d/q, label */
    if ((w & 0x3F000000u) == 0x1C000000u) {
        uint32_t opc = (w >> 30) & 3u;
        if (opc < 3) {
            static const char pfx[3] = { 's', 'd', 'q' };
            int64_t off = sign_ext((w >> 5) & 0x7FFFFu, 19) << 2;
            snprintf(out, cap, "ldr %c%u, 0x%" PRIx64, pfx[opc], rd, pc + (uint64_t)off);
            return true;
        }
    }

    /* 2. FP/SIMD Load/Store Pair: ldp/stp/ldnp/stnp s/d/q */
    if ((w & 0x3E000000u) == 0x2C000000u) {
        uint32_t opc = (w >> 30) & 3u;
        uint32_t mode = (w >> 23) & 3u;
        bool is_load = ((w >> 22) & 1u) != 0;
        if (opc < 3) {
            static const char pfx[3] = { 's', 'd', 'q' };
            int64_t scale = (opc == 0) ? 4 : (opc == 1) ? 8 : 16;
            int64_t off = sign_ext((w >> 15) & 0x7Fu, 7) * scale;
            uint32_t rt2 = (w >> 10) & 31u;
            const char *m = (mode == 0) ? (is_load ? "ldnp" : "stnp") : (is_load ? "ldp" : "stp");
            reg_name(rn, true, true, r2, sizeof(r2));
            if (mode == 1) snprintf(out, cap, "%s %c%u, %c%u, [%s], %lld", m, pfx[opc], rd, pfx[opc], rt2, r2, (long long)off);
            else if (mode == 3) snprintf(out, cap, "%s %c%u, %c%u, [%s, %lld]!", m, pfx[opc], rd, pfx[opc], rt2, r2, (long long)off);
            else if (off == 0) snprintf(out, cap, "%s %c%u, %c%u, [%s]", m, pfx[opc], rd, pfx[opc], rt2, r2);
            else snprintf(out, cap, "%s %c%u, %c%u, [%s, %lld]", m, pfx[opc], rd, pfx[opc], rt2, r2, (long long)off);
            return true;
        }
    }

    /* 3. FP/SIMD Single-register Load/Store */
    if ((w & 0x3E000000u) == 0x3C000000u) {
        uint32_t sz = (w >> 30) & 3u;
        uint32_t opc = (w >> 22) & 3u;
        bool is_uoff = ((w >> 24) & 1u) != 0;
        if (opc < 2 || (sz == 0 && opc >= 2)) {
            bool is_load = (opc & 1u) != 0;
            uint32_t shift = (opc >= 2) ? 4u : sz;
            static const char pfx[5] = { 'b', 'h', 's', 'd', 'q' };
            const char *m = is_load ? "ldr" : "str";
            reg_name(rn, true, true, r1, sizeof(r1));
            if (is_uoff) {
                uint64_t off = (uint64_t)((w >> 10) & 0xFFFu) << shift;
                if (off == 0) snprintf(out, cap, "%s %c%u, [%s]", m, pfx[shift], rd, r1);
                else snprintf(out, cap, "%s %c%u, [%s, 0x%" PRIx64 "]", m, pfx[shift], rd, r1, off);
                return true;
            }
            if ((w & 0x00200C00u) == 0x00200800u) {
                uint32_t opt = (w >> 13) & 7u;
                uint32_t S = (w >> 12) & 1u;
                reg_name(rm, (opt == 3 || opt == 7), false, r2, sizeof(r2));
                if (opt == 3 && S == 0) snprintf(out, cap, "%s %c%u, [%s, %s]", m, pfx[shift], rd, r1, r2);
                else if (opt == 3 && S == 1) snprintf(out, cap, "%s %c%u, [%s, %s, lsl %u]", m, pfx[shift], rd, r1, r2, shift);
                else if (S == 0) snprintf(out, cap, "%s %c%u, [%s, %s, %s]", m, pfx[shift], rd, r1, r2, EXT_NAMES[opt]);
                else snprintf(out, cap, "%s %c%u, [%s, %s, %s %u]", m, pfx[shift], rd, r1, r2, EXT_NAMES[opt], shift);
                return true;
            }
            if (((w >> 21) & 1u) == 0) {
                uint32_t mode = (w >> 10) & 3u;
                int64_t off = sign_ext((w >> 12) & 0x1FFu, 9);
                if (mode == 0) {
                    const char *um = is_load ? "ldur" : "stur";
                    if (off == 0) snprintf(out, cap, "%s %c%u, [%s]", um, pfx[shift], rd, r1);
                    else snprintf(out, cap, "%s %c%u, [%s, %lld]", um, pfx[shift], rd, r1, (long long)off);
                    return true;
                }
                if (mode == 1) { snprintf(out, cap, "%s %c%u, [%s], %lld", m, pfx[shift], rd, r1, (long long)off); return true; }
                if (mode == 3) { snprintf(out, cap, "%s %c%u, [%s, %lld]!", m, pfx[shift], rd, r1, (long long)off); return true; }
            }
        }
    }

    /* 4. Structure ld1 / st1 (multiple contiguous registers) */
    if ((w & 0xBF200000u) == 0x0C000000u && (((w >> 23) & 1u) == 1 || rm == 0)) {
        uint32_t Q = (w >> 30) & 1u;
        bool post = ((w >> 23) & 1u) != 0;
        bool is_load = ((w >> 22) & 1u) != 0;
        uint32_t op4 = (w >> 12) & 15u;
        uint32_t sz = (w >> 10) & 3u;
        int cnt = (op4 == 0x7) ? 1 : (op4 == 0xA) ? 2 : (op4 == 0x6) ? 3 : (op4 == 0x2) ? 4 : 0;
        if (cnt > 0) {
            const char *an = vec_arr_name(Q, sz);
            char vlist[96];
            size_t vp = 0;
            vp += (size_t)snprintf(vlist + vp, sizeof(vlist) - vp, "{");
            for (int i = 0; i < cnt; i++) {
                vp += (size_t)snprintf(vlist + vp, sizeof(vlist) - vp, "%sv%u.%s",
                                       i ? ", " : "", (rd + (uint32_t)i) & 31u, an);
            }
            snprintf(vlist + vp, sizeof(vlist) - vp, "}");
            reg_name(rn, true, true, r1, sizeof(r1));
            const char *m = is_load ? "ld1" : "st1";
            if (!post) {
                snprintf(out, cap, "%s %s, [%s]", m, vlist, r1);
            } else if (rm == 31) {
                snprintf(out, cap, "%s %s, [%s], %d", m, vlist, r1, cnt * (Q ? 16 : 8));
            } else {
                reg_name(rm, true, false, r2, sizeof(r2));
                snprintf(out, cap, "%s %s, [%s], %s", m, vlist, r1, r2);
            }
            return true;
        }
    }

    /* 5. Scalar FP 3-source FMA */
    if ((w & 0xFF000000u) == 0x1F000000u) {
        uint32_t ftype = (w >> 22) & 3u;
        if (ftype < 2) {
            char fp = ftype ? 'd' : 's';
            uint32_t o1b = (w >> 21) & 1u;
            uint32_t o0b = (w >> 15) & 1u;
            const char *m = (o1b == 0 && o0b == 0) ? "fmadd" : (o1b == 0 && o0b == 1) ? "fmsub" :
                            (o1b == 1 && o0b == 0) ? "fnmadd" : "fnmsub";
            snprintf(out, cap, "%s %c%u, %c%u, %c%u, %c%u", m, fp, rd, fp, rn, fp, rm, fp, ra);
            return true;
        }
    }

    /* 6. Scalar FP 2-source, 1-source, compare, select, imm, int<->FP */
    if ((w & 0x5F200000u) == 0x1E200000u) {
        uint32_t sf = (w >> 31) & 1u;
        uint32_t ftype = (w >> 22) & 3u;
        if (ftype < 2) {
            char fp = ftype ? 'd' : 's';
            /* 2-source arithmetic */
            if (sf == 0 && (w & 0x00200C00u) == 0x00200800u) {
                uint32_t op4 = (w >> 12) & 15u;
                static const char *const f2m[8] = { "fmul","fdiv","fadd","fsub","fmax","fmin","fmaxnm","fminnm" };
                if (op4 < 8) {
                    snprintf(out, cap, "%s %c%u, %c%u, %c%u", f2m[op4], fp, rd, fp, rn, fp, rm);
                    return true;
                }
            }
            /* fcsel */
            if (sf == 0 && (w & 0x00200C00u) == 0x00200C00u) {
                int cond = (int)((w >> 12) & 15u);
                snprintf(out, cap, "fcsel %c%u, %c%u, %c%u, %s", fp, rd, fp, rn, fp, rm, a64_cond_name(cond));
                return true;
            }
            /* fcmp / fcmpe */
            if (sf == 0 && (w & 0x0020FC07u) == 0x00202000u) {
                bool is_z = ((w >> 3) & 1u) != 0;
                bool is_e = ((w >> 4) & 1u) != 0;
                const char *m = is_e ? "fcmpe" : "fcmp";
                if (is_z && rm == 0) snprintf(out, cap, "%s %c%u, 0.0", m, fp, rn);
                else if (!is_z) snprintf(out, cap, "%s %c%u, %c%u", m, fp, rn, fp, rm);
                else return false;
                return true;
            }
            /* fmov imm8 */
            if (sf == 0 && (w & 0x00201FE0u) == 0x00201000u) {
                uint32_t imm8 = (w >> 13) & 0xFFu;
                double v = decode_fp_imm8(imm8);
                snprintf(out, cap, "fmov %c%u, %.17g", fp, rd, v);
                if (strchr(out, '.') == NULL && strchr(out, 'e') == NULL) {
                    size_t l = strlen(out);
                    snprintf(out + l, cap - l, ".0");
                }
                return true;
            }
            /* 1-source & fcvt */
            if (sf == 0 && (w & 0x00207C00u) == 0x00204000u) {
                uint32_t opc = (w >> 15) & 0x3Fu;
                if (ftype == 0 && opc == 5) { snprintf(out, cap, "fcvt d%u, s%u", rd, rn); return true; }
                if (ftype == 1 && opc == 4) { snprintf(out, cap, "fcvt s%u, d%u", rd, rn); return true; }
                const char *m = (opc == 0) ? "fmov" : (opc == 1) ? "fabs" : (opc == 2) ? "fneg" :
                                (opc == 3) ? "fsqrt" : (opc == 8) ? "frintn" : (opc == 9) ? "frintp" :
                                (opc == 10) ? "frintm" : (opc == 11) ? "frintz" : NULL;
                if (m) {
                    snprintf(out, cap, "%s %c%u, %c%u", m, fp, rd, fp, rn);
                    return true;
                }
            }
            /* GP <-> FP conversions and fmov */
            if ((w & 0x0020FC00u) == 0x00200000u) {
                uint32_t rmode = (w >> 19) & 3u;
                uint32_t opc = (w >> 16) & 7u;
                if (rmode == 0 && opc == 2) {
                    snprintf(out, cap, "scvtf %c%u, %s", fp, rd, reg_name(rn, sf != 0, false, r1, sizeof(r1)));
                    return true;
                }
                if (rmode == 0 && opc == 3) {
                    snprintf(out, cap, "ucvtf %c%u, %s", fp, rd, reg_name(rn, sf != 0, false, r1, sizeof(r1)));
                    return true;
                }
                if (rmode == 3 && (opc == 0 || opc == 1)) {
                    snprintf(out, cap, "%s %s, %c%u", opc ? "fcvtzu" : "fcvtzs",
                             reg_name(rd, sf != 0, false, r0, sizeof(r0)), fp, rn);
                    return true;
                }
                if (rmode == 0 && opc == 6 && sf == ftype) {
                    snprintf(out, cap, "fmov %s, %c%u", reg_name(rd, sf != 0, false, r0, sizeof(r0)), fp, rn);
                    return true;
                }
                if (rmode == 0 && opc == 7 && sf == ftype) {
                    snprintf(out, cap, "fmov %c%u, %s", fp, rd, reg_name(rn, sf != 0, false, r1, sizeof(r1)));
                    return true;
                }
            }
        }
    }

    /* 7. NEON Vector Instructions */
    uint32_t Q = (w >> 30) & 1u;
    uint32_t U = (w >> 29) & 1u;
    uint32_t sz = (w >> 22) & 3u;

    /* 7a. ext */
    if ((w & 0xBFE08400u) == 0x2E000000u) {
        const char *an = Q ? "16b" : "8b";
        uint32_t imm4 = (w >> 11) & 15u;
        snprintf(out, cap, "ext v%u.%s, v%u.%s, v%u.%s, %u", rd, an, rn, an, rm, an, imm4);
        return true;
    }

    /* 7b. tbl */
    if ((w & 0xBFE09C00u) == 0x0E000000u) {
        const char *an = Q ? "16b" : "8b";
        int cnt = (int)(((w >> 13) & 3u) + 1u);
        char vlist[96];
        size_t vp = 0;
        vp += (size_t)snprintf(vlist + vp, sizeof(vlist) - vp, "{");
        for (int i = 0; i < cnt; i++) {
            vp += (size_t)snprintf(vlist + vp, sizeof(vlist) - vp, "%sv%u.16b", i ? ", " : "", (rn + (uint32_t)i) & 31u);
        }
        snprintf(vlist + vp, sizeof(vlist) - vp, "}");
        snprintf(out, cap, "tbl v%u.%s, %s, v%u.%s", rd, an, vlist, rm, an);
        return true;
    }

    /* 7c. Permutes: uzp1/trn1/zip1/uzp2/trn2/zip2 */
    if ((w & 0xBF208C00u) == 0x0E000800u) {
        uint32_t pop = (w >> 12) & 7u;
        static const char *const pm[8] = { NULL,"uzp1","trn1","zip1",NULL,"uzp2","trn2","zip2" };
        if (pm[pop]) {
            const char *an = vec_arr_name(Q, sz);
            snprintf(out, cap, "%s v%u.%s, v%u.%s, v%u.%s", pm[pop], rd, an, rn, an, rm, an);
            return true;
        }
    }

    /* 7d. Copy / lane ops: dup, ins, umov, smov */
    if ((w & 0x9FE00400u) == 0x0E000400u) {
        uint32_t imm5 = (w >> 16) & 31u;
        if (imm5 != 0) {
            uint32_t lsz = 0;
            while (lsz < 4 && ((imm5 >> lsz) & 1u) == 0) lsz++;
            if (lsz < 4) {
                uint32_t lidx = imm5 >> (lsz + 1);
                static const char lc[4] = { 'b', 'h', 's', 'd' };
                uint32_t op_lo = (w >> 10) & 0x3Fu;
                if (U == 0 && op_lo == 0x03) { /* dup gp */
                    snprintf(out, cap, "dup v%u.%s, %s", rd, vec_arr_name(Q, lsz),
                             reg_name(rn, lsz == 3, false, r1, sizeof(r1)));
                    return true;
                }
                if (U == 0 && op_lo == 0x01) { /* dup elem */
                    snprintf(out, cap, "dup v%u.%s, v%u.%c[%u]", rd, vec_arr_name(Q, lsz), rn, lc[lsz], lidx);
                    return true;
                }
                if (U == 0 && Q == 1 && op_lo == 0x07) { /* ins gp */
                    snprintf(out, cap, "ins v%u.%c[%u], %s", rd, lc[lsz], lidx,
                             reg_name(rn, lsz == 3, false, r1, sizeof(r1)));
                    return true;
                }
                if (U == 1 && Q == 1 && (w & 0x00008400u) == 0x00000400u) { /* ins elem */
                    uint32_t imm4 = (w >> 11) & 15u;
                    snprintf(out, cap, "ins v%u.%c[%u], v%u.%c[%u]", rd, lc[lsz], lidx, rn, lc[lsz], imm4 >> lsz);
                    return true;
                }
                if (U == 0 && op_lo == 0x0F) { /* umov */
                    snprintf(out, cap, "umov %s, v%u.%c[%u]", reg_name(rd, Q != 0, false, r0, sizeof(r0)), rn, lc[lsz], lidx);
                    return true;
                }
                if (U == 0 && op_lo == 0x0B) { /* smov */
                    snprintf(out, cap, "smov %s, v%u.%c[%u]", reg_name(rd, Q != 0, false, r0, sizeof(r0)), rn, lc[lsz], lidx);
                    return true;
                }
            }
        }
    }

    /* 7e. movi */
    if ((w & 0x9FF80C00u) == 0x0F000400u) {
        uint32_t cmode = (w >> 12) & 15u;
        uint32_t abc = (w >> 16) & 7u;
        uint32_t defgh = (w >> 5) & 31u;
        uint32_t imm8 = (abc << 5) | defgh;
        if (U == 1 && Q == 1 && cmode == 0xE && imm8 == 0) {
            snprintf(out, cap, "movi v%u.2d, 0x0", rd);
            return true;
        }
        if (U == 0 && (cmode == 0xE || cmode == 0x8 || cmode == 0x0)) {
            uint32_t msz = (cmode == 0xE) ? 0u : (cmode == 0x8) ? 1u : 2u;
            snprintf(out, cap, "movi v%u.%s, 0x%x", rd, vec_arr_name(Q, msz), imm8);
            return true;
        }
    }

    /* 7f. Vector shift by immediate */
    if ((w & 0x9F800400u) == 0x0F000400u) {
        uint32_t immh = (w >> 19) & 15u;
        if (immh != 0) {
            uint32_t imm7 = (w >> 16) & 0x7Fu;
            uint32_t op5 = (w >> 11) & 31u;
            uint32_t vsz = (immh >= 8) ? 3u : (immh >= 4) ? 2u : (immh >= 2) ? 1u : 0u;
            uint32_t ebits = 8u << vsz;
            const char *an = vec_arr_name(Q, vsz);
            if (op5 == 0x0A) {
                snprintf(out, cap, "%s v%u.%s, v%u.%s, %u", U ? "sli" : "shl", rd, an, rn, an, imm7 - ebits);
                return true;
            }
            if (op5 == 0x00 || (U == 1 && op5 == 0x08)) {
                const char *m = (op5 == 0x08) ? "sri" : (U ? "ushr" : "sshr");
                snprintf(out, cap, "%s v%u.%s, v%u.%s, %u", m, rd, an, rn, an, 2u * ebits - imm7);
                return true;
            }
        }
    }

    /* 7g. Vector FP by element: fmul/fmla/fmls */
    if ((w & 0xBF800400u) == 0x0F800000u) {
        uint32_t esz = (w >> 22) & 1u;
        uint32_t L = (w >> 21) & 1u;
        uint32_t M = (w >> 20) & 1u;
        uint32_t rm4 = (w >> 16) & 15u;
        uint32_t op4 = (w >> 12) & 15u;
        uint32_t H = (w >> 11) & 1u;
        const char *m = (op4 == 1) ? "fmla" : (op4 == 5) ? "fmls" : (op4 == 9) ? "fmul" : NULL;
        if (m) {
            uint32_t vrm = (M << 4) | rm4;
            uint32_t lidx = esz ? H : ((H << 1) | L);
            const char *an = esz ? "2d" : (Q ? "4s" : "2s");
            snprintf(out, cap, "%s v%u.%s, v%u.%s, v%u.%c[%u]", m, rd, an, rn, an, vrm, esz ? 'd' : 's', lidx);
            return true;
        }
    }

    /* 7h. Across-lanes reductions */
    if ((w & 0x9F3E0C00u) == 0x0E300800u) {
        uint32_t op5 = (w >> 12) & 31u;
        const char *m = (U == 0 && op5 == 0x1B) ? "addv" :
                        (op5 == 0x0A) ? (U ? "umaxv" : "smaxv") :
                        (op5 == 0x1A) ? (U ? "uminv" : "sminv") : NULL;
        if (m && sz < 3) {
            static const char sc[3] = { 'b', 'h', 's' };
            snprintf(out, cap, "%s %c%u, v%u.%s", m, sc[sz], rd, rn, vec_arr_name(Q, sz));
            return true;
        }
    }

    /* 7i. Vector 2-reg misc */
    if ((w & 0x9F3E0C00u) == 0x0E200800u) {
        uint32_t op5 = (w >> 12) & 31u;
        const char *an = vec_arr_name(Q, sz);
        if (sz == 0 && op5 == 0x05) {
            snprintf(out, cap, "%s v%u.%s, v%u.%s", U ? "not" : "cnt", rd, an, rn, an);
            return true;
        }
        if (op5 == 0x0B) {
            snprintf(out, cap, "%s v%u.%s, v%u.%s", U ? "neg" : "abs", rd, an, rn, an);
            return true;
        }
        if (op5 == 0x00) {
            snprintf(out, cap, "%s v%u.%s, v%u.%s", U ? "rev32" : "rev64", rd, an, rn, an);
            return true;
        }
        if (U == 0 && sz == 0 && op5 == 0x01) {
            snprintf(out, cap, "rev16 v%u.%s, v%u.%s", rd, an, rn, an);
            return true;
        }
        if (op5 == 0x08 || op5 == 0x09 || (U == 0 && op5 == 0x0A)) {
            const char *m = (op5 == 0x08) ? (U ? "cmge" : "cmgt") :
                            (op5 == 0x09) ? (U ? "cmle" : "cmeq") : "cmlt";
            snprintf(out, cap, "%s v%u.%s, v%u.%s, 0", m, rd, an, rn, an);
            return true;
        }
        /* FP 2-reg misc */
        uint32_t sz_hi = (sz >> 1) & 1u;
        uint32_t sz_lo = sz & 1u;
        const char *fan = sz_lo ? "2d" : (Q ? "4s" : "2s");
        const char *fm = (sz_hi == 1 && op5 == 0x0F) ? (U ? "fneg" : "fabs") :
                         (U == 1 && sz_hi == 1 && op5 == 0x1F) ? "fsqrt" :
                         (sz_hi == 0 && op5 == 0x1D) ? (U ? "ucvtf" : "scvtf") :
                         (sz_hi == 1 && op5 == 0x1B) ? (U ? "fcvtzu" : "fcvtzs") : NULL;
        if (fm) {
            snprintf(out, cap, "%s v%u.%s, v%u.%s", fm, rd, fan, rn, fan);
            return true;
        }
    }

    /* 7j. Vector 3-same (bitwise, integer, FP) */
    if ((w & 0x9F200400u) == 0x0E200400u) {
        uint32_t op5 = (w >> 11) & 31u;
        if (op5 == 0x03) {
            static const char *const bm[8] = { "and","bic","orr","orn","eor","bsl","bit","bif" };
            const char *an = Q ? "16b" : "8b";
            if (U == 0 && sz == 2 && rn == rm) {
                snprintf(out, cap, "mov v%u.%s, v%u.%s", rd, an, rn, an);
            } else {
                snprintf(out, cap, "%s v%u.%s, v%u.%s, v%u.%s", bm[(U << 2) | sz], rd, an, rn, an, rm, an);
            }
            return true;
        }
        const char *im = NULL;
        if (U == 0 && op5 == 0x10) im = "add";
        else if (U == 1 && op5 == 0x10) im = "sub";
        else if (U == 0 && op5 == 0x13) im = "mul";
        else if (U == 0 && op5 == 0x12) im = "mla";
        else if (U == 1 && op5 == 0x12) im = "mls";
        else if (op5 == 0x01) im = U ? "uqadd" : "sqadd";
        else if (op5 == 0x05) im = U ? "uqsub" : "sqsub";
        else if (op5 == 0x0C) im = U ? "umax" : "smax";
        else if (op5 == 0x0D) im = U ? "umin" : "smin";
        else if (op5 == 0x11) im = U ? "cmeq" : "cmtst";
        else if (op5 == 0x06) im = U ? "cmhi" : "cmgt";
        else if (op5 == 0x07) im = U ? "cmhs" : "cmge";
        else if (op5 == 0x08) im = U ? "ushl" : "sshl";
        else if (U == 0 && op5 == 0x17) im = "addp";
        if (im) {
            const char *an = vec_arr_name(Q, sz);
            snprintf(out, cap, "%s v%u.%s, v%u.%s, v%u.%s", im, rd, an, rn, an, rm, an);
            return true;
        }
        uint32_t sz_hi = (sz >> 1) & 1u;
        uint32_t sz_lo = sz & 1u;
        const char *fan = sz_lo ? "2d" : (Q ? "4s" : "2s");
        const char *fm = NULL;
        if (U == 0 && op5 == 0x1A) fm = sz_hi ? "fsub" : "fadd";
        else if (U == 1 && sz_hi == 0 && op5 == 0x1A) fm = "faddp";
        else if (U == 1 && sz_hi == 0 && op5 == 0x1B) fm = "fmul";
        else if (U == 1 && sz_hi == 0 && op5 == 0x1F) fm = "fdiv";
        else if (U == 0 && op5 == 0x19) fm = sz_hi ? "fmls" : "fmla";
        else if (U == 0 && op5 == 0x1E) fm = sz_hi ? "fmin" : "fmax";
        else if (U == 0 && op5 == 0x18) fm = sz_hi ? "fminnm" : "fmaxnm";
        else if (U == 0 && sz_hi == 0 && op5 == 0x1C) fm = "fcmeq";
        else if (U == 1 && op5 == 0x1C) fm = sz_hi ? "fcmgt" : "fcmge";
        if (fm) {
            snprintf(out, cap, "%s v%u.%s, v%u.%s, v%u.%s", fm, rd, fan, rn, fan, rm, fan);
            return true;
        }
    }

    return false;
}

static const char *barrier_opt_name(uint32_t crm, char *buf, size_t sz) {
    static const struct { uint32_t v; const char *n; } tbl[] = {
        { 1, "oshld" }, { 2, "oshst" }, { 3, "osh" },
        { 5, "nshld" }, { 6, "nshst" }, { 7, "nsh" },
        { 9, "ishld" }, { 10, "ishst" }, { 11, "ish" },
        { 13, "ld" },   { 14, "st" },    { 15, "sy" },
    };
    for (size_t i = 0; i < sizeof(tbl) / sizeof(tbl[0]); i++) {
        if (tbl[i].v == crm) { snprintf(buf, sz, "%s", tbl[i].n); return buf; }
    }
    snprintf(buf, sz, "0x%x", crm);
    return buf;
}

void a64_disasm_one(uint32_t w, uint64_t pc, char *out, size_t cap) {
    char r0[16], r1[16], r2[16], r3[16], sys[32];

    uint32_t rd  = w & 31u;
    uint32_t rn  = (w >> 5) & 31u;
    uint32_t rm  = (w >> 16) & 31u;
    uint32_t ra  = (w >> 10) & 31u;
    bool sf      = (w >> 31) != 0;

    /* ---- 1. Hints, Barriers, System, Exceptions, Uncond Reg Branches ---- */
    if (w == 0xD503201Fu) { snprintf(out, cap, "nop"); return; }
    if (w == 0xD503203Fu) { snprintf(out, cap, "yield"); return; }
    if (w == 0xD503205Fu) { snprintf(out, cap, "wfe"); return; }
    if (w == 0xD503207Fu) { snprintf(out, cap, "wfi"); return; }
    if (w == 0xD503209Fu) { snprintf(out, cap, "sev"); return; }
    if (w == 0xD50320BFu) { snprintf(out, cap, "sevl"); return; }
    if (w == 0xD69F03E0u) { snprintf(out, cap, "eret"); return; }

    /* Barriers */
    if ((w & 0xFFFFF0FFu) == 0xD503305Fu) {
        uint32_t crm = (w >> 8) & 15u;
        if (crm == 15) snprintf(out, cap, "clrex");
        else snprintf(out, cap, "clrex 0x%x", crm);
        return;
    }
    if ((w & 0xFFFFF0FFu) == 0xD503309Fu) {
        snprintf(out, cap, "dsb %s", barrier_opt_name((w >> 8) & 15u, sys, sizeof(sys)));
        return;
    }
    if ((w & 0xFFFFF0FFu) == 0xD50330BFu) {
        snprintf(out, cap, "dmb %s", barrier_opt_name((w >> 8) & 15u, sys, sizeof(sys)));
        return;
    }
    if ((w & 0xFFFFF0FFu) == 0xD50330DFu) {
        uint32_t crm = (w >> 8) & 15u;
        if (crm == 15) snprintf(out, cap, "isb");
        else snprintf(out, cap, "isb %s", barrier_opt_name(crm, sys, sizeof(sys)));
        return;
    }

    /* MSR PSTATE immediate */
    if ((w & 0xFFF8F01Fu) == 0xD500401Fu) {
        uint32_t op1 = (w >> 16) & 7u;
        uint32_t crm = (w >> 8) & 15u;
        uint32_t op2 = (w >> 5) & 7u;
        if (op1 == 0 && op2 == 5) { snprintf(out, cap, "msr spsel, 0x%x", crm); return; }
        if (op1 == 3 && op2 == 6) { snprintf(out, cap, "msr daifset, 0x%x", crm); return; }
        if (op1 == 3 && op2 == 7) { snprintf(out, cap, "msr daifclr, 0x%x", crm); return; }
    }

    /* MRS / MSR system register */
    if ((w & 0xFFF00000u) == 0xD5300000u) {
        uint32_t enc = (w >> 5) & 0x7FFFu;
        snprintf(out, cap, "mrs %s, %s", reg_name(rd, true, false, r0, sizeof(r0)),
                 a64_sysreg_name(enc, sys, sizeof(sys)));
        return;
    }
    if ((w & 0xFFF00000u) == 0xD5100000u) {
        uint32_t enc = (w >> 5) & 0x7FFFu;
        snprintf(out, cap, "msr %s, %s", a64_sysreg_name(enc, sys, sizeof(sys)),
                 reg_name(rd, true, false, r0, sizeof(r0)));
        return;
    }

    /* Exception generation */
    if ((w & 0xFFE0001Fu) == 0xD4000001u) { snprintf(out, cap, "svc 0x%x", (w >> 5) & 0xFFFFu); return; }
    if ((w & 0xFFE0001Fu) == 0xD4000002u) { snprintf(out, cap, "hvc 0x%x", (w >> 5) & 0xFFFFu); return; }
    if ((w & 0xFFE0001Fu) == 0xD4000003u) { snprintf(out, cap, "smc 0x%x", (w >> 5) & 0xFFFFu); return; }
    if ((w & 0xFFE0001Fu) == 0xD4200000u) { snprintf(out, cap, "brk 0x%x", (w >> 5) & 0xFFFFu); return; }
    if ((w & 0xFFE0001Fu) == 0xD4400000u) { snprintf(out, cap, "hlt 0x%x", (w >> 5) & 0xFFFFu); return; }

    /* Unconditional branch register */
    if ((w & 0xFFFFFC1Fu) == 0xD61F0000u) { snprintf(out, cap, "br %s", reg_name(rn, true, false, r0, sizeof(r0))); return; }
    if ((w & 0xFFFFFC1Fu) == 0xD63F0000u) { snprintf(out, cap, "blr %s", reg_name(rn, true, false, r0, sizeof(r0))); return; }
    if ((w & 0xFFFFFC1Fu) == 0xD65F0000u) {
        if (rn == 30) snprintf(out, cap, "ret");
        else snprintf(out, cap, "ret %s", reg_name(rn, true, false, r0, sizeof(r0)));
        return;
    }

    /* ---- 2. Branches ---- */
    /* B / BL */
    if ((w & 0x7C000000u) == 0x14000000u) {
        int64_t off = sign_ext(w & 0x03FFFFFFu, 26) << 2;
        snprintf(out, cap, "%s 0x%" PRIx64, (w >> 31) ? "bl" : "b", pc + (uint64_t)off);
        return;
    }
    /* B.cond */
    if ((w & 0xFF000010u) == 0x54000000u) {
        int64_t off = sign_ext((w >> 5) & 0x7FFFFu, 19) << 2;
        snprintf(out, cap, "b.%s 0x%" PRIx64, a64_cond_name((int)(w & 15u)), pc + (uint64_t)off);
        return;
    }
    /* CBZ / CBNZ */
    if ((w & 0x7E000000u) == 0x34000000u) {
        int64_t off = sign_ext((w >> 5) & 0x7FFFFu, 19) << 2;
        snprintf(out, cap, "%s %s, 0x%" PRIx64, ((w >> 24) & 1u) ? "cbnz" : "cbz",
                 reg_name(rd, sf, false, r0, sizeof(r0)), pc + (uint64_t)off);
        return;
    }
    /* TBZ / TBNZ */
    if ((w & 0x7E000000u) == 0x36000000u) {
        uint32_t bnum = ((w >> 31) << 5) | ((w >> 19) & 31u);
        int64_t off = sign_ext((w >> 5) & 0x3FFFu, 14) << 2;
        snprintf(out, cap, "%s %s, %u, 0x%" PRIx64, ((w >> 24) & 1u) ? "tbnz" : "tbz",
                 reg_name(rd, (bnum >= 32), false, r0, sizeof(r0)), bnum, pc + (uint64_t)off);
        return;
    }

    /* ---- 3. Data Processing — Immediate ---- */
    /* ADR / ADRP */
    if ((w & 0x1F000000u) == 0x10000000u) {
        uint32_t immlo = (w >> 29) & 3u;
        uint32_t immhi = (w >> 5) & 0x7FFFFu;
        int64_t imm21 = sign_ext((immhi << 2) | immlo, 21);
        if (w >> 31) {
            uint64_t tgt = (pc & ~UINT64_C(0xFFF)) + (uint64_t)(imm21 << 12);
            snprintf(out, cap, "adrp %s, 0x%" PRIx64, reg_name(rd, true, false, r0, sizeof(r0)), tgt);
        } else {
            snprintf(out, cap, "adr %s, 0x%" PRIx64, reg_name(rd, true, false, r0, sizeof(r0)), pc + (uint64_t)imm21);
        }
        return;
    }
    /* Add/Sub immediate */
    if ((w & 0x1F800000u) == 0x11000000u) {
        bool is_sub = ((w >> 30) & 1u) != 0;
        bool S      = ((w >> 29) & 1u) != 0;
        uint32_t sh = (w >> 22) & 1u;
        uint32_t imm12 = (w >> 10) & 0xFFFu;
        if (!is_sub && !S && sh == 0 && imm12 == 0 && (rd == 31 || rn == 31)) {
            snprintf(out, cap, "mov %s, %s", reg_name(rd, sf, true, r0, sizeof(r0)),
                     reg_name(rn, sf, true, r1, sizeof(r1)));
            return;
        }
        uint32_t val = sh ? (imm12 << 12) : imm12;
        if (S && rd == 31) {
            snprintf(out, cap, "%s %s, 0x%x", is_sub ? "cmp" : "cmn",
                     reg_name(rn, sf, true, r1, sizeof(r1)), val);
            return;
        }
        const char *m = is_sub ? (S ? "subs" : "sub") : (S ? "adds" : "add");
        snprintf(out, cap, "%s %s, %s, 0x%x", m,
                 reg_name(rd, sf, !S, r0, sizeof(r0)),
                 reg_name(rn, sf, true, r1, sizeof(r1)), val);
        return;
    }
    /* Logical immediate */
    if ((w & 0x1F800000u) == 0x12000000u) {
        uint32_t opc  = (w >> 29) & 3u;
        uint32_t n    = (w >> 22) & 1u;
        uint32_t immr = (w >> 16) & 0x3Fu;
        uint32_t imms = (w >> 10) & 0x3Fu;
        uint64_t val = 0;
        if (a64_decode_bitmask_imm(n, immr, imms, sf ? 64 : 32, &val)) {
            if (opc == 1 && rn == 31) {
                snprintf(out, cap, "mov %s, 0x%" PRIx64, reg_name(rd, sf, true, r0, sizeof(r0)), val);
                return;
            }
            if (opc == 3 && rd == 31) {
                snprintf(out, cap, "tst %s, 0x%" PRIx64, reg_name(rn, sf, false, r1, sizeof(r1)), val);
                return;
            }
            static const char *const lm[4] = { "and", "orr", "eor", "ands" };
            snprintf(out, cap, "%s %s, %s, 0x%" PRIx64, lm[opc],
                     reg_name(rd, sf, opc != 3, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)), val);
            return;
        }
    }
    /* Move wide (MOVN / MOVZ / MOVK) */
    if ((w & 0x1F800000u) == 0x12800000u) {
        uint32_t opc = (w >> 29) & 3u;
        uint32_t hw  = (w >> 21) & 3u;
        uint32_t imm16 = (w >> 5) & 0xFFFFu;
        if (opc != 1 && (sf || hw < 2)) {
            const char *m = (opc == 0) ? "movn" : (opc == 2) ? "movz" : "movk";
            if (hw == 0) {
                snprintf(out, cap, "%s %s, 0x%x", m, reg_name(rd, sf, false, r0, sizeof(r0)), imm16);
            } else {
                snprintf(out, cap, "%s %s, 0x%x, lsl %u", m, reg_name(rd, sf, false, r0, sizeof(r0)), imm16, hw * 16);
            }
            return;
        }
    }
    /* Bitfield */
    if ((w & 0x1F800000u) == 0x13000000u) {
        uint32_t opc  = (w >> 29) & 3u;
        uint32_t n    = (w >> 22) & 1u;
        uint32_t immr = (w >> 16) & 0x3Fu;
        uint32_t imms = (w >> 10) & 0x3Fu;
        uint32_t width = sf ? 64u : 32u;
        if (opc < 3 && n == (sf ? 1u : 0u)) {
            if (opc == 2 && imms + 1 == immr && imms != width - 1) {
                snprintf(out, cap, "lsl %s, %s, %u", reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rn, sf, false, r1, sizeof(r1)), width - 1 - imms);
                return;
            }
            if ((opc == 0 || opc == 2) && imms == width - 1) {
                snprintf(out, cap, "%s %s, %s, %u", opc == 0 ? "asr" : "lsr",
                         reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rn, sf, false, r1, sizeof(r1)), immr);
                return;
            }
            static const char *const bm[3] = { "sbfm", "bfm", "ubfm" };
            snprintf(out, cap, "%s %s, %s, %u, %u", bm[opc],
                     reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)), immr, imms);
            return;
        }
    }
    /* Extract */
    if ((w & 0x7FA00000u) == 0x13800000u) {
        uint32_t n = (w >> 22) & 1u;
        uint32_t imms = (w >> 10) & 0x3Fu;
        if (n == (sf ? 1u : 0u)) {
            if (rn == rm) {
                snprintf(out, cap, "ror %s, %s, %u", reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rn, sf, false, r1, sizeof(r1)), imms);
            } else {
                snprintf(out, cap, "extr %s, %s, %s, %u", reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rn, sf, false, r1, sizeof(r1)),
                         reg_name(rm, sf, false, r2, sizeof(r2)), imms);
            }
            return;
        }
    }

    /* ---- 4. Data Processing — Register ---- */
    /* Logical shifted register */
    if ((w & 0x1F000000u) == 0x0A000000u) {
        uint32_t opc = (w >> 29) & 3u;
        uint32_t sh  = (w >> 22) & 3u;
        uint32_t n   = (w >> 21) & 1u;
        uint32_t amt = (w >> 10) & 0x3Fu;
        if (opc == 1 && n == 0 && rn == 31 && sh == 0 && amt == 0) {
            snprintf(out, cap, "mov %s, %s", reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rm, sf, false, r2, sizeof(r2)));
            return;
        }
        if (opc == 1 && n == 1 && rn == 31) {
            if (sh == 0 && amt == 0) {
                snprintf(out, cap, "mvn %s, %s", reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rm, sf, false, r2, sizeof(r2)));
            } else {
                snprintf(out, cap, "mvn %s, %s, %s %u", reg_name(rd, sf, false, r0, sizeof(r0)),
                         reg_name(rm, sf, false, r2, sizeof(r2)), SHIFT_NAMES[sh], amt);
            }
            return;
        }
        if (opc == 3 && n == 0 && rd == 31) {
            if (sh == 0 && amt == 0) {
                snprintf(out, cap, "tst %s, %s", reg_name(rn, sf, false, r1, sizeof(r1)),
                         reg_name(rm, sf, false, r2, sizeof(r2)));
            } else {
                snprintf(out, cap, "tst %s, %s, %s %u", reg_name(rn, sf, false, r1, sizeof(r1)),
                         reg_name(rm, sf, false, r2, sizeof(r2)), SHIFT_NAMES[sh], amt);
            }
            return;
        }
        static const char *const lm[8] = { "and","bic","orr","orn","eor","eon","ands","bics" };
        if (sh == 0 && amt == 0) {
            snprintf(out, cap, "%s %s, %s, %s", lm[(opc << 1) | n],
                     reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)),
                     reg_name(rm, sf, false, r2, sizeof(r2)));
        } else {
            snprintf(out, cap, "%s %s, %s, %s, %s %u", lm[(opc << 1) | n],
                     reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)),
                     reg_name(rm, sf, false, r2, sizeof(r2)), SHIFT_NAMES[sh], amt);
        }
        return;
    }
    /* Add/Sub shifted or extended register */
    if ((w & 0x1F000000u) == 0x0B000000u) {
        bool is_sub = ((w >> 30) & 1u) != 0;
        bool S      = ((w >> 29) & 1u) != 0;
        bool is_ext = ((w >> 21) & 1u) != 0;
        if (!is_ext) {
            uint32_t sh  = (w >> 22) & 3u;
            uint32_t amt = (w >> 10) & 0x3Fu;
            if (sh < 3) {
                if (S && rd == 31) {
                    if (sh == 0 && amt == 0) {
                        snprintf(out, cap, "%s %s, %s", is_sub ? "cmp" : "cmn",
                                 reg_name(rn, sf, false, r1, sizeof(r1)),
                                 reg_name(rm, sf, false, r2, sizeof(r2)));
                    } else {
                        snprintf(out, cap, "%s %s, %s, %s %u", is_sub ? "cmp" : "cmn",
                                 reg_name(rn, sf, false, r1, sizeof(r1)),
                                 reg_name(rm, sf, false, r2, sizeof(r2)), SHIFT_NAMES[sh], amt);
                    }
                    return;
                }
                const char *m = is_sub ? (S ? "subs" : "sub") : (S ? "adds" : "add");
                if (sh == 0 && amt == 0) {
                    snprintf(out, cap, "%s %s, %s, %s", m,
                             reg_name(rd, sf, false, r0, sizeof(r0)),
                             reg_name(rn, sf, false, r1, sizeof(r1)),
                             reg_name(rm, sf, false, r2, sizeof(r2)));
                } else {
                    snprintf(out, cap, "%s %s, %s, %s, %s %u", m,
                             reg_name(rd, sf, false, r0, sizeof(r0)),
                             reg_name(rn, sf, false, r1, sizeof(r1)),
                             reg_name(rm, sf, false, r2, sizeof(r2)), SHIFT_NAMES[sh], amt);
                }
                return;
            }
        } else if (((w >> 22) & 3u) == 0) {
            uint32_t opt  = (w >> 13) & 7u;
            uint32_t imm3 = (w >> 10) & 7u;
            bool rm64 = sf && (opt == 3 || opt == 7);
            const char *m = (S && rd == 31) ? (is_sub ? "cmp" : "cmn")
                                            : (is_sub ? (S ? "subs" : "sub") : (S ? "adds" : "add"));
            if (S && rd == 31) {
                if (imm3 == 0) snprintf(out, cap, "%s %s, %s, %s", m, reg_name(rn, sf, true, r1, sizeof(r1)),
                                        reg_name(rm, rm64, false, r2, sizeof(r2)), EXT_NAMES[opt]);
                else snprintf(out, cap, "%s %s, %s, %s %u", m, reg_name(rn, sf, true, r1, sizeof(r1)),
                              reg_name(rm, rm64, false, r2, sizeof(r2)), EXT_NAMES[opt], imm3);
            } else {
                if (imm3 == 0) snprintf(out, cap, "%s %s, %s, %s, %s", m, reg_name(rd, sf, !S, r0, sizeof(r0)),
                                        reg_name(rn, sf, true, r1, sizeof(r1)),
                                        reg_name(rm, rm64, false, r2, sizeof(r2)), EXT_NAMES[opt]);
                else snprintf(out, cap, "%s %s, %s, %s, %s %u", m, reg_name(rd, sf, !S, r0, sizeof(r0)),
                              reg_name(rn, sf, true, r1, sizeof(r1)),
                              reg_name(rm, rm64, false, r2, sizeof(r2)), EXT_NAMES[opt], imm3);
            }
            return;
        }
    }
    /* Add/Sub with carry */
    if ((w & 0x1FE0FC00u) == 0x1A000000u) {
        bool is_sub = ((w >> 30) & 1u) != 0;
        bool S = ((w >> 29) & 1u) != 0;
        const char *m = is_sub ? (S ? "sbcs" : "sbc") : (S ? "adcs" : "adc");
        snprintf(out, cap, "%s %s, %s, %s", m, reg_name(rd, sf, false, r0, sizeof(r0)),
                 reg_name(rn, sf, false, r1, sizeof(r1)), reg_name(rm, sf, false, r2, sizeof(r2)));
        return;
    }
    /* Conditional compare */
    if ((w & 0x1FE00410u) == 0x1A400000u) {
        const char *m = ((w >> 30) & 1u) ? "ccmp" : "ccmn";
        bool is_imm = ((w >> 11) & 1u) != 0;
        int cond = (int)((w >> 12) & 15u);
        uint32_t nzcv = w & 15u;
        if (is_imm) {
            snprintf(out, cap, "%s %s, %u, 0x%x, %s", m, reg_name(rn, sf, false, r1, sizeof(r1)),
                     rm, nzcv, a64_cond_name(cond));
        } else {
            snprintf(out, cap, "%s %s, %s, 0x%x, %s", m, reg_name(rn, sf, false, r1, sizeof(r1)),
                     reg_name(rm, sf, false, r2, sizeof(r2)), nzcv, a64_cond_name(cond));
        }
        return;
    }
    /* Conditional select */
    if ((w & 0x1FE00800u) == 0x1A800000u) {
        uint32_t op = (w >> 30) & 1u;
        uint32_t o2 = (w >> 10) & 1u;
        int cond = (int)((w >> 12) & 15u);
        if (rn == 31 && rm == 31 && cond < 14 && (op != o2)) {
            snprintf(out, cap, "%s %s, %s", op ? "csetm" : "cset",
                     reg_name(rd, sf, false, r0, sizeof(r0)), a64_cond_name(cond ^ 1));
            return;
        }
        const char *m = (op == 0 && o2 == 0) ? "csel" : (op == 0 && o2 == 1) ? "csinc" :
                        (op == 1 && o2 == 0) ? "csinv" : "csneg";
        snprintf(out, cap, "%s %s, %s, %s, %s", m, reg_name(rd, sf, false, r0, sizeof(r0)),
                 reg_name(rn, sf, false, r1, sizeof(r1)), reg_name(rm, sf, false, r2, sizeof(r2)),
                 a64_cond_name(cond));
        return;
    }
    /* Data processing 2-source (div/shiftv) */
    if ((w & 0x5FE00000u) == 0x1AC00000u) {
        uint32_t op2 = (w >> 10) & 0x3Fu;
        const char *m = (op2 == 2) ? "udiv" : (op2 == 3) ? "sdiv" :
                        (op2 == 8) ? "lsl" : (op2 == 9) ? "lsr" :
                        (op2 == 10) ? "asr" : (op2 == 11) ? "ror" : NULL;
        if (m) {
            snprintf(out, cap, "%s %s, %s, %s", m, reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)), reg_name(rm, sf, false, r2, sizeof(r2)));
            return;
        }
    }
    /* Data processing 1-source */
    if ((w & 0x7FFFF000u) == 0x5AC00000u) {
        uint32_t opc = (w >> 10) & 0x3Fu;
        const char *m = (opc == 0) ? "rbit" : (opc == 1) ? "rev16" :
                        (opc == 2) ? (sf ? "rev32" : "rev") :
                        (opc == 3 && sf) ? "rev" : (opc == 4) ? "clz" : (opc == 5) ? "cls" : NULL;
        if (m) {
            snprintf(out, cap, "%s %s, %s", m, reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)));
            return;
        }
    }
    /* Multiply 3-source */
    if ((w & 0x7FE00000u) == 0x1B000000u) {
        uint32_t o0 = (w >> 15) & 1u;
        if (ra == 31) {
            snprintf(out, cap, "%s %s, %s, %s", o0 ? "mneg" : "mul",
                     reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)),
                     reg_name(rm, sf, false, r2, sizeof(r2)));
        } else {
            snprintf(out, cap, "%s %s, %s, %s, %s", o0 ? "msub" : "madd",
                     reg_name(rd, sf, false, r0, sizeof(r0)),
                     reg_name(rn, sf, false, r1, sizeof(r1)),
                     reg_name(rm, sf, false, r2, sizeof(r2)),
                     reg_name(ra, sf, false, r3, sizeof(r3)));
        }
        return;
    }
    if ((w & 0xFF600000u) == 0x9B200000u) {
        bool u = ((w >> 23) & 1u) != 0;
        bool o0 = ((w >> 15) & 1u) != 0;
        if (ra == 31) {
            snprintf(out, cap, "%s %s, %s, %s", u ? (o0 ? "umnegl" : "umull") : (o0 ? "smnegl" : "smull"),
                     reg_name(rd, true, false, r0, sizeof(r0)),
                     reg_name(rn, false, false, r1, sizeof(r1)),
                     reg_name(rm, false, false, r2, sizeof(r2)));
            return;
        }
    }
    if ((w & 0xFF60FC00u) == 0x9B407C00u) {
        bool u = ((w >> 23) & 1u) != 0;
        snprintf(out, cap, "%s %s, %s, %s", u ? "umulh" : "smulh",
                 reg_name(rd, true, false, r0, sizeof(r0)),
                 reg_name(rn, true, false, r1, sizeof(r1)),
                 reg_name(rm, true, false, r2, sizeof(r2)));
        return;
    }

    if (disasm_fp_simd(w, pc, out, cap)) return;

    /* ---- 5. Loads & Stores ---- */
    /* Load literal */
    if ((w & 0x3F000000u) == 0x18000000u) {
        uint32_t opc = (w >> 30) & 3u;
        if (opc < 3) {
            int64_t off = sign_ext((w >> 5) & 0x7FFFFu, 19) << 2;
            snprintf(out, cap, "%s %s, 0x%" PRIx64, (opc == 2) ? "ldrsw" : "ldr",
                     reg_name(rd, opc != 0, false, r0, sizeof(r0)), pc + (uint64_t)off);
            return;
        }
    }
    /* Load/Store Pair */
    if ((w & 0x3E000000u) == 0x28000000u) {
        uint32_t opc = (w >> 30) & 3u;
        uint32_t mode = (w >> 23) & 3u;
        bool is_load = ((w >> 22) & 1u) != 0;
        if (opc < 3 && !(opc == 1 && (!is_load || mode == 0))) {
            bool r64 = (opc != 0);
            int64_t scale = (opc == 2) ? 8 : 4;
            int64_t off = sign_ext((w >> 15) & 0x7Fu, 7) * scale;
            uint32_t rt2 = (w >> 10) & 31u;
            const char *m = (opc == 1) ? "ldpsw" :
                            (mode == 0) ? (is_load ? "ldnp" : "stnp") :
                            (is_load ? "ldp" : "stp");
            reg_name(rd, r64, false, r0, sizeof(r0));
            reg_name(rt2, r64, false, r1, sizeof(r1));
            reg_name(rn, true, true, r2, sizeof(r2));
            if (mode == 1) snprintf(out, cap, "%s %s, %s, [%s], %lld", m, r0, r1, r2, (long long)off);
            else if (mode == 3) snprintf(out, cap, "%s %s, %s, [%s, %lld]!", m, r0, r1, r2, (long long)off);
            else if (off == 0) snprintf(out, cap, "%s %s, %s, [%s]", m, r0, r1, r2);
            else snprintf(out, cap, "%s %s, %s, [%s, %lld]", m, r0, r1, r2, (long long)off);
            return;
        }
    }
    /* Single-register Load/Store (unsigned offset, unscaled, pre, post, reg offset) */
    if ((w & 0x3E000000u) == 0x38000000u) {
        uint32_t sz  = (w >> 30) & 3u;
        uint32_t opc = (w >> 22) & 3u;
        bool is_uoff = ((w >> 24) & 1u) != 0;
        const char *m = NULL;
        bool rt64 = false;
        if (sz == 0) {
            if (opc == 0) m = "strb";
            else if (opc == 1) m = "ldrb";
            else if (opc == 2) { m = "ldrsb"; rt64 = true; }
            else { m = "ldrsb"; rt64 = false; }
        } else if (sz == 1) {
            if (opc == 0) m = "strh";
            else if (opc == 1) m = "ldrh";
            else if (opc == 2) { m = "ldrsh"; rt64 = true; }
            else { m = "ldrsh"; rt64 = false; }
        } else if (sz == 2) {
            if (opc == 0) m = "str";
            else if (opc == 1) m = "ldr";
            else if (opc == 2) { m = "ldrsw"; rt64 = true; }
        } else {
            if (opc == 0) { m = "str"; rt64 = true; }
            else if (opc == 1) { m = "ldr"; rt64 = true; }
        }
        if (m) {
            reg_name(rd, rt64, false, r0, sizeof(r0));
            reg_name(rn, true, true, r1, sizeof(r1));
            if (is_uoff) {
                uint64_t off = (uint64_t)((w >> 10) & 0xFFFu) << sz;
                if (off == 0) snprintf(out, cap, "%s %s, [%s]", m, r0, r1);
                else snprintf(out, cap, "%s %s, [%s, 0x%" PRIx64 "]", m, r0, r1, off);
                return;
            }
            if ((w & 0x00200C00u) == 0x00200800u) {
                /* Register offset */
                uint32_t opt = (w >> 13) & 7u;
                uint32_t S   = (w >> 12) & 1u;
                bool rm64 = (opt == 3 || opt == 7);
                reg_name(rm, rm64, false, r2, sizeof(r2));
                if (opt == 3 && S == 0) {
                    snprintf(out, cap, "%s %s, [%s, %s]", m, r0, r1, r2);
                } else if (opt == 3 && S == 1) {
                    snprintf(out, cap, "%s %s, [%s, %s, lsl %u]", m, r0, r1, r2, sz);
                } else if (S == 0) {
                    snprintf(out, cap, "%s %s, [%s, %s, %s]", m, r0, r1, r2, EXT_NAMES[opt]);
                } else {
                    snprintf(out, cap, "%s %s, [%s, %s, %s %u]", m, r0, r1, r2, EXT_NAMES[opt], sz);
                }
                return;
            }
            if (((w >> 21) & 1u) == 0) {
                uint32_t mode = (w >> 10) & 3u;
                int64_t off = sign_ext((w >> 12) & 0x1FFu, 9);
                if (mode == 0) {
                    /* Unscaled: use ldur/stur name */
                    char um[16];
                    snprintf(um, sizeof(um), "%c%cur%s", m[0], m[1], m + 3);
                    if (off == 0) snprintf(out, cap, "%s %s, [%s]", um, r0, r1);
                    else snprintf(out, cap, "%s %s, [%s, %lld]", um, r0, r1, (long long)off);
                    return;
                }
                if (mode == 1) {
                    snprintf(out, cap, "%s %s, [%s], %lld", m, r0, r1, (long long)off);
                    return;
                }
                if (mode == 3) {
                    snprintf(out, cap, "%s %s, [%s, %lld]!", m, r0, r1, (long long)off);
                    return;
                }
            }
        }
    }
    /* Exclusive / Load-Acquire / Store-Release */
    if ((w & 0x3F200000u) == 0x08000000u) {
        uint32_t sz = (w >> 30) & 3u;
        uint32_t o2 = (w >> 23) & 1u;
        uint32_t L  = (w >> 22) & 1u;
        uint32_t o0 = (w >> 15) & 1u;
        const char *suf = (sz == 0) ? "b" : (sz == 1) ? "h" : "";
        bool r64 = (sz == 3);
        reg_name(rd, r64, false, r0, sizeof(r0));
        reg_name(rn, true, true, r1, sizeof(r1));
        if (o2 == 1 && o0 == 1) {
            snprintf(out, cap, "%s%s %s, [%s]", L ? "ldar" : "stlr", suf, r0, r1);
            return;
        }
        if (o2 == 0 && L == 1) {
            snprintf(out, cap, "%s%s %s, [%s]", o0 ? "ldaxr" : "ldxr", suf, r0, r1);
            return;
        }
        if (o2 == 0 && L == 0) {
            reg_name(rm, false, false, r2, sizeof(r2));
            snprintf(out, cap, "%s%s %s, %s, [%s]", o0 ? "stlxr" : "stxr", suf, r2, r0, r1);
            return;
        }
    }

    snprintf(out, cap, "dword 0x%08x", w);
}

void a64_disasm_buffer(const uint8_t *code, size_t len, const A64DisasmOpts *opts, FILE *out) {
    if (opts->source_mode) {
        fprintf(out, "bits 64\n");
        if (opts->org != 0) fprintf(out, "org 0x%" PRIx64 "\n", opts->org);
        fprintf(out, "\n");
    }

    size_t off = 0;
    char text[256];
    while (off + 4 <= len) {
        uint32_t w = (uint32_t)code[off] |
                     ((uint32_t)code[off + 1] << 8) |
                     ((uint32_t)code[off + 2] << 16) |
                     ((uint32_t)code[off + 3] << 24);
        uint64_t pc = opts->org + off;
        a64_disasm_one(w, pc, text, sizeof(text));
        if (opts->source_mode) {
            fprintf(out, "\t%s\n", text);
        } else {
            fprintf(out, "%08" PRIx64 ":  %08x   %s\n", pc, w, text);
        }
        off += 4;
    }
    while (off < len) {
        uint64_t pc = opts->org + off;
        if (opts->source_mode) {
            fprintf(out, "\tbyte 0x%02x\n", code[off]);
        } else {
            fprintf(out, "%08" PRIx64 ":  %02x         byte 0x%02x\n", pc, code[off], code[off]);
        }
        off++;
    }
}
