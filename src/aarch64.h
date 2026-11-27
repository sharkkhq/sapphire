#ifndef KYOGRE_AARCH64_H
#define KYOGRE_AARCH64_H

#include "asm_core.h"

typedef enum {
    A64_REG_NONE = 0,
    A64_REG_X,    /* x0..x30 (0..30), xzr (31) */
    A64_REG_W,    /* w0..w30 (0..30), wzr (31) */
    A64_REG_SP,   /* sp (31) */
    A64_REG_WSP,  /* wsp (31) */
    A64_REG_SYS,  /* system register encoding (16-bit: op0:2 op1:3 crn:4 crm:4 op2:3) */
    A64_REG_B,    /* b0..b31 (8-bit scalar FP/SIMD) */
    A64_REG_H,    /* h0..h31 (16-bit scalar FP/SIMD) */
    A64_REG_S,    /* s0..s31 (32-bit scalar FP/SIMD) */
    A64_REG_D,    /* d0..d31 (64-bit scalar FP/SIMD) */
    A64_REG_Q,    /* q0..q31 (128-bit scalar FP/SIMD) */
    A64_REG_V,    /* v0..v31 (vector register with arrangement or lane) */
} A64RegClass;

typedef enum {
    A64_ARR_NONE = 0,
    A64_ARR_8B,
    A64_ARR_16B,
    A64_ARR_4H,
    A64_ARR_8H,
    A64_ARR_2S,
    A64_ARR_4S,
    A64_ARR_1D,
    A64_ARR_2D,
} A64VecArr;

typedef struct {
    A64RegClass cls;
    uint32_t num;
    A64VecArr arr;  /* for A64_REG_V vector arrangement */
    bool has_lane;  /* true for vN.b[i]/h[i]/s[i]/d[i] */
    int lane_sz;    /* 0=b, 1=h, 2=s, 3=d */
    int lane_idx;   /* element index */
} A64Reg;

typedef enum {
    A64_SHIFT_NONE = 0,
    A64_SHIFT_LSL,
    A64_SHIFT_LSR,
    A64_SHIFT_ASR,
    A64_SHIFT_ROR,
    A64_EXT_UXTB,
    A64_EXT_UXTH,
    A64_EXT_UXTW,
    A64_EXT_UXTX,
    A64_EXT_SXTB,
    A64_EXT_SXTH,
    A64_EXT_SXTW,
    A64_EXT_SXTX,
} A64ModKind;

typedef enum {
    A64_OP_NONE = 0,
    A64_OP_REG,
    A64_OP_IMM,
    A64_OP_FIMM,   /* floating-point immediate (e.g. #0.0, #1.5) */
    A64_OP_MEM,
    A64_OP_MOD,    /* standalone shift/extend modifier like lsl #12 or sxtw #2 */
    A64_OP_COND,   /* condition code operand (e.g. for csel, ccmp, fcsel) */
    A64_OP_BARRIER,/* barrier option (sy, ish, etc.) or pstatefield (daifset/daifclr/spsel) */
    A64_OP_VLIST,  /* vector register list {v0.16b, v1.16b} for ld1/st1 */
} A64OpKind;

typedef enum {
    A64_MEM_OFFSET = 0, /* [Xn] or [Xn, #imm] */
    A64_MEM_PRE,        /* [Xn, #imm]! */
    A64_MEM_POST,       /* [Xn], #imm */
    A64_MEM_POST_REG,   /* [Xn], Xm (for ld1/st1) */
    A64_MEM_REG,        /* [Xn, Xm/Wm {, mod #amt}] */
} A64MemMode;

typedef struct {
    A64OpKind kind;
    SrcLoc loc;

    /* REG */
    A64Reg reg;

    /* IMM */
    Expr *imm;

    /* FIMM */
    double fval;
    bool fneg_zero;

    /* VLIST */
    uint32_t vlist_first;
    int vlist_count;
    A64VecArr vlist_arr;

    /* MEM */
    A64MemMode mem_mode;
    A64Reg base;
    A64Reg index;
    Expr *offset;
    A64ModKind mem_mod;
    Expr *mem_mod_amt;

    /* MOD */
    A64ModKind mod_kind;
    Expr *mod_amt;

    /* COND (0..15) */
    int cond;

    /* BARRIER / PSTATE */
    char *ident;
} A64Operand;

typedef struct {
    SrcLoc loc;
    char *mnemonic; /* lowercased, including .cond for b.eq etc. */
    A64Operand ops[5];
    int op_count;
} A64Insn;

/* Shared helpers (bitmask immediates, condition codes, sysregs) */
bool a64_is_reserved_reg(const char *name);
bool a64_parse_reg(const char *name, A64Reg *out);
bool a64_parse_sysreg(const char *name, uint32_t *out_enc);
const char *a64_sysreg_name(uint32_t enc, char *buf, size_t buf_sz);
int a64_parse_cond(const char *s);
const char *a64_cond_name(int cond);
bool a64_encode_bitmask_imm(uint64_t val, int reg_bits, uint32_t *out_n,
                            uint32_t *out_immr, uint32_t *out_imms);
bool a64_decode_bitmask_imm(uint32_t n, uint32_t immr, uint32_t imms,
                            int reg_bits, uint64_t *out_val);

/* Assembler backend hooks */
A64Insn *a64_parse_insn(const Token *toks, size_t ntoks, size_t *pos, DiagList *diags);
void a64_insn_free(A64Insn *insn);
bool a64_encode_insn(AsmContext *ctx, const Stmt *stmt, const A64Insn *insn,
                     bool allow_unresolved, ByteBuf *emit_buf);

/* Disassembler API */
typedef struct {
    uint64_t org;
    bool source_mode;
} A64DisasmOpts;

void a64_disasm_one(uint32_t word, uint64_t pc, char *out_text, size_t out_cap);
void a64_disasm_buffer(const uint8_t *code, size_t len, const A64DisasmOpts *opts, FILE *out);

#endif /* KYOGRE_AARCH64_H */
