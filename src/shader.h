#ifndef KYOGRE_SHADER_H
#define KYOGRE_SHADER_H

#include "common.h"
#include "expr.h"
#include "lexer.h"

/* Portable 8-byte Compute Shader IR instruction (matches std/gpu/shader_ir.asm) */
enum {
    SH_VREG_MAX     = 32,
    SH_BUF_MAX      = 4,
    SH_UNIF_MAX     = 8,
    SH_CF_MAX_DEPTH = 16,

    SH_CMP_LT    = 0,
    SH_CMP_LE    = 1,
    SH_CMP_GT    = 2,
    SH_CMP_GE    = 3,
    SH_CMP_EQ    = 4,
    SH_CMP_NE    = 5,
    SH_CMP_COUNT = 6,

    SH_CMPTYPE_U32   = 0,
    SH_CMPTYPE_F32   = 1,
    SH_CMPTYPE_S32   = 2,
    SH_CMPTYPE_COUNT = 3,

    SH_SYS_LOCAL_ID_X  = 0,
    SH_SYS_LOCAL_ID_Y  = 1,
    SH_SYS_LOCAL_ID_Z  = 2,
    SH_SYS_WG_ID_X     = 3,
    SH_SYS_WG_ID_Y     = 4,
    SH_SYS_WG_ID_Z     = 5,
    SH_SYS_GLOBAL_ID_X = 6,
    SH_SYS_GLOBAL_ID_Y = 7,
    SH_SYS_GLOBAL_ID_Z = 8,
    SH_SYS_COUNT       = 9,

    SH_OP_END         = 0,
    SH_OP_MOV_IMM     = 1,
    SH_OP_MOV_UNIFORM = 2,
    SH_OP_MOV_SYS     = 3,
    SH_OP_ADD_U32     = 4,
    SH_OP_SUB_U32     = 5,
    SH_OP_MUL_U32     = 6,
    SH_OP_AND_U32     = 7,
    SH_OP_OR_U32      = 8,
    SH_OP_XOR_U32     = 9,
    SH_OP_SHL_U32_IMM = 10,
    SH_OP_SHR_U32_IMM = 11,
    SH_OP_ADD_U32_IMM = 12,
    SH_OP_AND_U32_IMM = 13,
    SH_OP_OR_U32_IMM  = 14,
    SH_OP_STORE_U32   = 15,
    SH_OP_LOAD_U32    = 16,
    SH_OP_MOV_REG     = 17,
    SH_OP_FADD        = 18,
    SH_OP_FSUB        = 19,
    SH_OP_FMUL        = 20,
    SH_OP_FMIN        = 21,
    SH_OP_FMAX        = 22,
    SH_OP_FMA         = 23,
    SH_OP_FNEG        = 24,
    SH_OP_FABS        = 25,
    SH_OP_FRCP        = 26,
    SH_OP_FRSQ        = 27,
    SH_OP_FSQRT       = 28,
    SH_OP_FFLOOR      = 29,
    SH_OP_U32_TO_F32  = 30,
    SH_OP_F32_TO_U32  = 31,
    SH_OP_S32_TO_F32  = 32,
    SH_OP_F32_TO_S32  = 33,
    SH_OP_IF          = 34,
    SH_OP_ELSE        = 35,
    SH_OP_ENDIF       = 36,
    SH_OP_WHILE_BEGIN = 37,
    SH_OP_WHILE_COND  = 38,
    SH_OP_WHILE_END   = 39,
};

typedef struct {
    uint8_t  op;
    uint8_t  dst;
    uint8_t  src0;
    uint8_t  src1;
    uint32_t imm32;
} ShaderIrOp;

typedef struct {
    int        module_idx;
    char      *name;
    SrcLoc     loc;
    uint32_t   local_x;
    uint32_t   local_y;
    uint32_t   local_z;
    uint32_t   num_bufs;
    ShaderIrOp *ops;
    size_t     op_len;
    size_t     op_cap;
} ShaderDecl;

typedef struct {
    uint64_t code_bytes;
    uint32_t instr_units;
    uint32_t full_regs;
    uint32_t const_vec4s;
    uint32_t buf_cbase;
    uint32_t user_cbase;
    uint32_t op_count;
    uint32_t num_bufs;
    uint32_t local_x;
    uint32_t local_y;
    uint32_t local_z;
    uint32_t branchstack;
} ShaderArtifactMeta;

typedef bool (*ShaderEvalConstFn)(void *ud, const Expr *e, I128 *out);

void shader_decl_free(ShaderDecl *sh);

bool shader_parse_decl(const Token *toks, size_t ntoks, size_t *pos,
                       int mod_idx, ShaderEvalConstFn eval_fn, void *eval_ud,
                       DiagList *diags, ShaderDecl *out_decl);

bool shader_lower_target(const ShaderDecl *sh, const char *target_name,
                         ByteBuf *out_bytes, ShaderArtifactMeta *out_meta,
                         DiagList *diags, SrcLoc emit_loc);

#endif /* KYOGRE_SHADER_H */
