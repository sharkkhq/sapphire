#include "asm_core.h"
#include "aarch64.h"
#include "elf64_obj.h"
#include "scoped_ext.h"
#include "x86.h"

#include <stdlib.h>
#include <string.h>

/* ---- Reserved directives ---- */

bool asm_is_directive(const char *s) {
    static const char *const dirs[] = {
        "bits", "org", "byte", "cstr", "word", "dword", "qword", "f32", "f64",
        "fill", "align", "padto", "reserve", "include", "import", "region", "emit",
        "export", "extern",
        "struct", "enum", "assert", "contract", "frame", "shader",
        "if_arch", "elseif_arch", "if_const", "elseif_const",
    };
    for (size_t i = 0; i < sizeof(dirs) / sizeof(dirs[0]); i++) {
        if (ascii_strcasecmp(s, dirs[i]) == 0) return true;
    }
    return false;
}

bool asm_is_reserved_name(Arch arch, const char *s) {
    if (asm_is_directive(s)) return true;
    if (arch == ARCH_X86) return x86_is_reserved_reg(s);
    return a64_is_reserved_reg(s);
}

static bool is_reserved_name(Arch arch, const char *s) {
    return asm_is_reserved_name(arch, s);
}

/* ---- Context lifecycle ---- */

static void free_stmt_array(Arch arch, Stmt *stmts, size_t len) {
    for (size_t i = 0; i < len; i++) {
        Stmt *st = &stmts[i];
        free(st->adv.guard_alias);
        expr_free(st->adv.mechanical_call_target);
        if (st->adv.active_aliases) {
            for (int r = 0; r < 31; r++) free(st->adv.active_aliases[r]);
            free(st->adv.active_aliases);
        }
        if (st->kind == STMT_DATA) {
            for (size_t j = 0; j < st->data_count; j++) {
                expr_free(st->data_items[j].expr);
                free(st->data_items[j].bytes);
            }
            free(st->data_items);
        } else if (st->kind == STMT_INSN && st->insn_data) {
            if (arch == ARCH_X86) {
                x86_insn_free((X86Insn *)st->insn_data);
            } else {
                a64_insn_free((A64Insn *)st->insn_data);
            }
        }
    }
    free(stmts);
}

void asm_init(AsmContext *ctx, Arch arch) {
    memset(ctx, 0, sizeof(*ctx));
    ctx->arch = arch;
    ctx->output_format = FMT_RAW;
    ctx->active_region_idx = -1;
    ctx->emit_region_idx = -1;
    ctx->eval_region_idx = -1;
    diag_init(&ctx->diags);
}

void asm_free(AsmContext *ctx) {
    for (size_t i = 0; i < ctx->mod_len; i++) {
        free(ctx->modules[i].path);
        free(ctx->modules[i].norm_path);
        free(ctx->modules[i].mod_name);
        free(ctx->modules[i].src_buf);
        commentlist_free(&ctx->modules[i].comments);
    }
    free(ctx->modules);

    for (size_t i = 0; i < ctx->sym_len; i++) {
        free(ctx->syms[i].name);
        expr_free(ctx->syms[i].const_expr);
    }
    free(ctx->syms);

    free_stmt_array(ctx->arch, ctx->stmts, ctx->stmt_len);

    for (size_t r = 0; r < ctx->region_len; r++) {
        Region *reg = &ctx->regions[r];
        free(reg->name);
        free_stmt_array(ctx->arch, reg->stmts, reg->stmt_len);
        for (size_t j = 0; j < reg->assert_len; j++) {
            expr_free(reg->asserts[j].lhs);
            expr_free(reg->asserts[j].rhs);
        }
        free(reg->asserts);
        free(reg->match_cases);
        free(reg->match_arms);
        expr_free(reg->address_expr);
        for (size_t j = 0; j < reg->param_len; j++) {
            free(reg->params[j].name);
            expr_free(reg->params[j].default_expr);
            expr_free(reg->params[j].arg_expr);
        }
        free(reg->params);
        bytebuf_free(&reg->data);
        free(reg->relocs);
    }
    free(ctx->regions);
    for (size_t i = 0; i < ctx->shader_len; i++) shader_decl_free(&ctx->shaders[i]);
    free(ctx->shaders);
    for (size_t i = 0; i < ctx->export_len; i++) free(ctx->exports[i].name);
    free(ctx->exports);

    for (size_t i = 0; i < ctx->inc_dir_len; i++) free(ctx->inc_dirs[i]);
    free(ctx->inc_dirs);
    for (size_t i = 0; i < ctx->cli_def_len; i++) free(ctx->cli_defs[i].name);
    free(ctx->cli_defs);
    for (size_t i = 0; i < ctx->assert_len; i++) {
        expr_free(ctx->asserts[i].lhs);
        expr_free(ctx->asserts[i].rhs);
    }
    free(ctx->asserts);
    for (size_t i = 0; i < ctx->contract_len; i++) {
        free(ctx->contracts[i].sym_name);
    }
    free(ctx->contracts);
    for (size_t i = 0; i < ctx->frame_const_len; i++) {
        free(ctx->frame_consts[i].name);
    }
    free(ctx->frame_consts);
    free(ctx->match_cases);
    free(ctx->match_arms);
    diag_free(&ctx->diags);
}

void asm_add_include_dir(AsmContext *ctx, const char *dir) {
    if (ctx->inc_dir_len == ctx->inc_dir_cap) {
        ctx->inc_dir_cap = ctx->inc_dir_cap ? ctx->inc_dir_cap * 2 : 8;
        ctx->inc_dirs = xrealloc(ctx->inc_dirs, ctx->inc_dir_cap * sizeof(char *));
    }
    ctx->inc_dirs[ctx->inc_dir_len++] = xstrdup(dir);
}

bool asm_add_define(AsmContext *ctx, const char *name, I128 val) {
    if (!is_valid_ident(name) || is_reserved_name(ctx->arch, name)) return false;
    for (size_t i = 0; i < ctx->cli_def_len; i++) {
        if (strcmp(ctx->cli_defs[i].name, name) == 0) {
            ctx->cli_defs[i].val = val;
            return true;
        }
    }
    if (ctx->cli_def_len == ctx->cli_def_cap) {
        ctx->cli_def_cap = ctx->cli_def_cap ? ctx->cli_def_cap * 2 : 8;
        ctx->cli_defs = xrealloc(ctx->cli_defs, ctx->cli_def_cap * sizeof(CliDefine));
    }
    ctx->cli_defs[ctx->cli_def_len++] = (CliDefine){ .name = xstrdup(name), .val = val };
    return true;
}

static bool find_cli_define(const AsmContext *ctx, const char *name, I128 *out) {
    for (size_t i = 0; i < ctx->cli_def_len; i++) {
        if (strcmp(ctx->cli_defs[i].name, name) == 0) {
            *out = ctx->cli_defs[i].val;
            return true;
        }
    }
    return false;
}

int asm_next_match_id(AsmContext *ctx) {
    return ++ctx->next_match_id;
}

void asm_record_match_case(AsmContext *ctx, MatchCaseCheck mc) {
    if (ctx->active_region_idx >= 0) {
        Region *r = &ctx->regions[ctx->active_region_idx];
        if (r->match_case_len == r->match_case_cap) {
            r->match_case_cap = r->match_case_cap ? r->match_case_cap * 2 : 16;
            r->match_cases = xrealloc(r->match_cases, r->match_case_cap * sizeof(MatchCaseCheck));
        }
        r->match_cases[r->match_case_len++] = mc;
        return;
    }
    if (ctx->match_case_len == ctx->match_case_cap) {
        ctx->match_case_cap = ctx->match_case_cap ? ctx->match_case_cap * 2 : 16;
        ctx->match_cases = xrealloc(ctx->match_cases, ctx->match_case_cap * sizeof(MatchCaseCheck));
    }
    ctx->match_cases[ctx->match_case_len++] = mc;
}

void asm_record_match_arm(AsmContext *ctx, MatchWhenArmMeta ma) {
    if (ctx->active_region_idx >= 0) {
        Region *r = &ctx->regions[ctx->active_region_idx];
        if (r->match_arm_len == r->match_arm_cap) {
            r->match_arm_cap = r->match_arm_cap ? r->match_arm_cap * 2 : 16;
            r->match_arms = xrealloc(r->match_arms, r->match_arm_cap * sizeof(MatchWhenArmMeta));
        }
        r->match_arms[r->match_arm_len++] = ma;
        return;
    }
    if (ctx->match_arm_len == ctx->match_arm_cap) {
        ctx->match_arm_cap = ctx->match_arm_cap ? ctx->match_arm_cap * 2 : 16;
        ctx->match_arms = xrealloc(ctx->match_arms, ctx->match_arm_cap * sizeof(MatchWhenArmMeta));
    }
    ctx->match_arms[ctx->match_arm_len++] = ma;
}

static void add_assert_check(AsmContext *ctx, AssertCheck ac) {
    if (ctx->active_region_idx >= 0) {
        Region *r = &ctx->regions[ctx->active_region_idx];
        if (r->assert_len == r->assert_cap) {
            r->assert_cap = r->assert_cap ? r->assert_cap * 2 : 16;
            r->asserts = xrealloc(r->asserts, r->assert_cap * sizeof(AssertCheck));
        }
        r->asserts[r->assert_len++] = ac;
        return;
    }
    if (ctx->assert_len == ctx->assert_cap) {
        ctx->assert_cap = ctx->assert_cap ? ctx->assert_cap * 2 : 16;
        ctx->asserts = xrealloc(ctx->asserts, ctx->assert_cap * sizeof(AssertCheck));
    }
    ctx->asserts[ctx->assert_len++] = ac;
}

static int find_region(const AsmContext *ctx, int mod_idx, const char *name) {
    for (size_t i = 0; i < ctx->region_len; i++) {
        if (ctx->regions[i].module_idx == mod_idx && strcmp(ctx->regions[i].name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static int find_or_create_region(AsmContext *ctx, int mod_idx, const char *name, SrcLoc loc) {
    int rid = find_region(ctx, mod_idx, name);
    if (rid >= 0) return rid;
    if (ctx->region_len == ctx->region_cap) {
        ctx->region_cap = ctx->region_cap ? ctx->region_cap * 2 : 8;
        ctx->regions = xrealloc(ctx->regions, ctx->region_cap * sizeof(Region));
    }
    rid = (int)ctx->region_len++;
    memset(&ctx->regions[rid], 0, sizeof(Region));
    ctx->regions[rid].module_idx = mod_idx;
    ctx->regions[rid].name = xstrdup(name);
    ctx->regions[rid].align = 1;
    ctx->regions[rid].first_loc = loc;
    bytebuf_init(&ctx->regions[rid].data);
    return rid;
}

void asm_emit_obj_reloc(AsmContext *ctx, uint64_t offset, uint32_t r_type,
                        int sym_idx, int64_t addend) {
    if (ctx->output_format != FMT_ELF64_OBJ || ctx->emit_region_idx < 0) return;
    Region *r = &ctx->regions[ctx->emit_region_idx];
    if (r->reloc_len == r->reloc_cap) {
        r->reloc_cap = r->reloc_cap ? r->reloc_cap * 2 : 16;
        r->relocs = xrealloc(r->relocs, r->reloc_cap * sizeof(ObjReloc));
    }
    r->relocs[r->reloc_len++] = (ObjReloc){
        .offset = offset,
        .r_type = r_type,
        .sym_idx = sym_idx,
        .addend = addend,
    };
}

bool asm_symbol_needs_reloc(const AsmContext *ctx, int cur_region_idx,
                            int sym_idx, bool is_pc_rel) {
    if (ctx->output_format != FMT_ELF64_OBJ) return false;
    if (sym_idx < 0 || (size_t)sym_idx >= ctx->sym_len) return false;
    const Symbol *s = &ctx->syms[sym_idx];
    if (s->kind == SYM_EXTERN) return true;
    if (!is_pc_rel) return true;
    if (s->region_idx != cur_region_idx) return true;
    if (s->exported && s->vis != SYM_VIS_HIDDEN) return true;
    return false;
}

Stmt *asm_stmt_at(AsmContext *ctx, size_t idx) {
    if (ctx->active_region_idx >= 0) {
        return &ctx->regions[ctx->active_region_idx].stmts[idx];
    }
    return &ctx->stmts[idx];
}

size_t asm_stmt_count(const AsmContext *ctx) {
    if (ctx->active_region_idx >= 0) {
        return ctx->regions[ctx->active_region_idx].stmt_len;
    }
    return ctx->stmt_len;
}

static int add_module(AsmContext *ctx, const char *path, const char *norm_path,
                      const char *mod_name, char *src_buf) {
    if (ctx->mod_len == ctx->mod_cap) {
        ctx->mod_cap = ctx->mod_cap ? ctx->mod_cap * 2 : 8;
        ctx->modules = xrealloc(ctx->modules, ctx->mod_cap * sizeof(Module));
    }
    int idx = (int)ctx->mod_len++;
    ctx->modules[idx] = (Module){
        .path = xstrdup(path),
        .norm_path = xstrdup(norm_path),
        .mod_name = xstrdup(mod_name),
        .src_buf = src_buf,
        .in_stack = true,
    };
    return idx;
}

static int add_symbol(AsmContext *ctx, Symbol sym) {
    if (ctx->sym_len == ctx->sym_cap) {
        ctx->sym_cap = ctx->sym_cap ? ctx->sym_cap * 2 : 32;
        ctx->syms = xrealloc(ctx->syms, ctx->sym_cap * sizeof(Symbol));
    }
    sym.region_idx = ctx->active_region_idx;
    int idx = (int)ctx->sym_len++;
    ctx->syms[idx] = sym;
    return idx;
}

static int add_stmt(AsmContext *ctx, Stmt st) {
    st.source_region_idx = ctx->active_region_idx;
    if (st.frame_id == 0) st.frame_id = ctx->active_frame_id;
    if (ctx->active_region_idx >= 0) {
        Region *r = &ctx->regions[ctx->active_region_idx];
        if (r->stmt_len == r->stmt_cap) {
            r->stmt_cap = r->stmt_cap ? r->stmt_cap * 2 : 64;
            r->stmts = xrealloc(r->stmts, r->stmt_cap * sizeof(Stmt));
        }
        int idx = (int)r->stmt_len++;
        r->stmts[idx] = st;
        return idx;
    }
    if (ctx->stmt_len == ctx->stmt_cap) {
        ctx->stmt_cap = ctx->stmt_cap ? ctx->stmt_cap * 2 : 64;
        ctx->stmts = xrealloc(ctx->stmts, ctx->stmt_cap * sizeof(Stmt));
    }
    int idx = (int)ctx->stmt_len++;
    ctx->stmts[idx] = st;
    return idx;
}

static int find_module_by_name(const AsmContext *ctx, const char *name) {
    for (size_t i = 0; i < ctx->mod_len; i++) {
        if (strcmp(ctx->modules[i].mod_name, name) == 0) return (int)i;
    }
    return -1;
}

static int find_ordinary_sym(const AsmContext *ctx, int mod_idx, const char *name) {
    for (size_t i = 0; i < ctx->sym_len; i++) {
        const Symbol *s = &ctx->syms[i];
        if (s->module_idx == mod_idx &&
            (s->kind == SYM_LABEL || s->kind == SYM_CONST || s->kind == SYM_EXTERN) &&
            strcmp(s->name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static int find_local_sym(const AsmContext *ctx, int parent_sym_idx, const char *name) {
    for (size_t i = 0; i < ctx->sym_len; i++) {
        const Symbol *s = &ctx->syms[i];
        if (s->kind == SYM_LOCAL_LABEL && s->parent_sym_idx == parent_sym_idx &&
            strcmp(s->name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

bool asm_lookup_symbol(const AsmContext *ctx, const char *mod_name, const char *sym_name,
                       uint64_t *out_addr) {
    int mid = mod_name ? find_module_by_name(ctx, mod_name) : 0;
    if (mid < 0) return false;
    int sid = find_ordinary_sym(ctx, mid, sym_name);
    if (sid < 0) return false;
    const Symbol *s = &ctx->syms[sid];
    if (s->kind == SYM_LABEL) {
        *out_addr = s->addr;
        return true;
    }
    if (s->kind == SYM_CONST && s->eval_state == 2) {
        *out_addr = i128_to_u64(s->cached_val.val);
        return true;
    }
    return false;
}

/* ---- Expression resolution ---- */

typedef struct {
    AsmContext *ctx;
    int module_idx;
    int scope_label_idx;
    int region_idx;     /* parameterized source region active for this expression, or -1 */
    bool layout_only;   /* true during parse-time evaluation of org/bits/fill/align/padto */
    int max_parse_order;
} ResolveEnv;

static bool resolve_symbol_cb(void *vctx, const Expr *ref, EvalResult *out,
                              bool allow_unresolved, bool *was_unresolved) {
    ResolveEnv *env = (ResolveEnv *)vctx;
    AsmContext *ctx = env->ctx;

    if (ref->kind == EXPR_SYM && env->region_idx >= 0 &&
        (size_t)env->region_idx < ctx->region_len) {
        Region *reg = &ctx->regions[env->region_idx];
        for (size_t pi = 0; pi < reg->param_len; pi++) {
            RegionParam *p = &reg->params[pi];
            if (strcmp(p->name, ref->sym_name) != 0) continue;
            const Expr *bound = p->arg_expr ? p->arg_expr : p->default_expr;
            if (!bound) {
                diag_error(&ctx->diags, ref->loc,
                           "missing region parameter '%s' for '%s'", p->name, reg->name);
                return false;
            }
            ResolveEnv sub = *env;
            if (p->arg_expr) {
                sub.module_idx = p->arg_module_idx;
                sub.scope_label_idx = p->arg_scope_idx;
                sub.region_idx = p->arg_region_idx;
            } else {
                sub.module_idx = reg->module_idx;
                sub.scope_label_idx = -1;
                sub.region_idx = env->region_idx;
            }
            if (p->evaluating) {
                diag_error(&ctx->diags, ref->loc,
                           "cyclic region parameter '%s' in '%s'", p->name, reg->name);
                return false;
            }
            p->evaluating = true;
            bool unres = false;
            bool ok = expr_eval(bound, 0, true, resolve_symbol_cb, &sub,
                                allow_unresolved, &unres, out, &ctx->diags);
            p->evaluating = false;
            if (was_unresolved && unres) *was_unresolved = true;
            return ok;
        }
    }

    int sid = -1;

    if (ref->kind == EXPR_PRIV_SYM) {
        sid = ref->priv_sym_idx;
    } else if (ref->kind == EXPR_LOCAL) {
        if (env->scope_label_idx < 0) {
            diag_error(&ctx->diags, ref->loc,
                       "local label '%s' referenced before any ordinary label", ref->sym_name);
            return false;
        }
        sid = find_local_sym(ctx, env->scope_label_idx, ref->sym_name);
    } else if (ref->kind == EXPR_SYM) {
        sid = find_ordinary_sym(ctx, env->module_idx, ref->sym_name);
        if (sid < 0) {
            I128 dv;
            if (find_cli_define(ctx, ref->sym_name, &dv)) {
                out->val = dv;
                out->kind = VAL_INT;
                out->label_dep = false;
                return true;
            }
        }
    } else if (ref->kind == EXPR_QUAL) {
        if (ref->mod_name && strcmp(ref->mod_name, "frame") == 0) {
            int fid = ctx->eval_frame_id > 0 ? ctx->eval_frame_id : ctx->active_frame_id;
            if (fid > 0) {
                for (size_t i = 0; i < ctx->frame_const_len; i++) {
                    if (ctx->frame_consts[i].frame_id == fid &&
                        strcmp(ctx->frame_consts[i].name, ref->sym_name) == 0) {
                        out->val = i128_from_u64(ctx->frame_consts[i].val);
                        out->kind = VAL_INT;
                        out->label_dep = false;
                        return true;
                    }
                }
                diag_error(&ctx->diags, ref->loc, "unknown frame member 'frame.%s'", ref->sym_name);
                return false;
            }
        }
        int mid = find_module_by_name(ctx, ref->mod_name);
        if (mid >= 0) {
            sid = find_ordinary_sym(ctx, mid, ref->sym_name);
        } else if (strchr(ref->sym_name, '.') == NULL) {
            /* Local struct/enum member in current module: Name.field */
            size_t la = strlen(ref->mod_name), lb = strlen(ref->sym_name);
            char *comb = xmalloc(la + 1 + lb + 1);
            memcpy(comb, ref->mod_name, la);
            comb[la] = '.';
            memcpy(comb + la + 1, ref->sym_name, lb + 1);
            sid = find_ordinary_sym(ctx, env->module_idx, comb);
            free(comb);
            if (sid < 0) {
                diag_error(&ctx->diags, ref->loc, "unknown module or type '%s' (or unresolved '%s.%s')",
                           ref->mod_name, ref->mod_name, ref->sym_name);
                return false;
            }
        } else {
            diag_error(&ctx->diags, ref->loc, "unknown module '%s'", ref->mod_name);
            return false;
        }
    }

    if (sid < 0) {
        if (env->layout_only) {
            if (ref->kind == EXPR_QUAL) {
                diag_error(&ctx->diags, ref->loc,
                           "layout expression requires an earlier numeric constant, '%s.%s' is not defined",
                           ref->mod_name, ref->sym_name);
            } else {
                diag_error(&ctx->diags, ref->loc,
                           "layout expression requires an earlier numeric constant, '%s' is not defined",
                           ref->sym_name);
            }
            return false;
        }
        if (ref->kind == EXPR_QUAL) {
            diag_error(&ctx->diags, ref->loc, "unresolved name '%s.%s'", ref->mod_name, ref->sym_name);
        } else {
            diag_error(&ctx->diags, ref->loc, "unresolved name '%s'", ref->sym_name);
        }
        return false;
    }

    Symbol *sym = &ctx->syms[sid];
    if (env->layout_only) {
        if (sym->kind != SYM_CONST) {
            diag_error(&ctx->diags, ref->loc,
                       "layout expression cannot depend on label '%s'", sym->name);
            return false;
        }
        if (sym->parse_order >= env->max_parse_order) {
            diag_error(&ctx->diags, ref->loc,
                       "layout expression must use earlier constants ('%s' is not earlier)", sym->name);
            return false;
        }
    }

    if (sym->kind == SYM_EXTERN) {
        if (ctx->output_format != FMT_ELF64_OBJ) {
            diag_error(&ctx->diags, ref->loc,
                       "'extern' symbol '%s' cannot be resolved in flat-binary ('raw') output (use '--format elf64-obj')",
                       sym->name);
            return false;
        }
        out->val = i128_from_u64(0);
        out->kind = VAL_ADDR;
        out->label_dep = true;
        out->reloc_sym_idx = sid;
        out->reloc_region_idx = -1;
        out->reloc_addend = i128_from_u64(0);
        out->reloc_op = RELOC_OP_NONE;
        return true;
    }

    if (sym->kind == SYM_LABEL || sym->kind == SYM_LOCAL_LABEL || sym->kind == SYM_PRIVATE_LABEL) {
        if (!sym->addr_defined) {
            if (allow_unresolved) {
                if (was_unresolved) *was_unresolved = true;
                out->val = i128_from_u64(0);
                out->kind = VAL_ADDR;
                out->label_dep = true;
                if (ctx->output_format == FMT_ELF64_OBJ) {
                    out->reloc_sym_idx = sid;
                    out->reloc_region_idx = sym->region_idx;
                    out->reloc_addend = i128_from_u64(0);
                }
                return true;
            }
            if (sym->region_idx >= 0 && !ctx->regions[sym->region_idx].emitted) {
                const Region *r = &ctx->regions[sym->region_idx];
                if (r->module_idx > 0) {
                    diag_error(&ctx->diags, ref->loc,
                               "symbol '%s' belongs to unemitted region '%s.%s'",
                               sym->name, ctx->modules[r->module_idx].mod_name, r->name);
                } else {
                    diag_error(&ctx->diags, ref->loc,
                               "symbol '%s' belongs to unemitted region '%s'",
                               sym->name, r->name);
                }
                return false;
            }
            diag_error(&ctx->diags, ref->loc, "label '%s' has no resolved address", sym->name);
            return false;
        }
        out->val = i128_from_u64(sym->addr);
        out->kind = VAL_ADDR;
        out->label_dep = true;
        if (ctx->output_format == FMT_ELF64_OBJ) {
            out->reloc_sym_idx = sid;
            out->reloc_region_idx = sym->region_idx;
            out->reloc_addend = i128_from_u64(0);
        }
        return true;
    }

    /* SYM_CONST */
    if (sym->eval_state == 2) {
        *out = sym->cached_val;
        if (env->layout_only && (out->label_dep || out->kind != VAL_INT)) {
            diag_error(&ctx->diags, ref->loc,
                       "layout expression requires an integer constant independent of label placement");
            return false;
        }
        return true;
    }
    if (sym->eval_state == 1) {
        diag_error(&ctx->diags, ref->loc, "cyclic constant definition involving '%s'", sym->name);
        return false;
    }

    sym->eval_state = 1;
    ResolveEnv sub_env = {
        .ctx = ctx,
        .module_idx = sym->module_idx,
        .scope_label_idx = sym->parent_sym_idx,
        .region_idx = env->region_idx,
        .layout_only = env->layout_only,
        .max_parse_order = env->layout_only ? sym->parse_order : env->max_parse_order,
    };
    uint64_t dollar = 0;
    bool dollar_valid = !env->layout_only && (sym->const_stmt_idx >= 0);
    if (dollar_valid) {
        if (ctx->output_format == FMT_ELF64_OBJ && sym->region_idx >= 0 &&
            (size_t)sym->const_stmt_idx < ctx->regions[sym->region_idx].stmt_len) {
            dollar = ctx->regions[sym->region_idx].stmts[sym->const_stmt_idx].offset;
        } else if ((size_t)sym->const_stmt_idx < ctx->stmt_len) {
            dollar = ctx->org + ctx->stmts[sym->const_stmt_idx].offset;
        } else {
            dollar_valid = false;
        }
    }
    bool sub_unres = false;
    EvalResult res;
    bool ok = expr_eval(sym->const_expr, dollar, dollar_valid,
                        resolve_symbol_cb, &sub_env,
                        allow_unresolved, &sub_unres, &res, &ctx->diags);
    if (!ok) {
        sym->eval_state = 0;
        return false;
    }
    if (sub_unres) {
        sym->eval_state = 0;
        if (was_unresolved) *was_unresolved = true;
    } else {
        sym->cached_val = res;
        sym->eval_state = 2;
    }
    if (env->layout_only && (res.label_dep || res.kind != VAL_INT)) {
        diag_error(&ctx->diags, ref->loc,
                   "layout expression requires an integer constant independent of label placement");
        return false;
    }
    *out = res;
    return true;
}

bool asm_eval_expr(AsmContext *ctx, const Expr *e,
                   int module_idx, int scope_label_idx, uint64_t dollar_addr,
                   bool allow_unresolved, bool *had_unresolved,
                   EvalResult *out) {
    ResolveEnv env = {
        .ctx = ctx,
        .module_idx = module_idx,
        .scope_label_idx = scope_label_idx,
        .region_idx = ctx->eval_region_idx,
        .layout_only = false,
        .max_parse_order = INT32_MAX,
    };
    return expr_eval(e, dollar_addr, true, resolve_symbol_cb, &env,
                     allow_unresolved, had_unresolved, out, &ctx->diags);
}

static bool eval_layout_int(AsmContext *ctx, const Expr *e, int module_idx, int scope_label_idx,
                            I128 *out_val) {
    /* Reset constant cache before layout-time check */
    for (size_t i = 0; i < ctx->sym_len; i++) {
        if (ctx->syms[i].kind == SYM_CONST) ctx->syms[i].eval_state = 0;
    }
    ResolveEnv env = {
        .ctx = ctx,
        .module_idx = module_idx,
        .scope_label_idx = scope_label_idx,
        .region_idx = ctx->eval_region_idx,
        .layout_only = true,
        .max_parse_order = ctx->next_parse_order,
    };
    EvalResult res;
    if (!expr_eval(e, 0, false, resolve_symbol_cb, &env, false, NULL, &res, &ctx->diags)) {
        return false;
    }
    if (res.kind != VAL_INT || res.label_dep) {
        diag_error(&ctx->diags, e->loc,
                   "layout directive requires an integer computable independently of label placement");
        return false;
    }
    *out_val = res.val;
    return true;
}

static bool eval_type_size(AsmContext *ctx, int mod_idx,
                           const Token *toks, size_t ntoks, size_t *pos,
                           uint64_t *out_size, uint64_t *out_align) {
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&ctx->diags, *pos < ntoks ? toks[*pos].loc : (SrcLoc){ NULL, 0, 0 },
                   "expected type name in 'reserve'");
        return false;
    }
    const char *tn = toks[*pos].text;
    SrcLoc loc = toks[*pos].loc;
    (*pos)++;
    uint64_t elem = 0;
    if (strcmp(tn, "u8") == 0 || strcmp(tn, "i8") == 0) elem = *out_align = 1;
    else if (strcmp(tn, "u16") == 0 || strcmp(tn, "i16") == 0) elem = *out_align = 2;
    else if (strcmp(tn, "u32") == 0 || strcmp(tn, "i32") == 0 || strcmp(tn, "f32") == 0) elem = *out_align = 4;
    else if (strcmp(tn, "u64") == 0 || strcmp(tn, "i64") == 0 || strcmp(tn, "f64") == 0) elem = *out_align = 8;
    else {
        int target_mod = mod_idx;
        const char *type_name = tn;
        if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_IDENT) {
            target_mod = find_module_by_name(ctx, tn);
            type_name = toks[*pos + 1].text;
            *pos += 2;
        }
        char sz_name[256];
        snprintf(sz_name, sizeof(sz_name), "%s.SIZE", type_name);
        int sid = target_mod >= 0 ? find_ordinary_sym(ctx, target_mod, sz_name) : -1;
        if (sid < 0 || ctx->syms[sid].kind != SYM_CONST) {
            diag_error(&ctx->diags, loc, "unknown reservation type '%s'", tn);
            return false;
        }
        I128 sv;
        if (!eval_layout_int(ctx, ctx->syms[sid].const_expr, target_mod, -1, &sv) ||
            i128_is_neg(sv) || !i128_fits_u64(sv)) return false;
        elem = i128_to_u64(sv);
        *out_align = 8; /* portable scalar default; callers can state a larger or different struct alignment */
    }

    uint64_t count = 1;
    if (*pos < ntoks && toks[*pos].kind == TOK_LBRACKET) {
        (*pos)++;
        Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
        if (!e || *pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
            expr_free(e);
            diag_error(&ctx->diags, loc, "expected closing ']' in reservation array");
            return false;
        }
        (*pos)++;
        I128 cv;
        bool ok = eval_layout_int(ctx, e, mod_idx, -1, &cv);
        expr_free(e);
        if (!ok || i128_is_neg(cv) || !i128_fits_u64(cv) || i128_is_zero(cv)) {
            diag_error(&ctx->diags, loc, "reservation array count must be a positive 64-bit integer");
            return false;
        }
        count = i128_to_u64(cv);
    }
    if (elem != 0 && count > UINT64_MAX / elem) {
        diag_error(&ctx->diags, loc, "reservation size overflows 64-bit address space");
        return false;
    }
    *out_size = elem * count;
    return true;
}

/* ---- Extension backend primitives ---- */

int asm_create_private_label(AsmContext *ctx, int module_idx, SrcLoc loc) {
    int id = ctx->next_priv_id++;
    char buf[32];
    snprintf(buf, sizeof(buf), "<priv.%d>", id);
    return add_symbol(ctx, (Symbol){
        .kind = SYM_PRIVATE_LABEL,
        .name = xstrdup(buf),
        .module_idx = module_idx,
        .parent_sym_idx = -1,
        .loc = loc,
        .parse_order = ctx->next_parse_order++,
    });
}

void asm_place_private_label(AsmContext *ctx, int sym_idx, int module_idx,
                             int scope_label_idx, int bits, SrcLoc loc) {
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;
    if (ctx->expand_out) {
        fprintf(ctx->expand_out, ".L%d:\n", sym_idx);
    }
    add_stmt(ctx, (Stmt){
        .kind = STMT_LABEL,
        .loc = loc,
        .module_idx = module_idx,
        .source_region_idx = -1,
        .scope_label_idx = scope_label_idx, /* does NOT alter user cur_scope */
        .bits = bits,
        .from_sugar = true,
        .sym_idx = sym_idx,
    });
}

int asm_emit_insn_stmt(AsmContext *ctx, int module_idx, int scope_label_idx,
                       int bits, SrcLoc loc, void *insn_data, const char *expand_note) {
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;
    if (ctx->expand_out && expand_note) {
        fprintf(ctx->expand_out, "\t%-28s // %s:%d\n",
                expand_note, loc.file ? loc.file : "<mem>", loc.line);
    }
    return add_stmt(ctx, (Stmt){
        .kind = STMT_INSN,
        .loc = loc,
        .module_idx = module_idx,
        .source_region_idx = -1,
        .scope_label_idx = scope_label_idx,
        .bits = bits,
        .insn_data = insn_data,
        .adv = {
            .origin = EXT_ORIG_RAW,
            .guard_reg = -1,
            .repeat_head_sym = -1,
            .repeat_test_sym = -1,
            .repeat_exit_sym = -1,
        },
    });
}

bool asm_define_user_label(AsmContext *ctx, int mod_idx, int *cur_scope, int cur_bits,
                           const Token *lt) {
    if (lt->kind == TOK_IDENT) {
        if (is_reserved_name(ctx->arch, lt->text)) {
            diag_error(&ctx->diags, lt->loc,
                       "'%s' is a reserved register or directive name and cannot be used as a label",
                       lt->text);
            return false;
        }
        if (find_ordinary_sym(ctx, mod_idx, lt->text) >= 0) {
            diag_error(&ctx->diags, lt->loc,
                       "duplicate definition of '%s' in module '%s'",
                       lt->text, ctx->modules[mod_idx].mod_name);
            return false;
        }
        int sid = add_symbol(ctx, (Symbol){
            .kind = SYM_LABEL,
            .name = xstrdup(lt->text),
            .module_idx = mod_idx,
            .parent_sym_idx = -1,
            .loc = lt->loc,
            .parse_order = ctx->next_parse_order++,
        });
        *cur_scope = sid;
        if (ctx->active_region_idx < 0) ctx->org_blocked = true;
        add_stmt(ctx, (Stmt){
            .kind = STMT_LABEL,
            .loc = lt->loc,
            .module_idx = mod_idx,
            .scope_label_idx = *cur_scope,
            .bits = cur_bits,
            .sym_idx = sid,
        });
        return true;
    }
    /* TOK_DOT_IDENT */
    if (*cur_scope < 0) {
        diag_error(&ctx->diags, lt->loc,
                   "local label '%s' before first ordinary label", lt->text);
        return false;
    }
    if (find_local_sym(ctx, *cur_scope, lt->text) >= 0) {
        diag_error(&ctx->diags, lt->loc,
                   "duplicate local label '%s' in scope of '%s'",
                   lt->text, ctx->syms[*cur_scope].name);
        return false;
    }
    int sid = add_symbol(ctx, (Symbol){
        .kind = SYM_LOCAL_LABEL,
        .name = xstrdup(lt->text),
        .module_idx = mod_idx,
        .parent_sym_idx = *cur_scope,
        .loc = lt->loc,
        .parse_order = ctx->next_parse_order++,
    });
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;
    add_stmt(ctx, (Stmt){
        .kind = STMT_LABEL,
        .loc = lt->loc,
        .module_idx = mod_idx,
        .scope_label_idx = *cur_scope,
        .bits = cur_bits,
        .sym_idx = sid,
    });
    return true;
}

/* ---- Parsing ---- */

static void skip_to_eol(const Token *toks, size_t ntoks, size_t *pos) {
    while (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        (*pos)++;
    }
}

static bool expect_eol(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags) {
    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    diag_error(diags, toks[*pos].loc, "unexpected %s at end of statement",
               token_kind_name(toks[*pos].kind));
    skip_to_eol(toks, ntoks, pos);
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
    return false;
}

static bool parse_file_tokens(AsmContext *ctx, int mod_idx, int inherited_bits,
                              bool is_root, bool is_import, const TokenList *tl);

static char *resolve_include_path(const AsmContext *ctx, const char *cur_file, const char *rel) {
    if (rel[0] == '/') return xstrdup(rel);
    char *dir = path_dirname(cur_file);
    char *cand = path_join(dir, rel);
    free(dir);
    size_t dummy_len = 0;
    char *probe = read_entire_file(cand, &dummy_len);
    if (probe) {
        free(probe);
        return cand;
    }
    for (size_t i = 0; i < ctx->inc_dir_len; i++) {
        char *ic = path_join(ctx->inc_dirs[i], rel);
        probe = read_entire_file(ic, &dummy_len);
        if (probe) {
            free(probe);
            free(cand);
            return ic;
        }
        free(ic);
    }
    return cand; /* fallback so error reports the primary path */
}

static bool parse_include_file_ex(AsmContext *ctx, const char *path, const char *alias_name,
                                  bool is_once, bool is_import, SrcLoc inc_loc,
                                  int inherited_bits, bool is_root) {
    char *norm = path_normalize(path);
    char *mod_name = alias_name ? xstrdup(alias_name) : path_module_name(path);

    if (!is_valid_ident(mod_name) || is_reserved_name(ctx->arch, mod_name)) {
        diag_error(&ctx->diags, inc_loc, "invalid module name '%s' derived from '%s'", mod_name, path);
        free(norm);
        free(mod_name);
        return false;
    }

    /* Check duplicate placement, cycles, and module name collisions */
    for (size_t i = 0; i < ctx->mod_len; i++) {
        if (strcmp(ctx->modules[i].norm_path, norm) == 0) {
            if (ctx->modules[i].in_stack) {
                diag_error(&ctx->diags, inc_loc, "include/import cycle involving '%s'", path);
                free(norm);
                free(mod_name);
                return false;
            }
            if (is_once || is_import) {
                if (alias_name && strcmp(ctx->modules[i].mod_name, alias_name) != 0) {
                    diag_error(&ctx->diags, inc_loc,
                               "module '%s' already loaded as '%s', cannot re-alias as '%s'",
                               path, ctx->modules[i].mod_name, alias_name);
                    free(norm);
                    free(mod_name);
                    return false;
                }
                free(norm);
                free(mod_name);
                return true;
            }
            diag_error(&ctx->diags, inc_loc, "duplicate placement of '%s'", path);
            free(norm);
            free(mod_name);
            return false;
        }
        if (strcmp(ctx->modules[i].mod_name, mod_name) == 0) {
            diag_error(&ctx->diags, inc_loc,
                       "duplicate module name '%s' (conflicts with '%s')",
                       mod_name, ctx->modules[i].path);
            free(norm);
            free(mod_name);
            return false;
        }
    }

    size_t src_len = 0;
    char *src = read_entire_file(path, &src_len);
    if (!src) {
        diag_error(&ctx->diags, inc_loc, "cannot read source file '%s'", path);
        free(norm);
        free(mod_name);
        return false;
    }

    int mid = add_module(ctx, path, norm, mod_name, src);
    free(norm);
    free(mod_name);

    TokenList tl;
    CommentList *cl = ctx->collect_advise ? &ctx->modules[mid].comments : NULL;
    bool lex_ok = lex_source_ex(ctx->modules[mid].path, src, src_len, &tl, cl, &ctx->diags);
    bool parse_ok = false;
    if (lex_ok) {
        int saved_region = ctx->active_region_idx;
        if (is_import) ctx->active_region_idx = -1;
        parse_ok = parse_file_tokens(ctx, mid, inherited_bits, is_root, is_import, &tl);
        ctx->active_region_idx = saved_region;
    }
    tokenlist_free(&tl);
    ctx->modules[mid].in_stack = false;
    return lex_ok && parse_ok;
}

static bool parse_include_file(AsmContext *ctx, const char *path, SrcLoc inc_loc,
                               int inherited_bits, bool is_root) {
    return parse_include_file_ex(ctx, path, NULL, false, false, inc_loc, inherited_bits, is_root);
}

static bool parse_data_directive(AsmContext *ctx, int mod_idx, int scope_label_idx, int bits,
                                 int width_bytes, bool nul_terminate, SrcLoc loc,
                                 const Token *toks, size_t ntoks, size_t *pos) {
    DataItem *items = NULL;
    size_t count = 0, cap = 0;

    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        diag_error(&ctx->diags, loc, "data directive requires at least one value");
        return false;
    }

    for (;;) {
        if (count == cap) {
            cap = cap ? cap * 2 : 8;
            items = xrealloc(items, cap * sizeof(DataItem));
        }
        if (toks[*pos].kind == TOK_STRING) {
            if (width_bytes != 1) {
                diag_error(&ctx->diags, toks[*pos].loc,
                           "string literals are only allowed in 'byte' directives");
                goto fail;
            }
            DataItem di = {
                .kind = DATA_STRING,
                .loc = toks[*pos].loc,
                .len = toks[*pos].text_len,
            };
            if (di.len > 0) {
                di.bytes = xmalloc(di.len);
                memcpy(di.bytes, toks[*pos].text, di.len);
            }
            items[count++] = di;
            (*pos)++;
        } else {
            SrcLoc eloc = toks[*pos].loc;
            Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (!e) goto fail;
            items[count++] = (DataItem){
                .kind = DATA_EXPR,
                .loc = eloc,
                .expr = e,
            };
        }

        if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
            (*pos)++;
            continue;
        }
        break;
    }

    if (nul_terminate) {
        if (count == cap) {
            cap = cap ? cap * 2 : 8;
            items = xrealloc(items, cap * sizeof(DataItem));
        }
        uint8_t *z = xmalloc(1);
        z[0] = 0;
        items[count++] = (DataItem){
            .kind = DATA_STRING,
            .loc = loc,
            .bytes = z,
            .len = 1,
        };
    }

    expect_eol(toks, ntoks, pos, &ctx->diags);
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;
    add_stmt(ctx, (Stmt){
        .kind = STMT_DATA,
        .loc = loc,
        .module_idx = mod_idx,
        .scope_label_idx = scope_label_idx,
        .bits = bits,
        .data_width = width_bytes,
        .data_items = items,
        .data_count = count,
    });
    return true;

fail:
    for (size_t i = 0; i < count; i++) {
        expr_free(items[i].expr);
        free(items[i].bytes);
    }
    free(items);
    skip_to_eol(toks, ntoks, pos);
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
    return false;
}

static bool parse_float_data_directive(AsmContext *ctx, int mod_idx, int scope_label_idx, int bits,
                                       int width_bytes, SrcLoc loc,
                                       const Token *toks, size_t ntoks, size_t *pos) {
    DataItem *items = NULL;
    size_t count = 0, cap = 0;

    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        diag_error(&ctx->diags, loc, "'%s' directive requires at least one value",
                   width_bytes == 4 ? "f32" : "f64");
        return false;
    }

    for (;;) {
        if (count == cap) {
            cap = cap ? cap * 2 : 8;
            items = xrealloc(items, cap * sizeof(DataItem));
        }
        bool neg = false;
        SrcLoc iloc = toks[*pos].loc;
        if (*pos < ntoks && (toks[*pos].kind == TOK_MINUS || toks[*pos].kind == TOK_PLUS)) {
            neg = (toks[*pos].kind == TOK_MINUS);
            (*pos)++;
        }
        if (*pos >= ntoks) {
            diag_error(&ctx->diags, iloc, "expected floating-point literal");
            goto fail;
        }
        uint64_t raw_bits = 0;
        if (toks[*pos].kind == TOK_FLOAT) {
            if (width_bytes == 4) {
                float fv = strtof(toks[*pos].text, NULL);
                uint32_t u32 = 0;
                memcpy(&u32, &fv, sizeof(u32));
                if (neg) u32 ^= 0x80000000u;
                raw_bits = u32;
            } else {
                double dv = strtod(toks[*pos].text, NULL);
                uint64_t u64 = 0;
                memcpy(&u64, &dv, sizeof(u64));
                if (neg) u64 ^= UINT64_C(0x8000000000000000);
                raw_bits = u64;
            }
            (*pos)++;
        } else if (toks[*pos].kind == TOK_INT) {
            I128 iv = toks[*pos].int_val;
            double dv = i128_fits_i64(iv) ? (double)i128_to_i64(iv) : (double)i128_to_u64(iv);
            if (width_bytes == 4) {
                float fv = (float)dv;
                uint32_t u32 = 0;
                memcpy(&u32, &fv, sizeof(u32));
                if (neg) u32 ^= 0x80000000u;
                raw_bits = u32;
            } else {
                uint64_t u64 = 0;
                memcpy(&u64, &dv, sizeof(u64));
                if (neg) u64 ^= UINT64_C(0x8000000000000000);
                raw_bits = u64;
            }
            (*pos)++;
        } else if (toks[*pos].kind == TOK_IDENT &&
                   (ascii_strcasecmp(toks[*pos].text, "inf") == 0 ||
                    ascii_strcasecmp(toks[*pos].text, "nan") == 0)) {
            bool is_inf = (ascii_strcasecmp(toks[*pos].text, "inf") == 0);
            if (width_bytes == 4) {
                uint32_t u32 = is_inf ? 0x7F800000u : 0x7FC00000u;
                if (neg) u32 ^= 0x80000000u;
                raw_bits = u32;
            } else {
                uint64_t u64 = is_inf ? UINT64_C(0x7FF0000000000000) : UINT64_C(0x7FF8000000000000);
                if (neg) u64 ^= UINT64_C(0x8000000000000000);
                raw_bits = u64;
            }
            (*pos)++;
        } else {
            diag_error(&ctx->diags, toks[*pos].loc,
                       "expected floating-point literal, integer, 'inf', or 'nan' in '%s'",
                       width_bytes == 4 ? "f32" : "f64");
            goto fail;
        }

        items[count++] = (DataItem){
            .kind = DATA_EXPR,
            .loc = iloc,
            .expr = expr_make_int(i128_from_u64(raw_bits), iloc),
        };

        if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
            (*pos)++;
            continue;
        }
        break;
    }

    expect_eol(toks, ntoks, pos, &ctx->diags);
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;
    add_stmt(ctx, (Stmt){
        .kind = STMT_DATA,
        .loc = loc,
        .module_idx = mod_idx,
        .scope_label_idx = scope_label_idx,
        .bits = bits,
        .data_width = width_bytes,
        .data_items = items,
        .data_count = count,
    });
    return true;

fail:
    for (size_t i = 0; i < count; i++) {
        expr_free(items[i].expr);
        free(items[i].bytes);
    }
    free(items);
    skip_to_eol(toks, ntoks, pos);
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
    return false;
}

typedef struct {
    bool parent_active;
    bool any_taken;
    bool cur_active;
    bool has_else;
    SrcLoc open_loc;
} CondFrame;

static bool is_cmp_op(TokenKind k) {
    return k == TOK_EQEQ || k == TOK_NEQ || k == TOK_LT || k == TOK_LE || k == TOK_GT || k == TOK_GE;
}

static bool eval_cmp_i128(I128 a, TokenKind op, I128 b) {
    int c = i128_cmp(a, b);
    switch (op) {
    case TOK_EQEQ: return c == 0;
    case TOK_NEQ:  return c != 0;
    case TOK_LT:   return c < 0;
    case TOK_LE:   return c <= 0;
    case TOK_GT:   return c > 0;
    case TOK_GE:   return c >= 0;
    default:       return false;
    }
}

static bool eval_arch_cond(AsmContext *ctx, int cur_bits, const char *target, SrcLoc loc, bool *out_val) {
    if (ascii_strcasecmp(target, "x86") == 0) {
        *out_val = (ctx->arch == ARCH_X86);
        return true;
    }
    if (ascii_strcasecmp(target, "x86_16") == 0) {
        *out_val = (ctx->arch == ARCH_X86 && cur_bits == 16);
        return true;
    }
    if (ascii_strcasecmp(target, "x86_32") == 0) {
        *out_val = (ctx->arch == ARCH_X86 && cur_bits == 32);
        return true;
    }
    if (ascii_strcasecmp(target, "x86_64") == 0 || ascii_strcasecmp(target, "amd64") == 0) {
        *out_val = (ctx->arch == ARCH_X86 && cur_bits == 64);
        return true;
    }
    if (ascii_strcasecmp(target, "aarch64") == 0 || ascii_strcasecmp(target, "arm64") == 0) {
        *out_val = (ctx->arch == ARCH_AARCH64);
        return true;
    }
    diag_error(&ctx->diags, loc, "unknown target '%s' in conditional (expected x86, x86_16, x86_32, x86_64, or aarch64)", target);
    *out_val = false;
    return false;
}

static bool eval_const_cond(AsmContext *ctx, int mod_idx, int cur_scope,
                            const Token *toks, size_t ntoks, size_t *pos, bool *out_val) {
    *out_val = false;
    Expr *lhs = expr_parse(toks, ntoks, pos, &ctx->diags);
    if (!lhs) return false;
    I128 lv;
    if (!eval_layout_int(ctx, lhs, mod_idx, cur_scope, &lv)) {
        expr_free(lhs);
        return false;
    }
    expr_free(lhs);
    if (*pos < ntoks && is_cmp_op(toks[*pos].kind)) {
        TokenKind op = toks[*pos].kind;
        (*pos)++;
        Expr *rhs = expr_parse(toks, ntoks, pos, &ctx->diags);
        if (!rhs) return false;
        I128 rv;
        if (!eval_layout_int(ctx, rhs, mod_idx, cur_scope, &rv)) {
            expr_free(rhs);
            return false;
        }
        expr_free(rhs);
        *out_val = eval_cmp_i128(lv, op, rv);
        return true;
    }
    *out_val = !i128_is_zero(lv);
    return true;
}

static bool add_const_int(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                          const char *full_name, I128 val, SrcLoc loc) {
    if (find_ordinary_sym(ctx, mod_idx, full_name) >= 0) {
        diag_error(&ctx->diags, loc, "duplicate definition of '%s' in module '%s'",
                   full_name, ctx->modules[mod_idx].mod_name);
        return false;
    }
    (void)cur_bits;
    add_symbol(ctx, (Symbol){
        .kind = SYM_CONST,
        .name = xstrdup(full_name),
        .module_idx = mod_idx,
        .parent_sym_idx = cur_scope,
        .loc = loc,
        .parse_order = ctx->next_parse_order++,
        .const_expr = expr_make_int(val, loc),
        .const_stmt_idx = -1,
    });
    return true;
}

static bool is_end_closed_opener(const char *kw, const Token *toks, size_t ntoks, size_t pos) {
    if (pos + 1 < ntoks && (toks[pos + 1].kind == TOK_EQ || toks[pos + 1].kind == TOK_COLON)) {
        return false;
    }
    if (strcmp(kw, "do") == 0) {
        return (pos + 1 >= ntoks || toks[pos + 1].kind == TOK_NEWLINE || toks[pos + 1].kind == TOK_EOF);
    }
    if (ascii_strcasecmp(kw, "struct") == 0 || ascii_strcasecmp(kw, "enum") == 0 ||
        ascii_strcasecmp(kw, "region") == 0 || ascii_strcasecmp(kw, "contract") == 0 ||
        ascii_strcasecmp(kw, "frame") == 0 || ascii_strcasecmp(kw, "shader") == 0) return true;
    if (strcmp(kw, "if") == 0 || strcmp(kw, "while") == 0 || strcmp(kw, "match") == 0) return true;
    return false;
}

typedef struct {
    AsmContext *ctx;
    int mod_idx;
    int cur_scope;
} ShaderEvalUd;

static bool shader_eval_cb(void *ud, const Expr *e, I128 *out) {
    ShaderEvalUd *su = (ShaderEvalUd *)ud;
    return eval_layout_int(su->ctx, e, su->mod_idx, su->cur_scope, out);
}

static int find_shader_decl(const AsmContext *ctx, int mod_idx, const char *name) {
    for (size_t i = 0; i < ctx->shader_len; i++) {
        if (ctx->shaders[i].module_idx == mod_idx && strcmp(ctx->shaders[i].name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static void define_shader_meta_const(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                                     const char *pfx, const char *field, uint64_t val, SrcLoc loc) {
    size_t lp = strlen(pfx), lf = strlen(field);
    char *full = xmalloc(lp + 1 + lf + 1);
    memcpy(full, pfx, lp);
    full[lp] = '.';
    memcpy(full + lp + 1, field, lf + 1);
    add_const_int(ctx, mod_idx, cur_scope, cur_bits, full, i128_from_u64(val), loc);
    free(full);
}

static void emit_region_into_current(AsmContext *ctx, int rid, SrcLoc emit_loc) {
    Region *r = &ctx->regions[rid];
    if (ctx->active_region_idx >= 0 &&
        (ctx->regions[ctx->active_region_idx].attrs & REG_ATTR_NOBITS) != 0) {
        for (size_t i = 0; i < r->stmt_len; i++) {
            const Stmt *st = &r->stmts[i];
            if (st->kind == STMT_DATA || st->kind == STMT_INSN ||
                ((st->kind == STMT_FILL || st->kind == STMT_ALIGN || st->kind == STMT_PADTO) && st->fill_byte != 0)) {
                diag_error(&ctx->diags, emit_loc,
                           "cannot emit region '%s' containing initialized bytes/instructions into a 'nobits' region",
                           r->name);
                return;
            }
        }
    }
    r->emitted = true;
    if (ctx->active_region_idx < 0) ctx->org_blocked = true;

    if (r->align > 1 && r->stmt_len > 0) {
        if (ctx->active_region_idx >= 0 && r->align > ctx->regions[ctx->active_region_idx].align) {
            ctx->regions[ctx->active_region_idx].align = r->align;
        }
        int aidx = add_stmt(ctx, (Stmt){
            .kind = STMT_ALIGN,
            .loc = emit_loc,
            .module_idx = r->stmts[0].module_idx,
            .scope_label_idx = -1,
            .bits = r->stmts[0].bits,
            .layout_arg = r->align,
            .fill_byte = 0,
        });
        if (ctx->active_region_idx < 0) {
            ctx->stmts[aidx].source_region_idx = rid;
        }
    }

    size_t base = asm_stmt_count(ctx);
    for (size_t i = 0; i < r->stmt_len; i++) {
        Stmt st = r->stmts[i];
        int orig_reg = st.source_region_idx;
        int new_idx = add_stmt(ctx, st);
        if (ctx->active_region_idx < 0) {
            ctx->stmts[new_idx].source_region_idx = orig_reg;
        } else {
            ctx->regions[ctx->active_region_idx].stmts[new_idx].source_region_idx = orig_reg;
            if ((st.kind == STMT_LABEL || st.kind == STMT_CONST_ANCHOR) && st.sym_idx >= 0) {
                ctx->syms[st.sym_idx].region_idx = ctx->active_region_idx;
            }
        }
        if (st.kind == STMT_CONST_ANCHOR && st.sym_idx >= 0) {
            ctx->syms[st.sym_idx].const_stmt_idx = new_idx;
        }
    }
    r->stmt_len = 0;

    for (size_t i = 0; i < r->assert_len; i++) {
        AssertCheck ac = r->asserts[i];
        if (ac.stmt_idx != SIZE_MAX) ac.stmt_idx += base;
        add_assert_check(ctx, ac);
    }
    r->assert_len = 0;

    for (size_t i = 0; i < r->match_case_len; i++) {
        MatchCaseCheck mc = r->match_cases[i];
        mc.stmt_idx += base;
        asm_record_match_case(ctx, mc);
    }
    r->match_case_len = 0;

    for (size_t i = 0; i < r->match_arm_len; i++) {
        MatchWhenArmMeta ma = r->match_arms[i];
        ma.cmp_start += base;
        ma.body_start += base;
        ma.body_end += base;
        if (ma.has_exit_jump) ma.exit_jmp_idx += base;
        asm_record_match_arm(ctx, ma);
    }
    r->match_arm_len = 0;
}

static bool parse_struct_decl(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                              SrcLoc kw_loc, const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&ctx->diags, kw_loc, "expected struct name after 'struct'");
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }
    const char *sname = toks[*pos].text;
    SrcLoc sloc = toks[*pos].loc;
    (*pos)++;
    if (is_reserved_name(ctx->arch, sname) || find_module_by_name(ctx, sname) >= 0) {
        diag_error(&ctx->diags, sloc, "invalid struct name '%s' (reserved or conflicts with module name)", sname);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }
    expect_eol(toks, ntoks, pos, &ctx->diags);

    uint64_t off = 0;
    bool closed = false;
    while (*pos < ntoks && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_NEWLINE) { (*pos)++; continue; }
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[*pos].loc, "unexpected %s inside 'struct %s'",
                       token_kind_name(toks[*pos].kind), sname);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }
        const char *fw = toks[*pos].text;
        SrcLoc floc = toks[*pos].loc;
        if (strcmp(fw, "end") == 0 &&
            (*pos + 1 >= ntoks || toks[*pos + 1].kind == TOK_NEWLINE || toks[*pos + 1].kind == TOK_EOF)) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            closed = true;
            break;
        }
        if (ascii_strcasecmp(fw, "pad") == 0 && (*pos + 1 >= ntoks || toks[*pos + 1].kind != TOK_COLON)) {
            (*pos)++;
            Expr *pe = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (pe) {
                I128 pv;
                if (eval_layout_int(ctx, pe, mod_idx, cur_scope, &pv)) {
                    if (i128_is_neg(pv) || !i128_fits_u64(pv)) {
                        diag_error(&ctx->diags, pe->loc, "'pad' count must be a nonnegative 64-bit integer");
                    } else {
                        off += i128_to_u64(pv);
                    }
                }
                expr_free(pe);
            }
            expect_eol(toks, ntoks, pos, &ctx->diags);
            continue;
        }
        if (ascii_strcasecmp(fw, "align") == 0 && (*pos + 1 >= ntoks || toks[*pos + 1].kind != TOK_COLON)) {
            (*pos)++;
            Expr *ae = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (ae) {
                I128 av;
                if (eval_layout_int(ctx, ae, mod_idx, cur_scope, &av)) {
                    uint64_t a = i128_to_u64(av);
                    if (i128_is_neg(av) || !i128_fits_u64(av) || a == 0 || (a & (a - 1)) != 0) {
                        diag_error(&ctx->diags, ae->loc, "'align' inside struct requires a positive power of two");
                    } else {
                        off = (off + a - 1) & ~(a - 1);
                    }
                }
                expr_free(ae);
            }
            expect_eol(toks, ntoks, pos, &ctx->diags);
            continue;
        }

        /* Field: name: type [ '[' count ']' ] */
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_COLON) {
            diag_error(&ctx->diags, floc, "expected ':' after field name '%s' in 'struct %s'", fw, sname);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, floc, "expected field type after '%s:' in 'struct %s'", fw, sname);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }
        const char *tn = toks[*pos].text;
        SrcLoc tloc = toks[*pos].loc;
        (*pos)++;

        uint64_t elem_sz = 0;
        if (strcmp(tn, "u8") == 0 || strcmp(tn, "i8") == 0) elem_sz = 1;
        else if (strcmp(tn, "u16") == 0 || strcmp(tn, "i16") == 0) elem_sz = 2;
        else if (strcmp(tn, "u32") == 0 || strcmp(tn, "i32") == 0 || strcmp(tn, "f32") == 0) elem_sz = 4;
        else if (strcmp(tn, "u64") == 0 || strcmp(tn, "i64") == 0 || strcmp(tn, "f64") == 0) elem_sz = 8;
        else {
            /* Nested struct type: Type or mod.Type -> resolve Type.SIZE */
            int target_mod = mod_idx;
            char sz_name[256];
            if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_IDENT) {
                target_mod = find_module_by_name(ctx, tn);
                snprintf(sz_name, sizeof(sz_name), "%s.SIZE", toks[*pos + 1].text);
                *pos += 2;
            } else {
                snprintf(sz_name, sizeof(sz_name), "%s.SIZE", tn);
            }
            int sid = (target_mod >= 0) ? find_ordinary_sym(ctx, target_mod, sz_name) : -1;
            if (sid < 0 || ctx->syms[sid].kind != SYM_CONST) {
                diag_error(&ctx->diags, tloc, "unknown field type '%s' in 'struct %s'", tn, sname);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            I128 sv;
            if (!eval_layout_int(ctx, ctx->syms[sid].const_expr, target_mod, -1, &sv) ||
                i128_is_neg(sv) || !i128_fits_u64(sv)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            elem_sz = i128_to_u64(sv);
        }

        uint64_t count = 1;
        if (*pos < ntoks && toks[*pos].kind == TOK_LBRACKET) {
            (*pos)++;
            Expr *ce = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (!ce) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            I128 cv;
            if (!eval_layout_int(ctx, ce, mod_idx, cur_scope, &cv) ||
                i128_is_neg(cv) || !i128_fits_u64(cv)) {
                diag_error(&ctx->diags, ce->loc, "array length in struct must be a nonnegative integer");
                expr_free(ce);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            count = i128_to_u64(cv);
            expr_free(ce);
            if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
                diag_error(&ctx->diags, tloc, "expected ']' after array length in 'struct %s'", sname);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
        }
        expect_eol(toks, ntoks, pos, &ctx->diags);

        char full[256];
        snprintf(full, sizeof(full), "%s.%s", sname, fw);
        add_const_int(ctx, mod_idx, cur_scope, cur_bits, full, i128_from_u64(off), floc);
        off += elem_sz * count;
    }

    if (!closed) {
        diag_error(&ctx->diags, kw_loc, "unterminated 'struct %s' before end of file", sname);
        return false;
    }
    char sz_full[256];
    snprintf(sz_full, sizeof(sz_full), "%s.SIZE", sname);
    add_const_int(ctx, mod_idx, cur_scope, cur_bits, sz_full, i128_from_u64(off), sloc);
    return true;
}

static bool parse_enum_decl(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                            SrcLoc kw_loc, const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&ctx->diags, kw_loc, "expected enum name after 'enum'");
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }
    const char *ename = toks[*pos].text;
    SrcLoc eloc = toks[*pos].loc;
    (*pos)++;
    if (is_reserved_name(ctx->arch, ename) || find_module_by_name(ctx, ename) >= 0) {
        diag_error(&ctx->diags, eloc, "invalid enum name '%s' (reserved or conflicts with module name)", ename);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }
    expect_eol(toks, ntoks, pos, &ctx->diags);

    I128 next_val = i128_from_u64(0);
    uint64_t count = 0;
    bool closed = false;
    while (*pos < ntoks && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_NEWLINE) { (*pos)++; continue; }
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[*pos].loc, "unexpected %s inside 'enum %s'",
                       token_kind_name(toks[*pos].kind), ename);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }
        const char *item = toks[*pos].text;
        SrcLoc iloc = toks[*pos].loc;
        if (strcmp(item, "end") == 0 &&
            (*pos + 1 >= ntoks || toks[*pos + 1].kind == TOK_NEWLINE || toks[*pos + 1].kind == TOK_EOF)) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            closed = true;
            break;
        }
        (*pos)++;
        if (*pos < ntoks && toks[*pos].kind == TOK_EQ) {
            (*pos)++;
            Expr *ve = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (ve) {
                I128 v;
                if (eval_layout_int(ctx, ve, mod_idx, cur_scope, &v)) {
                    next_val = v;
                }
                expr_free(ve);
            }
        }
        expect_eol(toks, ntoks, pos, &ctx->diags);

        char full[256];
        snprintf(full, sizeof(full), "%s.%s", ename, item);
        add_const_int(ctx, mod_idx, cur_scope, cur_bits, full, next_val, iloc);
        next_val = i128_add(next_val, i128_from_u64(1));
        count++;
    }

    if (!closed) {
        diag_error(&ctx->diags, kw_loc, "unterminated 'enum %s' before end of file", ename);
        return false;
    }
    char cnt_full[256];
    snprintf(cnt_full, sizeof(cnt_full), "%s.COUNT", ename);
    add_const_int(ctx, mod_idx, cur_scope, cur_bits, cnt_full, i128_from_u64(count), eloc);
    return true;
}

static bool parse_contract_reg_num(Arch arch, const char *name, int *out_num, bool *out_is_vec) {
    if (out_is_vec) *out_is_vec = false;
    if (arch == ARCH_AARCH64) {
        A64Reg r;
        if (a64_parse_reg(name, &r)) {
            if ((r.cls == A64_REG_X || r.cls == A64_REG_W) && r.num < 31) {
                *out_num = (int)r.num;
                return true;
            }
            if ((r.cls == A64_REG_B || r.cls == A64_REG_H || r.cls == A64_REG_S ||
                 r.cls == A64_REG_D || r.cls == A64_REG_Q || r.cls == A64_REG_V) && r.num < 32) {
                *out_num = (int)r.num;
                if (out_is_vec) *out_is_vec = true;
                return true;
            }
        }
        return false;
    } else {
        X86Reg r;
        if (x86_parse_reg(name, &r)) {
            if ((r.cls == X86_REG_GP64 || r.cls == X86_REG_GP32 ||
                 r.cls == X86_REG_GP16 || r.cls == X86_REG_GP8) &&
                r.num >= 0 && r.num < 16) {
                *out_num = r.num;
                return true;
            }
            if ((r.cls == X86_REG_XMM || r.cls == X86_REG_YMM) && r.num >= 0 && r.num < 16) {
                *out_num = r.num;
                if (out_is_vec) *out_is_vec = true;
                return true;
            }
        }
        return false;
    }
}

static bool parse_contract_reg_list(AsmContext *ctx, bool allow_flags,
                                    const Token *toks, size_t ntoks, size_t *pos,
                                    uint32_t *out_mask, uint32_t *out_vec_mask, bool *out_flags) {
    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        diag_error(&ctx->diags, (*pos < ntoks ? toks[*pos].loc : (SrcLoc){0}),
                   "expected register list or 'none' in contract clause");
        return false;
    }
    if (toks[*pos].kind == TOK_IDENT && ascii_strcasecmp(toks[*pos].text, "none") == 0) {
        (*pos)++;
        return true;
    }
    for (;;) {
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, (*pos < ntoks ? toks[*pos].loc : (SrcLoc){0}),
                       "expected register name in contract clause");
            return false;
        }
        const char *w = toks[*pos].text;
        SrcLoc wloc = toks[*pos].loc;
        (*pos)++;
        if (allow_flags && ascii_strcasecmp(w, "flags") == 0) {
            if (out_flags) *out_flags = true;
        } else {
            int r0 = -1;
            bool v0 = false;
            if (!parse_contract_reg_num(ctx->arch, w, &r0, &v0)) {
                diag_error(&ctx->diags, wloc, "invalid register '%s' in contract clause", w);
                return false;
            }
            uint32_t *dst_mask = v0 ? out_vec_mask : out_mask;
            /* Optional range: r0..r1 (lexed as TOK_DOT + TOK_DOT_IDENT(".r1")) */
            if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_DOT_IDENT) {
                const char *r1_name = toks[*pos + 1].text + 1;
                int r1 = -1;
                bool v1 = false;
                if (!parse_contract_reg_num(ctx->arch, r1_name, &r1, &v1) || v1 != v0 || r1 < r0) {
                    diag_error(&ctx->diags, toks[*pos + 1].loc,
                               "invalid register range '%s..%s' in contract clause", w, r1_name);
                    return false;
                }
                for (int r = r0; r <= r1; r++) *dst_mask |= (1u << r);
                *pos += 2;
            } else {
                *dst_mask |= (1u << r0);
            }
        }
        if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
            (*pos)++;
            continue;
        }
        break;
    }
    return true;
}

static bool parse_contract_decl(AsmContext *ctx, int mod_idx, int cur_scope,
                                SrcLoc kw_loc, const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&ctx->diags, kw_loc, "expected routine label name after 'contract'");
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }
    const char *cname = toks[*pos].text;
    SrcLoc cloc = toks[*pos].loc;
    (*pos)++;
    expect_eol(toks, ntoks, pos, &ctx->diags);

    ContractDecl cd;
    memset(&cd, 0, sizeof(cd));
    cd.module_idx = mod_idx;
    cd.sym_name = xstrdup(cname);
    cd.loc = cloc;

    bool closed = false;
    while (*pos < ntoks && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_NEWLINE) { (*pos)++; continue; }
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[*pos].loc, "unexpected %s inside 'contract %s'",
                       token_kind_name(toks[*pos].kind), cname);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }
        const char *cw = toks[*pos].text;
        SrcLoc floc = toks[*pos].loc;
        if (strcmp(cw, "end") == 0 &&
            (*pos + 1 >= ntoks || toks[*pos + 1].kind == TOK_NEWLINE || toks[*pos + 1].kind == TOK_EOF)) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            closed = true;
            break;
        }
        (*pos)++;
        if (ascii_strcasecmp(cw, "inputs") == 0) {
            parse_contract_reg_list(ctx, false, toks, ntoks, pos, &cd.inputs_mask, &cd.inputs_vec_mask, NULL);
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else if (ascii_strcasecmp(cw, "outputs") == 0) {
            parse_contract_reg_list(ctx, false, toks, ntoks, pos, &cd.outputs_mask, &cd.outputs_vec_mask, NULL);
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else if (ascii_strcasecmp(cw, "clobbers") == 0) {
            parse_contract_reg_list(ctx, true, toks, ntoks, pos, &cd.clobbers_mask, &cd.clobbers_vec_mask, &cd.clobbers_flags);
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else if (ascii_strcasecmp(cw, "stack_max") == 0) {
            Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (e) {
                I128 v;
                if (eval_layout_int(ctx, e, mod_idx, cur_scope, &v)) {
                    if (i128_is_neg(v) || !i128_fits_u64(v)) {
                        diag_error(&ctx->diags, e->loc, "'stack_max' must be a nonnegative integer");
                    } else {
                        cd.has_stack_max = true;
                        cd.stack_max = i128_to_u64(v);
                    }
                }
                expr_free(e);
            }
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else if (ascii_strcasecmp(cw, "stack_net") == 0) {
            Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (e) {
                I128 v;
                if (eval_layout_int(ctx, e, mod_idx, cur_scope, &v)) {
                    if (!i128_fits_i64(v)) {
                        diag_error(&ctx->diags, e->loc, "'stack_net' out of signed 64-bit range");
                    } else {
                        cd.has_stack_net = true;
                        cd.stack_net = i128_to_i64(v);
                    }
                }
                expr_free(e);
            }
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else if (ascii_strcasecmp(cw, "noreturn") == 0) {
            cd.noreturn = true;
            expect_eol(toks, ntoks, pos, &ctx->diags);
        } else {
            diag_error(&ctx->diags, floc,
                       "unknown clause '%s' in 'contract %s' (expected inputs, outputs, clobbers, stack_max, stack_net, or noreturn)",
                       cw, cname);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        }
    }

    if (!closed) {
        diag_error(&ctx->diags, kw_loc, "unterminated 'contract %s' before end of file", cname);
        free(cd.sym_name);
        return false;
    }

    /* Check duplicate contract for same routine in module */
    for (size_t i = 0; i < ctx->contract_len; i++) {
        if (ctx->contracts[i].module_idx == mod_idx &&
            strcmp(ctx->contracts[i].sym_name, cd.sym_name) == 0) {
            diag_error(&ctx->diags, cloc, "duplicate 'contract' for '%s' in module '%s'",
                       cd.sym_name, ctx->modules[mod_idx].mod_name);
            free(cd.sym_name);
            return false;
        }
    }
    if (ctx->contract_len == ctx->contract_cap) {
        ctx->contract_cap = ctx->contract_cap ? ctx->contract_cap * 2 : 16;
        ctx->contracts = xrealloc(ctx->contracts, ctx->contract_cap * sizeof(ContractDecl));
    }
    ctx->contracts[ctx->contract_len++] = cd;
    return true;
}

static void add_frame_const(AsmContext *ctx, int frame_id, const char *name, uint64_t val) {
    if (ctx->frame_const_len == ctx->frame_const_cap) {
        ctx->frame_const_cap = ctx->frame_const_cap ? ctx->frame_const_cap * 2 : 16;
        ctx->frame_consts = xrealloc(ctx->frame_consts, ctx->frame_const_cap * sizeof(FrameConst));
    }
    ctx->frame_consts[ctx->frame_const_len++] = (FrameConst){
        .frame_id = frame_id,
        .name = xstrdup(name),
        .val = val,
    };
}

typedef struct {
    bool active;
    int frame_id;
    size_t cond_depth;
    SrcLoc open_loc;
    int save_regs[32];
    int n_saved;
    int save_dregs[32]; /* AArch64 64-bit FP d0..d31 saves (e.g. d8..d15) */
    int n_saved_d;
    uint64_t outargs_size;
    uint64_t locals_size;
    uint64_t save_base;
    uint64_t dsave_base;
    uint64_t save_area;  /* AArch64 reg-save allocation (== frame_size when split_sub == 0) */
    uint64_t split_sub;  /* AArch64 second sub sp for >504B frames (0 when single-step) */
    uint64_t frame_size; /* AArch64 total sp delta; x86-64 sub rsp bytes */
    bool a64_preindex;
} ActiveFrame;

static const char *x64_gp64_name_by_num(int num) {
    static const char *const names[16] = {
        "rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi",
        "r8",  "r9",  "r10", "r11", "r12", "r13", "r14", "r15",
    };
    return (num >= 0 && num < 16) ? names[num] : "rax";
}

static int emit_synth_insn(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                           SrcLoc loc, const char *text) {
    TokenList tl;
    if (!lex_source(loc.file ? loc.file : "<frame>", text, strlen(text), &tl, &ctx->diags)) {
        return -1;
    }
    size_t p = 0;
    void *insn = (ctx->arch == ARCH_X86)
        ? (void *)x86_parse_insn(tl.items, tl.len, &p, cur_bits, &ctx->diags)
        : (void *)a64_parse_insn(tl.items, tl.len, &p, &ctx->diags);
    tokenlist_free(&tl);
    if (insn) {
        int idx = asm_emit_insn_stmt(ctx, mod_idx, cur_scope, cur_bits, loc, insn, text);
        asm_stmt_at(ctx, (size_t)idx)->from_sugar = true;
        return idx;
    }
    return -1;
}

/* ---- Mechanical Instruction Expansions: addr, ldsym, movi ---- */

static bool parse_mech_gp_reg(Arch arch, const char *name, bool *out_is64, int *out_num) {
    if (arch == ARCH_AARCH64) {
        if ((name[0] == 'x' || name[0] == 'X' || name[0] == 'w' || name[0] == 'W') &&
            name[1] >= '0' && name[1] <= '9') {
            int v = name[1] - '0';
            if (name[2] == '\0') {
                *out_is64 = (name[0] == 'x' || name[0] == 'X');
                *out_num = v;
                return true;
            }
            if (name[2] >= '0' && name[2] <= '9' && name[3] == '\0') {
                v = v * 10 + (name[2] - '0');
                if (v >= 10 && v <= 30) {
                    *out_is64 = (name[0] == 'x' || name[0] == 'X');
                    *out_num = v;
                    return true;
                }
            }
        }
        return false;
    }
    static const char *const r64[16] = {
        "rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi",
        "r8","r9","r10","r11","r12","r13","r14","r15"
    };
    static const char *const r32[16] = {
        "eax","ecx","edx","ebx","esp","ebp","esi","edi",
        "r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"
    };
    for (int i = 0; i < 16; i++) {
        if (ascii_strcasecmp(name, r64[i]) == 0) { *out_is64 = true;  *out_num = i; return true; }
        if (ascii_strcasecmp(name, r32[i]) == 0) { *out_is64 = false; *out_num = i; return true; }
    }
    return false;
}

static bool format_tok_span(const Token *toks, size_t start, size_t end, char *buf, size_t cap) {
    size_t len = 0;
    if (cap == 0) return false;
    buf[0] = '\0';
    for (size_t i = start; i < end; i++) {
        const Token *t = &toks[i];
        char tmp[64];
        const char *s = NULL;
        bool sp_before = (i > start);
        switch (t->kind) {
            case TOK_IDENT:
            case TOK_DOT_IDENT: s = t->text; break;
            case TOK_INT:
                i128_format(t->int_val, tmp, sizeof(tmp));
                s = tmp;
                break;
            case TOK_DOT:    s = ".";  sp_before = false; break;
            case TOK_DOLLAR: s = "$";  break;
            case TOK_LPAREN: s = "(";  break;
            case TOK_RPAREN: s = ")";  sp_before = false; break;
            case TOK_PLUS:   s = "+";  break;
            case TOK_MINUS:  s = "-";  break;
            case TOK_STAR:   s = "*";  break;
            case TOK_TILDE:  s = "~";  break;
            case TOK_AMP:    s = "&";  break;
            case TOK_CARET:  s = "^";  break;
            case TOK_PIPE:   s = "|";  break;
            case TOK_SHL:    s = "<<"; break;
            case TOK_SHR:    s = ">>"; break;
            default: return false;
        }
        if (i > start && (toks[i - 1].kind == TOK_DOT || toks[i - 1].kind == TOK_LPAREN)) {
            sp_before = false;
        }
        size_t sl = strlen(s);
        if (len + (sp_before ? 1 : 0) + sl + 1 >= cap) return false;
        if (sp_before) buf[len++] = ' ';
        memcpy(buf + len, s, sl);
        len += sl;
        buf[len] = '\0';
    }
    return len > 0;
}

static bool a64_fits_single_mov_u64(uint64_t val, bool is64) {
    int bits = is64 ? 64 : 32;
    uint64_t mask = is64 ? ~UINT64_C(0) : UINT64_C(0xFFFFFFFF);
    val &= mask;
    uint64_t inv = (~val) & mask;
    for (int sh = 0; sh < bits; sh += 16) {
        uint64_t lane = UINT64_C(0xFFFF) << sh;
        if ((val & ~lane) == 0) return true;
        if ((inv & ~lane) == 0) return true;
    }
    uint32_t n = 0, immr = 0, imms = 0;
    return a64_encode_bitmask_imm(val, bits, &n, &immr, &imms);
}

static bool try_eval_const_quiet(AsmContext *ctx, const Expr *e, int mod_idx, int scope, I128 *out_val) {
    size_t saved_diags = ctx->diags.len;
    I128 val = {0, 0};
    bool ok = eval_layout_int(ctx, e, mod_idx, scope, &val);
    if (!ok || ctx->diags.len != saved_diags) {
        while (ctx->diags.len > saved_diags) {
            ctx->diags.len--;
            free(ctx->diags.items[ctx->diags.len].message);
        }
        return false;
    }
    *out_val = val;
    return true;
}

bool asm_try_expand_mech_insn(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                              const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) return false;
    const char *kw = toks[*pos].text;
    SrcLoc loc = toks[*pos].loc;

    bool is_addr  = (ascii_strcasecmp(kw, "addr") == 0);
    bool is_ldsym = (ascii_strcasecmp(kw, "ldsym") == 0);
    bool is_movi  = (ascii_strcasecmp(kw, "movi") == 0);
    bool is_call  = (ascii_strcasecmp(kw, "call") == 0);
    bool is_tail  = (ascii_strcasecmp(kw, "tail") == 0);
    bool is_vcall = (ascii_strcasecmp(kw, "vcall") == 0);
    if (!is_addr && !is_ldsym && !is_movi && !is_call && !is_tail && !is_vcall) return false;

    if (is_call || is_tail) {
        /* Only intercept `call [sym] ...` / `tail [sym] ...` (never `call label` or `call rax`). */
        if (*pos + 1 >= ntoks || toks[*pos + 1].kind != TOK_LBRACKET) {
            return false;
        }
        size_t expr_start = *pos + 2;
        size_t rbr = expr_start;
        while (rbr < ntoks && toks[rbr].kind != TOK_RBRACKET &&
               toks[rbr].kind != TOK_NEWLINE && toks[rbr].kind != TOK_EOF) {
            rbr++;
        }
        bool has_using = (rbr + 1 < ntoks && toks[rbr].kind == TOK_RBRACKET &&
                          toks[rbr + 1].kind == TOK_IDENT &&
                          ascii_strcasecmp(toks[rbr + 1].text, "using") == 0);
        if (is_call && ctx->arch == ARCH_X86 && !has_using) {
            /* Leave raw x86 `call [rax]` / `call [rbp - 8]` untouched. */
            return false;
        }
        if (ctx->arch == ARCH_X86 && cur_bits != 64) {
            diag_error(&ctx->diags, loc, "'%s [sym]' requires 64-bit mode on x86", kw);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        if (rbr >= ntoks || toks[rbr].kind != TOK_RBRACKET || rbr == expr_start) {
            diag_error(&ctx->diags, loc, "expected '[sym]' in '%s'", kw);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        char expr_buf[384];
        if (!format_tok_span(toks, expr_start, rbr, expr_buf, sizeof(expr_buf))) {
            diag_error(&ctx->diags, loc, "invalid or overly long symbol expression in '%s'", kw);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        size_t target_pos = expr_start;
        Expr *call_target = expr_parse(toks, ntoks, &target_pos, &ctx->diags);
        if (!call_target || target_pos != rbr) {
            expr_free(call_target);
            call_target = NULL;
        }
        *pos = rbr + 1;
        bool is64 = false;
        int rnum = -1;
        if (has_using) {
            (*pos)++; /* consume 'using' */
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
                !parse_mech_gp_reg(ctx->arch, toks[*pos].text, &is64, &rnum) || !is64) {
                diag_error(&ctx->diags, loc, "'%s [sym] using' requires a 64-bit scratch register", kw);
                expr_free(call_target);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                return true;
            }
            (*pos)++;
        } else if (ctx->arch == ARCH_AARCH64) {
            diag_error(&ctx->diags, loc, "'%s [sym]' requires 'using <x0..x30>' on AArch64", kw);
            expr_free(call_target);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        expect_eol(toks, ntoks, pos, &ctx->diags);
        char line[512];
        int final_stmt = -1;
        if (ctx->arch == ARCH_X86) {
            snprintf(line, sizeof(line), "%s qword [rel %s]", is_call ? "call" : "jmp", expr_buf);
            final_stmt = emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        } else {
            snprintf(line, sizeof(line), "adrp x%d, %s", rnum, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            if (ctx->output_format == FMT_ELF64_OBJ) {
                snprintf(line, sizeof(line), "ldr x%d, [x%d, lo12(%s)]", rnum, rnum, expr_buf);
            } else {
                snprintf(line, sizeof(line), "ldr x%d, [x%d, (%s) & 0xFFF]", rnum, rnum, expr_buf);
            }
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            snprintf(line, sizeof(line), "%s x%d", is_call ? "blr" : "br", rnum);
            final_stmt = emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        }
        if (final_stmt >= 0 && call_target) {
            Stmt *st = asm_stmt_at(ctx, (size_t)final_stmt);
            st->adv.mechanical_call_kind = is_call ? 1 : 2;
            st->adv.mechanical_call_target = call_target;
        } else {
            expr_free(call_target);
        }
        return true;
    }

    if (is_vcall) {
        if (ctx->arch == ARCH_X86 && cur_bits != 64) {
            diag_error(&ctx->diags, loc, "'vcall' requires 64-bit mode on x86");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        (*pos)++;
        bool obj64 = false;
        int obj_num = -1;
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
            !parse_mech_gp_reg(ctx->arch, toks[*pos].text, &obj64, &obj_num) || !obj64) {
            diag_error(&ctx->diags, loc, "'vcall' expects a 64-bit object pointer register");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        const char *obj_name = toks[*pos].text;
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
            diag_error(&ctx->diags, loc, "expected ',' after object register in 'vcall'");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        (*pos)++;
        size_t expr_start = *pos;
        size_t using_pos = expr_start;
        while (using_pos < ntoks && toks[using_pos].kind != TOK_NEWLINE &&
               toks[using_pos].kind != TOK_EOF) {
            if (toks[using_pos].kind == TOK_IDENT &&
                ascii_strcasecmp(toks[using_pos].text, "using") == 0) {
                break;
            }
            using_pos++;
        }
        if (using_pos == expr_start || using_pos >= ntoks ||
            toks[using_pos].kind != TOK_IDENT ||
            ascii_strcasecmp(toks[using_pos].text, "using") != 0) {
            diag_error(&ctx->diags, loc, "'vcall' expects '<obj>, <offset> using <scratch>'");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        char expr_buf[384];
        if (!format_tok_span(toks, expr_start, using_pos, expr_buf, sizeof(expr_buf))) {
            diag_error(&ctx->diags, loc, "invalid or overly long offset expression in 'vcall'");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        *pos = using_pos + 1;
        bool scr64 = false;
        int scr_num = -1;
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
            !parse_mech_gp_reg(ctx->arch, toks[*pos].text, &scr64, &scr_num) || !scr64) {
            diag_error(&ctx->diags, loc, "'vcall ... using' requires a 64-bit scratch register");
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return true;
        }
        const char *scr_name = toks[*pos].text;
        (*pos)++;
        expect_eol(toks, ntoks, pos, &ctx->diags);
        char line[512];
        if (ctx->arch == ARCH_X86) {
            snprintf(line, sizeof(line), "mov %s, qword [%s]", scr_name, obj_name);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            snprintf(line, sizeof(line), "call qword [%s + (%s)]", scr_name, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        } else {
            snprintf(line, sizeof(line), "ldr x%d, [x%d]", scr_num, obj_num);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            snprintf(line, sizeof(line), "ldr x%d, [x%d, %s]", scr_num, scr_num, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            snprintf(line, sizeof(line), "blr x%d", scr_num);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        }
        return true;
    }

    if (is_movi && ctx->arch == ARCH_AARCH64) {
        /* Disambiguate GP `movi xN/wN, imm` from native AArch64 NEON `movi vN.T/dN, imm`. */
        if (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_IDENT) {
            bool dummy64 = false;
            int dummyr = -1;
            if (!parse_mech_gp_reg(ARCH_AARCH64, toks[*pos + 1].text, &dummy64, &dummyr)) {
                return false;
            }
        }
    }

    if (ctx->arch == ARCH_X86 && cur_bits != 64) {
        diag_error(&ctx->diags, loc, "'%s' requires 64-bit mode on x86", kw);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }

    (*pos)++;
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&ctx->diags, loc, "'%s' expects a destination register", kw);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    const char *reg_name = toks[*pos].text;
    SrcLoc rloc = toks[*pos].loc;
    bool is64 = false;
    int rnum = -1;
    if (!parse_mech_gp_reg(ctx->arch, reg_name, &is64, &rnum)) {
        diag_error(&ctx->diags, rloc, "invalid destination register '%s' in '%s'", reg_name, kw);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    if (is_addr && !is64) {
        diag_error(&ctx->diags, rloc, "'addr' requires a 64-bit destination register");
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    (*pos)++;
    if (*pos >= ntoks || toks[*pos].kind != TOK_COMMA) {
        diag_error(&ctx->diags, loc, "expected ',' after register in '%s'", kw);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    (*pos)++;
    if (is_movi && *pos < ntoks && toks[*pos].kind == TOK_HASH) (*pos)++;

    size_t expr_start = *pos;
    size_t expr_end = expr_start;
    while (expr_end < ntoks && toks[expr_end].kind != TOK_NEWLINE && toks[expr_end].kind != TOK_EOF) {
        expr_end++;
    }
    if (expr_end == expr_start) {
        diag_error(&ctx->diags, loc, "missing operand expression in '%s'", kw);
        expect_eol(toks, ntoks, pos, &ctx->diags);
        return true;
    }

    char expr_buf[384];
    if (!format_tok_span(toks, expr_start, expr_end, expr_buf, sizeof(expr_buf))) {
        diag_error(&ctx->diags, loc, "invalid or overly long expression in '%s'", kw);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }

    char line[512];
    if (is_addr || is_ldsym) {
        *pos = expr_end;
        expect_eol(toks, ntoks, pos, &ctx->diags);
        if (ctx->arch == ARCH_X86) {
            snprintf(line, sizeof(line), "%s %s, [rel %s]",
                     is_addr ? "lea" : "mov", reg_name, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        } else {
            snprintf(line, sizeof(line), "adrp x%d, %s", rnum, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            if (ctx->output_format == FMT_ELF64_OBJ) {
                if (is_addr) {
                    snprintf(line, sizeof(line), "add x%d, x%d, lo12(%s)", rnum, rnum, expr_buf);
                } else {
                    snprintf(line, sizeof(line), "ldr %c%d, [x%d, lo12(%s)]",
                             is64 ? 'x' : 'w', rnum, rnum, expr_buf);
                }
            } else {
                if (is_addr) {
                    snprintf(line, sizeof(line), "add x%d, x%d, (%s) & 0xFFF", rnum, rnum, expr_buf);
                } else {
                    snprintf(line, sizeof(line), "ldr %c%d, [x%d, (%s) & 0xFFF]",
                             is64 ? 'x' : 'w', rnum, rnum, expr_buf);
                }
            }
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        }
        return true;
    }

    /* movi <reg>, <expr> */
    if (ctx->arch == ARCH_X86) {
        *pos = expr_end;
        expect_eol(toks, ntoks, pos, &ctx->diags);
        snprintf(line, sizeof(line), "mov %s, %s", reg_name, expr_buf);
        emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        return true;
    }

    Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
    expect_eol(toks, ntoks, pos, &ctx->diags);
    if (!e) return true;

    I128 cval;
    char rpfx = is64 ? 'x' : 'w';
    if (try_eval_const_quiet(ctx, e, mod_idx, cur_scope, &cval)) {
        uint64_t mask = is64 ? ~UINT64_C(0) : UINT64_C(0xFFFFFFFF);
        uint64_t v = i128_to_u64(cval) & mask;
        if (a64_fits_single_mov_u64(v, is64)) {
            snprintf(line, sizeof(line), "mov %c%d, 0x%llx", rpfx, rnum, (unsigned long long)v);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        } else {
            int nc = is64 ? 4 : 2;
            int nz = 0, nf = 0;
            uint16_t ch[4];
            for (int i = 0; i < nc; i++) {
                ch[i] = (uint16_t)((v >> (i * 16)) & 0xFFFFu);
                if (ch[i] != 0) nz++;
                if (ch[i] != 0xFFFFu) nf++;
            }
            bool use_movn = (nf < nz);
            bool first = true;
            for (int i = 0; i < nc; i++) {
                if (use_movn ? (ch[i] == 0xFFFFu) : (ch[i] == 0)) continue;
                if (first) {
                    uint16_t imm16 = use_movn ? (uint16_t)(~ch[i]) : ch[i];
                    if (i == 0) {
                        snprintf(line, sizeof(line), "%s %c%d, 0x%x",
                                 use_movn ? "movn" : "movz", rpfx, rnum, (unsigned)imm16);
                    } else {
                        snprintf(line, sizeof(line), "%s %c%d, 0x%x, lsl %d",
                                 use_movn ? "movn" : "movz", rpfx, rnum, (unsigned)imm16, i * 16);
                    }
                    first = false;
                } else {
                    snprintf(line, sizeof(line), "movk %c%d, 0x%x, lsl %d",
                             rpfx, rnum, (unsigned)ch[i], i * 16);
                }
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            }
        }
    } else {
        /* Forward-label fallback: fixed-width movz + movk sequence */
        snprintf(line, sizeof(line), "movz %c%d, (%s) & 0xFFFF", rpfx, rnum, expr_buf);
        emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        snprintf(line, sizeof(line), "movk %c%d, ((%s) >> 16) & 0xFFFF, lsl 16", rpfx, rnum, expr_buf);
        emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        if (is64) {
            snprintf(line, sizeof(line), "movk %c%d, ((%s) >> 32) & 0xFFFF, lsl 32", rpfx, rnum, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
            snprintf(line, sizeof(line), "movk %c%d, ((%s) >> 48) & 0xFFFF, lsl 48", rpfx, rnum, expr_buf);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, line);
        }
    }
    expr_free(e);
    return true;
}

static bool a64_valid_addsub_imm(uint64_t v) {
    return v <= 4095u || ((v & 0xFFFu) == 0 && v <= (UINT64_C(4095) << 12));
}

static void emit_frame_prologue(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                                const ActiveFrame *fr, SrcLoc loc) {
    char buf[96];
    if (ctx->arch == ARCH_AARCH64) {
        if (fr->frame_size == 0) return;
        if (fr->a64_preindex) {
            snprintf(buf, sizeof(buf), "stp x%d, x%d, [sp, -%llu]!",
                     fr->save_regs[0], fr->save_regs[1], (unsigned long long)fr->save_area);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            for (int i = 2; i + 1 < fr->n_saved; i += 2) {
                snprintf(buf, sizeof(buf), "stp x%d, x%d, [sp, %llu]",
                         fr->save_regs[i], fr->save_regs[i + 1], (unsigned long long)(i * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            if ((fr->n_saved & 1) != 0) {
                int last = fr->n_saved - 1;
                snprintf(buf, sizeof(buf), "str x%d, [sp, %llu]",
                         fr->save_regs[last], (unsigned long long)(last * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
        } else {
            snprintf(buf, sizeof(buf), "sub sp, sp, %llu", (unsigned long long)fr->save_area);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            for (int i = 0; i + 1 < fr->n_saved; i += 2) {
                snprintf(buf, sizeof(buf), "stp x%d, x%d, [sp, %llu]",
                         fr->save_regs[i], fr->save_regs[i + 1],
                         (unsigned long long)(fr->save_base + (uint64_t)i * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            if ((fr->n_saved & 1) != 0) {
                int last = fr->n_saved - 1;
                snprintf(buf, sizeof(buf), "str x%d, [sp, %llu]",
                         fr->save_regs[last],
                         (unsigned long long)(fr->save_base + (uint64_t)last * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
        }
        /* Explicit AArch64 FP d-register saves (e.g. d8..d15) */
        for (int i = 0; i + 1 < fr->n_saved_d; i += 2) {
            snprintf(buf, sizeof(buf), "stp d%d, d%d, [sp, %llu]",
                     fr->save_dregs[i], fr->save_dregs[i + 1],
                     (unsigned long long)(fr->dsave_base + (uint64_t)i * 8));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        if ((fr->n_saved_d & 1) != 0) {
            int last = fr->n_saved_d - 1;
            snprintf(buf, sizeof(buf), "str d%d, [sp, %llu]",
                     fr->save_dregs[last],
                     (unsigned long long)(fr->dsave_base + (uint64_t)last * 8));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        if (fr->split_sub > 0) {
            snprintf(buf, sizeof(buf), "sub sp, sp, %llu", (unsigned long long)fr->split_sub);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
    } else {
        for (int i = 0; i < fr->n_saved; i++) {
            snprintf(buf, sizeof(buf), "push %s", x64_gp64_name_by_num(fr->save_regs[i]));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        if (fr->frame_size > 0) {
            snprintf(buf, sizeof(buf), "sub rsp, %llu", (unsigned long long)fr->frame_size);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
    }
}

static void emit_frame_epilogue(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                                const ActiveFrame *fr, SrcLoc loc) {
    char buf[96];
    if (ctx->arch == ARCH_AARCH64) {
        if (fr->frame_size == 0) return;
        if (fr->split_sub > 0) {
            snprintf(buf, sizeof(buf), "add sp, sp, %llu", (unsigned long long)fr->split_sub);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        /* Restore explicit FP d-registers before GP restores */
        if ((fr->n_saved_d & 1) != 0) {
            int last = fr->n_saved_d - 1;
            snprintf(buf, sizeof(buf), "ldr d%d, [sp, %llu]",
                     fr->save_dregs[last],
                     (unsigned long long)(fr->dsave_base + (uint64_t)last * 8));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        int dpair_end = (fr->n_saved_d & ~1);
        for (int i = dpair_end - 2; i >= 0; i -= 2) {
            snprintf(buf, sizeof(buf), "ldp d%d, d%d, [sp, %llu]",
                     fr->save_dregs[i], fr->save_dregs[i + 1],
                     (unsigned long long)(fr->dsave_base + (uint64_t)i * 8));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        if (fr->a64_preindex) {
            if ((fr->n_saved & 1) != 0) {
                int last = fr->n_saved - 1;
                snprintf(buf, sizeof(buf), "ldr x%d, [sp, %llu]",
                         fr->save_regs[last], (unsigned long long)(last * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            int pair_end = (fr->n_saved & ~1);
            for (int i = pair_end - 2; i >= 2; i -= 2) {
                snprintf(buf, sizeof(buf), "ldp x%d, x%d, [sp, %llu]",
                         fr->save_regs[i], fr->save_regs[i + 1], (unsigned long long)(i * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            snprintf(buf, sizeof(buf), "ldp x%d, x%d, [sp], %llu",
                     fr->save_regs[0], fr->save_regs[1], (unsigned long long)fr->save_area);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        } else {
            if ((fr->n_saved & 1) != 0) {
                int last = fr->n_saved - 1;
                snprintf(buf, sizeof(buf), "ldr x%d, [sp, %llu]",
                         fr->save_regs[last],
                         (unsigned long long)(fr->save_base + (uint64_t)last * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            int pair_end = (fr->n_saved & ~1);
            for (int i = pair_end - 2; i >= 0; i -= 2) {
                snprintf(buf, sizeof(buf), "ldp x%d, x%d, [sp, %llu]",
                         fr->save_regs[i], fr->save_regs[i + 1],
                         (unsigned long long)(fr->save_base + (uint64_t)i * 8));
                emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
            }
            snprintf(buf, sizeof(buf), "add sp, sp, %llu", (unsigned long long)fr->save_area);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
    } else {
        if (fr->frame_size > 0) {
            snprintf(buf, sizeof(buf), "add rsp, %llu", (unsigned long long)fr->frame_size);
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
        for (int i = fr->n_saved - 1; i >= 0; i--) {
            snprintf(buf, sizeof(buf), "pop %s", x64_gp64_name_by_num(fr->save_regs[i]));
            emit_synth_insn(ctx, mod_idx, cur_scope, cur_bits, loc, buf);
        }
    }
}

static bool parse_frame_open(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                             SrcLoc kw_loc, size_t cond_depth,
                             const Token *toks, size_t ntoks, size_t *pos, ActiveFrame *out_fr) {
    if (ctx->arch == ARCH_X86 && cur_bits != 64) {
        diag_error(&ctx->diags, kw_loc, "'frame' requires 64-bit mode");
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }

    ActiveFrame fr;
    memset(&fr, 0, sizeof(fr));
    fr.frame_id = ++ctx->next_frame_id;
    fr.cond_depth = cond_depth;
    fr.open_loc = kw_loc;
    uint32_t seen_save = 0;
    uint32_t seen_save_d = 0;
    bool want_call_align = false;

    while (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_COMMA) { (*pos)++; continue; }
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[*pos].loc, "unexpected %s in 'frame' header",
                       token_kind_name(toks[*pos].kind));
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return false;
        }
        const char *cl = toks[*pos].text;
        SrcLoc cl_loc = toks[*pos].loc;
        (*pos)++;

        if (ascii_strcasecmp(cl, "save") == 0) {
            for (;;) {
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, cl_loc, "expected register name after 'save' in 'frame'");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    return false;
                }
                const char *rn = toks[*pos].text;
                SrcLoc rloc = toks[*pos].loc;
                if (ascii_strcasecmp(rn, "locals") == 0 || ascii_strcasecmp(rn, "outargs") == 0 ||
                    ascii_strcasecmp(rn, "align") == 0) break;
                int rnum = -1;
                bool is_dreg = false;
                if (ctx->arch == ARCH_AARCH64) {
                    A64Reg ar;
                    if (a64_parse_reg(rn, &ar) && ar.cls == A64_REG_X && ar.num < 31) {
                        rnum = (int)ar.num;
                    } else if (a64_parse_reg(rn, &ar) && ar.cls == A64_REG_D && ar.num < 32) {
                        rnum = (int)ar.num;
                        is_dreg = true;
                    } else {
                        diag_error(&ctx->diags, rloc, "'frame save' requires x0..x30 or d0..d31 (got '%s')", rn);
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                } else {
                    X86Reg xr;
                    if (!x86_parse_reg(rn, &xr) || xr.cls != X86_REG_GP64 || xr.num == 4) {
                        diag_error(&ctx->diags, rloc, "'frame save' requires 64-bit GP register excluding rsp (got '%s')", rn);
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    rnum = xr.num;
                }
                (*pos)++;
                int r_end = rnum;
                if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_DOT_IDENT) {
                    const char *rn2 = toks[*pos + 1].text + 1;
                    bool end_vec = false;
                    if (!parse_contract_reg_num(ctx->arch, rn2, &r_end, &end_vec) ||
                        end_vec != is_dreg || r_end < rnum ||
                        (ctx->arch == ARCH_X86 && r_end == 4)) {
                        diag_error(&ctx->diags, toks[*pos + 1].loc, "invalid register range in 'frame save'");
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    *pos += 2;
                }
                for (int r = rnum; r <= r_end; r++) {
                    uint32_t *seen_p = is_dreg ? &seen_save_d : &seen_save;
                    if (*seen_p & (1u << r)) {
                        diag_error(&ctx->diags, rloc, "duplicate register in 'frame save'");
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    *seen_p |= (1u << r);
                    if (is_dreg) {
                        if (fr.n_saved_d >= 32) {
                            diag_error(&ctx->diags, rloc, "too many registers in 'frame save'");
                            skip_to_eol(toks, ntoks, pos);
                            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                            return false;
                        }
                        fr.save_dregs[fr.n_saved_d++] = r;
                    } else {
                        if (fr.n_saved >= 32) {
                            diag_error(&ctx->diags, rloc, "too many registers in 'frame save'");
                            skip_to_eol(toks, ntoks, pos);
                            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                            return false;
                        }
                        fr.save_regs[fr.n_saved++] = r;
                    }
                }
                if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                    if (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_IDENT &&
                        (ascii_strcasecmp(toks[*pos + 1].text, "locals") == 0 ||
                         ascii_strcasecmp(toks[*pos + 1].text, "outargs") == 0 ||
                         ascii_strcasecmp(toks[*pos + 1].text, "align") == 0)) {
                        (*pos)++;
                        break;
                    }
                    (*pos)++;
                    continue;
                }
                break;
            }
        } else if (ascii_strcasecmp(cl, "locals") == 0) {
            if (*pos >= ntoks || toks[*pos].kind != TOK_LPAREN) {
                diag_error(&ctx->diags, cl_loc, "expected '(' after 'locals' in 'frame'");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                return false;
            }
            (*pos)++;
            while (*pos < ntoks && toks[*pos].kind != TOK_RPAREN && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) {
                if (toks[*pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, toks[*pos].loc, "expected local name in 'frame locals(...)'");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    return false;
                }
                const char *lname = toks[*pos].text;
                SrcLoc lloc = toks[*pos].loc;
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_COLON) {
                    diag_error(&ctx->diags, lloc, "expected ':' after local name '%s'", lname);
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    return false;
                }
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, lloc, "expected type after '%s:'", lname);
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    return false;
                }
                const char *tn = toks[*pos].text;
                SrcLoc tloc = toks[*pos].loc;
                (*pos)++;
                uint64_t elem_sz = 0;
                if (strcmp(tn, "u8") == 0 || strcmp(tn, "i8") == 0) elem_sz = 1;
                else if (strcmp(tn, "u16") == 0 || strcmp(tn, "i16") == 0) elem_sz = 2;
                else if (strcmp(tn, "u32") == 0 || strcmp(tn, "i32") == 0 || strcmp(tn, "f32") == 0) elem_sz = 4;
                else if (strcmp(tn, "u64") == 0 || strcmp(tn, "i64") == 0 || strcmp(tn, "f64") == 0) elem_sz = 8;
                else {
                    int tmod = mod_idx;
                    char sz_name[256];
                    if (*pos + 1 < ntoks && toks[*pos].kind == TOK_DOT && toks[*pos + 1].kind == TOK_IDENT) {
                        tmod = find_module_by_name(ctx, tn);
                        snprintf(sz_name, sizeof(sz_name), "%s.SIZE", toks[*pos + 1].text);
                        *pos += 2;
                    } else {
                        snprintf(sz_name, sizeof(sz_name), "%s.SIZE", tn);
                    }
                    int sid = (tmod >= 0) ? find_ordinary_sym(ctx, tmod, sz_name) : -1;
                    if (sid < 0 || ctx->syms[sid].kind != SYM_CONST) {
                        diag_error(&ctx->diags, tloc, "unknown type '%s' in 'frame locals'", tn);
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    I128 sv;
                    if (!eval_layout_int(ctx, ctx->syms[sid].const_expr, tmod, -1, &sv) ||
                        i128_is_neg(sv) || !i128_fits_u64(sv)) {
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    elem_sz = i128_to_u64(sv);
                }
                uint64_t count = 1;
                if (*pos < ntoks && toks[*pos].kind == TOK_LBRACKET) {
                    (*pos)++;
                    Expr *ce = expr_parse(toks, ntoks, pos, &ctx->diags);
                    if (!ce) { skip_to_eol(toks, ntoks, pos); if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++; return false; }
                    I128 cv;
                    if (!eval_layout_int(ctx, ce, mod_idx, cur_scope, &cv) || i128_is_neg(cv) || !i128_fits_u64(cv)) {
                        diag_error(&ctx->diags, ce->loc, "invalid array length in 'frame locals'");
                        expr_free(ce);
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    count = i128_to_u64(cv);
                    expr_free(ce);
                    if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
                        diag_error(&ctx->diags, tloc, "expected ']' in 'frame locals'");
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        return false;
                    }
                    (*pos)++;
                }
                add_frame_const(ctx, fr.frame_id, lname, fr.locals_size);
                fr.locals_size += elem_sz * count;
                if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) (*pos)++;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_RPAREN) {
                diag_error(&ctx->diags, cl_loc, "expected ')' to close 'frame locals(...)'");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                return false;
            }
            (*pos)++;
        } else if (ascii_strcasecmp(cl, "outargs") == 0) {
            Expr *oe = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (!oe) { skip_to_eol(toks, ntoks, pos); if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++; return false; }
            I128 ov;
            if (!eval_layout_int(ctx, oe, mod_idx, cur_scope, &ov) || i128_is_neg(ov) || !i128_fits_u64(ov)) {
                diag_error(&ctx->diags, oe->loc, "'frame outargs' requires a nonnegative integer size");
                expr_free(oe);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                return false;
            }
            uint64_t raw_oa = i128_to_u64(ov);
            expr_free(oe);
            fr.outargs_size = (raw_oa + 7u) & ~7u;
        } else if (ascii_strcasecmp(cl, "align") == 0) {
            Expr *ae = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (!ae) { skip_to_eol(toks, ntoks, pos); if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++; return false; }
            I128 av;
            if (!eval_layout_int(ctx, ae, mod_idx, cur_scope, &av) || !i128_eq(av, i128_from_i64(16))) {
                diag_error(&ctx->diags, ae->loc, "'frame align' currently supports 'align 16'");
                expr_free(ae);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                return false;
            }
            expr_free(ae);
            want_call_align = true;
        } else {
            diag_error(&ctx->diags, cl_loc, "unknown clause '%s' in 'frame' (expected save, outargs, locals, or align)", cl);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            return false;
        }
    }
    expect_eol(toks, ntoks, pos, &ctx->diags);

    /* Shift any registered local offsets up above outargs (clause-order independent). */
    if (fr.outargs_size > 0) {
        for (size_t i = 0; i < ctx->frame_const_len; i++) {
            if (ctx->frame_consts[i].frame_id == fr.frame_id) {
                ctx->frame_consts[i].val += fr.outargs_size;
            }
        }
    }

    uint64_t body_size = fr.outargs_size + fr.locals_size;
    if (ctx->arch == ARCH_AARCH64) {
        fr.save_base = (body_size + 7u) & ~7u;
        fr.dsave_base = fr.save_base + (uint64_t)fr.n_saved * 8u;
        uint64_t raw_sz = fr.dsave_base + (uint64_t)fr.n_saved_d * 8u;
        if ((fr.n_saved + fr.n_saved_d) > 0 && raw_sz > 504u) {
            /* Automatic split frame: save regs in upper save_area, then sub sp for body */
            fr.save_base = 0;
            fr.dsave_base = (uint64_t)fr.n_saved * 8u;
            uint64_t raw_save = (uint64_t)(fr.n_saved + fr.n_saved_d) * 8u;
            fr.save_area = (raw_save + 15u) & ~15u;
            fr.split_sub = (body_size + 15u) & ~15u;
            fr.frame_size = fr.save_area + fr.split_sub;
            if (!a64_valid_addsub_imm(fr.split_sub) || !a64_valid_addsub_imm(fr.save_area)) {
                diag_error(&ctx->diags, kw_loc, "AArch64 'frame' size %llu exceeds single-instruction addressing range",
                           (unsigned long long)fr.frame_size);
                return false;
            }
            fr.a64_preindex = (fr.n_saved >= 2 && fr.save_area <= 504u);
        } else {
            fr.frame_size = (raw_sz + 15u) & ~15u;
            fr.save_area = fr.frame_size;
            fr.split_sub = 0;
            if (!a64_valid_addsub_imm(fr.frame_size)) {
                diag_error(&ctx->diags, kw_loc, "AArch64 'frame' size %llu exceeds single-instruction addressing range",
                           (unsigned long long)fr.frame_size);
                return false;
            }
            fr.a64_preindex = (body_size == 0 && fr.n_saved >= 2 && fr.frame_size <= 504u);
        }
    } else {
        uint64_t sub_b = (body_size > 0) ? ((body_size + 15u) & ~15u) : 0;
        if (want_call_align) {
            /* SysV AMD64: entry rsp % 16 == 8; align body rsp % 16 == 0 => (n_saved*8 + sub_b) % 16 == 8 */
            if (((uint64_t)fr.n_saved * 8u + sub_b) % 16u != 8u) {
                sub_b += 8u;
            }
        }
        fr.frame_size = sub_b;
    }

    add_frame_const(ctx, fr.frame_id, "SIZE", fr.frame_size);
    add_frame_const(ctx, fr.frame_id, "LOCALS", fr.locals_size);
    add_frame_const(ctx, fr.frame_id, "OUTARGS", fr.outargs_size);

    fr.active = true;
    *out_fr = fr;
    ctx->active_frame_id = fr.frame_id;
    emit_frame_prologue(ctx, mod_idx, cur_scope, cur_bits, &fr, kw_loc);
    return true;
}

static bool parse_file_tokens(AsmContext *ctx, int mod_idx, int inherited_bits,
                              bool is_root, bool is_import, const TokenList *tl) {
    const Token *toks = tl->items;
    size_t ntoks = tl->len;
    size_t pos = 0;

    int cur_bits = inherited_bits;
    int cur_scope = -1; /* own label scope; no ordinary label yet */
    int prev_nonlocal_lbl = -1; /* immediately preceding non-local label for shader emit meta */
    size_t start_errs = ctx->diags.len;
    CondFrame conds[64];
    size_t cond_len = 0;
    int skip_end_depth = 0;
    int cur_region = -1;
    size_t region_cond_depth = 0;
    SrcLoc region_open_loc = { NULL, 0, 0 };
    ActiveFrame cur_frame;
    memset(&cur_frame, 0, sizeof(cur_frame));

    while (pos < ntoks && toks[pos].kind != TOK_EOF) {
        if (toks[pos].kind == TOK_NEWLINE) {
            pos++;
            continue;
        }

        bool active = (cond_len == 0) || conds[cond_len - 1].cur_active;
        if (!active) {
            if (toks[pos].kind == TOK_IDENT) {
                const char *sw = toks[pos].text;
                SrcLoc sloc = toks[pos].loc;
                bool sw_next_eq_or_colon = (pos + 1 < ntoks &&
                    (toks[pos + 1].kind == TOK_EQ || toks[pos + 1].kind == TOK_COLON));
                bool sw_next_eol = (pos + 1 >= ntoks || toks[pos + 1].kind == TOK_NEWLINE || toks[pos + 1].kind == TOK_EOF);
                if (sw_next_eq_or_colon) {
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                if (skip_end_depth > 0) {
                    if (ascii_strcasecmp(sw, "if_arch") == 0 || ascii_strcasecmp(sw, "if_const") == 0 ||
                        is_end_closed_opener(sw, toks, ntoks, pos)) {
                        skip_end_depth++;
                    } else if (strcmp(sw, "end") == 0 && sw_next_eol) {
                        skip_end_depth--;
                    }
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                if (ascii_strcasecmp(sw, "if_arch") == 0 || ascii_strcasecmp(sw, "if_const") == 0) {
                    if (cond_len < 64) {
                        conds[cond_len++] = (CondFrame){
                            .parent_active = false, .any_taken = true, .cur_active = false,
                            .has_else = false, .open_loc = sloc,
                        };
                    }
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                if (ascii_strcasecmp(sw, "elseif_arch") == 0 || ascii_strcasecmp(sw, "elseif_const") == 0) {
                    CondFrame *top = &conds[cond_len - 1];
                    bool is_arch = (ascii_strcasecmp(sw, "elseif_arch") == 0);
                    pos++;
                    if (top->has_else) {
                        diag_error(&ctx->diags, sloc, "'%s' after 'else'", sw);
                        skip_to_eol(toks, ntoks, &pos);
                        if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                        continue;
                    }
                    if (top->parent_active && !top->any_taken) {
                        bool val = false;
                        if (is_arch) {
                            if (pos < ntoks && toks[pos].kind == TOK_IDENT) {
                                eval_arch_cond(ctx, cur_bits, toks[pos].text, toks[pos].loc, &val);
                                pos++;
                            } else {
                                diag_error(&ctx->diags, sloc, "expected target name after 'elseif_arch'");
                            }
                        } else {
                            eval_const_cond(ctx, mod_idx, cur_scope, toks, ntoks, &pos, &val);
                        }
                        expect_eol(toks, ntoks, &pos, &ctx->diags);
                        top->cur_active = val;
                        if (val) top->any_taken = true;
                    } else {
                        skip_to_eol(toks, ntoks, &pos);
                        if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    }
                    continue;
                }
                if (strcmp(sw, "else") == 0 && sw_next_eol) {
                    CondFrame *top = &conds[cond_len - 1];
                    pos++;
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    if (top->has_else) {
                        diag_error(&ctx->diags, sloc, "duplicate 'else' in conditional block");
                        continue;
                    }
                    top->has_else = true;
                    top->cur_active = top->parent_active && !top->any_taken;
                    top->any_taken = true;
                    continue;
                }
                if (strcmp(sw, "end") == 0 && sw_next_eol) {
                    prev_nonlocal_lbl = -1;
                    pos++;
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    cond_len--;
                    continue;
                }
                if (is_end_closed_opener(sw, toks, ntoks, pos)) {
                    skip_end_depth++;
                }
            }
            skip_to_eol(toks, ntoks, &pos);
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
            continue;
        }

        /* Active top-level conditional directives (before label scanning) */
        if (toks[pos].kind == TOK_IDENT) {
            const char *cw = toks[pos].text;
            SrcLoc cloc = toks[pos].loc;
            bool c_next_eol = (pos + 1 >= ntoks || toks[pos + 1].kind == TOK_NEWLINE || toks[pos + 1].kind == TOK_EOF);
            if (ascii_strcasecmp(cw, "if_arch") == 0 || ascii_strcasecmp(cw, "if_const") == 0) {
                prev_nonlocal_lbl = -1;
                bool is_arch = (ascii_strcasecmp(cw, "if_arch") == 0);
                pos++;
                bool val = false;
                if (is_arch) {
                    if (pos < ntoks && toks[pos].kind == TOK_IDENT) {
                        eval_arch_cond(ctx, cur_bits, toks[pos].text, toks[pos].loc, &val);
                        pos++;
                    } else {
                        diag_error(&ctx->diags, cloc, "expected target name after 'if_arch'");
                    }
                } else {
                    eval_const_cond(ctx, mod_idx, cur_scope, toks, ntoks, &pos, &val);
                }
                expect_eol(toks, ntoks, &pos, &ctx->diags);
                if (cond_len < 64) {
                    conds[cond_len++] = (CondFrame){
                        .parent_active = true, .any_taken = val, .cur_active = val,
                        .has_else = false, .open_loc = cloc,
                    };
                }
                continue;
            }
            if (ascii_strcasecmp(cw, "elseif_arch") == 0 || ascii_strcasecmp(cw, "elseif_const") == 0) {
                prev_nonlocal_lbl = -1;
                pos++;
                if (cond_len == 0 || (cur_region >= 0 && cond_len == region_cond_depth) || conds[cond_len - 1].has_else) {
                    diag_error(&ctx->diags, cloc, "'%s' without matching open conditional", cw);
                } else {
                    conds[cond_len - 1].cur_active = false;
                }
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (strcmp(cw, "else") == 0 && c_next_eol) {
                prev_nonlocal_lbl = -1;
                pos++;
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                if (cond_len == 0 || (cur_region >= 0 && cond_len == region_cond_depth) || conds[cond_len - 1].has_else) {
                    diag_error(&ctx->diags, cloc, "'else' without matching open conditional");
                } else {
                    conds[cond_len - 1].has_else = true;
                    conds[cond_len - 1].cur_active = false;
                }
                continue;
            }
            if (strcmp(cw, "end") == 0 && c_next_eol) {
                prev_nonlocal_lbl = -1;
                pos++;
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                if (cur_frame.active && cond_len == cur_frame.cond_depth) {
                    emit_frame_epilogue(ctx, mod_idx, cur_scope, cur_bits, &cur_frame, cloc);
                    cur_frame.active = false;
                    ctx->active_frame_id = 0;
                } else if (cur_region >= 0 && cond_len == region_cond_depth) {
                    cur_region = -1;
                    ctx->active_region_idx = -1;
                    cur_scope = -1;
                } else if (cond_len == 0) {
                    diag_error(&ctx->diags, cloc, "'end' without matching open conditional, region, or frame block");
                } else {
                    cond_len--;
                }
                continue;
            }
        }

        bool forbid_placed = (is_import && cur_region < 0) ||
                             (ctx->output_format == FMT_ELF64_OBJ && cur_region < 0);
        bool in_nobits = (cur_region >= 0 && (ctx->regions[cur_region].attrs & REG_ATTR_NOBITS) != 0);
        bool in_address = (cur_region >= 0 && (ctx->regions[cur_region].attrs & REG_ATTR_ADDRESS) != 0);
        const char *forbid_ctx = (ctx->output_format == FMT_ELF64_OBJ && !is_import)
                                     ? "in '--format elf64-obj'"
                                     : "in an imported module";

        /* Leading labels: zero or more `name:` or `.local:` on this line */
        while (pos + 1 < ntoks &&
               (toks[pos].kind == TOK_IDENT || toks[pos].kind == TOK_DOT_IDENT) &&
               toks[pos + 1].kind == TOK_COLON) {
            const Token *lt = &toks[pos];
            pos += 2;
            if (forbid_placed) {
                diag_error(&ctx->diags, lt->loc,
                           "label '%s' is not allowed outside a 'region' %s",
                           lt->text, forbid_ctx);
                continue;
            }

            if (lt->kind == TOK_IDENT) {
                if (is_reserved_name(ctx->arch, lt->text)) {
                    diag_error(&ctx->diags, lt->loc,
                               "'%s' is a reserved register or directive name and cannot be used as a label",
                               lt->text);
                    continue;
                }
                if (find_ordinary_sym(ctx, mod_idx, lt->text) >= 0) {
                    diag_error(&ctx->diags, lt->loc,
                               "duplicate definition of '%s' in module '%s'",
                               lt->text, ctx->modules[mod_idx].mod_name);
                    continue;
                }
                int sid = add_symbol(ctx, (Symbol){
                    .kind = SYM_LABEL,
                    .name = xstrdup(lt->text),
                    .module_idx = mod_idx,
                    .parent_sym_idx = -1,
                    .loc = lt->loc,
                    .parse_order = ctx->next_parse_order++,
                });
                cur_scope = sid;
                prev_nonlocal_lbl = sid;
                if (ctx->active_region_idx < 0) ctx->org_blocked = true;
                add_stmt(ctx, (Stmt){
                    .kind = STMT_LABEL,
                    .loc = lt->loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                    .sym_idx = sid,
                });
            } else {
                /* TOK_DOT_IDENT */
                if (cur_scope < 0) {
                    diag_error(&ctx->diags, lt->loc,
                               "local label '%s' before first ordinary label", lt->text);
                    continue;
                }
                if (find_local_sym(ctx, cur_scope, lt->text) >= 0) {
                    diag_error(&ctx->diags, lt->loc,
                               "duplicate local label '%s' in scope of '%s'",
                               lt->text, ctx->syms[cur_scope].name);
                    continue;
                }
                int sid = add_symbol(ctx, (Symbol){
                    .kind = SYM_LOCAL_LABEL,
                    .name = xstrdup(lt->text),
                    .module_idx = mod_idx,
                    .parent_sym_idx = cur_scope,
                    .loc = lt->loc,
                    .parse_order = ctx->next_parse_order++,
                });
                if (ctx->active_region_idx < 0) ctx->org_blocked = true;
                add_stmt(ctx, (Stmt){
                    .kind = STMT_LABEL,
                    .loc = lt->loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                    .sym_idx = sid,
                });
            }
        }

        /* End of line after labels only? */
        if (pos >= ntoks || toks[pos].kind == TOK_NEWLINE || toks[pos].kind == TOK_EOF) {
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
            continue;
        }

        int stmt_prev_lbl = prev_nonlocal_lbl;
        prev_nonlocal_lbl = -1;

        /* Constant definition: NAME = expr */
        if (pos + 1 < ntoks && toks[pos].kind == TOK_IDENT && toks[pos + 1].kind == TOK_EQ) {
            const Token *nt = &toks[pos];
            pos += 2;
            if (is_reserved_name(ctx->arch, nt->text)) {
                diag_error(&ctx->diags, nt->loc,
                           "'%s' is a reserved register or directive name and cannot be used as a constant",
                           nt->text);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (find_ordinary_sym(ctx, mod_idx, nt->text) >= 0) {
                diag_error(&ctx->diags, nt->loc,
                           "duplicate definition of '%s' in module '%s'",
                           nt->text, ctx->modules[mod_idx].mod_name);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            Expr *e = expr_parse(toks, ntoks, &pos, &ctx->diags);
            if (!e) {
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            int anchor_idx = -1;
            if (!forbid_placed) {
                anchor_idx = add_stmt(ctx, (Stmt){
                    .kind = STMT_CONST_ANCHOR,
                    .loc = nt->loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                });
            }
            int sid = add_symbol(ctx, (Symbol){
                .kind = SYM_CONST,
                .name = xstrdup(nt->text),
                .module_idx = mod_idx,
                .parent_sym_idx = cur_scope,
                .loc = nt->loc,
                .parse_order = ctx->next_parse_order++,
                .const_expr = e,
                .const_stmt_idx = anchor_idx,
            });
            if (anchor_idx >= 0) {
                asm_stmt_at(ctx, (size_t)anchor_idx)->sym_idx = sid;
            }
            continue;
        }

        /* Must begin with an identifier (directive or instruction) */
        if (toks[pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[pos].loc, "unexpected %s at start of statement",
                       token_kind_name(toks[pos].kind));
            skip_to_eol(toks, ntoks, &pos);
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
            continue;
        }

        const char *kw = toks[pos].text;
        SrcLoc kw_loc = toks[pos].loc;

        /* Directives */
        if (ascii_strcasecmp(kw, "bits") == 0) {
            pos++;
            Expr *e = expr_parse(toks, ntoks, &pos, &ctx->diags);
            if (e) {
                I128 v;
                if (eval_layout_int(ctx, e, mod_idx, cur_scope, &v)) {
                    if (ctx->arch == ARCH_AARCH64) {
                        if (i128_eq(v, i128_from_i64(64))) {
                            cur_bits = 64;
                        } else {
                            char buf[64];
                            i128_format(v, buf, sizeof(buf));
                            diag_error(&ctx->diags, e->loc,
                                       "aarch64 only supports 'bits 64' (got %s)", buf);
                        }
                    } else if (i128_eq(v, i128_from_i64(16)) ||
                               i128_eq(v, i128_from_i64(32)) ||
                               i128_eq(v, i128_from_i64(64))) {
                        cur_bits = (int)i128_to_i64(v);
                    } else {
                        char buf[64];
                        i128_format(v, buf, sizeof(buf));
                        diag_error(&ctx->diags, e->loc,
                                   "invalid bits mode %s (expected 16, 32, or 64)", buf);
                    }
                }
                expr_free(e);
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            continue;
        }

        if (ascii_strcasecmp(kw, "org") == 0) {
            pos++;
            Expr *e = expr_parse(toks, ntoks, &pos, &ctx->diags);
            if (ctx->output_format == FMT_ELF64_OBJ) {
                diag_error(&ctx->diags, kw_loc, "'org' is not allowed in '--format elf64-obj' relocatable output");
            } else if (!is_root) {
                diag_error(&ctx->diags, kw_loc, "'org' is only allowed in the root file");
            } else if (ctx->has_org) {
                diag_error(&ctx->diags, kw_loc, "'org' is allowed only once");
            } else if (ctx->org_blocked) {
                diag_error(&ctx->diags, kw_loc,
                           "'org' must appear before the first label, included file, or emitted byte");
            } else if (e) {
                I128 v;
                if (eval_layout_int(ctx, e, mod_idx, cur_scope, &v)) {
                    if (!i128_fits_u64(v)) {
                        char buf[64];
                        i128_format(v, buf, sizeof(buf));
                        diag_error(&ctx->diags, e->loc,
                                   "'org' address %s out of 64-bit unsigned range [0, 0xffffffffffffffff]",
                                   buf);
                    } else {
                        ctx->org = i128_to_u64(v);
                        ctx->has_org = true;
                    }
                }
            }
            expr_free(e);
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            continue;
        }

        if (ascii_strcasecmp(kw, "byte") == 0 ||
            ascii_strcasecmp(kw, "cstr") == 0 ||
            ascii_strcasecmp(kw, "word") == 0 ||
            ascii_strcasecmp(kw, "dword") == 0 ||
            ascii_strcasecmp(kw, "qword") == 0) {
            bool is_cstr = (ascii_strcasecmp(kw, "cstr") == 0);
            int dw = (ascii_strcasecmp(kw, "byte") == 0 || is_cstr) ? 1 :
                     (ascii_strcasecmp(kw, "word") == 0) ? 2 :
                     (ascii_strcasecmp(kw, "dword") == 0) ? 4 : 8;
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'%s' is not allowed outside a 'region' %s", kw, forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (in_nobits || in_address) {
                diag_error(&ctx->diags, kw_loc,
                           "initialized data ('%s') is not allowed inside an address or nobits region (use 'reserve')",
                           kw);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            parse_data_directive(ctx, mod_idx, cur_scope, cur_bits, dw, is_cstr, kw_loc, toks, ntoks, &pos);
            continue;
        }

        if (ascii_strcasecmp(kw, "f32") == 0 || ascii_strcasecmp(kw, "f64") == 0) {
            int dw = (ascii_strcasecmp(kw, "f32") == 0) ? 4 : 8;
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'%s' is not allowed outside a 'region' %s", kw, forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (in_nobits || in_address) {
                diag_error(&ctx->diags, kw_loc,
                           "initialized data ('%s') is not allowed inside an address or nobits region", kw);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            parse_float_data_directive(ctx, mod_idx, cur_scope, cur_bits, dw, kw_loc, toks, ntoks, &pos);
            continue;
        }

        if (ascii_strcasecmp(kw, "reserve") == 0) {
            pos++;
            bool valid_region = cur_region >= 0 &&
                ((ctx->regions[cur_region].attrs & (REG_ATTR_NOBITS | REG_ATTR_ADDRESS)) != 0);
            if (!valid_region) {
                diag_error(&ctx->diags, kw_loc,
                           "'reserve' requires an address or nobits region");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            uint64_t size = 0, align = 1;
            bool ok = eval_type_size(ctx, mod_idx, toks, ntoks, &pos, &size, &align);
            if (ok && pos < ntoks && toks[pos].kind == TOK_COMMA) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT ||
                    ascii_strcasecmp(toks[pos].text, "align") != 0 ||
                    pos + 1 >= ntoks || toks[pos + 1].kind != TOK_EQ) {
                    diag_error(&ctx->diags, kw_loc,
                               "expected 'align=N' after ',' in 'reserve'");
                    ok = false;
                } else {
                    pos += 2;
                    Expr *ae = expr_parse(toks, ntoks, &pos, &ctx->diags);
                    I128 av;
                    if (!ae || !eval_layout_int(ctx, ae, mod_idx, cur_scope, &av) ||
                        i128_is_neg(av) || !i128_fits_u64(av)) {
                        ok = false;
                    } else {
                        align = i128_to_u64(av);
                        if (align == 0 || (align & (align - 1)) != 0) {
                            diag_error(&ctx->diags, ae ? ae->loc : kw_loc,
                                       "reserve alignment must be a positive power of two");
                            ok = false;
                        }
                    }
                    expr_free(ae);
                }
            }
            if (!expect_eol(toks, ntoks, &pos, &ctx->diags)) ok = false;
            if (ok) {
                add_stmt(ctx, (Stmt){
                    .kind = STMT_RESERVE,
                    .loc = kw_loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                    .layout_arg = size,
                    .reserve_align = align,
                });
            }
            continue;
        }

        if (ascii_strcasecmp(kw, "fill") == 0 ||
            ascii_strcasecmp(kw, "align") == 0 ||
            ascii_strcasecmp(kw, "padto") == 0) {
            StmtKind sk = (ascii_strcasecmp(kw, "fill") == 0) ? STMT_FILL :
                          (ascii_strcasecmp(kw, "align") == 0) ? STMT_ALIGN : STMT_PADTO;
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'%s' is not allowed outside a 'region' %s", kw, forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (in_address) {
                diag_error(&ctx->diags, kw_loc,
                           "'%s' is not meaningful in an address region (use reserve alignment)", kw);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            Expr *e1 = expr_parse(toks, ntoks, &pos, &ctx->diags);
            Expr *e2 = NULL;
            if (e1 && pos < ntoks && toks[pos].kind == TOK_COMMA) {
                pos++;
                e2 = expr_parse(toks, ntoks, &pos, &ctx->diags);
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);

            bool ok = (e1 != NULL);
            I128 v1 = i128_from_i64(0), v2 = i128_from_i64(0);
            if (ok) ok = eval_layout_int(ctx, e1, mod_idx, cur_scope, &v1);
            if (ok && e2) ok = eval_layout_int(ctx, e2, mod_idx, cur_scope, &v2);

            if (ok) {
                if (i128_is_neg(v1) || !i128_fits_u64(v1)) {
                    char buf[64];
                    i128_format(v1, buf, sizeof(buf));
                    diag_error(&ctx->diags, e1->loc, "'%s' argument %s must be nonnegative", kw, buf);
                    ok = false;
                }
                if (ok && sk == STMT_ALIGN) {
                    uint64_t b = i128_to_u64(v1);
                    if (b == 0 || (b & (b - 1)) != 0) {
                        diag_error(&ctx->diags, e1->loc,
                                   "'align' boundary %llu must be a positive power of two",
                                   (unsigned long long)b);
                        ok = false;
                    }
                }
                if (ok && e2 && !i128_fits_data_width(v2, 8)) {
                    char buf[64];
                    i128_format(v2, buf, sizeof(buf));
                    diag_error(&ctx->diags, e2->loc,
                               "'%s' fill value %s out of byte range [-128, 255]", kw, buf);
                    ok = false;
                }
                if (ok && in_nobits && e2 && !i128_is_zero(v2)) {
                    diag_error(&ctx->diags, e2->loc,
                               "non-zero fill byte is not allowed inside a 'nobits' region");
                    ok = false;
                }
            }
            if (ok) {
                if (ctx->active_region_idx < 0) ctx->org_blocked = true;
                add_stmt(ctx, (Stmt){
                    .kind = sk,
                    .loc = kw_loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                    .layout_arg = i128_to_u64(v1),
                    .fill_byte = (uint8_t)(i128_to_u64(v2) & 0xffu),
                });
            }
            expr_free(e1);
            expr_free(e2);
            continue;
        }

        if (ascii_strcasecmp(kw, "import") == 0) {
            pos++;
            if (cur_region >= 0) {
                diag_error(&ctx->diags, kw_loc, "'import' is not allowed inside a 'region' block");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (pos >= ntoks || toks[pos].kind != TOK_STRING) {
                diag_error(&ctx->diags, kw_loc, "'import' expects a quoted file path");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            char *rel = xstrndup(toks[pos].text, toks[pos].text_len);
            SrcLoc str_loc = toks[pos].loc;
            pos++;
            char *alias = NULL;
            if (pos < ntoks && toks[pos].kind == TOK_IDENT && ascii_strcasecmp(toks[pos].text, "as") == 0) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected module alias identifier after 'as'");
                    free(rel);
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                alias = xstrdup(toks[pos].text);
                pos++;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);

            char *full = resolve_include_path(ctx, ctx->modules[mod_idx].path, rel);
            parse_include_file_ex(ctx, full, alias, true, true, str_loc, cur_bits, false);
            free(full);
            free(alias);
            free(rel);
            continue;
        }

        if (ascii_strcasecmp(kw, "export") == 0) {
            pos++;
            if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                diag_error(&ctx->diags, kw_loc, "expected symbol name after 'export'");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            const char *sname = toks[pos].text;
            SrcLoc sloc = toks[pos].loc;
            pos++;
            SymBind bind = SYM_BIND_GLOBAL;
            SymVis vis = SYM_VIS_DEFAULT;
            SymType stype = SYM_TYPE_NOTYPE;
            bool has_type = false;
            bool attr_ok = true;
            while (pos < ntoks && toks[pos].kind == TOK_COMMA) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected attribute after ',' in 'export %s'", sname);
                    attr_ok = false;
                    break;
                }
                const char *at = toks[pos].text;
                SrcLoc aloc = toks[pos].loc;
                pos++;
                if (ascii_strcasecmp(at, "function") == 0) {
                    if (has_type && stype != SYM_TYPE_FUNC) {
                        diag_error(&ctx->diags, aloc, "conflicting symbol type in 'export %s'", sname);
                        attr_ok = false;
                        break;
                    }
                    stype = SYM_TYPE_FUNC;
                    has_type = true;
                } else if (ascii_strcasecmp(at, "object") == 0) {
                    if (has_type && stype != SYM_TYPE_OBJECT) {
                        diag_error(&ctx->diags, aloc, "conflicting symbol type in 'export %s'", sname);
                        attr_ok = false;
                        break;
                    }
                    stype = SYM_TYPE_OBJECT;
                    has_type = true;
                } else if (ascii_strcasecmp(at, "weak") == 0) {
                    bind = SYM_BIND_WEAK;
                } else if (ascii_strcasecmp(at, "hidden") == 0) {
                    vis = SYM_VIS_HIDDEN;
                } else {
                    diag_error(&ctx->diags, aloc,
                               "unknown attribute '%s' in 'export' (expected function, object, weak, or hidden)", at);
                    attr_ok = false;
                    break;
                }
            }
            if (!attr_ok) {
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            if (ctx->output_format != FMT_ELF64_OBJ) {
                diag_error(&ctx->diags, kw_loc,
                           "'export' cannot be represented in flat-binary ('raw') output (use '--format elf64-obj')");
                continue;
            }
            if (ctx->export_len == ctx->export_cap) {
                ctx->export_cap = ctx->export_cap ? ctx->export_cap * 2 : 16;
                ctx->exports = xrealloc(ctx->exports, ctx->export_cap * sizeof(ExportDecl));
            }
            ctx->exports[ctx->export_len++] = (ExportDecl){
                .module_idx = mod_idx,
                .name = xstrdup(sname),
                .bind = bind,
                .vis = vis,
                .sym_type = stype,
                .has_explicit_type = has_type,
                .loc = sloc,
            };
            continue;
        }

        if (ascii_strcasecmp(kw, "extern") == 0) {
            pos++;
            if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                diag_error(&ctx->diags, kw_loc, "expected symbol name after 'extern'");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            const char *sname = toks[pos].text;
            SrcLoc sloc = toks[pos].loc;
            pos++;
            if (is_reserved_name(ctx->arch, sname)) {
                diag_error(&ctx->diags, sloc, "'%s' is a reserved name and cannot be declared 'extern'", sname);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            SymBind bind = SYM_BIND_GLOBAL;
            SymType stype = SYM_TYPE_NOTYPE;
            bool has_type = false;
            bool attr_ok = true;
            while (pos < ntoks && toks[pos].kind == TOK_COMMA) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected attribute after ',' in 'extern %s'", sname);
                    attr_ok = false;
                    break;
                }
                const char *at = toks[pos].text;
                SrcLoc aloc = toks[pos].loc;
                pos++;
                if (ascii_strcasecmp(at, "function") == 0) {
                    if (has_type && stype != SYM_TYPE_FUNC) {
                        diag_error(&ctx->diags, aloc, "conflicting symbol type in 'extern %s'", sname);
                        attr_ok = false;
                        break;
                    }
                    stype = SYM_TYPE_FUNC;
                    has_type = true;
                } else if (ascii_strcasecmp(at, "object") == 0) {
                    if (has_type && stype != SYM_TYPE_OBJECT) {
                        diag_error(&ctx->diags, aloc, "conflicting symbol type in 'extern %s'", sname);
                        attr_ok = false;
                        break;
                    }
                    stype = SYM_TYPE_OBJECT;
                    has_type = true;
                } else if (ascii_strcasecmp(at, "weak") == 0) {
                    bind = SYM_BIND_WEAK;
                } else {
                    diag_error(&ctx->diags, aloc,
                               "unknown attribute '%s' in 'extern' (expected function, object, or weak)", at);
                    attr_ok = false;
                    break;
                }
            }
            if (!attr_ok) {
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            if (ctx->output_format != FMT_ELF64_OBJ) {
                diag_error(&ctx->diags, kw_loc,
                           "'extern' cannot be represented in flat-binary ('raw') output (use '--format elf64-obj')");
                continue;
            }
            int existing = find_ordinary_sym(ctx, mod_idx, sname);
            if (existing >= 0) {
                Symbol *es = &ctx->syms[existing];
                if (es->kind != SYM_EXTERN) {
                    diag_error(&ctx->diags, sloc,
                               "conflicting 'extern' declaration for already-defined symbol '%s'", sname);
                } else if (es->bind != bind || (has_type && es->has_explicit_type && es->sym_type != stype)) {
                    diag_error(&ctx->diags, sloc,
                               "conflicting attributes in repeated 'extern %s' declaration", sname);
                } else if (has_type && !es->has_explicit_type) {
                    es->sym_type = stype;
                    es->has_explicit_type = true;
                }
                continue;
            }
            int saved_reg = ctx->active_region_idx;
            ctx->active_region_idx = -1;
            add_symbol(ctx, (Symbol){
                .kind = SYM_EXTERN,
                .name = xstrdup(sname),
                .module_idx = mod_idx,
                .parent_sym_idx = -1,
                .loc = sloc,
                .parse_order = ctx->next_parse_order++,
                .bind = bind,
                .vis = SYM_VIS_DEFAULT,
                .sym_type = stype,
                .has_explicit_type = has_type,
            });
            ctx->active_region_idx = saved_reg;
            continue;
        }

        if (ascii_strcasecmp(kw, "shader") == 0) {
            ShaderEvalUd su = { ctx, mod_idx, cur_scope };
            ShaderDecl decl;
            if (shader_parse_decl(toks, ntoks, &pos, mod_idx, shader_eval_cb, &su, &ctx->diags, &decl)) {
                if (find_shader_decl(ctx, mod_idx, decl.name) >= 0) {
                    diag_error(&ctx->diags, decl.loc, "duplicate shader declaration '%s'", decl.name);
                    shader_decl_free(&decl);
                } else {
                    if (ctx->shader_len == ctx->shader_cap) {
                        ctx->shader_cap = ctx->shader_cap ? ctx->shader_cap * 2 : 8;
                        ctx->shaders = xrealloc(ctx->shaders, ctx->shader_cap * sizeof(ShaderDecl));
                    }
                    ctx->shaders[ctx->shader_len++] = decl;
                }
            }
            continue;
        }

        if (ascii_strcasecmp(kw, "region") == 0) {
            pos++;
            if (cur_region >= 0) {
                diag_error(&ctx->diags, kw_loc, "nested 'region' blocks are not allowed");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (pos >= ntoks || (toks[pos].kind != TOK_IDENT && toks[pos].kind != TOK_DOT_IDENT)) {
                diag_error(&ctx->diags, kw_loc, "expected region name after 'region'");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            const char *rname = toks[pos].text;
            SrcLoc rloc = toks[pos].loc;
            bool is_dot = (toks[pos].kind == TOK_DOT_IDENT);
            pos++;
            RegionParam *header_params = NULL;
            size_t header_param_len = 0;
            size_t header_param_cap = 0;
            if (pos < ntoks && toks[pos].kind == TOK_LPAREN) {
                pos++;
                bool closed_params = false;
                while (pos < ntoks && toks[pos].kind != TOK_EOF && toks[pos].kind != TOK_NEWLINE) {
                    if (toks[pos].kind == TOK_RPAREN) {
                        pos++;
                        closed_params = true;
                        break;
                    }
                    if (toks[pos].kind != TOK_IDENT) {
                        diag_error(&ctx->diags, toks[pos].loc, "expected region parameter name");
                        break;
                    }
                    const char *pname = toks[pos].text;
                    SrcLoc ploc = toks[pos].loc;
                    pos++;
                    for (size_t pi = 0; pi < header_param_len; pi++) {
                        if (strcmp(header_params[pi].name, pname) == 0) {
                            diag_error(&ctx->diags, ploc, "duplicate region parameter '%s'", pname);
                            break;
                        }
                    }
                    if (is_reserved_name(ctx->arch, pname)) {
                        diag_error(&ctx->diags, ploc, "reserved name '%s' cannot be a region parameter", pname);
                        break;
                    }
                    Expr *def = NULL;
                    if (pos < ntoks && toks[pos].kind == TOK_EQ) {
                        pos++;
                        def = expr_parse(toks, ntoks, &pos, &ctx->diags);
                        if (!def) break;
                    }
                    if (header_param_len == header_param_cap) {
                        header_param_cap = header_param_cap ? header_param_cap * 2 : 4;
                        header_params = xrealloc(header_params, header_param_cap * sizeof(*header_params));
                    }
                    header_params[header_param_len++] = (RegionParam){
                        .name = xstrdup(pname), .default_expr = def,
                        .arg_module_idx = -1, .arg_scope_idx = -1, .arg_region_idx = -1,
                    };
                    if (pos < ntoks && toks[pos].kind == TOK_COMMA) {
                        pos++;
                        continue;
                    }
                    if (pos < ntoks && toks[pos].kind == TOK_RPAREN) continue;
                    diag_error(&ctx->diags, pos < ntoks ? toks[pos].loc : ploc,
                               "expected ',' or ')' in region parameter list");
                    break;
                }
                if (!closed_params) {
                    diag_error(&ctx->diags, rloc, "unterminated region parameter list for '%s'", rname);
                }
            }
            if (!is_dot && is_reserved_name(ctx->arch, rname)) {
                diag_error(&ctx->diags, rloc, "'%s' is a reserved name and cannot be used as a region name", rname);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            uint32_t rattrs = 0;
            uint32_t rreqs = 0;
            uint64_t ralign = 1;
            bool rhas_attrs = false;
            bool rattr_ok = true;
            Expr *address_expr = NULL;
            while (pos < ntoks && toks[pos].kind == TOK_COMMA) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected region attribute after ',' in 'region %s'", rname);
                    rattr_ok = false;
                    break;
                }
                const char *at = toks[pos].text;
                SrcLoc aloc = toks[pos].loc;
                pos++;
                rhas_attrs = true;
                if (ascii_strcasecmp(at, "alloc") == 0) {
                    rattrs |= REG_ATTR_ALLOC;
                } else if (ascii_strcasecmp(at, "write") == 0) {
                    rattrs |= REG_ATTR_WRITE;
                } else if (ascii_strcasecmp(at, "exec") == 0) {
                    rattrs |= REG_ATTR_EXEC;
                } else if (ascii_strcasecmp(at, "nobits") == 0) {
                    rattrs |= REG_ATTR_NOBITS;
                } else if (ascii_strcasecmp(at, "requires") == 0) {
                    if (pos >= ntoks || toks[pos].kind != TOK_EQ) {
                        diag_error(&ctx->diags, aloc, "expected '=' after 'requires' in 'region %s'", rname);
                        rattr_ok = false;
                        break;
                    }
                    pos++;
                    bool parsed_any = false;
                    while (pos < ntoks && toks[pos].kind == TOK_IDENT) {
                        const char *fn = toks[pos].text;
                        SrcLoc floc = toks[pos].loc;
                        uint32_t fbit = 0;
                        bool arch_ok = true;
                        if (ascii_strcasecmp(fn, "asimd") == 0) {
                            fbit = CPU_FEAT_ASIMD;
                            arch_ok = (ctx->arch == ARCH_AARCH64);
                        } else if (ascii_strcasecmp(fn, "sse2") == 0) {
                            fbit = CPU_FEAT_SSE2;
                            arch_ok = (ctx->arch == ARCH_X86);
                        } else if (ascii_strcasecmp(fn, "sse41") == 0) {
                            fbit = CPU_FEAT_SSE41;
                            arch_ok = (ctx->arch == ARCH_X86);
                        } else if (ascii_strcasecmp(fn, "avx") == 0) {
                            fbit = CPU_FEAT_AVX;
                            arch_ok = (ctx->arch == ARCH_X86);
                        } else if (ascii_strcasecmp(fn, "avx2") == 0) {
                            fbit = CPU_FEAT_AVX2;
                            arch_ok = (ctx->arch == ARCH_X86);
                        } else if (ascii_strcasecmp(fn, "fma3") == 0) {
                            fbit = CPU_FEAT_FMA3;
                            arch_ok = (ctx->arch == ARCH_X86);
                        } else {
                            diag_error(&ctx->diags, floc,
                                       "unknown CPU feature '%s' in 'requires=' (expected asimd, sse2, sse41, avx, avx2, or fma3)", fn);
                            rattr_ok = false;
                            break;
                        }
                        if (!arch_ok) {
                            diag_error(&ctx->diags, floc,
                                       "CPU feature '%s' is not valid for target architecture '%s'",
                                       fn, ctx->arch == ARCH_AARCH64 ? "aarch64" : "x86");
                            rattr_ok = false;
                            break;
                        }
                        rreqs |= fbit;
                        parsed_any = true;
                        pos++;
                        if (pos < ntoks && toks[pos].kind == TOK_PLUS) {
                            pos++;
                            if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                                diag_error(&ctx->diags, floc, "expected CPU feature name after '+' in 'requires='");
                                rattr_ok = false;
                                break;
                            }
                        } else {
                            break;
                        }
                    }
                    if (!rattr_ok) break;
                    if (!parsed_any) {
                        diag_error(&ctx->diags, aloc, "expected CPU feature name after 'requires=' in 'region %s'", rname);
                        rattr_ok = false;
                        break;
                    }
                    rattrs |= REG_ATTR_HAS_REQUIRES;
                } else if (ascii_strcasecmp(at, "address") == 0) {
                    if (pos >= ntoks || toks[pos].kind != TOK_EQ) {
                        diag_error(&ctx->diags, aloc, "expected '=' after 'address' in 'region %s'", rname);
                        rattr_ok = false;
                        break;
                    }
                    pos++;
                    address_expr = expr_parse(toks, ntoks, &pos, &ctx->diags);
                    if (!address_expr) { rattr_ok = false; break; }
                    rattrs |= REG_ATTR_ADDRESS;
                } else if (ascii_strcasecmp(at, "align") == 0) {
                    if (pos >= ntoks || toks[pos].kind != TOK_EQ) {
                        diag_error(&ctx->diags, aloc, "expected '=' after 'align' in 'region %s'", rname);
                        rattr_ok = false;
                        break;
                    }
                    pos++;
                    Expr *ae = expr_parse(toks, ntoks, &pos, &ctx->diags);
                    if (!ae) { rattr_ok = false; break; }
                    I128 av;
                    if (!eval_layout_int(ctx, ae, mod_idx, cur_scope, &av) ||
                        i128_is_neg(av) || !i128_fits_u64(av)) {
                        diag_error(&ctx->diags, ae->loc, "'region' align must be a positive power of two");
                        expr_free(ae);
                        rattr_ok = false;
                        break;
                    }
                    uint64_t a = i128_to_u64(av);
                    if (a == 0 || (a & (a - 1)) != 0) {
                        diag_error(&ctx->diags, ae->loc, "'region' align %llu must be a positive power of two",
                                   (unsigned long long)a);
                        expr_free(ae);
                        rattr_ok = false;
                        break;
                    }
                    expr_free(ae);
                    ralign = a;
                    rattrs |= REG_ATTR_HAS_ALIGN;
                } else {
                    diag_error(&ctx->diags, aloc,
                               "unknown region attribute '%s' (expected alloc, write, exec, nobits, address=EXPR, align=N, or requires=FEAT)", at);
                    rattr_ok = false;
                    break;
                }
            }
            if (!rattr_ok) {
                expr_free(address_expr);
                for (size_t pi = 0; pi < header_param_len; pi++) {
                    free(header_params[pi].name);
                    expr_free(header_params[pi].default_expr);
                }
                free(header_params);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            if (ctx->output_format == FMT_ELF64_OBJ && (rattrs & REG_ATTR_ADDRESS)) {
                diag_error(&ctx->diags, kw_loc,
                           "address regions are for raw address spaces; use a 'nobits' region for '--format elf64-obj'");
                expr_free(address_expr);
                for (size_t pi = 0; pi < header_param_len; pi++) {
                    free(header_params[pi].name);
                    expr_free(header_params[pi].default_expr);
                }
                free(header_params);
                continue;
            }
            if (ctx->output_format == FMT_RAW &&
                (rattrs & (REG_ATTR_ALLOC | REG_ATTR_WRITE | REG_ATTR_EXEC | REG_ATTR_NOBITS)) != 0) {
                diag_error(&ctx->diags, kw_loc,
                           "region attributes (alloc/write/exec/nobits) cannot be represented in flat-binary ('raw') output (use '--format elf64-obj')");
                expr_free(address_expr);
                for (size_t pi = 0; pi < header_param_len; pi++) {
                    free(header_params[pi].name);
                    expr_free(header_params[pi].default_expr);
                }
                free(header_params);
                continue;
            }
            int existing_rid = find_region(ctx, mod_idx, rname);
            int rid = find_or_create_region(ctx, mod_idx, rname, rloc);
            if (existing_rid < 0) {
                ctx->regions[rid].from_import = is_import;
                ctx->regions[rid].attrs = rattrs;
                ctx->regions[rid].req_features = rreqs;
                ctx->regions[rid].align = ralign;
                ctx->regions[rid].has_attrs = rhas_attrs;
                ctx->regions[rid].address_expr = address_expr;
                ctx->regions[rid].address_module_idx = mod_idx;
                ctx->regions[rid].address_scope_idx = cur_scope;
                ctx->regions[rid].params = header_params;
                ctx->regions[rid].param_len = header_param_len;
                ctx->regions[rid].param_cap = header_param_cap;
                address_expr = NULL;
                header_params = NULL;
            } else {
                expr_free(address_expr);
                address_expr = NULL;
                for (size_t pi = 0; pi < header_param_len; pi++) {
                    free(header_params[pi].name);
                    expr_free(header_params[pi].default_expr);
                }
                free(header_params);
                header_params = NULL;
            }
            if (existing_rid >= 0 && rhas_attrs) {
                if (ctx->regions[rid].has_attrs &&
                    (ctx->regions[rid].attrs != rattrs ||
                     ctx->regions[rid].req_features != rreqs ||
                     ctx->regions[rid].align != ralign)) {
                    diag_error(&ctx->diags, rloc,
                               "conflicting attributes when reopening region '%s'", rname);
                    continue;
                }
                ctx->regions[rid].attrs = rattrs;
                ctx->regions[rid].req_features = rreqs;
                ctx->regions[rid].align = ralign;
                ctx->regions[rid].has_attrs = true;
            }
            if (ctx->regions[rid].emitted) {
                diag_error(&ctx->diags, rloc, "cannot reopen region '%s' after it has already been emitted", rname);
                continue;
            }
            cur_region = rid;
            ctx->active_region_idx = rid;
            region_cond_depth = cond_len;
            region_open_loc = kw_loc;
            cur_scope = -1;
            continue;
        }

        if (ascii_strcasecmp(kw, "emit") == 0) {
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'emit' is not allowed outside a 'region' in an imported module");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                diag_error(&ctx->diags, kw_loc, "'emit' expects a region name (e.g. 'emit mod.text' or 'emit text')");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            int target_mod = mod_idx;
            const char *rname = toks[pos].text;
            SrcLoc tloc = toks[pos].loc;
            pos++;
            if (pos + 1 < ntoks && toks[pos].kind == TOK_DOT && toks[pos + 1].kind == TOK_IDENT) {
                target_mod = find_module_by_name(ctx, rname);
                if (target_mod < 0) {
                    diag_error(&ctx->diags, tloc, "unknown module '%s' in 'emit'", rname);
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                rname = toks[pos + 1].text;
                tloc = toks[pos + 1].loc;
                pos += 2;
            }
            /* Shader emission: emit [mod.]<shader> as <target> [, meta=<prefix>] */
            if (pos < ntoks && toks[pos].kind == TOK_IDENT && ascii_strcasecmp(toks[pos].text, "as") == 0) {
                pos++;
                if (in_nobits || in_address) {
                    diag_error(&ctx->diags, kw_loc,
                               "shader 'emit ... as ...' is not allowed inside an address or nobits region");
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected GPU target name after 'as' (e.g. adreno_a7xx or shader_ir)");
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                const char *target_name = toks[pos].text;
                SrcLoc tgt_loc = toks[pos].loc;
                pos++;
                const char *meta_pfx = NULL;
                SrcLoc meta_loc = kw_loc;
                bool meta_ok = true;
                if (pos < ntoks && toks[pos].kind == TOK_COMMA) {
                    pos++;
                    if (pos + 2 >= ntoks || toks[pos].kind != TOK_IDENT ||
                        ascii_strcasecmp(toks[pos].text, "meta") != 0 ||
                        toks[pos + 1].kind != TOK_EQ || toks[pos + 2].kind != TOK_IDENT) {
                        diag_error(&ctx->diags, kw_loc, "expected 'meta=<prefix>' after ',' in shader emit");
                        meta_ok = false;
                    } else {
                        meta_pfx = toks[pos + 2].text;
                        meta_loc = toks[pos + 2].loc;
                        pos += 3;
                        if (is_reserved_name(ctx->arch, meta_pfx) || find_module_by_name(ctx, meta_pfx) >= 0) {
                            diag_error(&ctx->diags, meta_loc,
                                       "shader meta prefix '%s' cannot be a reserved name or imported module alias",
                                       meta_pfx);
                            meta_ok = false;
                        }
                    }
                }
                if (!meta_ok) {
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                expect_eol(toks, ntoks, &pos, &ctx->diags);
                int shid = find_shader_decl(ctx, target_mod, rname);
                if (shid < 0) {
                    if (target_mod != mod_idx) {
                        diag_error(&ctx->diags, tloc, "unknown shader '%s.%s' in 'emit ... as ...'",
                                   ctx->modules[target_mod].mod_name, rname);
                    } else {
                        diag_error(&ctx->diags, tloc, "unknown shader '%s' in 'emit ... as ...'", rname);
                    }
                    continue;
                }
                ByteBuf sbytes;
                bytebuf_init(&sbytes);
                ShaderArtifactMeta smeta;
                if (!shader_lower_target(&ctx->shaders[shid], target_name, &sbytes, &smeta, &ctx->diags, tgt_loc)) {
                    bytebuf_free(&sbytes);
                    continue;
                }
                if (ctx->active_region_idx < 0) ctx->org_blocked = true;
                DataItem *di = xmalloc(sizeof(DataItem));
                uint8_t *copy = sbytes.len > 0 ? xmalloc(sbytes.len) : NULL;
                if (sbytes.len > 0) memcpy(copy, sbytes.data, sbytes.len);
                di[0] = (DataItem){
                    .kind = DATA_STRING,
                    .loc = kw_loc,
                    .bytes = copy,
                    .len = sbytes.len,
                };
                bytebuf_free(&sbytes);
                add_stmt(ctx, (Stmt){
                    .kind = STMT_DATA,
                    .loc = kw_loc,
                    .module_idx = mod_idx,
                    .scope_label_idx = cur_scope,
                    .bits = cur_bits,
                    .data_width = 1,
                    .data_items = di,
                    .data_count = 1,
                });
                const char *pfx = meta_pfx;
                if (!pfx && stmt_prev_lbl >= 0 && (size_t)stmt_prev_lbl < ctx->sym_len &&
                    ctx->syms[stmt_prev_lbl].kind == SYM_LABEL &&
                    find_module_by_name(ctx, ctx->syms[stmt_prev_lbl].name) < 0) {
                    pfx = ctx->syms[stmt_prev_lbl].name;
                }
                if (pfx) {
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "SIZE",       smeta.code_bytes,  meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "INSTRLEN",   smeta.instr_units, meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "FULLREGS",   smeta.full_regs,   meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "CONSTVEC4S", smeta.const_vec4s, meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "BUF_CBASE",  smeta.buf_cbase,   meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "USER_CBASE", smeta.user_cbase,  meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "OP_COUNT",   smeta.op_count,    meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "NUM_BUFS",   smeta.num_bufs,    meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "LOCAL_X",     smeta.local_x,     meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "LOCAL_Y",     smeta.local_y,     meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "LOCAL_Z",     smeta.local_z,     meta_loc);
                    define_shader_meta_const(ctx, mod_idx, cur_scope, cur_bits, pfx, "BRANCHSTACK", smeta.branchstack, meta_loc);
                }
                continue;
            }
            char **arg_names = NULL;
            Expr **arg_exprs = NULL;
            size_t arg_len = 0, arg_cap = 0;
            bool emit_args_ok = true;
            if (pos < ntoks && toks[pos].kind == TOK_LPAREN) {
                pos++;
                bool closed = false;
                while (pos < ntoks && toks[pos].kind != TOK_NEWLINE && toks[pos].kind != TOK_EOF) {
                    if (toks[pos].kind == TOK_RPAREN) { pos++; closed = true; break; }
                    if (toks[pos].kind != TOK_IDENT || pos + 1 >= ntoks || toks[pos + 1].kind != TOK_EQ) {
                        diag_error(&ctx->diags, toks[pos].loc,
                                   "expected 'name=expression' in region emit arguments");
                        emit_args_ok = false;
                        break;
                    }
                    const char *aname = toks[pos].text;
                    for (size_t ai = 0; ai < arg_len; ai++) {
                        if (strcmp(arg_names[ai], aname) == 0) {
                            diag_error(&ctx->diags, toks[pos].loc,
                                       "duplicate region emit argument '%s'", aname);
                            emit_args_ok = false;
                        }
                    }
                    pos += 2;
                    Expr *ae = expr_parse(toks, ntoks, &pos, &ctx->diags);
                    if (!ae) { emit_args_ok = false; break; }
                    if (arg_len == arg_cap) {
                        arg_cap = arg_cap ? arg_cap * 2 : 4;
                        arg_names = xrealloc(arg_names, arg_cap * sizeof(*arg_names));
                        arg_exprs = xrealloc(arg_exprs, arg_cap * sizeof(*arg_exprs));
                    }
                    arg_names[arg_len] = xstrdup(aname);
                    arg_exprs[arg_len++] = ae;
                    if (pos < ntoks && toks[pos].kind == TOK_COMMA) { pos++; continue; }
                    if (pos < ntoks && toks[pos].kind == TOK_RPAREN) continue;
                    diag_error(&ctx->diags, pos < ntoks ? toks[pos].loc : tloc,
                               "expected ',' or ')' in region emit arguments");
                    emit_args_ok = false;
                    break;
                }
                if (!closed) emit_args_ok = false;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            int rid = find_region(ctx, target_mod, rname);
            if (rid < 0) {
                if (target_mod != mod_idx) {
                    diag_error(&ctx->diags, tloc, "unknown region '%s.%s' in 'emit'",
                               ctx->modules[target_mod].mod_name, rname);
                } else {
                    diag_error(&ctx->diags, tloc, "unknown region '%s' in 'emit'", rname);
                }
                for (size_t ai = 0; ai < arg_len; ai++) { free(arg_names[ai]); expr_free(arg_exprs[ai]); }
                free(arg_names); free(arg_exprs);
                continue;
            }
            if (!emit_args_ok) {
                for (size_t ai = 0; ai < arg_len; ai++) { free(arg_names[ai]); expr_free(arg_exprs[ai]); }
                free(arg_names); free(arg_exprs);
                continue;
            }
            if (rid == cur_region || (ctx->regions[rid].attrs & REG_ATTR_ADDRESS)) {
                diag_error(&ctx->diags, tloc, rid == cur_region
                           ? "cannot emit region '%s' inside itself"
                           : "address region '%s' is non-emitting; reference its labels directly", rname);
                for (size_t ai = 0; ai < arg_len; ai++) { free(arg_names[ai]); expr_free(arg_exprs[ai]); }
                free(arg_names); free(arg_exprs);
                continue;
            }
            if (ctx->regions[rid].emitted) {
                if (target_mod != mod_idx) {
                    diag_error(&ctx->diags, tloc, "region '%s.%s' has already been emitted",
                               ctx->modules[target_mod].mod_name, rname);
                } else {
                    diag_error(&ctx->diags, tloc, "region '%s' has already been emitted", rname);
                }
                for (size_t ai = 0; ai < arg_len; ai++) { free(arg_names[ai]); expr_free(arg_exprs[ai]); }
                free(arg_names); free(arg_exprs);
                continue;
            }
            Region *emit_reg = &ctx->regions[rid];
            for (size_t ai = 0; ai < arg_len; ai++) {
                RegionParam *match = NULL;
                for (size_t pi = 0; pi < emit_reg->param_len; pi++) {
                    if (strcmp(emit_reg->params[pi].name, arg_names[ai]) == 0) {
                        match = &emit_reg->params[pi];
                        break;
                    }
                }
                if (!match) {
                    diag_error(&ctx->diags, tloc, "unknown parameter '%s' for region '%s'",
                               arg_names[ai], rname);
                    emit_args_ok = false;
                    continue;
                }
                match->arg_expr = arg_exprs[ai];
                match->arg_module_idx = mod_idx;
                match->arg_scope_idx = cur_scope;
                match->arg_region_idx = ctx->active_region_idx;
                arg_exprs[ai] = NULL;
                free(arg_names[ai]);
                arg_names[ai] = NULL;
            }
            for (size_t pi = 0; pi < emit_reg->param_len; pi++) {
                if (!emit_reg->params[pi].arg_expr && !emit_reg->params[pi].default_expr) {
                    diag_error(&ctx->diags, tloc, "missing required parameter '%s' for region '%s'",
                               emit_reg->params[pi].name, rname);
                    emit_args_ok = false;
                }
            }
            for (size_t ai = 0; ai < arg_len; ai++) { free(arg_names[ai]); expr_free(arg_exprs[ai]); }
            free(arg_names); free(arg_exprs);
            if (!emit_args_ok) continue;
            emit_region_into_current(ctx, rid, kw_loc);
            continue;
        }

        if (ascii_strcasecmp(kw, "include") == 0) {
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'include' is not allowed outside a 'region' %s (use 'import' instead)", forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            bool is_once = false;
            if (pos < ntoks && toks[pos].kind == TOK_IDENT && ascii_strcasecmp(toks[pos].text, "once") == 0) {
                is_once = true;
                pos++;
            }
            if (pos >= ntoks || toks[pos].kind != TOK_STRING) {
                diag_error(&ctx->diags, kw_loc, "'include' expects a quoted file path");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            char *rel = xstrndup(toks[pos].text, toks[pos].text_len);
            SrcLoc str_loc = toks[pos].loc;
            pos++;
            char *alias = NULL;
            if (pos < ntoks && toks[pos].kind == TOK_IDENT && ascii_strcasecmp(toks[pos].text, "as") == 0) {
                pos++;
                if (pos >= ntoks || toks[pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected module alias identifier after 'as'");
                    free(rel);
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
                alias = xstrdup(toks[pos].text);
                pos++;
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);

            if (ctx->active_region_idx < 0) ctx->org_blocked = true;
            char *full = resolve_include_path(ctx, ctx->modules[mod_idx].path, rel);
            parse_include_file_ex(ctx, full, alias, is_once, false, str_loc, cur_bits, false);
            free(full);
            free(alias);
            free(rel);
            continue;
        }

        if (ascii_strcasecmp(kw, "struct") == 0) {
            pos++;
            parse_struct_decl(ctx, mod_idx, cur_scope, cur_bits, kw_loc, toks, ntoks, &pos);
            continue;
        }

        if (ascii_strcasecmp(kw, "enum") == 0) {
            pos++;
            parse_enum_decl(ctx, mod_idx, cur_scope, cur_bits, kw_loc, toks, ntoks, &pos);
            continue;
        }

        if (ascii_strcasecmp(kw, "contract") == 0) {
            pos++;
            parse_contract_decl(ctx, mod_idx, cur_scope, kw_loc, toks, ntoks, &pos);
            continue;
        }

        if (ascii_strcasecmp(kw, "frame") == 0) {
            pos++;
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'frame' is not allowed outside a 'region' %s", forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (in_nobits) {
                diag_error(&ctx->diags, kw_loc, "'frame' is not allowed inside a 'nobits' region");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (cur_frame.active) {
                diag_error(&ctx->diags, kw_loc, "nested 'frame' blocks are not allowed");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            parse_frame_open(ctx, mod_idx, cur_scope, cur_bits, kw_loc, cond_len, toks, ntoks, &pos, &cur_frame);
            continue;
        }

        if (ascii_strcasecmp(kw, "assert") == 0) {
            pos++;
            Expr *lhs = expr_parse(toks, ntoks, &pos, &ctx->diags);
            if (!lhs) {
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            TokenKind aop = TOK_EOF;
            Expr *rhs = NULL;
            if (pos < ntoks && is_cmp_op(toks[pos].kind)) {
                aop = toks[pos].kind;
                pos++;
                rhs = expr_parse(toks, ntoks, &pos, &ctx->diags);
                if (!rhs) {
                    expr_free(lhs);
                    skip_to_eol(toks, ntoks, &pos);
                    if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                    continue;
                }
            }
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            add_assert_check(ctx, (AssertCheck){
                .module_idx = mod_idx,
                .scope_label_idx = cur_scope,
                .frame_id = ctx->active_frame_id,
                .stmt_idx = forbid_placed ? SIZE_MAX : asm_stmt_count(ctx),
                .lhs = lhs,
                .op = aop,
                .rhs = rhs,
                .loc = kw_loc,
            });
            continue;
        }

        /* Bare `do` opens a scoped extension block */
        if (strcmp(kw, "do") == 0 &&
            (pos + 1 >= ntoks || toks[pos + 1].kind == TOK_NEWLINE || toks[pos + 1].kind == TOK_EOF)) {
            if (forbid_placed) {
                diag_error(&ctx->diags, kw_loc,
                           "'do' block is not allowed outside a 'region' %s", forbid_ctx);
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            if (in_nobits) {
                diag_error(&ctx->diags, kw_loc, "'do' block is not allowed inside a 'nobits' region");
                skip_to_eol(toks, ntoks, &pos);
                if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
                continue;
            }
            ext_parse_do_block(ctx, mod_idx, &cur_scope, cur_bits, toks, ntoks, &pos);
            continue;
        }

        if (forbid_placed) {
            diag_error(&ctx->diags, kw_loc,
                       "instruction '%s' is not allowed outside a 'region' %s", kw, forbid_ctx);
            skip_to_eol(toks, ntoks, &pos);
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
            continue;
        }
        if (in_nobits || in_address) {
            diag_error(&ctx->diags, kw_loc,
                       "instruction '%s' is not allowed inside an address or nobits region", kw);
            skip_to_eol(toks, ntoks, &pos);
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
            continue;
        }

        /* Mechanical instruction expansions (addr, ldsym, movi) */
        if (asm_try_expand_mech_insn(ctx, mod_idx, cur_scope, cur_bits, toks, ntoks, &pos)) {
            continue;
        }

        /* Instruction statement */
        void *insn = NULL;
        if (ctx->arch == ARCH_X86) {
            insn = x86_parse_insn(toks, ntoks, &pos, cur_bits, &ctx->diags);
        } else {
            insn = a64_parse_insn(toks, ntoks, &pos, &ctx->diags);
        }
        if (insn) {
            expect_eol(toks, ntoks, &pos, &ctx->diags);
            if (ctx->active_region_idx < 0) ctx->org_blocked = true;
            add_stmt(ctx, (Stmt){
                .kind = STMT_INSN,
                .loc = kw_loc,
                .module_idx = mod_idx,
                .scope_label_idx = cur_scope,
                .bits = cur_bits,
                .insn_data = insn,
            });
        } else {
            skip_to_eol(toks, ntoks, &pos);
            if (pos < ntoks && toks[pos].kind == TOK_NEWLINE) pos++;
        }
    }

    if (cur_frame.active) {
        diag_error(&ctx->diags, cur_frame.open_loc,
                   "unterminated 'frame' block (missing matching 'end' before end of file)");
        ctx->active_frame_id = 0;
    }
    if (cur_region >= 0) {
        diag_error(&ctx->diags, region_open_loc,
                   "unterminated 'region' block (missing matching 'end' before end of file)");
        ctx->active_region_idx = -1;
    }
    if (cond_len > 0) {
        diag_error(&ctx->diags, conds[cond_len - 1].open_loc,
                   "unterminated conditional block (missing matching 'end' before end of file)");
    }
    return ctx->diags.len == start_errs;
}

/* ---- Multi-pass layout, relaxation, and final emission ---- */

static void reset_const_caches(AsmContext *ctx) {
    for (size_t i = 0; i < ctx->sym_len; i++) {
        if (ctx->syms[i].kind == SYM_CONST) {
            ctx->syms[i].eval_state = 0;
        }
    }
}

static uint64_t compute_data_size(const Stmt *st) {
    uint64_t sz = 0;
    for (size_t i = 0; i < st->data_count; i++) {
        if (st->data_items[i].kind == DATA_STRING) {
            sz += st->data_items[i].len;
        } else {
            sz += (uint64_t)st->data_width;
        }
    }
    return sz;
}

static bool apply_exports(AsmContext *ctx) {
    for (size_t i = 0; i < ctx->export_len; i++) {
        const ExportDecl *ed = &ctx->exports[i];
        int sid = find_ordinary_sym(ctx, ed->module_idx, ed->name);
        if (sid < 0) {
            diag_error(&ctx->diags, ed->loc, "exported symbol '%s' is not defined", ed->name);
            continue;
        }
        Symbol *s = &ctx->syms[sid];
        if (s->kind == SYM_EXTERN) {
            diag_error(&ctx->diags, ed->loc,
                       "cannot 'export' symbol '%s' declared as 'extern'", ed->name);
            continue;
        }
        if (s->exported) {
            if (s->bind != ed->bind || s->vis != ed->vis ||
                (ed->has_explicit_type && s->has_explicit_type && s->sym_type != ed->sym_type)) {
                diag_error(&ctx->diags, ed->loc,
                           "conflicting attributes in repeated 'export %s' declaration", ed->name);
                continue;
            }
        }
        s->exported = true;
        s->bind = ed->bind;
        s->vis = ed->vis;
        if (ed->has_explicit_type) {
            s->sym_type = ed->sym_type;
            s->has_explicit_type = true;
        }
    }
    return ctx->diags.len == 0;
}

static void validate_assert_list(AsmContext *ctx, const AssertCheck *asserts, size_t nasserts,
                                 const Stmt *stmts, size_t nstmts, uint64_t end_off) {
    for (size_t i = 0; i < nasserts; i++) {
        const AssertCheck *ac = &asserts[i];
        bool dvalid = (ac->stmt_idx != SIZE_MAX);
        uint64_t dollar = dvalid ? (ctx->org + (ac->stmt_idx < nstmts ? stmts[ac->stmt_idx].offset : end_off)) : 0;
        ResolveEnv aenv = {
            .ctx = ctx,
            .module_idx = ac->module_idx,
            .scope_label_idx = ac->scope_label_idx,
            .region_idx = -1,
            .layout_only = false,
            .max_parse_order = INT32_MAX,
        };
        EvalResult lv;
        ctx->eval_frame_id = ac->frame_id;
        if (!expr_eval(ac->lhs, dollar, dvalid, resolve_symbol_cb, &aenv, false, NULL, &lv, &ctx->diags)) {
            ctx->eval_frame_id = 0;
            continue;
        }
        if (ac->op == TOK_EOF) {
            if (i128_is_zero(lv.val)) {
                diag_error(&ctx->diags, ac->loc, "assertion failed (evaluated to 0)");
            }
        } else {
            EvalResult rv;
            if (!expr_eval(ac->rhs, dollar, dvalid, resolve_symbol_cb, &aenv, false, NULL, &rv, &ctx->diags)) {
                ctx->eval_frame_id = 0;
                continue;
            }
            if (!eval_cmp_i128(lv.val, ac->op, rv.val)) {
                char lb[64], rb[64];
                i128_format(lv.val, lb, sizeof(lb));
                i128_format(rv.val, rb, sizeof(rb));
                diag_error(&ctx->diags, ac->loc, "assertion failed (%s %s %s is false)",
                           lb, token_kind_name(ac->op), rb);
            }
        }
        ctx->eval_frame_id = 0;
    }
}

static bool layout_address_regions(AsmContext *ctx);

static bool layout_and_emit_obj(AsmContext *ctx, ByteBuf *out_bin) {
    if (ctx->diags.len > 0) return false;
    if (!apply_exports(ctx)) return false;

    /* Mark all non-imported regions as emitted ELF sections */
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        if (!ctx->regions[ri].from_import) {
            ctx->regions[ri].emitted = true;
        }
    }

    /* Check that all exported labels live in an emitted region and all code is 64-bit */
    for (size_t si = 0; si < ctx->sym_len; si++) {
        const Symbol *s = &ctx->syms[si];
        if (s->exported && s->kind == SYM_LABEL) {
            if (s->region_idx < 0 || !ctx->regions[s->region_idx].emitted) {
                diag_error(&ctx->diags, s->loc,
                           "exported symbol '%s' belongs to an unemitted region", s->name);
            }
        }
    }
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        const Region *r = &ctx->regions[ri];
        if (!r->emitted) continue;
        for (size_t i = 0; i < r->stmt_len; i++) {
            if (r->stmts[i].kind == STMT_INSN && r->stmts[i].bits != 64) {
                diag_error(&ctx->diags, r->stmts[i].loc,
                           "'--format elf64-obj' only supports 64-bit instructions (got bits %d)",
                           r->stmts[i].bits);
            }
        }
    }
    if (ctx->diags.len > 0) return false;

    /* Multi-pass layout & branch relaxation across all emitted regions */
    const int MAX_PASSES = 64;
    bool converged = false;

    for (int pass = 0; pass < MAX_PASSES; pass++) {
        bool allow_unresolved = (pass == 0);
        reset_const_caches(ctx);
        bool any_changed = false;

        for (size_t ri = 0; ri < ctx->region_len; ri++) {
            Region *r = &ctx->regions[ri];
            if (!r->emitted) continue;
            ctx->emit_region_idx = (int)ri;
            uint64_t cur_off = 0;

            for (size_t i = 0; i < r->stmt_len; i++) {
                Stmt *st = &r->stmts[i];
                ctx->eval_region_idx = st->source_region_idx;
                if (st->kind == STMT_LABEL && i + 1 < r->stmt_len &&
                    r->stmts[i + 1].kind == STMT_RESERVE) {
                    uint64_t a = r->stmts[i + 1].reserve_align;
                    if (a && (cur_off & (a - 1))) cur_off += a - (cur_off & (a - 1));
                }
                if (st->offset != cur_off) {
                    st->offset = cur_off;
                    any_changed = true;
                }
                uint64_t sz = 0;
                switch (st->kind) {
                case STMT_LABEL: {
                    if (i + 1 < r->stmt_len && r->stmts[i + 1].kind == STMT_RESERVE) {
                        uint64_t a = r->stmts[i + 1].reserve_align;
                        uint64_t pad = (a && (cur_off & (a - 1))) ? (a - (cur_off & (a - 1))) : 0;
                        if (pad) cur_off += pad;
                    }
                    if (st->offset != cur_off) {
                        st->offset = cur_off;
                        any_changed = true;
                    }
                    Symbol *s = &ctx->syms[st->sym_idx];
                    s->region_idx = (int)ri;
                    if (!s->addr_defined || s->addr != cur_off) {
                        s->addr = cur_off;
                        s->addr_defined = true;
                        any_changed = true;
                    }
                    sz = 0;
                    break;
                }
                case STMT_CONST_ANCHOR:
                    if (st->sym_idx >= 0) ctx->syms[st->sym_idx].region_idx = (int)ri;
                    sz = 0;
                    break;
                case STMT_DATA:
                    sz = compute_data_size(st);
                    break;
                case STMT_FILL:
                    sz = st->layout_arg;
                    break;
                case STMT_ALIGN: {
                    if (st->layout_arg > r->align) r->align = st->layout_arg;
                    uint64_t rem = cur_off & (st->layout_arg - 1);
                    sz = (rem == 0) ? 0 : (st->layout_arg - rem);
                    break;
                }
                case STMT_PADTO:
                    sz = (cur_off <= st->layout_arg) ? (st->layout_arg - cur_off) : 0;
                    break;
                case STMT_RESERVE: {
                    uint64_t a = st->reserve_align ? st->reserve_align : 1;
                    uint64_t rem = cur_off & (a - 1);
                    sz = (rem ? a - rem : 0) + st->layout_arg;
                    if (i == 0 || r->stmts[i - 1].kind != STMT_LABEL) {
                        st->offset = cur_off + (rem ? a - rem : 0);
                    }
                    break;
                }
                case STMT_INSN:
                    ctx->eval_frame_id = st->frame_id;
                    if (ctx->arch == ARCH_AARCH64) {
                        sz = 4;
                    } else {
                        bool dummy_widen = false;
                        if (!x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                             st->relaxed_wide, allow_unresolved,
                                             NULL, &sz, &dummy_widen)) {
                            ctx->eval_frame_id = 0;
                            ctx->emit_region_idx = -1;
                            return false;
                        }
                    }
                    ctx->eval_frame_id = 0;
                    break;
                }
                if (st->size != sz) {
                    st->size = sz;
                    any_changed = true;
                }
                cur_off += sz;
            }
        }
        ctx->emit_region_idx = -1;
        if (ctx->diags.len > 0) return false;
        if (!layout_address_regions(ctx)) return false;

        bool any_widened = false;
        if (ctx->arch == ARCH_X86) {
            reset_const_caches(ctx);
            for (size_t ri = 0; ri < ctx->region_len; ri++) {
                Region *r = &ctx->regions[ri];
                if (!r->emitted) continue;
                ctx->emit_region_idx = (int)ri;
                for (size_t i = 0; i < r->stmt_len; i++) {
                    Stmt *st = &r->stmts[i];
                    ctx->eval_region_idx = st->source_region_idx;
                    if (st->kind == STMT_INSN && !st->relaxed_wide) {
                        uint64_t tmp_sz = 0;
                        bool needs_widen = false;
                        ctx->eval_frame_id = st->frame_id;
                        bool eok = x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                                   false, false, NULL, &tmp_sz, &needs_widen);
                        ctx->eval_frame_id = 0;
                        if (!eok) {
                            ctx->emit_region_idx = -1;
                            return false;
                        }
                        if (needs_widen) {
                            st->relaxed_wide = true;
                            any_widened = true;
                        }
                    }
                }
            }
            ctx->emit_region_idx = -1;
        }

        if (pass > 0 && !any_changed && !any_widened) {
            converged = true;
            break;
        }
        if (ctx->arch == ARCH_AARCH64 && pass == 0 && !any_widened) {
            converged = true;
            break;
        }
    }

    if (!converged) {
        diag_error(&ctx->diags, (SrcLoc){ NULL, 0, 0 },
                   "object layout did not converge after %d passes", MAX_PASSES);
        return false;
    }

    /* Final emission pass per emitted region */
    reset_const_caches(ctx);
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        Region *r = &ctx->regions[ri];
        if (!r->emitted) continue;
        ctx->emit_region_idx = (int)ri;
        bytebuf_clear(&r->data);
        r->reloc_len = 0;
        r->nobits_size = 0;
        bool is_nobits = (r->attrs & REG_ATTR_NOBITS) != 0;
        uint64_t cur_off = 0;

        for (size_t i = 0; i < r->stmt_len; i++) {
            const Stmt *st = &r->stmts[i];
            ctx->eval_region_idx = st->source_region_idx;
            uint64_t dollar = cur_off;

            switch (st->kind) {
            case STMT_LABEL:
            case STMT_CONST_ANCHOR:
                break;

            case STMT_DATA:
                for (size_t j = 0; j < st->data_count; j++) {
                    const DataItem *di = &st->data_items[j];
                    if (di->kind == DATA_STRING) {
                        bytebuf_append(&r->data, di->bytes, di->len);
                        cur_off += di->len;
                    } else {
                        EvalResult res;
                        if (!asm_eval_expr(ctx, di->expr, st->module_idx, st->scope_label_idx,
                                           dollar, false, NULL, &res)) {
                            continue;
                        }
                        if (res.reloc_op != RELOC_OP_NONE) {
                            diag_error(&ctx->diags, di->loc,
                                       "relocation operator is not supported inside a data directive");
                            continue;
                        }
                        if (res.reloc_sym_idx >= 0) {
                            if (st->data_width != 4 && st->data_width != 8) {
                                diag_error(&ctx->diags, di->loc,
                                           "relocatable symbol in data directive requires 'dword' or 'qword'");
                                continue;
                            }
                            if (!i128_fits_i64(res.reloc_addend)) {
                                diag_error(&ctx->diags, di->loc, "relocation addend out of signed 64-bit range");
                                continue;
                            }
                            uint32_t rtype = (ctx->arch == ARCH_AARCH64)
                                ? ((st->data_width == 8) ? R_AARCH64_ABS64 : R_AARCH64_ABS32)
                                : ((st->data_width == 8) ? R_X86_64_64 : R_X86_64_32);
                            asm_emit_obj_reloc(ctx, cur_off, rtype, res.reloc_sym_idx,
                                               i128_to_i64(res.reloc_addend));
                            if (st->data_width == 4) bytebuf_push_u32_le(&r->data, 0);
                            else bytebuf_push_u64_le(&r->data, 0);
                            cur_off += (uint64_t)st->data_width;
                            continue;
                        }
                        int wbits = st->data_width * 8;
                        if (!i128_fits_data_width(res.val, wbits)) {
                            char vbuf[64];
                            i128_format(res.val, vbuf, sizeof(vbuf));
                            diag_error(&ctx->diags, di->loc,
                                       "data value %s out of %d-bit range", vbuf, wbits);
                            continue;
                        }
                        uint64_t u = i128_to_u64(res.val);
                        if (st->data_width == 1) bytebuf_push(&r->data, (uint8_t)u);
                        else if (st->data_width == 2) bytebuf_push_u16_le(&r->data, (uint16_t)u);
                        else if (st->data_width == 4) bytebuf_push_u32_le(&r->data, (uint32_t)u);
                        else bytebuf_push_u64_le(&r->data, u);
                        cur_off += (uint64_t)st->data_width;
                    }
                }
                break;

            case STMT_FILL:
                if (!is_nobits) bytebuf_fill(&r->data, st->fill_byte, (size_t)st->layout_arg);
                cur_off += st->layout_arg;
                break;

            case STMT_ALIGN: {
                uint64_t rem = cur_off & (st->layout_arg - 1);
                uint64_t pad = (rem == 0) ? 0 : (st->layout_arg - rem);
                if (!is_nobits) bytebuf_fill(&r->data, st->fill_byte, (size_t)pad);
                cur_off += pad;
                break;
            }

            case STMT_PADTO:
                if (cur_off > st->layout_arg) {
                    diag_error(&ctx->diags, st->loc,
                               "'padto %llu' overrun (current region offset is %llu)",
                               (unsigned long long)st->layout_arg, (unsigned long long)cur_off);
                } else {
                    uint64_t pad = st->layout_arg - cur_off;
                    if (!is_nobits) bytebuf_fill(&r->data, st->fill_byte, (size_t)pad);
                    cur_off += pad;
                }
                break;

            case STMT_RESERVE:
                /* NOBITS reservations advance the section cursor, including explicit alignment gaps. */
                if (cur_off < st->offset) cur_off = st->offset;
                cur_off += st->layout_arg;
                break;

            case STMT_INSN:
                ctx->eval_frame_id = st->frame_id;
                if (ctx->arch == ARCH_X86) {
                    uint64_t sz = 0;
                    bool dummy = false;
                    x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                    st->relaxed_wide, false, &r->data, &sz, &dummy);
                    cur_off += sz;
                } else {
                    a64_encode_insn(ctx, st, (const A64Insn *)st->insn_data, false, &r->data);
                    cur_off += 4;
                }
                ctx->eval_frame_id = 0;
                break;
            }
        }
        if (is_nobits) r->nobits_size = cur_off;

        /* Compute per-symbol byte size within this region (span to next ordinary label or region end) */
        for (size_t i = 0; i < r->stmt_len; i++) {
            const Stmt *st = &r->stmts[i];
            if (st->kind != STMT_LABEL) continue;
            Symbol *sym = &ctx->syms[st->sym_idx];
            if (sym->kind != SYM_LABEL) continue;
            uint64_t next_off = cur_off;
            for (size_t j = i + 1; j < r->stmt_len; j++) {
                if (r->stmts[j].kind == STMT_LABEL &&
                    ctx->syms[r->stmts[j].sym_idx].kind == SYM_LABEL &&
                    r->stmts[j].offset > st->offset) {
                    next_off = r->stmts[j].offset;
                    break;
                }
            }
            sym->sym_size = (next_off >= st->offset) ? (next_off - st->offset) : 0;
        }
    }
    ctx->emit_region_idx = -1;

    /* Evaluate remaining constants (including exported SYM_CONST) */
    for (size_t i = 0; i < ctx->sym_len; i++) {
        Symbol *s = &ctx->syms[i];
        if (s->kind == SYM_CONST && s->eval_state == 0) {
            if (s->region_idx >= 0 && !ctx->regions[s->region_idx].emitted) continue;
            uint64_t dollar = 0;
            bool dvalid = false;
            if (s->const_stmt_idx >= 0 && s->region_idx >= 0 &&
                (size_t)s->const_stmt_idx < ctx->regions[s->region_idx].stmt_len) {
                dollar = ctx->regions[s->region_idx].stmts[s->const_stmt_idx].offset;
                dvalid = true;
            }
            EvalResult dummy;
            ResolveEnv env = {
                .ctx = ctx,
                .module_idx = s->module_idx,
                .scope_label_idx = s->parent_sym_idx,
                .region_idx = s->region_idx,
                .layout_only = false,
                .max_parse_order = INT32_MAX,
            };
            s->eval_state = 1;
            if (expr_eval(s->const_expr, dollar, dvalid, resolve_symbol_cb, &env,
                          false, NULL, &dummy, &ctx->diags)) {
                s->cached_val = dummy;
                s->eval_state = 2;
            } else {
                s->eval_state = 0;
            }
        }
    }

    /* Validate assertions (top-level + per-emitted-region) */
    validate_assert_list(ctx, ctx->asserts, ctx->assert_len, NULL, 0, 0);
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        const Region *r = &ctx->regions[ri];
        if (!r->emitted) continue;
        uint64_t end_off = (r->attrs & REG_ATTR_NOBITS) ? r->nobits_size : (uint64_t)r->data.len;
        validate_assert_list(ctx, r->asserts, r->assert_len, r->stmts, r->stmt_len, end_off);
    }

    if (ctx->diags.len > 0) return false;
    return elf64_write_object(ctx, out_bin);
}

static bool layout_address_regions(AsmContext *ctx) {
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        Region *r = &ctx->regions[ri];
        if (!(r->attrs & REG_ATTR_ADDRESS) || r->from_import) continue;
        if (!r->address_expr) {
            diag_error(&ctx->diags, r->first_loc, "address region '%s' is missing its address base", r->name);
            return false;
        }
        EvalResult base;
        ctx->eval_region_idx = (int)ri;
        bool ok = asm_eval_expr(ctx, r->address_expr, r->address_module_idx,
                                r->address_scope_idx, ctx->org, false, NULL, &base);
        ctx->eval_region_idx = -1;
        if (!ok || !i128_fits_u64(base.val)) return false;
        uint64_t cur = i128_to_u64(base.val);
        if (base.val.hi != 0 || i128_is_neg(base.val)) {
            diag_error(&ctx->diags, r->address_expr->loc,
                       "address region base must fit in an unsigned 64-bit address");
            return false;
        }
        for (size_t i = 0; i < r->stmt_len; i++) {
            Stmt *st = &r->stmts[i];
            st->offset = cur;
            if (st->kind == STMT_LABEL) {
                if (i + 1 < r->stmt_len && r->stmts[i + 1].kind == STMT_RESERVE) {
                    uint64_t a = r->stmts[i + 1].reserve_align;
                    if (cur & (a - 1)) cur = (cur + a - 1) & ~(a - 1);
                }
                Symbol *s = &ctx->syms[st->sym_idx];
                s->addr = cur;
                s->addr_defined = true;
                st->offset = cur;
                continue;
            }
            if (st->kind != STMT_RESERVE) {
                diag_error(&ctx->diags, st->loc,
                           "address region '%s' may contain only labels and reserve declarations",
                           r->name);
                return false;
            }
            uint64_t a = st->reserve_align ? st->reserve_align : 1;
            if (cur & (a - 1)) cur = (cur + a - 1) & ~(a - 1);
            st->offset = cur;
            if (UINT64_MAX - cur < st->layout_arg) {
                diag_error(&ctx->diags, st->loc, "address reservation overflows 64-bit address space");
                return false;
            }
            st->size = st->layout_arg;
            cur += st->layout_arg;
        }
        r->nobits_size = (cur >= i128_to_u64(base.val)) ? cur - i128_to_u64(base.val) : 0;
    }
    return true;
}

static bool layout_and_emit(AsmContext *ctx, ByteBuf *out_bin) {
    if (ctx->diags.len > 0) return false;
    if (ctx->output_format == FMT_ELF64_OBJ) {
        return layout_and_emit_obj(ctx, out_bin);
    }

    /* Pass 1: initial layout with automatic branches short and unresolved labels tolerated */
    const int MAX_PASSES = 64;
    bool converged = false;

    for (int pass = 0; pass < MAX_PASSES; pass++) {
        bool allow_unresolved = (pass == 0);
        reset_const_caches(ctx);

        uint64_t cur_off = 0;
        bool any_changed = false;

        for (size_t i = 0; i < ctx->stmt_len; i++) {
            Stmt *st = &ctx->stmts[i];
            ctx->eval_region_idx = st->source_region_idx;
            if (st->offset != cur_off) {
                st->offset = cur_off;
                any_changed = true;
            }
            uint64_t sz = 0;
            switch (st->kind) {
            case STMT_LABEL: {
                Symbol *s = &ctx->syms[st->sym_idx];
                uint64_t new_addr = ctx->org + cur_off;
                if (!s->addr_defined || s->addr != new_addr) {
                    s->addr = new_addr;
                    s->addr_defined = true;
                    any_changed = true;
                }
                sz = 0;
                break;
            }
            case STMT_CONST_ANCHOR:
                sz = 0;
                break;
            case STMT_DATA:
                sz = compute_data_size(st);
                break;
            case STMT_FILL:
                sz = st->layout_arg;
                break;
            case STMT_ALIGN: {
                uint64_t addr = ctx->org + cur_off;
                uint64_t rem = addr & (st->layout_arg - 1);
                sz = (rem == 0) ? 0 : (st->layout_arg - rem);
                break;
            }
            case STMT_PADTO:
                if (cur_off <= st->layout_arg) {
                    sz = st->layout_arg - cur_off;
                } else {
                    sz = 0; /* overrun reported cleanly in final pass */
                }
                break;
            case STMT_RESERVE:
                /* Reservations never enter the raw file stream. */
                sz = 0;
                break;
            case STMT_INSN:
                ctx->eval_frame_id = st->frame_id;
                if (ctx->arch == ARCH_AARCH64) {
                    sz = 4;
                } else {
                    bool dummy_widen = false;
                    if (!x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                         st->relaxed_wide, allow_unresolved,
                                         NULL, &sz, &dummy_widen)) {
                        ctx->eval_frame_id = 0;
                        return false;
                    }
                }
                ctx->eval_frame_id = 0;
                break;
            }
            if (st->size != sz) {
                st->size = sz;
                any_changed = true;
            }
            cur_off += sz;
        }

        if (ctx->diags.len > 0) return false;
        if (!layout_address_regions(ctx)) return false;

        /* Now all labels have addresses for this layout!
           For x86, check ALL automatic branches against THIS SAME layout and widen every overflowing one. */
        bool any_widened = false;
        if (ctx->arch == ARCH_X86) {
            reset_const_caches(ctx);
            for (size_t i = 0; i < ctx->stmt_len; i++) {
                Stmt *st = &ctx->stmts[i];
                ctx->eval_region_idx = st->source_region_idx;
                if (st->kind == STMT_INSN && !st->relaxed_wide) {
                    uint64_t tmp_sz = 0;
                    bool needs_widen = false;
                    ctx->eval_frame_id = st->frame_id;
                    bool eok = x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                               false, false, NULL, &tmp_sz, &needs_widen);
                    ctx->eval_frame_id = 0;
                    if (!eok) return false;
                    if (needs_widen) {
                        st->relaxed_wide = true;
                        any_widened = true;
                    }
                }
            }
        }

        if (pass > 0 && !any_changed && !any_widened) {
            converged = true;
            break;
        }
        /* For AArch64, pass 0 already set all label addresses and fixed sizes, so pass 1 verifies stability */
        bool has_address_regions = false;
        for (size_t ri = 0; ri < ctx->region_len; ri++) {
            if (ctx->regions[ri].attrs & REG_ATTR_ADDRESS) has_address_regions = true;
        }
        if (ctx->arch == ARCH_AARCH64 && pass == 0 && !any_widened && !has_address_regions) {
            /* All sizes are fixed (4 bytes for insns, fixed for data/fill/align/padto) */
            converged = true;
            break;
        }
    }

    if (!converged) {
        diag_error(&ctx->diags, (SrcLoc){ NULL, 0, 0 },
                   "layout did not converge after %d passes", MAX_PASSES);
        return false;
    }

    /* Final emission pass */
    reset_const_caches(ctx);
    bytebuf_clear(out_bin);

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        ctx->eval_region_idx = st->source_region_idx;
        uint64_t dollar = ctx->org + out_bin->len;

        switch (st->kind) {
        case STMT_LABEL:
        case STMT_CONST_ANCHOR:
            break;

        case STMT_DATA:
            for (size_t j = 0; j < st->data_count; j++) {
                const DataItem *di = &st->data_items[j];
                if (di->kind == DATA_STRING) {
                    bytebuf_append(out_bin, di->bytes, di->len);
                } else {
                    EvalResult res;
                    if (!asm_eval_expr(ctx, di->expr, st->module_idx, st->scope_label_idx,
                                       dollar, false, NULL, &res)) {
                        continue;
                    }
                    int wbits = st->data_width * 8;
                    if (!i128_fits_data_width(res.val, wbits)) {
                        char vbuf[64];
                        i128_format(res.val, vbuf, sizeof(vbuf));
                        if (wbits == 8) {
                            diag_error(&ctx->diags, di->loc,
                                       "byte value %s out of range [-128, 255]", vbuf);
                        } else if (wbits == 16) {
                            diag_error(&ctx->diags, di->loc,
                                       "word value %s out of range [-32768, 65535]", vbuf);
                        } else if (wbits == 32) {
                            diag_error(&ctx->diags, di->loc,
                                       "dword value %s out of range [-2147483648, 4294967295]", vbuf);
                        } else {
                            diag_error(&ctx->diags, di->loc,
                                       "qword value %s out of range [-9223372036854775808, 18446744073709551615]",
                                       vbuf);
                        }
                        continue;
                    }
                    uint64_t u = i128_to_u64(res.val);
                    if (st->data_width == 1) bytebuf_push(out_bin, (uint8_t)u);
                    else if (st->data_width == 2) bytebuf_push_u16_le(out_bin, (uint16_t)u);
                    else if (st->data_width == 4) bytebuf_push_u32_le(out_bin, (uint32_t)u);
                    else bytebuf_push_u64_le(out_bin, u);
                }
            }
            break;

        case STMT_FILL:
            bytebuf_fill(out_bin, st->fill_byte, (size_t)st->layout_arg);
            break;

        case STMT_ALIGN: {
            uint64_t addr = ctx->org + out_bin->len;
            uint64_t rem = addr & (st->layout_arg - 1);
            uint64_t pad = (rem == 0) ? 0 : (st->layout_arg - rem);
            bytebuf_fill(out_bin, st->fill_byte, (size_t)pad);
            break;
        }

        case STMT_PADTO:
            if (out_bin->len > st->layout_arg) {
                uint64_t overrun = out_bin->len - st->layout_arg;
                diag_error(&ctx->diags, st->loc,
                           "'padto %llu' overrun by %llu %s (current file offset is %zu)",
                           (unsigned long long)st->layout_arg,
                           (unsigned long long)overrun,
                           overrun == 1 ? "byte" : "bytes",
                           out_bin->len);
            } else {
                bytebuf_fill(out_bin, st->fill_byte, (size_t)(st->layout_arg - out_bin->len));
            }
            break;

        case STMT_RESERVE:
            /* Address cursor only; no file bytes. */
            break;

        case STMT_INSN:
            ctx->eval_frame_id = st->frame_id;
            if (ctx->arch == ARCH_X86) {
                uint64_t sz = 0;
                bool dummy = false;
                x86_encode_insn(ctx, st, (const X86Insn *)st->insn_data,
                                st->relaxed_wide, false, out_bin, &sz, &dummy);
            } else {
                a64_encode_insn(ctx, st, (const A64Insn *)st->insn_data, false, out_bin);
            }
            ctx->eval_frame_id = 0;
            break;
        }
    }

    /* Validate any unused constants for cycles or unresolved names */
    for (size_t i = 0; i < ctx->sym_len; i++) {
        Symbol *s = &ctx->syms[i];
        if (s->kind == SYM_CONST && s->eval_state == 0) {
            if (s->region_idx >= 0 && !ctx->regions[s->region_idx].emitted) continue;
            bool dvalid = (s->const_stmt_idx >= 0 && (size_t)s->const_stmt_idx < ctx->stmt_len);
            uint64_t dollar = dvalid ? (ctx->org + ctx->stmts[s->const_stmt_idx].offset) : 0;
            EvalResult dummy;
            ResolveEnv env = {
                .ctx = ctx,
                .module_idx = s->module_idx,
                .scope_label_idx = s->parent_sym_idx,
                .region_idx = s->region_idx,
                .layout_only = false,
                .max_parse_order = INT32_MAX,
            };
            s->eval_state = 1;
            if (expr_eval(s->const_expr, dollar, dvalid, resolve_symbol_cb, &env,
                          false, NULL, &dummy, &ctx->diags)) {
                s->cached_val = dummy;
                s->eval_state = 2;
            } else {
                s->eval_state = 0;
            }
        }
    }

    /* Validate match case constants: reject relocatable/label-dependent and duplicate constants */
    if (ctx->match_case_len > 0) {
        I128 *vals = xcalloc(ctx->match_case_len, sizeof(I128));
        bool *valid = xcalloc(ctx->match_case_len, sizeof(bool));
        for (size_t i = 0; i < ctx->match_case_len; i++) {
            const MatchCaseCheck *mc = &ctx->match_cases[i];
            I128 v = i128_from_u64(0);
            if (!mc->is_zero_lit) {
                uint64_t dollar = ctx->org + (mc->stmt_idx < ctx->stmt_len ? ctx->stmts[mc->stmt_idx].offset : 0);
                EvalResult ev;
                if (!asm_eval_expr(ctx, mc->expr, mc->module_idx, mc->scope_label_idx,
                                   dollar, false, NULL, &ev)) {
                    continue;
                }
                if (ev.kind == VAL_ADDR || ev.label_dep) {
                    diag_error(&ctx->diags, mc->loc,
                               "relocatable or label-dependent expression is not allowed as a 'match' case constant");
                    continue;
                }
                v = ev.val;
            }
            bool dup = false;
            for (size_t j = 0; j < i; j++) {
                if (valid[j] && ctx->match_cases[j].match_id == mc->match_id &&
                    vals[j].lo == v.lo && vals[j].hi == v.hi) {
                    char vbuf[64];
                    i128_format(v, vbuf, sizeof(vbuf));
                    diag_error(&ctx->diags, mc->loc,
                               "duplicate case constant %s in 'match' block", vbuf);
                    dup = true;
                    break;
                }
            }
            if (!dup) {
                vals[i] = v;
                valid[i] = true;
            }
        }
        free(vals);
        free(valid);
    }

    /* Validate compile-time assertions after final layout */
    for (size_t i = 0; i < ctx->assert_len; i++) {
        const AssertCheck *ac = &ctx->asserts[i];
        bool dvalid = (ac->stmt_idx != SIZE_MAX);
        uint64_t dollar = dvalid ? (ctx->org + (ac->stmt_idx < ctx->stmt_len ? ctx->stmts[ac->stmt_idx].offset : out_bin->len)) : 0;
        ResolveEnv aenv = {
            .ctx = ctx,
            .module_idx = ac->module_idx,
            .scope_label_idx = ac->scope_label_idx,
            .region_idx = -1,
            .layout_only = false,
            .max_parse_order = INT32_MAX,
        };
        EvalResult lv;
        ctx->eval_frame_id = ac->frame_id;
        if (!expr_eval(ac->lhs, dollar, dvalid, resolve_symbol_cb, &aenv, false, NULL, &lv, &ctx->diags)) {
            ctx->eval_frame_id = 0;
            continue;
        }
        if (ac->op == TOK_EOF) {
            if (i128_is_zero(lv.val)) {
                diag_error(&ctx->diags, ac->loc, "assertion failed (evaluated to 0)");
            }
        } else {
            EvalResult rv;
            if (!expr_eval(ac->rhs, dollar, dvalid, resolve_symbol_cb, &aenv, false, NULL, &rv, &ctx->diags)) {
                ctx->eval_frame_id = 0;
                continue;
            }
            if (!eval_cmp_i128(lv.val, ac->op, rv.val)) {
                char lb[64], rb[64];
                i128_format(lv.val, lb, sizeof(lb));
                i128_format(rv.val, rb, sizeof(rb));
                diag_error(&ctx->diags, ac->loc, "assertion failed (%s %s %s is false)",
                           lb, token_kind_name(ac->op), rb);
            }
        }
        ctx->eval_frame_id = 0;
    }

    return ctx->diags.len == 0;
}

bool asm_assemble_file(AsmContext *ctx, const char *root_path, ByteBuf *out_bin) {
    SrcLoc root_loc = { root_path, 0, 0 };
    if (!parse_include_file(ctx, root_path, root_loc, 64, true)) {
        return false;
    }
    return layout_and_emit(ctx, out_bin);
}

bool asm_assemble_memory(AsmContext *ctx, const char *virtual_path,
                         const char *src, size_t src_len, ByteBuf *out_bin) {
    char *norm = path_normalize(virtual_path);
    char *mod_name = path_module_name(virtual_path);
    if (!is_valid_ident(mod_name) || is_reserved_name(ctx->arch, mod_name)) {
        diag_error(&ctx->diags, (SrcLoc){ virtual_path, 0, 0 },
                   "invalid module name '%s'", mod_name);
        free(norm);
        free(mod_name);
        return false;
    }
    char *copy = xmalloc(src_len + 1);
    if (src_len) memcpy(copy, src, src_len);
    copy[src_len] = '\0';
    int mid = add_module(ctx, virtual_path, norm, mod_name, copy);
    free(norm);
    free(mod_name);

    TokenList tl;
    CommentList *cl = ctx->collect_advise ? &ctx->modules[mid].comments : NULL;
    bool ok = lex_source_ex(ctx->modules[mid].path, copy, src_len, &tl, cl, &ctx->diags);
    if (ok) {
        ok = parse_file_tokens(ctx, mid, 64, true, false, &tl);
    }
    tokenlist_free(&tl);
    ctx->modules[mid].in_stack = false;
    if (!ok) return false;
    return layout_and_emit(ctx, out_bin);
}

/* ---- Emission Transparency: Byte-Exact Map (--map) & Expanded Listing (--list) ---- */

static void format_origin(const AsmContext *ctx, int mod_idx, int reg_idx, char *buf, size_t cap) {
    const char *mname = (mod_idx >= 0 && (size_t)mod_idx < ctx->mod_len)
                            ? ctx->modules[mod_idx].mod_name : "<unknown>";
    if (reg_idx >= 0 && (size_t)reg_idx < ctx->region_len) {
        snprintf(buf, cap, "%s.%s", mname, ctx->regions[reg_idx].name);
    } else {
        snprintf(buf, cap, "%s", mname);
    }
}

static const char *stmt_category_name(StmtKind k) {
    switch (k) {
    case STMT_INSN:  return "code";
    case STMT_DATA:  return "data";
    case STMT_FILL:  return "fill";
    case STMT_ALIGN: return "align-pad";
    case STMT_PADTO: return "padto-pad";
    case STMT_RESERVE: return "reserve";
    default:         return "meta";
    }
}

static bool extract_source_line(const char *src, int target_line, char *out, size_t out_cap) {
    if (!src || target_line <= 0 || out_cap == 0) return false;
    int line = 1;
    const char *p = src;
    while (*p && line < target_line) {
        if (*p == '\n') line++;
        p++;
    }
    if (line != target_line) return false;
    size_t n = 0;
    while (p[n] && p[n] != '\n' && p[n] != '\r' && n + 1 < out_cap) {
        out[n] = p[n];
        n++;
    }
    out[n] = '\0';
    return true;
}

typedef struct {
    int sym_idx;
    uint64_t addr;
} SymSortEntry;

static int cmp_sym_sort(const void *a, const void *b) {
    const SymSortEntry *sa = (const SymSortEntry *)a;
    const SymSortEntry *sb = (const SymSortEntry *)b;
    if (sa->addr < sb->addr) return -1;
    if (sa->addr > sb->addr) return 1;
    return sa->sym_idx - sb->sym_idx;
}

static void format_cpu_features(uint32_t mask, char *buf, size_t cap) {
    static const struct { uint32_t bit; const char *name; } feats[] = {
        { CPU_FEAT_ASIMD, "asimd" },
        { CPU_FEAT_SSE2,  "sse2" },
        { CPU_FEAT_SSE41, "sse41" },
        { CPU_FEAT_AVX,   "avx" },
        { CPU_FEAT_AVX2,  "avx2" },
        { CPU_FEAT_FMA3,  "fma3" },
    };
    size_t n = 0;
    buf[0] = '\0';
    for (size_t i = 0; i < sizeof(feats) / sizeof(feats[0]); i++) {
        if (mask & feats[i].bit) {
            n += (size_t)snprintf(buf + n, cap - n, "%s%s", n ? "+" : "", feats[i].name);
            if (n >= cap) break;
        }
    }
    if (n == 0) snprintf(buf, cap, "none");
}

void asm_write_map(const AsmContext *ctx, const ByteBuf *bin, FILE *out) {
    uint64_t total_code = 0, total_data = 0, total_fill = 0, total_align = 0, total_padto = 0;
    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        switch (st->kind) {
        case STMT_INSN:  total_code  += st->size; break;
        case STMT_DATA:  total_data  += st->size; break;
        case STMT_FILL:  total_fill  += st->size; break;
        case STMT_ALIGN: total_align += st->size; break;
        case STMT_PADTO: total_padto += st->size; break;
        default: break;
        }
    }
    uint64_t accounted = total_code + total_data + total_fill + total_align + total_padto;

    uint32_t emitted_feats = 0;
    for (size_t r = 0; r < ctx->region_len; r++) {
        if (ctx->regions[r].emitted) emitted_feats |= ctx->regions[r].req_features;
    }
    char feat_buf[128];
    format_cpu_features(emitted_feats, feat_buf, sizeof(feat_buf));

    fprintf(out, "# Kyogre Binary Map\n");
    fprintf(out, "arch:       %s\n", ctx->arch == ARCH_AARCH64 ? "aarch64" : "x86");
    fprintf(out, "org:        0x%016llx\n", (unsigned long long)ctx->org);
    fprintf(out, "requires:   %s\n", feat_buf);
    fprintf(out, "total:      %llu bytes (accounted: %llu bytes)\n",
            (unsigned long long)bin->len, (unsigned long long)accounted);
    fprintf(out, "breakdown:  code=%llu  data=%llu  fill=%llu  align-pad=%llu  padto-pad=%llu\n\n",
            (unsigned long long)total_code, (unsigned long long)total_data,
            (unsigned long long)total_fill, (unsigned long long)total_align,
            (unsigned long long)total_padto);

    /* Contiguous byte spans covering every emitted byte */
    fprintf(out, "## Byte Spans\n");
    fprintf(out, "%-18s %-18s %-10s %-10s %-10s %-20s %s\n",
            "VADDR_START", "VADDR_END", "OFFSET", "SIZE", "KIND", "ORIGIN", "SOURCE");

    size_t i = 0;
    while (i < ctx->stmt_len) {
        const Stmt *st = &ctx->stmts[i];
        if (st->size == 0) { i++; continue; }
        uint64_t start_off = st->offset;
        uint64_t span_sz = st->size;
        StmtKind cat = st->kind;
        int mod_idx = st->module_idx;
        int reg_idx = st->source_region_idx;
        SrcLoc first_loc = st->loc;
        size_t j = i + 1;
        while (j < ctx->stmt_len) {
            const Stmt *nx = &ctx->stmts[j];
            if (nx->size == 0) { j++; continue; }
            if (nx->kind == cat && nx->module_idx == mod_idx &&
                nx->source_region_idx == reg_idx &&
                nx->offset == start_off + span_sz) {
                span_sz += nx->size;
                j++;
            } else {
                break;
            }
        }
        char orig[128];
        format_origin(ctx, mod_idx, reg_idx, orig, sizeof(orig));
        fprintf(out, "0x%016llx 0x%016llx 0x%08llx %-10llu %-10s %-20s %s:%d\n",
                (unsigned long long)(ctx->org + start_off),
                (unsigned long long)(ctx->org + start_off + span_sz),
                (unsigned long long)start_off,
                (unsigned long long)span_sz,
                stmt_category_name(cat),
                orig,
                first_loc.file ? first_loc.file : "<mem>",
                first_loc.line);
        i = j;
    }

    /* Per-module and per-region totals */
    fprintf(out, "\n## Modules & Regions\n");
    for (size_t m = 0; m < ctx->mod_len; m++) {
        uint64_t mbytes = 0;
        for (size_t s = 0; s < ctx->stmt_len; s++) {
            if (ctx->stmts[s].module_idx == (int)m) mbytes += ctx->stmts[s].size;
        }
        fprintf(out, "module %-20s %10llu bytes  (%s)\n",
                ctx->modules[m].mod_name, (unsigned long long)mbytes, ctx->modules[m].path);
        for (size_t r = 0; r < ctx->region_len; r++) {
            if (ctx->regions[r].module_idx != (int)m) continue;
            uint64_t rbytes = 0;
            for (size_t s = 0; s < ctx->stmt_len; s++) {
                if (ctx->stmts[s].source_region_idx == (int)r) rbytes += ctx->stmts[s].size;
            }
            bool address_only = (ctx->regions[r].attrs & REG_ATTR_ADDRESS) != 0;
            if (address_only) rbytes = ctx->regions[r].nobits_size;
            char rfeat[128];
            format_cpu_features(ctx->regions[r].req_features, rfeat, sizeof(rfeat));
            if (ctx->regions[r].req_features != 0) {
                fprintf(out, "  region %-18s %10llu bytes  [%s]  requires=%s\n",
                        ctx->regions[r].name, (unsigned long long)rbytes,
                        address_only ? "address-only" : (ctx->regions[r].emitted ? "emitted" : "unemitted"), rfeat);
            } else {
                fprintf(out, "  region %-18s %10llu bytes  [%s]\n",
                        ctx->regions[r].name, (unsigned long long)rbytes,
                        address_only ? "address-only" : (ctx->regions[r].emitted ? "emitted" : "unemitted"));
            }
        }
    }

    /* Placed symbols sorted by address */
    SymSortEntry *lbls = xcalloc(ctx->sym_len ? ctx->sym_len : 1, sizeof(SymSortEntry));
    size_t nlbls = 0;
    for (size_t s = 0; s < ctx->sym_len; s++) {
        const Symbol *sym = &ctx->syms[s];
        if (sym->kind == SYM_LABEL && sym->addr_defined) {
            lbls[nlbls++] = (SymSortEntry){ .sym_idx = (int)s, .addr = sym->addr };
        }
    }
    if (nlbls > 1) qsort(lbls, nlbls, sizeof(SymSortEntry), cmp_sym_sort);

    fprintf(out, "\n## Symbols\n");
    fprintf(out, "%-18s %-10s %-10s %-20s %-24s %s\n",
            "VADDR", "OFFSET", "SIZE", "ORIGIN", "NAME", "SOURCE");
    uint64_t img_end = ctx->org + bin->len;
    for (size_t k = 0; k < nlbls; k++) {
        const Symbol *sym = &ctx->syms[lbls[k].sym_idx];
        uint64_t next_addr = img_end;
        for (size_t n = k + 1; n < nlbls; n++) {
            if (lbls[n].addr > sym->addr) { next_addr = lbls[n].addr; break; }
        }
        uint64_t ssz = (next_addr >= sym->addr) ? (next_addr - sym->addr) : 0;
        char orig[128];
        format_origin(ctx, sym->module_idx, sym->region_idx, orig, sizeof(orig));
        fprintf(out, "0x%016llx 0x%08llx %-10llu %-20s %-24s %s:%d\n",
                (unsigned long long)sym->addr,
                (unsigned long long)(sym->addr - ctx->org),
                (unsigned long long)ssz,
                orig,
                sym->name,
                sym->loc.file ? sym->loc.file : "<mem>",
                sym->loc.line);
    }
    free(lbls);
}

void asm_write_listing(const AsmContext *ctx, const ByteBuf *bin, FILE *out) {
    fprintf(out, "; Kyogre Expanded Assembly Listing (arch=%s, org=0x%llx, size=%llu bytes)\n",
            ctx->arch == ARCH_AARCH64 ? "aarch64" : "x86",
            (unsigned long long)ctx->org,
            (unsigned long long)bin->len);

    int last_mod = -1;
    int last_reg = -2;
    int last_line = -1;
    const char *last_file = NULL;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind == STMT_CONST_ANCHOR) continue;

        if (st->source_region_idx != last_reg) {
            if (st->source_region_idx >= 0) {
                char orig[128];
                format_origin(ctx, st->module_idx, st->source_region_idx, orig, sizeof(orig));
                fprintf(out, "\n; === emit %s (%s) ===\n",
                        orig, ctx->modules[st->module_idx].path);
            } else if (last_reg >= 0) {
                fprintf(out, "; === end region ===\n");
            }
            last_reg = st->source_region_idx;
            last_line = -1;
        }

        if (st->loc.file && (st->loc.file != last_file || st->loc.line != last_line || st->module_idx != last_mod)) {
            char src_line[256];
            if (st->module_idx >= 0 && (size_t)st->module_idx < ctx->mod_len &&
                extract_source_line(ctx->modules[st->module_idx].src_buf, st->loc.line, src_line, sizeof(src_line))) {
                fprintf(out, "; %s:%d | %s\n", st->loc.file, st->loc.line, src_line);
            }
            last_file = st->loc.file;
            last_line = st->loc.line;
            last_mod = st->module_idx;
        }

        uint64_t addr = ctx->org + st->offset;
        char orig[128];
        format_origin(ctx, st->module_idx, st->source_region_idx, orig, sizeof(orig));

        if (st->kind == STMT_LABEL) {
            const Symbol *sym = &ctx->syms[st->sym_idx];
            if (sym->kind == SYM_PRIVATE_LABEL) {
                fprintf(out, "%016llx  %-24s  .L%d:  ; [ext] %s\n",
                        (unsigned long long)addr, "", st->sym_idx, orig);
            } else {
                fprintf(out, "%016llx  %-24s  %s:  ; %s\n",
                        (unsigned long long)addr, "", sym->name, orig);
            }
            continue;
        }

        if (st->kind == STMT_INSN) {
            char hex[64];
            size_t hpos = 0;
            size_t show = st->size <= 10 ? (size_t)st->size : 10;
            for (size_t b = 0; b < show && st->offset + b < bin->len; b++) {
                hpos += (size_t)snprintf(hex + hpos, sizeof(hex) - hpos, "%02x ",
                                         bin->data[st->offset + b]);
            }
            if (st->size > 10 && hpos + 4 < sizeof(hex)) {
                snprintf(hex + hpos, sizeof(hex) - hpos, "...");
            }
            char dis[128] = "<invalid>";
            if (ctx->arch == ARCH_AARCH64 && st->size == 4 && st->offset + 4 <= bin->len) {
                uint32_t w = (uint32_t)bin->data[st->offset] |
                             ((uint32_t)bin->data[st->offset + 1] << 8) |
                             ((uint32_t)bin->data[st->offset + 2] << 16) |
                             ((uint32_t)bin->data[st->offset + 3] << 24);
                a64_disasm_one(w, addr, dis, sizeof(dis));
            } else if (ctx->arch == ARCH_X86 && st->offset + st->size <= bin->len) {
                x86_disasm_one(bin->data + st->offset, (size_t)st->size, addr, st->bits, dis, sizeof(dis));
            }
            fprintf(out, "%016llx  %-24s  %-32s ; [%s] %s (%s:%d)\n",
                    (unsigned long long)addr, hex, dis,
                    st->from_sugar ? "ext" : "raw",
                    orig,
                    st->loc.file ? st->loc.file : "<mem>",
                    st->loc.line);
            continue;
        }

        if (st->kind == STMT_DATA) {
            char hex[64];
            size_t hpos = 0;
            size_t show = st->size <= 8 ? (size_t)st->size : 8;
            for (size_t b = 0; b < show && st->offset + b < bin->len; b++) {
                hpos += (size_t)snprintf(hex + hpos, sizeof(hex) - hpos, "%02x ",
                                         bin->data[st->offset + b]);
            }
            if (st->size > 8 && hpos + 4 < sizeof(hex)) {
                snprintf(hex + hpos, sizeof(hex) - hpos, "...");
            }
            const char *dw = (st->data_width == 1) ? "byte" :
                             (st->data_width == 2) ? "word" :
                             (st->data_width == 4) ? "dword" : "qword";
            fprintf(out, "%016llx  %-24s  %-8s (%llu bytes)          ; [data] %s (%s:%d)\n",
                    (unsigned long long)addr, hex, dw, (unsigned long long)st->size,
                    orig, st->loc.file ? st->loc.file : "<mem>", st->loc.line);
            continue;
        }

        if (st->kind == STMT_FILL || st->kind == STMT_ALIGN || st->kind == STMT_PADTO) {
            fprintf(out, "%016llx  %-24s  %-10s %llu bytes (0x%02x)   ; [pad] %s (%s:%d)\n",
                    (unsigned long long)addr, "",
                    stmt_category_name(st->kind),
                    (unsigned long long)st->size,
                    (unsigned)st->fill_byte,
                    orig, st->loc.file ? st->loc.file : "<mem>", st->loc.line);
        }
    }
}
