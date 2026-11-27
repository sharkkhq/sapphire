#include "expr.h"

#include <stdlib.h>
#include <string.h>

static Expr *expr_new(ExprKind kind, SrcLoc loc) {
    Expr *e = xcalloc(1, sizeof(Expr));
    e->kind = kind;
    e->loc = loc;
    return e;
}

Expr *expr_make_int(I128 val, SrcLoc loc) {
    Expr *e = expr_new(EXPR_INT, loc);
    e->int_val = val;
    return e;
}

Expr *expr_make_priv_sym(int sym_idx, SrcLoc loc) {
    Expr *e = expr_new(EXPR_PRIV_SYM, loc);
    e->priv_sym_idx = sym_idx;
    return e;
}

Expr *expr_make_unary(TokenKind op, Expr *sub, SrcLoc loc) {
    Expr *e = expr_new(EXPR_UNARY, loc);
    e->op = op;
    e->lhs = sub;
    return e;
}

void expr_free(Expr *e) {
    if (!e) return;
    free(e->mod_name);
    free(e->sym_name);
    expr_free(e->lhs);
    expr_free(e->rhs);
    free(e);
}

/*
 * Precedence (lowest to highest):
 * 1. |
 * 2. ^
 * 3. &
 * 4. << >>
 * 5. + -
 * 6. *
 * 7. unary + - ~
 * 8. primary
 */

static Expr *parse_or(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags);

static RelocOpKind match_reloc_op(const char *name) {
    if (ascii_strcasecmp(name, "lo12") == 0)       return RELOC_OP_LO12;
    if (ascii_strcasecmp(name, "got") == 0)        return RELOC_OP_GOT;
    if (ascii_strcasecmp(name, "got_lo12") == 0)   return RELOC_OP_GOT_LO12;
    if (ascii_strcasecmp(name, "tprel_hi12") == 0) return RELOC_OP_TPREL_HI12;
    if (ascii_strcasecmp(name, "tprel_lo12") == 0) return RELOC_OP_TPREL_LO12;
    if (ascii_strcasecmp(name, "gotpcrel") == 0)   return RELOC_OP_GOTPCREL;
    if (ascii_strcasecmp(name, "plt") == 0)        return RELOC_OP_PLT;
    if (ascii_strcasecmp(name, "tpoff") == 0)      return RELOC_OP_TPOFF;
    return RELOC_OP_NONE;
}

static Expr *parse_primary(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    if (*pos >= ntoks) {
        diag_error(diags, (SrcLoc){ NULL, 0, 0 }, "expected expression");
        return NULL;
    }
    const Token *t = &toks[*pos];
    if (t->kind == TOK_INT) {
        (*pos)++;
        Expr *e = expr_new(EXPR_INT, t->loc);
        e->int_val = t->int_val;
        return e;
    }
    if (t->kind == TOK_DOLLAR) {
        (*pos)++;
        return expr_new(EXPR_DOLLAR, t->loc);
    }
    if (t->kind == TOK_DOT_IDENT) {
        (*pos)++;
        Expr *e = expr_new(EXPR_LOCAL, t->loc);
        e->sym_name = xstrdup(t->text);
        return e;
    }
    if (t->kind == TOK_IDENT) {
        /* Explicit architecture-native relocation operator: op(expr) */
        RelocOpKind rop = match_reloc_op(t->text);
        if (rop != RELOC_OP_NONE && *pos + 1 < ntoks && toks[*pos + 1].kind == TOK_LPAREN) {
            *pos += 2;
            Expr *inner = parse_or(toks, ntoks, pos, diags);
            if (!inner) return NULL;
            if (*pos >= ntoks || toks[*pos].kind != TOK_RPAREN) {
                diag_error(diags, t->loc, "expected ')' to close relocation operator '%s(...)'", t->text);
                expr_free(inner);
                return NULL;
            }
            (*pos)++;
            Expr *e = expr_new(EXPR_RELOC, t->loc);
            e->reloc_op = rop;
            e->lhs = inner;
            return e;
        }
        (*pos)++;
        if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_IDENT) {
            Expr *e = expr_new(EXPR_QUAL, t->loc);
            e->mod_name = xstrdup(t->text);
            if (*pos + 3 < ntoks && toks[*pos + 2].kind == TOK_DOT && toks[*pos + 3].kind == TOK_IDENT) {
                /* 2-dot qualified symbol: mod.Struct.field -> mod_name="mod", sym_name="Struct.field" */
                const char *a = toks[*pos + 1].text;
                const char *b = toks[*pos + 3].text;
                size_t la = strlen(a), lb = strlen(b);
                char *comb = xmalloc(la + 1 + lb + 1);
                memcpy(comb, a, la);
                comb[la] = '.';
                memcpy(comb + la + 1, b, lb + 1);
                e->sym_name = comb;
                *pos += 4;
            } else {
                e->sym_name = xstrdup(toks[*pos + 1].text);
                *pos += 2;
            }
            return e;
        }
        Expr *e = expr_new(EXPR_SYM, t->loc);
        e->sym_name = xstrdup(t->text);
        return e;
    }
    if (t->kind == TOK_LPAREN) {
        (*pos)++;
        Expr *inner = parse_or(toks, ntoks, pos, diags);
        if (!inner) return NULL;
        if (*pos >= ntoks || toks[*pos].kind != TOK_RPAREN) {
            diag_error(diags, t->loc, "expected ')' to match '('");
            expr_free(inner);
            return NULL;
        }
        (*pos)++;
        return inner;
    }

    diag_error(diags, t->loc, "expected expression, found %s", token_kind_name(t->kind));
    return NULL;
}

static Expr *parse_unary(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    if (*pos < ntoks &&
        (toks[*pos].kind == TOK_PLUS || toks[*pos].kind == TOK_MINUS || toks[*pos].kind == TOK_TILDE)) {
        TokenKind op = toks[*pos].kind;
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *operand = parse_unary(toks, ntoks, pos, diags);
        if (!operand) return NULL;
        Expr *e = expr_new(EXPR_UNARY, loc);
        e->op = op;
        e->lhs = operand;
        return e;
    }
    return parse_primary(toks, ntoks, pos, diags);
}

static Expr *parse_mul(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_unary(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && toks[*pos].kind == TOK_STAR) {
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_unary(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = TOK_STAR;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

static Expr *parse_add(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_mul(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && (toks[*pos].kind == TOK_PLUS || toks[*pos].kind == TOK_MINUS)) {
        TokenKind op = toks[*pos].kind;
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_mul(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = op;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

static Expr *parse_shift(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_add(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && (toks[*pos].kind == TOK_SHL || toks[*pos].kind == TOK_SHR)) {
        TokenKind op = toks[*pos].kind;
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_add(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = op;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

static Expr *parse_bitand(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_shift(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && toks[*pos].kind == TOK_AMP) {
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_shift(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = TOK_AMP;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

static Expr *parse_bitxor(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_bitand(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && toks[*pos].kind == TOK_CARET) {
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_bitand(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = TOK_CARET;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

static Expr *parse_or(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    Expr *lhs = parse_bitxor(toks, ntoks, pos, diags);
    if (!lhs) return NULL;
    while (*pos < ntoks && toks[*pos].kind == TOK_PIPE) {
        SrcLoc loc = toks[*pos].loc;
        (*pos)++;
        Expr *rhs = parse_bitxor(toks, ntoks, pos, diags);
        if (!rhs) { expr_free(lhs); return NULL; }
        Expr *bin = expr_new(EXPR_BINARY, loc);
        bin->op = TOK_PIPE;
        bin->lhs = lhs;
        bin->rhs = rhs;
        lhs = bin;
    }
    return lhs;
}

Expr *expr_parse(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    return parse_or(toks, ntoks, pos, diags);
}

static void eval_clear_reloc(EvalResult *r) {
    r->reloc_sym_idx = -1;
    r->reloc_region_idx = -1;
    r->reloc_addend = i128_from_u64(0);
    r->reloc_op = RELOC_OP_NONE;
}

bool expr_eval(const Expr *e, uint64_t dollar_addr, bool dollar_valid,
               SymResolveFn resolver, void *resolver_ctx,
               bool allow_unresolved, bool *had_unresolved,
               EvalResult *out, DiagList *diags) {
    if (!e) return false;
    eval_clear_reloc(out);
    switch (e->kind) {
    case EXPR_INT:
        out->val = e->int_val;
        out->kind = VAL_INT;
        out->label_dep = false;
        return true;

    case EXPR_DOLLAR:
        if (!dollar_valid) {
            if (allow_unresolved) {
                if (had_unresolved) *had_unresolved = true;
                out->val = i128_from_u64(0);
                out->kind = VAL_ADDR;
                out->label_dep = true;
                return true;
            }
            diag_error(diags, e->loc, "'$' cannot be used in a label-independent layout expression");
            return false;
        }
        out->val = i128_from_u64(dollar_addr);
        out->kind = VAL_ADDR;
        out->label_dep = true;
        return true;

    case EXPR_SYM:
    case EXPR_LOCAL:
    case EXPR_QUAL:
    case EXPR_PRIV_SYM: {
        bool unres = false;
        if (!resolver(resolver_ctx, e, out, allow_unresolved, &unres)) {
            return false;
        }
        if (unres && had_unresolved) *had_unresolved = true;
        return true;
    }

    case EXPR_RELOC: {
        EvalResult sub;
        if (!expr_eval(e->lhs, dollar_addr, dollar_valid, resolver, resolver_ctx,
                       allow_unresolved, had_unresolved, &sub, diags)) {
            return false;
        }
        if (sub.reloc_op != RELOC_OP_NONE) {
            diag_error(diags, e->loc, "nested relocation operators are not allowed");
            return false;
        }
        if (sub.reloc_sym_idx < 0) {
            if (allow_unresolved) {
                if (had_unresolved) *had_unresolved = true;
                *out = sub;
                out->kind = VAL_ADDR;
                out->label_dep = true;
                out->reloc_op = e->reloc_op;
                return true;
            }
            diag_error(diags, e->loc, "relocation operator requires a symbolic address expression in '--format elf64-obj' mode");
            return false;
        }
        *out = sub;
        out->reloc_op = e->reloc_op;
        return true;
    }

    case EXPR_UNARY: {
        EvalResult sub;
        if (!expr_eval(e->lhs, dollar_addr, dollar_valid, resolver, resolver_ctx,
                       allow_unresolved, had_unresolved, &sub, diags)) {
            return false;
        }
        out->label_dep = sub.label_dep;
        if (e->op == TOK_PLUS) {
            *out = sub;
            return true;
        }
        if (sub.reloc_sym_idx >= 0 && sub.reloc_region_idx < 0) {
            diag_error(diags, e->loc, "cannot apply unary operator to an external or relocatable symbol");
            return false;
        }
        if (sub.reloc_op != RELOC_OP_NONE) {
            diag_error(diags, e->loc, "cannot apply unary operator to a relocation expression");
            return false;
        }
        if (e->op == TOK_MINUS) {
            if (sub.kind == VAL_ADDR) {
                diag_error(diags, e->loc, "cannot negate an address");
                return false;
            }
            out->val = i128_neg(sub.val);
            out->kind = VAL_INT;
            return true;
        }
        if (e->op == TOK_TILDE) {
            /* Bitwise operations use numeric value of address and yield integer */
            out->val = i128_not(sub.val);
            out->kind = VAL_INT;
            return true;
        }
        return false;
    }

    case EXPR_BINARY: {
        EvalResult l, r;
        if (!expr_eval(e->lhs, dollar_addr, dollar_valid, resolver, resolver_ctx,
                       allow_unresolved, had_unresolved, &l, diags)) {
            return false;
        }
        if (!expr_eval(e->rhs, dollar_addr, dollar_valid, resolver, resolver_ctx,
                       allow_unresolved, had_unresolved, &r, diags)) {
            return false;
        }
        out->label_dep = l.label_dep || r.label_dep;

        switch (e->op) {
        case TOK_PLUS:
            if (l.kind == VAL_ADDR && r.kind == VAL_ADDR) {
                diag_error(diags, e->loc, "cannot add two addresses");
                return false;
            }
            if (l.reloc_sym_idx >= 0 && r.reloc_sym_idx >= 0) {
                diag_error(diags, e->loc, "cannot add two relocatable symbols");
                return false;
            }
            out->val = i128_add(l.val, r.val);
            out->kind = (l.kind == VAL_ADDR || r.kind == VAL_ADDR) ? VAL_ADDR : VAL_INT;
            if (l.reloc_sym_idx >= 0) {
                out->reloc_sym_idx = l.reloc_sym_idx;
                out->reloc_region_idx = l.reloc_region_idx;
                out->reloc_addend = i128_add(l.reloc_addend, r.val);
                out->reloc_op = l.reloc_op;
            } else if (r.reloc_sym_idx >= 0) {
                out->reloc_sym_idx = r.reloc_sym_idx;
                out->reloc_region_idx = r.reloc_region_idx;
                out->reloc_addend = i128_add(r.reloc_addend, l.val);
                out->reloc_op = r.reloc_op;
            }
            return true;

        case TOK_MINUS:
            if (l.kind == VAL_INT && r.kind == VAL_ADDR) {
                diag_error(diags, e->loc, "cannot subtract an address from an integer");
                return false;
            }
            if (l.reloc_op != RELOC_OP_NONE || r.reloc_op != RELOC_OP_NONE) {
                if (!(l.reloc_op != RELOC_OP_NONE && r.kind == VAL_INT && r.reloc_sym_idx < 0)) {
                    diag_error(diags, e->loc, "invalid subtraction involving relocation operator");
                    return false;
                }
            }
            if (l.reloc_sym_idx >= 0 && r.reloc_sym_idx >= 0) {
                if (l.reloc_region_idx < 0 || r.reloc_region_idx < 0 ||
                    l.reloc_region_idx != r.reloc_region_idx) {
                    diag_error(diags, e->loc, "cannot subtract symbols from different sections or external symbols");
                    return false;
                }
                out->val = i128_sub(l.val, r.val);
                out->kind = VAL_INT;
                return true;
            }
            if (r.reloc_sym_idx >= 0 && r.reloc_region_idx < 0) {
                diag_error(diags, e->loc, "cannot subtract an external symbol");
                return false;
            }
            out->val = i128_sub(l.val, r.val);
            out->kind = (l.kind == VAL_ADDR && r.kind == VAL_INT) ? VAL_ADDR : VAL_INT;
            if (l.reloc_sym_idx >= 0 && r.kind == VAL_INT) {
                out->reloc_sym_idx = l.reloc_sym_idx;
                out->reloc_region_idx = l.reloc_region_idx;
                out->reloc_addend = i128_sub(l.reloc_addend, r.val);
                out->reloc_op = l.reloc_op;
            }
            return true;

        case TOK_STAR:
            if (l.kind == VAL_ADDR || r.kind == VAL_ADDR) {
                diag_error(diags, e->loc, "cannot multiply an address");
                return false;
            }
            out->val = i128_mul(l.val, r.val);
            out->kind = VAL_INT;
            return true;

        case TOK_SHL:
        case TOK_SHR: {
            if (l.reloc_sym_idx >= 0 || r.reloc_sym_idx >= 0) {
                diag_error(diags, e->loc, "cannot shift a relocatable symbol");
                return false;
            }
            if (i128_is_neg(r.val)) {
                char buf[64];
                i128_format(r.val, buf, sizeof(buf));
                diag_error(diags, e->loc, "shift count must be nonnegative (got %s)", buf);
                return false;
            }
            uint32_t sh = (r.val.hi != 0 || r.val.lo >= 128) ? 128u : (uint32_t)r.val.lo;
            out->val = (e->op == TOK_SHL) ? i128_shl(l.val, sh) : i128_shr(l.val, sh);
            out->kind = VAL_INT;
            return true;
        }

        case TOK_AMP:
            if (l.reloc_sym_idx >= 0 || r.reloc_sym_idx >= 0) {
                diag_error(diags, e->loc, "cannot bitwise-AND a relocatable symbol");
                return false;
            }
            out->val = i128_and(l.val, r.val);
            out->kind = VAL_INT;
            return true;

        case TOK_CARET:
            if (l.reloc_sym_idx >= 0 || r.reloc_sym_idx >= 0) {
                diag_error(diags, e->loc, "cannot bitwise-XOR a relocatable symbol");
                return false;
            }
            out->val = i128_xor(l.val, r.val);
            out->kind = VAL_INT;
            return true;

        case TOK_PIPE:
            if (l.reloc_sym_idx >= 0 || r.reloc_sym_idx >= 0) {
                diag_error(diags, e->loc, "cannot bitwise-OR a relocatable symbol");
                return false;
            }
            out->val = i128_or(l.val, r.val);
            out->kind = VAL_INT;
            return true;

        default:
            return false;
        }
    }
    }
    return false;
}
