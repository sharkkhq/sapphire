#include "x86.h"

#include <inttypes.h>
#include <stdio.h>
#include <string.h>

static const char *const GP8_NO_REX[8] = { "al","cl","dl","bl","ah","ch","dh","bh" };
static const char *const GP8_REX[16]   = { "al","cl","dl","bl","spl","bpl","sil","dil",
                                           "r8b","r9b","r10b","r11b","r12b","r13b","r14b","r15b" };
static const char *const GP16[16]      = { "ax","cx","dx","bx","sp","bp","si","di",
                                           "r8w","r9w","r10w","r11w","r12w","r13w","r14w","r15w" };
static const char *const GP32[16]      = { "eax","ecx","edx","ebx","esp","ebp","esi","edi",
                                           "r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d" };
static const char *const GP64[16]      = { "rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi",
                                           "r8","r9","r10","r11","r12","r13","r14","r15" };
static const char *const SREG[6]       = { "es","cs","ss","ds","fs","gs" };
static const char *const CC_NAMES[16]  = { "o","no","b","ae","e","ne","be","a",
                                           "s","ns","p","np","l","ge","le","g" };
static const char *const ALU_NAMES[8]  = { "add","or","adc","sbb","and","sub","xor","cmp" };
static const char *const SH_NAMES[8]   = { "rol","ror","rcl","rcr","shl","shr","sal","sar" };

static const char *gp_name(int size_bytes, int idx, bool has_rex) {
    idx &= 15;
    if (size_bytes == 1) return has_rex ? GP8_REX[idx] : GP8_NO_REX[idx & 7];
    if (size_bytes == 2) return GP16[idx];
    if (size_bytes == 4) return GP32[idx];
    return GP64[idx];
}

static const char *size_prefix_str(int sz) {
    switch (sz) {
    case 1: return "byte ";
    case 2: return "word ";
    case 4: return "dword ";
    case 8: return "qword ";
    case 16: return "oword ";
    case 32: return "ymmword ";
    default: return "";
    }
}

typedef struct {
    const uint8_t *code;
    size_t len;
    size_t pos;
    uint64_t pc;
    int bits;

    bool pfx_lock;
    int pfx_rep; /* 0, 1(F3), 2(F2) */
    bool pfx_66;
    bool pfx_67;
    int pfx_seg; /* -1 or 0..5 */
    bool has_rex;
    uint8_t rex;
    bool is_vex;
    uint8_t vex_map;
    uint8_t vex_pp;
    uint8_t vex_l;
    uint8_t vex_w;
    uint8_t vex_vvvv;
} Dec;

static bool dec_u8(Dec *d, uint8_t *out) {
    if (d->pos >= d->len) return false;
    *out = d->code[d->pos++];
    return true;
}

static bool dec_u16(Dec *d, uint16_t *out) {
    if (d->pos + 2 > d->len) return false;
    *out = (uint16_t)d->code[d->pos] | ((uint16_t)d->code[d->pos + 1] << 8);
    d->pos += 2;
    return true;
}

static bool dec_u32(Dec *d, uint32_t *out) {
    if (d->pos + 4 > d->len) return false;
    *out = (uint32_t)d->code[d->pos] |
           ((uint32_t)d->code[d->pos + 1] << 8) |
           ((uint32_t)d->code[d->pos + 2] << 16) |
           ((uint32_t)d->code[d->pos + 3] << 24);
    d->pos += 4;
    return true;
}

static bool dec_u64(Dec *d, uint64_t *out) {
    if (d->pos + 8 > d->len) return false;
    uint64_t v = 0;
    for (int i = 0; i < 8; i++) v |= ((uint64_t)d->code[d->pos + i] << (i * 8));
    d->pos += 8;
    *out = v;
    return true;
}

static int dec_osize(const Dec *d, bool default64) {
    if (d->bits == 64) {
        if (d->rex & 0x08) return 8;
        if (d->pfx_66) return 2;
        return default64 ? 8 : 4;
    }
    if (d->bits == 32) return d->pfx_66 ? 2 : 4;
    return d->pfx_66 ? 4 : 2;
}

static int dec_asize(const Dec *d) {
    if (d->bits == 64) return d->pfx_67 ? 32 : 64;
    if (d->bits == 32) return d->pfx_67 ? 16 : 32;
    return d->pfx_67 ? 32 : 16;
}

/* Decode ModRM + SIB + Disp into a formatted operand string.
   Returns false if truncated. Note: for RIP-relative, caller passes trailing_imm_bytes. */
static bool decode_modrm(Dec *d, int rm_size, bool show_mem_size, bool is_xmm_rm,
                         int trailing_imm_bytes, uint8_t *out_reg, char *rm_buf, size_t rm_cap) {
    uint8_t modrm = 0;
    if (!dec_u8(d, &modrm)) return false;
    uint8_t mod = (modrm >> 6) & 3;
    uint8_t reg = (modrm >> 3) & 7;
    uint8_t rm  = modrm & 7;
    int rex_r = (d->rex & 0x04) ? 8 : 0;
    int rex_x = (d->rex & 0x02) ? 8 : 0;
    int rex_b = (d->rex & 0x01) ? 8 : 0;
    *out_reg = (uint8_t)(reg | rex_r);

    if (mod == 3) {
        if (is_xmm_rm) {
            snprintf(rm_buf, rm_cap, "%cmm%d", (rm_size == 32) ? 'y' : 'x', rm | rex_b);
        } else {
            snprintf(rm_buf, rm_cap, "%s", gp_name(rm_size, rm | rex_b, d->has_rex));
        }
        return true;
    }

    int asz = dec_asize(d);
    StrBuf sb;
    strbuf_init(&sb);
    if (show_mem_size) strbuf_append(&sb, size_prefix_str(rm_size));
    strbuf_append(&sb, "[");
    if (d->pfx_seg >= 0) strbuf_printf(&sb, "%s:", SREG[d->pfx_seg]);

    if (asz == 16) {
        static const char *const rm16[8] = {
            "bx + si", "bx + di", "bp + si", "bp + di", "si", "di", "bp", "bx"
        };
        if (mod == 0 && rm == 6) {
            uint16_t disp16 = 0;
            if (!dec_u16(d, &disp16)) { strbuf_free(&sb); return false; }
            strbuf_printf(&sb, "0x%x", disp16);
        } else {
            strbuf_append(&sb, rm16[rm]);
            if (mod == 1) {
                uint8_t u8 = 0;
                if (!dec_u8(d, &u8)) { strbuf_free(&sb); return false; }
                int8_t s8 = (int8_t)u8;
                if (s8 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-s8));
                else if (s8 > 0) strbuf_printf(&sb, " + 0x%x", (unsigned)s8);
            } else if (mod == 2) {
                uint16_t u16 = 0;
                if (!dec_u16(d, &u16)) { strbuf_free(&sb); return false; }
                int16_t s16 = (int16_t)u16;
                if (s16 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-s16));
                else strbuf_printf(&sb, " + 0x%x", (unsigned)s16);
            }
        }
    } else {
        const char *const *areg = (asz == 64) ? GP64 : GP32;
        if (mod == 0 && rm == 5) {
            uint32_t u32 = 0;
            if (!dec_u32(d, &u32)) { strbuf_free(&sb); return false; }
            if (d->bits == 64) {
                int64_t s32 = (int64_t)(int32_t)u32;
                uint64_t target = d->pc + d->pos + (uint64_t)trailing_imm_bytes + (uint64_t)s32;
                strbuf_printf(&sb, "rel 0x%" PRIx64, target);
            } else {
                strbuf_printf(&sb, "0x%x", u32);
            }
        } else if (rm == 4) {
            uint8_t sib = 0;
            if (!dec_u8(d, &sib)) { strbuf_free(&sb); return false; }
            int scale = 1 << ((sib >> 6) & 3);
            int idx = ((sib >> 3) & 7) | rex_x;
            int base = (sib & 7) | rex_b;
            bool has_base = !(mod == 0 && (base & 7) == 5);
            bool has_idx = (idx != 4);
            bool need_plus = false;

            if (has_base) {
                strbuf_append(&sb, areg[base]);
                need_plus = true;
            }
            if (has_idx) {
                if (need_plus) strbuf_append(&sb, " + ");
                strbuf_append(&sb, areg[idx]);
                if (scale > 1) strbuf_printf(&sb, "*%d", scale);
                need_plus = true;
            }
            if (!has_base) {
                uint32_t u32 = 0;
                if (!dec_u32(d, &u32)) { strbuf_free(&sb); return false; }
                int32_t s32 = (int32_t)u32;
                if (need_plus) {
                    if (s32 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-(int64_t)s32));
                    else if (s32 > 0) strbuf_printf(&sb, " + 0x%x", (unsigned)s32);
                } else {
                    strbuf_printf(&sb, "0x%x", u32);
                }
            } else if (mod == 1) {
                uint8_t u8 = 0;
                if (!dec_u8(d, &u8)) { strbuf_free(&sb); return false; }
                int8_t s8 = (int8_t)u8;
                if (s8 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-s8));
                else if (s8 > 0) strbuf_printf(&sb, " + 0x%x", (unsigned)s8);
            } else if (mod == 2) {
                uint32_t u32 = 0;
                if (!dec_u32(d, &u32)) { strbuf_free(&sb); return false; }
                int32_t s32 = (int32_t)u32;
                if (s32 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-(int64_t)s32));
                else strbuf_printf(&sb, " + 0x%x", (unsigned)s32);
            }
        } else {
            strbuf_append(&sb, areg[rm | rex_b]);
            if (mod == 1) {
                uint8_t u8 = 0;
                if (!dec_u8(d, &u8)) { strbuf_free(&sb); return false; }
                int8_t s8 = (int8_t)u8;
                if (s8 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-s8));
                else if (s8 > 0) strbuf_printf(&sb, " + 0x%x", (unsigned)s8);
            } else if (mod == 2) {
                uint32_t u32 = 0;
                if (!dec_u32(d, &u32)) { strbuf_free(&sb); return false; }
                int32_t s32 = (int32_t)u32;
                if (s32 < 0) strbuf_printf(&sb, " - 0x%x", (unsigned)(-(int64_t)s32));
                else strbuf_printf(&sb, " + 0x%x", (unsigned)s32);
            }
        }
    }

    strbuf_append(&sb, "]");
    snprintf(rm_buf, rm_cap, "%s", sb.data);
    strbuf_free(&sb);
    return true;
}

static bool dec_imm_sized(Dec *d, int bytes, bool sign_ext, int64_t *out_s, uint64_t *out_u) {
    if (bytes == 1) {
        uint8_t v = 0; if (!dec_u8(d, &v)) return false;
        *out_u = v; *out_s = (int8_t)v; return true;
    }
    if (bytes == 2) {
        uint16_t v = 0; if (!dec_u16(d, &v)) return false;
        *out_u = v; *out_s = (int16_t)v; return true;
    }
    if (bytes == 4) {
        uint32_t v = 0; if (!dec_u32(d, &v)) return false;
        *out_u = sign_ext ? (uint64_t)(int64_t)(int32_t)v : (uint64_t)v;
        *out_s = (int32_t)v;
        return true;
    }
    uint64_t v = 0; if (!dec_u64(d, &v)) return false;
    *out_u = v; *out_s = (int64_t)v; return true;
}

static void fmt_pfx(const Dec *d, StrBuf *out) {
    if (d->pfx_lock) strbuf_append(out, "lock ");
    if (d->pfx_rep == 1) strbuf_append(out, "rep ");
    else if (d->pfx_rep == 2) strbuf_append(out, "repne ");
}

static void fmt_signed_imm(StrBuf *sb, int64_t v) {
    if (v < 0 && v != INT64_MIN) strbuf_printf(sb, "-0x%" PRIx64, (uint64_t)(-v));
    else strbuf_printf(sb, "0x%" PRIx64, (uint64_t)v);
}

static bool disasm_simd_op(Dec *d, uint8_t map, uint8_t pp, uint8_t op, bool is_vex, StrBuf *sb) {
    char rm[128];
    uint8_t reg = 0;
    const char *vreg = (is_vex && d->vex_l) ? "ymm" : "xmm";
    int vsz = (is_vex && d->vex_l) ? 32 : 16;
    const char *vpfx = is_vex ? "v" : "";

    /* VEX-only specials */
    if (is_vex) {
        if (map == 1 && pp == 0 && op == 0x77) {
            strbuf_append(sb, d->vex_l ? "vzeroall" : "vzeroupper");
            return true;
        }
        /* FMA3: map=2 (0F38), pp=1 (66), op in 0x98..0x9F / 0xA8..0xAF / 0xB8..0xBF */
        if (map == 2 && pp == 1 &&
            ((op >= 0x98 && op <= 0x9F) || (op >= 0xA8 && op <= 0xAF) || (op >= 0xB8 && op <= 0xBF))) {
            const char *ord = (op < 0xA0) ? "132" : (op < 0xB0) ? "213" : "231";
            uint8_t lo = op & 7u;
            bool is_n = (lo >= 4);
            bool is_sub = ((lo & 2u) != 0);
            bool is_sc = ((lo & 1u) != 0);
            const char *suf = is_sc ? (d->vex_w ? "sd" : "ss") : (d->vex_w ? "pd" : "ps");
            const char *vr = is_sc ? "xmm" : vreg;
            if (!decode_modrm(d, is_sc ? 16 : vsz, false, true, 0, &reg, rm, sizeof(rm))) return false;
            strbuf_printf(sb, "vf%sm%s%s%s %s%d, %s%d, %s",
                          is_n ? "n" : "", is_sub ? "sub" : "add", ord, suf,
                          vr, reg, vr, d->vex_vvvv, rm);
            return true;
        }
        /* Broadcasts */
        if (map == 2 && pp == 1 &&
            (op == 0x18 || op == 0x19 || op == 0x78 || op == 0x79 || op == 0x58 || op == 0x59)) {
            const char *m = (op == 0x18) ? "vbroadcastss" : (op == 0x19) ? "vbroadcastsd" :
                            (op == 0x78) ? "vpbroadcastb" : (op == 0x79) ? "vpbroadcastw" :
                            (op == 0x58) ? "vpbroadcastd" : "vpbroadcastq";
            if (!decode_modrm(d, 16, false, true, 0, &reg, rm, sizeof(rm))) return false;
            strbuf_printf(sb, "%s %s%d, %s", m, vreg, reg, rm);
            return true;
        }
        if (map == 3 && pp == 1 && op == 0x00 && d->vex_w && d->vex_l) {
            if (!decode_modrm(d, 32, false, true, 1, &reg, rm, sizeof(rm))) return false;
            uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
            strbuf_printf(sb, "vpermq ymm%d, %s, 0x%x", reg, rm, imm);
            return true;
        }
        if (map == 2 && pp == 1 && op == 0x36 && d->vex_l) {
            if (!decode_modrm(d, 32, false, true, 0, &reg, rm, sizeof(rm))) return false;
            strbuf_printf(sb, "vpermd ymm%d, ymm%d, %s", reg, d->vex_vvvv, rm);
            return true;
        }
        if (map == 3 && pp == 1 && d->vex_l && (op == 0x06 || op == 0x46 || op == 0x38)) {
            const char *m = (op == 0x06) ? "vperm2f128" : (op == 0x46) ? "vperm2i128" : "vinserti128";
            if (!decode_modrm(d, (op == 0x38) ? 16 : 32, false, true, 1, &reg, rm, sizeof(rm))) return false;
            uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
            strbuf_printf(sb, "%s ymm%d, ymm%d, %s, 0x%x", m, reg, d->vex_vvvv, rm, imm);
            return true;
        }
        if (map == 3 && pp == 1 && d->vex_l && (op == 0x19 || op == 0x39)) {
            if (!decode_modrm(d, 16, false, true, 1, &reg, rm, sizeof(rm))) return false;
            uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
            strbuf_printf(sb, "%s %s, ymm%d, 0x%x", (op == 0x19) ? "vextractf128" : "vextracti128", rm, reg, imm);
            return true;
        }
    }

    /* Packed shifts imm8: map=1, pp=1, op=0x71/0x72/0x73 */
    if (map == 1 && pp == 1 && (op == 0x71 || op == 0x72 || op == 0x73)) {
        if (!decode_modrm(d, vsz, false, true, 1, &reg, rm, sizeof(rm))) return false;
        uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
        int ext = reg & 7;
        const char *m = NULL;
        if (op == 0x71) m = (ext == 2) ? "psrlw" : (ext == 4) ? "psraw" : (ext == 6) ? "psllw" : NULL;
        else if (op == 0x72) m = (ext == 2) ? "psrld" : (ext == 4) ? "psrad" : (ext == 6) ? "pslld" : NULL;
        else m = (ext == 2) ? "psrlq" : (ext == 3) ? "psrldq" : (ext == 6) ? "psllq" : (ext == 7) ? "pslldq" : NULL;
        if (!m) return false;
        if (is_vex) strbuf_printf(sb, "v%s %s%d, %s, 0x%x", m, vreg, d->vex_vvvv, rm, imm);
        else strbuf_printf(sb, "%s %s, 0x%x", m, rm, imm);
        return true;
    }

    /* Packed shifts by xmm/m count */
    if (map == 1 && pp == 1 &&
        (op == 0xD1 || op == 0xD2 || op == 0xD3 || op == 0xE1 || op == 0xE2 ||
         op == 0xF1 || op == 0xF2 || op == 0xF3)) {
        const char *m = (op == 0xD1) ? "psrlw" : (op == 0xD2) ? "psrld" : (op == 0xD3) ? "psrlq" :
                        (op == 0xE1) ? "psraw" : (op == 0xE2) ? "psrad" :
                        (op == 0xF1) ? "psllw" : (op == 0xF2) ? "pslld" : "psllq";
        if (!decode_modrm(d, 16, false, true, 0, &reg, rm, sizeof(rm))) return false;
        if (is_vex) strbuf_printf(sb, "v%s %s%d, %s%d, %s", m, vreg, reg, vreg, d->vex_vvvv, rm);
        else strbuf_printf(sb, "%s xmm%d, %s", m, reg, rm);
        return true;
    }

    /* GP <-> XMM conversions */
    if (map == 1 && (pp == 2 || pp == 3) && (op == 0x2A || op == 0x2C || op == 0x2D)) {
        int gsz = (is_vex ? d->vex_w : ((d->rex & 8) != 0)) ? 8 : 4;
        if (op == 0x2A) {
            const char *m = (pp == 3) ? "cvtsi2sd" : "cvtsi2ss";
            if (!decode_modrm(d, gsz, true, false, 0, &reg, rm, sizeof(rm))) return false;
            if (is_vex) strbuf_printf(sb, "v%s xmm%d, xmm%d, %s", m, reg, d->vex_vvvv, rm);
            else strbuf_printf(sb, "%s xmm%d, %s", m, reg, rm);
            return true;
        } else {
            const char *m = (op == 0x2C) ? (pp == 3 ? "cvttsd2si" : "cvttss2si")
                                         : (pp == 3 ? "cvtsd2si" : "cvtss2si");
            if (!decode_modrm(d, 16, false, true, 0, &reg, rm, sizeof(rm))) return false;
            strbuf_printf(sb, "%s%s %s, %s", vpfx, m, gp_name(gsz, reg, true), rm);
            return true;
        }
    }

    /* pmovmskb / movmskps / movmskpd */
    if (map == 1 && ((pp == 1 && op == 0xD7) || ((pp == 0 || pp == 1) && op == 0x50))) {
        const char *m = (op == 0xD7) ? "pmovmskb" : (pp == 1 ? "movmskpd" : "movmskps");
        if (!decode_modrm(d, vsz, false, true, 0, &reg, rm, sizeof(rm))) return false;
        strbuf_printf(sb, "%s%s %s, %s", vpfx, m, gp_name(4, reg, true), rm);
        return true;
    }

    /* pextrb/w/d/q & pinsrb/w/d/q */
    if (map == 3 && pp == 1 && (op == 0x14 || op == 0x15 || op == 0x16)) {
        bool is_q = (op == 0x16) && (is_vex ? d->vex_w : ((d->rex & 8) != 0));
        const char *m = (op == 0x14) ? "pextrb" : (op == 0x15) ? "pextrw" : (is_q ? "pextrq" : "pextrd");
        if (!decode_modrm(d, is_q ? 8 : 4, false, false, 1, &reg, rm, sizeof(rm))) return false;
        uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
        strbuf_printf(sb, "%s%s %s, xmm%d, 0x%x", vpfx, m, rm, reg, imm);
        return true;
    }
    if ((map == 1 && pp == 1 && op == 0xC4) || (map == 3 && pp == 1 && (op == 0x20 || op == 0x22))) {
        bool is_q = (op == 0x22) && (is_vex ? d->vex_w : ((d->rex & 8) != 0));
        const char *m = (op == 0xC4) ? "pinsrw" : (op == 0x20) ? "pinsrb" : (is_q ? "pinsrq" : "pinsrd");
        if (!decode_modrm(d, is_q ? 8 : 4, false, false, 1, &reg, rm, sizeof(rm))) return false;
        uint8_t imm = 0; if (!dec_u8(d, &imm)) return false;
        if (is_vex) strbuf_printf(sb, "v%s xmm%d, xmm%d, %s, 0x%x", m, reg, d->vex_vvvv, rm, imm);
        else strbuf_printf(sb, "%s xmm%d, %s, 0x%x", m, reg, rm, imm);
        return true;
    }

    /* movd / movq */
    if (map == 1 && ((pp == 1 && (op == 0x6E || op == 0x7E)) || (pp == 2 && op == 0x7E))) {
        if (pp == 2 && op == 0x7E) {
            if (!decode_modrm(d, 8, false, true, 0, &reg, rm, sizeof(rm))) return false;
            strbuf_printf(sb, "%smovq xmm%d, %s", vpfx, reg, rm);
            return true;
        }
        int gsz = (is_vex ? d->vex_w : ((d->rex & 8) != 0)) ? 8 : 4;
        if (!decode_modrm(d, gsz, false, false, 0, &reg, rm, sizeof(rm))) return false;
        const char *m = (gsz == 8) ? "movq" : "movd";
        if (op == 0x6E) strbuf_printf(sb, "%s%s xmm%d, %s", vpfx, m, reg, rm);
        else strbuf_printf(sb, "%s%s %s, xmm%d", vpfx, m, rm, reg);
        return true;
    }

    /* Standard SSE / VEX table */
    typedef struct { uint8_t map, pp, op; const char *name; uint8_t flags; } DecSimd;
    /* flags: bit0=store, bit1=imm8, bit2=2op_vex, bit3=half_dst_256, bit4=half_src_256 */
    static const DecSimd tbl[] = {
        { 1, 0, 0x28, "movaps", 4 }, { 1, 0, 0x29, "movaps", 5 },
        { 1, 1, 0x28, "movapd", 4 }, { 1, 1, 0x29, "movapd", 5 },
        { 1, 0, 0x10, "movups", 4 }, { 1, 0, 0x11, "movups", 5 },
        { 1, 1, 0x10, "movupd", 4 }, { 1, 1, 0x11, "movupd", 5 },
        { 1, 1, 0x6F, "movdqa", 4 }, { 1, 1, 0x7F, "movdqa", 5 },
        { 1, 2, 0x6F, "movdqu", 4 }, { 1, 2, 0x7F, "movdqu", 5 },
        { 1, 2, 0x10, "movss",  4 }, { 1, 2, 0x11, "movss",  5 },
        { 1, 3, 0x10, "movsd",  4 }, { 1, 3, 0x11, "movsd",  5 },
        { 1, 0, 0x12, "movlps", 0 }, { 1, 0, 0x13, "movlps", 5 },
        { 1, 1, 0x12, "movlpd", 0 }, { 1, 1, 0x13, "movlpd", 5 },
        { 1, 0, 0x16, "movhps", 0 }, { 1, 0, 0x17, "movhps", 5 },
        { 1, 1, 0x16, "movhpd", 0 }, { 1, 1, 0x17, "movhpd", 5 },
        { 1, 0, 0x58, "addps",  0 }, { 1, 1, 0x58, "addpd",  0 }, { 1, 2, 0x58, "addss",  0 }, { 1, 3, 0x58, "addsd",  0 },
        { 1, 0, 0x5C, "subps",  0 }, { 1, 1, 0x5C, "subpd",  0 }, { 1, 2, 0x5C, "subss",  0 }, { 1, 3, 0x5C, "subsd",  0 },
        { 1, 0, 0x59, "mulps",  0 }, { 1, 1, 0x59, "mulpd",  0 }, { 1, 2, 0x59, "mulss",  0 }, { 1, 3, 0x59, "mulsd",  0 },
        { 1, 0, 0x5E, "divps",  0 }, { 1, 1, 0x5E, "divpd",  0 }, { 1, 2, 0x5E, "divss",  0 }, { 1, 3, 0x5E, "divsd",  0 },
        { 1, 0, 0x5D, "minps",  0 }, { 1, 1, 0x5D, "minpd",  0 }, { 1, 2, 0x5D, "minss",  0 }, { 1, 3, 0x5D, "minsd",  0 },
        { 1, 0, 0x5F, "maxps",  0 }, { 1, 1, 0x5F, "maxpd",  0 }, { 1, 2, 0x5F, "maxss",  0 }, { 1, 3, 0x5F, "maxsd",  0 },
        { 1, 0, 0x51, "sqrtps", 4 }, { 1, 1, 0x51, "sqrtpd", 4 }, { 1, 2, 0x51, "sqrtss", 0 }, { 1, 3, 0x51, "sqrtsd", 0 },
        { 1, 0, 0x52, "rsqrtps",4 }, { 1, 2, 0x52, "rsqrtss",0 }, { 1, 0, 0x53, "rcpps",  4 }, { 1, 2, 0x53, "rcpss",  0 },
        { 1, 0, 0x54, "andps",  0 }, { 1, 1, 0x54, "andpd",  0 }, { 1, 0, 0x55, "andnps", 0 }, { 1, 1, 0x55, "andnpd", 0 },
        { 1, 0, 0x56, "orps",   0 }, { 1, 1, 0x56, "orpd",   0 }, { 1, 0, 0x57, "xorps",  0 }, { 1, 1, 0x57, "xorpd",  0 },
        { 1, 0, 0x2E, "ucomiss",4 }, { 1, 1, 0x2E, "ucomisd",4 }, { 1, 0, 0x2F, "comiss", 4 }, { 1, 1, 0x2F, "comisd", 4 },
        { 1, 0, 0xC2, "cmpps",  2 }, { 1, 1, 0xC2, "cmppd",  2 }, { 1, 2, 0xC2, "cmpss",  2 }, { 1, 3, 0xC2, "cmpsd",  2 },
        { 1, 0, 0xC6, "shufps", 2 }, { 1, 1, 0xC6, "shufpd", 2 },
        { 1, 0, 0x14, "unpcklps",0}, { 1, 1, 0x14, "unpcklpd",0}, { 1, 0, 0x15, "unpckhps",0}, { 1, 1, 0x15, "unpckhpd",0},
        { 1, 3, 0x7C, "haddps", 0 }, { 1, 1, 0x7C, "haddpd", 0 }, { 1, 3, 0x7D, "hsubps", 0 }, { 1, 1, 0x7D, "hsubpd", 0 },
        { 3, 1, 0x08, "roundps",6 }, { 3, 1, 0x09, "roundpd",6 }, { 3, 1, 0x0A, "roundss",2 }, { 3, 1, 0x0B, "roundsd",2 },
        { 3, 1, 0x0C, "blendps",2 }, { 3, 1, 0x0D, "blendpd",2 }, { 3, 1, 0x40, "dpps",   2 }, { 3, 1, 0x41, "dppd",   2 },
        { 1, 2, 0x5A, "cvtss2sd",0}, { 1, 3, 0x5A, "cvtsd2ss",0},
        { 1, 0, 0x5A, "cvtps2pd",20},{ 1, 1, 0x5A, "cvtpd2ps",12},
        { 1, 0, 0x5B, "cvtdq2ps",4}, { 1, 1, 0x5B, "cvtps2dq",4}, { 1, 2, 0x5B, "cvttps2dq",4},
        { 1, 2, 0xE6, "cvtdq2pd",20},{ 1, 3, 0xE6, "cvtpd2dq",12},{ 1, 1, 0xE6, "cvttpd2dq",12},
        { 1, 1, 0xFC, "paddb",  0 }, { 1, 1, 0xFD, "paddw",  0 }, { 1, 1, 0xFE, "paddd",  0 }, { 1, 1, 0xD4, "paddq",  0 },
        { 1, 1, 0xF8, "psubb",  0 }, { 1, 1, 0xF9, "psubw",  0 }, { 1, 1, 0xFA, "psubd",  0 }, { 1, 1, 0xFB, "psubq",  0 },
        { 1, 1, 0xEC, "paddsb", 0 }, { 1, 1, 0xED, "paddsw", 0 }, { 1, 1, 0xDC, "paddusb",0 }, { 1, 1, 0xDD, "paddusw",0 },
        { 1, 1, 0xE8, "psubsb", 0 }, { 1, 1, 0xE9, "psubsw", 0 }, { 1, 1, 0xD8, "psubusb",0 }, { 1, 1, 0xD9, "psubusw",0 },
        { 1, 1, 0xD5, "pmullw", 0 }, { 1, 1, 0xE5, "pmulhw", 0 }, { 1, 1, 0xE4, "pmulhuw",0 }, { 1, 1, 0xF4, "pmuludq",0 },
        { 1, 1, 0xF5, "pmaddwd",0 }, { 2, 1, 0x40, "pmulld", 0 },
        { 1, 1, 0xDB, "pand",   0 }, { 1, 1, 0xDF, "pandn",  0 }, { 1, 1, 0xEB, "por",    0 }, { 1, 1, 0xEF, "pxor",   0 },
        { 1, 1, 0x74, "pcmpeqb",0 }, { 1, 1, 0x75, "pcmpeqw",0 }, { 1, 1, 0x76, "pcmpeqd",0 }, { 2, 1, 0x29, "pcmpeqq",0 },
        { 1, 1, 0x64, "pcmpgtb",0 }, { 1, 1, 0x65, "pcmpgtw",0 }, { 1, 1, 0x66, "pcmpgtd",0 }, { 2, 1, 0x37, "pcmpgtq",0 },
        { 1, 1, 0xDA, "pminub", 0 }, { 1, 1, 0xDE, "pmaxub", 0 }, { 1, 1, 0xEA, "pminsw", 0 }, { 1, 1, 0xEE, "pmaxsw", 0 },
        { 2, 1, 0x38, "pminsb", 0 }, { 2, 1, 0x39, "pminsd", 0 }, { 2, 1, 0x3A, "pminuw", 0 }, { 2, 1, 0x3B, "pminud", 0 },
        { 2, 1, 0x3C, "pmaxsb", 0 }, { 2, 1, 0x3D, "pmaxsd", 0 }, { 2, 1, 0x3E, "pmaxuw", 0 }, { 2, 1, 0x3F, "pmaxud", 0 },
        { 2, 1, 0x1C, "pabsb",  4 }, { 2, 1, 0x1D, "pabsw",  4 }, { 2, 1, 0x1E, "pabsd",  4 },
        { 2, 1, 0x00, "pshufb", 0 }, { 2, 1, 0x17, "ptest",  4 },
        { 1, 1, 0x60, "punpcklbw",0},{ 1, 1, 0x61, "punpcklwd",0},{ 1, 1, 0x62, "punpckldq",0},{ 1, 1, 0x6C, "punpcklqdq",0},
        { 1, 1, 0x68, "punpckhbw",0},{ 1, 1, 0x69, "punpckhwd",0},{ 1, 1, 0x6A, "punpckhdq",0},{ 1, 1, 0x6D, "punpckhqdq",0},
        { 1, 1, 0x63, "packsswb",0}, { 1, 1, 0x67, "packuswb",0}, { 1, 1, 0x6B, "packssdw",0}, { 2, 1, 0x2B, "packusdw",0},
        { 1, 1, 0x70, "pshufd", 6 }, { 1, 3, 0x70, "pshuflw",6 }, { 1, 2, 0x70, "pshufhw",6 },
        { 3, 1, 0x0F, "palignr",2 }, { 3, 1, 0x0E, "pblendw",2 }, { 1, 1, 0xF6, "psadbw", 0 },
    };

    for (size_t i = 0; i < sizeof(tbl) / sizeof(tbl[0]); i++) {
        if (tbl[i].map == map && tbl[i].pp == pp && tbl[i].op == op) {
            bool is_store = (tbl[i].flags & 1) != 0;
            bool has_imm8 = (tbl[i].flags & 2) != 0;
            bool is_2op   = (tbl[i].flags & 4) != 0;
            bool half_dst = (tbl[i].flags & 8) != 0;
            bool half_src = (tbl[i].flags & 16) != 0;
            int rm_sz = half_src ? 16 : vsz;
            const char *dst_vr = half_dst ? "xmm" : vreg;
            bool mod_is_reg = (d->pos < d->len && ((d->code[d->pos] >> 6) & 3) == 3);
            if (!decode_modrm(d, rm_sz, false, true, has_imm8 ? 1 : 0, &reg, rm, sizeof(rm))) return false;
            uint8_t imm = 0;
            if (has_imm8 && !dec_u8(d, &imm)) return false;

            const char *nm = tbl[i].name;
            if (map == 1 && pp == 0 && op == 0x12 && mod_is_reg) nm = "movhlps";
            if (map == 1 && pp == 0 && op == 0x16 && mod_is_reg) nm = "movlhps";

            if (is_store) {
                strbuf_printf(sb, "%s%s %s, %s%d", vpfx, nm, rm, vreg, reg);
            } else if (is_vex && !is_2op) {
                if (has_imm8) strbuf_printf(sb, "v%s %s%d, %s%d, %s, 0x%x", nm, dst_vr, reg, vreg, d->vex_vvvv, rm, imm);
                else strbuf_printf(sb, "v%s %s%d, %s%d, %s", nm, dst_vr, reg, vreg, d->vex_vvvv, rm);
            } else if (is_vex && (op == 0x10 && (pp == 2 || pp == 3)) && mod_is_reg) {
                strbuf_printf(sb, "v%s xmm%d, xmm%d, %s", nm, reg, d->vex_vvvv, rm);
            } else {
                if (has_imm8) strbuf_printf(sb, "%s%s %s%d, %s, 0x%x", vpfx, nm, dst_vr, reg, rm, imm);
                else strbuf_printf(sb, "%s%s %s%d, %s", vpfx, nm, dst_vr, reg, rm);
            }
            return true;
        }
    }
    return false;
}

size_t x86_disasm_one(const uint8_t *code, size_t len, uint64_t pc, int bits,
                      char *out_text, size_t out_cap) {
    if (len == 0) return 0;

    /* Special 4-byte CET instructions */
    if (len >= 4 && code[0] == 0xF3 && code[1] == 0x0F && code[2] == 0x1E) {
        if (code[3] == 0xFA) { snprintf(out_text, out_cap, "endbr64"); return 4; }
        if (code[3] == 0xFB) { snprintf(out_text, out_cap, "endbr32"); return 4; }
    }

    Dec d = { .code = code, .len = len, .pos = 0, .pc = pc, .bits = bits, .pfx_seg = -1 };

    /* Parse legacy prefixes */
    while (d.pos < d.len) {
        uint8_t b = d.code[d.pos];
        if (b == 0xF0) { d.pfx_lock = true; d.pos++; }
        else if (b == 0xF3) { d.pfx_rep = 1; d.pos++; }
        else if (b == 0xF2) { d.pfx_rep = 2; d.pos++; }
        else if (b == 0x66) { d.pfx_66 = true; d.pos++; }
        else if (b == 0x67) { d.pfx_67 = true; d.pos++; }
        else if (b == 0x26) { d.pfx_seg = 0; d.pos++; }
        else if (b == 0x2E) { d.pfx_seg = 1; d.pos++; }
        else if (b == 0x36) { d.pfx_seg = 2; d.pos++; }
        else if (b == 0x3E) { d.pfx_seg = 3; d.pos++; }
        else if (b == 0x64) { d.pfx_seg = 4; d.pos++; }
        else if (b == 0x65) { d.pfx_seg = 5; d.pos++; }
        else break;
    }

    /* REX or VEX prefix */
    if (!d.has_rex && !d.pfx_66 && d.pfx_rep == 0 && !d.pfx_lock && d.pos < d.len) {
        if (d.code[d.pos] == 0xC5 && d.pos + 1 < d.len && (bits == 64 || (d.code[d.pos + 1] & 0xC0) == 0xC0)) {
            uint8_t b1 = d.code[d.pos + 1];
            d.pos += 2;
            d.is_vex = true;
            d.vex_map = 1;
            d.vex_pp = b1 & 3u;
            d.vex_l = (b1 >> 2) & 1u;
            d.vex_w = 0;
            d.vex_vvvv = ((~b1) >> 3) & 0x0Fu;
            d.rex = ((b1 & 0x80) == 0 && bits == 64) ? 0x04 : 0x00;
            d.has_rex = (bits == 64);
        } else if (d.code[d.pos] == 0xC4 && d.pos + 2 < d.len && (bits == 64 || (d.code[d.pos + 1] & 0xC0) == 0xC0)) {
            uint8_t b1 = d.code[d.pos + 1];
            uint8_t b2 = d.code[d.pos + 2];
            d.pos += 3;
            d.is_vex = true;
            d.vex_map = b1 & 0x1Fu;
            d.vex_pp = b2 & 3u;
            d.vex_l = (b2 >> 2) & 1u;
            d.vex_w = (b2 >> 7) & 1u;
            d.vex_vvvv = ((~b2) >> 3) & 0x0Fu;
            d.rex = 0;
            if (bits == 64) {
                if ((b1 & 0x80) == 0) d.rex |= 0x04;
                if ((b1 & 0x40) == 0) d.rex |= 0x02;
                if ((b1 & 0x20) == 0) d.rex |= 0x01;
                if (d.vex_w) d.rex |= 0x08;
                d.has_rex = true;
            }
        }
    }
    if (!d.is_vex && bits == 64 && d.pos < d.len && (d.code[d.pos] & 0xF0) == 0x40) {
        d.has_rex = true;
        d.rex = d.code[d.pos++];
    }

    uint8_t op = 0;
    if (!dec_u8(&d, &op)) goto unknown;

    int osz = dec_osize(&d, false);
    int osz64 = dec_osize(&d, true);
    int asz = dec_asize(&d);
    int rex_b = (d.rex & 0x01) ? 8 : 0;

    StrBuf sb;
    strbuf_init(&sb);
    char rm[128];
    uint8_t reg = 0;

    /* ---- VEX instructions ---- */
    if (d.is_vex) {
        if (disasm_simd_op(&d, d.vex_map, d.vex_pp, op, true, &sb)) goto ok;
        strbuf_free(&sb);
        goto unknown;
    }

    /* ---- Two-byte 0F escape ---- */
    if (op == 0x0F) {
        uint8_t op2 = 0;
        if (!dec_u8(&d, &op2)) { strbuf_free(&sb); goto unknown; }

        /* System / misc 2-byte */
        if (op2 == 0x05) { strbuf_append(&sb, "syscall"); goto ok; }
        if (op2 == 0x06) { strbuf_append(&sb, "clts"); goto ok; }
        if (op2 == 0x07) { strbuf_append(&sb, (d.rex & 8) ? "sysretq" : "sysret"); goto ok; }
        if (op2 == 0x08) { strbuf_append(&sb, "invd"); goto ok; }
        if (op2 == 0x09) { strbuf_append(&sb, "wbinvd"); goto ok; }
        if (op2 == 0x0B) { strbuf_append(&sb, "ud2"); goto ok; }
        if (op2 == 0x30) { strbuf_append(&sb, "wrmsr"); goto ok; }
        if (op2 == 0x31) { strbuf_append(&sb, "rdtsc"); goto ok; }
        if (op2 == 0x32) { strbuf_append(&sb, "rdmsr"); goto ok; }
        if (op2 == 0x33) { strbuf_append(&sb, "rdpmc"); goto ok; }
        if (op2 == 0x34) { strbuf_append(&sb, "sysenter"); goto ok; }
        if (op2 == 0x35) { strbuf_append(&sb, "sysexit"); goto ok; }
        if (op2 == 0xA2) { strbuf_append(&sb, "cpuid"); goto ok; }
        if (op2 == 0xA0) { strbuf_append(&sb, "push fs"); goto ok; }
        if (op2 == 0xA1) { strbuf_append(&sb, "pop fs"); goto ok; }
        if (op2 == 0xA8) { strbuf_append(&sb, "push gs"); goto ok; }
        if (op2 == 0xA9) { strbuf_append(&sb, "pop gs"); goto ok; }

        /* 0F 00 /r (sldt/str/lldt/ltr) */
        if (op2 == 0x00) {
            if (!decode_modrm(&d, 2, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            static const char *const g6[4] = { "sldt","str","lldt","ltr" };
            if ((reg & 7) < 4) { strbuf_printf(&sb, "%s %s", g6[reg & 7], rm); goto ok; }
            strbuf_free(&sb); goto unknown;
        }
        /* 0F 01 (sgdt/sidt/lgdt/lidt/invlpg/swapgs/rdtscp) */
        if (op2 == 0x01 && d.pos < d.len) {
            if (d.code[d.pos] == 0xD0) { d.pos++; strbuf_append(&sb, "xgetbv"); goto ok; }
            if (d.code[d.pos] == 0xF8) { d.pos++; strbuf_append(&sb, "swapgs"); goto ok; }
            if (d.code[d.pos] == 0xF9) { d.pos++; strbuf_append(&sb, "rdtscp"); goto ok; }
            if (!decode_modrm(&d, 0, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            int g = reg & 7;
            if (g == 0) strbuf_printf(&sb, "sgdt %s", rm);
            else if (g == 1) strbuf_printf(&sb, "sidt %s", rm);
            else if (g == 2) strbuf_printf(&sb, "lgdt %s", rm);
            else if (g == 3) strbuf_printf(&sb, "lidt %s", rm);
            else if (g == 7) strbuf_printf(&sb, "invlpg %s", rm);
            else { strbuf_free(&sb); goto unknown; }
            goto ok;
        }
        /* 0F AE fences */
        if (op2 == 0xAE && d.pos < d.len) {
            if (d.code[d.pos] == 0xE8) { d.pos++; strbuf_append(&sb, "lfence"); goto ok; }
            if (d.code[d.pos] == 0xF0) { d.pos++; strbuf_append(&sb, "mfence"); goto ok; }
            if (d.code[d.pos] == 0xF8) { d.pos++; strbuf_append(&sb, "sfence"); goto ok; }
        }
        /* 0F 1F multi-byte nop */
        if (op2 == 0x1F) {
            if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            strbuf_append(&sb, "nop");
            goto ok;
        }
        /* 0F 20..23 mov cr/dr */
        if (op2 >= 0x20 && op2 <= 0x23) {
            int gsz = (bits == 64) ? 8 : 4;
            if (!decode_modrm(&d, gsz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            const char *pfx = (op2 == 0x20 || op2 == 0x22) ? "cr" : "dr";
            if (op2 == 0x20 || op2 == 0x21) strbuf_printf(&sb, "mov %s, %s%d", rm, pfx, reg);
            else strbuf_printf(&sb, "mov %s%d, %s", pfx, reg, rm);
            goto ok;
        }
        /* 0F 40..4F cmovcc */
        if ((op2 & 0xF0) == 0x40) {
            if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "cmov%s %s, %s", CC_NAMES[op2 & 15], gp_name(osz, reg, d.has_rex), rm);
            goto ok;
        }
        /* 0F 80..8F near jcc */
        if ((op2 & 0xF0) == 0x80) {
            int rsz = (bits == 16) ? 2 : 4;
            int64_t rel = 0; uint64_t u = 0;
            if (!dec_imm_sized(&d, rsz, true, &rel, &u)) { strbuf_free(&sb); goto unknown; }
            uint64_t tgt = d.pc + d.pos + (uint64_t)rel;
            if (bits == 16) tgt &= 0xffffu;
            strbuf_printf(&sb, "j%s near 0x%" PRIx64, CC_NAMES[op2 & 15], tgt);
            goto ok;
        }
        /* 0F 90..9F setcc */
        if ((op2 & 0xF0) == 0x90) {
            if (!decode_modrm(&d, 1, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "set%s %s", CC_NAMES[op2 & 15], rm);
            goto ok;
        }
        /* 0F AF imul r, r/m */
        if (op2 == 0xAF) {
            if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "imul %s, %s", gp_name(osz, reg, d.has_rex), rm);
            goto ok;
        }
        /* 0F B0/B1 cmpxchg, 0F C0/C1 xadd */
        if (op2 == 0xB0 || op2 == 0xB1 || op2 == 0xC0 || op2 == 0xC1) {
            int sz = (op2 & 1) ? osz : 1;
            if (!decode_modrm(&d, sz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            fmt_pfx(&d, &sb);
            strbuf_printf(&sb, "%s %s, %s", (op2 >= 0xC0) ? "xadd" : "cmpxchg", rm, gp_name(sz, reg, d.has_rex));
            goto ok;
        }
        /* 0F B6/B7 movzx, 0F BE/BF movsx */
        if (op2 == 0xB6 || op2 == 0xB7 || op2 == 0xBE || op2 == 0xBF) {
            int ssz = (op2 & 1) ? 2 : 1;
            if (!decode_modrm(&d, ssz, true, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "%s %s, %s", (op2 >= 0xBE) ? "movsx" : "movzx", gp_name(osz, reg, d.has_rex), rm);
            goto ok;
        }
        /* 0F BC/BD/B8 bsf/bsr/tzcnt/lzcnt/popcnt */
        if (op2 == 0xBC || op2 == 0xBD || (op2 == 0xB8 && d.pfx_rep == 1)) {
            if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            const char *m = (op2 == 0xB8) ? "popcnt" :
                            (d.pfx_rep == 1) ? (op2 == 0xBC ? "tzcnt" : "lzcnt") :
                            (op2 == 0xBC ? "bsf" : "bsr");
            strbuf_printf(&sb, "%s %s, %s", m, gp_name(osz, reg, d.has_rex), rm);
            goto ok;
        }
        /* 0F A3/AB/B3/BB bt/bts/btr/btc r/m, r and 0F BA r/m, imm8 */
        if (op2 == 0xA3 || op2 == 0xAB || op2 == 0xB3 || op2 == 0xBB) {
            if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            const char *m = (op2 == 0xA3) ? "bt" : (op2 == 0xAB) ? "bts" : (op2 == 0xB3) ? "btr" : "btc";
            fmt_pfx(&d, &sb);
            strbuf_printf(&sb, "%s %s, %s", m, rm, gp_name(osz, reg, d.has_rex));
            goto ok;
        }
        if (op2 == 0xBA) {
            if (!decode_modrm(&d, osz, true, false, 1, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            uint8_t imm = 0; if (!dec_u8(&d, &imm)) { strbuf_free(&sb); goto unknown; }
            int g = reg & 7;
            if (g < 4) { strbuf_free(&sb); goto unknown; }
            static const char *const bmn[4] = { "bt","bts","btr","btc" };
            fmt_pfx(&d, &sb);
            strbuf_printf(&sb, "%s %s, 0x%x", bmn[g - 4], rm, imm);
            goto ok;
        }
        /* 0F A4/A5/AC/AD shld/shrd */
        if (op2 == 0xA4 || op2 == 0xA5 || op2 == 0xAC || op2 == 0xAD) {
            bool has_imm = (op2 == 0xA4 || op2 == 0xAC);
            if (!decode_modrm(&d, osz, false, false, has_imm ? 1 : 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            const char *m = (op2 >= 0xAC) ? "shrd" : "shld";
            if (has_imm) {
                uint8_t imm = 0; if (!dec_u8(&d, &imm)) { strbuf_free(&sb); goto unknown; }
                strbuf_printf(&sb, "%s %s, %s, 0x%x", m, rm, gp_name(osz, reg, d.has_rex), imm);
            } else {
                strbuf_printf(&sb, "%s %s, %s, cl", m, rm, gp_name(osz, reg, d.has_rex));
            }
            goto ok;
        }
        /* 0F C8..CF bswap */
        if (op2 >= 0xC8 && op2 <= 0xCF) {
            int bsz = (d.rex & 8) ? 8 : 4;
            strbuf_printf(&sb, "bswap %s", gp_name(bsz, (op2 & 7) | rex_b, d.has_rex));
            goto ok;
        }
        /* SSE2 / SSE3 / SSSE3 / SSE4.1 (0F, 0F 38, 0F 3A) */
        {
            uint8_t pp = d.pfx_rep == 1 ? 2 : d.pfx_rep == 2 ? 3 : d.pfx_66 ? 1 : 0;
            if (op2 == 0x38 || op2 == 0x3A) {
                uint8_t op3 = 0;
                if (!dec_u8(&d, &op3)) { strbuf_free(&sb); goto unknown; }
                if (disasm_simd_op(&d, (op2 == 0x38) ? 2 : 3, pp, op3, false, &sb)) goto ok;
            } else {
                if (disasm_simd_op(&d, 1, pp, op2, false, &sb)) goto ok;
            }
        }
        strbuf_free(&sb);
        goto unknown;
    }

    /* ---- One-byte opcodes ---- */
    /* ALU 00..3F (sub 0..5) */
    if (op < 0x40 && (op & 7) <= 5) {
        int alu = (op >> 3) & 7;
        int sub = op & 7;
        if (sub <= 3) {
            int sz = (sub & 1) ? osz : 1;
            if (!decode_modrm(&d, sz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
            fmt_pfx(&d, &sb);
            if (sub < 2) strbuf_printf(&sb, "%s %s, %s", ALU_NAMES[alu], rm, gp_name(sz, reg, d.has_rex));
            else strbuf_printf(&sb, "%s %s, %s", ALU_NAMES[alu], gp_name(sz, reg, d.has_rex), rm);
            goto ok;
        }
        if (sub == 4 || sub == 5) {
            int sz = (sub == 4) ? 1 : osz;
            int iw = (sz == 8) ? 4 : sz;
            int64_t s = 0; uint64_t u = 0;
            if (!dec_imm_sized(&d, iw, sz == 8, &s, &u)) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "%s %s, ", ALU_NAMES[alu], gp_name(sz, 0, d.has_rex));
            if (sz == 8) fmt_signed_imm(&sb, s); else strbuf_printf(&sb, "0x%" PRIx64, u);
            goto ok;
        }
    }

    /* Push/Pop seg in 16/32-bit mode */
    if (bits != 64) {
        if (op == 0x06) { strbuf_append(&sb, "push es"); goto ok; }
        if (op == 0x07) { strbuf_append(&sb, "pop es"); goto ok; }
        if (op == 0x0E) { strbuf_append(&sb, "push cs"); goto ok; }
        if (op == 0x16) { strbuf_append(&sb, "push ss"); goto ok; }
        if (op == 0x17) { strbuf_append(&sb, "pop ss"); goto ok; }
        if (op == 0x1E) { strbuf_append(&sb, "push ds"); goto ok; }
        if (op == 0x1F) { strbuf_append(&sb, "pop ds"); goto ok; }
        if (op >= 0x40 && op <= 0x47) { strbuf_printf(&sb, "inc %s", gp_name(osz, op & 7, false)); goto ok; }
        if (op >= 0x48 && op <= 0x4F) { strbuf_printf(&sb, "dec %s", gp_name(osz, op & 7, false)); goto ok; }
        if (op == 0x60) { strbuf_append(&sb, (osz == 4) ? "pushad" : "pusha"); goto ok; }
        if (op == 0x61) { strbuf_append(&sb, (osz == 4) ? "popad" : "popa"); goto ok; }
        if (op == 0xCE) { strbuf_append(&sb, "into"); goto ok; }
    }

    /* Push/Pop GP reg 50..5F */
    if (op >= 0x50 && op <= 0x5F) {
        strbuf_printf(&sb, "%s %s", (op < 0x58) ? "push" : "pop", gp_name(osz64, (op & 7) | rex_b, d.has_rex));
        goto ok;
    }

    /* MOVSXD 63 in 64-bit mode */
    if (op == 0x63 && bits == 64) {
        if (!decode_modrm(&d, 4, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "movsxd %s, %s", gp_name(osz, reg, d.has_rex), rm);
        goto ok;
    }

    /* Push imm 68 / 6A */
    if (op == 0x68 || op == 0x6A) {
        int iw = (op == 0x6A) ? 1 : (bits == 16 ? (d.pfx_66 ? 4 : 2) : (d.pfx_66 ? 2 : 4));
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, iw, true, &s, &u)) { strbuf_free(&sb); goto unknown; }
        strbuf_append(&sb, "push ");
        fmt_signed_imm(&sb, s);
        goto ok;
    }

    /* IMUL r, r/m, imm 69 / 6B */
    if (op == 0x69 || op == 0x6B) {
        int iw = (op == 0x6B) ? 1 : ((osz == 8) ? 4 : osz);
        if (!decode_modrm(&d, osz, false, false, iw, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, iw, true, &s, &u)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "imul %s, %s, ", gp_name(osz, reg, d.has_rex), rm);
        fmt_signed_imm(&sb, s);
        goto ok;
    }

    /* String I/O 6C..6F */
    if (op >= 0x6C && op <= 0x6F) {
        fmt_pfx(&d, &sb);
        if (asz != bits) strbuf_printf(&sb, "a%d ", asz);
        if (op == 0x6C) strbuf_append(&sb, "insb");
        else if (op == 0x6D) strbuf_append(&sb, (osz == 2) ? "insw" : "insd");
        else if (op == 0x6E) strbuf_append(&sb, "outsb");
        else strbuf_append(&sb, (osz == 2) ? "outsw" : "outsd");
        goto ok;
    }

    /* Short jcc 70..7F */
    if ((op & 0xF0) == 0x70) {
        uint8_t u8 = 0; if (!dec_u8(&d, &u8)) { strbuf_free(&sb); goto unknown; }
        uint64_t tgt = d.pc + d.pos + (uint64_t)(int64_t)(int8_t)u8;
        if (bits == 16) tgt &= 0xffffu;
        strbuf_printf(&sb, "j%s short 0x%" PRIx64, CC_NAMES[op & 15], tgt);
        goto ok;
    }

    /* ALU imm 80, 81, 83 */
    if (op == 0x80 || op == 0x81 || op == 0x83) {
        int sz = (op == 0x80) ? 1 : osz;
        int iw = (op == 0x80 || op == 0x83) ? 1 : ((sz == 8) ? 4 : sz);
        if (!decode_modrm(&d, sz, true, false, iw, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, iw, op == 0x83 || sz == 8, &s, &u)) { strbuf_free(&sb); goto unknown; }
        fmt_pfx(&d, &sb);
        strbuf_printf(&sb, "%s %s, ", ALU_NAMES[reg & 7], rm);
        if (op == 0x83 || sz == 8) fmt_signed_imm(&sb, s); else strbuf_printf(&sb, "0x%" PRIx64, u);
        goto ok;
    }

    /* TEST 84/85, XCHG 86/87 */
    if (op >= 0x84 && op <= 0x87) {
        int sz = (op & 1) ? osz : 1;
        if (!decode_modrm(&d, sz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        fmt_pfx(&d, &sb);
        strbuf_printf(&sb, "%s %s, %s", (op < 0x86) ? "test" : "xchg", rm, gp_name(sz, reg, d.has_rex));
        goto ok;
    }

    /* MOV 88..8B */
    if (op >= 0x88 && op <= 0x8B) {
        int sz = (op & 1) ? osz : 1;
        if (!decode_modrm(&d, sz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        if (op < 0x8A) strbuf_printf(&sb, "mov %s, %s", rm, gp_name(sz, reg, d.has_rex));
        else strbuf_printf(&sb, "mov %s, %s", gp_name(sz, reg, d.has_rex), rm);
        goto ok;
    }

    /* MOV sreg 8C / 8E, LEA 8D, POP r/m 8F */
    if (op == 0x8C || op == 0x8E) {
        if (!decode_modrm(&d, (op == 0x8C) ? osz : 2, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        if ((reg & 7) >= 6) { strbuf_free(&sb); goto unknown; }
        if (op == 0x8C) strbuf_printf(&sb, "mov %s, %s", rm, SREG[reg & 7]);
        else strbuf_printf(&sb, "mov %s, %s", SREG[reg & 7], rm);
        goto ok;
    }
    if (op == 0x8D) {
        if (!decode_modrm(&d, osz, false, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "lea %s, %s", gp_name(osz, reg, d.has_rex), rm);
        goto ok;
    }
    if (op == 0x8F) {
        if (!decode_modrm(&d, osz64, true, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        if ((reg & 7) != 0) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "pop %s", rm);
        goto ok;
    }

    /* NOP / PAUSE / XCHG acc, r 90..97 */
    if (op == 0x90) {
        if (d.pfx_rep == 1) { strbuf_append(&sb, "pause"); goto ok; }
        if (!rex_b) { strbuf_append(&sb, "nop"); goto ok; }
        strbuf_printf(&sb, "xchg %s, %s", gp_name(osz, 0, d.has_rex), gp_name(osz, rex_b, d.has_rex));
        goto ok;
    }
    if (op >= 0x91 && op <= 0x97) {
        strbuf_printf(&sb, "xchg %s, %s", gp_name(osz, 0, d.has_rex), gp_name(osz, (op & 7) | rex_b, d.has_rex));
        goto ok;
    }

    /* Sign-extend, flags, call far */
    if (op == 0x98) { strbuf_append(&sb, (osz == 2) ? "cbw" : (osz == 4) ? "cwde" : "cdqe"); goto ok; }
    if (op == 0x99) { strbuf_append(&sb, (osz == 2) ? "cwd" : (osz == 4) ? "cdq" : "cqo"); goto ok; }
    if (op == 0x9A && bits != 64) {
        int64_t s = 0; uint64_t off = 0; uint16_t seg = 0;
        if (!dec_imm_sized(&d, osz, false, &s, &off) || !dec_u16(&d, &seg)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "call 0x%x:0x%" PRIx64, seg, off);
        goto ok;
    }
    if (op == 0x9C) { strbuf_append(&sb, (osz64 == 2) ? (bits == 16 ? "pushf" : "o16 pushf") : (osz64 == 8 ? "pushfq" : "pushfd")); goto ok; }
    if (op == 0x9D) { strbuf_append(&sb, (osz64 == 2) ? (bits == 16 ? "popf" : "o16 popf") : (osz64 == 8 ? "popfq" : "popfd")); goto ok; }
    if (op == 0x9E) { strbuf_append(&sb, "sahf"); goto ok; }
    if (op == 0x9F) { strbuf_append(&sb, "lahf"); goto ok; }

    /* MOV moffs A0..A3 */
    if (op >= 0xA0 && op <= 0xA3) {
        int sz = (op & 1) ? osz : 1;
        int abytes = asz / 8;
        int64_t s = 0; uint64_t addr = 0;
        if (!dec_imm_sized(&d, abytes, false, &s, &addr)) { strbuf_free(&sb); goto unknown; }
        char membuf[64];
        if (d.pfx_seg >= 0) snprintf(membuf, sizeof(membuf), "[%s:abs 0x%" PRIx64 "]", SREG[d.pfx_seg], addr);
        else if (bits == 64) snprintf(membuf, sizeof(membuf), "[abs 0x%" PRIx64 "]", addr);
        else snprintf(membuf, sizeof(membuf), "[0x%" PRIx64 "]", addr);
        if (op < 0xA2) strbuf_printf(&sb, "mov %s, %s", gp_name(sz, 0, d.has_rex), membuf);
        else strbuf_printf(&sb, "mov %s, %s", membuf, gp_name(sz, 0, d.has_rex));
        goto ok;
    }

    /* String ops A4..AF */
    if (op >= 0xA4 && op <= 0xAF && op != 0xA8 && op != 0xA9) {
        fmt_pfx(&d, &sb);
        if (asz != bits) strbuf_printf(&sb, "a%d ", asz);
        const char *suf = (op & 1) ? ((osz == 2) ? "w" : (osz == 4) ? "d" : "q") : "b";
        const char *base_s = (op <= 0xA5) ? "movs" : (op <= 0xA7) ? "cmps" :
                             (op <= 0xAB) ? "stos" : (op <= 0xAD) ? "lods" : "scas";
        strbuf_printf(&sb, "%s%s", base_s, suf);
        goto ok;
    }
    if (op == 0xA8 || op == 0xA9) {
        int sz = (op == 0xA8) ? 1 : osz;
        int iw = (sz == 8) ? 4 : sz;
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, iw, sz == 8, &s, &u)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "test %s, 0x%" PRIx64, gp_name(sz, 0, d.has_rex), u);
        goto ok;
    }

    /* MOV r, imm B0..BF */
    if (op >= 0xB0 && op <= 0xBF) {
        int sz = (op < 0xB8) ? 1 : osz;
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, sz, false, &s, &u)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "mov %s, 0x%" PRIx64, gp_name(sz, (op & 7) | rex_b, d.has_rex), u);
        goto ok;
    }

    /* Shifts C0/C1/D0/D1/D2/D3 */
    if (op == 0xC0 || op == 0xC1 || (op >= 0xD0 && op <= 0xD3)) {
        int sz = (op & 1) ? osz : 1;
        bool has_imm = (op == 0xC0 || op == 0xC1);
        if (!decode_modrm(&d, sz, true, false, has_imm ? 1 : 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        if ((reg & 7) == 6) { strbuf_free(&sb); goto unknown; }
        if (has_imm) {
            uint8_t imm = 0; if (!dec_u8(&d, &imm)) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "%s %s, 0x%x", SH_NAMES[reg & 7], rm, imm);
        } else if (op <= 0xD1) {
            strbuf_printf(&sb, "%s %s, 1", SH_NAMES[reg & 7], rm);
        } else {
            strbuf_printf(&sb, "%s %s, cl", SH_NAMES[reg & 7], rm);
        }
        goto ok;
    }

    /* RET / RETF / LEAVE / INT / IRET */
    if (op == 0xC2 || op == 0xCA) {
        uint16_t imm = 0; if (!dec_u16(&d, &imm)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "%s 0x%x", (op == 0xC2) ? "ret" : "retf", imm);
        goto ok;
    }
    if (op == 0xC3) { strbuf_append(&sb, "ret"); goto ok; }
    if (op == 0xC9) { strbuf_append(&sb, "leave"); goto ok; }
    if (op == 0xCB) { strbuf_append(&sb, "retf"); goto ok; }
    if (op == 0xCC) { strbuf_append(&sb, "int3"); goto ok; }
    if (op == 0xCD) {
        uint8_t v = 0; if (!dec_u8(&d, &v)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "int 0x%x", v);
        goto ok;
    }
    if (op == 0xCF) { strbuf_append(&sb, (osz == 8) ? "iretq" : (osz == 4) ? "iretd" : "iret"); goto ok; }

    /* MOV r/m, imm C6 / C7 */
    if (op == 0xC6 || op == 0xC7) {
        int sz = (op == 0xC6) ? 1 : osz;
        int iw = (sz == 8) ? 4 : sz;
        if (!decode_modrm(&d, sz, true, false, iw, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        if ((reg & 7) != 0) { strbuf_free(&sb); goto unknown; }
        int64_t s = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, iw, sz == 8, &s, &u)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "mov %s, ", rm);
        if (sz == 8) fmt_signed_imm(&sb, s); else strbuf_printf(&sb, "0x%" PRIx64, u);
        goto ok;
    }

    if (op == 0xD7) { strbuf_append(&sb, "xlatb"); goto ok; }

    /* LOOP / JCXZ / IN / OUT / CALL / JMP E0..EF */
    if (op >= 0xE0 && op <= 0xE3) {
        uint8_t u8 = 0; if (!dec_u8(&d, &u8)) { strbuf_free(&sb); goto unknown; }
        uint64_t tgt = d.pc + d.pos + (uint64_t)(int64_t)(int8_t)u8;
        if (bits == 16) tgt &= 0xffffu;
        const char *m = (op == 0xE0) ? "loopne" : (op == 0xE1) ? "loope" : (op == 0xE2) ? "loop" :
                        (asz == 16) ? "jcxz" : (asz == 32) ? "jecxz" : "jrcxz";
        strbuf_printf(&sb, "%s 0x%" PRIx64, m, tgt);
        goto ok;
    }
    if (op >= 0xE4 && op <= 0xE7) {
        uint8_t port = 0; if (!dec_u8(&d, &port)) { strbuf_free(&sb); goto unknown; }
        int sz = (op & 1) ? ((osz == 8) ? 4 : osz) : 1;
        if (op <= 0xE5) strbuf_printf(&sb, "in %s, 0x%x", gp_name(sz, 0, false), port);
        else strbuf_printf(&sb, "out 0x%x, %s", port, gp_name(sz, 0, false));
        goto ok;
    }
    if (op == 0xE8 || op == 0xE9) {
        int rsz = (bits == 16) ? (d.pfx_66 ? 4 : 2) : (d.pfx_66 && bits == 32 ? 2 : 4);
        int64_t rel = 0; uint64_t u = 0;
        if (!dec_imm_sized(&d, rsz, true, &rel, &u)) { strbuf_free(&sb); goto unknown; }
        uint64_t tgt = d.pc + d.pos + (uint64_t)rel;
        if (bits == 16) tgt &= 0xffffu;
        if (op == 0xE8) strbuf_printf(&sb, "call 0x%" PRIx64, tgt);
        else strbuf_printf(&sb, "jmp near 0x%" PRIx64, tgt);
        goto ok;
    }
    if (op == 0xEA && bits != 64) {
        int64_t s = 0; uint64_t off = 0; uint16_t seg = 0;
        if (!dec_imm_sized(&d, osz, false, &s, &off) || !dec_u16(&d, &seg)) { strbuf_free(&sb); goto unknown; }
        strbuf_printf(&sb, "jmp 0x%x:0x%" PRIx64, seg, off);
        goto ok;
    }
    if (op == 0xEB) {
        uint8_t u8 = 0; if (!dec_u8(&d, &u8)) { strbuf_free(&sb); goto unknown; }
        uint64_t tgt = d.pc + d.pos + (uint64_t)(int64_t)(int8_t)u8;
        if (bits == 16) tgt &= 0xffffu;
        strbuf_printf(&sb, "jmp short 0x%" PRIx64, tgt);
        goto ok;
    }
    if (op >= 0xEC && op <= 0xEF) {
        int sz = (op & 1) ? ((osz == 8) ? 4 : osz) : 1;
        if (op <= 0xED) strbuf_printf(&sb, "in %s, dx", gp_name(sz, 0, false));
        else strbuf_printf(&sb, "out dx, %s", gp_name(sz, 0, false));
        goto ok;
    }

    /* Flag & misc 1-byte F4..FD */
    if (op == 0xF4) { strbuf_append(&sb, "hlt"); goto ok; }
    if (op == 0xF5) { strbuf_append(&sb, "cmc"); goto ok; }
    if (op == 0xF8) { strbuf_append(&sb, "clc"); goto ok; }
    if (op == 0xF9) { strbuf_append(&sb, "stc"); goto ok; }
    if (op == 0xFA) { strbuf_append(&sb, "cli"); goto ok; }
    if (op == 0xFB) { strbuf_append(&sb, "sti"); goto ok; }
    if (op == 0xFC) { strbuf_append(&sb, "cld"); goto ok; }
    if (op == 0xFD) { strbuf_append(&sb, "std"); goto ok; }

    /* Group 3: F6 / F7 */
    if (op == 0xF6 || op == 0xF7) {
        int sz = (op == 0xF6) ? 1 : osz;
        /* Peek modrm reg field to know if immediate follows (test is /0 or /1) */
        if (d.pos >= d.len) { strbuf_free(&sb); goto unknown; }
        int peek_ext = (d.code[d.pos] >> 3) & 7;
        int iw = (peek_ext == 0 || peek_ext == 1) ? ((sz == 8) ? 4 : sz) : 0;
        if (!decode_modrm(&d, sz, true, false, iw, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        int g = reg & 7;
        if (g == 0 || g == 1) {
            int64_t s = 0; uint64_t u = 0;
            if (!dec_imm_sized(&d, iw, sz == 8, &s, &u)) { strbuf_free(&sb); goto unknown; }
            strbuf_printf(&sb, "test %s, 0x%" PRIx64, rm, u);
            goto ok;
        }
        static const char *const g3[8] = { "test","test","not","neg","mul","imul","div","idiv" };
        fmt_pfx(&d, &sb);
        strbuf_printf(&sb, "%s %s", g3[g], rm);
        goto ok;
    }

    /* Group 4/5: FE / FF */
    if (op == 0xFE || op == 0xFF) {
        if (d.pos >= d.len) { strbuf_free(&sb); goto unknown; }
        int peek_ext = (d.code[d.pos] >> 3) & 7;
        int sz = (op == 0xFE) ? 1 : ((peek_ext == 2 || peek_ext == 4 || peek_ext == 6) ? osz64 : osz);
        if (!decode_modrm(&d, sz, true, false, 0, &reg, rm, sizeof(rm))) { strbuf_free(&sb); goto unknown; }
        int g = reg & 7;
        if (op == 0xFE && g > 1) { strbuf_free(&sb); goto unknown; }
        if (g == 0) { fmt_pfx(&d, &sb); strbuf_printf(&sb, "inc %s", rm); goto ok; }
        if (g == 1) { fmt_pfx(&d, &sb); strbuf_printf(&sb, "dec %s", rm); goto ok; }
        if (g == 2) { strbuf_printf(&sb, "call %s", rm); goto ok; }
        if (g == 4) { strbuf_printf(&sb, "jmp %s", rm); goto ok; }
        if (g == 6) { strbuf_printf(&sb, "push %s", rm); goto ok; }
    }

    strbuf_free(&sb);
unknown:
    snprintf(out_text, out_cap, "byte 0x%02x", code[0]);
    return 1;

ok:
    snprintf(out_text, out_cap, "%s", sb.data ? sb.data : "");
    strbuf_free(&sb);
    return d.pos;
}

void x86_disasm_buffer(const uint8_t *code, size_t len, const X86DisasmOpts *opts, FILE *out) {
    if (opts->source_mode) {
        fprintf(out, "bits %d\n", opts->bits);
        if (opts->org != 0) fprintf(out, "org 0x%" PRIx64 "\n", opts->org);
        fprintf(out, "\n");
    }

    size_t off = 0;
    char text[256];
    while (off < len) {
        uint64_t pc = opts->org + off;
        size_t n = x86_disasm_one(code + off, len - off, pc, opts->bits, text, sizeof(text));
        if (n == 0) n = 1;
        if (opts->source_mode) {
            fprintf(out, "\t%s\n", text);
        } else {
            fprintf(out, "%08" PRIx64 ":  ", pc);
            for (size_t i = 0; i < n; i++) fprintf(out, "%02x ", code[off + i]);
            for (size_t i = n; i < 10; i++) fprintf(out, "   ");
            fprintf(out, " %s\n", text);
        }
        off += n;
    }
}
