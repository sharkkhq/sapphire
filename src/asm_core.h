#ifndef KYOGRE_ASM_CORE_H
#define KYOGRE_ASM_CORE_H

#include "common.h"
#include "expr.h"
#include "lexer.h"
#include "shader.h"

typedef struct AsmContext AsmContext;

/* Output format */
typedef enum {
    FMT_RAW = 0,       /* flat binary (default) */
    FMT_ELF64_OBJ = 1, /* relocatable ELF64 ET_REL object (.o) */
} OutputFormat;

/* Symbol kinds */
typedef enum {
    SYM_LABEL,
    SYM_LOCAL_LABEL,
    SYM_CONST,
    SYM_PRIVATE_LABEL, /* private label identity for scoped extensions (not visible to user lookup) */
    SYM_EXTERN,        /* external symbol resolved at link time */
} SymKind;

typedef enum {
    SYM_BIND_LOCAL = 0,
    SYM_BIND_GLOBAL = 1,
    SYM_BIND_WEAK = 2,
} SymBind;

typedef enum {
    SYM_VIS_DEFAULT = 0,
    SYM_VIS_HIDDEN = 1,
} SymVis;

typedef enum {
    SYM_TYPE_NOTYPE = 0,
    SYM_TYPE_FUNC = 1,
    SYM_TYPE_OBJECT = 2,
} SymType;

typedef struct {
    SymKind kind;
    char *name;         /* for local label, includes leading '.' */
    int module_idx;     /* owning module */
    int parent_sym_idx; /* for SYM_LOCAL_LABEL: owning ordinary label index, else -1 */
    int region_idx;     /* owning region index if defined inside a region, else -1 */
    SrcLoc loc;
    int parse_order;    /* monotonic definition order (for layout-time check) */

    /* Object linkage metadata (used in FMT_ELF64_OBJ) */
    SymBind bind;
    SymVis vis;
    SymType sym_type;
    bool has_explicit_type;
    bool exported;
    uint64_t sym_size;  /* computed size within section for object symtab */

    /* For SYM_LABEL / SYM_LOCAL_LABEL */
    uint64_t addr;
    bool addr_defined;

    /* For SYM_CONST */
    Expr *const_expr;
    uint64_t const_dollar; /* '$' at const definition site? Constants emit 0 bytes, '$' is address at that stmt */
    int const_stmt_idx;    /* index of stmt position for '$' evaluation if used in const */
    int eval_state;        /* 0=idle, 1=visiting, 2=cached */
    EvalResult cached_val;
} Symbol;

typedef struct {
    char *path;          /* display path */
    char *norm_path;     /* normalized path for duplicate/cycle detection */
    char *mod_name;      /* namespace name */
    char *src_buf;       /* owned source buffer */
    CommentList comments;/* populated only when ctx->collect_advise is true */
    bool in_stack;       /* true while currently being parsed (cycle check) */
} Module;

typedef enum {
    DATA_EXPR,
    DATA_STRING,
} DataItemKind;

typedef struct {
    DataItemKind kind;
    SrcLoc loc;
    Expr *expr;
    uint8_t *bytes;
    size_t len;
} DataItem;

typedef enum {
    STMT_LABEL,
    STMT_CONST_ANCHOR, /* zero-byte position anchor for '$' inside a constant expr */
    STMT_DATA,
    STMT_FILL,
    STMT_ALIGN,
    STMT_PADTO,
    STMT_RESERVE,
    STMT_INSN,
} StmtKind;

typedef enum {
    EXT_ORIG_RAW = 0,
    EXT_ORIG_EXT_OTHER,
    EXT_ORIG_REPEAT_UNTIL_TEST,   /* x86 test r,r from repeat ... until r ==/!= 0 */
    EXT_ORIG_REPEAT_UNTIL_BRANCH, /* branch from repeat ... until g */
} ExtOriginKind;

typedef struct {
    ExtOriginKind origin;
    SrcLoc construct_loc;  /* exact loc of authored construct (e.g. 'until') */
    int guard_kind;        /* 0=none, 1=r~=0, 2=r==0, 3=flags.z, 4=flags.c, 5=flags.n, 6=flags.v */
    int guard_reg;         /* physical reg number for reg guard, else -1 */
    char *guard_alias;     /* authored name in guard (alias or reg) */
    int repeat_head_sym;   /* private head label sym_idx, else -1 */
    int repeat_test_sym;   /* private test label sym_idx, else -1 */
    int repeat_exit_sym;   /* private exit label sym_idx, else -1 */
    char **active_aliases; /* 31-entry phys reg -> alias snapshot at repeat until (advise only) */
    int mechanical_call_kind; /* 0=none, 1=contracted call, 2=contracted tail */
    Expr *mechanical_call_target;
} AdviseStmtMeta;

typedef struct {
    StmtKind kind;
    SrcLoc loc;
    int module_idx;
    int source_region_idx; /* owning region if from a region, else -1 */
    int scope_label_idx; /* active ordinary label index in module_idx, or -1 */
    int frame_id;        /* active explicit frame ID (0 if outside frame) */
    int bits;            /* 16, 32, or 64 */
    uint64_t offset;     /* file offset of this statement */
    uint64_t size;       /* emitted byte size of this statement */
    bool from_sugar;     /* true if synthesized by scoped extension / frame expansion */

    /* STMT_LABEL / STMT_CONST_ANCHOR */
    int sym_idx;

    /* STMT_DATA */
    int data_width; /* 1, 2, 4, or 8 bytes */
    DataItem *data_items;
    size_t data_count;

    /* STMT_FILL / STMT_ALIGN / STMT_PADTO / STMT_RESERVE */
    uint64_t layout_arg;
    uint8_t fill_byte;
    uint64_t reserve_align; /* STMT_RESERVE alignment at the address cursor */

    /* STMT_INSN */
    void *insn_data;      /* backend-specific parsed instruction (X86Insn* or A64Insn*) */
    bool relaxed_wide;    /* x86 automatic branch widened from short to near */

    /* Read-only guidance metadata (populated only when ctx->collect_advise is true) */
    AdviseStmtMeta adv;
} Stmt;

typedef struct {
    int match_id;
    int module_idx;
    int scope_label_idx;
    size_t stmt_idx;     /* statement index at match point for $ evaluation */
    bool is_zero_lit;    /* true if literal 0 fast-path (no Expr*) */
    const Expr *expr;    /* non-owning pointer into cmp insn operand (NULL if is_zero_lit) */
    SrcLoc loc;
} MatchCaseCheck;

typedef struct {
    SrcLoc when_loc;     /* source loc of 'when' keyword */
    int module_idx;
    int match_reg;
    int body_lbl_sym;    /* -1 if single-value arm */
    int false_lbl_sym;   /* next_false private label */
    int exit_lbl_sym;    /* match exit private label */
    size_t cmp_start;    /* first emitted stmt index of this when arm's comparisons */
    size_t body_start;   /* first stmt index after comparisons (and optional body_lbl) */
    size_t body_end;     /* stmt index right before arm's trailing J(exit) or false_lbl */
    bool has_exit_jump;  /* true if followed by another when or else */
    size_t exit_jmp_idx; /* stmt index of trailing J(exit) if has_exit_jump */
    size_t nvals;        /* number of case values in this when arm */
} MatchWhenArmMeta;

typedef struct {
    char *name;
    I128 val;
} CliDefine;

typedef struct {
    int module_idx;
    int scope_label_idx;
    int frame_id;
    size_t stmt_idx;
    Expr *lhs;
    TokenKind op; /* TOK_EOF for truthiness, or TOK_EQEQ/NEQ/LT/LE/GT/GE */
    Expr *rhs;
    SrcLoc loc;
} AssertCheck;

typedef struct {
    int frame_id;
    char *name;
    uint64_t val;
} FrameConst;

typedef struct {
    int module_idx;
    char *sym_name;       /* target routine label name in module_idx */
    SrcLoc loc;
    uint32_t inputs_mask;
    uint32_t outputs_mask;
    uint32_t clobbers_mask; /* permitted GPR clobbers (excluding outputs) */
    uint32_t inputs_vec_mask;
    uint32_t outputs_vec_mask;
    uint32_t clobbers_vec_mask; /* permitted FP/SIMD reg clobbers (v0..v31 / xmm0..xmm15) */
    bool clobbers_flags;    /* true if condition flags may be clobbered */
    bool has_stack_max;
    uint64_t stack_max;     /* max permitted stack depth in bytes */
    bool has_stack_net;
    int64_t stack_net;      /* expected net sp/rsp displacement on ret (default 0) */
    bool noreturn;          /* true if routine intentionally never returns */
} ContractDecl;

typedef struct {
    int module_idx;
    char *name;
    SymBind bind;
    SymVis vis;
    SymType sym_type;
    bool has_explicit_type;
    SrcLoc loc;
} ExportDecl;

enum {
    REG_ATTR_ALLOC        = 1u << 0,
    REG_ATTR_WRITE        = 1u << 1,
    REG_ATTR_EXEC         = 1u << 2,
    REG_ATTR_NOBITS       = 1u << 3,
    REG_ATTR_HAS_ALIGN    = 1u << 4,
    REG_ATTR_HAS_REQUIRES = 1u << 5,
    REG_ATTR_ADDRESS      = 1u << 6,
};

enum {
    CPU_FEAT_ASIMD = 1u << 0,
    CPU_FEAT_SSE2  = 1u << 1,
    CPU_FEAT_SSE41 = 1u << 2,
    CPU_FEAT_AVX   = 1u << 3,
    CPU_FEAT_AVX2  = 1u << 4,
    CPU_FEAT_FMA3  = 1u << 5,
};

typedef struct {
    uint64_t offset;  /* byte offset within this region/section */
    uint32_t r_type;  /* architecture-specific ELF64 relocation type */
    int sym_idx;      /* index into ctx->syms */
    int64_t addend;   /* RELA addend */
} ObjReloc;

typedef struct RegionParam {
    char *name;
    Expr *default_expr;       /* optional default, in the declaring module */
    int arg_module_idx;       /* -1 until explicitly bound at emit */
    int arg_scope_idx;
    int arg_region_idx;       /* caller parameter region active at emit, or -1 */
    Expr *arg_expr;           /* expression, in the emitting module */
    bool evaluating;          /* cycle guard for parameter/default evaluation */
} RegionParam;

typedef struct {
    int module_idx;
    char *name;
    bool emitted;
    bool from_import;
    bool has_attrs;
    uint32_t attrs;
    uint32_t req_features; /* explicit CPU_FEAT_* mask from requires=... */
    uint64_t align;        /* explicit align=N (default 1) */
    Expr *address_expr;    /* absolute address base for a non-emitting address region */
    int address_module_idx;
    int address_scope_idx;
    RegionParam *params;
    size_t param_len, param_cap;
    SrcLoc first_loc;
    Stmt *stmts;
    size_t stmt_len, stmt_cap;
    AssertCheck *asserts;
    size_t assert_len, assert_cap;
    MatchCaseCheck *match_cases;
    size_t match_case_len, match_case_cap;
    MatchWhenArmMeta *match_arms;
    size_t match_arm_len, match_arm_cap;
    /* Populated in FMT_ELF64_OBJ mode */
    ByteBuf data;
    uint64_t nobits_size;
    ObjReloc *relocs;
    size_t reloc_len, reloc_cap;
} Region;

struct AsmContext {
    Arch arch;
    OutputFormat output_format;
    uint64_t org;
    bool has_org;
    bool org_blocked;

    Module *modules;
    size_t mod_len, mod_cap;

    Symbol *syms;
    size_t sym_len, sym_cap;

    Stmt *stmts;
    size_t stmt_len, stmt_cap;

    Region *regions;
    size_t region_len, region_cap;
    int active_region_idx; /* -1 when emitting to ctx->stmts, else index into ctx->regions */
    int emit_region_idx;   /* >= 0 during per-region layout/emit in FMT_ELF64_OBJ, else -1 */
    int eval_region_idx;   /* source region whose parameters are active during expression evaluation */

    ShaderDecl *shaders;
    size_t shader_len, shader_cap;

    ExportDecl *exports;
    size_t export_len, export_cap;

    char **inc_dirs;
    size_t inc_dir_len, inc_dir_cap;

    CliDefine *cli_defs;
    size_t cli_def_len, cli_def_cap;

    AssertCheck *asserts;
    size_t assert_len, assert_cap;

    ContractDecl *contracts;
    size_t contract_len, contract_cap;

    FrameConst *frame_consts;
    size_t frame_const_len, frame_const_cap;
    int active_frame_id;
    int next_frame_id;
    int eval_frame_id;

    MatchCaseCheck *match_cases;
    size_t match_case_len, match_case_cap;
    int next_match_id;

    MatchWhenArmMeta *match_arms;
    size_t match_arm_len, match_arm_cap;

    int next_parse_order;
    int next_priv_id;
    FILE *expand_out;    /* optional expansion listing stream (--expand) */
    bool collect_advise; /* true only during `kyogre advise`; default assembly does no guidance work */
    DiagList diags;
};

/* Extension backend primitives exposed by asm_core */
int asm_create_private_label(AsmContext *ctx, int module_idx, SrcLoc loc);
void asm_place_private_label(AsmContext *ctx, int sym_idx, int module_idx,
                             int scope_label_idx, int bits, SrcLoc loc);
int asm_emit_insn_stmt(AsmContext *ctx, int module_idx, int scope_label_idx,
                       int bits, SrcLoc loc, void *insn_data, const char *expand_note);
bool asm_try_expand_mech_insn(AsmContext *ctx, int mod_idx, int cur_scope, int cur_bits,
                              const Token *toks, size_t ntoks, size_t *pos);
bool asm_define_user_label(AsmContext *ctx, int mod_idx, int *cur_scope, int cur_bits,
                           const Token *lt);
bool asm_is_reserved_name(Arch arch, const char *s);
int asm_next_match_id(AsmContext *ctx);
void asm_record_match_case(AsmContext *ctx, MatchCaseCheck mc);
void asm_record_match_arm(AsmContext *ctx, MatchWhenArmMeta ma);
Stmt *asm_stmt_at(AsmContext *ctx, size_t idx);
size_t asm_stmt_count(const AsmContext *ctx);
void asm_add_include_dir(AsmContext *ctx, const char *dir);
bool asm_add_define(AsmContext *ctx, const char *name, I128 val);

/* Context lifecycle */
void asm_init(AsmContext *ctx, Arch arch);
void asm_free(AsmContext *ctx);

/* Assemble from file on disk or from in-memory source (for tests) */
bool asm_assemble_file(AsmContext *ctx, const char *root_path, ByteBuf *out_bin);
bool asm_assemble_memory(AsmContext *ctx, const char *virtual_path,
                         const char *src, size_t src_len, ByteBuf *out_bin);

/* Expression evaluation helper used by backends */
bool asm_eval_expr(AsmContext *ctx, const Expr *e,
                   int module_idx, int scope_label_idx, uint64_t dollar_addr,
                   bool allow_unresolved, bool *had_unresolved,
                   EvalResult *out);

/* Utility: look up symbol address by name (for tests) */
bool asm_lookup_symbol(const AsmContext *ctx, const char *mod_name, const char *sym_name,
                       uint64_t *out_addr);

/* Relocation hooks for backends in FMT_ELF64_OBJ mode */
void asm_emit_obj_reloc(AsmContext *ctx, uint64_t offset, uint32_t r_type,
                        int sym_idx, int64_t addend);
bool asm_symbol_needs_reloc(const AsmContext *ctx, int cur_region_idx,
                            int sym_idx, bool is_pc_rel);

/* Emission transparency: byte-exact memory map (--map) and expanded source listing (--list) */
void asm_write_map(const AsmContext *ctx, const ByteBuf *bin, FILE *out);
void asm_write_listing(const AsmContext *ctx, const ByteBuf *bin, FILE *out);

/* Reserved keyword check */
bool asm_is_directive(const char *s);

#endif /* KYOGRE_ASM_CORE_H */
