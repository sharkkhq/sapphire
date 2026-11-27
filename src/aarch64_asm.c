#include "aarch64.h"
#include "elf64_obj.h"

#include <ctype.h>
#include <stdlib.h>
#include <string.h>

/* ---- Registers, Condition Codes, System Registers, Bitmask Immediates ---- */

bool a64_parse_reg(const char *name, A64Reg *out) {
    if (ascii_strcasecmp(name, "sp") == 0) {
        if (out) { out->cls = A64_REG_SP; out->num = 31; }
        return true;
    }
    if (ascii_strcasecmp(name, "wsp") == 0) {
        if (out) { out->cls = A64_REG_WSP; out->num = 31; }
        return true;
    }
    if (ascii_strcasecmp(name, "xzr") == 0) {
        if (out) { out->cls = A64_REG_X; out->num = 31; }
        return true;
    }
    if (ascii_strcasecmp(name, "wzr") == 0) {
        if (out) { out->cls = A64_REG_W; out->num = 31; }
        return true;
    }
    if (ascii_strcasecmp(name, "lr") == 0) {
        if (out) { out->cls = A64_REG_X; out->num = 30; }
        return true;
    }
    if (ascii_strcasecmp(name, "fp") == 0) {
        if (out) { memset(out, 0, sizeof(*out)); out->cls = A64_REG_X; out->num = 29; }
        return true;
    }
    char c0 = (char)ascii_tolower((unsigned char)name[0]);
    if ((c0 == 'x' || c0 == 'w') && name[1] >= '0' && name[1] <= '9') {
        if (name[1] == '0' && name[2] != '\0') return false;
        int v = 0;
        for (size_t i = 1; name[i]; i++) {
            if (name[i] < '0' || name[i] > '9') return false;
            v = v * 10 + (name[i] - '0');
            if (v > 30) return false;
        }
        if (out) {
            memset(out, 0, sizeof(*out));
            out->cls = (c0 == 'x') ? A64_REG_X : A64_REG_W;
            out->num = (uint32_t)v;
        }
        return true;
    }
    if ((c0 == 'b' || c0 == 'h' || c0 == 's' || c0 == 'd' || c0 == 'q' || c0 == 'v') &&
        name[1] >= '0' && name[1] <= '9') {
        if (name[1] == '0' && name[2] != '\0') return false;
        int v = 0;
        for (size_t i = 1; name[i]; i++) {
            if (name[i] < '0' || name[i] > '9') return false;
            v = v * 10 + (name[i] - '0');
            if (v > 31) return false;
        }
        if (out) {
            memset(out, 0, sizeof(*out));
            out->cls = (c0 == 'b') ? A64_REG_B :
                       (c0 == 'h') ? A64_REG_H :
                       (c0 == 's') ? A64_REG_S :
                       (c0 == 'd') ? A64_REG_D :
                       (c0 == 'q') ? A64_REG_Q : A64_REG_V;
            out->num = (uint32_t)v;
        }
        return true;
    }
    return false;
}

bool a64_is_reserved_reg(const char *name) {
    return a64_parse_reg(name, NULL);
}

/* System register table: enc = ((op0-2)<<14) | (op1<<11) | (crn<<7) | (crm<<3) | op2 */
#define SYSENC(op0, op1, crn, crm, op2) \
    ((((uint32_t)((op0) - 2) & 1u) << 14) | (((uint32_t)(op1) & 7u) << 11) | \
     (((uint32_t)(crn) & 15u) << 7) | (((uint32_t)(crm) & 15u) << 3) | ((uint32_t)(op2) & 7u))

static const struct { const char *name; uint32_t enc; } SYSREG_TBL[] = {
    { "nzcv",        SYSENC(3, 3, 4, 2, 0) },
    { "daif",        SYSENC(3, 3, 4, 2, 1) },
    { "currentel",   SYSENC(3, 0, 4, 2, 2) },
    { "spsel",       SYSENC(3, 0, 4, 2, 0) },
    { "elr_el1",     SYSENC(3, 0, 4, 0, 1) },
    { "elr_el2",     SYSENC(3, 4, 4, 0, 1) },
    { "elr_el3",     SYSENC(3, 6, 4, 0, 1) },
    { "spsr_el1",    SYSENC(3, 0, 4, 0, 0) },
    { "spsr_el2",    SYSENC(3, 4, 4, 0, 0) },
    { "spsr_el3",    SYSENC(3, 6, 4, 0, 0) },
    { "sp_el0",      SYSENC(3, 0, 4, 1, 0) },
    { "sp_el1",      SYSENC(3, 4, 4, 1, 0) },
    { "sp_el2",      SYSENC(3, 6, 4, 1, 0) },
    { "sctlr_el1",   SYSENC(3, 0, 1, 0, 0) },
    { "sctlr_el2",   SYSENC(3, 4, 1, 0, 0) },
    { "sctlr_el3",   SYSENC(3, 6, 1, 0, 0) },
    { "cpacr_el1",   SYSENC(3, 0, 1, 0, 2) },
    { "hcr_el2",     SYSENC(3, 4, 1, 1, 0) },
    { "scr_el3",     SYSENC(3, 6, 1, 1, 0) },
    { "ttbr0_el1",   SYSENC(3, 0, 2, 0, 0) },
    { "ttbr1_el1",   SYSENC(3, 0, 2, 0, 1) },
    { "tcr_el1",     SYSENC(3, 0, 2, 0, 2) },
    { "esr_el1",     SYSENC(3, 0, 5, 2, 0) },
    { "esr_el2",     SYSENC(3, 4, 5, 2, 0) },
    { "esr_el3",     SYSENC(3, 6, 5, 2, 0) },
    { "far_el1",     SYSENC(3, 0, 6, 0, 0) },
    { "far_el2",     SYSENC(3, 4, 6, 0, 0) },
    { "far_el3",     SYSENC(3, 6, 6, 0, 0) },
    { "mair_el1",    SYSENC(3, 0, 10, 2, 0) },
    { "vbar_el1",    SYSENC(3, 0, 12, 0, 0) },
    { "vbar_el2",    SYSENC(3, 4, 12, 0, 0) },
    { "vbar_el3",    SYSENC(3, 6, 12, 0, 0) },
    { "midr_el1",    SYSENC(3, 0, 0, 0, 0) },
    { "mpidr_el1",   SYSENC(3, 0, 0, 0, 5) },
    { "tpidr_el0",   SYSENC(3, 3, 13, 0, 2) },
    { "tpidr_el1",   SYSENC(3, 0, 13, 0, 4) },
    { "cntfrq_el0",  SYSENC(3, 3, 14, 0, 0) },
    { "cntpct_el0",  SYSENC(3, 3, 14, 0, 1) },
    { "cntvct_el0",  SYSENC(3, 3, 14, 0, 2) },
    { "cntp_tval_el0", SYSENC(3, 3, 14, 2, 0) },
    { "cntp_ctl_el0",  SYSENC(3, 3, 14, 2, 1) },
    { "cntp_cval_el0", SYSENC(3, 3, 14, 2, 2) },
};

bool a64_parse_sysreg(const char *name, uint32_t *out_enc) {
    for (size_t i = 0; i < sizeof(SYSREG_TBL) / sizeof(SYSREG_TBL[0]); i++) {
        if (ascii_strcasecmp(name, SYSREG_TBL[i].name) == 0) {
            if (out_enc) *out_enc = SYSREG_TBL[i].enc;
            return true;
        }
    }
    /* Generic s<op0>_<op1>_c<crn>_c<crm>_<op2> */
    unsigned op0, op1, crn, crm, op2;
    char c0 = (char)ascii_tolower((unsigned char)name[0]);
    if (c0 == 's') {
        int n = 0;
        if (sscanf(name + 1, "%u_%u_c%u_c%u_%u%n", &op0, &op1, &crn, &crm, &op2, &n) == 5 &&
            name[1 + n] == '\0' && (op0 == 2 || op0 == 3) && op1 < 8 && crn < 16 && crm < 16 && op2 < 8) {
            if (out_enc) *out_enc = SYSENC(op0, op1, crn, crm, op2);
            return true;
        }
        if (sscanf(name + 1, "%u_%u_C%u_C%u_%u%n", &op0, &op1, &crn, &crm, &op2, &n) == 5 &&
            name[1 + n] == '\0' && (op0 == 2 || op0 == 3) && op1 < 8 && crn < 16 && crm < 16 && op2 < 8) {
            if (out_enc) *out_enc = SYSENC(op0, op1, crn, crm, op2);
            return true;
        }
    }
    return false;
}

const char *a64_sysreg_name(uint32_t enc, char *buf, size_t buf_sz) {
    enc &= 0x7FFFu;
    for (size_t i = 0; i < sizeof(SYSREG_TBL) / sizeof(SYSREG_TBL[0]); i++) {
        if (SYSREG_TBL[i].enc == enc) {
            snprintf(buf, buf_sz, "%s", SYSREG_TBL[i].name);
            return buf;
        }
    }
    uint32_t op0 = ((enc >> 14) & 1u) + 2u;
    uint32_t op1 = (enc >> 11) & 7u;
    uint32_t crn = (enc >> 7) & 15u;
    uint32_t crm = (enc >> 3) & 15u;
    uint32_t op2 = enc & 7u;
    snprintf(buf, buf_sz, "s%u_%u_c%u_c%u_%u", op0, op1, crn, crm, op2);
    return buf;
}

int a64_parse_cond(const char *s) {
    static const struct { const char *n; int c; } tbl[] = {
        { "eq", 0 }, { "ne", 1 },
        { "cs", 2 }, { "hs", 2 },
        { "cc", 3 }, { "lo", 3 },
        { "mi", 4 }, { "pl", 5 },
        { "vs", 6 }, { "vc", 7 },
        { "hi", 8 }, { "ls", 9 },
        { "ge", 10 }, { "lt", 11 },
        { "gt", 12 }, { "le", 13 },
        { "al", 14 }, { "nv", 15 },
    };
    for (size_t i = 0; i < sizeof(tbl) / sizeof(tbl[0]); i++) {
        if (ascii_strcasecmp(s, tbl[i].n) == 0) return tbl[i].c;
    }
    return -1;
}

const char *a64_cond_name(int cond) {
    static const char *const names[16] = {
        "eq","ne","hs","lo","mi","pl","vs","vc",
        "hi","ls","ge","lt","gt","le","al","nv"
    };
    return names[cond & 15];
}

static uint64_t rotr_n(uint64_t v, uint32_t r, uint32_t width) {
    r %= width;
    if (r == 0) return v;
    uint64_t mask = (width == 64) ? ~0ULL : ((1ULL << width) - 1);
    v &= mask;
    return ((v >> r) | (v << (width - r))) & mask;
}

bool a64_encode_bitmask_imm(uint64_t val, int reg_bits, uint32_t *out_n,
                            uint32_t *out_immr, uint32_t *out_imms) {
    uint64_t full_mask = (reg_bits == 64) ? ~0ULL : 0xffffffffULL;
    val &= full_mask;
    if (val == 0 || val == full_mask) return false;

    /* Find smallest repeating element size e in {2, 4, 8, 16, 32, 64} */
    uint32_t e = (uint32_t)reg_bits;
    for (uint32_t size = 2; size <= (uint32_t)reg_bits; size <<= 1) {
        uint64_t emask = (size == 64) ? ~0ULL : ((1ULL << size) - 1);
        uint64_t pat = val & emask;
        uint64_t rep = 0;
        for (uint32_t sh = 0; sh < (uint32_t)reg_bits; sh += size) {
            rep |= pat << sh;
        }
        if ((rep & full_mask) == val) {
            e = size;
            break;
        }
    }

    uint64_t emask = (e == 64) ? ~0ULL : ((1ULL << e) - 1);
    uint64_t elem = val & emask;
    /* Count 1-bits in elem */
    uint32_t ones = 0;
    for (uint32_t i = 0; i < e; i++) {
        if ((elem >> i) & 1u) ones++;
    }
    if (ones == 0 || ones == e) return false;

    uint64_t canon = (1ULL << ones) - 1;
    for (uint32_t r = 0; r < e; r++) {
        if (rotr_n(canon, r, e) == elem) {
            uint32_t n = (e == 64) ? 1u : 0u;
            uint32_t imms = (e == 64) ? (ones - 1) : (((~(2u * e - 1u)) & 0x3Fu) | (ones - 1));
            if (out_n) *out_n = n;
            if (out_immr) *out_immr = r;
            if (out_imms) *out_imms = imms;
            return true;
        }
    }
    return false;
}

bool a64_decode_bitmask_imm(uint32_t n, uint32_t immr, uint32_t imms,
                            int reg_bits, uint64_t *out_val) {
    if (reg_bits == 32 && n != 0) return false;
    uint32_t combined = ((n & 1u) << 6) | ((~imms) & 0x3Fu);
    int len = -1;
    for (int i = 6; i >= 0; i--) {
        if ((combined >> i) & 1u) { len = i; break; }
    }
    if (len < 1) return false;
    uint32_t esize = 1u << len;
    if (esize > (uint32_t)reg_bits) return false;
    uint32_t levels = esize - 1;
    uint32_t s = imms & levels;
    uint32_t r = immr & levels;
    if (s == levels) return false;
    uint64_t welem = (1ULL << (s + 1)) - 1;
    uint64_t elem = rotr_n(welem, r, esize);
    uint64_t res = 0;
    for (uint32_t sh = 0; sh < (uint32_t)reg_bits; sh += esize) {
        res |= elem << sh;
    }
    if (out_val) *out_val = res;
    return true;
}

/* ---- Parser ---- */

void a64_insn_free(A64Insn *insn) {
    if (!insn) return;
    free(insn->mnemonic);
    for (int i = 0; i < insn->op_count; i++) {
        expr_free(insn->ops[i].imm);
        expr_free(insn->ops[i].offset);
        expr_free(insn->ops[i].mem_mod_amt);
        expr_free(insn->ops[i].mod_amt);
        free(insn->ops[i].ident);
    }
    free(insn);
}

static A64ModKind parse_mod_kind(const char *s) {
    if (ascii_strcasecmp(s, "lsl") == 0) return A64_SHIFT_LSL;
    if (ascii_strcasecmp(s, "lsr") == 0) return A64_SHIFT_LSR;
    if (ascii_strcasecmp(s, "asr") == 0) return A64_SHIFT_ASR;
    if (ascii_strcasecmp(s, "ror") == 0) return A64_SHIFT_ROR;
    if (ascii_strcasecmp(s, "uxtb") == 0) return A64_EXT_UXTB;
    if (ascii_strcasecmp(s, "uxth") == 0) return A64_EXT_UXTH;
    if (ascii_strcasecmp(s, "uxtw") == 0) return A64_EXT_UXTW;
    if (ascii_strcasecmp(s, "uxtx") == 0) return A64_EXT_UXTX;
    if (ascii_strcasecmp(s, "sxtb") == 0) return A64_EXT_SXTB;
    if (ascii_strcasecmp(s, "sxth") == 0) return A64_EXT_SXTH;
    if (ascii_strcasecmp(s, "sxtw") == 0) return A64_EXT_SXTW;
    if (ascii_strcasecmp(s, "sxtx") == 0) return A64_EXT_SXTX;
    return A64_SHIFT_NONE;
}

static bool parse_a64_mem(const Token *toks, size_t ntoks, size_t *pos,
                          A64Operand *op, DiagList *diags) {
    SrcLoc lbr = toks[*pos].loc;
    (*pos)++; /* '[' */
    op->kind = A64_OP_MEM;
    op->mem_mode = A64_MEM_OFFSET;

    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
        !a64_parse_reg(toks[*pos].text, &op->base) ||
        (op->base.cls != A64_REG_X && op->base.cls != A64_REG_SP)) {
        diag_error(diags, toks[*pos < ntoks ? *pos : ntoks - 1].loc,
                   "expected 64-bit base register (x0..x30 or sp) after '['");
        return false;
    }
    if (op->base.cls == A64_REG_X && op->base.num == 31) {
        diag_error(diags, toks[*pos].loc, "xzr cannot be used as a memory base register");
        return false;
    }
    (*pos)++;

    if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
        (*pos)++;
        /* Either register offset or immediate offset */
        A64Reg idx_reg;
        if (*pos < ntoks && toks[*pos].kind == TOK_IDENT &&
            !(*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT) &&
            a64_parse_reg(toks[*pos].text, &idx_reg)) {
            if (idx_reg.cls != A64_REG_X && idx_reg.cls != A64_REG_W) {
                diag_error(diags, toks[*pos].loc, "invalid index register in memory operand");
                return false;
            }
            op->mem_mode = A64_MEM_REG;
            op->index = idx_reg;
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(diags, toks[*pos < ntoks ? *pos : ntoks - 1].loc,
                               "expected shift/extend modifier in memory operand");
                    return false;
                }
                op->mem_mod = parse_mod_kind(toks[*pos].text);
                if (op->mem_mod == A64_SHIFT_NONE) {
                    diag_error(diags, toks[*pos].loc, "unknown modifier '%s'", toks[*pos].text);
                    return false;
                }
                (*pos)++;
                if (*pos < ntoks && toks[*pos].kind != TOK_RBRACKET) {
                    if (toks[*pos].kind == TOK_HASH) (*pos)++;
                    op->mem_mod_amt = expr_parse(toks, ntoks, pos, diags);
                    if (!op->mem_mod_amt) return false;
                }
            }
        } else {
            if (*pos < ntoks && toks[*pos].kind == TOK_HASH) (*pos)++;
            op->offset = expr_parse(toks, ntoks, pos, diags);
            if (!op->offset) return false;
        }
    }

    if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
        diag_error(diags, lbr, "expected ']' to close memory operand");
        return false;
    }
    (*pos)++;

    if (*pos < ntoks && toks[*pos].kind == TOK_BANG) {
        if (op->mem_mode != A64_MEM_OFFSET) {
            diag_error(diags, toks[*pos].loc, "pre-index '!' cannot be used with register offset");
            return false;
        }
        op->mem_mode = A64_MEM_PRE;
        (*pos)++;
    } else if (op->mem_mode == A64_MEM_OFFSET && op->offset == NULL &&
               *pos + 1 < ntoks && toks[*pos].kind == TOK_COMMA) {
        /* Post-index: [Xn], #imm or [Xn], Xm (for ld1/st1) */
        (*pos)++; /* consume ',' */
        A64Reg post_reg;
        if (*pos < ntoks && toks[*pos].kind == TOK_IDENT &&
            !(*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT) &&
            a64_parse_reg(toks[*pos].text, &post_reg) &&
            post_reg.cls == A64_REG_X && post_reg.num < 31) {
            op->index = post_reg;
            op->mem_mode = A64_MEM_POST_REG;
            (*pos)++;
        } else {
            if (*pos < ntoks && toks[*pos].kind == TOK_HASH) (*pos)++;
            op->offset = expr_parse(toks, ntoks, pos, diags);
            if (!op->offset) return false;
            op->mem_mode = A64_MEM_POST;
        }
    }

    return true;
}

static bool is_barrier_mnem(const char *mn) {
    return strcmp(mn, "dmb") == 0 || strcmp(mn, "dsb") == 0 || strcmp(mn, "isb") == 0;
}

static bool is_cond_op_mnem(const char *mn) {
    return strcmp(mn, "csel") == 0 || strcmp(mn, "csinc") == 0 ||
           strcmp(mn, "csinv") == 0 || strcmp(mn, "csneg") == 0 ||
           strcmp(mn, "cset") == 0 || strcmp(mn, "csetm") == 0 ||
           strcmp(mn, "cinc") == 0 || strcmp(mn, "cinv") == 0 ||
           strcmp(mn, "cneg") == 0 || strcmp(mn, "ccmp") == 0 ||
           strcmp(mn, "ccmn") == 0 || strcmp(mn, "fcsel") == 0;
}

static A64VecArr parse_vec_arr(const char *s) {
    if (ascii_strcasecmp(s, "8b") == 0)  return A64_ARR_8B;
    if (ascii_strcasecmp(s, "16b") == 0) return A64_ARR_16B;
    if (ascii_strcasecmp(s, "4h") == 0)  return A64_ARR_4H;
    if (ascii_strcasecmp(s, "8h") == 0)  return A64_ARR_8H;
    if (ascii_strcasecmp(s, "2s") == 0)  return A64_ARR_2S;
    if (ascii_strcasecmp(s, "4s") == 0)  return A64_ARR_4S;
    if (ascii_strcasecmp(s, "1d") == 0)  return A64_ARR_1D;
    if (ascii_strcasecmp(s, "2d") == 0)  return A64_ARR_2D;
    return A64_ARR_NONE;
}

static int parse_vec_lane_sz(const char *s) {
    if (ascii_strcasecmp(s, "b") == 0) return 0;
    if (ascii_strcasecmp(s, "h") == 0) return 1;
    if (ascii_strcasecmp(s, "s") == 0) return 2;
    if (ascii_strcasecmp(s, "d") == 0) return 3;
    return -1;
}

static bool parse_a64_vreg_suffix(const Token *toks, size_t ntoks, size_t *pos,
                                  A64Reg *r, DiagList *diags) {
    if (*pos + 1 >= ntoks || toks[*pos].kind != TOK_DOT || toks[*pos + 1].kind != TOK_IDENT) {
        return false;
    }
    const char *suf = toks[*pos + 1].text;
    SrcLoc sloc = toks[*pos + 1].loc;
    A64VecArr arr = parse_vec_arr(suf);
    if (arr != A64_ARR_NONE) {
        r->arr = arr;
        *pos += 2;
        return true;
    }
    int lsz = parse_vec_lane_sz(suf);
    if (lsz >= 0) {
        *pos += 2;
        if (*pos >= ntoks || toks[*pos].kind != TOK_LBRACKET) {
            diag_error(diags, sloc, "expected '[index]' after vector lane specifier '.%s'", suf);
            return false;
        }
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_INT || !i128_fits_i64(toks[*pos].int_val)) {
            diag_error(diags, sloc, "expected integer lane index in vector element operand");
            return false;
        }
        int64_t lidx = i128_to_i64(toks[*pos].int_val);
        int max_lanes = 16 >> lsz;
        if (lidx < 0 || lidx >= max_lanes) {
            diag_error(diags, toks[*pos].loc, "vector lane index %lld out of range [0, %d]",
                       (long long)lidx, max_lanes - 1);
            return false;
        }
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
            diag_error(diags, sloc, "expected ']' after vector lane index");
            return false;
        }
        (*pos)++;
        r->has_lane = true;
        r->lane_sz = lsz;
        r->lane_idx = (int)lidx;
        return true;
    }
    diag_error(diags, sloc, "unknown vector arrangement or lane specifier '.%s'", suf);
    return false;
}

static bool parse_a64_vlist(const Token *toks, size_t ntoks, size_t *pos,
                            A64Operand *op, DiagList *diags) {
    SrcLoc lb = toks[*pos].loc;
    (*pos)++; /* '{' */
    op->kind = A64_OP_VLIST;

    int count = 0;
    uint32_t first_num = 0;
    A64VecArr first_arr = A64_ARR_NONE;

    for (;;) {
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
            diag_error(diags, lb, "expected vector register inside '{ ... }'");
            return false;
        }
        A64Reg r;
        if (!a64_parse_reg(toks[*pos].text, &r) || r.cls != A64_REG_V) {
            diag_error(diags, toks[*pos].loc, "expected vector register v0..v31 inside '{ ... }'");
            return false;
        }
        (*pos)++;
        if (!parse_a64_vreg_suffix(toks, ntoks, pos, &r, diags) || r.arr == A64_ARR_NONE) {
            diag_error(diags, lb, "vector list entries require arrangement (e.g. v0.16b)");
            return false;
        }
        if (count == 0) {
            first_num = r.num;
            first_arr = r.arr;
            count = 1;
            /* Optional range: {v0.16b - v3.16b} */
            if (*pos < ntoks && toks[*pos].kind == TOK_MINUS) {
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(diags, lb, "expected end vector register after '-' in vector list");
                    return false;
                }
                A64Reg r2;
                if (!a64_parse_reg(toks[*pos].text, &r2) || r2.cls != A64_REG_V) {
                    diag_error(diags, toks[*pos].loc, "expected vector register v0..v31");
                    return false;
                }
                (*pos)++;
                if (!parse_a64_vreg_suffix(toks, ntoks, pos, &r2, diags) || r2.arr != first_arr) {
                    diag_error(diags, lb, "mismatched vector arrangement in register list range");
                    return false;
                }
                int diff = (int)((r2.num - first_num) & 31u) + 1;
                if (diff < 1 || diff > 4) {
                    diag_error(diags, lb, "vector register list must contain 1 to 4 consecutive registers");
                    return false;
                }
                count = diff;
                break;
            }
        } else {
            if (r.arr != first_arr) {
                diag_error(diags, lb, "all registers in vector list must have the same arrangement");
                return false;
            }
            if (r.num != ((first_num + (uint32_t)count) & 31u)) {
                diag_error(diags, lb, "vector list registers must be consecutive modulo 32");
                return false;
            }
            count++;
            if (count > 4) {
                diag_error(diags, lb, "vector register list supports at most 4 registers");
                return false;
            }
        }
        if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
            (*pos)++;
            continue;
        }
        break;
    }

    if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACE) {
        diag_error(diags, lb, "expected '}' to close vector register list");
        return false;
    }
    (*pos)++;
    op->vlist_first = first_num;
    op->vlist_count = count;
    op->vlist_arr = first_arr;
    return true;
}

static bool parse_a64_operand(const char *mn, int op_idx,
                              const Token *toks, size_t ntoks, size_t *pos,
                              A64Operand *op, DiagList *diags) {
    memset(op, 0, sizeof(*op));
    op->loc = toks[*pos].loc;

    if (toks[*pos].kind == TOK_LBRACKET) {
        return parse_a64_mem(toks, ntoks, pos, op, diags);
    }

    if (toks[*pos].kind == TOK_LBRACE) {
        return parse_a64_vlist(toks, ntoks, pos, op, diags);
    }

    if (toks[*pos].kind == TOK_HASH) {
        (*pos)++;
        if (*pos < ntoks && toks[*pos].kind == TOK_FLOAT) {
            op->kind = A64_OP_FIMM;
            op->fval = toks[*pos].float_val;
            (*pos)++;
            return true;
        }
        if (*pos + 1 < ntoks && (toks[*pos].kind == TOK_MINUS || toks[*pos].kind == TOK_PLUS) &&
            toks[*pos + 1].kind == TOK_FLOAT) {
            bool neg = (toks[*pos].kind == TOK_MINUS);
            op->kind = A64_OP_FIMM;
            op->fval = neg ? -toks[*pos + 1].float_val : toks[*pos + 1].float_val;
            op->fneg_zero = neg && (toks[*pos + 1].float_val == 0.0);
            *pos += 2;
            return true;
        }
        op->kind = A64_OP_IMM;
        op->imm = expr_parse(toks, ntoks, pos, diags);
        return op->imm != NULL;
    }

    if (toks[*pos].kind == TOK_FLOAT) {
        op->kind = A64_OP_FIMM;
        op->fval = toks[*pos].float_val;
        (*pos)++;
        return true;
    }
    if (*pos + 1 < ntoks && (toks[*pos].kind == TOK_MINUS || toks[*pos].kind == TOK_PLUS) &&
        toks[*pos + 1].kind == TOK_FLOAT) {
        bool neg = (toks[*pos].kind == TOK_MINUS);
        op->kind = A64_OP_FIMM;
        op->fval = neg ? -toks[*pos + 1].float_val : toks[*pos + 1].float_val;
        op->fneg_zero = neg && (toks[*pos + 1].float_val == 0.0);
        *pos += 2;
        return true;
    }

    /* Vector register with arrangement or lane: vN.4s, vN.16b, vN.s[2] */
    if (toks[*pos].kind == TOK_IDENT && *pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT) {
        A64Reg vr;
        if (a64_parse_reg(toks[*pos].text, &vr) && vr.cls == A64_REG_V) {
            (*pos)++;
            if (!parse_a64_vreg_suffix(toks, ntoks, pos, &vr, diags)) return false;
            op->kind = A64_OP_REG;
            op->reg = vr;
            return true;
        }
    }

    if (toks[*pos].kind == TOK_IDENT && !(*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT)) {
        const char *w = toks[*pos].text;

        /* Shift / extend modifier */
        A64ModKind mk = parse_mod_kind(w);
        if (mk != A64_SHIFT_NONE) {
            op->kind = A64_OP_MOD;
            op->mod_kind = mk;
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind != TOK_COMMA &&
                toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
                if (toks[*pos].kind == TOK_HASH) (*pos)++;
                op->mod_amt = expr_parse(toks, ntoks, pos, diags);
                if (!op->mod_amt) return false;
            }
            return true;
        }

        /* Condition code on conditional instructions */
        if (is_cond_op_mnem(mn) && op_idx >= 1) {
            int cc = a64_parse_cond(w);
            if (cc >= 0) {
                op->kind = A64_OP_COND;
                op->cond = cc;
                (*pos)++;
                return true;
            }
        }

        /* Barrier option */
        if (is_barrier_mnem(mn) && op_idx == 0) {
            op->kind = A64_OP_BARRIER;
            op->ident = xstrdup(w);
            (*pos)++;
            return true;
        }

        /* System register on mrs/msr */
        if ((strcmp(mn, "mrs") == 0 && op_idx == 1) || (strcmp(mn, "msr") == 0 && op_idx == 0)) {
            if (strcmp(mn, "msr") == 0 &&
                (ascii_strcasecmp(w, "daifset") == 0 || ascii_strcasecmp(w, "daifclr") == 0 ||
                 ascii_strcasecmp(w, "spsel") == 0)) {
                /* Wait: spsel could be sysreg (msr spsel, x0) OR pstatefield (msr spsel, #1)!
                   Handle via A64_OP_BARRIER if followed by imm or via sysreg if followed by reg. */
                if (ascii_strcasecmp(w, "daifset") == 0 || ascii_strcasecmp(w, "daifclr") == 0) {
                    op->kind = A64_OP_BARRIER;
                    op->ident = xstrdup(w);
                    (*pos)++;
                    return true;
                }
            }
            uint32_t senc = 0;
            if (a64_parse_sysreg(w, &senc)) {
                op->kind = A64_OP_REG;
                op->reg.cls = A64_REG_SYS;
                op->reg.num = senc;
                op->ident = xstrdup(w);
                (*pos)++;
                return true;
            }
        }

        /* General-purpose / SP register */
        A64Reg r;
        if (a64_parse_reg(w, &r)) {
            op->kind = A64_OP_REG;
            op->reg = r;
            (*pos)++;
            return true;
        }
    }

    op->kind = A64_OP_IMM;
    op->imm = expr_parse(toks, ntoks, pos, diags);
    return op->imm != NULL;
}

A64Insn *a64_parse_insn(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    A64Insn *insn = xcalloc(1, sizeof(A64Insn));
    insn->loc = toks[*pos].loc;

    /* Mnemonic, possibly with '.cond' (e.g. b.eq) */
    StrBuf mb;
    strbuf_init(&mb);
    for (const char *p = toks[*pos].text; *p; p++) {
        char ch = (char)ascii_tolower((unsigned char)*p);
        strbuf_append_n(&mb, &ch, 1);
    }
    (*pos)++;
    if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_IDENT) {
        strbuf_append(&mb, ".");
        for (const char *p = toks[*pos + 1].text; *p; p++) {
            char ch = (char)ascii_tolower((unsigned char)*p);
            strbuf_append_n(&mb, &ch, 1);
        }
        *pos += 2;
    }
    insn->mnemonic = mb.data;

    if (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        for (;;) {
            if (insn->op_count >= 5) {
                diag_error(diags, toks[*pos].loc, "too many operands for '%s'", insn->mnemonic);
                a64_insn_free(insn);
                return NULL;
            }
            if (!parse_a64_operand(insn->mnemonic, insn->op_count, toks, ntoks, pos,
                                   &insn->ops[insn->op_count], diags)) {
                a64_insn_free(insn);
                return NULL;
            }
            insn->op_count++;
            if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                (*pos)++;
                continue;
            }
            break;
        }
    }
    return insn;
}

/* ---- Encoder helpers ---- */

static bool is_reg_64(A64Reg r) { return r.cls == A64_REG_X || r.cls == A64_REG_SP; }
static bool is_reg_zr_gp(A64Reg r) { return r.cls == A64_REG_X || r.cls == A64_REG_W; }
static bool is_reg_sp_gp(A64Reg r) { return r.cls == A64_REG_SP || r.cls == A64_REG_WSP; }

static bool eval_op_imm(AsmContext *ctx, const Stmt *stmt, const Expr *e,
                        bool allow_unresolved, EvalResult *out) {
    uint64_t dollar = ctx->org + stmt->offset;
    return asm_eval_expr(ctx, e, stmt->module_idx, stmt->scope_label_idx,
                         dollar, allow_unresolved, NULL, out);
}

static int parse_barrier_opt(const char *s) {
    static const struct { const char *n; int v; } tbl[] = {
        { "oshld", 1 }, { "oshst", 2 }, { "osh", 3 },
        { "nshld", 5 }, { "nshst", 6 }, { "nsh", 7 },
        { "ishld", 9 }, { "ishst", 10 }, { "ish", 11 },
        { "ld", 13 },   { "st", 14 },    { "sy", 15 },
    };
    for (size_t i = 0; i < sizeof(tbl) / sizeof(tbl[0]); i++) {
        if (ascii_strcasecmp(s, tbl[i].n) == 0) return tbl[i].v;
    }
    return -1;
}

static int mod_to_ext_code(A64ModKind m) {
    switch (m) {
    case A64_EXT_UXTB: return 0;
    case A64_EXT_UXTH: return 1;
    case A64_EXT_UXTW: return 2;
    case A64_EXT_UXTX: return 3;
    case A64_EXT_SXTB: return 4;
    case A64_EXT_SXTH: return 5;
    case A64_EXT_SXTW: return 6;
    case A64_EXT_SXTX: return 7;
    default: return -1;
    }
}

static int mod_to_shift_code(A64ModKind m) {
    switch (m) {
    case A64_SHIFT_LSL: return 0;
    case A64_SHIFT_LSR: return 1;
    case A64_SHIFT_ASR: return 2;
    case A64_SHIFT_ROR: return 3;
    default: return -1;
    }
}

static bool encode_pc_rel_branch(AsmContext *ctx, const Stmt *stmt, const A64Operand *op,
                                 int imm_bits, int align_shift, uint32_t reloc_type,
                                 bool emit_reloc, int64_t *out_scaled) {
    EvalResult tgt;
    if (!eval_op_imm(ctx, stmt, op->imm, false, &tgt)) return false;
    if (tgt.reloc_op != RELOC_OP_NONE) {
        diag_error(&ctx->diags, op->loc, "relocation operator is not valid on a PC-relative branch/literal operand");
        return false;
    }
    if (asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, tgt.reloc_sym_idx, true)) {
        if (!i128_fits_i64(tgt.reloc_addend)) {
            diag_error(&ctx->diags, op->loc, "relocation addend out of signed 64-bit range");
            return false;
        }
        if (emit_reloc) {
            asm_emit_obj_reloc(ctx, stmt->offset, reloc_type, tgt.reloc_sym_idx,
                               i128_to_i64(tgt.reloc_addend));
        }
        *out_scaled = 0;
        return true;
    }
    uint64_t pc = ctx->org + stmt->offset;
    I128 delta = i128_sub(tgt.val, i128_from_u64(pc));
    uint64_t align_mask = (UINT64_C(1) << align_shift) - 1;
    if ((i128_to_u64(delta) & align_mask) != 0) {
        char buf[64]; i128_format(delta, buf, sizeof(buf));
        diag_error(&ctx->diags, op->loc,
                   "branch target offset %s is not %u-byte aligned", buf, 1u << align_shift);
        return false;
    }
    I128 scaled = i128_shr(delta, (uint32_t)align_shift);
    if (!i128_fits_signed(scaled, imm_bits)) {
        char buf[64]; i128_format(delta, buf, sizeof(buf));
        int64_t minb = -(INT64_C(1) << (imm_bits - 1 + align_shift));
        int64_t maxb = ((INT64_C(1) << (imm_bits - 1)) - 1) << align_shift;
        diag_error(&ctx->diags, op->loc,
                   "branch target offset %s out of range [%lld, %lld]",
                   buf, (long long)minb, (long long)maxb);
        return false;
    }
    *out_scaled = i128_to_i64(scaled);
    return true;
}

static bool encode_mov_imm(AsmContext *ctx, SrcLoc loc, uint32_t sf, uint32_t rd,
                           uint64_t val, uint32_t *out_word) {
    int bits = sf ? 64 : 32;
    uint64_t mask = sf ? ~0ULL : 0xffffffffULL;
    val &= mask;
    uint64_t inv = (~val) & mask;

    /* 1. Try MOVZ */
    int max_hw = sf ? 4 : 2;
    for (int hw = 0; hw < max_hw; hw++) {
        uint64_t keep = 0xFFFFULL << (hw * 16);
        if ((val & ~keep) == 0) {
            uint32_t imm16 = (uint32_t)((val >> (hw * 16)) & 0xFFFFu);
            *out_word = (sf << 31) | (2u << 29) | (0x25u << 23) | ((uint32_t)hw << 21) | (imm16 << 5) | rd;
            return true;
        }
    }
    /* 2. Try MOVN */
    for (int hw = 0; hw < max_hw; hw++) {
        uint64_t keep = 0xFFFFULL << (hw * 16);
        if ((inv & ~keep) == 0) {
            uint32_t imm16 = (uint32_t)((inv >> (hw * 16)) & 0xFFFFu);
            *out_word = (sf << 31) | (0u << 29) | (0x25u << 23) | ((uint32_t)hw << 21) | (imm16 << 5) | rd;
            return true;
        }
    }
    /* 3. Try logical ORR Rd, ZR, #bitmask */
    uint32_t n = 0, immr = 0, imms = 0;
    if (a64_encode_bitmask_imm(val, bits, &n, &immr, &imms)) {
        *out_word = (sf << 31) | (1u << 29) | (0x24u << 23) | (n << 22) |
                    (immr << 16) | (imms << 10) | (31u << 5) | rd;
        return true;
    }

    diag_error(&ctx->diags, loc,
               "immediate 0x%llx cannot be encoded in a single 'mov' instruction (use movz/movk)",
               (unsigned long long)val);
    return false;
}

static bool encode_add_sub(AsmContext *ctx, const Stmt *stmt, const A64Insn *insn,
                           bool is_sub, bool set_flags, bool is_cmp_alias,
                           bool emit_reloc, uint32_t *out_word) {
    /* Either:
       - cmp/cmn: Rn, op2 {, mod} -> Rd = XZR/WZR
       - add/adds/sub/subs: Rd, Rn, op2 {, mod} */
    int base_i = is_cmp_alias ? 0 : 1;
    int nops = insn->op_count;
    if (nops < base_i + 2 || nops > base_i + 3) return false;
    if (insn->ops[0].kind != A64_OP_REG) return false;
    if (!is_cmp_alias && insn->ops[1].kind != A64_OP_REG) return false;

    A64Reg rn = insn->ops[base_i].reg;
    A64Reg rd = is_cmp_alias ? (A64Reg){ .cls = is_reg_64(rn) ? A64_REG_X : A64_REG_W, .num = 31 }
                             : insn->ops[0].reg;
    if (is_reg_64(rd) != is_reg_64(rn)) {
        diag_error(&ctx->diags, insn->loc, "register width mismatch in '%s'", insn->mnemonic);
        return false;
    }
    uint32_t sf = is_reg_64(rd) ? 1u : 0u;
    uint32_t op = is_sub ? 1u : 0u;
    uint32_t S  = set_flags ? 1u : 0u;

    const A64Operand *src2 = &insn->ops[base_i + 1];
    const A64Operand *mod  = (nops == base_i + 3) ? &insn->ops[base_i + 2] : NULL;

    /* Immediate form */
    if (src2->kind == A64_OP_IMM) {
        if (set_flags && is_reg_sp_gp(rd)) {
            diag_error(&ctx->diags, insn->loc, "SP cannot be the destination of '%s'", insn->mnemonic);
            return false;
        }
        if (!set_flags && !is_cmp_alias && rd.num == 31 && rd.cls != A64_REG_SP && rd.cls != A64_REG_WSP) {
            diag_error(&ctx->diags, insn->loc, "ZR cannot be the destination of '%s' immediate", insn->mnemonic);
            return false;
        }
        if (rn.num == 31 && rn.cls != A64_REG_SP && rn.cls != A64_REG_WSP) {
            diag_error(&ctx->diags, insn->loc, "ZR cannot be the source of '%s' immediate", insn->mnemonic);
            return false;
        }
        EvalResult imm;
        if (!eval_op_imm(ctx, stmt, src2->imm, false, &imm)) return false;
        if (imm.reloc_op != RELOC_OP_NONE) {
            if (ctx->output_format != FMT_ELF64_OBJ) {
                diag_error(&ctx->diags, src2->loc,
                           "relocation operators require '--format elf64-obj'");
                return false;
            }
            if (is_sub || set_flags || is_cmp_alias || sf != 1 || mod != NULL) {
                diag_error(&ctx->diags, src2->loc,
                           "relocation operator is only supported on 64-bit 'add Xd, Xn, <op>(sym)'");
                return false;
            }
            if (imm.reloc_sym_idx < 0 || !i128_fits_i64(imm.reloc_addend)) {
                diag_error(&ctx->diags, src2->loc, "relocation operator requires a symbol with 64-bit signed addend");
                return false;
            }
            uint32_t rtype = 0;
            uint32_t sh = 0;
            if (imm.reloc_op == RELOC_OP_LO12) {
                rtype = R_AARCH64_ADD_ABS_LO12_NC;
                sh = 0;
            } else if (imm.reloc_op == RELOC_OP_TPREL_HI12) {
                rtype = R_AARCH64_TLSLE_ADD_TPREL_HI12;
                sh = 1;
            } else if (imm.reloc_op == RELOC_OP_TPREL_LO12) {
                rtype = R_AARCH64_TLSLE_ADD_TPREL_LO12_NC;
                sh = 0;
            } else {
                diag_error(&ctx->diags, src2->loc,
                           "relocation operator is not valid for 'add' (expected lo12(), tprel_hi12(), or tprel_lo12())");
                return false;
            }
            if (emit_reloc) {
                asm_emit_obj_reloc(ctx, stmt->offset, rtype, imm.reloc_sym_idx,
                                   i128_to_i64(imm.reloc_addend));
            }
            *out_word = (1u << 31) | (0x22u << 23) | (sh << 22) | (rn.num << 5) | rd.num;
            return true;
        }
        if (imm.reloc_sym_idx >= 0) {
            diag_error(&ctx->diags, src2->loc,
                       "relocatable symbol in '%s' immediate requires an explicit relocation operator (e.g. lo12(sym))",
                       insn->mnemonic);
            return false;
        }
        uint32_t sh = 0;
        if (mod) {
            if (mod->kind != A64_OP_MOD || mod->mod_kind != A64_SHIFT_LSL || !mod->mod_amt) {
                diag_error(&ctx->diags, mod->loc, "only 'lsl #0' or 'lsl #12' allowed on '%s' immediate", insn->mnemonic);
                return false;
            }
            EvalResult ma;
            if (!eval_op_imm(ctx, stmt, mod->mod_amt, false, &ma)) return false;
            if (i128_eq(ma.val, i128_from_i64(0))) sh = 0;
            else if (i128_eq(ma.val, i128_from_i64(12))) sh = 1;
            else {
                diag_error(&ctx->diags, mod->loc, "shift amount must be 0 or 12 for '%s' immediate", insn->mnemonic);
                return false;
            }
            if (!i128_fits_unsigned(imm.val, 12)) {
                char buf[64]; i128_format(imm.val, buf, sizeof(buf));
                diag_error(&ctx->diags, src2->loc, "immediate %s out of 12-bit unsigned range [0, 4095]", buf);
                return false;
            }
            uint32_t imm12 = (uint32_t)i128_to_u64(imm.val);
            *out_word = (sf << 31) | (op << 30) | (S << 29) | (0x22u << 23) | (sh << 22) |
                        (imm12 << 10) | (rn.num << 5) | rd.num;
            return true;
        }
        /* No explicit shift: auto-select lsl #12 if divisible by 4096.
           For cmp/cmn aliases, negative immediate -k flips cmp <-> cmn. */
        I128 val = imm.val;
        uint32_t eff_op = op;
        if (is_cmp_alias && i128_is_neg(val)) {
            val = i128_neg(val);
            eff_op = 1u - op;
        }
        if (i128_fits_unsigned(val, 12)) {
            uint32_t imm12 = (uint32_t)i128_to_u64(val);
            *out_word = (sf << 31) | (eff_op << 30) | (S << 29) | (0x22u << 23) | (imm12 << 10) | (rn.num << 5) | rd.num;
            return true;
        }
        if (i128_fits_unsigned(val, 24) && (i128_to_u64(val) & 0xFFFu) == 0) {
            uint32_t imm12 = (uint32_t)(i128_to_u64(val) >> 12);
            *out_word = (sf << 31) | (eff_op << 30) | (S << 29) | (0x22u << 23) | (1u << 22) |
                        (imm12 << 10) | (rn.num << 5) | rd.num;
            return true;
        }
        char buf[64]; i128_format(imm.val, buf, sizeof(buf));
        diag_error(&ctx->diags, src2->loc,
                   "immediate %s out of range for '%s' (expected 0..4095 or (0..4095)<<12)", buf, insn->mnemonic);
        return false;
    }

    /* Register form (shifted or extended) */
    if (src2->kind == A64_OP_REG && is_reg_zr_gp(src2->reg)) {
        A64Reg rm = src2->reg;
        bool use_ext = is_reg_sp_gp(rd) || is_reg_sp_gp(rn) ||
                       (mod && mod->kind == A64_OP_MOD && mod_to_ext_code(mod->mod_kind) >= 0);
        if (use_ext) {
            int opt = sf ? 3 : 2; /* uxtx or uxtw default */
            uint32_t imm3 = 0;
            if (mod) {
                if (mod->kind != A64_OP_MOD) return false;
                if (mod->mod_kind == A64_SHIFT_LSL) {
                    opt = sf ? 3 : 2;
                } else {
                    opt = mod_to_ext_code(mod->mod_kind);
                    if (opt < 0) {
                        diag_error(&ctx->diags, mod->loc, "invalid extend modifier in '%s'", insn->mnemonic);
                        return false;
                    }
                }
                if (mod->mod_amt) {
                    EvalResult ma;
                    if (!eval_op_imm(ctx, stmt, mod->mod_amt, false, &ma)) return false;
                    if (!i128_fits_unsigned(ma.val, 3) || i128_to_u64(ma.val) > 4) {
                        diag_error(&ctx->diags, mod->loc, "extend shift amount out of range [0, 4]");
                        return false;
                    }
                    imm3 = (uint32_t)i128_to_u64(ma.val);
                }
            }
            /* Validate Rm width for extend option */
            bool expect_x = (opt == 3 || opt == 7) && sf;
            if (expect_x && !is_reg_64(rm)) {
                diag_error(&ctx->diags, src2->loc, "uxtx/sxtx requires 64-bit register");
                return false;
            }
            if (!expect_x && is_reg_64(rm)) {
                diag_error(&ctx->diags, src2->loc, "this extend option requires 32-bit W register");
                return false;
            }
            *out_word = (sf << 31) | (op << 30) | (S << 29) | (0x0Bu << 24) | (1u << 21) |
                        (rm.num << 16) | ((uint32_t)opt << 13) | (imm3 << 10) | (rn.num << 5) | rd.num;
            return true;
        }
        /* Shifted register */
        if (is_reg_64(rm) != (sf != 0)) {
            diag_error(&ctx->diags, src2->loc, "register width mismatch in '%s'", insn->mnemonic);
            return false;
        }
        int sh = 0;
        uint32_t amt = 0;
        if (mod) {
            if (mod->kind != A64_OP_MOD || !mod->mod_amt) return false;
            sh = mod_to_shift_code(mod->mod_kind);
            if (sh < 0 || sh == 3) {
                diag_error(&ctx->diags, mod->loc, "'%s' only supports lsl, lsr, or asr shift", insn->mnemonic);
                return false;
            }
            EvalResult ma;
            if (!eval_op_imm(ctx, stmt, mod->mod_amt, false, &ma)) return false;
            uint64_t max_sh = sf ? 63 : 31;
            if (i128_is_neg(ma.val) || !i128_fits_u64(ma.val) || i128_to_u64(ma.val) > max_sh) {
                diag_error(&ctx->diags, mod->loc, "shift amount out of range [0, %llu]", (unsigned long long)max_sh);
                return false;
            }
            amt = (uint32_t)i128_to_u64(ma.val);
        }
        *out_word = (sf << 31) | (op << 30) | (S << 29) | (0x0Bu << 24) | ((uint32_t)sh << 22) |
                    (rm.num << 16) | (amt << 10) | (rn.num << 5) | rd.num;
        return true;
    }

    return false;
}

/* ---- FP & NEON (AdvSIMD) Encoder ---- */

static bool is_reg_fp_scalar(A64Reg r) {
    return r.cls == A64_REG_B || r.cls == A64_REG_H ||
           r.cls == A64_REG_S || r.cls == A64_REG_D || r.cls == A64_REG_Q;
}

static bool is_reg_sd(A64Reg r) {
    return r.cls == A64_REG_S || r.cls == A64_REG_D;
}

static bool a64_encode_fp_imm8(double val, bool neg_zero, uint32_t *out_imm8) {
    uint64_t u = 0;
    memcpy(&u, &val, sizeof(u));
    if (neg_zero) u |= UINT64_C(0x8000000000000000);
    if ((u & UINT64_C(0x0000FFFFFFFFFFFF)) != 0) return false;
    uint32_t sign = (uint32_t)(u >> 63);
    uint32_t exp  = (uint32_t)((u >> 52) & 0x7FFu);
    uint32_t frac = (uint32_t)((u >> 48) & 0xFu);
    if (exp < 1020u || exp > 1027u) return false;
    uint32_t b = (exp < 1024u) ? 1u : 0u;
    uint32_t cd = exp & 3u;
    *out_imm8 = (sign << 7) | (b << 6) | (cd << 4) | frac;
    return true;
}

static bool vec_arr_info(A64VecArr arr, uint32_t *out_q, uint32_t *out_sz) {
    switch (arr) {
    case A64_ARR_8B:  *out_q = 0; *out_sz = 0; return true;
    case A64_ARR_16B: *out_q = 1; *out_sz = 0; return true;
    case A64_ARR_4H:  *out_q = 0; *out_sz = 1; return true;
    case A64_ARR_8H:  *out_q = 1; *out_sz = 1; return true;
    case A64_ARR_2S:  *out_q = 0; *out_sz = 2; return true;
    case A64_ARR_4S:  *out_q = 1; *out_sz = 2; return true;
    case A64_ARR_1D:  *out_q = 0; *out_sz = 3; return true;
    case A64_ARR_2D:  *out_q = 1; *out_sz = 3; return true;
    default: return false;
    }
}

static bool a64_try_encode_fp_simd(AsmContext *ctx, const Stmt *stmt, const A64Insn *insn,
                                   bool emit_reloc, uint32_t *out_word, bool *handled) {
    *handled = false;
    const char *mn = insn->mnemonic;
    int nops = insn->op_count;
    const A64Operand *o0 = nops > 0 ? &insn->ops[0] : NULL;
    const A64Operand *o1 = nops > 1 ? &insn->ops[1] : NULL;
    const A64Operand *o2 = nops > 2 ? &insn->ops[2] : NULL;
    const A64Operand *o3 = nops > 3 ? &insn->ops[3] : NULL;

    /* Detect if any operand is FP/SIMD or vector list */
    bool has_fp_simd_op = false;
    for (int i = 0; i < nops; i++) {
        if (insn->ops[i].kind == A64_OP_VLIST || insn->ops[i].kind == A64_OP_FIMM) {
            has_fp_simd_op = true;
            break;
        }
        if (insn->ops[i].kind == A64_OP_REG &&
            (is_reg_fp_scalar(insn->ops[i].reg) || insn->ops[i].reg.cls == A64_REG_V)) {
            has_fp_simd_op = true;
            break;
        }
    }
    if (!has_fp_simd_op) return true;
    *handled = true;

    /* ==== A. FP/SIMD Loads & Stores ==== */
    /* A1. Literal load: ldr s/d/q, label */
    if (strcmp(mn, "ldr") == 0 && nops == 2 && o0->kind == A64_OP_REG &&
        (o0->reg.cls == A64_REG_S || o0->reg.cls == A64_REG_D || o0->reg.cls == A64_REG_Q) &&
        o1->kind == A64_OP_IMM) {
        int64_t scaled = 0;
        if (!encode_pc_rel_branch(ctx, stmt, o1, 19, 2, R_AARCH64_LD_PREL_LO19,
                                  emit_reloc, &scaled)) return false;
        uint32_t opc = (o0->reg.cls == A64_REG_S) ? 0u : (o0->reg.cls == A64_REG_D) ? 1u : 2u;
        *out_word = (opc << 30) | (0x1Cu << 24) | (((uint32_t)scaled & 0x7FFFFu) << 5) | o0->reg.num;
        return true;
    }

    /* A2. Single-register FP/SIMD load/store: ldr/str/ldur/stur b/h/s/d/q, [...] */
    if ((strcmp(mn, "ldr") == 0 || strcmp(mn, "str") == 0 ||
         strcmp(mn, "ldur") == 0 || strcmp(mn, "stur") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && is_reg_fp_scalar(o0->reg) && o1->kind == A64_OP_MEM) {
        bool is_load = (mn[0] == 'l');
        bool unscaled_only = (mn[2] == 'u');
        uint32_t sz = 0, opc = is_load ? 1u : 0u, shift = 0;
        switch (o0->reg.cls) {
        case A64_REG_B: sz = 0; shift = 0; break;
        case A64_REG_H: sz = 1; shift = 1; break;
        case A64_REG_S: sz = 2; shift = 2; break;
        case A64_REG_D: sz = 3; shift = 3; break;
        case A64_REG_Q: sz = 0; opc = is_load ? 3u : 2u; shift = 4; break;
        default: return false;
        }
        uint32_t rn = o1->base.num;
        uint32_t rt = o0->reg.num;
        if (o1->mem_mode == A64_MEM_REG) {
            if (unscaled_only) goto fp_unsupported;
            uint32_t opt = is_reg_64(o1->index) ? 3u : 2u;
            uint32_t S = 0;
            if (o1->mem_mod != A64_SHIFT_NONE) {
                if (o1->mem_mod == A64_SHIFT_LSL) {
                    if (!is_reg_64(o1->index)) {
                        diag_error(&ctx->diags, o1->loc, "'lsl' in memory operand requires X index register");
                        return false;
                    }
                    opt = 3;
                } else {
                    int ec = mod_to_ext_code(o1->mem_mod);
                    if (ec != 2 && ec != 3 && ec != 6 && ec != 7) {
                        diag_error(&ctx->diags, o1->loc, "invalid extend in memory operand");
                        return false;
                    }
                    opt = (uint32_t)ec;
                }
                if (o1->mem_mod_amt) {
                    EvalResult ma;
                    if (!eval_op_imm(ctx, stmt, o1->mem_mod_amt, false, &ma)) return false;
                    if (i128_eq(ma.val, i128_from_i64(0))) S = 0;
                    else if (i128_eq(ma.val, i128_from_i64((int64_t)shift))) S = 1;
                    else {
                        diag_error(&ctx->diags, o1->loc, "memory index shift must be 0 or %u", shift);
                        return false;
                    }
                }
            }
            *out_word = (sz << 30) | (0x3Cu << 24) | (opc << 22) | (1u << 21) |
                        (o1->index.num << 16) | (opt << 13) | (S << 12) | (2u << 10) | (rn << 5) | rt;
            return true;
        }
        int64_t off = 0;
        if (o1->offset) {
            EvalResult ev;
            if (!eval_op_imm(ctx, stmt, o1->offset, false, &ev)) return false;
            if (ev.reloc_op != RELOC_OP_NONE) {
                if (ctx->output_format != FMT_ELF64_OBJ || o1->mem_mode != A64_MEM_OFFSET ||
                    unscaled_only || ev.reloc_op != RELOC_OP_LO12 || ev.reloc_sym_idx < 0 ||
                    !i128_fits_i64(ev.reloc_addend)) {
                    diag_error(&ctx->diags, o1->loc, "invalid relocation operator for FP/SIMD '%s'", mn);
                    return false;
                }
                static const uint32_t rtypes[5] = {
                    R_AARCH64_LDST8_ABS_LO12_NC, R_AARCH64_LDST16_ABS_LO12_NC,
                    R_AARCH64_LDST32_ABS_LO12_NC, R_AARCH64_LDST64_ABS_LO12_NC,
                    R_AARCH64_LDST128_ABS_LO12_NC
                };
                if (emit_reloc) {
                    asm_emit_obj_reloc(ctx, stmt->offset, rtypes[shift], ev.reloc_sym_idx,
                                       i128_to_i64(ev.reloc_addend));
                }
                *out_word = (sz << 30) | (0x3Du << 24) | (opc << 22) | (rn << 5) | rt;
                return true;
            }
            if (ev.reloc_sym_idx >= 0) {
                diag_error(&ctx->diags, o1->loc, "symbolic offset in FP/SIMD '%s' requires explicit lo12()", mn);
                return false;
            }
            if (!i128_fits_i64(ev.val)) {
                diag_error(&ctx->diags, o1->loc, "memory offset out of range");
                return false;
            }
            off = i128_to_i64(ev.val);
        }
        if (o1->mem_mode == A64_MEM_PRE || o1->mem_mode == A64_MEM_POST) {
            if (unscaled_only) goto fp_unsupported;
            if (off < -256 || off > 255) {
                diag_error(&ctx->diags, o1->loc, "pre/post-index offset %lld out of range [-256, 255]", (long long)off);
                return false;
            }
            uint32_t mode = (o1->mem_mode == A64_MEM_PRE) ? 3u : 1u;
            *out_word = (sz << 30) | (0x3Cu << 24) | (opc << 22) |
                        (((uint32_t)off & 0x1FFu) << 12) | (mode << 10) | (rn << 5) | rt;
            return true;
        }
        uint32_t scale = 1u << shift;
        if (!unscaled_only && off >= 0 && ((uint64_t)off % scale) == 0 && ((uint64_t)off / scale) <= 4095) {
            uint32_t imm12 = (uint32_t)((uint64_t)off / scale);
            *out_word = (sz << 30) | (0x3Du << 24) | (opc << 22) | (imm12 << 10) | (rn << 5) | rt;
            return true;
        }
        if (off >= -256 && off <= 255) {
            *out_word = (sz << 30) | (0x3Cu << 24) | (opc << 22) |
                        (((uint32_t)off & 0x1FFu) << 12) | (rn << 5) | rt;
            return true;
        }
        diag_error(&ctx->diags, o1->loc, "memory offset %lld not encodable for FP/SIMD '%s'", (long long)off, mn);
        return false;
    }

    /* A3. Pair FP/SIMD load/store: ldp/stp/ldnp/stnp s/d/q */
    if ((strcmp(mn, "ldp") == 0 || strcmp(mn, "stp") == 0 ||
         strcmp(mn, "ldnp") == 0 || strcmp(mn, "stnp") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o0->reg.cls == o1->reg.cls &&
        (o0->reg.cls == A64_REG_S || o0->reg.cls == A64_REG_D || o0->reg.cls == A64_REG_Q) &&
        o2->kind == A64_OP_MEM && o2->mem_mode != A64_MEM_REG && o2->mem_mode != A64_MEM_POST_REG) {
        bool is_load = (mn[0] == 'l');
        bool is_nt = (strcmp(mn, "ldnp") == 0 || strcmp(mn, "stnp") == 0);
        if (is_nt && o2->mem_mode != A64_MEM_OFFSET) {
            diag_error(&ctx->diags, o2->loc, "'%s' does not support pre/post-indexing", mn);
            return false;
        }
        uint32_t opc = (o0->reg.cls == A64_REG_S) ? 0u : (o0->reg.cls == A64_REG_D) ? 1u : 2u;
        int64_t scale = (opc == 0) ? 4 : (opc == 1) ? 8 : 16;
        int64_t off = 0;
        if (o2->offset) {
            EvalResult ev;
            if (!eval_op_imm(ctx, stmt, o2->offset, false, &ev)) return false;
            if (!i128_fits_i64(ev.val)) {
                diag_error(&ctx->diags, o2->loc, "pair offset out of range");
                return false;
            }
            off = i128_to_i64(ev.val);
        }
        if ((off % scale) != 0 || (off / scale) < -64 || (off / scale) > 63) {
            diag_error(&ctx->diags, o2->loc, "'%s' offset %lld must be a multiple of %lld in [%lld, %lld]",
                       mn, (long long)off, (long long)scale, (long long)(-64 * scale), (long long)(63 * scale));
            return false;
        }
        uint32_t imm7 = (uint32_t)(off / scale) & 0x7Fu;
        uint32_t mode = is_nt ? 0u : (o2->mem_mode == A64_MEM_POST) ? 1u :
                        (o2->mem_mode == A64_MEM_PRE) ? 3u : 2u;
        *out_word = (opc << 30) | (0x2Cu << 24) | (mode << 23) | ((is_load ? 1u : 0u) << 22) |
                    (imm7 << 15) | (o1->reg.num << 10) | (o2->base.num << 5) | o0->reg.num;
        return true;
    }

    /* A4. Structure load/store: ld1 / st1 {v0.arr, ...}, [Xn] {, #imm | Xm} */
    if ((strcmp(mn, "ld1") == 0 || strcmp(mn, "st1") == 0) &&
        nops == 2 && o0->kind == A64_OP_VLIST && o1->kind == A64_OP_MEM) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->vlist_arr, &Q, &sz)) goto fp_unsupported;
        bool is_load = (mn[0] == 'l');
        static const uint32_t op_tbl[5] = { 0, 0x7u, 0xAu, 0x6u, 0x2u };
        uint32_t op4 = op_tbl[o0->vlist_count];
        uint32_t rn = o1->base.num;
        uint32_t rt = o0->vlist_first;
        if (o1->mem_mode == A64_MEM_OFFSET && o1->offset == NULL) {
            *out_word = (Q << 30) | (0x0Cu << 24) | ((is_load ? 1u : 0u) << 22) |
                        (op4 << 12) | (sz << 10) | (rn << 5) | rt;
            return true;
        }
        if (o1->mem_mode == A64_MEM_POST && o1->offset != NULL) {
            EvalResult ev;
            if (!eval_op_imm(ctx, stmt, o1->offset, false, &ev)) return false;
            int64_t expected = (int64_t)o0->vlist_count * (Q ? 16 : 8);
            if (!i128_eq(ev.val, i128_from_i64(expected))) {
                diag_error(&ctx->diags, o1->loc, "'%s' post-index immediate must be %lld", mn, (long long)expected);
                return false;
            }
            *out_word = (Q << 30) | (0x0Cu << 24) | (1u << 23) | ((is_load ? 1u : 0u) << 22) |
                        (31u << 16) | (op4 << 12) | (sz << 10) | (rn << 5) | rt;
            return true;
        }
        if (o1->mem_mode == A64_MEM_POST_REG) {
            *out_word = (Q << 30) | (0x0Cu << 24) | (1u << 23) | ((is_load ? 1u : 0u) << 22) |
                        (o1->index.num << 16) | (op4 << 12) | (sz << 10) | (rn << 5) | rt;
            return true;
        }
        goto fp_unsupported;
    }

    /* ==== B. Scalar Floating-Point (S / D) ==== */
    /* B1. 2-source FP arithmetic: fadd, fsub, fmul, fdiv, fmax, fmin, fmaxnm, fminnm */
    if (nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        is_reg_sd(o0->reg) && o0->reg.cls == o1->reg.cls && o0->reg.cls == o2->reg.cls) {
        int op4 = -1;
        if (strcmp(mn, "fmul") == 0) op4 = 0;
        else if (strcmp(mn, "fdiv") == 0) op4 = 1;
        else if (strcmp(mn, "fadd") == 0) op4 = 2;
        else if (strcmp(mn, "fsub") == 0) op4 = 3;
        else if (strcmp(mn, "fmax") == 0) op4 = 4;
        else if (strcmp(mn, "fmin") == 0) op4 = 5;
        else if (strcmp(mn, "fmaxnm") == 0) op4 = 6;
        else if (strcmp(mn, "fminnm") == 0) op4 = 7;
        if (op4 >= 0) {
            uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
            *out_word = 0x1E200800u | (ftype << 22) | (o2->reg.num << 16) |
                        ((uint32_t)op4 << 12) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }

    /* B2. 3-source FP fused multiply-add: fmadd, fmsub, fnmadd, fnmsub */
    if ((strcmp(mn, "fmadd") == 0 || strcmp(mn, "fmsub") == 0 ||
         strcmp(mn, "fnmadd") == 0 || strcmp(mn, "fnmsub") == 0) &&
        nops == 4 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o2->kind == A64_OP_REG && o3->kind == A64_OP_REG &&
        is_reg_sd(o0->reg) && o0->reg.cls == o1->reg.cls &&
        o0->reg.cls == o2->reg.cls && o0->reg.cls == o3->reg.cls) {
        uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
        uint32_t o1b = (mn[1] == 'n') ? 1u : 0u;
        uint32_t o0b = (strstr(mn, "sub") != NULL) ? 1u : 0u;
        *out_word = 0x1F000000u | (ftype << 22) | (o1b << 21) | (o2->reg.num << 16) |
                    (o0b << 15) | (o3->reg.num << 10) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* B3. 1-source scalar FP: fmov, fabs, fneg, fsqrt, frint{n,p,m,z} */
    if (nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_sd(o0->reg) && o0->reg.cls == o1->reg.cls) {
        int opc = -1;
        if (strcmp(mn, "fmov") == 0) opc = 0;
        else if (strcmp(mn, "fabs") == 0) opc = 1;
        else if (strcmp(mn, "fneg") == 0) opc = 2;
        else if (strcmp(mn, "fsqrt") == 0) opc = 3;
        else if (strcmp(mn, "frintn") == 0) opc = 8;
        else if (strcmp(mn, "frintp") == 0) opc = 9;
        else if (strcmp(mn, "frintm") == 0) opc = 10;
        else if (strcmp(mn, "frintz") == 0) opc = 11;
        if (opc >= 0) {
            uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
            *out_word = 0x1E204000u | (ftype << 22) | ((uint32_t)opc << 15) |
                        (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }

    /* B4. fcvt d, s and fcvt s, d */
    if (strcmp(mn, "fcvt") == 0 && nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG) {
        if (o0->reg.cls == A64_REG_D && o1->reg.cls == A64_REG_S) {
            *out_word = 0x1E22C000u | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
        if (o0->reg.cls == A64_REG_S && o1->reg.cls == A64_REG_D) {
            *out_word = 0x1E624000u | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }

    /* B5. fcmp / fcmpe */
    if ((strcmp(mn, "fcmp") == 0 || strcmp(mn, "fcmpe") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && is_reg_sd(o0->reg)) {
        uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
        uint32_t is_e = (mn[4] == 'e') ? 0x10u : 0u;
        if (o1->kind == A64_OP_REG && o1->reg.cls == o0->reg.cls) {
            *out_word = 0x1E202000u | (ftype << 22) | (o1->reg.num << 16) | (o0->reg.num << 5) | is_e;
            return true;
        }
        if (o1->kind == A64_OP_FIMM && o1->fval == 0.0 && !o1->fneg_zero) {
            *out_word = 0x1E202008u | (ftype << 22) | (o0->reg.num << 5) | is_e;
            return true;
        }
        if (o1->kind == A64_OP_IMM) {
            EvalResult z;
            if (!eval_op_imm(ctx, stmt, o1->imm, false, &z)) return false;
            if (i128_is_zero(z.val)) {
                *out_word = 0x1E202008u | (ftype << 22) | (o0->reg.num << 5) | is_e;
                return true;
            }
        }
    }

    /* B6. fcsel */
    if (strcmp(mn, "fcsel") == 0 && nops == 4 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        o3->kind == A64_OP_COND && is_reg_sd(o0->reg) &&
        o0->reg.cls == o1->reg.cls && o0->reg.cls == o2->reg.cls) {
        uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
        *out_word = 0x1E200C00u | (ftype << 22) | (o2->reg.num << 16) |
                    ((uint32_t)o3->cond << 12) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* B7. fmov GP<->FP and fmov imm8 */
    if (strcmp(mn, "fmov") == 0 && nops == 2 && o0->kind == A64_OP_REG) {
        if (o1->kind == A64_OP_REG) {
            if (o0->reg.cls == A64_REG_S && o1->reg.cls == A64_REG_W) {
                *out_word = 0x1E270000u | (o1->reg.num << 5) | o0->reg.num;
                return true;
            }
            if (o0->reg.cls == A64_REG_W && o1->reg.cls == A64_REG_S) {
                *out_word = 0x1E260000u | (o1->reg.num << 5) | o0->reg.num;
                return true;
            }
            if (o0->reg.cls == A64_REG_D && o1->reg.cls == A64_REG_X) {
                *out_word = 0x9E670000u | (o1->reg.num << 5) | o0->reg.num;
                return true;
            }
            if (o0->reg.cls == A64_REG_X && o1->reg.cls == A64_REG_D) {
                *out_word = 0x9E660000u | (o1->reg.num << 5) | o0->reg.num;
                return true;
            }
        }
        if (is_reg_sd(o0->reg) && (o1->kind == A64_OP_FIMM || o1->kind == A64_OP_IMM)) {
            double fv = 0.0;
            bool nz = false;
            if (o1->kind == A64_OP_FIMM) {
                fv = o1->fval;
                nz = o1->fneg_zero;
            } else {
                EvalResult iv;
                if (!eval_op_imm(ctx, stmt, o1->imm, false, &iv)) return false;
                fv = (double)i128_to_i64(iv.val);
            }
            uint32_t imm8 = 0;
            if (!a64_encode_fp_imm8(fv, nz, &imm8)) {
                diag_error(&ctx->diags, o1->loc,
                           "immediate %.17g is not representable as an AArch64 8-bit FP immediate", fv);
                return false;
            }
            uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
            *out_word = 0x1E201000u | (ftype << 22) | (imm8 << 13) | o0->reg.num;
            return true;
        }
    }

    /* B8. Scalar int <-> FP conversions: scvtf, ucvtf, fcvtzs, fcvtzu */
    if ((strcmp(mn, "scvtf") == 0 || strcmp(mn, "ucvtf") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_sd(o0->reg) && is_reg_zr_gp(o1->reg)) {
        uint32_t sf = is_reg_64(o1->reg) ? 1u : 0u;
        uint32_t ftype = (o0->reg.cls == A64_REG_D) ? 1u : 0u;
        uint32_t opc = (mn[0] == 'u') ? 3u : 2u;
        *out_word = 0x1E200000u | (sf << 31) | (ftype << 22) | (opc << 16) |
                    (o1->reg.num << 5) | o0->reg.num;
        return true;
    }
    if ((strcmp(mn, "fcvtzs") == 0 || strcmp(mn, "fcvtzu") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && is_reg_sd(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t ftype = (o1->reg.cls == A64_REG_D) ? 1u : 0u;
        uint32_t opc = (mn[5] == 'u') ? 1u : 0u;
        *out_word = 0x1E380000u | (sf << 31) | (ftype << 22) | (opc << 16) |
                    (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* ==== C. NEON (AdvSIMD) Vector Instructions ==== */
    /* C1. Vector mov alias: mov vD.8b/16b, vN.8b/16b -> orr vD, vN, vN */
    if (strcmp(mn, "mov") == 0 && nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V &&
        o0->reg.arr == o1->reg.arr && (o0->reg.arr == A64_ARR_8B || o0->reg.arr == A64_ARR_16B)) {
        uint32_t Q = (o0->reg.arr == A64_ARR_16B) ? 1u : 0u;
        *out_word = (Q << 30) | 0x0EA01C00u | (o1->reg.num << 16) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* C2. Vector 3-same integer, bitwise, and FP */
    if (nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V && o2->reg.cls == A64_REG_V &&
        o0->reg.arr != A64_ARR_NONE && o0->reg.arr == o1->reg.arr && o0->reg.arr == o2->reg.arr) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        uint32_t rd = o0->reg.num, rn = o1->reg.num, rm = o2->reg.num;

        /* Bitwise 3-same (.8b / .16b only) */
        if (sz == 0) {
            int bw_u = -1; uint32_t bw_sz = 0;
            if (strcmp(mn, "and") == 0)      { bw_u = 0; bw_sz = 0; }
            else if (strcmp(mn, "bic") == 0) { bw_u = 0; bw_sz = 1; }
            else if (strcmp(mn, "orr") == 0) { bw_u = 0; bw_sz = 2; }
            else if (strcmp(mn, "orn") == 0) { bw_u = 0; bw_sz = 3; }
            else if (strcmp(mn, "eor") == 0) { bw_u = 1; bw_sz = 0; }
            else if (strcmp(mn, "bsl") == 0) { bw_u = 1; bw_sz = 1; }
            else if (strcmp(mn, "bit") == 0) { bw_u = 1; bw_sz = 2; }
            else if (strcmp(mn, "bif") == 0) { bw_u = 1; bw_sz = 3; }
            if (bw_u >= 0) {
                *out_word = (Q << 30) | ((uint32_t)bw_u << 29) | (0x0Eu << 24) |
                            (bw_sz << 22) | (1u << 21) | (rm << 16) | (0x03u << 11) |
                            (1u << 10) | (rn << 5) | rd;
                return true;
            }
        }

        /* Integer 3-same */
        {
            static const struct { const char *n; uint32_t u; uint32_t op5; bool no_d; } i3[] = {
                { "add",   0, 0x10, false }, { "sub",   1, 0x10, false },
                { "mul",   0, 0x13, true  }, { "mla",   0, 0x12, true  }, { "mls",   1, 0x12, true  },
                { "sqadd", 0, 0x01, false }, { "uqadd", 1, 0x01, false },
                { "sqsub", 0, 0x05, false }, { "uqsub", 1, 0x05, false },
                { "smax",  0, 0x0C, true  }, { "umax",  1, 0x0C, true  },
                { "smin",  0, 0x0D, true  }, { "umin",  1, 0x0D, true  },
                { "cmeq",  1, 0x11, false }, { "cmgt",  0, 0x06, false }, { "cmge",  0, 0x07, false },
                { "cmhi",  1, 0x06, false }, { "cmhs",  1, 0x07, false }, { "cmtst", 0, 0x11, false },
                { "sshl",  0, 0x08, false }, { "ushl",  1, 0x08, false },
                { "addp",  0, 0x17, false },
            };
            for (size_t i = 0; i < sizeof(i3) / sizeof(i3[0]); i++) {
                if (strcmp(mn, i3[i].n) == 0) {
                    if (i3[i].no_d && sz == 3) {
                        diag_error(&ctx->diags, insn->loc, "'%s' does not support 64-bit (.2d) lanes", mn);
                        return false;
                    }
                    *out_word = (Q << 30) | (i3[i].u << 29) | (0x0Eu << 24) |
                                (sz << 22) | (1u << 21) | (rm << 16) | (i3[i].op5 << 11) |
                                (1u << 10) | (rn << 5) | rd;
                    return true;
                }
            }
        }

        /* FP 3-same (.2s, .4s, .2d) */
        if (o0->reg.arr == A64_ARR_2S || o0->reg.arr == A64_ARR_4S || o0->reg.arr == A64_ARR_2D) {
            uint32_t sz_lo = (o0->reg.arr == A64_ARR_2D) ? 1u : 0u;
            static const struct { const char *n; uint32_t u; uint32_t sz_hi; uint32_t op5; } f3[] = {
                { "fadd",   0, 0, 0x1A }, { "fsub",   0, 1, 0x1A },
                { "fmul",   1, 0, 0x1B }, { "fdiv",   1, 0, 0x1F },
                { "fmla",   0, 0, 0x19 }, { "fmls",   0, 1, 0x19 },
                { "fmax",   0, 0, 0x1E }, { "fmin",   0, 1, 0x1E },
                { "fmaxnm", 0, 0, 0x18 }, { "fminnm", 0, 1, 0x18 },
                { "fcmeq",  0, 0, 0x1C }, { "fcmge",  1, 0, 0x1C }, { "fcmgt",  1, 1, 0x1C },
                { "faddp",  1, 0, 0x1A },
            };
            for (size_t i = 0; i < sizeof(f3) / sizeof(f3[0]); i++) {
                if (strcmp(mn, f3[i].n) == 0) {
                    uint32_t fsz = (f3[i].sz_hi << 1) | sz_lo;
                    *out_word = (Q << 30) | (f3[i].u << 29) | (0x0Eu << 24) |
                                (fsz << 22) | (1u << 21) | (rm << 16) | (f3[i].op5 << 11) |
                                (1u << 10) | (rn << 5) | rd;
                    return true;
                }
            }
        }

        /* Permutes: uzp1, trn1, zip1, uzp2, trn2, zip2 */
        {
            int pop = -1;
            if (strcmp(mn, "uzp1") == 0) pop = 1;
            else if (strcmp(mn, "trn1") == 0) pop = 2;
            else if (strcmp(mn, "zip1") == 0) pop = 3;
            else if (strcmp(mn, "uzp2") == 0) pop = 5;
            else if (strcmp(mn, "trn2") == 0) pop = 6;
            else if (strcmp(mn, "zip2") == 0) pop = 7;
            if (pop >= 0) {
                if (sz == 3 && Q == 0) goto fp_unsupported;
                *out_word = (Q << 30) | (0x0Eu << 24) | (sz << 22) | (rm << 16) |
                            ((uint32_t)pop << 12) | (2u << 10) | (rn << 5) | rd;
                return true;
            }
        }
    }

    /* C3. Vector FP by element: fmul/fmla/fmls vD.2s/4s/2d, vN.arr, vM.s/d[idx] */
    if ((strcmp(mn, "fmul") == 0 || strcmp(mn, "fmla") == 0 || strcmp(mn, "fmls") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V && o2->reg.cls == A64_REG_V &&
        o0->reg.arr == o1->reg.arr && o2->reg.has_lane) {
        bool is_d = (o0->reg.arr == A64_ARR_2D && o2->reg.lane_sz == 3);
        bool is_s = ((o0->reg.arr == A64_ARR_2S || o0->reg.arr == A64_ARR_4S) && o2->reg.lane_sz == 2);
        if (is_s || is_d) {
            if (is_s && o2->reg.num >= 16) {
                diag_error(&ctx->diags, o2->loc, "32-bit indexed element operand requires v0..v15");
                return false;
            }
            uint32_t Q = (o0->reg.arr == A64_ARR_4S || is_d) ? 1u : 0u;
            uint32_t sz = is_d ? 3u : 2u;
            uint32_t L = is_d ? 0u : ((uint32_t)o2->reg.lane_idx & 1u);
            uint32_t H = is_d ? ((uint32_t)o2->reg.lane_idx & 1u) : (((uint32_t)o2->reg.lane_idx >> 1) & 1u);
            uint32_t M = (o2->reg.num >> 4) & 1u;
            uint32_t op4 = (strcmp(mn, "fmla") == 0) ? 1u : (strcmp(mn, "fmls") == 0) ? 5u : 9u;
            *out_word = (Q << 30) | (0x0Fu << 24) | (sz << 22) | (L << 21) | (M << 20) |
                        ((o2->reg.num & 15u) << 16) | (op4 << 12) | (H << 11) |
                        (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }

    /* C4. Vector 2-reg misc (integer, bitwise, FP) */
    if (nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V &&
        o0->reg.arr != A64_ARR_NONE && o0->reg.arr == o1->reg.arr) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        uint32_t rd = o0->reg.num, rn = o1->reg.num;

        if ((strcmp(mn, "not") == 0 || strcmp(mn, "mvn") == 0) && sz == 0) {
            *out_word = (Q << 30) | (1u << 29) | 0x0E205800u | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "cnt") == 0 && sz == 0) {
            *out_word = (Q << 30) | 0x0E205800u | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "abs") == 0) {
            *out_word = (Q << 30) | 0x0E20B800u | (sz << 22) | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "neg") == 0) {
            *out_word = (Q << 30) | (1u << 29) | 0x0E20B800u | (sz << 22) | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "rev64") == 0 && sz < 3) {
            *out_word = (Q << 30) | 0x0E200800u | (sz << 22) | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "rev32") == 0 && sz < 2) {
            *out_word = (Q << 30) | (1u << 29) | 0x0E200800u | (sz << 22) | (rn << 5) | rd;
            return true;
        }
        if (strcmp(mn, "rev16") == 0 && sz == 0) {
            *out_word = (Q << 30) | 0x0E201800u | (rn << 5) | rd;
            return true;
        }
        if (o0->reg.arr == A64_ARR_2S || o0->reg.arr == A64_ARR_4S || o0->reg.arr == A64_ARR_2D) {
            uint32_t sz_lo = (o0->reg.arr == A64_ARR_2D) ? 1u : 0u;
            int fu = -1; uint32_t fsz_hi = 0, fop5 = 0;
            if (strcmp(mn, "fabs") == 0)        { fu = 0; fsz_hi = 1; fop5 = 0x0F; }
            else if (strcmp(mn, "fneg") == 0)   { fu = 1; fsz_hi = 1; fop5 = 0x0F; }
            else if (strcmp(mn, "fsqrt") == 0)  { fu = 1; fsz_hi = 1; fop5 = 0x1F; }
            else if (strcmp(mn, "scvtf") == 0)  { fu = 0; fsz_hi = 0; fop5 = 0x1D; }
            else if (strcmp(mn, "ucvtf") == 0)  { fu = 1; fsz_hi = 0; fop5 = 0x1D; }
            else if (strcmp(mn, "fcvtzs") == 0) { fu = 0; fsz_hi = 1; fop5 = 0x1B; }
            else if (strcmp(mn, "fcvtzu") == 0) { fu = 1; fsz_hi = 1; fop5 = 0x1B; }
            if (fu >= 0) {
                uint32_t fsz = (fsz_hi << 1) | sz_lo;
                *out_word = (Q << 30) | ((uint32_t)fu << 29) | (0x0Eu << 24) |
                            (fsz << 22) | (0x10u << 17) | (fop5 << 12) | (2u << 10) |
                            (rn << 5) | rd;
                return true;
            }
        }
    }

    /* C5. Vector compare against zero (#0): cmeq/cmgt/cmge/cmle/cmlt vD.arr, vN.arr, #0 */
    if ((strcmp(mn, "cmeq") == 0 || strcmp(mn, "cmgt") == 0 || strcmp(mn, "cmge") == 0 ||
         strcmp(mn, "cmle") == 0 || strcmp(mn, "cmlt") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_IMM &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V && o0->reg.arr == o1->reg.arr) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        EvalResult z;
        if (!eval_op_imm(ctx, stmt, o2->imm, false, &z)) return false;
        if (!i128_is_zero(z.val)) {
            diag_error(&ctx->diags, o2->loc, "vector immediate compare '%s' only supports #0", mn);
            return false;
        }
        uint32_t u = (strcmp(mn, "cmge") == 0 || strcmp(mn, "cmle") == 0) ? 1u : 0u;
        uint32_t op5 = (strcmp(mn, "cmgt") == 0 || strcmp(mn, "cmge") == 0) ? 0x08u :
                       (strcmp(mn, "cmeq") == 0 || strcmp(mn, "cmle") == 0) ? 0x09u : 0x0Au;
        *out_word = (Q << 30) | (u << 29) | (0x0Eu << 24) | (sz << 22) | (0x10u << 17) |
                    (op5 << 12) | (2u << 10) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* C6. Vector shift by immediate: shl, sshr, ushr, sli, sri */
    if ((strcmp(mn, "shl") == 0 || strcmp(mn, "sshr") == 0 || strcmp(mn, "ushr") == 0 ||
         strcmp(mn, "sli") == 0 || strcmp(mn, "sri") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_IMM &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V && o0->reg.arr == o1->reg.arr) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        EvalResult ev;
        if (!eval_op_imm(ctx, stmt, o2->imm, false, &ev)) return false;
        uint32_t ebits = 8u << sz;
        bool is_left = (strcmp(mn, "shl") == 0 || strcmp(mn, "sli") == 0);
        int64_t sh = i128_fits_i64(ev.val) ? i128_to_i64(ev.val) : -1;
        if (is_left ? (sh < 0 || sh >= (int64_t)ebits) : (sh < 1 || sh > (int64_t)ebits)) {
            diag_error(&ctx->diags, o2->loc, "'%s' shift count %lld out of range", mn, (long long)sh);
            return false;
        }
        uint32_t imm7 = is_left ? (ebits + (uint32_t)sh) : (2u * ebits - (uint32_t)sh);
        uint32_t u = (strcmp(mn, "ushr") == 0 || strcmp(mn, "sli") == 0 || strcmp(mn, "sri") == 0) ? 1u : 0u;
        uint32_t op5 = is_left ? 0x0Au : (strcmp(mn, "sri") == 0 ? 0x08u : 0x00u);
        *out_word = (Q << 30) | (u << 29) | (0x0Fu << 24) | (imm7 << 16) |
                    (op5 << 11) | (1u << 10) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* C7. Across-lanes reductions: addv, smaxv, sminv, umaxv, uminv */
    if ((strcmp(mn, "addv") == 0 || strcmp(mn, "smaxv") == 0 || strcmp(mn, "sminv") == 0 ||
         strcmp(mn, "umaxv") == 0 || strcmp(mn, "uminv") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_fp_scalar(o0->reg) && o1->reg.cls == A64_REG_V && o1->reg.arr != A64_ARR_NONE) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o1->reg.arr, &Q, &sz)) goto fp_unsupported;
        A64RegClass expect_cls = (sz == 0) ? A64_REG_B : (sz == 1) ? A64_REG_H : A64_REG_S;
        if (sz == 3 || (sz == 2 && Q == 0) || o0->reg.cls != expect_cls) goto fp_unsupported;
        uint32_t u = (mn[0] == 'u') ? 1u : 0u;
        uint32_t op5 = (strcmp(mn, "addv") == 0) ? 0x1Bu : (strstr(mn, "max") != NULL ? 0x0Au : 0x1Au);
        *out_word = (Q << 30) | (u << 29) | (0x0Eu << 24) | (sz << 22) | (0x18u << 17) |
                    (op5 << 12) | (2u << 10) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* C8. ext vD.8b/16b, vN, vM, #imm */
    if (strcmp(mn, "ext") == 0 && nops == 4 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG && o3->kind == A64_OP_IMM &&
        o0->reg.cls == A64_REG_V && o1->reg.cls == A64_REG_V && o2->reg.cls == A64_REG_V &&
        o0->reg.arr == o1->reg.arr && o0->reg.arr == o2->reg.arr &&
        (o0->reg.arr == A64_ARR_8B || o0->reg.arr == A64_ARR_16B)) {
        uint32_t Q = (o0->reg.arr == A64_ARR_16B) ? 1u : 0u;
        EvalResult ev;
        if (!eval_op_imm(ctx, stmt, o3->imm, false, &ev)) return false;
        uint64_t max_i = Q ? 15u : 7u;
        if (i128_is_neg(ev.val) || !i128_fits_u64(ev.val) || i128_to_u64(ev.val) > max_i) {
            diag_error(&ctx->diags, o3->loc, "'ext' index out of range [0, %llu]", (unsigned long long)max_i);
            return false;
        }
        uint32_t imm4 = (uint32_t)i128_to_u64(ev.val);
        *out_word = (Q << 30) | 0x2E000000u | (o2->reg.num << 16) | (imm4 << 11) | (o1->reg.num << 5) | o0->reg.num;
        return true;
    }

    /* C9. tbl vD.8b/16b, {vN.16b, ...}, vM.8b/16b */
    if (strcmp(mn, "tbl") == 0 && nops == 3 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_VLIST && o2->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o2->reg.cls == A64_REG_V &&
        o0->reg.arr == o2->reg.arr && o1->vlist_arr == A64_ARR_16B &&
        (o0->reg.arr == A64_ARR_8B || o0->reg.arr == A64_ARR_16B)) {
        uint32_t Q = (o0->reg.arr == A64_ARR_16B) ? 1u : 0u;
        uint32_t len = (uint32_t)(o1->vlist_count - 1);
        *out_word = (Q << 30) | 0x0E000000u | (o2->reg.num << 16) | (len << 13) |
                    (o1->vlist_first << 5) | o0->reg.num;
        return true;
    }

    /* C10. dup / ins / umov / smov */
    if (strcmp(mn, "dup") == 0 && nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o0->reg.arr != A64_ARR_NONE) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        if (is_reg_zr_gp(o1->reg)) {
            if ((sz == 3 && !is_reg_64(o1->reg)) || (sz < 3 && is_reg_64(o1->reg))) goto fp_unsupported;
            uint32_t imm5 = 1u << sz;
            *out_word = (Q << 30) | 0x0E000C00u | (imm5 << 16) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
        if (o1->reg.cls == A64_REG_V && o1->reg.has_lane && (uint32_t)o1->reg.lane_sz == sz) {
            uint32_t imm5 = ((uint32_t)o1->reg.lane_idx << (sz + 1)) | (1u << sz);
            *out_word = (Q << 30) | 0x0E000400u | (imm5 << 16) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }
    if (strcmp(mn, "ins") == 0 && nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        o0->reg.cls == A64_REG_V && o0->reg.has_lane) {
        uint32_t sz = (uint32_t)o0->reg.lane_sz;
        uint32_t imm5 = ((uint32_t)o0->reg.lane_idx << (sz + 1)) | (1u << sz);
        if (is_reg_zr_gp(o1->reg)) {
            if ((sz == 3 && !is_reg_64(o1->reg)) || (sz < 3 && is_reg_64(o1->reg))) goto fp_unsupported;
            *out_word = 0x4E001C00u | (imm5 << 16) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
        if (o1->reg.cls == A64_REG_V && o1->reg.has_lane && o1->reg.lane_sz == o0->reg.lane_sz) {
            uint32_t imm4 = (uint32_t)o1->reg.lane_idx << sz;
            *out_word = 0x6E000400u | (imm5 << 16) | (imm4 << 11) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }
    if ((strcmp(mn, "umov") == 0 || strcmp(mn, "smov") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && o1->reg.cls == A64_REG_V && o1->reg.has_lane) {
        bool is_s = (mn[0] == 's');
        uint32_t sz = (uint32_t)o1->reg.lane_sz;
        uint32_t imm5 = ((uint32_t)o1->reg.lane_idx << (sz + 1)) | (1u << sz);
        if (!is_s) {
            if ((sz == 3 && !is_reg_64(o0->reg)) || (sz < 3 && is_reg_64(o0->reg))) goto fp_unsupported;
            uint32_t Q = (sz == 3) ? 1u : 0u;
            *out_word = (Q << 30) | 0x0E003C00u | (imm5 << 16) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        } else {
            if (sz == 3 || (!is_reg_64(o0->reg) && sz == 2)) goto fp_unsupported;
            uint32_t Q = is_reg_64(o0->reg) ? 1u : 0u;
            *out_word = (Q << 30) | 0x0E002C00u | (imm5 << 16) | (o1->reg.num << 5) | o0->reg.num;
            return true;
        }
    }

    /* C11. movi vD.<arr>, #imm8 (plus movi vD.2d, #0) */
    if (strcmp(mn, "movi") == 0 && nops == 2 && o0->kind == A64_OP_REG && o1->kind == A64_OP_IMM &&
        o0->reg.cls == A64_REG_V && o0->reg.arr != A64_ARR_NONE) {
        uint32_t Q = 0, sz = 0;
        if (!vec_arr_info(o0->reg.arr, &Q, &sz)) goto fp_unsupported;
        EvalResult ev;
        if (!eval_op_imm(ctx, stmt, o1->imm, false, &ev)) return false;
        if (sz == 3) {
            if (!i128_is_zero(ev.val) || Q == 0) {
                diag_error(&ctx->diags, o1->loc, "'movi vD.2d' currently supports immediate 0");
                return false;
            }
            *out_word = 0x6F00E400u | o0->reg.num;
            return true;
        }
        if (!i128_fits_unsigned(ev.val, 8)) {
            diag_error(&ctx->diags, o1->loc, "'movi' immediate out of range [0, 255]");
            return false;
        }
        uint32_t imm8 = (uint32_t)i128_to_u64(ev.val);
        uint32_t abc = (imm8 >> 5) & 7u;
        uint32_t defgh = imm8 & 31u;
        uint32_t cmode = (sz == 0) ? 0xEu : (sz == 1) ? 0x8u : 0x0u;
        *out_word = (Q << 30) | 0x0F000400u | (abc << 16) | (cmode << 12) | (defgh << 5) | o0->reg.num;
        return true;
    }

fp_unsupported:
    diag_error(&ctx->diags, insn->loc, "unknown or unsupported AArch64 FP/NEON instruction/operand form '%s'", mn);
    return false;
}

/* ---- Main AArch64 encoder ---- */

bool a64_encode_insn(AsmContext *ctx, const Stmt *stmt, const A64Insn *insn,
                     bool allow_unresolved, ByteBuf *emit_buf) {
    (void)allow_unresolved;
    const char *mn = insn->mnemonic;
    int nops = insn->op_count;
    const A64Operand *o0 = nops > 0 ? &insn->ops[0] : NULL;
    const A64Operand *o1 = nops > 1 ? &insn->ops[1] : NULL;
    const A64Operand *o2 = nops > 2 ? &insn->ops[2] : NULL;
    const A64Operand *o3 = nops > 3 ? &insn->ops[3] : NULL;
    uint32_t word = 0;

    {
        bool fp_handled = false;
        if (!a64_try_encode_fp_simd(ctx, stmt, insn, emit_buf != NULL, &word, &fp_handled)) {
            return false;
        }
        if (fp_handled) goto emit;
    }

    /* ==== 1. Zero-operand hints & system ==== */
    if (nops == 0) {
        if (strcmp(mn, "nop") == 0)   { word = 0xD503201Fu; goto emit; }
        if (strcmp(mn, "yield") == 0) { word = 0xD503203Fu; goto emit; }
        if (strcmp(mn, "wfe") == 0)   { word = 0xD503205Fu; goto emit; }
        if (strcmp(mn, "wfi") == 0)   { word = 0xD503207Fu; goto emit; }
        if (strcmp(mn, "sev") == 0)   { word = 0xD503209Fu; goto emit; }
        if (strcmp(mn, "sevl") == 0)  { word = 0xD50320BFu; goto emit; }
        if (strcmp(mn, "ret") == 0)   { word = 0xD65F03C0u; goto emit; }
        if (strcmp(mn, "eret") == 0)  { word = 0xD69F03E0u; goto emit; }
        if (strcmp(mn, "isb") == 0)   { word = 0xD5033FDFu; goto emit; }
        if (strcmp(mn, "clrex") == 0) { word = 0xD5033F5Fu; goto emit; }
    }

    /* ==== 2. Barriers & exception generation ==== */
    if ((strcmp(mn, "dmb") == 0 || strcmp(mn, "dsb") == 0 || strcmp(mn, "isb") == 0) && nops == 1) {
        uint32_t crm = 15;
        if (o0->kind == A64_OP_BARRIER) {
            int opt = parse_barrier_opt(o0->ident);
            if (opt < 0) {
                diag_error(&ctx->diags, o0->loc, "unknown barrier option '%s'", o0->ident);
                return false;
            }
            crm = (uint32_t)opt;
        } else if (o0->kind == A64_OP_IMM) {
            EvalResult r;
            if (!eval_op_imm(ctx, stmt, o0->imm, false, &r)) return false;
            if (!i128_fits_unsigned(r.val, 4)) {
                diag_error(&ctx->diags, o0->loc, "barrier immediate out of range [0, 15]");
                return false;
            }
            crm = (uint32_t)i128_to_u64(r.val);
        } else goto unsupported;
        uint32_t base = (strcmp(mn, "dsb") == 0) ? 0xD503309Fu :
                        (strcmp(mn, "dmb") == 0) ? 0xD50330BFu : 0xD50330DFu;
        word = base | (crm << 8);
        goto emit;
    }

    if ((strcmp(mn, "svc") == 0 || strcmp(mn, "hvc") == 0 || strcmp(mn, "smc") == 0 ||
         strcmp(mn, "brk") == 0 || strcmp(mn, "hlt") == 0) && nops == 1 && o0->kind == A64_OP_IMM) {
        EvalResult imm;
        if (!eval_op_imm(ctx, stmt, o0->imm, false, &imm)) return false;
        if (!i128_fits_unsigned(imm.val, 16)) {
            char buf[64]; i128_format(imm.val, buf, sizeof(buf));
            diag_error(&ctx->diags, o0->loc, "'%s' immediate %s out of range [0, 65535]", mn, buf);
            return false;
        }
        uint32_t imm16 = (uint32_t)i128_to_u64(imm.val);
        uint32_t base = (strcmp(mn, "svc") == 0) ? 0xD4000001u :
                        (strcmp(mn, "hvc") == 0) ? 0xD4000002u :
                        (strcmp(mn, "smc") == 0) ? 0xD4000003u :
                        (strcmp(mn, "brk") == 0) ? 0xD4200000u : 0xD4400000u;
        word = base | (imm16 << 5);
        goto emit;
    }

    /* ==== 3. MRS / MSR ==== */
    if (strcmp(mn, "mrs") == 0 && nops == 2 && o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_X &&
        o1->kind == A64_OP_REG && o1->reg.cls == A64_REG_SYS) {
        word = 0xD5300000u | ((o1->reg.num & 0x7FFFu) << 5) | o0->reg.num;
        goto emit;
    }
    if (strcmp(mn, "msr") == 0 && nops == 2) {
        if (o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_SYS &&
            o1->kind == A64_OP_REG && o1->reg.cls == A64_REG_X) {
            word = 0xD5100000u | ((o0->reg.num & 0x7FFFu) << 5) | o1->reg.num;
            goto emit;
        }
        /* PSTATE immediate: msr daifset/daifclr/spsel, #imm4 */
        if (o1->kind == A64_OP_IMM && (o0->kind == A64_OP_BARRIER ||
            (o0->kind == A64_OP_REG && o0->ident && ascii_strcasecmp(o0->ident, "spsel") == 0))) {
            const char *pf = o0->ident;
            uint32_t op1 = 0, op2 = 0;
            if (ascii_strcasecmp(pf, "spsel") == 0) { op1 = 0; op2 = 5; }
            else if (ascii_strcasecmp(pf, "daifset") == 0) { op1 = 3; op2 = 6; }
            else if (ascii_strcasecmp(pf, "daifclr") == 0) { op1 = 3; op2 = 7; }
            else goto unsupported;
            EvalResult imm;
            if (!eval_op_imm(ctx, stmt, o1->imm, false, &imm)) return false;
            if (!i128_fits_unsigned(imm.val, 4)) {
                diag_error(&ctx->diags, o1->loc, "PSTATE immediate out of range [0, 15]");
                return false;
            }
            uint32_t crm = (uint32_t)i128_to_u64(imm.val);
            word = 0xD500401Fu | (op1 << 16) | (crm << 8) | (op2 << 5);
            goto emit;
        }
    }

    /* ==== 4. Branches ==== */
    if ((strcmp(mn, "b") == 0 || strcmp(mn, "bl") == 0) && nops == 1 && o0->kind == A64_OP_IMM) {
        bool is_bl = (strcmp(mn, "bl") == 0);
        int64_t scaled = 0;
        if (!encode_pc_rel_branch(ctx, stmt, o0, 26, 2,
                                  is_bl ? R_AARCH64_CALL26 : R_AARCH64_JUMP26,
                                  emit_buf != NULL, &scaled)) return false;
        word = (is_bl ? 0x94000000u : 0x14000000u) | ((uint32_t)scaled & 0x03FFFFFFu);
        goto emit;
    }
    if (strncmp(mn, "b.", 2) == 0 && nops == 1 && o0->kind == A64_OP_IMM) {
        int cc = a64_parse_cond(mn + 2);
        if (cc >= 0) {
            int64_t scaled = 0;
            if (!encode_pc_rel_branch(ctx, stmt, o0, 19, 2, R_AARCH64_CONDBR19,
                                      emit_buf != NULL, &scaled)) return false;
            word = 0x54000000u | (((uint32_t)scaled & 0x7FFFFu) << 5) | (uint32_t)cc;
            goto emit;
        }
    }
    if ((strcmp(mn, "cbz") == 0 || strcmp(mn, "cbnz") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) && o1->kind == A64_OP_IMM) {
        int64_t scaled = 0;
        if (!encode_pc_rel_branch(ctx, stmt, o1, 19, 2, R_AARCH64_CONDBR19,
                                  emit_buf != NULL, &scaled)) return false;
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t op = (strcmp(mn, "cbnz") == 0) ? 1u : 0u;
        word = (sf << 31) | (0x34u << 24) | (op << 24) | (((uint32_t)scaled & 0x7FFFFu) << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "tbz") == 0 || strcmp(mn, "tbnz") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_IMM && o2->kind == A64_OP_IMM) {
        EvalResult bit;
        if (!eval_op_imm(ctx, stmt, o1->imm, false, &bit)) return false;
        uint64_t maxb = is_reg_64(o0->reg) ? 63 : 31;
        if (i128_is_neg(bit.val) || !i128_fits_u64(bit.val) || i128_to_u64(bit.val) > maxb) {
            diag_error(&ctx->diags, o1->loc, "bit number out of range [0, %llu]", (unsigned long long)maxb);
            return false;
        }
        int64_t scaled = 0;
        if (!encode_pc_rel_branch(ctx, stmt, o2, 14, 2, R_AARCH64_TSTBR14,
                                  emit_buf != NULL, &scaled)) return false;
        uint32_t bnum = (uint32_t)i128_to_u64(bit.val);
        uint32_t b5 = (bnum >> 5) & 1u;
        uint32_t b40 = bnum & 31u;
        uint32_t op = (strcmp(mn, "tbnz") == 0) ? 1u : 0u;
        word = (b5 << 31) | (0x36u << 24) | (op << 24) | (b40 << 19) |
               (((uint32_t)scaled & 0x3FFFu) << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "br") == 0 || strcmp(mn, "blr") == 0 || strcmp(mn, "ret") == 0) &&
        nops == 1 && o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_X) {
        uint32_t base = (strcmp(mn, "br") == 0) ? 0xD61F0000u :
                        (strcmp(mn, "blr") == 0) ? 0xD63F0000u : 0xD65F0000u;
        word = base | (o0->reg.num << 5);
        goto emit;
    }

    /* ==== 5. ADR / ADRP ==== */
    if ((strcmp(mn, "adr") == 0 || strcmp(mn, "adrp") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_X && o1->kind == A64_OP_IMM) {
        EvalResult tgt;
        if (!eval_op_imm(ctx, stmt, o1->imm, false, &tgt)) return false;
        bool is_adrp = (strcmp(mn, "adrp") == 0);
        if (tgt.reloc_op != RELOC_OP_NONE) {
            if (ctx->output_format != FMT_ELF64_OBJ) {
                diag_error(&ctx->diags, o1->loc, "relocation operators require '--format elf64-obj'");
                return false;
            }
            if (!is_adrp || tgt.reloc_op != RELOC_OP_GOT || tgt.reloc_sym_idx < 0) {
                diag_error(&ctx->diags, o1->loc,
                           "relocation operator is only valid as 'adrp Xd, got(sym)'");
                return false;
            }
            if (!i128_fits_i64(tgt.reloc_addend)) {
                diag_error(&ctx->diags, o1->loc, "relocation addend out of signed 64-bit range");
                return false;
            }
            if (emit_buf) {
                asm_emit_obj_reloc(ctx, stmt->offset, R_AARCH64_ADR_GOT_PAGE,
                                   tgt.reloc_sym_idx, i128_to_i64(tgt.reloc_addend));
            }
            word = (1u << 31) | (0x10u << 24) | o0->reg.num;
            goto emit;
        }
        if (asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, tgt.reloc_sym_idx, !is_adrp)) {
            if (!i128_fits_i64(tgt.reloc_addend)) {
                diag_error(&ctx->diags, o1->loc, "relocation addend out of signed 64-bit range");
                return false;
            }
            if (emit_buf) {
                uint32_t rtype = is_adrp ? R_AARCH64_ADR_PREL_PG_HI21 : R_AARCH64_ADR_PREL_LO21;
                asm_emit_obj_reloc(ctx, stmt->offset, rtype, tgt.reloc_sym_idx,
                                   i128_to_i64(tgt.reloc_addend));
            }
            word = ((is_adrp ? 1u : 0u) << 31) | (0x10u << 24) | o0->reg.num;
            goto emit;
        }
        uint64_t pc = ctx->org + stmt->offset;
        I128 delta;
        if (is_adrp) {
            I128 tgt_page = i128_and(tgt.val, i128_from_i64(~INT64_C(0xFFF)));
            I128 pc_page  = i128_from_u64(pc & ~UINT64_C(0xFFF));
            delta = i128_shr(i128_sub(tgt_page, pc_page), 12);
        } else {
            delta = i128_sub(tgt.val, i128_from_u64(pc));
        }
        if (!i128_fits_signed(delta, 21)) {
            char buf[64]; i128_format(delta, buf, sizeof(buf));
            diag_error(&ctx->diags, o1->loc, "'%s' offset %s out of 21-bit signed range", mn, buf);
            return false;
        }
        uint32_t imm21 = (uint32_t)i128_to_i64(delta) & 0x1FFFFFu;
        uint32_t immlo = imm21 & 3u;
        uint32_t immhi = (imm21 >> 2) & 0x7FFFFu;
        word = ((is_adrp ? 1u : 0u) << 31) | (immlo << 29) | (0x10u << 24) | (immhi << 5) | o0->reg.num;
        goto emit;
    }

    /* ==== 6. MOV / MOVZ / MOVN / MOVK / MVN ==== */
    if (strcmp(mn, "mov") == 0 && nops == 2 && o0->kind == A64_OP_REG) {
        if (o1->kind == A64_OP_REG) {
            if (is_reg_64(o0->reg) != is_reg_64(o1->reg)) {
                diag_error(&ctx->diags, insn->loc, "register width mismatch in 'mov'");
                return false;
            }
            uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
            if (is_reg_sp_gp(o0->reg) || is_reg_sp_gp(o1->reg)) {
                /* add Rd, Rn, #0 */
                word = (sf << 31) | (0x22u << 23) | (o1->reg.num << 5) | o0->reg.num;
                goto emit;
            }
            /* orr Rd, ZR, Rm */
            word = (sf << 31) | (1u << 29) | (0x0Au << 24) | (o1->reg.num << 16) | (31u << 5) | o0->reg.num;
            goto emit;
        }
        if (o1->kind == A64_OP_IMM && is_reg_zr_gp(o0->reg)) {
            EvalResult imm;
            if (!eval_op_imm(ctx, stmt, o1->imm, false, &imm)) return false;
            uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
            int wbits = sf ? 64 : 32;
            if (!i128_fits_data_width(imm.val, wbits)) {
                char buf[64]; i128_format(imm.val, buf, sizeof(buf));
                diag_error(&ctx->diags, o1->loc, "immediate %s out of %d-bit range", buf, wbits);
                return false;
            }
            if (!encode_mov_imm(ctx, o1->loc, sf, o0->reg.num, i128_to_u64(imm.val), &word)) return false;
            goto emit;
        }
    }

    if ((strcmp(mn, "movz") == 0 || strcmp(mn, "movn") == 0 || strcmp(mn, "movk") == 0) &&
        (nops == 2 || nops == 3) && o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_IMM) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        EvalResult imm;
        if (!eval_op_imm(ctx, stmt, o1->imm, false, &imm)) return false;
        if (!i128_fits_unsigned(imm.val, 16)) {
            char buf[64]; i128_format(imm.val, buf, sizeof(buf));
            diag_error(&ctx->diags, o1->loc, "'%s' immediate %s out of range [0, 65535]", mn, buf);
            return false;
        }
        uint32_t hw = 0;
        if (nops == 3) {
            if (o2->kind != A64_OP_MOD || o2->mod_kind != A64_SHIFT_LSL || !o2->mod_amt) {
                diag_error(&ctx->diags, o2->loc, "'%s' only supports 'lsl #shift'", mn);
                return false;
            }
            EvalResult ma;
            if (!eval_op_imm(ctx, stmt, o2->mod_amt, false, &ma)) return false;
            int64_t sh = i128_fits_i64(ma.val) ? i128_to_i64(ma.val) : -1;
            if (sh < 0 || (sh % 16) != 0 || sh >= (sf ? 64 : 32)) {
                diag_error(&ctx->diags, o2->loc, "invalid shift for '%s' (must be multiple of 16 < %d)", mn, sf ? 64 : 32);
                return false;
            }
            hw = (uint32_t)(sh / 16);
        }
        uint32_t opc = (strcmp(mn, "movn") == 0) ? 0u : (strcmp(mn, "movz") == 0) ? 2u : 3u;
        word = (sf << 31) | (opc << 29) | (0x25u << 23) | (hw << 21) |
               ((uint32_t)i128_to_u64(imm.val) << 5) | o0->reg.num;
        goto emit;
    }

    if (strcmp(mn, "mvn") == 0 && (nops == 2 || nops == 3) &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        int sh = 0; uint32_t amt = 0;
        if (nops == 3) {
            if (o2->kind != A64_OP_MOD || !o2->mod_amt) goto unsupported;
            sh = mod_to_shift_code(o2->mod_kind);
            if (sh < 0) goto unsupported;
            EvalResult ma;
            if (!eval_op_imm(ctx, stmt, o2->mod_amt, false, &ma)) return false;
            uint64_t max_sh = sf ? 63 : 31;
            if (i128_is_neg(ma.val) || !i128_fits_u64(ma.val) || i128_to_u64(ma.val) > max_sh) {
                diag_error(&ctx->diags, o2->loc, "shift amount out of range");
                return false;
            }
            amt = (uint32_t)i128_to_u64(ma.val);
        }
        /* orn Rd, ZR, Rm {, shift} */
        word = (sf << 31) | (1u << 29) | (0x0Au << 24) | ((uint32_t)sh << 22) | (1u << 21) |
               (o1->reg.num << 16) | (amt << 10) | (31u << 5) | o0->reg.num;
        goto emit;
    }

    /* ==== 7. ADD / ADDS / SUB / SUBS / CMP / CMN / NEG / NEGS ==== */
    if (strcmp(mn, "add") == 0)  { if (encode_add_sub(ctx, stmt, insn, false, false, false, emit_buf != NULL, &word)) goto emit; return false; }
    if (strcmp(mn, "adds") == 0) { if (encode_add_sub(ctx, stmt, insn, false, true,  false, emit_buf != NULL, &word)) goto emit; return false; }
    if (strcmp(mn, "sub") == 0)  { if (encode_add_sub(ctx, stmt, insn, true,  false, false, emit_buf != NULL, &word)) goto emit; return false; }
    if (strcmp(mn, "subs") == 0) { if (encode_add_sub(ctx, stmt, insn, true,  true,  false, emit_buf != NULL, &word)) goto emit; return false; }
    if (strcmp(mn, "cmp") == 0)  { if (encode_add_sub(ctx, stmt, insn, true,  true,  true,  emit_buf != NULL, &word)) goto emit; return false; }
    if (strcmp(mn, "cmn") == 0)  { if (encode_add_sub(ctx, stmt, insn, false, true,  true,  emit_buf != NULL, &word)) goto emit; return false; }

    if ((strcmp(mn, "neg") == 0 || strcmp(mn, "negs") == 0) && (nops == 2 || nops == 3) &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t S = (strcmp(mn, "negs") == 0) ? 1u : 0u;
        int sh = 0; uint32_t amt = 0;
        if (nops == 3) {
            if (o2->kind != A64_OP_MOD || !o2->mod_amt) goto unsupported;
            sh = mod_to_shift_code(o2->mod_kind);
            if (sh < 0 || sh == 3) goto unsupported;
            EvalResult ma;
            if (!eval_op_imm(ctx, stmt, o2->mod_amt, false, &ma)) return false;
            amt = (uint32_t)i128_to_u64(ma.val);
        }
        word = (sf << 31) | (1u << 30) | (S << 29) | (0x0Bu << 24) | ((uint32_t)sh << 22) |
               (o1->reg.num << 16) | (amt << 10) | (31u << 5) | o0->reg.num;
        goto emit;
    }

    /* ADC / ADCS / SBC / SBCS / NGC / NGCS */
    if ((strcmp(mn, "adc") == 0 || strcmp(mn, "adcs") == 0 ||
         strcmp(mn, "sbc") == 0 || strcmp(mn, "sbcs") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) &&
        o2->kind == A64_OP_REG && is_reg_zr_gp(o2->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t op = (mn[0] == 's') ? 1u : 0u;
        uint32_t S  = (mn[3] == 's') ? 1u : 0u;
        word = (sf << 31) | (op << 30) | (S << 29) | (0xD0u << 21) | (o2->reg.num << 16) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "ngc") == 0 || strcmp(mn, "ngcs") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t S  = (mn[3] == 's') ? 1u : 0u;
        word = (sf << 31) | (1u << 30) | (S << 29) | (0xD0u << 21) | (o1->reg.num << 16) | (31u << 5) | o0->reg.num;
        goto emit;
    }

    /* ==== 8. Logical: and/bic/orr/orn/eor/eon/ands/bics/tst ==== */
    {
        int lopc = -1, linv = 0;
        bool is_tst = false;
        if (strcmp(mn, "and") == 0)       { lopc = 0; linv = 0; }
        else if (strcmp(mn, "bic") == 0)  { lopc = 0; linv = 1; }
        else if (strcmp(mn, "orr") == 0)  { lopc = 1; linv = 0; }
        else if (strcmp(mn, "orn") == 0)  { lopc = 1; linv = 1; }
        else if (strcmp(mn, "eor") == 0)  { lopc = 2; linv = 0; }
        else if (strcmp(mn, "eon") == 0)  { lopc = 2; linv = 1; }
        else if (strcmp(mn, "ands") == 0) { lopc = 3; linv = 0; }
        else if (strcmp(mn, "bics") == 0) { lopc = 3; linv = 1; }
        else if (strcmp(mn, "tst") == 0)  { lopc = 3; linv = 0; is_tst = true; }

        if (lopc >= 0) {
            int bi = is_tst ? 0 : 1;
            if (nops < bi + 2 || nops > bi + 3) goto unsupported;
            if (insn->ops[0].kind != A64_OP_REG) goto unsupported;
            if (!is_tst && insn->ops[1].kind != A64_OP_REG) goto unsupported;
            A64Reg rn = insn->ops[bi].reg;
            A64Reg rd = is_tst ? (A64Reg){ .cls = is_reg_64(rn) ? A64_REG_X : A64_REG_W, .num = 31 }
                               : insn->ops[0].reg;
            if (is_reg_64(rd) != is_reg_64(rn)) {
                diag_error(&ctx->diags, insn->loc, "register width mismatch in '%s'", mn);
                return false;
            }
            uint32_t sf = is_reg_64(rd) ? 1u : 0u;
            const A64Operand *src2 = &insn->ops[bi + 1];
            const A64Operand *mod  = (nops == bi + 3) ? &insn->ops[bi + 2] : NULL;

            if (src2->kind == A64_OP_IMM && !mod && (linv == 0 || lopc == 0 || lopc == 3) && is_reg_zr_gp(rn)) {
                EvalResult imm;
                if (!eval_op_imm(ctx, stmt, src2->imm, false, &imm)) return false;
                uint64_t bm_val = i128_to_u64(imm.val);
                if (linv) bm_val = ~bm_val;
                uint32_t n = 0, immr = 0, imms = 0;
                if (!a64_encode_bitmask_imm(bm_val, sf ? 64 : 32, &n, &immr, &imms)) {
                    char buf[64]; i128_format(imm.val, buf, sizeof(buf));
                    diag_error(&ctx->diags, src2->loc, "immediate %s is not a valid AArch64 bitmask immediate", buf);
                    return false;
                }
                word = (sf << 31) | ((uint32_t)lopc << 29) | (0x24u << 23) | (n << 22) |
                       (immr << 16) | (imms << 10) | (rn.num << 5) | rd.num;
                goto emit;
            }
            if (src2->kind == A64_OP_REG && is_reg_zr_gp(src2->reg) && is_reg_zr_gp(rn) && is_reg_zr_gp(rd) &&
                is_reg_64(src2->reg) == (sf != 0)) {
                int sh = 0; uint32_t amt = 0;
                if (mod) {
                    if (mod->kind != A64_OP_MOD || !mod->mod_amt) goto unsupported;
                    sh = mod_to_shift_code(mod->mod_kind);
                    if (sh < 0) goto unsupported;
                    EvalResult ma;
                    if (!eval_op_imm(ctx, stmt, mod->mod_amt, false, &ma)) return false;
                    uint64_t max_sh = sf ? 63 : 31;
                    if (i128_is_neg(ma.val) || !i128_fits_u64(ma.val) || i128_to_u64(ma.val) > max_sh) {
                        diag_error(&ctx->diags, mod->loc, "shift amount out of range [0, %llu]", (unsigned long long)max_sh);
                        return false;
                    }
                    amt = (uint32_t)i128_to_u64(ma.val);
                }
                word = (sf << 31) | ((uint32_t)lopc << 29) | (0x0Au << 24) | ((uint32_t)sh << 22) |
                       ((uint32_t)linv << 21) | (src2->reg.num << 16) | (amt << 10) | (rn.num << 5) | rd.num;
                goto emit;
            }
        }
    }

    /* ==== 9. Shifts (immediate via bitfield/extr, or variable register) ==== */
    if ((strcmp(mn, "lsl") == 0 || strcmp(mn, "lsr") == 0 || strcmp(mn, "asr") == 0 || strcmp(mn, "ror") == 0 ||
         strcmp(mn, "lslv") == 0 || strcmp(mn, "lsrv") == 0 || strcmp(mn, "asrv") == 0 || strcmp(mn, "rorv") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t w = sf ? 64u : 32u;
        if (o2->kind == A64_OP_REG && is_reg_zr_gp(o2->reg) && is_reg_64(o2->reg) == (sf != 0)) {
            uint32_t op2 = (mn[0] == 'l' && mn[2] == 'l') ? 8u :
                           (mn[0] == 'l' && mn[2] == 'r') ? 9u :
                           (mn[0] == 'a') ? 10u : 11u;
            word = (sf << 31) | (0xD6u << 21) | (o2->reg.num << 16) | (op2 << 10) | (o1->reg.num << 5) | o0->reg.num;
            goto emit;
        }
        if (o2->kind == A64_OP_IMM && strlen(mn) == 3) {
            EvalResult imm;
            if (!eval_op_imm(ctx, stmt, o2->imm, false, &imm)) return false;
            if (i128_is_neg(imm.val) || !i128_fits_u64(imm.val) || i128_to_u64(imm.val) >= w) {
                diag_error(&ctx->diags, o2->loc, "shift count out of range [0, %u]", w - 1);
                return false;
            }
            uint32_t sh = (uint32_t)i128_to_u64(imm.val);
            if (strcmp(mn, "ror") == 0) {
                word = (sf << 31) | (0x27u << 23) | (sf << 22) | (o1->reg.num << 16) | (sh << 10) | (o1->reg.num << 5) | o0->reg.num;
            } else if (strcmp(mn, "lsl") == 0) {
                uint32_t immr = (w - sh) % w;
                uint32_t imms = w - 1 - sh;
                word = (sf << 31) | (2u << 29) | (0x26u << 23) | (sf << 22) | (immr << 16) | (imms << 10) | (o1->reg.num << 5) | o0->reg.num;
            } else {
                uint32_t opc = (strcmp(mn, "asr") == 0) ? 0u : 2u;
                word = (sf << 31) | (opc << 29) | (0x26u << 23) | (sf << 22) | (sh << 16) | ((w - 1) << 10) | (o1->reg.num << 5) | o0->reg.num;
            }
            goto emit;
        }
    }

    /* Bitfield & Extend aliases */
    if ((strcmp(mn, "sbfm") == 0 || strcmp(mn, "bfm") == 0 || strcmp(mn, "ubfm") == 0 ||
         strcmp(mn, "sbfx") == 0 || strcmp(mn, "ubfx") == 0 ||
         strcmp(mn, "sbfiz") == 0 || strcmp(mn, "ubfiz") == 0 ||
         strcmp(mn, "bfi") == 0 || strcmp(mn, "bfxil") == 0) && nops == 4 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg) &&
        o2->kind == A64_OP_IMM && o3->kind == A64_OP_IMM) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t w = sf ? 64u : 32u;
        EvalResult e2, e3;
        if (!eval_op_imm(ctx, stmt, o2->imm, false, &e2) || !eval_op_imm(ctx, stmt, o3->imm, false, &e3)) return false;
        uint32_t a = (uint32_t)i128_to_u64(e2.val);
        uint32_t b = (uint32_t)i128_to_u64(e3.val);
        uint32_t opc = (mn[0] == 's') ? 0u : (mn[0] == 'b') ? 1u : 2u;
        uint32_t immr = a, imms = b;
        if (strcmp(mn, "sbfx") == 0 || strcmp(mn, "ubfx") == 0 || strcmp(mn, "bfxil") == 0) {
            immr = a; imms = a + b - 1;
        } else if (strcmp(mn, "sbfiz") == 0 || strcmp(mn, "ubfiz") == 0 || strcmp(mn, "bfi") == 0) {
            immr = (w - a) % w; imms = b - 1;
        }
        if (immr >= w || imms >= w) {
            diag_error(&ctx->diags, insn->loc, "bitfield parameters out of range for %u-bit register", w);
            return false;
        }
        word = (sf << 31) | (opc << 29) | (0x26u << 23) | (sf << 22) | (immr << 16) | (imms << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }

    if ((strcmp(mn, "sxtb") == 0 || strcmp(mn, "sxth") == 0 || strcmp(mn, "sxtw") == 0 ||
         strcmp(mn, "uxtb") == 0 || strcmp(mn, "uxth") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && o1->reg.cls == A64_REG_W) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t opc = (mn[0] == 's') ? 0u : 2u;
        uint32_t imms = (mn[3] == 'b') ? 7u : (mn[3] == 'h') ? 15u : 31u;
        if (opc == 2 && sf != 0) {
            diag_error(&ctx->diags, o0->loc, "'%s' destination must be a W register", mn);
            return false;
        }
        word = (sf << 31) | (opc << 29) | (0x26u << 23) | (sf << 22) | (imms << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }

    if (strcmp(mn, "extr") == 0 && nops == 4 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG && o3->kind == A64_OP_IMM &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_zr_gp(o2->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        EvalResult lsb;
        if (!eval_op_imm(ctx, stmt, o3->imm, false, &lsb)) return false;
        if (i128_is_neg(lsb.val) || i128_to_u64(lsb.val) >= (sf ? 64u : 32u)) {
            diag_error(&ctx->diags, o3->loc, "extr lsb out of range");
            return false;
        }
        word = (sf << 31) | (0x27u << 23) | (sf << 22) | (o2->reg.num << 16) |
               ((uint32_t)i128_to_u64(lsb.val) << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }

    /* ==== 10. Multiply / Divide / 1-source ==== */
    if ((strcmp(mn, "udiv") == 0 || strcmp(mn, "sdiv") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_zr_gp(o2->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t op2 = (mn[0] == 'u') ? 2u : 3u;
        word = (sf << 31) | (0xD6u << 21) | (o2->reg.num << 16) | (op2 << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "mul") == 0 || strcmp(mn, "mneg") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_zr_gp(o2->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t o0b = (strcmp(mn, "mneg") == 0) ? 1u : 0u;
        word = (sf << 31) | (0x1Bu << 24) | (o2->reg.num << 16) | (o0b << 15) | (31u << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "madd") == 0 || strcmp(mn, "msub") == 0) && nops == 4 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG && o3->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_zr_gp(o2->reg) && is_reg_zr_gp(o3->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg) && is_reg_64(o0->reg) == is_reg_64(o3->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t o0b = (strcmp(mn, "msub") == 0) ? 1u : 0u;
        word = (sf << 31) | (0x1Bu << 24) | (o2->reg.num << 16) | (o0b << 15) | (o3->reg.num << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "smull") == 0 || strcmp(mn, "umull") == 0 || strcmp(mn, "smnegl") == 0 || strcmp(mn, "umnegl") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_X &&
        o1->kind == A64_OP_REG && o1->reg.cls == A64_REG_W && o2->kind == A64_OP_REG && o2->reg.cls == A64_REG_W) {
        uint32_t u = (mn[0] == 'u') ? 1u : 0u;
        uint32_t neg = (mn[2] == 'n') ? 1u : 0u;
        word = 0x9B200000u | (u << 23) | (o2->reg.num << 16) | (neg << 15) | (31u << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "smulh") == 0 || strcmp(mn, "umulh") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_X &&
        o1->kind == A64_OP_REG && o1->reg.cls == A64_REG_X && o2->kind == A64_OP_REG && o2->reg.cls == A64_REG_X) {
        word = ((mn[0] == 'u') ? 0x9BC07C00u : 0x9B407C00u) | (o2->reg.num << 16) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "rbit") == 0 || strcmp(mn, "rev16") == 0 || strcmp(mn, "rev32") == 0 ||
         strcmp(mn, "rev") == 0 || strcmp(mn, "clz") == 0 || strcmp(mn, "cls") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t opc = (strcmp(mn, "rbit") == 0) ? 0u : (strcmp(mn, "rev16") == 0) ? 1u :
                       (strcmp(mn, "rev32") == 0) ? 2u : (strcmp(mn, "rev") == 0) ? (sf ? 3u : 2u) :
                       (strcmp(mn, "clz") == 0) ? 4u : 5u;
        if (strcmp(mn, "rev32") == 0 && !sf) goto unsupported;
        word = (sf << 31) | 0x5AC00000u | (opc << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }

    /* ==== 11. Conditional select & conditional compare ==== */
    if ((strcmp(mn, "csel") == 0 || strcmp(mn, "csinc") == 0 ||
         strcmp(mn, "csinv") == 0 || strcmp(mn, "csneg") == 0) && nops == 4 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_REG && o3->kind == A64_OP_COND &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_zr_gp(o2->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o2->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t op = (strcmp(mn, "csinv") == 0 || strcmp(mn, "csneg") == 0) ? 1u : 0u;
        uint32_t o2b = (strcmp(mn, "csinc") == 0 || strcmp(mn, "csneg") == 0) ? 1u : 0u;
        word = (sf << 31) | (op << 30) | (0xD4u << 21) | (o2->reg.num << 16) |
               ((uint32_t)o3->cond << 12) | (o2b << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "cset") == 0 || strcmp(mn, "csetm") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) && o1->kind == A64_OP_COND) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t inv_c = (uint32_t)(o1->cond ^ 1);
        uint32_t op = (strcmp(mn, "csetm") == 0) ? 1u : 0u;
        uint32_t o2b = (strcmp(mn, "cset") == 0) ? 1u : 0u;
        word = (sf << 31) | (op << 30) | (0xD4u << 21) | (31u << 16) | (inv_c << 12) | (o2b << 10) | (31u << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "cinc") == 0 || strcmp(mn, "cinv") == 0 || strcmp(mn, "cneg") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && o1->kind == A64_OP_REG && o2->kind == A64_OP_COND &&
        is_reg_zr_gp(o0->reg) && is_reg_zr_gp(o1->reg) && is_reg_64(o0->reg) == is_reg_64(o1->reg)) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t inv_c = (uint32_t)(o2->cond ^ 1);
        uint32_t op = (strcmp(mn, "cinc") == 0) ? 0u : 1u;
        uint32_t o2b = (strcmp(mn, "cinv") == 0) ? 0u : 1u;
        word = (sf << 31) | (op << 30) | (0xD4u << 21) | (o1->reg.num << 16) | (inv_c << 12) | (o2b << 10) | (o1->reg.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "ccmp") == 0 || strcmp(mn, "ccmn") == 0) && nops == 4 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) && o2->kind == A64_OP_IMM && o3->kind == A64_OP_COND) {
        uint32_t sf = is_reg_64(o0->reg) ? 1u : 0u;
        uint32_t op = (strcmp(mn, "ccmp") == 0) ? 1u : 0u;
        EvalResult nzcv;
        if (!eval_op_imm(ctx, stmt, o2->imm, false, &nzcv)) return false;
        if (!i128_fits_unsigned(nzcv.val, 4)) {
            diag_error(&ctx->diags, o2->loc, "nzcv immediate out of range [0, 15]");
            return false;
        }
        uint32_t nz = (uint32_t)i128_to_u64(nzcv.val);
        if (o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) && is_reg_64(o1->reg) == (sf != 0)) {
            word = (sf << 31) | (op << 30) | (0x1D2u << 21) | (o1->reg.num << 16) | ((uint32_t)o3->cond << 12) | (o0->reg.num << 5) | nz;
            goto emit;
        }
        if (o1->kind == A64_OP_IMM) {
            EvalResult imm5;
            if (!eval_op_imm(ctx, stmt, o1->imm, false, &imm5)) return false;
            if (!i128_fits_unsigned(imm5.val, 5)) {
                diag_error(&ctx->diags, o1->loc, "ccmp/ccmn immediate out of range [0, 31]");
                return false;
            }
            word = (sf << 31) | (op << 30) | (0x1D2u << 21) | ((uint32_t)i128_to_u64(imm5.val) << 16) |
                   ((uint32_t)o3->cond << 12) | (1u << 11) | (o0->reg.num << 5) | nz;
            goto emit;
        }
    }

    /* ==== 12. Loads & Stores ==== */
    /* Load literal: ldr Wt/Xt, label; ldrsw Xt, label */
    if ((strcmp(mn, "ldr") == 0 || strcmp(mn, "ldrsw") == 0) && nops == 2 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) && o1->kind == A64_OP_IMM) {
        if (strcmp(mn, "ldrsw") == 0 && !is_reg_64(o0->reg)) {
            diag_error(&ctx->diags, o0->loc, "'ldrsw' destination must be an X register");
            return false;
        }
        int64_t scaled = 0;
        if (!encode_pc_rel_branch(ctx, stmt, o1, 19, 2, R_AARCH64_LD_PREL_LO19,
                                  emit_buf != NULL, &scaled)) return false;
        uint32_t opc = (strcmp(mn, "ldrsw") == 0) ? 2u : (is_reg_64(o0->reg) ? 1u : 0u);
        word = (opc << 30) | (0x18u << 24) | (((uint32_t)scaled & 0x7FFFFu) << 5) | o0->reg.num;
        goto emit;
    }

    /* Single-register Load/Store */
    {
        static const struct {
            const char *name;
            uint32_t size; /* 0=1B, 1=2B, 2=4B, 3=8B, 9=from Rt */
            uint32_t opc;  /* 0=str, 1=ldr, 2=ldrs64, 3=ldrs32, 9=signed from Rt */
            bool unscaled_only;
        } ls_tbl[] = {
            { "strb",  0, 0, false }, { "ldrb",  0, 1, false }, { "ldrsb", 0, 9, false },
            { "strh",  1, 0, false }, { "ldrh",  1, 1, false }, { "ldrsh", 1, 9, false },
            { "str",   9, 0, false }, { "ldr",   9, 1, false }, { "ldrsw", 2, 2, false },
            { "sturb", 0, 0, true  }, { "ldurb", 0, 1, true  }, { "ldursb",0, 9, true  },
            { "sturh", 1, 0, true  }, { "ldurh", 1, 1, true  }, { "ldursh",1, 9, true  },
            { "stur",  9, 0, true  }, { "ldur",  9, 1, true  }, { "ldursw",2, 2, true  },
        };
        for (size_t i = 0; i < sizeof(ls_tbl) / sizeof(ls_tbl[0]); i++) {
            if (strcmp(mn, ls_tbl[i].name) == 0 && nops == 2 &&
                o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) && o1->kind == A64_OP_MEM) {
                bool r64 = is_reg_64(o0->reg);
                uint32_t sz = (ls_tbl[i].size == 9) ? (r64 ? 3u : 2u) : ls_tbl[i].size;
                uint32_t opc = (ls_tbl[i].opc == 9) ? (r64 ? 2u : 3u) : ls_tbl[i].opc;
                if (ls_tbl[i].size <= 1 && ls_tbl[i].opc <= 1 && r64) {
                    diag_error(&ctx->diags, o0->loc, "'%s' requires a W register", mn);
                    return false;
                }
                if (ls_tbl[i].size == 2 && ls_tbl[i].opc == 2 && !r64) {
                    diag_error(&ctx->diags, o0->loc, "'%s' requires an X register", mn);
                    return false;
                }
                uint32_t rn = o1->base.num;
                uint32_t rt = o0->reg.num;
                if (o1->mem_mode == A64_MEM_REG) {
                    if (ls_tbl[i].unscaled_only) goto unsupported;
                    uint32_t opt = is_reg_64(o1->index) ? 3u : 2u; /* lsl/uxtx vs uxtw */
                    uint32_t S = 0;
                    if (o1->mem_mod != A64_SHIFT_NONE) {
                        if (o1->mem_mod == A64_SHIFT_LSL) {
                            if (!is_reg_64(o1->index)) {
                                diag_error(&ctx->diags, o1->loc, "'lsl' in memory operand requires X index register");
                                return false;
                            }
                            opt = 3;
                        } else {
                            int ec = mod_to_ext_code(o1->mem_mod);
                            if (ec != 2 && ec != 3 && ec != 6 && ec != 7) {
                                diag_error(&ctx->diags, o1->loc, "invalid extend in memory operand (expected uxtw/sxtw/sxtx/lsl)");
                                return false;
                            }
                            opt = (uint32_t)ec;
                        }
                        if (o1->mem_mod_amt) {
                            EvalResult ma;
                            if (!eval_op_imm(ctx, stmt, o1->mem_mod_amt, false, &ma)) return false;
                            if (i128_eq(ma.val, i128_from_i64(0))) S = 0;
                            else if (i128_eq(ma.val, i128_from_i64((int64_t)sz))) S = 1;
                            else {
                                diag_error(&ctx->diags, o1->loc, "memory index shift must be 0 or %u", sz);
                                return false;
                            }
                        }
                    }
                    word = (sz << 30) | (0x38u << 24) | (opc << 22) | (1u << 21) |
                           (o1->index.num << 16) | (opt << 13) | (S << 12) | (2u << 10) | (rn << 5) | rt;
                    goto emit;
                }
                int64_t off = 0;
                if (o1->offset) {
                    EvalResult ev;
                    if (!eval_op_imm(ctx, stmt, o1->offset, false, &ev)) return false;
                    if (ev.reloc_op != RELOC_OP_NONE) {
                        if (ctx->output_format != FMT_ELF64_OBJ) {
                            diag_error(&ctx->diags, o1->loc, "relocation operators require '--format elf64-obj'");
                            return false;
                        }
                        if (o1->mem_mode != A64_MEM_OFFSET || ls_tbl[i].unscaled_only) {
                            diag_error(&ctx->diags, o1->loc,
                                       "relocation operator in '%s' requires unsigned offset addressing [Xn, <op>(sym)]", mn);
                            return false;
                        }
                        if (ev.reloc_sym_idx < 0 || !i128_fits_i64(ev.reloc_addend)) {
                            diag_error(&ctx->diags, o1->loc, "relocation operator requires a symbol with 64-bit signed addend");
                            return false;
                        }
                        uint32_t rtype = 0;
                        if (ev.reloc_op == RELOC_OP_LO12) {
                            rtype = (sz == 0) ? R_AARCH64_LDST8_ABS_LO12_NC :
                                    (sz == 1) ? R_AARCH64_LDST16_ABS_LO12_NC :
                                    (sz == 2) ? R_AARCH64_LDST32_ABS_LO12_NC :
                                                R_AARCH64_LDST64_ABS_LO12_NC;
                        } else if (ev.reloc_op == RELOC_OP_GOT_LO12) {
                            if (sz != 3 || opc != 1) {
                                diag_error(&ctx->diags, o1->loc,
                                           "'got_lo12()' is only valid with 64-bit 'ldr Xt, [Xn, got_lo12(sym)]'");
                                return false;
                            }
                            rtype = R_AARCH64_LD64_GOT_LO12_NC;
                        } else {
                            diag_error(&ctx->diags, o1->loc,
                                       "invalid relocation operator for '%s' memory offset (expected lo12() or got_lo12())", mn);
                            return false;
                        }
                        if (emit_buf) {
                            asm_emit_obj_reloc(ctx, stmt->offset, rtype, ev.reloc_sym_idx,
                                               i128_to_i64(ev.reloc_addend));
                        }
                        word = (sz << 30) | (0x39u << 24) | (opc << 22) | (rn << 5) | rt;
                        goto emit;
                    }
                    if (ev.reloc_sym_idx >= 0) {
                        diag_error(&ctx->diags, o1->loc,
                                   "relocatable symbol in '%s' memory offset requires explicit 'lo12()' or 'got_lo12()'", mn);
                        return false;
                    }
                    if (!i128_fits_i64(ev.val)) {
                        diag_error(&ctx->diags, o1->loc, "memory offset out of range");
                        return false;
                    }
                    off = i128_to_i64(ev.val);
                }
                if (o1->mem_mode == A64_MEM_PRE || o1->mem_mode == A64_MEM_POST) {
                    if (ls_tbl[i].unscaled_only) goto unsupported;
                    if (off < -256 || off > 255) {
                        diag_error(&ctx->diags, o1->loc, "pre/post-index offset %lld out of range [-256, 255]", (long long)off);
                        return false;
                    }
                    uint32_t mode = (o1->mem_mode == A64_MEM_PRE) ? 3u : 1u;
                    word = (sz << 30) | (0x38u << 24) | (opc << 22) |
                           (((uint32_t)off & 0x1FFu) << 12) | (mode << 10) | (rn << 5) | rt;
                    goto emit;
                }
                /* Offset mode */
                uint32_t scale = 1u << sz;
                if (!ls_tbl[i].unscaled_only && off >= 0 && ((uint64_t)off % scale) == 0 &&
                    ((uint64_t)off / scale) <= 4095) {
                    uint32_t imm12 = (uint32_t)((uint64_t)off / scale);
                    word = (sz << 30) | (0x39u << 24) | (opc << 22) | (imm12 << 10) | (rn << 5) | rt;
                    goto emit;
                }
                if (off >= -256 && off <= 255) {
                    /* Unscaled offset (ldur/stur or auto-unscaled) */
                    word = (sz << 30) | (0x38u << 24) | (opc << 22) |
                           (((uint32_t)off & 0x1FFu) << 12) | (rn << 5) | rt;
                    goto emit;
                }
                diag_error(&ctx->diags, o1->loc,
                           "memory offset %lld not encodable for '%s'", (long long)off, mn);
                return false;
            }
        }
    }

    /* Load/Store Pair: ldp, stp, ldpsw, ldnp, stnp */
    if ((strcmp(mn, "ldp") == 0 || strcmp(mn, "stp") == 0 || strcmp(mn, "ldpsw") == 0 ||
         strcmp(mn, "ldnp") == 0 || strcmp(mn, "stnp") == 0) && nops == 3 &&
        o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) &&
        is_reg_64(o0->reg) == is_reg_64(o1->reg) && o2->kind == A64_OP_MEM &&
        o2->mem_mode != A64_MEM_REG) {
        bool is_load = (mn[0] == 'l');
        bool is_nt = (strcmp(mn, "ldnp") == 0 || strcmp(mn, "stnp") == 0);
        bool is_sw = (strcmp(mn, "ldpsw") == 0);
        if (is_sw && !is_reg_64(o0->reg)) {
            diag_error(&ctx->diags, o0->loc, "'ldpsw' requires X registers");
            return false;
        }
        if (is_nt && o2->mem_mode != A64_MEM_OFFSET) {
            diag_error(&ctx->diags, o2->loc, "'%s' does not support pre/post-indexing", mn);
            return false;
        }
        uint32_t opc = is_sw ? 1u : (is_reg_64(o0->reg) ? 2u : 0u);
        int64_t scale = (opc == 2) ? 8 : 4;
        int64_t off = 0;
        if (o2->offset) {
            EvalResult ev;
            if (!eval_op_imm(ctx, stmt, o2->offset, false, &ev)) return false;
            if (!i128_fits_i64(ev.val)) {
                diag_error(&ctx->diags, o2->loc, "pair offset out of range");
                return false;
            }
            off = i128_to_i64(ev.val);
        }
        if ((off % scale) != 0 || (off / scale) < -64 || (off / scale) > 63) {
            diag_error(&ctx->diags, o2->loc,
                       "'%s' offset %lld must be a multiple of %lld in [%lld, %lld]",
                       mn, (long long)off, (long long)scale,
                       (long long)(-64 * scale), (long long)(63 * scale));
            return false;
        }
        uint32_t imm7 = (uint32_t)(off / scale) & 0x7Fu;
        uint32_t mode = is_nt ? 0u : (o2->mem_mode == A64_MEM_POST) ? 1u :
                        (o2->mem_mode == A64_MEM_PRE) ? 3u : 2u;
        word = (opc << 30) | (0x28u << 24) | (mode << 23) | ((is_load ? 1u : 0u) << 22) |
               (imm7 << 15) | (o1->reg.num << 10) | (o2->base.num << 5) | o0->reg.num;
        goto emit;
    }

    /* Exclusive & Load-Acquire / Store-Release */
    if ((strcmp(mn, "ldxr") == 0 || strcmp(mn, "ldaxr") == 0 ||
         strcmp(mn, "ldar") == 0 || strcmp(mn, "stlr") == 0 ||
         strcmp(mn, "ldxrb") == 0 || strcmp(mn, "ldarb") == 0 || strcmp(mn, "stlrb") == 0 ||
         strcmp(mn, "ldxrh") == 0 || strcmp(mn, "ldarh") == 0 || strcmp(mn, "stlrh") == 0) &&
        nops == 2 && o0->kind == A64_OP_REG && is_reg_zr_gp(o0->reg) &&
        o1->kind == A64_OP_MEM && o1->mem_mode == A64_MEM_OFFSET && o1->offset == NULL) {
        size_t ml = strlen(mn);
        uint32_t sz = (mn[ml - 1] == 'b') ? 0u : (mn[ml - 1] == 'h') ? 1u : (is_reg_64(o0->reg) ? 3u : 2u);
        uint32_t o2b = (strstr(mn, "xr") == NULL) ? 1u : 0u;
        uint32_t L   = (mn[0] == 'l') ? 1u : 0u;
        uint32_t o0b = (strcmp(mn, "ldxr") == 0 || strcmp(mn, "ldxrb") == 0 || strcmp(mn, "ldxrh") == 0) ? 0u : 1u;
        word = (sz << 30) | (0x08u << 24) | (o2b << 23) | (L << 22) | (31u << 16) | (o0b << 15) |
               (31u << 10) | (o1->base.num << 5) | o0->reg.num;
        goto emit;
    }
    if ((strcmp(mn, "stxr") == 0 || strcmp(mn, "stlxr") == 0 ||
         strcmp(mn, "stxrb") == 0 || strcmp(mn, "stxrh") == 0) &&
        nops == 3 && o0->kind == A64_OP_REG && o0->reg.cls == A64_REG_W &&
        o1->kind == A64_OP_REG && is_reg_zr_gp(o1->reg) &&
        o2->kind == A64_OP_MEM && o2->mem_mode == A64_MEM_OFFSET && o2->offset == NULL) {
        size_t ml = strlen(mn);
        uint32_t sz = (mn[ml - 1] == 'b') ? 0u : (mn[ml - 1] == 'h') ? 1u : (is_reg_64(o1->reg) ? 3u : 2u);
        uint32_t o0b = (strcmp(mn, "stlxr") == 0) ? 1u : 0u;
        word = (sz << 30) | (0x08u << 24) | (o0->reg.num << 16) | (o0b << 15) |
               (31u << 10) | (o2->base.num << 5) | o1->reg.num;
        goto emit;
    }

unsupported:
    diag_error(&ctx->diags, insn->loc, "unknown or unsupported AArch64 instruction/operand form '%s'", mn);
    return false;

emit:
    if (emit_buf) bytebuf_push_u32_le(emit_buf, word);
    return true;
}
