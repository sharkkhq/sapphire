#include "shader.h"

#include <stdlib.h>
#include <string.h>

typedef struct {
    char   *name;
    uint8_t kind;  /* 0=vreg, 1=buf, 2=uniform */
    uint8_t index;
} ShAlias;

enum {
    SH_ALIAS_VREG = 0,
    SH_ALIAS_BUF  = 1,
    SH_ALIAS_UNIF = 2,
};

static int sh_parse_raw_vreg(const char *s) {
    if (!s || (s[0] != 'v' && s[0] != 'V')) return -1;
    if (s[1] < '0' || s[1] > '9') return -1;
    if (s[1] == '0' && s[2] != '\0') return -1;
    char *endp = NULL;
    unsigned long n = strtoul(s + 1, &endp, 10);
    if (!endp || *endp != '\0' || n >= SH_VREG_MAX) return -1;
    return (int)n;
}

static bool sh_is_reserved_name(const char *s) {
    if (!s || !s[0]) return true;
    if (sh_parse_raw_vreg(s) >= 0) return true;
    static const char *const kws[] = {
        "local_id", "wg_id", "global_id",
        "buffer", "uniform", "let",
        "load32", "store32", "end_shader", "end",
        "shader", "compute", "local", "as", "meta",
        "if", "then", "else", "elseif", "while", "do",
        "repeat", "until", "match", "when",
        "u32", "f32", "s32",
        "fadd", "fsub", "fmul", "fmin", "fmax", "fma",
        "fneg", "fabs", "frcp", "frsq", "fsqrt", "ffloor",
        "u32_to_f32", "f32_to_u32", "s32_to_f32", "f32_to_s32",
    };
    for (size_t i = 0; i < sizeof(kws) / sizeof(kws[0]); i++) {
        if (ascii_strcasecmp(s, kws[i]) == 0) return true;
    }
    return false;
}

static int sh_find_alias(const ShAlias *aliases, size_t n, const char *name, uint8_t kind) {
    for (size_t i = 0; i < n; i++) {
        if (aliases[i].kind == kind && strcmp(aliases[i].name, name) == 0) {
            return (int)aliases[i].index;
        }
    }
    return -1;
}

static bool sh_has_any_alias(const ShAlias *aliases, size_t n, const char *name) {
    for (size_t i = 0; i < n; i++) {
        if (strcmp(aliases[i].name, name) == 0) return true;
    }
    return false;
}

static int sh_resolve_vreg(const ShAlias *aliases, size_t n, const char *name) {
    int r = sh_parse_raw_vreg(name);
    if (r >= 0) return r;
    return sh_find_alias(aliases, n, name, SH_ALIAS_VREG);
}

static bool sh_push_op(ShaderDecl *sh, ShaderIrOp op) {
    if (sh->op_len == sh->op_cap) {
        size_t nc = sh->op_cap ? sh->op_cap * 2 : 32;
        sh->ops = (ShaderIrOp *)xrealloc(sh->ops, nc * sizeof(ShaderIrOp));
        sh->op_cap = nc;
    }
    sh->ops[sh->op_len++] = op;
    return true;
}

static void sh_skip_eol(const Token *toks, size_t ntoks, size_t *pos) {
    while (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        (*pos)++;
    }
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
}

static bool sh_at_eol(const Token *toks, size_t ntoks, size_t pos) {
    return pos >= ntoks || toks[pos].kind == TOK_NEWLINE || toks[pos].kind == TOK_EOF;
}

static const char *sh_expr_uses_binding(const Expr *e, const ShAlias *aliases, size_t alias_len) {
    if (!e) return NULL;
    if (e->kind == EXPR_SYM && e->sym_name) {
        if (sh_parse_raw_vreg(e->sym_name) >= 0 || sh_has_any_alias(aliases, alias_len, e->sym_name)) {
            return e->sym_name;
        }
    }
    if (e->kind == EXPR_UNARY) return sh_expr_uses_binding(e->lhs, aliases, alias_len);
    if (e->kind == EXPR_BINARY) {
        const char *l = sh_expr_uses_binding(e->lhs, aliases, alias_len);
        if (l) return l;
        return sh_expr_uses_binding(e->rhs, aliases, alias_len);
    }
    return NULL;
}

static bool sh_eval_const_expr(const Token *toks, size_t ntoks, size_t *pos,
                               ShaderEvalConstFn eval_fn, void *eval_ud,
                               const ShAlias *aliases, size_t alias_len,
                               DiagList *diags, SrcLoc loc, I128 *out) {
    Expr *e = expr_parse(toks, ntoks, pos, diags);
    if (!e) return false;
    const char *bad_bind = sh_expr_uses_binding(e, aliases, alias_len);
    if (bad_bind) {
        diag_error(diags, loc, "shader binding or register '%s' cannot be used in a compile-time constant expression", bad_bind);
        expr_free(e);
        return false;
    }
    bool ok = eval_fn(eval_ud, e, out);
    expr_free(e);
    if (!ok) {
        diag_error(diags, loc, "shader expression must evaluate to a compile-time constant");
    }
    return ok;
}

void shader_decl_free(ShaderDecl *sh) {
    if (!sh) return;
    free(sh->name);
    free(sh->ops);
    memset(sh, 0, sizeof(*sh));
}

bool shader_parse_decl(const Token *toks, size_t ntoks, size_t *pos,
                       int mod_idx, ShaderEvalConstFn eval_fn, void *eval_ud,
                       DiagList *diags, ShaderDecl *out_decl) {
    memset(out_decl, 0, sizeof(*out_decl));
    out_decl->module_idx = mod_idx;

    SrcLoc kw_loc = toks[*pos].loc;
    (*pos)++; /* consume 'shader' */

    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
        ascii_strcasecmp(toks[*pos].text, "compute") != 0) {
        diag_error(diags, kw_loc, "'shader' currently supports only stage 'compute' (e.g. 'shader compute name, local=(8,8,1)')");
        sh_skip_eol(toks, ntoks, pos);
        return false;
    }
    (*pos)++; /* consume 'compute' */

    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(diags, kw_loc, "expected shader name after 'shader compute'");
        sh_skip_eol(toks, ntoks, pos);
        return false;
    }
    out_decl->name = xstrdup(toks[*pos].text);
    out_decl->loc = toks[*pos].loc;
    (*pos)++;

    if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
        diag_error(diags, kw_loc, "expected ', local=(lx, ly, lz)' in shader compute header");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    (*pos)++;

    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
        ascii_strcasecmp(toks[*pos].text, "local") != 0) {
        diag_error(diags, kw_loc, "expected 'local=(lx, ly, lz)' in shader compute header");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    (*pos)++;

    if (*pos >= ntoks || toks[*pos].kind != TOK_EQ) {
        diag_error(diags, kw_loc, "expected '=' after 'local' in shader compute header");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    (*pos)++;

    if (*pos >= ntoks || toks[*pos].kind != TOK_LPAREN) {
        diag_error(diags, kw_loc, "expected '(' in 'local=(lx, ly, lz)'");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    (*pos)++;

    uint32_t dims[3] = {1, 1, 1};
    for (int d = 0; d < 3; d++) {
        I128 dv;
        SrcLoc dloc = (*pos < ntoks) ? toks[*pos].loc : kw_loc;
        if (!sh_eval_const_expr(toks, ntoks, pos, eval_fn, eval_ud, NULL, 0, diags, dloc, &dv)) {
            sh_skip_eol(toks, ntoks, pos);
            shader_decl_free(out_decl);
            return false;
        }
        if (dv.hi != 0 || dv.lo == 0 || dv.lo > 1024) {
            diag_error(diags, dloc, "shader local dimension must be in range 1..1024");
            sh_skip_eol(toks, ntoks, pos);
            shader_decl_free(out_decl);
            return false;
        }
        dims[d] = (uint32_t)dv.lo;
        if (d < 2) {
            if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
                diag_error(diags, dloc, "expected ',' in 'local=(lx, ly, lz)'");
                sh_skip_eol(toks, ntoks, pos);
                shader_decl_free(out_decl);
                return false;
            }
            (*pos)++;
        }
    }
    if ((uint64_t)dims[0] * (uint64_t)dims[1] * (uint64_t)dims[2] > 1024) {
        diag_error(diags, kw_loc, "shader workgroup size local_x * local_y * local_z exceeds 1024");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    out_decl->local_x = dims[0];
    out_decl->local_y = dims[1];
    out_decl->local_z = dims[2];

    if (*pos >= ntoks || toks[*pos].kind != TOK_RPAREN) {
        diag_error(diags, kw_loc, "expected ')' after 'local=(lx, ly, lz)'");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    (*pos)++;
    if (!sh_at_eol(toks, ntoks, *pos)) {
        diag_error(diags, toks[*pos].loc, "unexpected trailing token on shader header");
        sh_skip_eol(toks, ntoks, pos);
        shader_decl_free(out_decl);
        return false;
    }
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;

    ShAlias *aliases = NULL;
    size_t alias_len = 0, alias_cap = 0;
    uint8_t cf_stack[SH_CF_MAX_DEPTH];
    size_t cf_depth = 0;
    bool closed = false;
    bool had_err = false;

    while (*pos < ntoks && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_NEWLINE) {
            (*pos)++;
            continue;
        }
        SrcLoc lloc = toks[*pos].loc;
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(diags, lloc, "unexpected token inside shader body");
            had_err = true;
            sh_skip_eol(toks, ntoks, pos);
            continue;
        }
        const char *kw = toks[*pos].text;

        /* end: closes innermost if/while when cf_depth > 0, else closes shader block */
        if (strcmp(kw, "end") == 0 && sh_at_eol(toks, ntoks, *pos + 1)) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            if (cf_depth > 0) {
                uint8_t top = cf_stack[--cf_depth];
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = (top == 3) ? SH_OP_WHILE_END : SH_OP_ENDIF
                });
                continue;
            }
            closed = true;
            break;
        }

        /* else (inside if ... then ... end) */
        if (strcmp(kw, "else") == 0 && sh_at_eol(toks, ntoks, *pos + 1)) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            if (cf_depth == 0 || cf_stack[cf_depth - 1] != 1) {
                diag_error(diags, lloc, "'else' without matching open 'if' in shader");
                had_err = true;
                continue;
            }
            cf_stack[cf_depth - 1] = 2;
            sh_push_op(out_decl, (ShaderIrOp){ .op = SH_OP_ELSE });
            continue;
        }

        /* if <u32|f32|s32> <a> <cmp> <b> then  /  while <u32|f32|s32> <a> <cmp> <b> do */
        if (strcmp(kw, "if") == 0 || strcmp(kw, "while") == 0) {
            bool is_while = (kw[0] == 'w');
            (*pos)++;
            if (cf_depth >= SH_CF_MAX_DEPTH) {
                diag_error(diags, lloc, "shader control flow nesting exceeds maximum depth (%d)", SH_CF_MAX_DEPTH);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                diag_error(diags, lloc, "expected compare type (u32, f32, or s32) after '%s'", kw);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            int cmptype = -1;
            if (ascii_strcasecmp(toks[*pos].text, "u32") == 0)      cmptype = SH_CMPTYPE_U32;
            else if (ascii_strcasecmp(toks[*pos].text, "f32") == 0) cmptype = SH_CMPTYPE_F32;
            else if (ascii_strcasecmp(toks[*pos].text, "s32") == 0) cmptype = SH_CMPTYPE_S32;
            if (cmptype < 0) {
                diag_error(diags, toks[*pos].loc, "unknown shader compare type '%s' (expected u32, f32, or s32)", toks[*pos].text);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            int lhs_v = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (lhs_v < 0) {
                diag_error(diags, lloc, "expected virtual register on left side of shader '%s' condition", kw);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            int cmp_op = -1;
            if (*pos < ntoks) {
                TokenKind ck = toks[*pos].kind;
                if (ck == TOK_LT)       { cmp_op = SH_CMP_LT; (*pos)++; }
                else if (ck == TOK_LE)  { cmp_op = SH_CMP_LE; (*pos)++; }
                else if (ck == TOK_GT)  { cmp_op = SH_CMP_GT; (*pos)++; }
                else if (ck == TOK_GE)  { cmp_op = SH_CMP_GE; (*pos)++; }
                else if (ck == TOK_EQEQ){ cmp_op = SH_CMP_EQ; (*pos)++; }
                else if (ck == TOK_NEQ) { cmp_op = SH_CMP_NE; (*pos)++; }
                else if (ck == TOK_BANG && *pos + 1 < ntoks && toks[*pos + 1].kind == TOK_EQ) {
                    cmp_op = SH_CMP_NE; (*pos) += 2;
                }
            }
            if (cmp_op < 0) {
                diag_error(diags, lloc, "expected comparison operator (<, <=, >, >=, ==, ~=, !=) in shader '%s'", kw);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            int rhs_v = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (rhs_v < 0) {
                diag_error(diags, lloc, "expected virtual register on right side of shader '%s' condition", kw);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            const char *want_kw = is_while ? "do" : "then";
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT || strcmp(toks[*pos].text, want_kw) != 0) {
                diag_error(diags, lloc, "expected '%s' at end of shader '%s' header", want_kw, kw);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens on shader '%s'", kw);
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            uint32_t imm = (uint32_t)cmp_op | ((uint32_t)cmptype << 8);
            if (is_while) {
                cf_stack[cf_depth++] = 3;
                sh_push_op(out_decl, (ShaderIrOp){ .op = SH_OP_WHILE_BEGIN });
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_WHILE_COND, .dst = 0,
                    .src0 = (uint8_t)lhs_v, .src1 = (uint8_t)rhs_v, .imm32 = imm
                });
            } else {
                cf_stack[cf_depth++] = 1;
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_IF, .dst = 0,
                    .src0 = (uint8_t)lhs_v, .src1 = (uint8_t)rhs_v, .imm32 = imm
                });
            }
            continue;
        }

        /* end_shader */
        if (ascii_strcasecmp(kw, "end_shader") == 0) {
            (*pos)++;
            if (cf_depth > 0) {
                diag_error(diags, lloc, "'end_shader' is not allowed inside an open 'if' or 'while' block");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected tokens after 'end_shader'");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            sh_push_op(out_decl, (ShaderIrOp){ .op = SH_OP_END });
            continue;
        }

        /* buffer <alias> @ <id> */
        if (ascii_strcasecmp(kw, "buffer") == 0) {
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                diag_error(diags, lloc, "expected buffer alias name after 'buffer'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            const char *aname = toks[*pos].text;
            SrcLoc aloc = toks[*pos].loc;
            (*pos)++;
            if (sh_is_reserved_name(aname) || sh_has_any_alias(aliases, alias_len, aname)) {
                diag_error(diags, aloc, "invalid or duplicate shader buffer alias '%s'", aname);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_AT) {
                diag_error(diags, aloc, "expected '@' in 'buffer <alias> @ <id>'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            I128 bid;
            if (!sh_eval_const_expr(toks, ntoks, pos, eval_fn, eval_ud, aliases, alias_len, diags, aloc, &bid) ||
                bid.hi != 0 || bid.lo >= SH_BUF_MAX) {
                diag_error(diags, aloc, "shader buffer id must be in range 0..%d", SH_BUF_MAX - 1);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected tokens after buffer declaration");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            if (alias_len == alias_cap) {
                alias_cap = alias_cap ? alias_cap * 2 : 16;
                aliases = (ShAlias *)xrealloc(aliases, alias_cap * sizeof(ShAlias));
            }
            aliases[alias_len++] = (ShAlias){ xstrdup(aname), SH_ALIAS_BUF, (uint8_t)bid.lo };
            if ((uint32_t)bid.lo + 1 > out_decl->num_bufs) {
                out_decl->num_bufs = (uint32_t)bid.lo + 1;
            }
            continue;
        }

        /* uniform <alias> @ <slot> */
        if (ascii_strcasecmp(kw, "uniform") == 0) {
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                diag_error(diags, lloc, "expected uniform alias name after 'uniform'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            const char *aname = toks[*pos].text;
            SrcLoc aloc = toks[*pos].loc;
            (*pos)++;
            if (sh_is_reserved_name(aname) || sh_has_any_alias(aliases, alias_len, aname)) {
                diag_error(diags, aloc, "invalid or duplicate shader uniform alias '%s'", aname);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_AT) {
                diag_error(diags, aloc, "expected '@' in 'uniform <alias> @ <slot>'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            I128 uid;
            if (!sh_eval_const_expr(toks, ntoks, pos, eval_fn, eval_ud, aliases, alias_len, diags, aloc, &uid) ||
                uid.hi != 0 || uid.lo >= SH_UNIF_MAX) {
                diag_error(diags, aloc, "shader uniform slot must be in range 0..%d", SH_UNIF_MAX - 1);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected tokens after uniform declaration");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            if (alias_len == alias_cap) {
                alias_cap = alias_cap ? alias_cap * 2 : 16;
                aliases = (ShAlias *)xrealloc(aliases, alias_cap * sizeof(ShAlias));
            }
            aliases[alias_len++] = (ShAlias){ xstrdup(aname), SH_ALIAS_UNIF, (uint8_t)uid.lo };
            continue;
        }

        /* let <alias> @ vN [, <alias2> @ vM ...] */
        if (ascii_strcasecmp(kw, "let") == 0) {
            (*pos)++;
            for (;;) {
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(diags, lloc, "expected alias name in shader 'let'");
                    had_err = true; break;
                }
                const char *aname = toks[*pos].text;
                SrcLoc aloc = toks[*pos].loc;
                (*pos)++;
                if (sh_is_reserved_name(aname) || sh_has_any_alias(aliases, alias_len, aname)) {
                    diag_error(diags, aloc, "invalid or duplicate shader alias '%s'", aname);
                    had_err = true; break;
                }
                if (*pos >= ntoks || toks[*pos].kind != TOK_AT) {
                    diag_error(diags, aloc, "expected '@' in shader 'let <alias> @ vN'");
                    had_err = true; break;
                }
                (*pos)++;
                int vr = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                             ? sh_parse_raw_vreg(toks[*pos].text) : -1;
                if (vr < 0) {
                    diag_error(diags, aloc, "shader 'let' target must be a virtual register v0..v31");
                    had_err = true; break;
                }
                (*pos)++;
                if (alias_len == alias_cap) {
                    alias_cap = alias_cap ? alias_cap * 2 : 16;
                    aliases = (ShAlias *)xrealloc(aliases, alias_cap * sizeof(ShAlias));
                }
                aliases[alias_len++] = (ShAlias){ xstrdup(aname), SH_ALIAS_VREG, (uint8_t)vr };
                if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                    (*pos)++;
                    continue;
                }
                break;
            }
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens on shader 'let'");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            continue;
        }

        /* store32 <buf>[<off_vreg>], <val_vreg> */
        if (ascii_strcasecmp(kw, "store32") == 0) {
            (*pos)++;
            int bid = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                          ? sh_find_alias(aliases, alias_len, toks[*pos].text, SH_ALIAS_BUF) : -1;
            if (bid < 0) {
                diag_error(diags, lloc, "'store32' expects a declared buffer alias");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_LBRACKET) {
                diag_error(diags, lloc, "expected '[' after buffer name in 'store32'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            int off_v = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (off_v < 0) {
                diag_error(diags, lloc, "'store32' byte offset must be a virtual register v0..v31");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
                diag_error(diags, lloc, "expected ']' in 'store32'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
                diag_error(diags, lloc, "expected ',' before value register in 'store32'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            int val_v = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (val_v < 0) {
                diag_error(diags, lloc, "'store32' value must be a virtual register v0..v31");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens on 'store32'");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            sh_push_op(out_decl, (ShaderIrOp){
                .op = SH_OP_STORE_U32, .dst = (uint8_t)bid,
                .src0 = (uint8_t)off_v, .src1 = (uint8_t)val_v, .imm32 = 0
            });
            continue;
        }

        /* Assignment: <dst_vreg> = <rhs> */
        int dst_v = sh_resolve_vreg(aliases, alias_len, kw);
        if (dst_v < 0) {
            diag_error(diags, lloc, "unknown shader statement or register '%s'", kw);
            had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
        }
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_EQ) {
            diag_error(diags, lloc, "expected '=' after shader destination register '%s'", kw);
            had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
        }
        (*pos)++;
        if (sh_at_eol(toks, ntoks, *pos)) {
            diag_error(diags, lloc, "expected expression after '=' in shader");
            had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
        }

        /* RHS Form 1: load32 <buf>[<off_vreg>] */
        if (toks[*pos].kind == TOK_IDENT && ascii_strcasecmp(toks[*pos].text, "load32") == 0) {
            (*pos)++;
            int bid = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                          ? sh_find_alias(aliases, alias_len, toks[*pos].text, SH_ALIAS_BUF) : -1;
            if (bid < 0) {
                diag_error(diags, lloc, "'load32' expects a declared buffer alias");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_LBRACKET) {
                diag_error(diags, lloc, "expected '[' after buffer name in 'load32'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            int off_v = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (off_v < 0) {
                diag_error(diags, lloc, "'load32' byte offset must be a virtual register v0..v31");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
                diag_error(diags, lloc, "expected ']' in 'load32'");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens on 'load32'");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            sh_push_op(out_decl, (ShaderIrOp){
                .op = SH_OP_LOAD_U32, .dst = (uint8_t)dst_v,
                .src0 = (uint8_t)bid, .src1 = (uint8_t)off_v, .imm32 = 0
            });
            continue;
        }

        /* RHS Form 1b: Math / Conversion builtins: fn(a), fn(a, b), fma(a, b, c) */
        if (toks[*pos].kind == TOK_IDENT && *pos + 1 < ntoks && toks[*pos + 1].kind == TOK_LPAREN) {
            const char *fn = toks[*pos].text;
            uint8_t op_id = 0xff;
            int arity = 0;
            if (ascii_strcasecmp(fn, "fadd") == 0)            { op_id = SH_OP_FADD;       arity = 2; }
            else if (ascii_strcasecmp(fn, "fsub") == 0)       { op_id = SH_OP_FSUB;       arity = 2; }
            else if (ascii_strcasecmp(fn, "fmul") == 0)       { op_id = SH_OP_FMUL;       arity = 2; }
            else if (ascii_strcasecmp(fn, "fmin") == 0)       { op_id = SH_OP_FMIN;       arity = 2; }
            else if (ascii_strcasecmp(fn, "fmax") == 0)       { op_id = SH_OP_FMAX;       arity = 2; }
            else if (ascii_strcasecmp(fn, "fma") == 0)        { op_id = SH_OP_FMA;        arity = 3; }
            else if (ascii_strcasecmp(fn, "fneg") == 0)       { op_id = SH_OP_FNEG;       arity = 1; }
            else if (ascii_strcasecmp(fn, "fabs") == 0)       { op_id = SH_OP_FABS;       arity = 1; }
            else if (ascii_strcasecmp(fn, "frcp") == 0)       { op_id = SH_OP_FRCP;       arity = 1; }
            else if (ascii_strcasecmp(fn, "frsq") == 0)       { op_id = SH_OP_FRSQ;       arity = 1; }
            else if (ascii_strcasecmp(fn, "fsqrt") == 0)      { op_id = SH_OP_FSQRT;      arity = 1; }
            else if (ascii_strcasecmp(fn, "ffloor") == 0)     { op_id = SH_OP_FFLOOR;     arity = 1; }
            else if (ascii_strcasecmp(fn, "u32_to_f32") == 0) { op_id = SH_OP_U32_TO_F32; arity = 1; }
            else if (ascii_strcasecmp(fn, "f32_to_u32") == 0) { op_id = SH_OP_F32_TO_U32; arity = 1; }
            else if (ascii_strcasecmp(fn, "s32_to_f32") == 0) { op_id = SH_OP_S32_TO_F32; arity = 1; }
            else if (ascii_strcasecmp(fn, "f32_to_s32") == 0) { op_id = SH_OP_F32_TO_S32; arity = 1; }
            if (op_id == 0xff) {
                diag_error(diags, toks[*pos].loc, "unknown shader builtin '%s'", fn);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos) += 2; /* consume fn and '(' */
            int args[3] = { 0, 0, 0 };
            bool ok_args = true;
            for (int a = 0; a < arity; a++) {
                int vr = (*pos < ntoks && toks[*pos].kind == TOK_IDENT)
                             ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
                if (vr < 0) {
                    diag_error(diags, lloc, "shader builtin '%s' argument %d must be a virtual register", fn, a + 1);
                    ok_args = false; break;
                }
                args[a] = vr;
                (*pos)++;
                if (a + 1 < arity) {
                    if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
                        diag_error(diags, lloc, "expected ',' in shader builtin '%s'", fn);
                        ok_args = false; break;
                    }
                    (*pos)++;
                }
            }
            if (!ok_args || *pos >= ntoks || toks[*pos].kind != TOK_RPAREN) {
                if (ok_args) diag_error(diags, lloc, "expected ')' after shader builtin '%s' arguments", fn);
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            (*pos)++;
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens after shader builtin '%s'", fn);
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);
            sh_push_op(out_decl, (ShaderIrOp){
                .op = op_id, .dst = (uint8_t)dst_v,
                .src0 = (uint8_t)args[0],
                .src1 = (uint8_t)((arity >= 2) ? args[1] : 0),
                .imm32 = (uint32_t)((arity == 3) ? args[2] : 0)
            });
            continue;
        }

        /* RHS Form 2: local_id.{x,y,z} | wg_id.{x,y,z} | global_id.{x,y,z} */
        if (toks[*pos].kind == TOK_IDENT && *pos + 2 < ntoks &&
            toks[*pos + 1].kind == TOK_DOT && toks[*pos + 2].kind == TOK_IDENT) {
            int sys_base = -1;
            if (ascii_strcasecmp(toks[*pos].text, "local_id") == 0)       sys_base = SH_SYS_LOCAL_ID_X;
            else if (ascii_strcasecmp(toks[*pos].text, "wg_id") == 0)     sys_base = SH_SYS_WG_ID_X;
            else if (ascii_strcasecmp(toks[*pos].text, "global_id") == 0) sys_base = SH_SYS_GLOBAL_ID_X;
            if (sys_base >= 0) {
                const char *ax = toks[*pos + 2].text;
                int comp = (strcmp(ax, "x") == 0) ? 0 :
                           (strcmp(ax, "y") == 0) ? 1 :
                           (strcmp(ax, "z") == 0) ? 2 : -1;
                if (comp < 0) {
                    diag_error(diags, toks[*pos + 2].loc, "expected '.x', '.y', or '.z' on system input");
                    had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
                }
                *pos += 3;
                if (!sh_at_eol(toks, ntoks, *pos)) {
                    diag_error(diags, toks[*pos].loc, "unexpected trailing tokens after system input");
                    had_err = true;
                }
                sh_skip_eol(toks, ntoks, pos);
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_MOV_SYS, .dst = (uint8_t)dst_v,
                    .src0 = (uint8_t)(sys_base + comp), .src1 = 0, .imm32 = 0
                });
                continue;
            }
        }

        /* RHS Form 3: <uniform_alias> alone */
        if (toks[*pos].kind == TOK_IDENT && sh_at_eol(toks, ntoks, *pos + 1)) {
            int uslot = sh_find_alias(aliases, alias_len, toks[*pos].text, SH_ALIAS_UNIF);
            if (uslot >= 0) {
                (*pos)++;
                sh_skip_eol(toks, ntoks, pos);
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_MOV_UNIFORM, .dst = (uint8_t)dst_v,
                    .src0 = (uint8_t)uslot, .src1 = 0, .imm32 = 0
                });
                continue;
            }
        }

        /* RHS Form 4: starts with vreg -> copy, vreg binop vreg, or vreg immop const_expr */
        int lhs_v = (toks[*pos].kind == TOK_IDENT)
                        ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
        if (lhs_v >= 0) {
            (*pos)++;
            if (sh_at_eol(toks, ntoks, *pos)) {
                sh_skip_eol(toks, ntoks, pos);
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_MOV_REG, .dst = (uint8_t)dst_v,
                    .src0 = (uint8_t)lhs_v, .src1 = 0, .imm32 = 0
                });
                continue;
            }
            TokenKind opk = toks[*pos].kind;
            SrcLoc oploc = toks[*pos].loc;
            (*pos)++;
            if (sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, oploc, "expected right-hand operand in shader expression");
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }

            /* Check vreg-vreg binary op */
            int rhs_v = (toks[*pos].kind == TOK_IDENT && sh_at_eol(toks, ntoks, *pos + 1))
                            ? sh_resolve_vreg(aliases, alias_len, toks[*pos].text) : -1;
            if (rhs_v >= 0) {
                uint8_t irop = 0xff;
                switch (opk) {
                case TOK_PLUS:  irop = SH_OP_ADD_U32; break;
                case TOK_MINUS: irop = SH_OP_SUB_U32; break;
                case TOK_STAR:  irop = SH_OP_MUL_U32; break;
                case TOK_AMP:   irop = SH_OP_AND_U32; break;
                case TOK_PIPE:  irop = SH_OP_OR_U32;  break;
                case TOK_CARET: irop = SH_OP_XOR_U32; break;
                default: break;
                }
                if (irop == 0xff) {
                    diag_error(diags, oploc, "unsupported register-register operator in shader (shifts require constant count)");
                    had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
                }
                (*pos)++;
                sh_skip_eol(toks, ntoks, pos);
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = irop, .dst = (uint8_t)dst_v,
                    .src0 = (uint8_t)lhs_v, .src1 = (uint8_t)rhs_v, .imm32 = 0
                });
                continue;
            }

            /* Otherwise right operand is a compile-time constant expression */
            I128 iv;
            if (!sh_eval_const_expr(toks, ntoks, pos, eval_fn, eval_ud, aliases, alias_len, diags, oploc, &iv)) {
                had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
            }
            if (!sh_at_eol(toks, ntoks, *pos)) {
                diag_error(diags, toks[*pos].loc, "unexpected trailing tokens in shader expression");
                had_err = true;
            }
            sh_skip_eol(toks, ntoks, pos);

            if (opk == TOK_SHL || opk == TOK_SHR) {
                if (iv.hi != 0 || iv.lo >= 32) {
                    diag_error(diags, oploc, "shader shift count must be in range 0..31");
                    had_err = true; continue;
                }
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = (opk == TOK_SHL) ? SH_OP_SHL_U32_IMM : SH_OP_SHR_U32_IMM,
                    .dst = (uint8_t)dst_v, .src0 = (uint8_t)lhs_v, .src1 = 0,
                    .imm32 = (uint32_t)iv.lo
                });
                continue;
            }
            if (!i128_fits_data_width(iv, 32)) {
                diag_error(diags, oploc, "shader 32-bit immediate out of range");
                had_err = true; continue;
            }
            uint32_t imm32 = (uint32_t)iv.lo;
            uint8_t irop = 0xff;
            if (opk == TOK_PLUS)       irop = SH_OP_ADD_U32_IMM;
            else if (opk == TOK_MINUS) { irop = SH_OP_ADD_U32_IMM; imm32 = (uint32_t)(0u - imm32); }
            else if (opk == TOK_AMP)   irop = SH_OP_AND_U32_IMM;
            else if (opk == TOK_PIPE)  irop = SH_OP_OR_U32_IMM;
            if (irop == 0xff) {
                diag_error(diags, oploc, "unsupported immediate operator in shader (supported: +, -, &, |, <<, >>)");
                had_err = true; continue;
            }
            sh_push_op(out_decl, (ShaderIrOp){
                .op = irop, .dst = (uint8_t)dst_v, .src0 = (uint8_t)lhs_v, .src1 = 0,
                .imm32 = imm32
            });
            continue;
        }

        /* RHS Form 4b: IEEE-754 f32 literal: [+-] TOK_FLOAT -> SH_OP_MOV_IMM */
        {
            size_t fpos = *pos;
            bool fneg = false;
            if (fpos < ntoks && (toks[fpos].kind == TOK_MINUS || toks[fpos].kind == TOK_PLUS)) {
                fneg = (toks[fpos].kind == TOK_MINUS);
                fpos++;
            }
            if (fpos < ntoks && toks[fpos].kind == TOK_FLOAT) {
                float fv = strtof(toks[fpos].text, NULL);
                uint32_t fbits = 0;
                memcpy(&fbits, &fv, sizeof(fbits));
                if (fneg) fbits ^= 0x80000000u;
                *pos = fpos + 1;
                if (!sh_at_eol(toks, ntoks, *pos)) {
                    diag_error(diags, toks[*pos].loc, "unexpected trailing tokens after shader float literal");
                    had_err = true;
                }
                sh_skip_eol(toks, ntoks, pos);
                sh_push_op(out_decl, (ShaderIrOp){
                    .op = SH_OP_MOV_IMM, .dst = (uint8_t)dst_v, .src0 = 0, .src1 = 0,
                    .imm32 = fbits
                });
                continue;
            }
        }

        /* RHS Form 5: compile-time constant expression -> SH_OP_MOV_IMM */
        I128 cv;
        if (!sh_eval_const_expr(toks, ntoks, pos, eval_fn, eval_ud, aliases, alias_len, diags, lloc, &cv)) {
            had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
        }
        if (!i128_fits_data_width(cv, 32)) {
            diag_error(diags, lloc, "shader 32-bit immediate out of range");
            had_err = true; sh_skip_eol(toks, ntoks, pos); continue;
        }
        if (!sh_at_eol(toks, ntoks, *pos)) {
            diag_error(diags, toks[*pos].loc, "unexpected trailing tokens in shader constant assignment");
            had_err = true;
        }
        sh_skip_eol(toks, ntoks, pos);
        sh_push_op(out_decl, (ShaderIrOp){
            .op = SH_OP_MOV_IMM, .dst = (uint8_t)dst_v, .src0 = 0, .src1 = 0,
            .imm32 = (uint32_t)cv.lo
        });
    }

    for (size_t i = 0; i < alias_len; i++) free(aliases[i].name);
    free(aliases);

    if (!closed) {
        diag_error(diags, kw_loc, "unterminated 'shader' block (missing 'end')");
        shader_decl_free(out_decl);
        return false;
    }
    if (had_err) {
        shader_decl_free(out_decl);
        return false;
    }
    return true;
}

/* ============================================================================
 * Target Lowering Backends (Bit-for-Bit Identical to std/gpu/adreno/ir3.asm)
 * ============================================================================ */

enum {
    IR3_V0_BASE      = 4,
    IR3_SCR0_LO      = 20,
    IR3_SCR0_HI      = 36,
    IR3_WGID_X       = 192,
    IR3_P0_X         = 248,
    IR3_FULL_REGS_LO = 6,
    IR3_FULL_REGS_HI = 10,
    IR3_ALIGN        = 16,

    IR3_TYPE_F32     = 1,
    IR3_TYPE_U32     = 3,
    IR3_TYPE_S32     = 5,

    IR3_ADD_F        = 0,
    IR3_MIN_F        = 1,
    IR3_MAX_F        = 2,
    IR3_MUL_F        = 3,
    IR3_CMPS_F       = 5,
    IR3_ABSNEG_F     = 6,
    IR3_FLOOR_F      = 9,
    IR3_ADD_U        = 16,
    IR3_SUB_U        = 18,
    IR3_CMPS_U       = 20,
    IR3_CMPS_S       = 21,
    IR3_AND_B        = 28,
    IR3_OR_B         = 29,
    IR3_XOR_B        = 31,
    IR3_MUL_U24      = 48,
    IR3_MULL_U       = 50,
    IR3_SHL_B        = 54,
    IR3_SHR_B        = 55,

    IR3_CAT4_RCP     = 0,
    IR3_CAT4_RSQ     = 1,
    IR3_CAT4_SQRT    = 6,

    IR3_CF_IF         = 1,
    IR3_CF_IF_ELSE    = 2,
    IR3_CF_WHILE_HDR  = 3,
    IR3_CF_WHILE_COND = 4,
};

static uint64_t ir3_nop(uint32_t rpt, uint32_t sy, uint32_t ss) {
    return ((uint64_t)(sy & 1u) << 60) | ((uint64_t)(ss & 1u) << 44) | ((uint64_t)(rpt & 7u) << 40);
}
static uint64_t ir3_jp_nop(void) {
    return 1ULL << 59;
}
static uint64_t ir3_end(void) {
    return 6ULL << 55;
}
static uint64_t ir3_br(uint32_t inv1, int32_t off) {
    return (1ULL << 55) | ((uint64_t)(inv1 & 1u) << 52) | (uint64_t)(uint32_t)off;
}
static uint64_t ir3_jump(int32_t off) {
    return (2ULL << 55) | (uint64_t)(uint32_t)off;
}
static uint64_t ir3_mov_imm(uint32_t dst, uint32_t imm32) {
    return (1ULL << 61) | (2ULL << 53) | (3ULL << 50) | (3ULL << 46) |
           ((uint64_t)(dst & 0xffu) << 32) | (uint64_t)imm32;
}
static uint64_t ir3_mov_const(uint32_t dst, uint32_t cslot) {
    return (1ULL << 61) | (1ULL << 53) | (3ULL << 50) | (3ULL << 46) |
           ((uint64_t)(dst & 0xffu) << 32) | (uint64_t)(cslot & 0x7ffu);
}
static uint64_t ir3_mov_gpr(uint32_t dst, uint32_t src) {
    return (1ULL << 61) | (3ULL << 50) | (3ULL << 46) |
           ((uint64_t)(dst & 0xffu) << 32) | (uint64_t)(src & 0xffu);
}
static uint64_t ir3_cov(uint32_t dst, uint32_t src, uint32_t src_type, uint32_t dst_type) {
    uint64_t round = (dst_type == IR3_TYPE_F32) ? (1ULL << 55) : 0ULL;
    return (1ULL << 61) | round | ((uint64_t)(src_type & 7u) << 50) | ((uint64_t)(dst_type & 7u) << 46) |
           ((uint64_t)(dst & 0xffu) << 32) | (uint64_t)(src & 0xffu);
}
static uint64_t ir3_cat2(uint32_t op, uint32_t cond, uint32_t dst, uint32_t s1, uint32_t s2) {
    return (2ULL << 61) | ((uint64_t)(op & 0x3fu) << 53) | (1ULL << 52) |
           ((uint64_t)(cond & 7u) << 48) | ((uint64_t)(dst & 0xffu) << 32) |
           ((uint64_t)(s2 & 0xffffu) << 16) | (uint64_t)(s1 & 0xffffu);
}
static uint64_t ir3_mad_f32(uint32_t dst, uint32_t s1, uint32_t s2, uint32_t s3) {
    return (3ULL << 61) | (7ULL << 55) | ((uint64_t)(s2 & 0xffu) << 47) |
           ((uint64_t)(dst & 0xffu) << 32) | ((uint64_t)(s3 & 0xffu) << 16) | (uint64_t)(s1 & 0xffu);
}
static uint64_t ir3_cat4(uint32_t opc, uint32_t dst, uint32_t src) {
    return (4ULL << 61) | ((uint64_t)(opc & 0x3fu) << 53) | (1ULL << 52) |
           ((uint64_t)(dst & 0xffu) << 32) | (uint64_t)(src & 0xffffu);
}
static uint64_t ir3_stg_u32(uint32_t base_gpr, uint32_t val_gpr) {
    return (6ULL << 61) | (3ULL << 54) | (3ULL << 49) |
           ((uint64_t)(base_gpr & 0xffu) << 41) | (1ULL << 40) |
           (1ULL << 24) | (3ULL << 22) | ((uint64_t)(val_gpr & 0xffu) << 1);
}
static uint64_t ir3_ldg_u32(uint32_t dst_gpr, uint32_t base_gpr) {
    return (6ULL << 61) | (3ULL << 49) | ((uint64_t)(dst_gpr & 0xffu) << 32) |
           (1ULL << 24) | (1ULL << 23) | ((uint64_t)(base_gpr & 0xffu) << 14) | 1ULL;
}

static void emit_u64_le(ByteBuf *b, uint64_t v) {
    uint8_t tmp[8];
    for (int i = 0; i < 8; i++) tmp[i] = (uint8_t)((v >> (i * 8)) & 0xffu);
    bytebuf_append(b, tmp, 8);
}

static void patch_u32_le(ByteBuf *b, size_t insn_idx, uint32_t v) {
    size_t off = insn_idx * 8u;
    b->data[off + 0] = (uint8_t)(v & 0xffu);
    b->data[off + 1] = (uint8_t)((v >> 8) & 0xffu);
    b->data[off + 2] = (uint8_t)((v >> 16) & 0xffu);
    b->data[off + 3] = (uint8_t)((v >> 24) & 0xffu);
}

static void emit_addr64(ByteBuf *b, uint32_t base_cslot, uint32_t off_gpr, uint32_t scr0) {
    uint32_t scr1 = scr0 + 1u;
    emit_u64_le(b, ir3_cat2(IR3_ADD_U, 0, scr0, off_gpr, 0x1000u | base_cslot));
    emit_u64_le(b, ir3_nop(3, 0, 0));
    emit_u64_le(b, ir3_cat2(IR3_CMPS_U, 0, scr1, scr0, off_gpr));
    emit_u64_le(b, ir3_nop(3, 0, 0));
    emit_u64_le(b, ir3_cat2(IR3_ADD_U, 0, scr1, scr1, 0x1000u | (base_cslot + 1u)));
    emit_u64_le(b, ir3_nop(5, 0, 0));
}

bool shader_lower_target(const ShaderDecl *sh, const char *target_name,
                         ByteBuf *out_bytes, ShaderArtifactMeta *out_meta,
                         DiagList *diags, SrcLoc emit_loc) {
    bytebuf_clear(out_bytes);
    memset(out_meta, 0, sizeof(*out_meta));
    out_meta->op_count = (uint32_t)sh->op_len;
    out_meta->num_bufs = sh->num_bufs;
    out_meta->local_x  = sh->local_x;
    out_meta->local_y  = sh->local_y;
    out_meta->local_z  = sh->local_z;
    out_meta->buf_cbase  = 0;
    out_meta->user_cbase = sh->num_bufs * 2u;

    if (ascii_strcasecmp(target_name, "shader_ir") == 0) {
        for (size_t i = 0; i < sh->op_len; i++) {
            const ShaderIrOp *op = &sh->ops[i];
            uint8_t rec[8];
            rec[0] = op->op;
            rec[1] = op->dst;
            rec[2] = op->src0;
            rec[3] = op->src1;
            rec[4] = (uint8_t)(op->imm32 & 0xffu);
            rec[5] = (uint8_t)((op->imm32 >> 8) & 0xffu);
            rec[6] = (uint8_t)((op->imm32 >> 16) & 0xffu);
            rec[7] = (uint8_t)((op->imm32 >> 24) & 0xffu);
            bytebuf_append(out_bytes, rec, 8);
        }
        out_meta->code_bytes  = out_bytes->len;
        out_meta->instr_units = (uint32_t)sh->op_len;
        return true;
    }

    if (ascii_strcasecmp(target_name, "adreno_a7xx") != 0) {
        diag_error(diags, emit_loc, "unknown shader emit target '%s' (supported: adreno_a7xx, shader_ir)", target_name);
        return false;
    }

    if (sh->num_bufs > SH_BUF_MAX) {
        diag_error(diags, emit_loc, "shader exceeds maximum buffer count (%d)", SH_BUF_MAX);
        return false;
    }

    /* Two-tier dynamic scratch placement matching std/gpu/adreno/ir3.asm */
    uint32_t max_vreg = 0;
    for (size_t i = 0; i < sh->op_len; i++) {
        const ShaderIrOp *op = &sh->ops[i];
        if (op->op == SH_OP_END) break;
        if (op->op != SH_OP_STORE_U32 && op->op < SH_OP_IF) {
            if (op->dst > max_vreg) max_vreg = op->dst;
        }
        if (op->op >= SH_OP_ADD_U32 && op->op != SH_OP_LOAD_U32 &&
            op->op != SH_OP_ELSE && op->op != SH_OP_ENDIF &&
            op->op != SH_OP_WHILE_BEGIN && op->op != SH_OP_WHILE_END) {
            if (op->src0 > max_vreg) max_vreg = op->src0;
        }
        if ((op->op >= SH_OP_ADD_U32 && op->op <= SH_OP_XOR_U32) ||
            op->op == SH_OP_STORE_U32 || op->op == SH_OP_LOAD_U32 ||
            (op->op >= SH_OP_FADD && op->op <= SH_OP_FMA) ||
            op->op == SH_OP_IF || op->op == SH_OP_WHILE_COND) {
            if (op->src1 > max_vreg) max_vreg = op->src1;
        }
        if (op->op == SH_OP_FMA && op->imm32 > max_vreg) {
            max_vreg = op->imm32;
        }
    }
    uint32_t scr0      = (max_vreg < 16u) ? IR3_SCR0_LO : IR3_SCR0_HI;
    uint32_t scr1      = scr0 + 1u;
    uint32_t scr2      = scr0 + 2u;
    uint32_t scr3      = scr0 + 3u;
    uint32_t full_regs = (max_vreg < 16u) ? IR3_FULL_REGS_LO : IR3_FULL_REGS_HI;

    struct { uint32_t kind; size_t patch_idx; size_t hdr_idx; } cf_stack[SH_CF_MAX_DEPTH];
    size_t cf_depth = 0, max_cf_depth = 0;

    bool saw_end = false;
    for (size_t i = 0; i < sh->op_len; i++) {
        const ShaderIrOp *op = &sh->ops[i];
        switch (op->op) {
        case SH_OP_END:
            if (cf_depth != 0) {
                diag_error(diags, emit_loc, "shader 'end_shader' inside unclosed control flow block");
                return false;
            }
            emit_u64_le(out_bytes, ir3_nop(0, 1, 1));
            emit_u64_le(out_bytes, ir3_end());
            saw_end = true;
            break;
        case SH_OP_MOV_IMM:
            emit_u64_le(out_bytes, ir3_mov_imm(IR3_V0_BASE + op->dst, op->imm32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_MOV_UNIFORM:
            emit_u64_le(out_bytes, ir3_mov_const(IR3_V0_BASE + op->dst, sh->num_bufs * 2u + op->src0));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_MOV_REG:
            emit_u64_le(out_bytes, ir3_mov_gpr(IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_MOV_SYS:
            if (op->src0 < SH_SYS_WG_ID_X) {
                emit_u64_le(out_bytes, ir3_mov_gpr(IR3_V0_BASE + op->dst, op->src0));
            } else if (op->src0 < SH_SYS_GLOBAL_ID_X) {
                emit_u64_le(out_bytes, ir3_mov_gpr(IR3_V0_BASE + op->dst, IR3_WGID_X + (op->src0 - SH_SYS_WG_ID_X)));
            } else {
                uint32_t axis = op->src0 - SH_SYS_GLOBAL_ID_X;
                uint32_t dim = (axis == 0) ? sh->local_x : (axis == 1) ? sh->local_y : sh->local_z;
                emit_u64_le(out_bytes, ir3_mov_imm(scr0, dim));
                emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
                emit_u64_le(out_bytes, ir3_cat2(IR3_MUL_U24, 0, scr1, IR3_WGID_X + axis, scr0));
                emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
                emit_u64_le(out_bytes, ir3_cat2(IR3_ADD_U, 0, IR3_V0_BASE + op->dst, scr1, axis));
            }
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_ADD_U32:
        case SH_OP_SUB_U32:
        case SH_OP_AND_U32:
        case SH_OP_OR_U32:
        case SH_OP_XOR_U32:
        case SH_OP_FADD:
        case SH_OP_FMUL:
        case SH_OP_FMIN:
        case SH_OP_FMAX: {
            uint32_t opc = (op->op == SH_OP_ADD_U32) ? IR3_ADD_U :
                           (op->op == SH_OP_SUB_U32) ? IR3_SUB_U :
                           (op->op == SH_OP_AND_U32) ? IR3_AND_B :
                           (op->op == SH_OP_OR_U32)  ? IR3_OR_B  :
                           (op->op == SH_OP_XOR_U32) ? IR3_XOR_B :
                           (op->op == SH_OP_FADD)    ? IR3_ADD_F :
                           (op->op == SH_OP_FMUL)    ? IR3_MUL_F :
                           (op->op == SH_OP_FMIN)    ? IR3_MIN_F : IR3_MAX_F;
            emit_u64_le(out_bytes, ir3_cat2(opc, 0, IR3_V0_BASE + op->dst,
                                            IR3_V0_BASE + op->src0, IR3_V0_BASE + op->src1));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        }
        case SH_OP_FSUB:
            emit_u64_le(out_bytes, ir3_cat2(IR3_ADD_F, 0, IR3_V0_BASE + op->dst,
                                            IR3_V0_BASE + op->src0, (IR3_V0_BASE + op->src1) | 0x4000u));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_FMA:
            emit_u64_le(out_bytes, ir3_mad_f32(IR3_V0_BASE + op->dst,
                                               IR3_V0_BASE + op->src0,
                                               IR3_V0_BASE + op->src1,
                                               IR3_V0_BASE + op->imm32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_FNEG:
            emit_u64_le(out_bytes, ir3_cat2(IR3_ABSNEG_F, 0, IR3_V0_BASE + op->dst,
                                            (IR3_V0_BASE + op->src0) | 0x4000u, 0));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_FABS:
            emit_u64_le(out_bytes, ir3_cat2(IR3_ABSNEG_F, 0, IR3_V0_BASE + op->dst,
                                            (IR3_V0_BASE + op->src0) | 0x8000u, 0));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_FFLOOR:
            emit_u64_le(out_bytes, ir3_cat2(IR3_FLOOR_F, 0, IR3_V0_BASE + op->dst,
                                            IR3_V0_BASE + op->src0, 0));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_FRCP:
        case SH_OP_FRSQ:
        case SH_OP_FSQRT: {
            uint32_t opc = (op->op == SH_OP_FRCP) ? IR3_CAT4_RCP :
                           (op->op == SH_OP_FRSQ) ? IR3_CAT4_RSQ : IR3_CAT4_SQRT;
            emit_u64_le(out_bytes, ir3_nop(5, 0, 0));
            emit_u64_le(out_bytes, ir3_cat4(opc, IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0));
            emit_u64_le(out_bytes, ir3_nop(0, 0, 1)); /* (ss)nop SFU completion */
            break;
        }
        case SH_OP_U32_TO_F32:
            emit_u64_le(out_bytes, ir3_cov(IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0, IR3_TYPE_U32, IR3_TYPE_F32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_F32_TO_U32:
            emit_u64_le(out_bytes, ir3_cov(IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0, IR3_TYPE_F32, IR3_TYPE_U32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_S32_TO_F32:
            emit_u64_le(out_bytes, ir3_cov(IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0, IR3_TYPE_S32, IR3_TYPE_F32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_F32_TO_S32:
            emit_u64_le(out_bytes, ir3_cov(IR3_V0_BASE + op->dst, IR3_V0_BASE + op->src0, IR3_TYPE_F32, IR3_TYPE_S32));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        case SH_OP_MUL_U32: {
            uint32_t ag = IR3_V0_BASE + op->src0;
            uint32_t bg = IR3_V0_BASE + op->src1;
            emit_u64_le(out_bytes, ir3_cat2(IR3_MULL_U, 0, scr0, ag, bg));
            emit_u64_le(out_bytes, ir3_cat2(IR3_SHR_B,  0, scr1, ag, 0x2000u | 16u));
            emit_u64_le(out_bytes, ir3_cat2(IR3_SHR_B,  0, scr3, bg, 0x2000u | 16u));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            emit_u64_le(out_bytes, ir3_cat2(IR3_MULL_U, 0, scr1, scr1, bg));
            emit_u64_le(out_bytes, ir3_cat2(IR3_MULL_U, 0, scr2, ag, scr3));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            emit_u64_le(out_bytes, ir3_cat2(IR3_ADD_U,  0, scr2, scr1, scr2));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            emit_u64_le(out_bytes, ir3_cat2(IR3_SHL_B,  0, scr2, scr2, 0x2000u | 16u));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            emit_u64_le(out_bytes, ir3_cat2(IR3_ADD_U,  0, IR3_V0_BASE + op->dst, scr0, scr2));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        }
        case SH_OP_SHL_U32_IMM:
        case SH_OP_SHR_U32_IMM: {
            uint32_t opc = (op->op == SH_OP_SHL_U32_IMM) ? IR3_SHL_B : IR3_SHR_B;
            emit_u64_le(out_bytes, ir3_cat2(opc, 0, IR3_V0_BASE + op->dst,
                                            IR3_V0_BASE + op->src0, 0x2000u | (op->imm32 & 31u)));
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        }
        case SH_OP_ADD_U32_IMM:
        case SH_OP_AND_U32_IMM:
        case SH_OP_OR_U32_IMM: {
            uint32_t opc = (op->op == SH_OP_ADD_U32_IMM) ? IR3_ADD_U :
                           (op->op == SH_OP_AND_U32_IMM) ? IR3_AND_B : IR3_OR_B;
            if ((uint32_t)(op->imm32 + 1024u) <= 2047u) {
                emit_u64_le(out_bytes, ir3_cat2(opc, 0, IR3_V0_BASE + op->dst,
                                                IR3_V0_BASE + op->src0, 0x2000u | (op->imm32 & 0x7ffu)));
            } else {
                emit_u64_le(out_bytes, ir3_mov_imm(scr0, op->imm32));
                emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
                emit_u64_le(out_bytes, ir3_cat2(opc, 0, IR3_V0_BASE + op->dst,
                                                IR3_V0_BASE + op->src0, scr0));
            }
            emit_u64_le(out_bytes, ir3_nop(3, 0, 0));
            break;
        }
        case SH_OP_STORE_U32:
            emit_addr64(out_bytes, (uint32_t)op->dst * 2u, IR3_V0_BASE + op->src0, scr0);
            emit_u64_le(out_bytes, ir3_stg_u32(scr0, IR3_V0_BASE + op->src1));
            emit_u64_le(out_bytes, ir3_nop(0, 0, 1)); /* (ss)nop WAR sync */
            break;
        case SH_OP_LOAD_U32:
            emit_addr64(out_bytes, (uint32_t)op->src0 * 2u, IR3_V0_BASE + op->src1, scr0);
            emit_u64_le(out_bytes, ir3_ldg_u32(IR3_V0_BASE + op->dst, scr0));
            emit_u64_le(out_bytes, ir3_nop(0, 1, 0)); /* (sy)nop RAW sync */
            break;
        case SH_OP_IF: {
            if (cf_depth >= SH_CF_MAX_DEPTH) {
                diag_error(diags, emit_loc, "shader control flow nesting exceeds limit");
                return false;
            }
            uint32_t cond = op->imm32 & 0xffu;
            uint32_t ct   = op->imm32 >> 8;
            uint32_t opc  = (ct == SH_CMPTYPE_F32) ? IR3_CMPS_F :
                            (ct == SH_CMPTYPE_S32) ? IR3_CMPS_S : IR3_CMPS_U;
            emit_u64_le(out_bytes, ir3_cat2(opc, cond, IR3_P0_X,
                                            IR3_V0_BASE + op->src0, IR3_V0_BASE + op->src1));
            emit_u64_le(out_bytes, ir3_nop(5, 0, 0));
            size_t br_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_br(1, 0));
            cf_stack[cf_depth].kind = IR3_CF_IF;
            cf_stack[cf_depth].patch_idx = br_idx;
            cf_stack[cf_depth].hdr_idx = 0;
            cf_depth++;
            if (cf_depth > max_cf_depth) max_cf_depth = cf_depth;
            break;
        }
        case SH_OP_ELSE: {
            if (cf_depth == 0 || cf_stack[cf_depth - 1].kind != IR3_CF_IF) {
                diag_error(diags, emit_loc, "malformed SH_OP_ELSE in shader");
                return false;
            }
            size_t jmp_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jump(0));
            size_t else_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jp_nop());
            size_t br_idx = cf_stack[cf_depth - 1].patch_idx;
            patch_u32_le(out_bytes, br_idx, (uint32_t)(int32_t)(else_idx - br_idx));
            cf_stack[cf_depth - 1].kind = IR3_CF_IF_ELSE;
            cf_stack[cf_depth - 1].patch_idx = jmp_idx;
            break;
        }
        case SH_OP_ENDIF: {
            if (cf_depth == 0 ||
                (cf_stack[cf_depth - 1].kind != IR3_CF_IF && cf_stack[cf_depth - 1].kind != IR3_CF_IF_ELSE)) {
                diag_error(diags, emit_loc, "malformed SH_OP_ENDIF in shader");
                return false;
            }
            size_t merge_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jp_nop());
            cf_depth--;
            size_t pidx = cf_stack[cf_depth].patch_idx;
            patch_u32_le(out_bytes, pidx, (uint32_t)(int32_t)(merge_idx - pidx));
            break;
        }
        case SH_OP_WHILE_BEGIN: {
            if (cf_depth >= SH_CF_MAX_DEPTH) {
                diag_error(diags, emit_loc, "shader control flow nesting exceeds limit");
                return false;
            }
            size_t hdr_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jp_nop());
            cf_stack[cf_depth].kind = IR3_CF_WHILE_HDR;
            cf_stack[cf_depth].patch_idx = 0;
            cf_stack[cf_depth].hdr_idx = hdr_idx;
            cf_depth++;
            if (cf_depth > max_cf_depth) max_cf_depth = cf_depth;
            break;
        }
        case SH_OP_WHILE_COND: {
            if (cf_depth == 0 || cf_stack[cf_depth - 1].kind != IR3_CF_WHILE_HDR) {
                diag_error(diags, emit_loc, "malformed SH_OP_WHILE_COND in shader");
                return false;
            }
            uint32_t cond = op->imm32 & 0xffu;
            uint32_t ct   = op->imm32 >> 8;
            uint32_t opc  = (ct == SH_CMPTYPE_F32) ? IR3_CMPS_F :
                            (ct == SH_CMPTYPE_S32) ? IR3_CMPS_S : IR3_CMPS_U;
            emit_u64_le(out_bytes, ir3_cat2(opc, cond, IR3_P0_X,
                                            IR3_V0_BASE + op->src0, IR3_V0_BASE + op->src1));
            emit_u64_le(out_bytes, ir3_nop(5, 0, 0));
            size_t br_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_br(1, 0));
            cf_stack[cf_depth - 1].kind = IR3_CF_WHILE_COND;
            cf_stack[cf_depth - 1].patch_idx = br_idx;
            break;
        }
        case SH_OP_WHILE_END: {
            if (cf_depth == 0 || cf_stack[cf_depth - 1].kind != IR3_CF_WHILE_COND) {
                diag_error(diags, emit_loc, "malformed SH_OP_WHILE_END in shader");
                return false;
            }
            size_t hdr_idx = cf_stack[cf_depth - 1].hdr_idx;
            size_t back_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jump((int32_t)(hdr_idx - back_idx)));
            size_t exit_idx = out_bytes->len / 8u;
            emit_u64_le(out_bytes, ir3_jp_nop());
            cf_depth--;
            size_t br_idx = cf_stack[cf_depth].patch_idx;
            patch_u32_le(out_bytes, br_idx, (uint32_t)(int32_t)(exit_idx - br_idx));
            break;
        }
        default:
            diag_error(diags, emit_loc, "invalid ShaderIrOp opcode %u", op->op);
            return false;
        }
        if (saw_end) break;
    }

    if (cf_depth != 0) {
        diag_error(diags, emit_loc, "unclosed control flow block in shader");
        return false;
    }

    if (!saw_end) {
        emit_u64_le(out_bytes, ir3_nop(0, 1, 1));
        emit_u64_le(out_bytes, ir3_end());
    }

    size_t insns = out_bytes->len / 8;
    size_t target = ((insns + 4 + (IR3_ALIGN - 1)) / IR3_ALIGN) * IR3_ALIGN;
    while (insns < target) {
        emit_u64_le(out_bytes, ir3_nop(0, 0, 0));
        insns++;
    }

    uint32_t bstack = (uint32_t)(max_cf_depth * 2u);
    if (bstack > 64u) bstack = 64u;

    out_meta->code_bytes  = out_bytes->len;
    out_meta->instr_units = (uint32_t)(target / IR3_ALIGN);
    out_meta->full_regs   = full_regs;
    out_meta->const_vec4s = 4;
    out_meta->branchstack = bstack;
    return true;
}
