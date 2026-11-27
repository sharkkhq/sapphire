#include "x86.h"
#include "elf64_obj.h"

#include <limits.h>
#include <stdlib.h>
#include <string.h>

/* ---- Register table ---- */

typedef struct {
    const char *name;
    X86RegClass cls;
    int num;
} X86RegEntry;

static const X86RegEntry X86_REGS[] = {
    /* 8-bit low */
    { "al",   X86_REG_GP8, 0 }, { "cl",   X86_REG_GP8, 1 },
    { "dl",   X86_REG_GP8, 2 }, { "bl",   X86_REG_GP8, 3 },
    { "spl",  X86_REG_GP8, 4 }, { "bpl",  X86_REG_GP8, 5 },
    { "sil",  X86_REG_GP8, 6 }, { "dil",  X86_REG_GP8, 7 },
    { "r8b",  X86_REG_GP8, 8 }, { "r9b",  X86_REG_GP8, 9 },
    { "r10b", X86_REG_GP8, 10}, { "r11b", X86_REG_GP8, 11},
    { "r12b", X86_REG_GP8, 12}, { "r13b", X86_REG_GP8, 13},
    { "r14b", X86_REG_GP8, 14}, { "r15b", X86_REG_GP8, 15},
    /* 8-bit high */
    { "ah",   X86_REG_GP8H, 4 }, { "ch",  X86_REG_GP8H, 5 },
    { "dh",   X86_REG_GP8H, 6 }, { "bh",  X86_REG_GP8H, 7 },
    /* 16-bit */
    { "ax",   X86_REG_GP16, 0 }, { "cx",  X86_REG_GP16, 1 },
    { "dx",   X86_REG_GP16, 2 }, { "bx",  X86_REG_GP16, 3 },
    { "sp",   X86_REG_GP16, 4 }, { "bp",  X86_REG_GP16, 5 },
    { "si",   X86_REG_GP16, 6 }, { "di",  X86_REG_GP16, 7 },
    { "r8w",  X86_REG_GP16, 8 }, { "r9w", X86_REG_GP16, 9 },
    { "r10w", X86_REG_GP16, 10}, { "r11w",X86_REG_GP16, 11},
    { "r12w", X86_REG_GP16, 12}, { "r13w",X86_REG_GP16, 13},
    { "r14w", X86_REG_GP16, 14}, { "r15w",X86_REG_GP16, 15},
    /* 32-bit */
    { "eax",  X86_REG_GP32, 0 }, { "ecx", X86_REG_GP32, 1 },
    { "edx",  X86_REG_GP32, 2 }, { "ebx", X86_REG_GP32, 3 },
    { "esp",  X86_REG_GP32, 4 }, { "ebp", X86_REG_GP32, 5 },
    { "esi",  X86_REG_GP32, 6 }, { "edi", X86_REG_GP32, 7 },
    { "r8d",  X86_REG_GP32, 8 }, { "r9d", X86_REG_GP32, 9 },
    { "r10d", X86_REG_GP32, 10}, { "r11d",X86_REG_GP32, 11},
    { "r12d", X86_REG_GP32, 12}, { "r13d",X86_REG_GP32, 13},
    { "r14d", X86_REG_GP32, 14}, { "r15d",X86_REG_GP32, 15},
    /* 64-bit */
    { "rax",  X86_REG_GP64, 0 }, { "rcx", X86_REG_GP64, 1 },
    { "rdx",  X86_REG_GP64, 2 }, { "rbx", X86_REG_GP64, 3 },
    { "rsp",  X86_REG_GP64, 4 }, { "rbp", X86_REG_GP64, 5 },
    { "rsi",  X86_REG_GP64, 6 }, { "rdi", X86_REG_GP64, 7 },
    { "r8",   X86_REG_GP64, 8 }, { "r9",  X86_REG_GP64, 9 },
    { "r10",  X86_REG_GP64, 10}, { "r11", X86_REG_GP64, 11},
    { "r12",  X86_REG_GP64, 12}, { "r13", X86_REG_GP64, 13},
    { "r14",  X86_REG_GP64, 14}, { "r15", X86_REG_GP64, 15},
    /* Segment */
    { "es", X86_REG_SEG, 0 }, { "cs", X86_REG_SEG, 1 },
    { "ss", X86_REG_SEG, 2 }, { "ds", X86_REG_SEG, 3 },
    { "fs", X86_REG_SEG, 4 }, { "gs", X86_REG_SEG, 5 },
    /* Control / Debug */
    { "cr0", X86_REG_CR, 0 }, { "cr2", X86_REG_CR, 2 },
    { "cr3", X86_REG_CR, 3 }, { "cr4", X86_REG_CR, 4 },
    { "cr8", X86_REG_CR, 8 },
    { "dr0", X86_REG_DR, 0 }, { "dr1", X86_REG_DR, 1 },
    { "dr2", X86_REG_DR, 2 }, { "dr3", X86_REG_DR, 3 },
    { "dr6", X86_REG_DR, 6 }, { "dr7", X86_REG_DR, 7 },
    /* XMM */
    { "xmm0",  X86_REG_XMM, 0 }, { "xmm1",  X86_REG_XMM, 1 },
    { "xmm2",  X86_REG_XMM, 2 }, { "xmm3",  X86_REG_XMM, 3 },
    { "xmm4",  X86_REG_XMM, 4 }, { "xmm5",  X86_REG_XMM, 5 },
    { "xmm6",  X86_REG_XMM, 6 }, { "xmm7",  X86_REG_XMM, 7 },
    { "xmm8",  X86_REG_XMM, 8 }, { "xmm9",  X86_REG_XMM, 9 },
    { "xmm10", X86_REG_XMM, 10}, { "xmm11", X86_REG_XMM, 11},
    { "xmm12", X86_REG_XMM, 12}, { "xmm13", X86_REG_XMM, 13},
    { "xmm14", X86_REG_XMM, 14}, { "xmm15", X86_REG_XMM, 15},
    /* YMM */
    { "ymm0",  X86_REG_YMM, 0 }, { "ymm1",  X86_REG_YMM, 1 },
    { "ymm2",  X86_REG_YMM, 2 }, { "ymm3",  X86_REG_YMM, 3 },
    { "ymm4",  X86_REG_YMM, 4 }, { "ymm5",  X86_REG_YMM, 5 },
    { "ymm6",  X86_REG_YMM, 6 }, { "ymm7",  X86_REG_YMM, 7 },
    { "ymm8",  X86_REG_YMM, 8 }, { "ymm9",  X86_REG_YMM, 9 },
    { "ymm10", X86_REG_YMM, 10}, { "ymm11", X86_REG_YMM, 11},
    { "ymm12", X86_REG_YMM, 12}, { "ymm13", X86_REG_YMM, 13},
    { "ymm14", X86_REG_YMM, 14}, { "ymm15", X86_REG_YMM, 15},
    /* Instruction pointer */
    { "rip", X86_REG_RIP, 0 }, { "eip", X86_REG_RIP, 1 },
};

bool x86_parse_reg(const char *name, X86Reg *out) {
    for (size_t i = 0; i < sizeof(X86_REGS) / sizeof(X86_REGS[0]); i++) {
        if (ascii_strcasecmp(name, X86_REGS[i].name) == 0) {
            if (out) {
                out->cls = X86_REGS[i].cls;
                out->num = X86_REGS[i].num;
            }
            return true;
        }
    }
    return false;
}

bool x86_is_reserved_reg(const char *name) {
    return x86_parse_reg(name, NULL);
}

static int reg_size_bytes(X86Reg r) {
    switch (r.cls) {
    case X86_REG_GP8:
    case X86_REG_GP8H: return 1;
    case X86_REG_GP16: return 2;
    case X86_REG_GP32: return 4;
    case X86_REG_GP64: return 8;
    case X86_REG_XMM:  return 16;
    case X86_REG_YMM:  return 32;
    case X86_REG_SEG:  return 2;
    default: return 0;
    }
}

static bool reg_is_gp(X86Reg r) {
    return r.cls == X86_REG_GP8 || r.cls == X86_REG_GP8H ||
           r.cls == X86_REG_GP16 || r.cls == X86_REG_GP32 || r.cls == X86_REG_GP64;
}

static bool reg_needs_rex_always(X86Reg r) {
    if (r.cls == X86_REG_GP8 && r.num >= 4) return true; /* spl,bpl,sil,dil,r8b..r15b */
    if (r.num >= 8) return true;
    return false;
}

static bool reg_legal_in_mode(X86Reg r, int bits) {
    if (bits != 64) {
        if (r.cls == X86_REG_GP64) return false;
        if (r.cls == X86_REG_GP8 && r.num >= 4) return false; /* spl..r15b */
        if (r.cls == X86_REG_GP16 && r.num >= 8) return false;
        if (r.cls == X86_REG_GP32 && r.num >= 8) return false;
        if (r.cls == X86_REG_XMM && r.num >= 8) return false;
        if (r.cls == X86_REG_YMM && r.num >= 8) return false;
        if (r.cls == X86_REG_CR && r.num >= 8) return false;
        if (r.cls == X86_REG_RIP && r.num == 0) return false; /* rip */
    }
    return true;
}

/* ---- Instruction Parser ---- */

void x86_insn_free(X86Insn *insn) {
    if (!insn) return;
    free(insn->mnemonic);
    for (int i = 0; i < insn->op_count; i++) {
        expr_free(insn->ops[i].disp);
        expr_free(insn->ops[i].imm);
        expr_free(insn->ops[i].far_seg);
        expr_free(insn->ops[i].far_off);
    }
    free(insn);
}

static int parse_size_hint(const char *s) {
    if (ascii_strcasecmp(s, "byte") == 0) return 1;
    if (ascii_strcasecmp(s, "word") == 0) return 2;
    if (ascii_strcasecmp(s, "dword") == 0) return 4;
    if (ascii_strcasecmp(s, "qword") == 0) return 8;
    if (ascii_strcasecmp(s, "oword") == 0 || ascii_strcasecmp(s, "xmmword") == 0) return 16;
    if (ascii_strcasecmp(s, "ymmword") == 0 || ascii_strcasecmp(s, "yword") == 0) return 32;
    return 0;
}

static Expr *make_binary_expr(TokenKind op, Expr *l, Expr *r, SrcLoc loc) {
    Expr *e = xcalloc(1, sizeof(Expr));
    e->kind = EXPR_BINARY;
    e->op = op;
    e->lhs = l;
    e->rhs = r;
    e->loc = loc;
    return e;
}

static Expr *make_unary_minus(Expr *sub, SrcLoc loc) {
    Expr *e = xcalloc(1, sizeof(Expr));
    e->kind = EXPR_UNARY;
    e->op = TOK_MINUS;
    e->lhs = sub;
    e->loc = loc;
    return e;
}

/* Parse memory operand starting at '[' */
static bool parse_mem_operand(const Token *toks, size_t ntoks, size_t *pos,
                              X86Operand *op, DiagList *diags) {
    SrcLoc lbr_loc = toks[*pos].loc;
    (*pos)++; /* consume '[' */

    op->kind = X86_OP_MEM;
    op->seg_override = -1;
    op->addr_mode = X86_ADDR_MODE_AUTO;
    op->scale = 1;

    /* Optional segment override inside brackets: [es:di] */
    if (*pos + 1 < ntoks && toks[*pos].kind == TOK_IDENT && toks[*pos + 1].kind == TOK_COLON) {
        X86Reg sr;
        if (x86_parse_reg(toks[*pos].text, &sr) && sr.cls == X86_REG_SEG) {
            op->seg_override = sr.num;
            *pos += 2;
        }
    }

    /* Optional abs / rel keyword */
    if (*pos < ntoks && toks[*pos].kind == TOK_IDENT) {
        if (ascii_strcasecmp(toks[*pos].text, "abs") == 0) {
            op->addr_mode = X86_ADDR_MODE_ABS;
            (*pos)++;
        } else if (ascii_strcasecmp(toks[*pos].text, "rel") == 0) {
            op->addr_mode = X86_ADDR_MODE_REL;
            (*pos)++;
        }
    }

    if (*pos >= ntoks || toks[*pos].kind == TOK_RBRACKET) {
        diag_error(diags, lbr_loc, "empty memory operand '[]'");
        return false;
    }

    bool first = true;
    while (*pos < ntoks && toks[*pos].kind != TOK_RBRACKET &&
           toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        bool neg = false;
        SrcLoc term_loc = toks[*pos].loc;
        if (!first) {
            if (toks[*pos].kind == TOK_PLUS) {
                (*pos)++;
            } else if (toks[*pos].kind == TOK_MINUS) {
                neg = true;
                (*pos)++;
            } else {
                diag_error(diags, toks[*pos].loc,
                           "expected '+' or '-' or ']' in memory operand, found %s",
                           token_kind_name(toks[*pos].kind));
                return false;
            }
        } else {
            if (toks[*pos].kind == TOK_PLUS) {
                (*pos)++;
            } else if (toks[*pos].kind == TOK_MINUS) {
                neg = true;
                (*pos)++;
            }
        }
        first = false;

        if (*pos >= ntoks) {
            diag_error(diags, term_loc, "unexpected end of memory operand");
            return false;
        }

        /* Check for register term: reg, reg * scale, or scale * reg */
        bool is_reg_term = false;
        X86Reg reg = { X86_REG_NONE, 0 };
        int scale = 0; /* 0 means no explicit scale */

        if (toks[*pos].kind == TOK_IDENT &&
            !(*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT) &&
            x86_parse_reg(toks[*pos].text, &reg)) {
            is_reg_term = true;
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_STAR) {
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_INT ||
                    !i128_fits_i64(toks[*pos].int_val)) {
                    diag_error(diags, toks[*pos < ntoks ? *pos : ntoks - 1].loc,
                               "expected scale factor 1, 2, 4, or 8 after '*'");
                    return false;
                }
                int64_t sv = i128_to_i64(toks[*pos].int_val);
                if (sv != 1 && sv != 2 && sv != 4 && sv != 8) {
                    diag_error(diags, toks[*pos].loc,
                               "invalid index scale %lld (expected 1, 2, 4, or 8)",
                               (long long)sv);
                    return false;
                }
                scale = (int)sv;
                (*pos)++;
            }
        } else if (toks[*pos].kind == TOK_INT && *pos + 2 < ntoks &&
                   toks[*pos + 1].kind == TOK_STAR &&
                   toks[*pos + 2].kind == TOK_IDENT &&
                   !(*pos + 3 < ntoks && toks[*pos + 3].kind == TOK_DOT) &&
                   x86_parse_reg(toks[*pos + 2].text, &reg)) {
            int64_t sv = i128_fits_i64(toks[*pos].int_val) ? i128_to_i64(toks[*pos].int_val) : -1;
            if (sv != 1 && sv != 2 && sv != 4 && sv != 8) {
                diag_error(diags, toks[*pos].loc,
                           "invalid index scale (expected 1, 2, 4, or 8)");
                return false;
            }
            scale = (int)sv;
            is_reg_term = true;
            *pos += 3;
        }

        if (is_reg_term) {
            if (neg) {
                diag_error(diags, term_loc, "register cannot be subtracted in memory operand");
                return false;
            }
            if (reg.cls != X86_REG_GP16 && reg.cls != X86_REG_GP32 &&
                reg.cls != X86_REG_GP64 && reg.cls != X86_REG_RIP) {
                diag_error(diags, term_loc, "invalid register in memory address");
                return false;
            }
            if (scale != 0) {
                if (op->index.cls != X86_REG_NONE) {
                    diag_error(diags, term_loc, "memory operand cannot have two index registers");
                    return false;
                }
                op->index = reg;
                op->scale = scale;
            } else if (op->base.cls == X86_REG_NONE) {
                op->base = reg;
            } else if (op->index.cls == X86_REG_NONE) {
                op->index = reg;
                op->scale = 1;
            } else {
                diag_error(diags, term_loc, "too many registers in memory operand");
                return false;
            }
            continue;
        }

        /* Displacement expression term: parse up to next top-level '+' / '-' / ']'?
           Wait: a displacement could be `(a + b)` or `foo + 4`! Since our loop splits on '+' and '-',
           parse a single term at higher precedence than +/- OR parse full sub-expression up to next
           register! Actually even better: parse up to `+`/`-` unless inside parentheses — wait:
           `[foo + bar]` -> term 1 = `foo`, term 2 = `bar`, accumulated as `foo + bar`!
           What about `[foo << 2 + rbx]`? Wait: `<<` has LOWER precedence than `+` in the spec!
           If we parse a single multiplicative/unary/primary term when followed by `+`/`-` register,
           or parse full expression when no register remains inside `[...]`: let's check if any
           register appears at top level before `]`! */
        bool reg_ahead = false;
        int paren_depth = 0;
        for (size_t k = *pos; k < ntoks && toks[k].kind != TOK_RBRACKET &&
             toks[k].kind != TOK_NEWLINE && toks[k].kind != TOK_EOF; k++) {
            if (toks[k].kind == TOK_LPAREN) paren_depth++;
            else if (toks[k].kind == TOK_RPAREN && paren_depth > 0) paren_depth--;
            else if (paren_depth == 0 && toks[k].kind == TOK_IDENT &&
                     !(k + 1 < ntoks && toks[k + 1].kind == TOK_DOT) &&
                     x86_parse_reg(toks[k].text, NULL)) {
                reg_ahead = true;
                break;
            }
        }

        Expr *term = NULL;
        if (!reg_ahead) {
            /* No registers remain before ']', so parse the entire remaining expression with full precedence! */
            term = expr_parse(toks, ntoks, pos, diags);
        } else {
            /* Parse tokens up to the next top-level '+' or '-' before the register */
            size_t end = *pos;
            int pd = 0;
            while (end < ntoks && toks[end].kind != TOK_RBRACKET &&
                   toks[end].kind != TOK_NEWLINE && toks[end].kind != TOK_EOF) {
                if (toks[end].kind == TOK_LPAREN) pd++;
                else if (toks[end].kind == TOK_RPAREN && pd > 0) pd--;
                else if (pd == 0 && (toks[end].kind == TOK_PLUS || toks[end].kind == TOK_MINUS)) {
                    break;
                }
                end++;
            }
            size_t sub_pos = *pos;
            term = expr_parse(toks, end, &sub_pos, diags);
            if (term && sub_pos != end) {
                diag_error(diags, toks[sub_pos].loc, "unexpected token in memory displacement");
                expr_free(term);
                return false;
            }
            *pos = sub_pos;
        }

        if (!term) return false;
        if (neg) {
            if (op->disp) {
                op->disp = make_binary_expr(TOK_MINUS, op->disp, term, term_loc);
            } else {
                op->disp = make_unary_minus(term, term_loc);
            }
        } else {
            if (op->disp) {
                op->disp = make_binary_expr(TOK_PLUS, op->disp, term, term_loc);
            } else {
                op->disp = term;
            }
        }
    }

    if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
        diag_error(diags, lbr_loc, "expected ']' to close memory operand");
        return false;
    }
    (*pos)++; /* consume ']' */
    return true;
}

static bool parse_operand(const Token *toks, size_t ntoks, size_t *pos,
                          X86Operand *op, DiagList *diags) {
    memset(op, 0, sizeof(*op));
    op->seg_override = -1;
    op->loc = toks[*pos].loc;

    /* Optional branch hint: short / near */
    if (*pos < ntoks && toks[*pos].kind == TOK_IDENT) {
        if (ascii_strcasecmp(toks[*pos].text, "short") == 0) {
            op->br_hint = X86_BR_SHORT;
            (*pos)++;
        } else if (ascii_strcasecmp(toks[*pos].text, "near") == 0) {
            op->br_hint = X86_BR_NEAR;
            (*pos)++;
        }
    }

    /* Optional size hint: byte / word / dword / qword / oword / xmmword */
    if (*pos < ntoks && toks[*pos].kind == TOK_IDENT) {
        int sh = parse_size_hint(toks[*pos].text);
        if (sh > 0) {
            op->size_hint = sh;
            (*pos)++;
            /* Also tolerate optional 'ptr' if written? Spec doesn't use ptr, don't require it */
            if (*pos < ntoks && toks[*pos].kind == TOK_IDENT &&
                ascii_strcasecmp(toks[*pos].text, "ptr") == 0) {
                (*pos)++;
            }
        }
    }

    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF ||
        toks[*pos].kind == TOK_COMMA) {
        diag_error(diags, op->loc, "expected operand");
        return false;
    }

    /* Optional segment prefix outside brackets: es:[di] */
    int ext_seg = -1;
    if (*pos + 2 < ntoks && toks[*pos].kind == TOK_IDENT &&
        toks[*pos + 1].kind == TOK_COLON && toks[*pos + 2].kind == TOK_LBRACKET) {
        X86Reg sr;
        if (x86_parse_reg(toks[*pos].text, &sr) && sr.cls == X86_REG_SEG) {
            ext_seg = sr.num;
            *pos += 2;
        }
    }

    /* Memory operand */
    if (toks[*pos].kind == TOK_LBRACKET) {
        if (!parse_mem_operand(toks, ntoks, pos, op, diags)) return false;
        if (ext_seg >= 0) {
            if (op->seg_override >= 0) {
                diag_error(diags, op->loc, "duplicate segment override on memory operand");
                return false;
            }
            op->seg_override = ext_seg;
        }
        return true;
    }

    /* Register operand (only if NOT followed by '.' or operator) */
    if (toks[*pos].kind == TOK_IDENT &&
        !(*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT)) {
        X86Reg r;
        if (x86_parse_reg(toks[*pos].text, &r)) {
            if (op->size_hint != 0) {
                diag_error(diags, op->loc, "size specifier cannot precede register '%s'", toks[*pos].text);
                return false;
            }
            op->kind = X86_OP_REG;
            op->reg = r;
            (*pos)++;
            return true;
        }
    }

    /* Immediate or far pointer (selector:offset) */
    Expr *e1 = expr_parse(toks, ntoks, pos, diags);
    if (!e1) return false;
    if (*pos < ntoks && toks[*pos].kind == TOK_COLON) {
        (*pos)++;
        Expr *e2 = expr_parse(toks, ntoks, pos, diags);
        if (!e2) { expr_free(e1); return false; }
        op->kind = X86_OP_FAR_PTR;
        op->far_seg = e1;
        op->far_off = e2;
        return true;
    }
    op->kind = X86_OP_IMM;
    op->imm = e1;
    return true;
}

X86Insn *x86_parse_insn(const Token *toks, size_t ntoks, size_t *pos,
                        int bits, DiagList *diags) {
    (void)bits;
    X86Insn *insn = xcalloc(1, sizeof(X86Insn));
    insn->loc = toks[*pos].loc;

    /* Consume leading architectural prefixes: lock, rep/repe/repz/repne/repnz, a16/a32/a64, o16/o32/o64 */
    while (*pos < ntoks && toks[*pos].kind == TOK_IDENT) {
        const char *w = toks[*pos].text;
        if (ascii_strcasecmp(w, "lock") == 0) {
            insn->pfx_lock = true;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "rep") == 0 || ascii_strcasecmp(w, "repe") == 0 ||
                   ascii_strcasecmp(w, "repz") == 0) {
            insn->pfx_rep = 1;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "repne") == 0 || ascii_strcasecmp(w, "repnz") == 0) {
            insn->pfx_rep = 2;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "a16") == 0) {
            insn->pfx_asize = 16;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "a32") == 0) {
            insn->pfx_asize = 32;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "a64") == 0) {
            insn->pfx_asize = 64;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "o16") == 0) {
            insn->pfx_osize = 16;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "o32") == 0) {
            insn->pfx_osize = 32;
            (*pos)++;
        } else if (ascii_strcasecmp(w, "o64") == 0) {
            insn->pfx_osize = 64;
            (*pos)++;
        } else {
            break;
        }
    }

    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(diags, insn->loc, "expected instruction mnemonic after prefix");
        x86_insn_free(insn);
        return NULL;
    }

    /* Copy lowercased mnemonic */
    size_t mlen = strlen(toks[*pos].text);
    insn->mnemonic = xmalloc(mlen + 1);
    for (size_t i = 0; i < mlen; i++) {
        insn->mnemonic[i] = (char)ascii_tolower((unsigned char)toks[*pos].text[i]);
    }
    insn->mnemonic[mlen] = '\0';
    (*pos)++;

    /* Parse comma-separated operands */
    if (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        for (;;) {
            if (insn->op_count >= 4) {
                diag_error(diags, toks[*pos].loc, "too many operands for instruction '%s'",
                           insn->mnemonic);
                x86_insn_free(insn);
                return NULL;
            }
            if (!parse_operand(toks, ntoks, pos, &insn->ops[insn->op_count], diags)) {
                x86_insn_free(insn);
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

/* ---- Encoding Engine ---- */

typedef struct {
    uint8_t bytes[16];
    int len;
    bool valid;
    bool has_reloc;
    int reloc_byte_off;
    uint32_t reloc_type;
    int reloc_sym_idx;
    int64_t reloc_addend;
} X86Cand;

static void cand_init(X86Cand *c) {
    memset(c, 0, sizeof(*c));
}

static void cand_push(X86Cand *c, uint8_t b) {
    if (c->len < 16) c->bytes[c->len++] = b;
}

static void cand_push_u16(X86Cand *c, uint16_t v) {
    cand_push(c, (uint8_t)(v & 0xffu));
    cand_push(c, (uint8_t)((v >> 8) & 0xffu));
}

static void cand_push_u32(X86Cand *c, uint32_t v) {
    cand_push(c, (uint8_t)(v & 0xffu));
    cand_push(c, (uint8_t)((v >> 8) & 0xffu));
    cand_push(c, (uint8_t)((v >> 16) & 0xffu));
    cand_push(c, (uint8_t)((v >> 24) & 0xffu));
}

static void cand_push_u64(X86Cand *c, uint64_t v) {
    for (int i = 0; i < 8; i++) cand_push(c, (uint8_t)((v >> (i * 8)) & 0xffu));
}

/* Shortest legal encoding; break equal-length ties by lexicographic byte order */
static void cand_consider(X86Cand *best, const X86Cand *cand) {
    if (!cand->valid) return;
    if (!best->valid || cand->len < best->len ||
        (cand->len == best->len && memcmp(cand->bytes, best->bytes, (size_t)cand->len) < 0)) {
        *best = *cand;
    }
}

static uint8_t seg_prefix_byte(int seg) {
    static const uint8_t tbl[6] = { 0x26, 0x2e, 0x36, 0x3e, 0x64, 0x65 };
    return (seg >= 0 && seg < 6) ? tbl[seg] : 0;
}

/* Resolved memory operand ready for ModRM/SIB emission */
typedef struct {
    bool valid;
    int asize; /* 16, 32, or 64 */
    int seg_override;
    bool is_rip_rel;
    bool need_sib;
    uint8_t modrm_mod;
    uint8_t modrm_rm;
    uint8_t sib;
    int disp_bytes; /* 0, 1, 2, or 4 */
    uint32_t disp_u32;
    uint64_t rip_target;
    bool rex_b;
    bool rex_x;
    bool is_disp_only_abs;
    EvalResult raw_disp;
    bool has_raw_disp;
    bool has_reloc;
    uint32_t reloc_type;
    int reloc_sym_idx;
    int64_t reloc_addend;
    bool reloc_is_pcrel;
} EncMem;

static bool resolve_mem(AsmContext *ctx, const Stmt *stmt, const X86Insn *insn,
                        const X86Operand *op, bool allow_unresolved, bool report_errors,
                        EncMem *out) {
    memset(out, 0, sizeof(*out));
    out->seg_override = op->seg_override;

    int mode_bits = stmt->bits;
    int asize = insn->pfx_asize ? insn->pfx_asize : mode_bits;

    /* Validate prefix asize legality */
    if (insn->pfx_asize) {
        if (mode_bits == 64 && insn->pfx_asize == 16) {
            if (report_errors) diag_error(&ctx->diags, insn->loc, "'a16' prefix is illegal in 64-bit mode");
            return false;
        }
        if (mode_bits != 64 && insn->pfx_asize == 64) {
            if (report_errors) diag_error(&ctx->diags, insn->loc, "'a64' prefix is only legal in 64-bit mode");
            return false;
        }
    }

    /* Determine address size from registers if present */
    int reg_asize = 0;
    X86Reg b = op->base;
    X86Reg idx = op->index;
    if (b.cls != X86_REG_NONE) {
        if (!reg_legal_in_mode(b, mode_bits)) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "base register illegal in %d-bit mode", mode_bits);
            return false;
        }
        if (b.cls == X86_REG_GP16) reg_asize = 16;
        else if (b.cls == X86_REG_GP32) reg_asize = 32;
        else if (b.cls == X86_REG_GP64 || (b.cls == X86_REG_RIP && b.num == 0)) reg_asize = 64;
        else if (b.cls == X86_REG_RIP && b.num == 1) reg_asize = 32;
    }
    if (idx.cls != X86_REG_NONE) {
        if (!reg_legal_in_mode(idx, mode_bits)) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "index register illegal in %d-bit mode", mode_bits);
            return false;
        }
        int ia = (idx.cls == X86_REG_GP16) ? 16 : (idx.cls == X86_REG_GP32) ? 32 :
                 (idx.cls == X86_REG_GP64) ? 64 : 0;
        if (ia == 0) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "invalid index register in memory operand");
            return false;
        }
        if (reg_asize && reg_asize != ia) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "mixed register widths in memory operand");
            return false;
        }
        reg_asize = ia;
    }

    if (reg_asize) {
        if (insn->pfx_asize && insn->pfx_asize != reg_asize) {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "address-size prefix a%d conflicts with %d-bit addressing registers",
                           insn->pfx_asize, reg_asize);
            }
            return false;
        }
        asize = reg_asize;
    }

    if (mode_bits == 64 && asize == 16) {
        if (report_errors) diag_error(&ctx->diags, op->loc, "16-bit addressing is illegal in 64-bit mode");
        return false;
    }
    if (mode_bits != 64 && asize == 64) {
        if (report_errors) diag_error(&ctx->diags, op->loc, "64-bit addressing is only legal in 64-bit mode");
        return false;
    }
    out->asize = asize;

    /* Evaluate displacement if present */
    EvalResult disp = { i128_from_i64(0), VAL_INT, false, -1, -1, i128_from_i64(0), RELOC_OP_NONE };
    bool has_disp = (op->disp != NULL);
    bool disp_unres = false;
    if (has_disp) {
        uint64_t dollar = ctx->org + stmt->offset;
        if (!asm_eval_expr(ctx, op->disp, stmt->module_idx, stmt->scope_label_idx,
                           dollar, allow_unresolved, &disp_unres, &disp)) {
            return false;
        }
        out->raw_disp = disp;
        out->has_raw_disp = true;
    }

    /* Validate explicit relocation operators in memory displacement */
    if (has_disp && disp.reloc_op != RELOC_OP_NONE) {
        if (ctx->output_format != FMT_ELF64_OBJ || mode_bits != 64) {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "relocation operators require 64-bit '--format elf64-obj'");
            }
            return false;
        }
        if (disp.reloc_sym_idx < 0 || !i128_fits_i64(disp.reloc_addend)) {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc, "relocation operator requires a symbol with 64-bit signed addend");
            }
            return false;
        }
        if (disp.reloc_op == RELOC_OP_GOTPCREL) {
            if (b.cls != X86_REG_NONE || idx.cls != X86_REG_NONE || op->addr_mode == X86_ADDR_MODE_ABS) {
                if (report_errors) {
                    diag_error(&ctx->diags, op->loc,
                               "'gotpcrel()' requires RIP-relative addressing '[rel gotpcrel(sym)]'");
                }
                return false;
            }
            out->is_rip_rel = true;
            out->modrm_mod = 0;
            out->modrm_rm = 5;
            out->disp_bytes = 4;
            out->has_reloc = true;
            out->reloc_type = R_X86_64_GOTPCREL;
            out->reloc_sym_idx = disp.reloc_sym_idx;
            out->reloc_addend = i128_to_i64(disp.reloc_addend);
            out->reloc_is_pcrel = true;
            out->valid = true;
            return true;
        } else if (disp.reloc_op == RELOC_OP_TPOFF) {
            if (op->addr_mode == X86_ADDR_MODE_REL || b.cls == X86_REG_RIP) {
                if (report_errors) {
                    diag_error(&ctx->diags, op->loc, "'tpoff()' cannot be combined with RIP-relative addressing");
                }
                return false;
            }
            out->has_reloc = true;
            out->reloc_type = R_X86_64_TPOFF32;
            out->reloc_sym_idx = disp.reloc_sym_idx;
            out->reloc_addend = i128_to_i64(disp.reloc_addend);
            out->reloc_is_pcrel = false;
            disp.val = i128_from_i64(0);
            disp.label_dep = true;
        } else {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "relocation operator is not valid in x86-64 memory operand (expected gotpcrel() or tpoff())");
            }
            return false;
        }
    }

    /* Explicit [rip + disp] */
    if (b.cls == X86_REG_RIP) {
        if (mode_bits != 64 || b.num != 0) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "RIP-relative addressing is only valid in 64-bit mode");
            return false;
        }
        if (idx.cls != X86_REG_NONE) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "RIP cannot be combined with an index register");
            return false;
        }
        /* [rip + disp] where disp is raw signed 32-bit offset from end of instruction */
        if (!disp_unres && !i128_fits_signed(disp.val, 32)) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "RIP displacement out of signed 32-bit range");
            return false;
        }
        out->modrm_mod = 0;
        out->modrm_rm = 5;
        out->disp_bytes = 4;
        out->disp_u32 = (uint32_t)i128_to_i64(disp.val);
        out->valid = true;
        return true;
    }

    /* Check [rel ...] and [abs ...] and 64-bit image address rules */
    if (op->addr_mode == X86_ADDR_MODE_REL) {
        if (mode_bits != 64) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "'rel' addressing is only valid in 64-bit mode");
            return false;
        }
        if (b.cls != X86_REG_NONE || idx.cls != X86_REG_NONE) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "'rel' addressing cannot be combined with base or index registers");
            return false;
        }
        out->is_rip_rel = true;
        out->rip_target = i128_to_u64(disp.val);
        out->modrm_mod = 0;
        out->modrm_rm = 5;
        out->disp_bytes = 4;
        if (asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, disp.reloc_sym_idx, true)) {
            if (!i128_fits_i64(disp.reloc_addend)) {
                if (report_errors) diag_error(&ctx->diags, op->loc, "relocation addend out of signed 64-bit range");
                return false;
            }
            out->has_reloc = true;
            out->reloc_type = R_X86_64_PC32;
            out->reloc_sym_idx = disp.reloc_sym_idx;
            out->reloc_addend = i128_to_i64(disp.reloc_addend);
            out->reloc_is_pcrel = true;
        }
        out->valid = true;
        return true;
    }

    if (mode_bits == 64 && has_disp && disp.kind == VAL_ADDR &&
        op->addr_mode == X86_ADDR_MODE_AUTO && disp.reloc_op != RELOC_OP_TPOFF) {
        if (b.cls == X86_REG_NONE && idx.cls == X86_REG_NONE) {
            /* Default to RIP-relative in 64-bit mode for image address */
            out->is_rip_rel = true;
            out->rip_target = i128_to_u64(disp.val);
            out->modrm_mod = 0;
            out->modrm_rm = 5;
            out->disp_bytes = 4;
            if (asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, disp.reloc_sym_idx, true)) {
                if (!i128_fits_i64(disp.reloc_addend)) {
                    if (report_errors) diag_error(&ctx->diags, op->loc, "relocation addend out of signed 64-bit range");
                    return false;
                }
                out->has_reloc = true;
                out->reloc_type = R_X86_64_PC32;
                out->reloc_sym_idx = disp.reloc_sym_idx;
                out->reloc_addend = i128_to_i64(disp.reloc_addend);
                out->reloc_is_pcrel = true;
            }
            out->valid = true;
            return true;
        } else {
            /* Spec: [item + rbx] in 64-bit mode is an error! */
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "cannot combine image address with base/index register in 64-bit mode (use 'lea' or '[abs ...]')");
            }
            return false;
        }
    }

    /* 16-bit addressing */
    if (asize == 16) {
        if (op->scale != 1 && idx.cls != X86_REG_NONE) {
            if (report_errors) diag_error(&ctx->diags, op->loc, "16-bit addressing does not support index scaling");
            return false;
        }
        if (b.cls == X86_REG_NONE && idx.cls == X86_REG_NONE) {
            if (!disp_unres && !i128_fits_data_width(disp.val, 16)) {
                char vbuf[64];
                i128_format(disp.val, vbuf, sizeof(vbuf));
                if (report_errors) {
                    diag_error(&ctx->diags, op->loc,
                               "16-bit memory address %s out of range [-32768, 65535]", vbuf);
                }
                return false;
            }
            out->is_disp_only_abs = true;
            out->modrm_mod = 0;
            out->modrm_rm = 6;
            out->disp_bytes = 2;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffu);
            out->valid = true;
            return true;
        }

        /* Normalize base/index pair for 16-bit */
        int r1 = b.num;
        int r2 = (idx.cls != X86_REG_NONE) ? idx.num : -1;
        int rm = -1;
        if (r2 == -1) {
            if (r1 == 6) rm = 4;      /* [si] */
            else if (r1 == 7) rm = 5; /* [di] */
            else if (r1 == 5) rm = 6; /* [bp] */
            else if (r1 == 3) rm = 7; /* [bx] */
        } else {
            if ((r1 == 3 && r2 == 6) || (r1 == 6 && r2 == 3)) rm = 0;      /* bx+si */
            else if ((r1 == 3 && r2 == 7) || (r1 == 7 && r2 == 3)) rm = 1; /* bx+di */
            else if ((r1 == 5 && r2 == 6) || (r1 == 6 && r2 == 5)) rm = 2; /* bp+si */
            else if ((r1 == 5 && r2 == 7) || (r1 == 7 && r2 == 5)) rm = 3; /* bp+di */
        }
        if (rm < 0) {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "illegal 16-bit addressing register combination (only bx/bp + si/di allowed)");
            }
            return false;
        }
        out->modrm_rm = (uint8_t)rm;
        if (disp.label_dep) {
            /* Reserve widest normal field (disp16) for label-dependent register displacement */
            if (!disp_unres && !i128_fits_data_width(disp.val, 16)) {
                char vbuf[64];
                i128_format(disp.val, vbuf, sizeof(vbuf));
                if (report_errors) {
                    diag_error(&ctx->diags, op->loc,
                               "16-bit displacement %s out of range [-32768, 65535]", vbuf);
                }
                return false;
            }
            out->modrm_mod = 2;
            out->disp_bytes = 2;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffu);
        } else if (!has_disp || i128_is_zero(disp.val)) {
            if (rm == 6) {
                /* [bp] requires disp8=0 */
                out->modrm_mod = 1;
                out->disp_bytes = 1;
                out->disp_u32 = 0;
            } else {
                out->modrm_mod = 0;
                out->disp_bytes = 0;
            }
        } else if (i128_fits_signed(disp.val, 8)) {
            out->modrm_mod = 1;
            out->disp_bytes = 1;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffu);
        } else if (i128_fits_data_width(disp.val, 16)) {
            out->modrm_mod = 2;
            out->disp_bytes = 2;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffu);
        } else {
            char vbuf[64];
            i128_format(disp.val, vbuf, sizeof(vbuf));
            if (report_errors) {
                diag_error(&ctx->diags, op->loc,
                           "16-bit displacement %s out of range [-32768, 65535]", vbuf);
            }
            return false;
        }
        out->valid = true;
        return true;
    }

    /* 32-bit or 64-bit addressing */
    /* Displacement-only absolute */
    if (b.cls == X86_REG_NONE && idx.cls == X86_REG_NONE) {
        out->is_disp_only_abs = true;
        if (mode_bits == 64) {
            /* In 64-bit mode, disp32 is sign-extended (or zero-extended if a32) */
            bool fits = (asize == 32) ? i128_fits_data_width(disp.val, 32)
                                      : i128_fits_signed(disp.val, 32);
            if (!disp_unres && !fits) {
                /* Still mark valid=false; caller may try moffs64 for MOV accumulator */
                out->valid = false;
                return true;
            }
            out->modrm_mod = 0;
            out->modrm_rm = 4;
            out->need_sib = true;
            out->sib = 0x25; /* scale=0, index=4 (none), base=5 (disp32) */
            out->disp_bytes = 4;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffffffu);
            out->valid = true;
            return true;
        } else {
            if (!disp_unres && !i128_fits_data_width(disp.val, 32)) {
                char vbuf[64];
                i128_format(disp.val, vbuf, sizeof(vbuf));
                if (report_errors) {
                    diag_error(&ctx->diags, op->loc,
                               "32-bit memory address %s out of range [-2147483648, 4294967295]", vbuf);
                }
                return false;
            }
            out->modrm_mod = 0;
            out->modrm_rm = 5;
            out->disp_bytes = 4;
            out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffffffu);
            out->valid = true;
            return true;
        }
    }

    /* Check illegal index = esp/rsp (num == 4) */
    if (idx.cls != X86_REG_NONE && idx.num == 4) {
        /* If base is present and scale == 1 and base != esp/rsp, swap base and index! */
        if (b.cls != X86_REG_NONE && op->scale == 1 && b.num != 4) {
            X86Reg tmp = b; b = idx; idx = tmp;
        } else if (b.cls == X86_REG_NONE && op->scale == 1) {
            b = idx; idx.cls = X86_REG_NONE;
        } else {
            if (report_errors) {
                diag_error(&ctx->diags, op->loc, "ESP/RSP cannot be used as a scaled index register");
            }
            return false;
        }
    }

    int scale_bits = (op->scale == 1) ? 0 : (op->scale == 2) ? 1 : (op->scale == 4) ? 2 : 3;

    /* Index only (no base) */
    if (b.cls == X86_REG_NONE && idx.cls != X86_REG_NONE) {
        /* If scale == 1 and not r12/rsp, encoding as [base=idx + disp] is shorter (no SIB + disp32)! */
        if (op->scale == 1 && !disp.label_dep) {
            b = idx;
            idx.cls = X86_REG_NONE;
            goto has_base;
        }
        /* SIB with base=5, mod=00, disp32 */
        bool fits = (asize == 32 && mode_bits != 64) ? i128_fits_data_width(disp.val, 32)
                                                     : i128_fits_signed(disp.val, 32);
        if (!disp_unres && !fits) {
            char vbuf[64];
            i128_format(disp.val, vbuf, sizeof(vbuf));
            if (report_errors) {
                diag_error(&ctx->diags, op->loc, "memory displacement %s out of 32-bit range", vbuf);
            }
            return false;
        }
        out->modrm_mod = 0;
        out->modrm_rm = 4;
        out->need_sib = true;
        out->sib = (uint8_t)((scale_bits << 6) | ((idx.num & 7) << 3) | 5);
        out->rex_x = (idx.num >= 8);
        out->disp_bytes = 4;
        out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffffffu);
        out->valid = true;
        return true;
    }

has_base:
    out->rex_b = (b.num >= 8);
    if (idx.cls != X86_REG_NONE || (b.num & 7) == 4) {
        out->need_sib = true;
        out->modrm_rm = 4;
        int inum = (idx.cls != X86_REG_NONE) ? (idx.num & 7) : 4;
        out->rex_x = (idx.cls != X86_REG_NONE && idx.num >= 8);
        out->sib = (uint8_t)((scale_bits << 6) | (inum << 3) | (b.num & 7));
    } else {
        out->modrm_rm = (uint8_t)(b.num & 7);
    }

    if (disp.label_dep) {
        /* Reserve widest normal displacement field (disp32) */
        bool fits = (asize == 32 && mode_bits != 64) ? i128_fits_data_width(disp.val, 32)
                                                     : i128_fits_signed(disp.val, 32);
        if (!disp_unres && !fits) {
            char vbuf[64];
            i128_format(disp.val, vbuf, sizeof(vbuf));
            if (report_errors) {
                diag_error(&ctx->diags, op->loc, "memory displacement %s out of 32-bit range", vbuf);
            }
            return false;
        }
        out->modrm_mod = 2;
        out->disp_bytes = 4;
        out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffffffu);
    } else if (!has_disp || i128_is_zero(disp.val)) {
        if ((b.num & 7) == 5) {
            /* [rbp] / [r13] requires disp8=0 */
            out->modrm_mod = 1;
            out->disp_bytes = 1;
            out->disp_u32 = 0;
        } else {
            out->modrm_mod = 0;
            out->disp_bytes = 0;
        }
    } else if (i128_fits_signed(disp.val, 8)) {
        out->modrm_mod = 1;
        out->disp_bytes = 1;
        out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffu);
    } else {
        bool fits = (asize == 32 && mode_bits != 64) ? i128_fits_data_width(disp.val, 32)
                                                     : i128_fits_signed(disp.val, 32);
        if (!fits) {
            char vbuf[64];
            i128_format(disp.val, vbuf, sizeof(vbuf));
            if (report_errors) {
                diag_error(&ctx->diags, op->loc, "memory displacement %s out of 32-bit range", vbuf);
            }
            return false;
        }
        out->modrm_mod = 2;
        out->disp_bytes = 4;
        out->disp_u32 = (uint32_t)(i128_to_u64(disp.val) & 0xffffffffu);
    }

    out->valid = true;
    return true;
}

/* Emit prefix + opcode + ModRM + optional SIB + disp + imm into an X86Cand */
typedef struct {
    int mode_bits;
    uint64_t insn_addr;
    bool allow_unresolved;

    bool lock;
    int rep;        /* 0, 1(F3), 2(F2) */
    uint8_t mand_pfx; /* 0, 0x66, 0xF2, 0xF3 (SSE mandatory prefix) */
    int seg_override; /* -1 or 0..5 */
    bool need_66;
    bool need_67;

    bool rex_w;
    bool rex_r;
    bool rex_x;
    bool rex_b;
    bool force_rex;
    bool forbid_rex; /* true when ah/ch/dh/bh is used */

    bool use_vex;
    uint8_t vex_map;  /* 1=0F, 2=0F38, 3=0F3A */
    uint8_t vex_pp;   /* 0=none, 1=66, 2=F3, 3=F2 */
    uint8_t vex_l;    /* 0=128, 1=256 */
    uint8_t vex_w;    /* 0 or 1 */
    uint8_t vex_vvvv; /* 0..15 (un-inverted) */

    uint8_t op[3];
    int op_len;

    bool has_modrm;
    uint8_t modrm_mod;
    uint8_t modrm_reg;
    uint8_t modrm_rm;
    bool has_sib;
    uint8_t sib;
    int disp_bytes;
    uint32_t disp_u32;
    bool is_rip_rel;
    uint64_t rip_target;

    int imm_bytes; /* 0, 1, 2, 4, 8 */
    uint64_t imm_val;
    int imm2_bytes; /* for enter/far ptr */
    uint64_t imm2_val;

    bool disp_has_reloc;
    uint32_t disp_reloc_type;
    int disp_reloc_sym_idx;
    int64_t disp_reloc_addend;
    bool disp_reloc_pcrel;

    bool imm_has_reloc;
    uint32_t imm_reloc_type;
    int imm_reloc_sym_idx;
    int64_t imm_reloc_addend;
    bool imm_reloc_pcrel;
} EmitSpec;

static bool build_cand(const EmitSpec *es, X86Cand *out, bool *rip_overflow) {
    cand_init(out);
    if (rip_overflow) *rip_overflow = false;

    if (es->use_vex) {
        if (es->seg_override >= 0) cand_push(out, seg_prefix_byte(es->seg_override));
        if (es->need_67) cand_push(out, 0x67);
        uint8_t r_bit = es->rex_r ? 0u : 1u;
        uint8_t x_bit = es->rex_x ? 0u : 1u;
        uint8_t b_bit = es->rex_b ? 0u : 1u;
        uint8_t vvvv  = (uint8_t)((~es->vex_vvvv) & 0x0Fu);
        if (es->vex_map == 1 && es->vex_w == 0 && !es->rex_x && !es->rex_b) {
            cand_push(out, 0xC5);
            cand_push(out, (uint8_t)((r_bit << 7) | (vvvv << 3) | ((es->vex_l & 1u) << 2) | (es->vex_pp & 3u)));
        } else {
            cand_push(out, 0xC4);
            cand_push(out, (uint8_t)((r_bit << 7) | (x_bit << 6) | (b_bit << 5) | (es->vex_map & 0x1Fu)));
            cand_push(out, (uint8_t)(((es->vex_w & 1u) << 7) | (vvvv << 3) | ((es->vex_l & 1u) << 2) | (es->vex_pp & 3u)));
        }
    } else {
        bool need_rex = es->rex_w || es->rex_r || es->rex_x || es->rex_b || es->force_rex;
        if (need_rex && (es->mode_bits != 64 || es->forbid_rex)) {
            return false;
        }

        /* Legacy prefixes in canonical order: lock/rep, seg, 66, 67 */
        if (es->lock) cand_push(out, 0xF0);
        if (es->rep == 1) cand_push(out, 0xF3);
        else if (es->rep == 2) cand_push(out, 0xF2);
        if (es->seg_override >= 0) cand_push(out, seg_prefix_byte(es->seg_override));
        if (es->need_66 || es->mand_pfx == 0x66) cand_push(out, 0x66);
        if (es->mand_pfx == 0xF2) cand_push(out, 0xF2);
        if (es->mand_pfx == 0xF3) cand_push(out, 0xF3);
        if (es->need_67) cand_push(out, 0x67);

        if (need_rex) {
            uint8_t rex = 0x40;
            if (es->rex_w) rex |= 0x08;
            if (es->rex_r) rex |= 0x04;
            if (es->rex_x) rex |= 0x02;
            if (es->rex_b) rex |= 0x01;
            cand_push(out, rex);
        }
    }

    for (int i = 0; i < es->op_len; i++) cand_push(out, es->op[i]);

    if (es->has_modrm) {
        uint8_t modrm = (uint8_t)((es->modrm_mod << 6) | ((es->modrm_reg & 7) << 3) | (es->modrm_rm & 7));
        cand_push(out, modrm);
        if (es->has_sib) cand_push(out, es->sib);

        uint32_t d = es->disp_u32;
        if (es->disp_has_reloc) {
            d = 0;
            out->has_reloc = true;
            out->reloc_byte_off = out->len;
            out->reloc_type = es->disp_reloc_type;
            out->reloc_sym_idx = es->disp_reloc_sym_idx;
            int64_t adj = es->disp_reloc_pcrel ? -(int64_t)(es->disp_bytes + es->imm_bytes + es->imm2_bytes) : 0;
            out->reloc_addend = es->disp_reloc_addend + adj;
        } else if (es->is_rip_rel) {
            int total_len = out->len + 4 + es->imm_bytes + es->imm2_bytes;
            if (!es->allow_unresolved) {
                I128 delta = i128_sub(i128_from_u64(es->rip_target),
                                      i128_from_u64(es->insn_addr + (uint64_t)total_len));
                if (!i128_fits_signed(delta, 32)) {
                    if (rip_overflow) *rip_overflow = true;
                    return false;
                }
                d = (uint32_t)i128_to_i64(delta);
            } else {
                d = 0;
            }
        }
        if (es->disp_bytes == 1) cand_push(out, (uint8_t)d);
        else if (es->disp_bytes == 2) cand_push_u16(out, (uint16_t)d);
        else if (es->disp_bytes == 4) cand_push_u32(out, d);
    }

    uint64_t iv = es->imm_val;
    if (es->imm_has_reloc) {
        iv = 0;
        out->has_reloc = true;
        out->reloc_byte_off = out->len;
        out->reloc_type = es->imm_reloc_type;
        out->reloc_sym_idx = es->imm_reloc_sym_idx;
        int64_t adj = es->imm_reloc_pcrel ? -(int64_t)(es->imm_bytes + es->imm2_bytes) : 0;
        out->reloc_addend = es->imm_reloc_addend + adj;
    }

    if (es->imm_bytes == 1) cand_push(out, (uint8_t)iv);
    else if (es->imm_bytes == 2) cand_push_u16(out, (uint16_t)iv);
    else if (es->imm_bytes == 4) cand_push_u32(out, (uint32_t)iv);
    else if (es->imm_bytes == 8) cand_push_u64(out, iv);

    if (es->imm2_bytes == 1) cand_push(out, (uint8_t)es->imm2_val);
    else if (es->imm2_bytes == 2) cand_push_u16(out, (uint16_t)es->imm2_val);
    else if (es->imm2_bytes == 4) cand_push_u32(out, (uint32_t)es->imm2_val);

    out->valid = true;
    return true;
}

static void apply_osize(EmitSpec *es, int mode_bits, int osize_bytes, bool default64) {
    if (osize_bytes == 2) {
        if (mode_bits != 16) es->need_66 = true;
    } else if (osize_bytes == 4) {
        if (mode_bits == 16) es->need_66 = true;
    } else if (osize_bytes == 8) {
        if (!default64) es->rex_w = true;
    }
}

static void apply_rm_reg(EmitSpec *es, X86Reg r) {
    es->has_modrm = true;
    es->modrm_mod = 3;
    es->modrm_rm = (uint8_t)(r.num & 7);
    if (r.num >= 8) es->rex_b = true;
    if (reg_needs_rex_always(r)) es->force_rex = true;
    if (r.cls == X86_REG_GP8H) es->forbid_rex = true;
}

static void apply_reg_field(EmitSpec *es, X86Reg r) {
    es->modrm_reg = (uint8_t)(r.num & 7);
    if (r.num >= 8) es->rex_r = true;
    if (reg_needs_rex_always(r)) es->force_rex = true;
    if (r.cls == X86_REG_GP8H) es->forbid_rex = true;
}

static void apply_rm_mem(EmitSpec *es, const EncMem *m) {
    es->has_modrm = true;
    es->modrm_mod = m->modrm_mod;
    es->modrm_rm = m->modrm_rm;
    es->has_sib = m->need_sib;
    es->sib = m->sib;
    es->disp_bytes = m->disp_bytes;
    es->disp_u32 = m->disp_u32;
    es->is_rip_rel = m->is_rip_rel;
    es->rip_target = m->rip_target;
    es->seg_override = m->seg_override;
    es->disp_has_reloc = m->has_reloc;
    es->disp_reloc_type = m->reloc_type;
    es->disp_reloc_sym_idx = m->reloc_sym_idx;
    es->disp_reloc_addend = m->reloc_addend;
    es->disp_reloc_pcrel = m->reloc_is_pcrel;
    if (m->rex_b) es->rex_b = true;
    if (m->rex_x) es->rex_x = true;
    if (m->asize != es->mode_bits) es->need_67 = true;
}

/* Helper to check immediate fit for width W bytes */
static bool imm_fits_width(I128 v, int width_bytes, bool signed_only) {
    int bits = width_bytes * 8;
    return signed_only ? i128_fits_signed(v, bits) : i128_fits_data_width(v, bits);
}

/* Condition code lookup (returns 0..15 or -1) */
static int parse_x86_cc(const char *s) {
    static const struct { const char *n; int cc; } tbl[] = {
        { "o", 0 }, { "no", 1 },
        { "b", 2 }, { "nae", 2 }, { "c", 2 },
        { "ae", 3 }, { "nb", 3 }, { "nc", 3 },
        { "e", 4 }, { "z", 4 },
        { "ne", 5 }, { "nz", 5 },
        { "be", 6 }, { "na", 6 },
        { "a", 7 }, { "nbe", 7 },
        { "s", 8 }, { "ns", 9 },
        { "p", 10 }, { "pe", 10 },
        { "np", 11 }, { "po", 11 },
        { "l", 12 }, { "nge", 12 },
        { "ge", 13 }, { "nl", 13 },
        { "le", 14 }, { "ng", 14 },
        { "g", 15 }, { "nle", 15 },
    };
    for (size_t i = 0; i < sizeof(tbl) / sizeof(tbl[0]); i++) {
        if (strcmp(s, tbl[i].n) == 0) return tbl[i].cc;
    }
    return -1;
}

/* Check o16/o32/o64 prefix consistency with operand size */
static bool check_osize_pfx(AsmContext *ctx, const X86Insn *insn, int mode_bits,
                            int osize_bytes, bool report_errors) {
    if (!insn->pfx_osize) return true;
    if (mode_bits != 64 && insn->pfx_osize == 64) {
        if (report_errors) diag_error(&ctx->diags, insn->loc, "'o64' prefix is only legal in 64-bit mode");
        return false;
    }
    if (osize_bytes > 0 && insn->pfx_osize != osize_bytes * 8) {
        if (report_errors) {
            diag_error(&ctx->diags, insn->loc,
                       "operand-size prefix o%d conflicts with %d-bit operands",
                       insn->pfx_osize, osize_bytes * 8);
        }
        return false;
    }
    return true;
}

static bool check_asize_pfx_implicit(AsmContext *ctx, const X86Insn *insn, int mode_bits,
                                     bool report_errors, int *out_asize) {
    int a = insn->pfx_asize ? insn->pfx_asize : mode_bits;
    if (mode_bits == 64 && a == 16) {
        if (report_errors) diag_error(&ctx->diags, insn->loc, "'a16' prefix is illegal in 64-bit mode");
        return false;
    }
    if (mode_bits != 64 && a == 64) {
        if (report_errors) diag_error(&ctx->diags, insn->loc, "'a64' prefix is only legal in 64-bit mode");
        return false;
    }
    *out_asize = a;
    return true;
}

/* ---- Main x86 instruction encoder ---- */

bool x86_encode_insn(AsmContext *ctx, const Stmt *stmt, const X86Insn *insn,
                     bool relaxed_wide, bool allow_unresolved,
                     ByteBuf *emit_buf, uint64_t *out_size, bool *needs_widen) {
    if (needs_widen) *needs_widen = false;
    bool report_errors = true;
    int mode_bits = stmt->bits;
    uint64_t insn_addr = ctx->org + stmt->offset;
    const char *mn = insn->mnemonic;
    int nops = insn->op_count;
    const X86Operand *o0 = nops > 0 ? &insn->ops[0] : NULL;
    const X86Operand *o1 = nops > 1 ? &insn->ops[1] : NULL;
    const X86Operand *o2 = nops > 2 ? &insn->ops[2] : NULL;

    /* Validate all register operands for current mode */
    for (int i = 0; i < nops; i++) {
        if (insn->ops[i].kind == X86_OP_REG && !reg_legal_in_mode(insn->ops[i].reg, mode_bits)) {
            if (report_errors) {
                diag_error(&ctx->diags, insn->ops[i].loc,
                           "register illegal in %d-bit mode", mode_bits);
            }
            return false;
        }
    }

    EmitSpec base = {
        .mode_bits = mode_bits,
        .insn_addr = insn_addr,
        .allow_unresolved = allow_unresolved,
        .lock = insn->pfx_lock,
        .rep = insn->pfx_rep,
        .seg_override = -1,
    };

    X86Cand best;
    cand_init(&best);

    /* ==== 1. Zero-operand fixed instructions ==== */
    if (nops == 0) {
        /* Exact 1-byte / 2-byte / 3-byte / 4-byte fixed opcodes */
        static const struct {
            const char *name;
            uint8_t b0, b1, b2, b3;
            int len;
            int osize_req; /* 0=none, 2,4,8=width (needs 66/REX.W), -1=mode-dependent implicit */
            int mode_mask; /* bit0=16, bit1=32, bit2=64 */
            bool has_asize; /* string/xlat instructions honour a16/a32/a64 */
        } fixed_tbl[] = {
            { "nop",     0x90, 0,    0,    0, 1, 0, 7, false },
            { "pause",   0xF3, 0x90, 0,    0, 2, 0, 7, false },
            { "hlt",     0xF4, 0,    0,    0, 1, 0, 7, false },
            { "ret",     0xC3, 0,    0,    0, 1, 0, 7, false },
            { "retn",    0xC3, 0,    0,    0, 1, 0, 7, false },
            { "retf",    0xCB, 0,    0,    0, 1, -1, 7, false },
            { "leave",   0xC9, 0,    0,    0, 1, 0, 7, false },
            { "cli",     0xFA, 0,    0,    0, 1, 0, 7, false },
            { "sti",     0xFB, 0,    0,    0, 1, 0, 7, false },
            { "cld",     0xFC, 0,    0,    0, 1, 0, 7, false },
            { "std",     0xFD, 0,    0,    0, 1, 0, 7, false },
            { "clc",     0xF8, 0,    0,    0, 1, 0, 7, false },
            { "stc",     0xF9, 0,    0,    0, 1, 0, 7, false },
            { "cmc",     0xF5, 0,    0,    0, 1, 0, 7, false },
            { "int3",    0xCC, 0,    0,    0, 1, 0, 7, false },
            { "into",    0xCE, 0,    0,    0, 1, 0, 3, false },
            { "lahf",    0x9F, 0,    0,    0, 1, 0, 7, false },
            { "sahf",    0x9E, 0,    0,    0, 1, 0, 7, false },
            { "cbw",     0x98, 0,    0,    0, 1, 2, 7, false },
            { "cwde",    0x98, 0,    0,    0, 1, 4, 7, false },
            { "cdqe",    0x98, 0,    0,    0, 1, 8, 4, false },
            { "cwd",     0x99, 0,    0,    0, 1, 2, 7, false },
            { "cdq",     0x99, 0,    0,    0, 1, 4, 7, false },
            { "cqo",     0x99, 0,    0,    0, 1, 8, 4, false },
            { "pusha",   0x60, 0,    0,    0, 1, 2, 3, false },
            { "pushad",  0x60, 0,    0,    0, 1, 4, 3, false },
            { "popa",    0x61, 0,    0,    0, 1, 2, 3, false },
            { "popad",   0x61, 0,    0,    0, 1, 4, 3, false },
            { "pushf",   0x9C, 0,    0,    0, 1, -1, 7, false },
            { "pushfd",  0x9C, 0,    0,    0, 1, 4, 3, false },
            { "pushfq",  0x9C, 0,    0,    0, 1, 0, 4, false },
            { "popf",    0x9D, 0,    0,    0, 1, -1, 7, false },
            { "popfd",   0x9D, 0,    0,    0, 1, 4, 3, false },
            { "popfq",   0x9D, 0,    0,    0, 1, 0, 4, false },
            { "iret",    0xCF, 0,    0,    0, 1, -1, 7, false },
            { "iretw",   0xCF, 0,    0,    0, 1, 2, 7, false },
            { "iretd",   0xCF, 0,    0,    0, 1, 4, 7, false },
            { "iretq",   0xCF, 0,    0,    0, 1, 8, 4, false },
            /* String instructions */
            { "movsb",   0xA4, 0,    0,    0, 1, 0, 7, true },
            { "movsw",   0xA5, 0,    0,    0, 1, 2, 7, true },
            { "movsd",   0xA5, 0,    0,    0, 1, 4, 7, true },
            { "movsq",   0xA5, 0,    0,    0, 1, 8, 4, true },
            { "cmpsb",   0xA6, 0,    0,    0, 1, 0, 7, true },
            { "cmpsw",   0xA7, 0,    0,    0, 1, 2, 7, true },
            { "cmpsd",   0xA7, 0,    0,    0, 1, 4, 7, true },
            { "cmpsq",   0xA7, 0,    0,    0, 1, 8, 4, true },
            { "stosb",   0xAA, 0,    0,    0, 1, 0, 7, true },
            { "stosw",   0xAB, 0,    0,    0, 1, 2, 7, true },
            { "stosd",   0xAB, 0,    0,    0, 1, 4, 7, true },
            { "stosq",   0xAB, 0,    0,    0, 1, 8, 4, true },
            { "lodsb",   0xAC, 0,    0,    0, 1, 0, 7, true },
            { "lodsw",   0xAD, 0,    0,    0, 1, 2, 7, true },
            { "lodsd",   0xAD, 0,    0,    0, 1, 4, 7, true },
            { "lodsq",   0xAD, 0,    0,    0, 1, 8, 4, true },
            { "scasb",   0xAE, 0,    0,    0, 1, 0, 7, true },
            { "scasw",   0xAF, 0,    0,    0, 1, 2, 7, true },
            { "scasd",   0xAF, 0,    0,    0, 1, 4, 7, true },
            { "scasq",   0xAF, 0,    0,    0, 1, 8, 4, true },
            { "insb",    0x6C, 0,    0,    0, 1, 0, 7, true },
            { "insw",    0x6D, 0,    0,    0, 1, 2, 7, true },
            { "insd",    0x6D, 0,    0,    0, 1, 4, 7, true },
            { "outsb",   0x6E, 0,    0,    0, 1, 0, 7, true },
            { "outsw",   0x6F, 0,    0,    0, 1, 2, 7, true },
            { "outsd",   0x6F, 0,    0,    0, 1, 4, 7, true },
            { "xlat",    0xD7, 0,    0,    0, 1, 0, 7, true },
            { "xlatb",   0xD7, 0,    0,    0, 1, 0, 7, true },
            /* System / barriers / misc */
            { "ud2",     0x0F, 0x0B, 0,    0, 2, 0, 7, false },
            { "cpuid",   0x0F, 0xA2, 0,    0, 2, 0, 7, false },
            { "rdtsc",   0x0F, 0x31, 0,    0, 2, 0, 7, false },
            { "rdtscp",  0x0F, 0x01, 0xF9, 0, 3, 0, 7, false },
            { "rdmsr",   0x0F, 0x32, 0,    0, 2, 0, 7, false },
            { "wrmsr",   0x0F, 0x30, 0,    0, 2, 0, 7, false },
            { "rdpmc",   0x0F, 0x33, 0,    0, 2, 0, 7, false },
            { "syscall", 0x0F, 0x05, 0,    0, 2, 0, 4, false },
            { "sysret",  0x0F, 0x07, 0,    0, 2, -1, 4, false },
            { "sysretq", 0x0F, 0x07, 0,    0, 2, 8, 4, false },
            { "sysenter",0x0F, 0x34, 0,    0, 2, 0, 7, false },
            { "sysexit", 0x0F, 0x35, 0,    0, 2, -1, 7, false },
            { "clts",    0x0F, 0x06, 0,    0, 2, 0, 7, false },
            { "invd",    0x0F, 0x08, 0,    0, 2, 0, 7, false },
            { "wbinvd",  0x0F, 0x09, 0,    0, 2, 0, 7, false },
            { "swapgs",  0x0F, 0x01, 0xF8, 0, 3, 0, 4, false },
            { "xgetbv",  0x0F, 0x01, 0xD0, 0, 3, 0, 7, false },
            { "lfence",  0x0F, 0xAE, 0xE8, 0, 3, 0, 7, false },
            { "mfence",  0x0F, 0xAE, 0xF0, 0, 3, 0, 7, false },
            { "sfence",  0x0F, 0xAE, 0xF8, 0, 3, 0, 7, false },
            { "endbr64", 0xF3, 0x0F, 0x1E, 0xFA, 4, 0, 7, false },
            { "endbr32", 0xF3, 0x0F, 0x1E, 0xFB, 4, 0, 7, false },
            { "vzeroupper", 0xC5, 0xF8, 0x77, 0, 3, 0, 6, false },
            { "vzeroall",   0xC5, 0xFC, 0x77, 0, 3, 0, 6, false },
        };
        int mb = (mode_bits == 16) ? 1 : (mode_bits == 32) ? 2 : 4;
        for (size_t i = 0; i < sizeof(fixed_tbl) / sizeof(fixed_tbl[0]); i++) {
            if (strcmp(mn, fixed_tbl[i].name) == 0) {
                if (!(fixed_tbl[i].mode_mask & mb)) {
                    if (report_errors) {
                        diag_error(&ctx->diags, insn->loc,
                                   "'%s' is not legal in %d-bit mode", mn, mode_bits);
                    }
                    return false;
                }
                EmitSpec es = base;
                if (fixed_tbl[i].has_asize) {
                    int asz = mode_bits;
                    if (!check_asize_pfx_implicit(ctx, insn, mode_bits, report_errors, &asz)) return false;
                    if (asz != mode_bits) es.need_67 = true;
                } else if (insn->pfx_asize) {
                    if (report_errors) {
                        diag_error(&ctx->diags, insn->loc,
                                   "address-size prefix a%d is not applicable to '%s'",
                                   insn->pfx_asize, mn);
                    }
                    return false;
                }

                if (fixed_tbl[i].osize_req > 0) {
                    if (!check_osize_pfx(ctx, insn, mode_bits, fixed_tbl[i].osize_req, report_errors)) return false;
                    apply_osize(&es, mode_bits, fixed_tbl[i].osize_req, false);
                } else if (fixed_tbl[i].osize_req == -1 && insn->pfx_osize) {
                    if (!check_osize_pfx(ctx, insn, mode_bits, insn->pfx_osize / 8, report_errors)) return false;
                    if (strcmp(mn, "pushf") == 0 || strcmp(mn, "popf") == 0) {
                        if (mode_bits == 64 && insn->pfx_osize == 32) {
                            if (report_errors) diag_error(&ctx->diags, insn->loc, "'o32 %s' is illegal in 64-bit mode", mn);
                            return false;
                        }
                        apply_osize(&es, mode_bits, insn->pfx_osize / 8, true);
                    } else {
                        apply_osize(&es, mode_bits, insn->pfx_osize / 8, false);
                    }
                } else if (fixed_tbl[i].osize_req == 0 && insn->pfx_osize) {
                    if (report_errors) {
                        diag_error(&ctx->diags, insn->loc,
                                   "operand-size prefix o%d conflicts with '%s'",
                                   insn->pfx_osize, mn);
                    }
                    return false;
                }

                if (fixed_tbl[i].len == 4) {
                    /* endbr64/32 */
                    cand_push(&best, fixed_tbl[i].b0);
                    cand_push(&best, fixed_tbl[i].b1);
                    cand_push(&best, fixed_tbl[i].b2);
                    cand_push(&best, fixed_tbl[i].b3);
                    best.valid = true;
                } else {
                    es.op_len = fixed_tbl[i].len;
                    es.op[0] = fixed_tbl[i].b0;
                    es.op[1] = fixed_tbl[i].b1;
                    es.op[2] = fixed_tbl[i].b2;
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }
                goto done;
            }
        }
    }

    /* ==== 2. Direct & indirect branches: jmp, jcc, call, loop*, j*cxz, ret imm16 ==== */
    if ((strcmp(mn, "ret") == 0 || strcmp(mn, "retn") == 0 || strcmp(mn, "retf") == 0) &&
        nops == 1 && o0->kind == X86_OP_IMM) {
        EvalResult imm;
        bool unres = false;
        if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                           insn_addr, allow_unresolved, &unres, &imm)) return false;
        if (!unres && !i128_fits_unsigned(imm.val, 16)) {
            char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
            if (report_errors) diag_error(&ctx->diags, o0->loc, "ret immediate %s out of range [0, 65535]", vbuf);
            return false;
        }
        EmitSpec es = base;
        es.op_len = 1;
        es.op[0] = (strcmp(mn, "retf") == 0) ? 0xCA : 0xC2;
        es.imm_bytes = 2;
        es.imm_val = i128_to_u64(imm.val);
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* Direct / indirect JMP and CALL */
    if ((strcmp(mn, "jmp") == 0 || strcmp(mn, "call") == 0) && nops == 1) {
        bool is_call = (strcmp(mn, "call") == 0);
        if (o0->kind == X86_OP_FAR_PTR) {
            if (mode_bits == 64) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "direct far '%s' is illegal in 64-bit mode", mn);
                return false;
            }
            EvalResult seg_r, off_r;
            bool u1 = false, u2 = false;
            if (!asm_eval_expr(ctx, o0->far_seg, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &u1, &seg_r)) return false;
            if (!asm_eval_expr(ctx, o0->far_off, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &u2, &off_r)) return false;
            int off_bytes = insn->pfx_osize ? insn->pfx_osize / 8 : mode_bits / 8;
            if (off_bytes != 2 && off_bytes != 4) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "invalid offset size for far '%s'", mn);
                return false;
            }
            if (!u1 && !i128_fits_unsigned(seg_r.val, 16)) {
                char vbuf[64]; i128_format(seg_r.val, vbuf, sizeof(vbuf));
                if (report_errors) diag_error(&ctx->diags, o0->loc, "far selector %s out of range [0, 65535]", vbuf);
                return false;
            }
            if (!u2 && !i128_fits_data_width(off_r.val, off_bytes * 8)) {
                char vbuf[64]; i128_format(off_r.val, vbuf, sizeof(vbuf));
                if (report_errors) diag_error(&ctx->diags, o0->loc, "far offset %s out of %d-bit range", vbuf, off_bytes * 8);
                return false;
            }
            EmitSpec es = base;
            apply_osize(&es, mode_bits, off_bytes, false);
            es.op_len = 1;
            es.op[0] = is_call ? 0x9A : 0xEA;
            es.imm_bytes = off_bytes;
            es.imm_val = i128_to_u64(off_r.val);
            es.imm2_bytes = 2;
            es.imm2_val = i128_to_u64(seg_r.val);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (o0->kind == X86_OP_IMM) {
            if (is_call && o0->br_hint == X86_BR_SHORT) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'call' has no short (rel8) encoding");
                return false;
            }
            EvalResult tgt;
            bool unres = false;
            if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &tgt)) return false;

            if (tgt.reloc_op != RELOC_OP_NONE) {
                if (ctx->output_format != FMT_ELF64_OBJ || mode_bits != 64 ||
                    tgt.reloc_op != RELOC_OP_PLT || tgt.reloc_sym_idx < 0) {
                    if (report_errors) {
                        diag_error(&ctx->diags, o0->loc,
                                   "only 'plt(sym)' is valid as a relocation operator on 64-bit '%s'", mn);
                    }
                    return false;
                }
            }

            bool need_reloc = (tgt.reloc_op == RELOC_OP_PLT) ||
                              asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, tgt.reloc_sym_idx, true);
            if (need_reloc && o0->br_hint == X86_BR_SHORT) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "short '%s' cannot target a relocatable symbol", mn);
                return false;
            }

            bool use_short = false;
            if (!is_call && !need_reloc) {
                if (o0->br_hint == X86_BR_SHORT) use_short = true;
                else if (o0->br_hint == X86_BR_NEAR) use_short = false;
                else use_short = !relaxed_wide;
            }

            if (use_short) {
                /* EB rel8 (2 bytes) */
                int64_t rel = 0;
                if (!unres) {
                    I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + 2));
                    if (!i128_fits_signed(d, 8)) {
                        if (o0->br_hint == X86_BR_AUTO && emit_buf == NULL) {
                            if (needs_widen) *needs_widen = true;
                            if (out_size) *out_size = 2;
                            return true;
                        }
                        char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                        if (report_errors) {
                            diag_error(&ctx->diags, o0->loc,
                                       "short jmp target displacement %s out of range [-128, 127]", vbuf);
                        }
                        return false;
                    }
                    rel = i128_to_i64(d);
                }
                EmitSpec es = base;
                es.op_len = 1;
                es.op[0] = 0xEB;
                es.imm_bytes = 1;
                es.imm_val = (uint64_t)(uint8_t)rel;
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            } else {
                /* E8/E9 rel16 (16-bit) or rel32 (32/64-bit) */
                int rel_bytes = (mode_bits == 16) ? 2 : 4;
                if (insn->pfx_osize) {
                    if (mode_bits == 64 && insn->pfx_osize != 64) {
                        if (report_errors) diag_error(&ctx->diags, insn->loc, "o%d not valid on direct %s in 64-bit mode", insn->pfx_osize, mn);
                        return false;
                    }
                    if (mode_bits != 64) rel_bytes = insn->pfx_osize / 8;
                }
                EmitSpec es = base;
                if (mode_bits != 64) apply_osize(&es, mode_bits, rel_bytes, false);
                es.op_len = 1;
                es.op[0] = is_call ? 0xE8 : 0xE9;
                es.imm_bytes = rel_bytes;
                int total_len = 1 + (es.need_66 ? 1 : 0) + rel_bytes;
                if (need_reloc) {
                    if (!i128_fits_i64(tgt.reloc_addend)) {
                        if (report_errors) diag_error(&ctx->diags, o0->loc, "relocation addend out of signed 64-bit range");
                        return false;
                    }
                    es.imm_has_reloc = true;
                    es.imm_reloc_type = R_X86_64_PLT32;
                    es.imm_reloc_sym_idx = tgt.reloc_sym_idx;
                    es.imm_reloc_addend = i128_to_i64(tgt.reloc_addend);
                    es.imm_reloc_pcrel = true;
                } else if (!unres) {
                    I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + (uint64_t)total_len));
                    if (rel_bytes == 2) {
                        /* In 16-bit mode IP wraps modulo 65536; check signed 16-bit or 16-bit wrap */
                        if (!i128_fits_signed(d, 16) && !i128_fits_unsigned(d, 16)) {
                            char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                            if (report_errors) {
                                diag_error(&ctx->diags, o0->loc,
                                           "near %s displacement %s out of 16-bit range [-32768, 32767]", mn, vbuf);
                            }
                            return false;
                        }
                    } else if (!i128_fits_signed(d, 32)) {
                        char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                        if (report_errors) {
                            diag_error(&ctx->diags, o0->loc,
                                       "near %s displacement %s out of 32-bit range [-2147483648, 2147483647]", mn, vbuf);
                        }
                        return false;
                    }
                    es.imm_val = i128_to_u64(d);
                }
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        /* Indirect call/jmp: FF /2 (call) or FF /4 (jmp) */
        if (o0->kind == X86_OP_REG || o0->kind == X86_OP_MEM) {
            int native = mode_bits / 8;
            int sz = (o0->kind == X86_OP_REG) ? reg_size_bytes(o0->reg) :
                     (o0->size_hint ? o0->size_hint : native);
            if (mode_bits == 64 && sz != 8) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "indirect %s in 64-bit mode requires a 64-bit operand", mn);
                return false;
            }
            if (mode_bits != 64 && sz != 2 && sz != 4) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "indirect %s requires a 16-bit or 32-bit operand", mn);
                return false;
            }
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, true);
            es.op_len = 1;
            es.op[0] = 0xFF;
            es.modrm_reg = is_call ? 2 : 4;
            if (o0->kind == X86_OP_REG) {
                apply_rm_reg(&es, o0->reg);
            } else {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            }
            X86Cand c;
            bool rip_ov = false;
            if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
            else if (rip_ov && report_errors) {
                diag_error(&ctx->diags, o0->loc, "RIP-relative displacement out of signed 32-bit range");
                return false;
            }
            goto done;
        }
    }

    /* Conditional jump jcc */
    if (mn[0] == 'j' && nops == 1 && o0->kind == X86_OP_IMM) {
        /* Short-only jcxz/jecxz/jrcxz */
        int jcxz_asz = 0;
        if (strcmp(mn, "jcxz") == 0) jcxz_asz = 16;
        else if (strcmp(mn, "jecxz") == 0) jcxz_asz = 32;
        else if (strcmp(mn, "jrcxz") == 0) jcxz_asz = 64;
        if (jcxz_asz) {
            if ((mode_bits == 64 && jcxz_asz == 16) || (mode_bits != 64 && jcxz_asz == 64)) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "'%s' is illegal in %d-bit mode", mn, mode_bits);
                return false;
            }
            if (o0->br_hint == X86_BR_NEAR) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' only supports short (rel8) targets", mn);
                return false;
            }
            EvalResult tgt;
            bool unres = false;
            if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &tgt)) return false;
            EmitSpec es = base;
            if (jcxz_asz != mode_bits) es.need_67 = true;
            es.op_len = 1;
            es.op[0] = 0xE3;
            es.imm_bytes = 1;
            int total_len = 2 + (es.need_67 ? 1 : 0);
            if (!unres) {
                I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + (uint64_t)total_len));
                if (!i128_fits_signed(d, 8)) {
                    char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                    if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' displacement %s out of range [-128, 127]", mn, vbuf);
                    return false;
                }
                es.imm_val = (uint64_t)(uint8_t)i128_to_i64(d);
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }

        int cc = parse_x86_cc(mn + 1);
        if (cc >= 0) {
            EvalResult tgt;
            bool unres = false;
            if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &tgt)) return false;

            if (tgt.reloc_op != RELOC_OP_NONE &&
                (ctx->output_format != FMT_ELF64_OBJ || mode_bits != 64 ||
                 tgt.reloc_op != RELOC_OP_PLT || tgt.reloc_sym_idx < 0)) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "invalid relocation operator on '%s'", mn);
                return false;
            }
            bool need_reloc = (tgt.reloc_op == RELOC_OP_PLT) ||
                              asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, tgt.reloc_sym_idx, true);
            if (need_reloc && o0->br_hint == X86_BR_SHORT) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "short '%s' cannot target a relocatable symbol", mn);
                return false;
            }

            bool use_short = need_reloc ? false :
                             (o0->br_hint == X86_BR_SHORT) ? true :
                             (o0->br_hint == X86_BR_NEAR) ? false : !relaxed_wide;
            if (use_short) {
                int64_t rel = 0;
                if (!unres) {
                    I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + 2));
                    if (!i128_fits_signed(d, 8)) {
                        if (o0->br_hint == X86_BR_AUTO && emit_buf == NULL) {
                            if (needs_widen) *needs_widen = true;
                            if (out_size) *out_size = 2;
                            return true;
                        }
                        char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                        if (report_errors) {
                            diag_error(&ctx->diags, o0->loc,
                                       "short '%s' target displacement %s out of range [-128, 127]", mn, vbuf);
                        }
                        return false;
                    }
                    rel = i128_to_i64(d);
                }
                EmitSpec es = base;
                es.op_len = 1;
                es.op[0] = (uint8_t)(0x70 + cc);
                es.imm_bytes = 1;
                es.imm_val = (uint64_t)(uint8_t)rel;
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            } else {
                int rel_bytes = (mode_bits == 16) ? 2 : 4;
                EmitSpec es = base;
                es.op_len = 2;
                es.op[0] = 0x0F;
                es.op[1] = (uint8_t)(0x80 + cc);
                es.imm_bytes = rel_bytes;
                int total_len = 2 + rel_bytes;
                if (need_reloc) {
                    if (!i128_fits_i64(tgt.reloc_addend)) {
                        if (report_errors) diag_error(&ctx->diags, o0->loc, "relocation addend out of signed 64-bit range");
                        return false;
                    }
                    es.imm_has_reloc = true;
                    es.imm_reloc_type = R_X86_64_PLT32;
                    es.imm_reloc_sym_idx = tgt.reloc_sym_idx;
                    es.imm_reloc_addend = i128_to_i64(tgt.reloc_addend);
                    es.imm_reloc_pcrel = true;
                } else if (!unres) {
                    I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + (uint64_t)total_len));
                    if (rel_bytes == 2 && !i128_fits_signed(d, 16) && !i128_fits_unsigned(d, 16)) {
                        char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                        if (report_errors) diag_error(&ctx->diags, o0->loc, "near '%s' displacement %s out of 16-bit range", mn, vbuf);
                        return false;
                    } else if (rel_bytes == 4 && !i128_fits_signed(d, 32)) {
                        char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                        if (report_errors) diag_error(&ctx->diags, o0->loc, "near '%s' displacement %s out of 32-bit range", mn, vbuf);
                        return false;
                    }
                    es.imm_val = i128_to_u64(d);
                }
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
    }

    /* Short-only loop / loope / loopz / loopne / loopnz */
    if (nops == 1 && o0->kind == X86_OP_IMM &&
        (strcmp(mn, "loop") == 0 || strcmp(mn, "loope") == 0 || strcmp(mn, "loopz") == 0 ||
         strcmp(mn, "loopne") == 0 || strcmp(mn, "loopnz") == 0)) {
        if (o0->br_hint == X86_BR_NEAR) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' only supports short (rel8) targets", mn);
            return false;
        }
        EvalResult tgt;
        bool unres = false;
        if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                           insn_addr, allow_unresolved, &unres, &tgt)) return false;
        int asz = mode_bits;
        if (!check_asize_pfx_implicit(ctx, insn, mode_bits, report_errors, &asz)) return false;
        EmitSpec es = base;
        if (asz != mode_bits) es.need_67 = true;
        es.op_len = 1;
        es.op[0] = (strcmp(mn, "loop") == 0) ? 0xE2 :
                   (strcmp(mn, "loope") == 0 || strcmp(mn, "loopz") == 0) ? 0xE1 : 0xE0;
        es.imm_bytes = 1;
        int total_len = 2 + (es.need_67 ? 1 : 0);
        if (!unres) {
            I128 d = i128_sub(tgt.val, i128_from_u64(insn_addr + (uint64_t)total_len));
            if (!i128_fits_signed(d, 8)) {
                char vbuf[64]; i128_format(d, vbuf, sizeof(vbuf));
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' target displacement %s out of range [-128, 127]", mn, vbuf);
                return false;
            }
            es.imm_val = (uint64_t)(uint8_t)i128_to_i64(d);
        }
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 3. INT imm8 ==== */
    if (strcmp(mn, "int") == 0 && nops == 1 && o0->kind == X86_OP_IMM) {
        EvalResult imm;
        bool unres = false;
        if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                           insn_addr, allow_unresolved, &unres, &imm)) return false;
        if (!unres && !i128_fits_unsigned(imm.val, 8)) {
            char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
            if (report_errors) diag_error(&ctx->diags, o0->loc, "interrupt vector %s out of range [0, 255]", vbuf);
            return false;
        }
        EmitSpec es = base;
        es.op_len = 1;
        es.op[0] = 0xCD;
        es.imm_bytes = 1;
        es.imm_val = i128_to_u64(imm.val);
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 4. MOV ==== */
    if (strcmp(mn, "mov") == 0 && nops == 2) {
        /* mov sreg, r/m16 and mov r/m16, sreg */
        if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_SEG) {
            if (o0->reg.num == 1) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "cannot move directly into CS");
                return false;
            }
            if (o1->kind == X86_OP_REG && reg_is_gp(o1->reg) && reg_size_bytes(o1->reg) >= 2) {
                EmitSpec es = base;
                /* 8E /r (no 66 prefix needed for mov sreg, r16/32/64; canonical is bare 8E) */
                es.op_len = 1; es.op[0] = 0x8E;
                es.modrm_reg = (uint8_t)o0->reg.num;
                apply_rm_reg(&es, o1->reg);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (o1->kind == X86_OP_MEM && (o1->size_hint == 0 || o1->size_hint == 2)) {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                EmitSpec es = base;
                es.op_len = 1; es.op[0] = 0x8E;
                es.modrm_reg = (uint8_t)o0->reg.num;
                apply_rm_mem(&es, &m);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_SEG) {
            if (o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && reg_size_bytes(o0->reg) >= 2) {
                int sz = reg_size_bytes(o0->reg);
                EmitSpec es = base;
                if (sz == 2 && mode_bits != 16) es.need_66 = true;
                else if (sz == 4 && mode_bits == 16) es.need_66 = true;
                else if (sz == 8) es.rex_w = true;
                es.op_len = 1; es.op[0] = 0x8C;
                es.modrm_reg = (uint8_t)o1->reg.num;
                apply_rm_reg(&es, o0->reg);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (o0->kind == X86_OP_MEM && (o0->size_hint == 0 || o0->size_hint == 2)) {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                EmitSpec es = base;
                es.op_len = 1; es.op[0] = 0x8C;
                es.modrm_reg = (uint8_t)o1->reg.num;
                apply_rm_mem(&es, &m);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        /* mov cr/dr, r and mov r, cr/dr */
        if (o0->kind == X86_OP_REG && o1->kind == X86_OP_REG &&
            ((o0->reg.cls == X86_REG_CR || o0->reg.cls == X86_REG_DR) ||
             (o1->reg.cls == X86_REG_CR || o1->reg.cls == X86_REG_DR))) {
            bool to_sys = (o0->reg.cls == X86_REG_CR || o0->reg.cls == X86_REG_DR);
            X86Reg sys = to_sys ? o0->reg : o1->reg;
            X86Reg gp = to_sys ? o1->reg : o0->reg;
            int expect_sz = (mode_bits == 64) ? 8 : 4;
            if (!reg_is_gp(gp) || reg_size_bytes(gp) != expect_sz) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "mov with CR/DR requires %d-bit GP register", expect_sz * 8);
                return false;
            }
            EmitSpec es = base;
            es.op_len = 2; es.op[0] = 0x0F;
            es.op[1] = (sys.cls == X86_REG_CR) ? (to_sys ? 0x22 : 0x20) : (to_sys ? 0x23 : 0x21);
            es.modrm_reg = (uint8_t)(sys.num & 7);
            if (sys.num >= 8) es.rex_r = true;
            apply_rm_reg(&es, gp);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }

        /* mov reg, reg */
        if (o0->kind == X86_OP_REG && o1->kind == X86_OP_REG && reg_is_gp(o0->reg) && reg_is_gp(o1->reg)) {
            int s0 = reg_size_bytes(o0->reg), s1 = reg_size_bytes(o1->reg);
            if (s0 != s1) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in 'mov' (%d-bit vs %d-bit)", s0 * 8, s1 * 8);
                return false;
            }
            if (!check_osize_pfx(ctx, insn, mode_bits, s0, report_errors)) return false;
            /* Try both 88/89 (r/m, r) and 8A/8B (r, r/m) */
            for (int dir = 0; dir < 2; dir++) {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, s0, false);
                es.op_len = 1;
                if (dir == 0) {
                    es.op[0] = (s0 == 1) ? 0x88 : 0x89;
                    apply_rm_reg(&es, o0->reg);
                    apply_reg_field(&es, o1->reg);
                } else {
                    es.op[0] = (s0 == 1) ? 0x8A : 0x8B;
                    apply_reg_field(&es, o0->reg);
                    apply_rm_reg(&es, o1->reg);
                }
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            goto done;
        }

        /* mov reg, mem / mov mem, reg */
        if ((o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_MEM) ||
            (o0->kind == X86_OP_MEM && o1->kind == X86_OP_REG && reg_is_gp(o1->reg))) {
            bool load = (o0->kind == X86_OP_REG);
            const X86Operand *rop = load ? o0 : o1;
            const X86Operand *mop = load ? o1 : o0;
            int sz = reg_size_bytes(rop->reg);
            if (mop->size_hint && mop->size_hint != sz) {
                if (report_errors) diag_error(&ctx->diags, mop->loc, "memory size specifier (%d-bit) conflicts with %d-bit register", mop->size_hint * 8, sz * 8);
                return false;
            }
            if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, mop, allow_unresolved, report_errors, &m)) return false;

            /* Normal ModRM form */
            if (m.valid) {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1;
                es.op[0] = load ? ((sz == 1) ? 0x8A : 0x8B) : ((sz == 1) ? 0x88 : 0x89);
                apply_reg_field(&es, rop->reg);
                apply_rm_mem(&es, &m);
                X86Cand c;
                bool rip_ov = false;
                if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                else if (rip_ov && report_errors) {
                    diag_error(&ctx->diags, mop->loc, "RIP-relative displacement out of signed 32-bit range");
                    return false;
                }
            }

            /* Accumulator moffs form (A0/A1/A2/A3) for disp-only absolute! */
            if (m.is_disp_only_abs && !m.has_reloc && rop->reg.num == 0 && rop->reg.cls != X86_REG_GP8H) {
                int abytes = m.asize / 8;
                bool fits = (abytes == 8) ? i128_fits_u64(m.raw_disp.val) :
                            i128_fits_data_width(m.raw_disp.val, abytes * 8);
                if (allow_unresolved || fits) {
                    EmitSpec es = base;
                    es.seg_override = m.seg_override;
                    if (m.asize != mode_bits) es.need_67 = true;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1;
                    es.op[0] = load ? ((sz == 1) ? 0xA0 : 0xA1) : ((sz == 1) ? 0xA2 : 0xA3);
                    es.imm_bytes = abytes;
                    es.imm_val = i128_to_u64(m.raw_disp.val);
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }
            }

            if (!best.valid && report_errors) {
                diag_error(&ctx->diags, mop->loc, "memory address cannot be encoded in this 'mov' form");
                return false;
            }
            goto done;
        }

        /* mov reg, imm */
        if (o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_IMM) {
            int sz = reg_size_bytes(o0->reg);
            if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;

            if (imm.reloc_op != RELOC_OP_NONE) {
                if (ctx->output_format != FMT_ELF64_OBJ || mode_bits != 64 ||
                    imm.reloc_op != RELOC_OP_TPOFF || imm.reloc_sym_idx < 0 || (sz != 4 && sz != 8)) {
                    if (report_errors) {
                        diag_error(&ctx->diags, o1->loc,
                                   "only 'tpoff(sym)' on 32/64-bit register is valid as a relocation operator in 'mov reg, imm'");
                    }
                    return false;
                }
                if (!i128_fits_i64(imm.reloc_addend)) {
                    if (report_errors) diag_error(&ctx->diags, o1->loc, "relocation addend out of signed 64-bit range");
                    return false;
                }
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                if (sz == 8) {
                    es.op_len = 1; es.op[0] = 0xC7; es.modrm_reg = 0;
                    apply_rm_reg(&es, o0->reg);
                } else {
                    es.op_len = 1; es.op[0] = (uint8_t)(0xB8 + (o0->reg.num & 7));
                    if (o0->reg.num >= 8) es.rex_b = true;
                }
                es.imm_bytes = 4;
                es.imm_has_reloc = true;
                es.imm_reloc_type = R_X86_64_TPOFF32;
                es.imm_reloc_sym_idx = imm.reloc_sym_idx;
                es.imm_reloc_addend = i128_to_i64(imm.reloc_addend);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }

            bool need_reloc = asm_symbol_needs_reloc(ctx, ctx->emit_region_idx, imm.reloc_sym_idx, false);
            if (need_reloc) {
                if (sz != 4 && sz != 8) {
                    if (report_errors) {
                        diag_error(&ctx->diags, o1->loc,
                                   "relocatable symbol in 'mov' requires a 32-bit or 64-bit register");
                    }
                    return false;
                }
                if (!i128_fits_i64(imm.reloc_addend)) {
                    if (report_errors) diag_error(&ctx->diags, o1->loc, "relocation addend out of signed 64-bit range");
                    return false;
                }
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1;
                es.op[0] = (uint8_t)(0xB8 + (o0->reg.num & 7));
                if (o0->reg.num >= 8) es.rex_b = true;
                es.imm_bytes = sz;
                es.imm_has_reloc = true;
                es.imm_reloc_type = (sz == 8) ? R_X86_64_64 : R_X86_64_32;
                es.imm_reloc_sym_idx = imm.reloc_sym_idx;
                es.imm_reloc_addend = i128_to_i64(imm.reloc_addend);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }

            if (!unres && !imm_fits_width(imm.val, sz, false)) {
                char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                if (report_errors) {
                    diag_error(&ctx->diags, o1->loc,
                               "immediate %s out of %d-bit range for 'mov'", vbuf, sz * 8);
                }
                return false;
            }
            /* Short B0+rb / B8+rd form (also full 64-bit imm64 for mov r64, imm64!) */
            {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1;
                es.op[0] = (uint8_t)(((sz == 1) ? 0xB0 : 0xB8) + (o0->reg.num & 7));
                if (o0->reg.num >= 8) es.rex_b = true;
                if (reg_needs_rex_always(o0->reg)) es.force_rex = true;
                if (o0->reg.cls == X86_REG_GP8H) es.forbid_rex = true;
                es.imm_bytes = sz;
                es.imm_val = i128_to_u64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            /* For 64-bit reg with NON-label-dependent literal fitting in signed 32-bit:
               C7 /0 id (7 bytes) is shorter than B8+rd io (10 bytes)!
               Spec: "mov rax, 0 retains a 64-bit MOV." and
               "A 64-bit immediate address in mov rax, item occupies the full immediate field." */
            if (sz == 8 && !imm.label_dep && !unres && i128_fits_signed(imm.val, 32)) {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, 8, false);
                es.op_len = 1;
                es.op[0] = 0xC7;
                es.modrm_reg = 0;
                apply_rm_reg(&es, o0->reg);
                es.imm_bytes = 4;
                es.imm_val = (uint64_t)(uint32_t)i128_to_i64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            goto done;
        }

        /* mov mem, imm */
        if (o0->kind == X86_OP_MEM && o1->kind == X86_OP_IMM) {
            if (o0->size_hint == 0) {
                if (report_errors) {
                    diag_error(&ctx->diags, o0->loc,
                               "ambiguous operand size for 'mov'; specify byte, word, dword, or qword (e.g. 'mov byte [...], ...')");
                }
                return false;
            }
            int sz = o0->size_hint;
            if (sz != 1 && sz != 2 && sz != 4 && sz != 8) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "invalid operand size for 'mov'");
                return false;
            }
            if (sz == 8 && mode_bits != 64) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "qword 'mov' is only legal in 64-bit mode");
                return false;
            }
            if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            int imm_w = (sz == 8) ? 4 : sz;
            bool signed_only = (sz == 8);
            if (!unres && !imm_fits_width(imm.val, imm_w, signed_only)) {
                char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                if (report_errors) {
                    diag_error(&ctx->diags, o1->loc,
                               "immediate %s out of range for %d-bit memory 'mov'", vbuf, sz * 8);
                }
                return false;
            }
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1;
            es.op[0] = (sz == 1) ? 0xC6 : 0xC7;
            es.modrm_reg = 0;
            apply_rm_mem(&es, &m);
            es.imm_bytes = imm_w;
            es.imm_val = i128_to_u64(imm.val);
            X86Cand c;
            bool rip_ov = false;
            if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
            else if (rip_ov && report_errors) {
                diag_error(&ctx->diags, o0->loc, "RIP-relative displacement out of signed 32-bit range");
                return false;
            }
            goto done;
        }
    }

    /* ==== 5. ALU Group 1: add(0), or(1), adc(2), sbb(3), and(4), sub(5), xor(6), cmp(7) ==== */
    {
        static const char *const alu_names[8] = {
            "add", "or", "adc", "sbb", "and", "sub", "xor", "cmp"
        };
        int alu_op = -1;
        for (int i = 0; i < 8; i++) {
            if (strcmp(mn, alu_names[i]) == 0) { alu_op = i; break; }
        }
        if (alu_op >= 0 && nops == 2) {
            uint8_t base_op = (uint8_t)(alu_op * 8);
            /* reg, reg */
            if (o0->kind == X86_OP_REG && o1->kind == X86_OP_REG && reg_is_gp(o0->reg) && reg_is_gp(o1->reg)) {
                int s0 = reg_size_bytes(o0->reg), s1 = reg_size_bytes(o1->reg);
                if (s0 != s1) {
                    if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in '%s'", mn);
                    return false;
                }
                if (!check_osize_pfx(ctx, insn, mode_bits, s0, report_errors)) return false;
                for (int dir = 0; dir < 2; dir++) {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, s0, false);
                    es.op_len = 1;
                    if (dir == 0) {
                        es.op[0] = (uint8_t)(base_op + ((s0 == 1) ? 0 : 1));
                        apply_rm_reg(&es, o0->reg);
                        apply_reg_field(&es, o1->reg);
                    } else {
                        es.op[0] = (uint8_t)(base_op + ((s0 == 1) ? 2 : 3));
                        apply_reg_field(&es, o0->reg);
                        apply_rm_reg(&es, o1->reg);
                    }
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }
                goto done;
            }
            /* reg, mem or mem, reg */
            if ((o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_MEM) ||
                (o0->kind == X86_OP_MEM && o1->kind == X86_OP_REG && reg_is_gp(o1->reg))) {
                bool load = (o0->kind == X86_OP_REG);
                const X86Operand *rop = load ? o0 : o1;
                const X86Operand *mop = load ? o1 : o0;
                int sz = reg_size_bytes(rop->reg);
                if (mop->size_hint && mop->size_hint != sz) {
                    if (report_errors) diag_error(&ctx->diags, mop->loc, "memory size conflicts with register size in '%s'", mn);
                    return false;
                }
                if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, mop, allow_unresolved, report_errors, &m) || !m.valid) return false;
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1;
                es.op[0] = (uint8_t)(base_op + (load ? ((sz == 1) ? 2 : 3) : ((sz == 1) ? 0 : 1)));
                apply_reg_field(&es, rop->reg);
                apply_rm_mem(&es, &m);
                X86Cand c;
                bool rip_ov = false;
                if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                else if (rip_ov && report_errors) {
                    diag_error(&ctx->diags, mop->loc, "RIP-relative displacement out of signed 32-bit range");
                    return false;
                }
                goto done;
            }
            /* r/m, imm */
            if ((o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) || o0->kind == X86_OP_MEM) {
                if (o1->kind != X86_OP_IMM) goto unsupported;
                int sz = (o0->kind == X86_OP_REG) ? reg_size_bytes(o0->reg) : o0->size_hint;
                if (sz == 0) {
                    if (report_errors) {
                        diag_error(&ctx->diags, o0->loc,
                                   "ambiguous operand size for '%s'; specify byte, word, dword, or qword (e.g. '%s byte [...], ...')",
                                   mn, mn);
                    }
                    return false;
                }
                if (sz == 8 && mode_bits != 64) {
                    if (report_errors) diag_error(&ctx->diags, o0->loc, "qword '%s' is only legal in 64-bit mode", mn);
                    return false;
                }
                if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
                EvalResult imm;
                bool unres = false;
                if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                                   insn_addr, allow_unresolved, &unres, &imm)) return false;
                int wide_imm = (sz == 8) ? 4 : sz;
                bool signed_only = (sz == 8);
                if (!unres && !imm_fits_width(imm.val, wide_imm, signed_only)) {
                    char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                    if (report_errors) {
                        diag_error(&ctx->diags, o1->loc,
                                   "immediate %s out of range for %d-bit '%s'", vbuf, sz * 8, mn);
                    }
                    return false;
                }

                EncMem m;
                if (o0->kind == X86_OP_MEM) {
                    if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                }

                /* Candidate A: sign-extended imm8 (83 /alu_op ib) — only when sz >= 2, !label_dep, fits signed int8! */
                if (sz >= 2 && !imm.label_dep && !unres && i128_fits_signed(imm.val, 8)) {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1; es.op[0] = 0x83;
                    es.modrm_reg = (uint8_t)alu_op;
                    if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                    else apply_rm_mem(&es, &m);
                    es.imm_bytes = 1;
                    es.imm_val = (uint64_t)(uint8_t)i128_to_i64(imm.val);
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }

                /* Candidate B: short accumulator form (04/05 + base_op) — valid when o0 is AL/AX/EAX/RAX */
                if (o0->kind == X86_OP_REG && o0->reg.num == 0 && o0->reg.cls != X86_REG_GP8H) {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1;
                    es.op[0] = (uint8_t)(base_op + ((sz == 1) ? 4 : 5));
                    es.imm_bytes = wide_imm;
                    es.imm_val = i128_to_u64(imm.val);
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }

                /* Candidate C: general 80/81 /alu_op imm */
                {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1;
                    es.op[0] = (sz == 1) ? 0x80 : 0x81;
                    es.modrm_reg = (uint8_t)alu_op;
                    if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                    else apply_rm_mem(&es, &m);
                    es.imm_bytes = wide_imm;
                    es.imm_val = i128_to_u64(imm.val);
                    X86Cand c;
                    bool rip_ov = false;
                    if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                    else if (rip_ov && report_errors) {
                        diag_error(&ctx->diags, o0->loc, "RIP-relative displacement out of signed 32-bit range");
                        return false;
                    }
                }
                goto done;
            }
        }
    }

    /* ==== 6. TEST ==== */
    if (strcmp(mn, "test") == 0 && nops == 2) {
        if ((o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_REG && reg_is_gp(o1->reg)) ||
            (o0->kind == X86_OP_MEM && o1->kind == X86_OP_REG && reg_is_gp(o1->reg)) ||
            (o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_MEM)) {
            const X86Operand *rmop = (o0->kind == X86_OP_MEM) ? o0 :
                                     (o1->kind == X86_OP_MEM) ? o1 : o0;
            const X86Operand *rop = (rmop == o0) ? o1 : o0;
            int sz = reg_size_bytes(rop->reg);
            if (rmop->kind == X86_OP_REG && reg_size_bytes(rmop->reg) != sz) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in 'test'");
                return false;
            }
            if (rmop->kind == X86_OP_MEM && rmop->size_hint && rmop->size_hint != sz) {
                if (report_errors) diag_error(&ctx->diags, rmop->loc, "memory size conflicts with register in 'test'");
                return false;
            }
            if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1; es.op[0] = (sz == 1) ? 0x84 : 0x85;
            apply_reg_field(&es, rop->reg);
            if (rmop->kind == X86_OP_REG) apply_rm_reg(&es, rmop->reg);
            else {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, rmop, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (((o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) || o0->kind == X86_OP_MEM) && o1->kind == X86_OP_IMM) {
            int sz = (o0->kind == X86_OP_REG) ? reg_size_bytes(o0->reg) : o0->size_hint;
            if (sz == 0) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "ambiguous operand size for 'test'; specify byte, word, dword, or qword");
                return false;
            }
            if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            int iw = (sz == 8) ? 4 : sz;
            if (!unres && !imm_fits_width(imm.val, iw, sz == 8)) {
                char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                if (report_errors) diag_error(&ctx->diags, o1->loc, "immediate %s out of range for 'test'", vbuf);
                return false;
            }
            if (o0->kind == X86_OP_REG && o0->reg.num == 0 && o0->reg.cls != X86_REG_GP8H) {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1; es.op[0] = (sz == 1) ? 0xA8 : 0xA9;
                es.imm_bytes = iw; es.imm_val = i128_to_u64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1; es.op[0] = (sz == 1) ? 0xF6 : 0xF7;
                es.modrm_reg = 0;
                if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                else {
                    EncMem m;
                    if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                }
                es.imm_bytes = iw; es.imm_val = i128_to_u64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            goto done;
        }
    }

    /* ==== 7. LEA ==== */
    if (strcmp(mn, "lea") == 0 && nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_MEM) {
        int sz = reg_size_bytes(o0->reg);
        if (sz < 2) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "'lea' destination must be 16-, 32-, or 64-bit register");
            return false;
        }
        if (!check_osize_pfx(ctx, insn, mode_bits, sz, report_errors)) return false;
        EncMem m;
        if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 1; es.op[0] = 0x8D;
        apply_reg_field(&es, o0->reg);
        apply_rm_mem(&es, &m);
        X86Cand c;
        bool rip_ov = false;
        if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
        else if (rip_ov && report_errors) {
            diag_error(&ctx->diags, o1->loc, "RIP-relative displacement out of signed 32-bit range");
            return false;
        }
        goto done;
    }

    /* ==== 8. MOVZX / MOVSX / MOVSXD ==== */
    if ((strcmp(mn, "movzx") == 0 || strcmp(mn, "movsx") == 0 || strcmp(mn, "movsxd") == 0) &&
        nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
        int dst_sz = reg_size_bytes(o0->reg);
        int src_sz = (o1->kind == X86_OP_REG && reg_is_gp(o1->reg)) ? reg_size_bytes(o1->reg) :
                     (o1->kind == X86_OP_MEM) ? o1->size_hint : 0;
        if (strcmp(mn, "movsxd") == 0) {
            if (mode_bits != 64 || dst_sz != 8) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "'movsxd' requires 64-bit destination register in 64-bit mode");
                return false;
            }
            if (src_sz == 0 && o1->kind == X86_OP_MEM) src_sz = 4;
            if (src_sz != 4) {
                if (report_errors) diag_error(&ctx->diags, o1->loc, "'movsxd' requires a 32-bit source operand");
                return false;
            }
            EmitSpec es = base;
            es.rex_w = true;
            es.op_len = 1; es.op[0] = 0x63;
            apply_reg_field(&es, o0->reg);
            if (o1->kind == X86_OP_REG) apply_rm_reg(&es, o1->reg);
            else {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (src_sz == 0) {
            if (report_errors) diag_error(&ctx->diags, o1->loc, "ambiguous source size for '%s'; specify byte or word", mn);
            return false;
        }
        if (dst_sz <= src_sz || (src_sz != 1 && src_sz != 2)) {
            if (report_errors) diag_error(&ctx->diags, insn->loc, "invalid operand widths for '%s' (%d-bit <- %d-bit)", mn, dst_sz * 8, src_sz * 8);
            return false;
        }
        bool is_sx = (strcmp(mn, "movsx") == 0);
        EmitSpec es = base;
        apply_osize(&es, mode_bits, dst_sz, false);
        es.op_len = 2; es.op[0] = 0x0F;
        es.op[1] = is_sx ? ((src_sz == 1) ? 0xBE : 0xBF) : ((src_sz == 1) ? 0xB6 : 0xB7);
        apply_reg_field(&es, o0->reg);
        if (o1->kind == X86_OP_REG) apply_rm_reg(&es, o1->reg);
        else {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        }
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 9. PUSH / POP ==== */
    if ((strcmp(mn, "push") == 0 || strcmp(mn, "pop") == 0) && nops == 1) {
        bool is_push = (strcmp(mn, "push") == 0);
        if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_SEG) {
            int sn = o0->reg.num;
            if (mode_bits == 64 && sn < 4) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' of ES/CS/SS/DS is illegal in 64-bit mode", mn);
                return false;
            }
            if (!is_push && sn == 1) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'pop cs' is illegal");
                return false;
            }
            EmitSpec es = base;
            if (sn == 4) { es.op_len = 2; es.op[0] = 0x0F; es.op[1] = is_push ? 0xA0 : 0xA1; }
            else if (sn == 5) { es.op_len = 2; es.op[0] = 0x0F; es.op[1] = is_push ? 0xA8 : 0xA9; }
            else {
                static const uint8_t p[4] = { 0x06, 0x0E, 0x16, 0x1E };
                static const uint8_t q[4] = { 0x07, 0x00, 0x17, 0x1F };
                es.op_len = 1; es.op[0] = is_push ? p[sn] : q[sn];
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
            int sz = reg_size_bytes(o0->reg);
            if (sz == 1 || (mode_bits == 64 && sz == 4) || (mode_bits != 64 && sz == 8)) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "cannot '%s' %d-bit register in %d-bit mode", mn, sz * 8, mode_bits);
                return false;
            }
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, true);
            es.op_len = 1;
            es.op[0] = (uint8_t)((is_push ? 0x50 : 0x58) + (o0->reg.num & 7));
            if (o0->reg.num >= 8) es.rex_b = true;
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (o0->kind == X86_OP_MEM) {
            int sz = o0->size_hint ? o0->size_hint : (mode_bits / 8);
            if (sz == 1 || (mode_bits == 64 && sz == 4)) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "illegal memory size %d-bit for '%s' in %d-bit mode", sz * 8, mn, mode_bits);
                return false;
            }
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, true);
            es.op_len = 1;
            es.op[0] = is_push ? 0xFF : 0x8F;
            es.modrm_reg = is_push ? 6 : 0;
            apply_rm_mem(&es, &m);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (is_push && o0->kind == X86_OP_IMM) {
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            int iw = (mode_bits == 16) ? 2 : 4;
            if (o0->size_hint == 1) iw = 1;
            else if (o0->size_hint == 2) iw = 2;
            else if (o0->size_hint == 4) iw = 4;
            if (o0->size_hint != 2 && o0->size_hint != 4 && !imm.label_dep && !unres && i128_fits_signed(imm.val, 8)) {
                EmitSpec es = base;
                es.op_len = 1; es.op[0] = 0x6A;
                es.imm_bytes = 1; es.imm_val = (uint64_t)(uint8_t)i128_to_i64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            if (o0->size_hint != 1) {
                int w = (iw == 1) ? ((mode_bits == 16) ? 2 : 4) : iw;
                if (!unres && !imm_fits_width(imm.val, w, mode_bits == 64)) {
                    char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                    if (report_errors) diag_error(&ctx->diags, o0->loc, "push immediate %s out of range", vbuf);
                    return false;
                }
                EmitSpec es = base;
                if (mode_bits != 64) apply_osize(&es, mode_bits, w, false);
                else if (w == 2) es.need_66 = true;
                es.op_len = 1; es.op[0] = 0x68;
                es.imm_bytes = w; es.imm_val = i128_to_u64(imm.val);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            goto done;
        }
    }

    /* ==== 10. INC / DEC / NOT / NEG / MUL / DIV / IDIV / IMUL ==== */
    if ((strcmp(mn, "inc") == 0 || strcmp(mn, "dec") == 0) && nops == 1) {
        bool is_dec = (strcmp(mn, "dec") == 0);
        int sz = (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) ? reg_size_bytes(o0->reg) :
                 (o0->kind == X86_OP_MEM) ? o0->size_hint : 0;
        if (sz == 0) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "ambiguous operand size for '%s'; specify byte, word, dword, or qword", mn);
            return false;
        }
        /* Short 40+rd / 48+rd in 16/32-bit mode only! */
        if (mode_bits != 64 && o0->kind == X86_OP_REG && sz >= 2) {
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1;
            es.op[0] = (uint8_t)((is_dec ? 0x48 : 0x40) + o0->reg.num);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        }
        {
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1; es.op[0] = (sz == 1) ? 0xFE : 0xFF;
            es.modrm_reg = is_dec ? 1 : 0;
            if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
            else {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        }
        goto done;
    }

    if ((strcmp(mn, "not") == 0 || strcmp(mn, "neg") == 0 || strcmp(mn, "mul") == 0 ||
         strcmp(mn, "div") == 0 || strcmp(mn, "idiv") == 0 || (strcmp(mn, "imul") == 0 && nops == 1)) && nops == 1) {
        int ext = (strcmp(mn, "not") == 0) ? 2 : (strcmp(mn, "neg") == 0) ? 3 :
                  (strcmp(mn, "mul") == 0) ? 4 : (strcmp(mn, "imul") == 0) ? 5 :
                  (strcmp(mn, "div") == 0) ? 6 : 7;
        int sz = (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) ? reg_size_bytes(o0->reg) :
                 (o0->kind == X86_OP_MEM) ? o0->size_hint : 0;
        if (sz == 0) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "ambiguous operand size for '%s'; specify byte, word, dword, or qword", mn);
            return false;
        }
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 1; es.op[0] = (sz == 1) ? 0xF6 : 0xF7;
        es.modrm_reg = (uint8_t)ext;
        if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
        else {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        }
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* IMUL 2-op and 3-op forms */
    if (strcmp(mn, "imul") == 0 && (nops == 2 || nops == 3) && o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
        int sz = reg_size_bytes(o0->reg);
        if (sz < 2) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "2/3-operand 'imul' requires 16-, 32-, or 64-bit register");
            return false;
        }
        if (nops == 2 && o1->kind != X86_OP_IMM) {
            /* 0F AF /r */
            if (o1->kind == X86_OP_REG && reg_size_bytes(o1->reg) != sz) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in 'imul'");
                return false;
            }
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0xAF;
            apply_reg_field(&es, o0->reg);
            if (o1->kind == X86_OP_REG) apply_rm_reg(&es, o1->reg);
            else {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            }
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        /* 6B /r ib or 69 /r id */
        const X86Operand *rmop = (nops == 3) ? o1 : o0;
        const X86Operand *immop = (nops == 3) ? o2 : o1;
        if (immop->kind != X86_OP_IMM) goto unsupported;
        EvalResult imm;
        bool unres = false;
        if (!asm_eval_expr(ctx, immop->imm, stmt->module_idx, stmt->scope_label_idx,
                           insn_addr, allow_unresolved, &unres, &imm)) return false;
        int iw = (sz == 8) ? 4 : sz;
        if (!unres && !imm_fits_width(imm.val, iw, sz == 8)) {
            char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
            if (report_errors) diag_error(&ctx->diags, immop->loc, "immediate %s out of range for 'imul'", vbuf);
            return false;
        }
        EncMem m;
        if (rmop->kind == X86_OP_MEM) {
            if (!resolve_mem(ctx, stmt, insn, rmop, allow_unresolved, report_errors, &m) || !m.valid) return false;
        }
        if (!imm.label_dep && !unres && i128_fits_signed(imm.val, 8)) {
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1; es.op[0] = 0x6B;
            apply_reg_field(&es, o0->reg);
            if (rmop->kind == X86_OP_REG) apply_rm_reg(&es, rmop->reg);
            else apply_rm_mem(&es, &m);
            es.imm_bytes = 1; es.imm_val = (uint64_t)(uint8_t)i128_to_i64(imm.val);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        }
        {
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1; es.op[0] = 0x69;
            apply_reg_field(&es, o0->reg);
            if (rmop->kind == X86_OP_REG) apply_rm_reg(&es, rmop->reg);
            else apply_rm_mem(&es, &m);
            es.imm_bytes = iw; es.imm_val = i128_to_u64(imm.val);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        }
        goto done;
    }

    /* ==== 11. Shifts & Rotates: rol(0), ror(1), rcl(2), rcr(3), shl/sal(4), shr(5), sar(7) ==== */
    {
        int sh_ext = -1;
        if (strcmp(mn, "rol") == 0) sh_ext = 0;
        else if (strcmp(mn, "ror") == 0) sh_ext = 1;
        else if (strcmp(mn, "rcl") == 0) sh_ext = 2;
        else if (strcmp(mn, "rcr") == 0) sh_ext = 3;
        else if (strcmp(mn, "shl") == 0 || strcmp(mn, "sal") == 0) sh_ext = 4;
        else if (strcmp(mn, "shr") == 0) sh_ext = 5;
        else if (strcmp(mn, "sar") == 0) sh_ext = 7;
        if (sh_ext >= 0 && nops == 2) {
            int sz = (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) ? reg_size_bytes(o0->reg) :
                     (o0->kind == X86_OP_MEM) ? o0->size_hint : 0;
            if (sz == 0) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "ambiguous operand size for '%s'; specify byte, word, dword, or qword", mn);
                return false;
            }
            EncMem m;
            if (o0->kind == X86_OP_MEM) {
                if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            }
            if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_GP8 && o1->reg.num == 1) { /* cl */
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1; es.op[0] = (sz == 1) ? 0xD2 : 0xD3;
                es.modrm_reg = (uint8_t)sh_ext;
                if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                else apply_rm_mem(&es, &m);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (o1->kind == X86_OP_IMM) {
                EvalResult imm;
                bool unres = false;
                if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                                   insn_addr, allow_unresolved, &unres, &imm)) return false;
                if (!unres && !i128_fits_unsigned(imm.val, 8)) {
                    char vbuf[64]; i128_format(imm.val, vbuf, sizeof(vbuf));
                    if (report_errors) diag_error(&ctx->diags, o1->loc, "shift count %s out of range [0, 255]", vbuf);
                    return false;
                }
                if (!imm.label_dep && !unres && i128_eq(imm.val, i128_from_i64(1))) {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1; es.op[0] = (sz == 1) ? 0xD0 : 0xD1;
                    es.modrm_reg = (uint8_t)sh_ext;
                    if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                    else apply_rm_mem(&es, &m);
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }
                {
                    EmitSpec es = base;
                    apply_osize(&es, mode_bits, sz, false);
                    es.op_len = 1; es.op[0] = (sz == 1) ? 0xC0 : 0xC1;
                    es.modrm_reg = (uint8_t)sh_ext;
                    if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                    else apply_rm_mem(&es, &m);
                    es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val);
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                }
                goto done;
            }
        }
    }

    /* ==== 12. BSF / BSR / TZCNT / LZCNT / POPCNT / BT / BTS / BTR / BTC ==== */
    if ((strcmp(mn, "bsf") == 0 || strcmp(mn, "bsr") == 0 ||
         strcmp(mn, "tzcnt") == 0 || strcmp(mn, "lzcnt") == 0 || strcmp(mn, "popcnt") == 0) &&
        nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
        int sz = reg_size_bytes(o0->reg);
        if (sz < 2) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' requires 16-, 32-, or 64-bit operands", mn);
            return false;
        }
        if (o1->kind == X86_OP_REG && reg_size_bytes(o1->reg) != sz) {
            if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in '%s'", mn);
            return false;
        }
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 2; es.op[0] = 0x0F;
        if (strcmp(mn, "bsf") == 0) es.op[1] = 0xBC;
        else if (strcmp(mn, "bsr") == 0) es.op[1] = 0xBD;
        else if (strcmp(mn, "tzcnt") == 0) { es.mand_pfx = 0xF3; es.op[1] = 0xBC; }
        else if (strcmp(mn, "lzcnt") == 0) { es.mand_pfx = 0xF3; es.op[1] = 0xBD; }
        else { es.mand_pfx = 0xF3; es.op[1] = 0xB8; }
        apply_reg_field(&es, o0->reg);
        if (o1->kind == X86_OP_REG) apply_rm_reg(&es, o1->reg);
        else if (o1->kind == X86_OP_MEM) {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    if ((strcmp(mn, "bt") == 0 || strcmp(mn, "bts") == 0 || strcmp(mn, "btr") == 0 || strcmp(mn, "btc") == 0) && nops == 2) {
        int bidx = (strcmp(mn, "bt") == 0) ? 0 : (strcmp(mn, "bts") == 0) ? 1 : (strcmp(mn, "btr") == 0) ? 2 : 3;
        static const uint8_t bt_reg_op[4] = { 0xA3, 0xAB, 0xB3, 0xBB };
        static const uint8_t bt_imm_ext[4] = { 4, 5, 6, 7 };
        int sz = (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) ? reg_size_bytes(o0->reg) :
                 (o0->kind == X86_OP_MEM) ? (o0->size_hint ? o0->size_hint : (o1->kind == X86_OP_REG ? reg_size_bytes(o1->reg) : 0)) : 0;
        if (sz < 2) {
            if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' requires 16-, 32-, or 64-bit operand (specify word/dword/qword)", mn);
            return false;
        }
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 2; es.op[0] = 0x0F;
        if (o1->kind == X86_OP_REG && reg_is_gp(o1->reg) && reg_size_bytes(o1->reg) == sz) {
            es.op[1] = bt_reg_op[bidx];
            apply_reg_field(&es, o1->reg);
        } else if (o1->kind == X86_OP_IMM) {
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            if (!unres && !i128_fits_unsigned(imm.val, 8)) {
                if (report_errors) diag_error(&ctx->diags, o1->loc, "bit index out of range [0, 255]");
                return false;
            }
            es.op[1] = 0xBA;
            es.modrm_reg = bt_imm_ext[bidx];
            es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val);
        } else goto unsupported;
        if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
        else {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        }
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 13. CMOVcc & SETcc ==== */
    if (strncmp(mn, "cmov", 4) == 0 && nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
        int cc = parse_x86_cc(mn + 4);
        if (cc >= 0) {
            int sz = reg_size_bytes(o0->reg);
            if (sz < 2) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "'%s' requires 16-, 32-, or 64-bit operands", mn);
                return false;
            }
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 2; es.op[0] = 0x0F; es.op[1] = (uint8_t)(0x40 + cc);
            apply_reg_field(&es, o0->reg);
            if (o1->kind == X86_OP_REG && reg_size_bytes(o1->reg) == sz) apply_rm_reg(&es, o1->reg);
            else if (o1->kind == X86_OP_MEM) {
                EncMem m;
                if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            } else goto unsupported;
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
    }

    if (strncmp(mn, "set", 3) == 0 && nops == 1) {
        int cc = parse_x86_cc(mn + 3);
        if (cc >= 0) {
            if ((o0->kind == X86_OP_REG && reg_size_bytes(o0->reg) == 1) ||
                (o0->kind == X86_OP_MEM && (o0->size_hint == 0 || o0->size_hint == 1))) {
                EmitSpec es = base;
                es.op_len = 2; es.op[0] = 0x0F; es.op[1] = (uint8_t)(0x90 + cc);
                es.modrm_reg = 0;
                if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                else {
                    EncMem m;
                    if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                }
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
    }

    /* ==== 14. XCHG, BSWAP, XADD, CMPXCHG ==== */
    if (strcmp(mn, "xchg") == 0 && nops == 2) {
        if (o0->kind == X86_OP_REG && o1->kind == X86_OP_REG && reg_is_gp(o0->reg) && reg_is_gp(o1->reg)) {
            int sz = reg_size_bytes(o0->reg);
            if (sz != reg_size_bytes(o1->reg)) {
                if (report_errors) diag_error(&ctx->diags, insn->loc, "operand size mismatch in 'xchg'");
                return false;
            }
            /* Short 90+rd with AX/EAX/RAX (note: in 64-bit mode, xchg eax, eax is NOT 90!) */
            if (sz >= 2) {
                for (int side = 0; side < 2; side++) {
                    X86Reg a = (side == 0) ? o0->reg : o1->reg;
                    X86Reg b = (side == 0) ? o1->reg : o0->reg;
                    if (a.num == 0 && !(mode_bits == 64 && sz == 4 && b.num == 0)) {
                        EmitSpec es = base;
                        apply_osize(&es, mode_bits, sz, false);
                        es.op_len = 1; es.op[0] = (uint8_t)(0x90 + (b.num & 7));
                        if (b.num >= 8) es.rex_b = true;
                        X86Cand c;
                        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                    }
                }
            }
            for (int dir = 0; dir < 2; dir++) {
                EmitSpec es = base;
                apply_osize(&es, mode_bits, sz, false);
                es.op_len = 1; es.op[0] = (sz == 1) ? 0x86 : 0x87;
                apply_rm_reg(&es, dir == 0 ? o0->reg : o1->reg);
                apply_reg_field(&es, dir == 0 ? o1->reg : o0->reg);
                X86Cand c;
                if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            }
            goto done;
        }
        if ((o0->kind == X86_OP_MEM && o1->kind == X86_OP_REG && reg_is_gp(o1->reg)) ||
            (o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_MEM)) {
            const X86Operand *rop = (o0->kind == X86_OP_REG) ? o0 : o1;
            const X86Operand *mop = (o0->kind == X86_OP_MEM) ? o0 : o1;
            int sz = reg_size_bytes(rop->reg);
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, mop, allow_unresolved, report_errors, &m) || !m.valid) return false;
            EmitSpec es = base;
            apply_osize(&es, mode_bits, sz, false);
            es.op_len = 1; es.op[0] = (sz == 1) ? 0x86 : 0x87;
            apply_reg_field(&es, rop->reg);
            apply_rm_mem(&es, &m);
            X86Cand c;
            if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
    }

    if (strcmp(mn, "bswap") == 0 && nops == 1 && o0->kind == X86_OP_REG &&
        (o0->reg.cls == X86_REG_GP32 || o0->reg.cls == X86_REG_GP64)) {
        EmitSpec es = base;
        apply_osize(&es, mode_bits, reg_size_bytes(o0->reg), false);
        es.op_len = 2; es.op[0] = 0x0F; es.op[1] = (uint8_t)(0xC8 + (o0->reg.num & 7));
        if (o0->reg.num >= 8) es.rex_b = true;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    if ((strcmp(mn, "xadd") == 0 || strcmp(mn, "cmpxchg") == 0) && nops == 2 &&
        o1->kind == X86_OP_REG && reg_is_gp(o1->reg)) {
        int sz = reg_size_bytes(o1->reg);
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 2; es.op[0] = 0x0F;
        es.op[1] = (strcmp(mn, "xadd") == 0) ? ((sz == 1) ? 0xC0 : 0xC1) : ((sz == 1) ? 0xB0 : 0xB1);
        apply_reg_field(&es, o1->reg);
        if (o0->kind == X86_OP_REG && reg_size_bytes(o0->reg) == sz) apply_rm_reg(&es, o0->reg);
        else if (o0->kind == X86_OP_MEM) {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 15. IN / OUT ==== */
    if (strcmp(mn, "in") == 0 && nops == 2 && o0->kind == X86_OP_REG && o0->reg.num == 0 &&
        (o0->reg.cls == X86_REG_GP8 || o0->reg.cls == X86_REG_GP16 || o0->reg.cls == X86_REG_GP32)) {
        int sz = reg_size_bytes(o0->reg);
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_GP16 && o1->reg.num == 2) { /* dx */
            es.op_len = 1; es.op[0] = (sz == 1) ? 0xEC : 0xED;
        } else if (o1->kind == X86_OP_IMM) {
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            if (!unres && !i128_fits_unsigned(imm.val, 8)) {
                if (report_errors) diag_error(&ctx->diags, o1->loc, "port number out of range [0, 255]");
                return false;
            }
            es.op_len = 1; es.op[0] = (sz == 1) ? 0xE4 : 0xE5;
            es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    if (strcmp(mn, "out") == 0 && nops == 2 && o1->kind == X86_OP_REG && o1->reg.num == 0 &&
        (o1->reg.cls == X86_REG_GP8 || o1->reg.cls == X86_REG_GP16 || o1->reg.cls == X86_REG_GP32)) {
        int sz = reg_size_bytes(o1->reg);
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_GP16 && o0->reg.num == 2) { /* dx */
            es.op_len = 1; es.op[0] = (sz == 1) ? 0xEE : 0xEF;
        } else if (o0->kind == X86_OP_IMM) {
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o0->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            if (!unres && !i128_fits_unsigned(imm.val, 8)) {
                if (report_errors) diag_error(&ctx->diags, o0->loc, "port number out of range [0, 255]");
                return false;
            }
            es.op_len = 1; es.op[0] = (sz == 1) ? 0xE6 : 0xE7;
            es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 16. System memory/reg ops: lgdt, lidt, sgdt, sidt, lldt, ltr, invlpg, lmsw, smsw ==== */
    if (nops == 1 && (strcmp(mn, "lgdt") == 0 || strcmp(mn, "lidt") == 0 ||
                      strcmp(mn, "sgdt") == 0 || strcmp(mn, "sidt") == 0 ||
                      strcmp(mn, "invlpg") == 0)) {
        if (o0->kind != X86_OP_MEM) goto unsupported;
        EncMem m;
        if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
        EmitSpec es = base;
        es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x01;
        es.modrm_reg = (strcmp(mn, "sgdt") == 0) ? 0 : (strcmp(mn, "sidt") == 0) ? 1 :
                       (strcmp(mn, "lgdt") == 0) ? 2 : (strcmp(mn, "lidt") == 0) ? 3 : 7;
        apply_rm_mem(&es, &m);
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }
    if (nops == 1 && (strcmp(mn, "lldt") == 0 || strcmp(mn, "ltr") == 0 ||
                      strcmp(mn, "sldt") == 0 || strcmp(mn, "str") == 0)) {
        EmitSpec es = base;
        es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x00;
        es.modrm_reg = (strcmp(mn, "sldt") == 0) ? 0 : (strcmp(mn, "str") == 0) ? 1 :
                       (strcmp(mn, "lldt") == 0) ? 2 : 3;
        if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_GP16) apply_rm_reg(&es, o0->reg);
        else if (o0->kind == X86_OP_MEM) {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 17. SHLD / SHRD ==== */
    if ((strcmp(mn, "shld") == 0 || strcmp(mn, "shrd") == 0) && nops == 3 &&
        o1->kind == X86_OP_REG && reg_is_gp(o1->reg) && reg_size_bytes(o1->reg) >= 2) {
        int sz = reg_size_bytes(o1->reg);
        bool is_shrd = (strcmp(mn, "shrd") == 0);
        EmitSpec es = base;
        apply_osize(&es, mode_bits, sz, false);
        es.op_len = 2; es.op[0] = 0x0F;
        apply_reg_field(&es, o1->reg);
        if (o0->kind == X86_OP_REG && reg_size_bytes(o0->reg) == sz) apply_rm_reg(&es, o0->reg);
        else if (o0->kind == X86_OP_MEM) {
            EncMem m;
            if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
            apply_rm_mem(&es, &m);
        } else goto unsupported;
        if (o2->kind == X86_OP_REG && o2->reg.cls == X86_REG_GP8 && o2->reg.num == 1) {
            es.op[1] = is_shrd ? 0xAD : 0xA5;
        } else if (o2->kind == X86_OP_IMM) {
            EvalResult imm;
            bool unres = false;
            if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx,
                               insn_addr, allow_unresolved, &unres, &imm)) return false;
            if (!unres && !i128_fits_unsigned(imm.val, 8)) {
                if (report_errors) diag_error(&ctx->diags, o2->loc, "shift count out of range [0, 255]");
                return false;
            }
            es.op[1] = is_shrd ? 0xAC : 0xA4;
            es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val);
        } else goto unsupported;
        X86Cand c;
        if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
        goto done;
    }

    /* ==== 18. SSE2 / SSE3 / SSSE3 / SSE4.1 & VEX (AVX / AVX2 / FMA3) ==== */
    {
        const X86Operand *o3 = nops > 3 ? &insn->ops[3] : NULL;
        /* Helper table: map=1(0F), 2(0F38), 3(0F3A); pp=0(NP), 1(66), 2(F3), 3(F2) */
        typedef struct {
            const char *name;
            uint8_t map;
            uint8_t pp;
            uint8_t op;
            uint8_t store_op; /* non-zero if mem, reg store exists */
            bool has_imm8;    /* requires trailing imm8 */
            bool is_2op_vex;  /* true for 2-op VEX (unary/move/cmp/broadcast), false for 3-op VEX */
            bool allow_256;   /* true if ymm allowed in VEX form */
            uint8_t vex_w;    /* W bit for VEX (0 or 1) */
        } SimdEntry;

        static const SimdEntry simd_tbl[] = {
            /* Moves */
            { "movaps",    1, 0, 0x28, 0x29, false, true,  true,  0 },
            { "movapd",    1, 1, 0x28, 0x29, false, true,  true,  0 },
            { "movups",    1, 0, 0x10, 0x11, false, true,  true,  0 },
            { "movupd",    1, 1, 0x10, 0x11, false, true,  true,  0 },
            { "movdqa",    1, 1, 0x6F, 0x7F, false, true,  true,  0 },
            { "movdqu",    1, 2, 0x6F, 0x7F, false, true,  true,  0 },
            { "movss",     1, 2, 0x10, 0x11, false, true,  false, 0 },
            { "movsd",     1, 3, 0x10, 0x11, false, true,  false, 0 },
            { "movhlps",   1, 0, 0x12, 0x00, false, false, false, 0 },
            { "movlhps",   1, 0, 0x16, 0x00, false, false, false, 0 },
            { "movlps",    1, 0, 0x12, 0x13, false, false, false, 0 },
            { "movlpd",    1, 1, 0x12, 0x13, false, false, false, 0 },
            { "movhps",    1, 0, 0x16, 0x17, false, false, false, 0 },
            { "movhpd",    1, 1, 0x16, 0x17, false, false, false, 0 },
            /* Packed & Scalar FP ALU */
            { "addps",     1, 0, 0x58, 0x00, false, false, true,  0 },
            { "addpd",     1, 1, 0x58, 0x00, false, false, true,  0 },
            { "addss",     1, 2, 0x58, 0x00, false, false, false, 0 },
            { "addsd",     1, 3, 0x58, 0x00, false, false, false, 0 },
            { "subps",     1, 0, 0x5C, 0x00, false, false, true,  0 },
            { "subpd",     1, 1, 0x5C, 0x00, false, false, true,  0 },
            { "subss",     1, 2, 0x5C, 0x00, false, false, false, 0 },
            { "subsd",     1, 3, 0x5C, 0x00, false, false, false, 0 },
            { "mulps",     1, 0, 0x59, 0x00, false, false, true,  0 },
            { "mulpd",     1, 1, 0x59, 0x00, false, false, true,  0 },
            { "mulss",     1, 2, 0x59, 0x00, false, false, false, 0 },
            { "mulsd",     1, 3, 0x59, 0x00, false, false, false, 0 },
            { "divps",     1, 0, 0x5E, 0x00, false, false, true,  0 },
            { "divpd",     1, 1, 0x5E, 0x00, false, false, true,  0 },
            { "divss",     1, 2, 0x5E, 0x00, false, false, false, 0 },
            { "divsd",     1, 3, 0x5E, 0x00, false, false, false, 0 },
            { "minps",     1, 0, 0x5D, 0x00, false, false, true,  0 },
            { "minpd",     1, 1, 0x5D, 0x00, false, false, true,  0 },
            { "minss",     1, 2, 0x5D, 0x00, false, false, false, 0 },
            { "minsd",     1, 3, 0x5D, 0x00, false, false, false, 0 },
            { "maxps",     1, 0, 0x5F, 0x00, false, false, true,  0 },
            { "maxpd",     1, 1, 0x5F, 0x00, false, false, true,  0 },
            { "maxss",     1, 2, 0x5F, 0x00, false, false, false, 0 },
            { "maxsd",     1, 3, 0x5F, 0x00, false, false, false, 0 },
            { "sqrtps",    1, 0, 0x51, 0x00, false, true,  true,  0 },
            { "sqrtpd",    1, 1, 0x51, 0x00, false, true,  true,  0 },
            { "sqrtss",    1, 2, 0x51, 0x00, false, false, false, 0 },
            { "sqrtsd",    1, 3, 0x51, 0x00, false, false, false, 0 },
            { "rsqrtps",   1, 0, 0x52, 0x00, false, true,  true,  0 },
            { "rsqrtss",   1, 2, 0x52, 0x00, false, false, false, 0 },
            { "rcpps",     1, 0, 0x53, 0x00, false, true,  true,  0 },
            { "rcpss",     1, 2, 0x53, 0x00, false, false, false, 0 },
            { "andps",     1, 0, 0x54, 0x00, false, false, true,  0 },
            { "andpd",     1, 1, 0x54, 0x00, false, false, true,  0 },
            { "andnps",    1, 0, 0x55, 0x00, false, false, true,  0 },
            { "andnpd",    1, 1, 0x55, 0x00, false, false, true,  0 },
            { "orps",      1, 0, 0x56, 0x00, false, false, true,  0 },
            { "orpd",      1, 1, 0x56, 0x00, false, false, true,  0 },
            { "xorps",     1, 0, 0x57, 0x00, false, false, true,  0 },
            { "xorpd",     1, 1, 0x57, 0x00, false, false, true,  0 },
            { "ucomiss",   1, 0, 0x2E, 0x00, false, true,  false, 0 },
            { "ucomisd",   1, 1, 0x2E, 0x00, false, true,  false, 0 },
            { "comiss",    1, 0, 0x2F, 0x00, false, true,  false, 0 },
            { "comisd",    1, 1, 0x2F, 0x00, false, true,  false, 0 },
            { "cmpps",     1, 0, 0xC2, 0x00, true,  false, true,  0 },
            { "cmppd",     1, 1, 0xC2, 0x00, true,  false, true,  0 },
            { "cmpss",     1, 2, 0xC2, 0x00, true,  false, false, 0 },
            { "cmpsd",     1, 3, 0xC2, 0x00, true,  false, false, 0 },
            { "shufps",    1, 0, 0xC6, 0x00, true,  false, true,  0 },
            { "shufpd",    1, 1, 0xC6, 0x00, true,  false, true,  0 },
            { "unpcklps",  1, 0, 0x14, 0x00, false, false, true,  0 },
            { "unpcklpd",  1, 1, 0x14, 0x00, false, false, true,  0 },
            { "unpckhps",  1, 0, 0x15, 0x00, false, false, true,  0 },
            { "unpckhpd",  1, 1, 0x15, 0x00, false, false, true,  0 },
            { "haddps",    1, 3, 0x7C, 0x00, false, false, true,  0 },
            { "haddpd",    1, 1, 0x7C, 0x00, false, false, true,  0 },
            { "hsubps",    1, 3, 0x7D, 0x00, false, false, true,  0 },
            { "hsubpd",    1, 1, 0x7D, 0x00, false, false, true,  0 },
            { "roundps",   3, 1, 0x08, 0x00, true,  true,  true,  0 },
            { "roundpd",   3, 1, 0x09, 0x00, true,  true,  true,  0 },
            { "roundss",   3, 1, 0x0A, 0x00, true,  false, false, 0 },
            { "roundsd",   3, 1, 0x0B, 0x00, true,  false, false, 0 },
            { "blendps",   3, 1, 0x0C, 0x00, true,  false, true,  0 },
            { "blendpd",   3, 1, 0x0D, 0x00, true,  false, true,  0 },
            { "dpps",      3, 1, 0x40, 0x00, true,  false, true,  0 },
            { "dppd",      3, 1, 0x41, 0x00, true,  false, false, 0 },
            /* Conversions (xmm/ymm <-> xmm/ymm) */
            { "cvtss2sd",  1, 2, 0x5A, 0x00, false, false, false, 0 },
            { "cvtsd2ss",  1, 3, 0x5A, 0x00, false, false, false, 0 },
            { "cvtps2pd",  1, 0, 0x5A, 0x00, false, true,  true,  0 },
            { "cvtpd2ps",  1, 1, 0x5A, 0x00, false, true,  true,  0 },
            { "cvtdq2ps",  1, 0, 0x5B, 0x00, false, true,  true,  0 },
            { "cvtps2dq",  1, 1, 0x5B, 0x00, false, true,  true,  0 },
            { "cvttps2dq", 1, 2, 0x5B, 0x00, false, true,  true,  0 },
            { "cvtdq2pd",  1, 2, 0xE6, 0x00, false, true,  true,  0 },
            { "cvtpd2dq",  1, 3, 0xE6, 0x00, false, true,  true,  0 },
            { "cvttpd2dq", 1, 1, 0xE6, 0x00, false, true,  true,  0 },
            /* Packed Integer ALU, Compare, Shuffle, Blend, Permute */
            { "paddb",     1, 1, 0xFC, 0x00, false, false, true,  0 },
            { "paddw",     1, 1, 0xFD, 0x00, false, false, true,  0 },
            { "paddd",     1, 1, 0xFE, 0x00, false, false, true,  0 },
            { "paddq",     1, 1, 0xD4, 0x00, false, false, true,  0 },
            { "psubb",     1, 1, 0xF8, 0x00, false, false, true,  0 },
            { "psubw",     1, 1, 0xF9, 0x00, false, false, true,  0 },
            { "psubd",     1, 1, 0xFA, 0x00, false, false, true,  0 },
            { "psubq",     1, 1, 0xFB, 0x00, false, false, true,  0 },
            { "paddsb",    1, 1, 0xEC, 0x00, false, false, true,  0 },
            { "paddsw",    1, 1, 0xED, 0x00, false, false, true,  0 },
            { "paddusb",   1, 1, 0xDC, 0x00, false, false, true,  0 },
            { "paddusw",   1, 1, 0xDD, 0x00, false, false, true,  0 },
            { "psubsb",    1, 1, 0xE8, 0x00, false, false, true,  0 },
            { "psubsw",    1, 1, 0xE9, 0x00, false, false, true,  0 },
            { "psubusb",   1, 1, 0xD8, 0x00, false, false, true,  0 },
            { "psubusw",   1, 1, 0xD9, 0x00, false, false, true,  0 },
            { "pmullw",    1, 1, 0xD5, 0x00, false, false, true,  0 },
            { "pmulhw",    1, 1, 0xE5, 0x00, false, false, true,  0 },
            { "pmulhuw",   1, 1, 0xE4, 0x00, false, false, true,  0 },
            { "pmuludq",   1, 1, 0xF4, 0x00, false, false, true,  0 },
            { "pmaddwd",   1, 1, 0xF5, 0x00, false, false, true,  0 },
            { "pmulld",    2, 1, 0x40, 0x00, false, false, true,  0 },
            { "pand",      1, 1, 0xDB, 0x00, false, false, true,  0 },
            { "pandn",     1, 1, 0xDF, 0x00, false, false, true,  0 },
            { "por",       1, 1, 0xEB, 0x00, false, false, true,  0 },
            { "pxor",      1, 1, 0xEF, 0x00, false, false, true,  0 },
            { "pcmpeqb",   1, 1, 0x74, 0x00, false, false, true,  0 },
            { "pcmpeqw",   1, 1, 0x75, 0x00, false, false, true,  0 },
            { "pcmpeqd",   1, 1, 0x76, 0x00, false, false, true,  0 },
            { "pcmpeqq",   2, 1, 0x29, 0x00, false, false, true,  0 },
            { "pcmpgtb",   1, 1, 0x64, 0x00, false, false, true,  0 },
            { "pcmpgtw",   1, 1, 0x65, 0x00, false, false, true,  0 },
            { "pcmpgtd",   1, 1, 0x66, 0x00, false, false, true,  0 },
            { "pcmpgtq",   2, 1, 0x37, 0x00, false, false, true,  0 },
            { "pminub",    1, 1, 0xDA, 0x00, false, false, true,  0 },
            { "pmaxub",    1, 1, 0xDE, 0x00, false, false, true,  0 },
            { "pminsw",    1, 1, 0xEA, 0x00, false, false, true,  0 },
            { "pmaxsw",    1, 1, 0xEE, 0x00, false, false, true,  0 },
            { "pminsb",    2, 1, 0x38, 0x00, false, false, true,  0 },
            { "pminsd",    2, 1, 0x39, 0x00, false, false, true,  0 },
            { "pminuw",    2, 1, 0x3A, 0x00, false, false, true,  0 },
            { "pminud",    2, 1, 0x3B, 0x00, false, false, true,  0 },
            { "pmaxsb",    2, 1, 0x3C, 0x00, false, false, true,  0 },
            { "pmaxsd",    2, 1, 0x3D, 0x00, false, false, true,  0 },
            { "pmaxuw",    2, 1, 0x3E, 0x00, false, false, true,  0 },
            { "pmaxud",    2, 1, 0x3F, 0x00, false, false, true,  0 },
            { "pabsb",     2, 1, 0x1C, 0x00, false, true,  true,  0 },
            { "pabsw",     2, 1, 0x1D, 0x00, false, true,  true,  0 },
            { "pabsd",     2, 1, 0x1E, 0x00, false, true,  true,  0 },
            { "pshufb",    2, 1, 0x00, 0x00, false, false, true,  0 },
            { "ptest",     2, 1, 0x17, 0x00, false, true,  true,  0 },
            { "punpcklbw", 1, 1, 0x60, 0x00, false, false, true,  0 },
            { "punpcklwd", 1, 1, 0x61, 0x00, false, false, true,  0 },
            { "punpckldq", 1, 1, 0x62, 0x00, false, false, true,  0 },
            { "punpcklqdq",1, 1, 0x6C, 0x00, false, false, true,  0 },
            { "punpckhbw", 1, 1, 0x68, 0x00, false, false, true,  0 },
            { "punpckhwd", 1, 1, 0x69, 0x00, false, false, true,  0 },
            { "punpckhdq", 1, 1, 0x6A, 0x00, false, false, true,  0 },
            { "punpckhqdq",1, 1, 0x6D, 0x00, false, false, true,  0 },
            { "packsswb",  1, 1, 0x63, 0x00, false, false, true,  0 },
            { "packuswb",  1, 1, 0x67, 0x00, false, false, true,  0 },
            { "packssdw",  1, 1, 0x6B, 0x00, false, false, true,  0 },
            { "packusdw",  2, 1, 0x2B, 0x00, false, false, true,  0 },
            { "pshufd",    1, 1, 0x70, 0x00, true,  true,  true,  0 },
            { "pshuflw",   1, 3, 0x70, 0x00, true,  true,  true,  0 },
            { "pshufhw",   1, 2, 0x70, 0x00, true,  true,  true,  0 },
            { "palignr",   3, 1, 0x0F, 0x00, true,  false, true,  0 },
            { "pblendw",   3, 1, 0x0E, 0x00, true,  false, true,  0 },
            { "psadbw",    1, 1, 0xF6, 0x00, false, false, true,  0 },
        };

        bool is_vex_mn = (mn[0] == 'v');
        const char *base_mn = is_vex_mn ? (mn + 1) : mn;
        static const uint8_t pp_to_pfx[4] = { 0x00, 0x66, 0xF3, 0xF2 };

        /* 18a. VEX-only broadcasts, permutes, and FMA3 */
        if (is_vex_mn) {
            /* FMA3: vfmadd/vfmsub/vfnmadd/vfnmsub + 132/213/231 + ps/pd/ss/sd */
            if (strncmp(mn, "vfm", 3) == 0 || strncmp(mn, "vfnm", 4) == 0) {
                bool is_n = (mn[2] == 'n');
                const char *p = is_n ? (mn + 4) : (mn + 3);
                bool is_sub = false;
                if (strncmp(p, "add", 3) == 0) { is_sub = false; p += 3; }
                else if (strncmp(p, "sub", 3) == 0) { is_sub = true; p += 3; }
                else p = NULL;
                if (p && nops == 3 && o0->kind == X86_OP_REG && o1->kind == X86_OP_REG &&
                    (o0->reg.cls == X86_REG_XMM || o0->reg.cls == X86_REG_YMM) &&
                    o0->reg.cls == o1->reg.cls) {
                    uint8_t ord = 0;
                    if (strncmp(p, "132", 3) == 0) { ord = 0x98; p += 3; }
                    else if (strncmp(p, "213", 3) == 0) { ord = 0xA8; p += 3; }
                    else if (strncmp(p, "231", 3) == 0) { ord = 0xB8; p += 3; }
                    if (ord) {
                        bool is_d = false, is_sc = false, valid_s = false;
                        if (strcmp(p, "ps") == 0) { is_d = false; is_sc = false; valid_s = true; }
                        else if (strcmp(p, "pd") == 0) { is_d = true; is_sc = false; valid_s = true; }
                        else if (strcmp(p, "ss") == 0) { is_d = false; is_sc = true; valid_s = true; }
                        else if (strcmp(p, "sd") == 0) { is_d = true; is_sc = true; valid_s = true; }
                        if (valid_s && !(is_sc && o0->reg.cls == X86_REG_YMM)) {
                            uint8_t fop = (uint8_t)(ord + (is_n ? 4 : 0) + (is_sub ? 2 : 0) + (is_sc ? 1 : 0));
                            EmitSpec es = base;
                            es.use_vex = true;
                            es.vex_map = 2; /* 0F 38 */
                            es.vex_pp = 1;  /* 66 */
                            es.vex_w = is_d ? 1 : 0;
                            es.vex_l = (o0->reg.cls == X86_REG_YMM) ? 1 : 0;
                            es.vex_vvvv = (uint8_t)o1->reg.num;
                            es.op_len = 1; es.op[0] = fop;
                            apply_reg_field(&es, o0->reg);
                            if (o2->kind == X86_OP_REG && o2->reg.cls == o0->reg.cls) apply_rm_reg(&es, o2->reg);
                            else if (o2->kind == X86_OP_MEM) {
                                EncMem m;
                                if (!resolve_mem(ctx, stmt, insn, o2, allow_unresolved, report_errors, &m) || !m.valid) return false;
                                apply_rm_mem(&es, &m);
                            } else goto unsupported;
                            X86Cand c;
                            bool rip_ov = false;
                            if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                            else if (rip_ov && report_errors) {
                                diag_error(&ctx->diags, o2->loc, "RIP-relative displacement out of signed 32-bit range");
                                return false;
                            }
                            goto done;
                        }
                    }
                }
            }

            /* Broadcasts: vbroadcastss/sd, vpbroadcastb/w/d/q */
            if (nops == 2 && o0->kind == X86_OP_REG &&
                (o0->reg.cls == X86_REG_XMM || o0->reg.cls == X86_REG_YMM)) {
                int bop = -1;
                bool need_256 = false;
                if (strcmp(mn, "vbroadcastss") == 0) bop = 0x18;
                else if (strcmp(mn, "vbroadcastsd") == 0) { bop = 0x19; need_256 = true; }
                else if (strcmp(mn, "vpbroadcastb") == 0) bop = 0x78;
                else if (strcmp(mn, "vpbroadcastw") == 0) bop = 0x79;
                else if (strcmp(mn, "vpbroadcastd") == 0) bop = 0x58;
                else if (strcmp(mn, "vpbroadcastq") == 0) bop = 0x59;
                if (bop >= 0 && !(need_256 && o0->reg.cls != X86_REG_YMM)) {
                    EmitSpec es = base;
                    es.use_vex = true; es.vex_map = 2; es.vex_pp = 1;
                    es.vex_l = (o0->reg.cls == X86_REG_YMM) ? 1 : 0;
                    es.op_len = 1; es.op[0] = (uint8_t)bop;
                    apply_reg_field(&es, o0->reg);
                    if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM) apply_rm_reg(&es, o1->reg);
                    else if (o1->kind == X86_OP_MEM) {
                        EncMem m;
                        if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        apply_rm_mem(&es, &m);
                    } else goto unsupported;
                    X86Cand c;
                    if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                    goto done;
                }
            }

            /* vpermq ymm, ymm/m, imm8; vpermd ymm, ymm, ymm/m */
            if (strcmp(mn, "vpermq") == 0 && nops == 3 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_YMM &&
                o2->kind == X86_OP_IMM) {
                EvalResult imm; bool unres = false;
                if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &imm)) return false;
                EmitSpec es = base;
                es.use_vex = true; es.vex_map = 3; es.vex_pp = 1; es.vex_w = 1; es.vex_l = 1;
                es.op_len = 1; es.op[0] = 0x00;
                apply_reg_field(&es, o0->reg);
                if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_YMM) apply_rm_reg(&es, o1->reg);
                else if (o1->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val) & 0xFFu;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (strcmp(mn, "vpermd") == 0 && nops == 3 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_YMM &&
                o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_YMM) {
                EmitSpec es = base;
                es.use_vex = true; es.vex_map = 2; es.vex_pp = 1; es.vex_l = 1; es.vex_vvvv = (uint8_t)o1->reg.num;
                es.op_len = 1; es.op[0] = 0x36;
                apply_reg_field(&es, o0->reg);
                if (o2->kind == X86_OP_REG && o2->reg.cls == X86_REG_YMM) apply_rm_reg(&es, o2->reg);
                else if (o2->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o2, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            /* vperm2i128 / vperm2f128 / vinserti128 */
            if ((strcmp(mn, "vperm2i128") == 0 || strcmp(mn, "vperm2f128") == 0 || strcmp(mn, "vinserti128") == 0) &&
                nops == 4 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_YMM &&
                o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_YMM && o3->kind == X86_OP_IMM) {
                bool is_ins = (strcmp(mn, "vinserti128") == 0);
                X86RegClass src2_cls = is_ins ? X86_REG_XMM : X86_REG_YMM;
                EvalResult imm; bool unres = false;
                if (!asm_eval_expr(ctx, o3->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &imm)) return false;
                EmitSpec es = base;
                es.use_vex = true; es.vex_map = 3; es.vex_pp = 1; es.vex_l = 1; es.vex_vvvv = (uint8_t)o1->reg.num;
                es.op_len = 1; es.op[0] = is_ins ? 0x38 : (strcmp(mn, "vperm2i128") == 0 ? 0x46 : 0x06);
                apply_reg_field(&es, o0->reg);
                if (o2->kind == X86_OP_REG && o2->reg.cls == src2_cls) apply_rm_reg(&es, o2->reg);
                else if (o2->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o2, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val) & 0xFFu;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            /* vextracti128 / vextractf128 xmm/m, ymm, imm8 */
            if ((strcmp(mn, "vextracti128") == 0 || strcmp(mn, "vextractf128") == 0) &&
                nops == 3 && o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_YMM &&
                o2->kind == X86_OP_IMM) {
                EvalResult imm; bool unres = false;
                if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &imm)) return false;
                EmitSpec es = base;
                es.use_vex = true; es.vex_map = 3; es.vex_pp = 1; es.vex_l = 1;
                es.op_len = 1; es.op[0] = (strcmp(mn, "vextractf128") == 0) ? 0x19 : 0x39;
                apply_reg_field(&es, o1->reg);
                if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM) apply_rm_reg(&es, o0->reg);
                else if (o0->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                es.imm_bytes = 1; es.imm_val = i128_to_u64(imm.val) & 0xFFu;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }

        /* 18b. General SSE + VEX table lookup */
        for (size_t i = 0; i < sizeof(simd_tbl) / sizeof(simd_tbl[0]); i++) {
            const SimdEntry *se = &simd_tbl[i];
            if (strcmp(base_mn, se->name) != 0) continue;

            if (!is_vex_mn) {
                /* Legacy SSE: 2 ops (or 3 ops with imm8) */
                int expect_n = se->has_imm8 ? 3 : 2;
                if (nops != expect_n) goto unsupported;
                uint8_t imm8 = 0;
                if (se->has_imm8) {
                    if (o2->kind != X86_OP_IMM) goto unsupported;
                    EvalResult iv; bool unres = false;
                    if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                    if (!unres && !i128_fits_unsigned(iv.val, 8)) {
                        if (report_errors) diag_error(&ctx->diags, o2->loc, "immediate out of range [0, 255]");
                        return false;
                    }
                    imm8 = (uint8_t)(i128_to_u64(iv.val) & 0xFFu);
                }
                if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM) {
                    EmitSpec es = base;
                    es.mand_pfx = pp_to_pfx[se->pp];
                    es.op[0] = 0x0F;
                    if (se->map == 1) { es.op_len = 2; es.op[1] = se->op; }
                    else { es.op_len = 3; es.op[1] = (se->map == 2) ? 0x38 : 0x3A; es.op[2] = se->op; }
                    apply_reg_field(&es, o0->reg);
                    if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM) apply_rm_reg(&es, o1->reg);
                    else if (o1->kind == X86_OP_MEM) {
                        EncMem m;
                        if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        apply_rm_mem(&es, &m);
                    } else goto unsupported;
                    if (se->has_imm8) { es.imm_bytes = 1; es.imm_val = imm8; }
                    X86Cand c; bool rip_ov = false;
                    if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                    else if (rip_ov && report_errors) {
                        diag_error(&ctx->diags, o1->loc, "RIP-relative displacement out of signed 32-bit range");
                        return false;
                    }
                    goto done;
                }
                if (se->store_op && !se->has_imm8 && o0->kind == X86_OP_MEM &&
                    o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM) {
                    EncMem m;
                    if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    EmitSpec es = base;
                    es.mand_pfx = pp_to_pfx[se->pp];
                    es.op_len = 2; es.op[0] = 0x0F; es.op[1] = se->store_op;
                    apply_reg_field(&es, o1->reg);
                    apply_rm_mem(&es, &m);
                    X86Cand c; bool rip_ov = false;
                    if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                    else if (rip_ov && report_errors) {
                        diag_error(&ctx->diags, o0->loc, "RIP-relative displacement out of signed 32-bit range");
                        return false;
                    }
                    goto done;
                }
                goto unsupported;
            } else {
                /* VEX encoding */
                /* Special: 3-op vmovss/vmovsd xmm, xmm, xmm */
                if ((strcmp(mn, "vmovss") == 0 || strcmp(mn, "vmovsd") == 0) &&
                    nops == 3 && o0->kind == X86_OP_REG && o1->kind == X86_OP_REG && o2->kind == X86_OP_REG &&
                    o0->reg.cls == X86_REG_XMM && o1->reg.cls == X86_REG_XMM && o2->reg.cls == X86_REG_XMM) {
                    EmitSpec es = base;
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = se->pp; es.vex_vvvv = (uint8_t)o1->reg.num;
                    es.op_len = 1; es.op[0] = 0x10;
                    apply_reg_field(&es, o0->reg); apply_rm_reg(&es, o2->reg);
                    X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                    goto done;
                }
                if (se->is_2op_vex) {
                    int expect_n = se->has_imm8 ? 3 : 2;
                    if (nops != expect_n) goto unsupported;
                    uint8_t imm8 = 0;
                    if (se->has_imm8) {
                        if (o2->kind != X86_OP_IMM) goto unsupported;
                        EvalResult iv; bool unres = false;
                        if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                        imm8 = (uint8_t)(i128_to_u64(iv.val) & 0xFFu);
                    }
                    if (o0->kind == X86_OP_REG && (o0->reg.cls == X86_REG_XMM || o0->reg.cls == X86_REG_YMM)) {
                        bool is256 = (o0->reg.cls == X86_REG_YMM);
                        /* Note: vcvtpd2ps / vcvtpd2dq / vcvttpd2dq have xmm dst and ymm src! */
                        bool half_dst = (strcmp(base_mn, "cvtpd2ps") == 0 || strcmp(base_mn, "cvtpd2dq") == 0 || strcmp(base_mn, "cvttpd2dq") == 0);
                        bool half_src = (strcmp(base_mn, "cvtps2pd") == 0 || strcmp(base_mn, "cvtdq2pd") == 0);
                        if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_YMM && half_dst) is256 = true;
                        if (is256 && !se->allow_256) goto unsupported;
                        EmitSpec es = base;
                        es.use_vex = true; es.vex_map = se->map; es.vex_pp = se->pp;
                        es.vex_w = se->vex_w; es.vex_l = is256 ? 1 : 0;
                        es.op_len = 1; es.op[0] = se->op;
                        apply_reg_field(&es, o0->reg);
                        if (o1->kind == X86_OP_REG) {
                            X86RegClass expect_src = half_src ? X86_REG_XMM : (is256 ? X86_REG_YMM : X86_REG_XMM);
                            if (o1->reg.cls != expect_src) goto unsupported;
                            apply_rm_reg(&es, o1->reg);
                        } else if (o1->kind == X86_OP_MEM) {
                            EncMem m;
                            if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                            apply_rm_mem(&es, &m);
                        } else goto unsupported;
                        if (se->has_imm8) { es.imm_bytes = 1; es.imm_val = imm8; }
                        X86Cand c; bool rip_ov = false;
                        if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                        else if (rip_ov && report_errors) {
                            diag_error(&ctx->diags, o1->loc, "RIP-relative displacement out of signed 32-bit range");
                            return false;
                        }
                        goto done;
                    }
                    if (se->store_op && !se->has_imm8 && o0->kind == X86_OP_MEM &&
                        o1->kind == X86_OP_REG && (o1->reg.cls == X86_REG_XMM || o1->reg.cls == X86_REG_YMM)) {
                        bool is256 = (o1->reg.cls == X86_REG_YMM);
                        if (is256 && !se->allow_256) goto unsupported;
                        EncMem m;
                        if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        EmitSpec es = base;
                        es.use_vex = true; es.vex_map = se->map; es.vex_pp = se->pp; es.vex_l = is256 ? 1 : 0;
                        es.op_len = 1; es.op[0] = se->store_op;
                        apply_reg_field(&es, o1->reg);
                        apply_rm_mem(&es, &m);
                        X86Cand c; bool rip_ov = false;
                        if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                        else if (rip_ov && report_errors) {
                            diag_error(&ctx->diags, o0->loc, "RIP-relative displacement out of signed 32-bit range");
                            return false;
                        }
                        goto done;
                    }
                    goto unsupported;
                } else {
                    /* 3-operand VEX (or 4-operand with imm8) */
                    int expect_n = se->has_imm8 ? 4 : 3;
                    if (nops != expect_n) goto unsupported;
                    if (o0->kind != X86_OP_REG || o1->kind != X86_OP_REG ||
                        (o0->reg.cls != X86_REG_XMM && o0->reg.cls != X86_REG_YMM) ||
                        o0->reg.cls != o1->reg.cls) goto unsupported;
                    bool is256 = (o0->reg.cls == X86_REG_YMM);
                    if (is256 && !se->allow_256) goto unsupported;
                    uint8_t imm8 = 0;
                    if (se->has_imm8) {
                        if (o3->kind != X86_OP_IMM) goto unsupported;
                        EvalResult iv; bool unres = false;
                        if (!asm_eval_expr(ctx, o3->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                        imm8 = (uint8_t)(i128_to_u64(iv.val) & 0xFFu);
                    }
                    EmitSpec es = base;
                    es.use_vex = true; es.vex_map = se->map; es.vex_pp = se->pp;
                    es.vex_w = se->vex_w; es.vex_l = is256 ? 1 : 0;
                    es.vex_vvvv = (uint8_t)o1->reg.num;
                    es.op_len = 1; es.op[0] = se->op;
                    apply_reg_field(&es, o0->reg);
                    if (o2->kind == X86_OP_REG && o2->reg.cls == o0->reg.cls) apply_rm_reg(&es, o2->reg);
                    else if (o2->kind == X86_OP_MEM) {
                        EncMem m;
                        if (!resolve_mem(ctx, stmt, insn, o2, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        apply_rm_mem(&es, &m);
                    } else goto unsupported;
                    if (se->has_imm8) { es.imm_bytes = 1; es.imm_val = imm8; }
                    X86Cand c; bool rip_ov = false;
                    if (build_cand(&es, &c, &rip_ov)) cand_consider(&best, &c);
                    else if (rip_ov && report_errors) {
                        diag_error(&ctx->diags, o2->loc, "RIP-relative displacement out of signed 32-bit range");
                        return false;
                    }
                    goto done;
                }
            }
        }

        /* 18c. Packed integer shifts: psll/psrl/psra{w,d,q} & pslldq/psrldq (SSE + VEX) */
        {
            uint8_t sh_reg_op = 0, sh_imm_op = 0, sh_imm_ext = 0;
            bool imm_only = false;
            if (strcmp(base_mn, "psllw") == 0)      { sh_reg_op = 0xF1; sh_imm_op = 0x71; sh_imm_ext = 6; }
            else if (strcmp(base_mn, "pslld") == 0) { sh_reg_op = 0xF2; sh_imm_op = 0x72; sh_imm_ext = 6; }
            else if (strcmp(base_mn, "psllq") == 0) { sh_reg_op = 0xF3; sh_imm_op = 0x73; sh_imm_ext = 6; }
            else if (strcmp(base_mn, "psrlw") == 0) { sh_reg_op = 0xD1; sh_imm_op = 0x71; sh_imm_ext = 2; }
            else if (strcmp(base_mn, "psrld") == 0) { sh_reg_op = 0xD2; sh_imm_op = 0x72; sh_imm_ext = 2; }
            else if (strcmp(base_mn, "psrlq") == 0) { sh_reg_op = 0xD3; sh_imm_op = 0x73; sh_imm_ext = 2; }
            else if (strcmp(base_mn, "psraw") == 0) { sh_reg_op = 0xE1; sh_imm_op = 0x71; sh_imm_ext = 4; }
            else if (strcmp(base_mn, "psrad") == 0) { sh_reg_op = 0xE2; sh_imm_op = 0x72; sh_imm_ext = 4; }
            else if (strcmp(base_mn, "pslldq") == 0){ sh_imm_op = 0x73; sh_imm_ext = 7; imm_only = true; }
            else if (strcmp(base_mn, "psrldq") == 0){ sh_imm_op = 0x73; sh_imm_ext = 3; imm_only = true; }

            if (sh_imm_op != 0) {
                if (!is_vex_mn && nops == 2 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM) {
                    if (o1->kind == X86_OP_IMM) {
                        EvalResult iv; bool unres = false;
                        if (!asm_eval_expr(ctx, o1->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                        EmitSpec es = base;
                        es.mand_pfx = 0x66; es.op_len = 2; es.op[0] = 0x0F; es.op[1] = sh_imm_op;
                        es.modrm_reg = sh_imm_ext; apply_rm_reg(&es, o0->reg);
                        es.imm_bytes = 1; es.imm_val = i128_to_u64(iv.val) & 0xFFu;
                        X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                        goto done;
                    }
                    if (!imm_only && (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM)) {
                        EmitSpec es = base;
                        es.mand_pfx = 0x66; es.op_len = 2; es.op[0] = 0x0F; es.op[1] = sh_reg_op;
                        apply_reg_field(&es, o0->reg); apply_rm_reg(&es, o1->reg);
                        X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                        goto done;
                    }
                    if (!imm_only && o1->kind == X86_OP_MEM) {
                        EncMem m; if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        EmitSpec es = base;
                        es.mand_pfx = 0x66; es.op_len = 2; es.op[0] = 0x0F; es.op[1] = sh_reg_op;
                        apply_reg_field(&es, o0->reg); apply_rm_mem(&es, &m);
                        X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                        goto done;
                    }
                }
                if (is_vex_mn && nops == 3 && o0->kind == X86_OP_REG && o1->kind == X86_OP_REG &&
                    (o0->reg.cls == X86_REG_XMM || o0->reg.cls == X86_REG_YMM) && o0->reg.cls == o1->reg.cls) {
                    bool is256 = (o0->reg.cls == X86_REG_YMM);
                    if (o2->kind == X86_OP_IMM) {
                        EvalResult iv; bool unres = false;
                        if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                        EmitSpec es = base;
                        es.use_vex = true; es.vex_map = 1; es.vex_pp = 1; es.vex_l = is256 ? 1 : 0;
                        es.vex_vvvv = (uint8_t)o0->reg.num;
                        es.op_len = 1; es.op[0] = sh_imm_op;
                        es.modrm_reg = sh_imm_ext; apply_rm_reg(&es, o1->reg);
                        es.imm_bytes = 1; es.imm_val = i128_to_u64(iv.val) & 0xFFu;
                        X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                        goto done;
                    }
                    if (!imm_only && ((o2->kind == X86_OP_REG && o2->reg.cls == X86_REG_XMM) || o2->kind == X86_OP_MEM)) {
                        EmitSpec es = base;
                        es.use_vex = true; es.vex_map = 1; es.vex_pp = 1; es.vex_l = is256 ? 1 : 0;
                        es.vex_vvvv = (uint8_t)o1->reg.num;
                        es.op_len = 1; es.op[0] = sh_reg_op;
                        apply_reg_field(&es, o0->reg);
                        if (o2->kind == X86_OP_REG) apply_rm_reg(&es, o2->reg);
                        else {
                            EncMem m; if (!resolve_mem(ctx, stmt, insn, o2, allow_unresolved, report_errors, &m) || !m.valid) return false;
                            apply_rm_mem(&es, &m);
                        }
                        X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                        goto done;
                    }
                }
            }
        }

        /* 18d. GP <-> XMM conversions, masks, extract/insert, movd/movq (SSE + VEX) */
        if (strcmp(base_mn, "cvtsi2ss") == 0 || strcmp(base_mn, "cvtsi2sd") == 0) {
            uint8_t pp = (base_mn[7] == 'd') ? 3 : 2;
            const X86Operand *src = is_vex_mn ? o2 : o1;
            if ((!is_vex_mn && nops == 2 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM) ||
                (is_vex_mn && nops == 3 && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM &&
                 o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM)) {
                int gsz = (src->kind == X86_OP_REG && reg_is_gp(src->reg)) ? reg_size_bytes(src->reg) :
                          (src->kind == X86_OP_MEM) ? (src->size_hint ? src->size_hint : 4) : 0;
                if (gsz == 4 || (gsz == 8 && mode_bits == 64)) {
                    EmitSpec es = base;
                    if (is_vex_mn) {
                        es.use_vex = true; es.vex_map = 1; es.vex_pp = pp;
                        es.vex_w = (gsz == 8) ? 1 : 0; es.vex_vvvv = (uint8_t)o1->reg.num;
                        es.op_len = 1; es.op[0] = 0x2A;
                    } else {
                        es.mand_pfx = pp_to_pfx[pp];
                        if (gsz == 8) es.rex_w = true;
                        es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x2A;
                    }
                    apply_reg_field(&es, o0->reg);
                    if (src->kind == X86_OP_REG) apply_rm_reg(&es, src->reg);
                    else {
                        EncMem m; if (!resolve_mem(ctx, stmt, insn, src, allow_unresolved, report_errors, &m) || !m.valid) return false;
                        apply_rm_mem(&es, &m);
                    }
                    X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                    goto done;
                }
            }
        }
        if ((strcmp(base_mn, "cvttss2si") == 0 || strcmp(base_mn, "cvttsd2si") == 0 ||
             strcmp(base_mn, "cvtss2si") == 0 || strcmp(base_mn, "cvtsd2si") == 0) &&
            nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) {
            int gsz = reg_size_bytes(o0->reg);
            if (gsz == 4 || (gsz == 8 && mode_bits == 64)) {
                bool is_trunc = (strncmp(base_mn, "cvtt", 4) == 0);
                bool is_d = (strstr(base_mn, "sd") != NULL);
                uint8_t pp = is_d ? 3 : 2;
                uint8_t opb = is_trunc ? 0x2C : 0x2D;
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = pp; es.vex_w = (gsz == 8) ? 1 : 0;
                    es.op_len = 1; es.op[0] = opb;
                } else {
                    es.mand_pfx = pp_to_pfx[pp];
                    if (gsz == 8) es.rex_w = true;
                    es.op_len = 2; es.op[0] = 0x0F; es.op[1] = opb;
                }
                apply_reg_field(&es, o0->reg);
                if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM) apply_rm_reg(&es, o1->reg);
                else if (o1->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        if ((strcmp(base_mn, "pmovmskb") == 0 || strcmp(base_mn, "movmskps") == 0 || strcmp(base_mn, "movmskpd") == 0) &&
            nops == 2 && o0->kind == X86_OP_REG && reg_is_gp(o0->reg) && o1->kind == X86_OP_REG &&
            (o1->reg.cls == X86_REG_XMM || (is_vex_mn && o1->reg.cls == X86_REG_YMM))) {
            int gsz = reg_size_bytes(o0->reg);
            if (gsz == 4 || (gsz == 8 && mode_bits == 64)) {
                uint8_t pp = (strcmp(base_mn, "movmskps") == 0) ? 0 : 1;
                uint8_t opb = (strcmp(base_mn, "pmovmskb") == 0) ? 0xD7 : 0x50;
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = pp;
                    es.vex_l = (o1->reg.cls == X86_REG_YMM) ? 1 : 0;
                    es.op_len = 1; es.op[0] = opb;
                } else {
                    es.mand_pfx = pp_to_pfx[pp];
                    es.op_len = 2; es.op[0] = 0x0F; es.op[1] = opb;
                }
                apply_reg_field(&es, o0->reg); apply_rm_reg(&es, o1->reg);
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        /* pextrb/w/d/q & pinsrb/w/d/q (SSE + VEX) */
        if ((strcmp(base_mn, "pextrb") == 0 || strcmp(base_mn, "pextrw") == 0 ||
             strcmp(base_mn, "pextrd") == 0 || strcmp(base_mn, "pextrq") == 0) &&
            nops == 3 && o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM && o2->kind == X86_OP_IMM) {
            EvalResult iv; bool unres = false;
            if (!asm_eval_expr(ctx, o2->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
            bool is_q = (base_mn[5] == 'q');
            uint8_t opb = (base_mn[5] == 'b') ? 0x14 : (base_mn[5] == 'w') ? 0x15 : 0x16;
            EmitSpec es = base;
            if (is_vex_mn) {
                es.use_vex = true; es.vex_map = 3; es.vex_pp = 1; es.vex_w = is_q ? 1 : 0;
                es.op_len = 1; es.op[0] = opb;
            } else {
                es.mand_pfx = 0x66; if (is_q) es.rex_w = true;
                es.op_len = 3; es.op[0] = 0x0F; es.op[1] = 0x3A; es.op[2] = opb;
            }
            apply_reg_field(&es, o1->reg);
            if (o0->kind == X86_OP_REG && reg_is_gp(o0->reg)) apply_rm_reg(&es, o0->reg);
            else if (o0->kind == X86_OP_MEM) {
                EncMem m; if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                apply_rm_mem(&es, &m);
            } else goto unsupported;
            es.imm_bytes = 1; es.imm_val = i128_to_u64(iv.val) & 0xFFu;
            X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
            goto done;
        }
        if (strcmp(base_mn, "pinsrb") == 0 || strcmp(base_mn, "pinsrw") == 0 ||
            strcmp(base_mn, "pinsrd") == 0 || strcmp(base_mn, "pinsrq") == 0) {
            const X86Operand *src = is_vex_mn ? o2 : o1;
            const X86Operand *iop = is_vex_mn ? o3 : o2;
            int expect_n = is_vex_mn ? 4 : 3;
            if (nops == expect_n && o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM &&
                (!is_vex_mn || (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM)) &&
                iop->kind == X86_OP_IMM) {
                EvalResult iv; bool unres = false;
                if (!asm_eval_expr(ctx, iop->imm, stmt->module_idx, stmt->scope_label_idx, insn_addr, allow_unresolved, &unres, &iv)) return false;
                bool is_w = (base_mn[5] == 'w');
                bool is_q = (base_mn[5] == 'q');
                uint8_t opb = is_w ? 0xC4 : (base_mn[5] == 'b' ? 0x20 : 0x22);
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = is_w ? 1 : 3; es.vex_pp = 1; es.vex_w = is_q ? 1 : 0;
                    es.vex_vvvv = (uint8_t)o1->reg.num;
                    es.op_len = 1; es.op[0] = opb;
                } else {
                    es.mand_pfx = 0x66; if (is_q) es.rex_w = true;
                    if (is_w) { es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0xC4; }
                    else { es.op_len = 3; es.op[0] = 0x0F; es.op[1] = 0x3A; es.op[2] = opb; }
                }
                apply_reg_field(&es, o0->reg);
                if (src->kind == X86_OP_REG && reg_is_gp(src->reg)) apply_rm_reg(&es, src->reg);
                else if (src->kind == X86_OP_MEM) {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, src, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                } else goto unsupported;
                es.imm_bytes = 1; es.imm_val = i128_to_u64(iv.val) & 0xFFu;
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
        /* movd / movq / vmovd / vmovq */
        if ((strcmp(base_mn, "movd") == 0 || strcmp(base_mn, "movq") == 0) && nops == 2) {
            bool is_q = (strcmp(base_mn, "movq") == 0);
            if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM &&
                o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM && is_q) {
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = 2;
                    es.op_len = 1; es.op[0] = 0x7E;
                } else {
                    es.mand_pfx = 0xF3; es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x7E;
                }
                apply_reg_field(&es, o0->reg); apply_rm_reg(&es, o1->reg);
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (o0->kind == X86_OP_REG && o0->reg.cls == X86_REG_XMM &&
                ((o1->kind == X86_OP_REG && reg_size_bytes(o1->reg) == (is_q ? 8 : 4)) || o1->kind == X86_OP_MEM)) {
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = 1; es.vex_w = is_q ? 1 : 0;
                    es.op_len = 1; es.op[0] = 0x6E;
                } else {
                    es.mand_pfx = 0x66; if (is_q) es.rex_w = true;
                    es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x6E;
                }
                apply_reg_field(&es, o0->reg);
                if (o1->kind == X86_OP_REG) apply_rm_reg(&es, o1->reg);
                else {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o1, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                }
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
            if (o1->kind == X86_OP_REG && o1->reg.cls == X86_REG_XMM &&
                ((o0->kind == X86_OP_REG && reg_size_bytes(o0->reg) == (is_q ? 8 : 4)) || o0->kind == X86_OP_MEM)) {
                EmitSpec es = base;
                if (is_vex_mn) {
                    es.use_vex = true; es.vex_map = 1; es.vex_pp = 1; es.vex_w = is_q ? 1 : 0;
                    es.op_len = 1; es.op[0] = 0x7E;
                } else {
                    es.mand_pfx = 0x66; if (is_q) es.rex_w = true;
                    es.op_len = 2; es.op[0] = 0x0F; es.op[1] = 0x7E;
                }
                apply_reg_field(&es, o1->reg);
                if (o0->kind == X86_OP_REG) apply_rm_reg(&es, o0->reg);
                else {
                    EncMem m; if (!resolve_mem(ctx, stmt, insn, o0, allow_unresolved, report_errors, &m) || !m.valid) return false;
                    apply_rm_mem(&es, &m);
                }
                X86Cand c; if (build_cand(&es, &c, NULL)) cand_consider(&best, &c);
                goto done;
            }
        }
    }

unsupported:
    if (report_errors) {
        diag_error(&ctx->diags, insn->loc, "unknown or unsupported x86 instruction/operand form '%s'", mn);
    }
    return false;

done:
    if (!best.valid) {
        if (report_errors) {
            diag_error(&ctx->diags, insn->loc, "cannot encode '%s' with the given operands in %d-bit mode", mn, mode_bits);
        }
        return false;
    }
    if (out_size) *out_size = (uint64_t)best.len;
    if (emit_buf) {
        if (best.has_reloc) {
            asm_emit_obj_reloc(ctx, stmt->offset + (uint64_t)best.reloc_byte_off,
                               best.reloc_type, best.reloc_sym_idx, best.reloc_addend);
        }
        bytebuf_append(emit_buf, best.bytes, (size_t)best.len);
    }
    return true;
}
