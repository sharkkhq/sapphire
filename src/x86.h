#ifndef KYOGRE_X86_H
#define KYOGRE_X86_H

#include "asm_core.h"

/* x86 Register classes */
typedef enum {
    X86_REG_NONE = 0,
    X86_REG_GP8,    /* al..bl, spl..dil, r8b..r15b (index 0..15) */
    X86_REG_GP8H,   /* ah=4, ch=5, dh=6, bh=7 */
    X86_REG_GP16,   /* ax..r15w (index 0..15) */
    X86_REG_GP32,   /* eax..r15d (index 0..15) */
    X86_REG_GP64,   /* rax..r15 (index 0..15) */
    X86_REG_SEG,    /* es=0, cs=1, ss=2, ds=3, fs=4, gs=5 */
    X86_REG_CR,     /* cr0..cr15 */
    X86_REG_DR,     /* dr0..dr15 */
    X86_REG_XMM,    /* xmm0..xmm15 */
    X86_REG_YMM,    /* ymm0..ymm15 */
    X86_REG_RIP,    /* rip / eip */
} X86RegClass;

typedef struct {
    X86RegClass cls;
    int num; /* hardware encoding 0..15 */
} X86Reg;

typedef enum {
    X86_OP_NONE = 0,
    X86_OP_REG,
    X86_OP_MEM,
    X86_OP_IMM,
    X86_OP_FAR_PTR, /* selector:offset */
} X86OpKind;

typedef enum {
    X86_ADDR_MODE_AUTO = 0,
    X86_ADDR_MODE_ABS,
    X86_ADDR_MODE_REL,
} X86AddrMode;

typedef enum {
    X86_BR_AUTO = 0,
    X86_BR_SHORT,
    X86_BR_NEAR,
} X86BranchHint;

typedef struct {
    X86OpKind kind;
    SrcLoc loc;
    int size_hint; /* 0=unspecified, 1=byte, 2=word, 4=dword, 8=qword, 16=oword/xmmword */
    X86BranchHint br_hint;

    /* REG */
    X86Reg reg;

    /* MEM */
    int seg_override; /* -1=none, 0..5 = es,cs,ss,ds,fs,gs */
    X86AddrMode addr_mode;
    X86Reg base;
    X86Reg index;
    int scale; /* 1, 2, 4, 8 */
    Expr *disp;

    /* IMM */
    Expr *imm;

    /* FAR_PTR */
    Expr *far_seg;
    Expr *far_off;
} X86Operand;

typedef struct {
    SrcLoc loc;
    char *mnemonic; /* lowercased */
    bool pfx_lock;
    int pfx_rep;    /* 0=none, 1=rep/repe/repz (F3), 2=repne/repnz (F2) */
    int pfx_asize;  /* 0=none, 16, 32, 64 */
    int pfx_osize;  /* 0=none, 16, 32, 64 */
    X86Operand ops[4];
    int op_count;
} X86Insn;

/* Reserved register name check */
bool x86_is_reserved_reg(const char *name);
bool x86_parse_reg(const char *name, X86Reg *out);

/* Assembler backend hooks */
X86Insn *x86_parse_insn(const Token *toks, size_t ntoks, size_t *pos,
                        int bits, DiagList *diags);
void x86_insn_free(X86Insn *insn);

/*
 * Encode or measure an x86 instruction.
 * - If emit_buf != NULL, emits final bytes and reports all range/encoding errors.
 * - If emit_buf == NULL (layout pass): computes size into *out_size, and if
 *   is_auto_branch && !relaxed_wide && displacement overflows int8, sets *needs_widen = true.
 */
bool x86_encode_insn(AsmContext *ctx, const Stmt *stmt, const X86Insn *insn,
                     bool relaxed_wide, bool allow_unresolved,
                     ByteBuf *emit_buf, uint64_t *out_size, bool *needs_widen);

/* Disassembler API */
typedef struct {
    int bits;         /* 16, 32, or 64 */
    uint64_t org;     /* base image address */
    bool source_mode; /* true = re-assemblable source, false = listing */
} X86DisasmOpts;

size_t x86_disasm_one(const uint8_t *code, size_t len, uint64_t pc, int bits,
                      char *out_text, size_t out_cap);
void x86_disasm_buffer(const uint8_t *code, size_t len, const X86DisasmOpts *opts, FILE *out);

#endif /* KYOGRE_X86_H */
