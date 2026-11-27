#ifndef KYOGRE_EXPR_H
#define KYOGRE_EXPR_H

#include "common.h"
#include "lexer.h"

typedef enum {
    EXPR_INT,
    EXPR_DOLLAR,
    EXPR_SYM,      /* unqualified name (within current module) */
    EXPR_LOCAL,    /* .local (within current scope) */
    EXPR_QUAL,     /* mod.name */
    EXPR_PRIV_SYM, /* private label identity created by scoped extensions */
    EXPR_RELOC,    /* architecture-native relocation operator: lo12(sym), got(sym), etc. */
    EXPR_UNARY,    /* +, -, ~ */
    EXPR_BINARY,   /* *, +, -, <<, >>, &, ^, | */
} ExprKind;

typedef enum {
    RELOC_OP_NONE = 0,
    RELOC_OP_LO12,       /* AArch64 lo12(sym [+ addend]) */
    RELOC_OP_GOT,        /* AArch64 got(sym) for adrp */
    RELOC_OP_GOT_LO12,   /* AArch64 got_lo12(sym) for ldr */
    RELOC_OP_TPREL_HI12, /* AArch64 tprel_hi12(sym) */
    RELOC_OP_TPREL_LO12, /* AArch64 tprel_lo12(sym) */
    RELOC_OP_GOTPCREL,   /* x86-64 gotpcrel(sym) */
    RELOC_OP_PLT,        /* x86-64 plt(sym) */
    RELOC_OP_TPOFF,      /* x86-64 tpoff(sym) */
} RelocOpKind;

typedef struct Expr Expr;
struct Expr {
    ExprKind kind;
    SrcLoc loc;
    I128 int_val;
    int priv_sym_idx;     /* for EXPR_PRIV_SYM */
    RelocOpKind reloc_op; /* for EXPR_RELOC */
    char *mod_name;       /* for EXPR_QUAL */
    char *sym_name;       /* for EXPR_SYM, EXPR_LOCAL, EXPR_QUAL */
    TokenKind op;         /* for EXPR_UNARY, EXPR_BINARY */
    Expr *lhs;
    Expr *rhs;
};

Expr *expr_make_int(I128 val, SrcLoc loc);
Expr *expr_make_priv_sym(int sym_idx, SrcLoc loc);
Expr *expr_make_unary(TokenKind op, Expr *sub, SrcLoc loc);

typedef enum {
    VAL_INT = 0,
    VAL_ADDR = 1,
} ValueKind;

typedef struct {
    I128 val;
    ValueKind kind;
    bool label_dep;       /* depends on any label or '$' */
    int reloc_sym_idx;    /* >= 0 if symbolic/relocatable (elf64-obj), else -1 */
    int reloc_region_idx; /* owning region of reloc_sym_idx, or -1 if extern/unplaced */
    I128 reloc_addend;    /* constant addend relative to reloc_sym_idx */
    RelocOpKind reloc_op; /* explicit relocation operator if any */
} EvalResult;

/* Callback to resolve symbols during expression evaluation */
typedef bool (*SymResolveFn)(void *ctx, const Expr *ref, EvalResult *out,
                             bool allow_unresolved, bool *was_unresolved);

Expr *expr_parse(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags);
void expr_free(Expr *e);

/*
 * Evaluates an expression.
 * If allow_unresolved is true, unresolved labels return dummy 0 (VAL_ADDR, label_dep=true)
 * and set *had_unresolved = true so layout passes can proceed before final resolution.
 */
bool expr_eval(const Expr *e, uint64_t dollar_addr, bool dollar_valid,
               SymResolveFn resolver, void *resolver_ctx,
               bool allow_unresolved, bool *had_unresolved,
               EvalResult *out, DiagList *diags);

#endif /* KYOGRE_EXPR_H */
