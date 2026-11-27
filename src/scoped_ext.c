#include "scoped_ext.h"
#include "aarch64.h"
#include "x86.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ==== Complete Per-Target Machine-Effect Contract Registry ==== */

static const ExtContract EXT_CONTRACTS[] = {
    /* Core: zero-byte delimiters & aliases */
    { "do_end_x64", "core",
      "do ... end on x86-64 (64-bit mode)",
      "0 wrapper instructions; body expansion verbatim",
      "none (delimiters)", "none", "none", "none", "none", "sequential fallthrough" },
    { "do_end_a64", "core",
      "do ... end on AArch64",
      "0 wrapper instructions; body expansion verbatim",
      "none (delimiters)", "none", "none", "none", "none", "sequential fallthrough" },
    { "let_x64", "core",
      "let name @ r64 on x86-64 (eligible 64-bit GP reg excluding rsp)",
      "0 instructions",
      "none", "none", "none", "none", "none", "sequential" },
    { "let_a64", "core",
      "let name @ Xr on AArch64 (x0..x30 excluding sp, xzr)",
      "0 instructions",
      "none", "none", "none", "none", "none", "sequential" },

    /* Core: register moves & arithmetic */
    { "mov_x64", "core",
      "d = s on x86-64 (eligible r64)",
      "mov d, s (1 instruction)",
      "read s -> write full 64-bit d", "none / preserved", "none", "none", "none", "sequential" },
    { "mov_a64", "core",
      "d = s on AArch64 (eligible Xr)",
      "mov Xd, Xs (1 instruction)",
      "read Xs -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "add_reg_x64", "core",
      "d = d + s on x86-64",
      "add d, s (1 instruction)",
      "read d, s -> write full 64-bit d mod 2^64", "read none; CF,PF,AF,ZF,SF,OF computed", "none", "none", "none", "sequential" },
    { "add_reg_a64", "core",
      "d = d + s on AArch64",
      "add Xd, Xd, Xs (1 instruction)",
      "read Xd, Xs -> write full 64-bit Xd mod 2^64", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "sub_reg_x64", "core",
      "d = d - s on x86-64",
      "sub d, s (1 instruction)",
      "read d, s -> write full 64-bit d mod 2^64", "read none; CF,PF,AF,ZF,SF,OF computed", "none", "none", "none", "sequential" },
    { "sub_reg_a64", "core",
      "d = d - s on AArch64",
      "sub Xd, Xd, Xs (1 instruction)",
      "read Xd, Xs -> write full 64-bit Xd mod 2^64", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "add_imm_x64", "core",
      "d = d + k on x86-64 (nonnegative k in [0, 0x7fffffff])",
      "add d, k (1 instruction)",
      "read d -> write full 64-bit d", "read none; CF,PF,AF,ZF,SF,OF computed", "none", "none", "none", "sequential" },
    { "add_imm_a64", "core",
      "d = d + k on AArch64 (k in 0..4095 or (0..4095)<<12)",
      "add Xd, Xd, #k (1 instruction)",
      "read Xd -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "sub_imm_x64", "core",
      "d = d - k on x86-64 (nonnegative k in [0, 0x7fffffff])",
      "sub d, k (1 instruction)",
      "read d -> write full 64-bit d", "read none; CF,PF,AF,ZF,SF,OF computed", "none", "none", "none", "sequential" },
    { "sub_imm_a64", "core",
      "d = d - k on AArch64 (k in 0..4095 or (0..4095)<<12)",
      "sub Xd, Xd, #k (1 instruction)",
      "read Xd -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },

    /* Core + Stage 1: memory loads & stores (8, 16, 32, 64) */
    { "load8_x64", "core",
      "d = mem8[p] on x86-64",
      "movzx d32, byte [p] (1 instruction)",
      "read p -> write full 64-bit d (zero-extended)", "none / preserved", "1 8-bit read at incoming p", "none", "none", "sequential" },
    { "load8_a64", "core",
      "d = mem8[p] on AArch64",
      "ldrb Wd, [Xp] (1 instruction)",
      "read Xp -> write full 64-bit Xd (zero-extended)", "none / NZCV preserved", "1 8-bit read at incoming Xp", "none", "none", "sequential" },
    { "store8_x64", "core",
      "mem8[p] = s on x86-64",
      "mov byte [p], s8 (1 instruction)",
      "read p, low 8 bits of s -> none", "none / preserved", "1 8-bit write at incoming p", "none", "none", "sequential" },
    { "store8_a64", "core",
      "mem8[p] = s on AArch64",
      "strb Ws, [Xp] (1 instruction)",
      "read Xp, low 8 bits of Xs -> none", "none / NZCV preserved", "1 8-bit write at incoming Xp", "none", "none", "sequential" },
    { "load16_x64", "stage1",
      "d = mem16[p] on x86-64",
      "movzx d32, word [p] (1 instruction)",
      "read p -> write full 64-bit d (zero-extended)", "none / preserved", "1 16-bit read at incoming p", "none", "none", "sequential" },
    { "load16_a64", "stage1",
      "d = mem16[p] on AArch64",
      "ldrh Wd, [Xp] (1 instruction)",
      "read Xp -> write full 64-bit Xd (zero-extended)", "none / NZCV preserved", "1 16-bit read at incoming Xp", "none", "none", "sequential" },
    { "store16_x64", "stage1",
      "mem16[p] = s on x86-64",
      "mov word [p], s16 (1 instruction)",
      "read p, low 16 bits of s -> none", "none / preserved", "1 16-bit write at incoming p", "none", "none", "sequential" },
    { "store16_a64", "stage1",
      "mem16[p] = s on AArch64",
      "strh Ws, [Xp] (1 instruction)",
      "read Xp, low 16 bits of Xs -> none", "none / NZCV preserved", "1 16-bit write at incoming Xp", "none", "none", "sequential" },
    { "load32_x64", "stage1",
      "d = mem32[p] on x86-64",
      "mov d32, dword [p] (1 instruction)",
      "read p -> write full 64-bit d (zero-extended)", "none / preserved", "1 32-bit read at incoming p", "none", "none", "sequential" },
    { "load32_a64", "stage1",
      "d = mem32[p] on AArch64",
      "ldr Wd, [Xp] (1 instruction)",
      "read Xp -> write full 64-bit Xd (zero-extended)", "none / NZCV preserved", "1 32-bit read at incoming Xp", "none", "none", "sequential" },
    { "store32_x64", "stage1",
      "mem32[p] = s on x86-64",
      "mov dword [p], s32 (1 instruction)",
      "read p, low 32 bits of s -> none", "none / preserved", "1 32-bit write at incoming p", "none", "none", "sequential" },
    { "store32_a64", "stage1",
      "mem32[p] = s on AArch64",
      "str Ws, [Xp] (1 instruction)",
      "read Xp, low 32 bits of Xs -> none", "none / NZCV preserved", "1 32-bit write at incoming Xp", "none", "none", "sequential" },
    { "load64_x64", "core",
      "d = mem64[p] on x86-64",
      "mov d, qword [p] (1 instruction)",
      "read p -> write full 64-bit d", "none / preserved", "1 64-bit read at incoming p", "none", "none", "sequential" },
    { "load64_a64", "core",
      "d = mem64[p] on AArch64",
      "ldr Xd, [Xp] (1 instruction)",
      "read Xp -> write full 64-bit Xd", "none / NZCV preserved", "1 64-bit read at incoming Xp", "none", "none", "sequential" },
    { "store64_x64", "core",
      "mem64[p] = s on x86-64",
      "mov qword [p], s (1 instruction)",
      "read p, s -> none", "none / preserved", "1 64-bit write at incoming p", "none", "none", "sequential" },
    { "store64_a64", "core",
      "mem64[p] = s on AArch64",
      "str Xs, [Xp] (1 instruction)",
      "read Xp, Xs -> none", "none / NZCV preserved", "1 64-bit write at incoming Xp", "none", "none", "sequential" },

    /* Stage 1: bitwise & shifts */
    { "and_x64", "stage1",
      "d = d & s on x86-64",
      "and d, s (1 instruction)",
      "read d, s -> write full 64-bit d", "read none; SF,ZF,PF computed; CF,OF=0; AF undef", "none", "none", "none", "sequential" },
    { "and_a64", "stage1",
      "d = d & s on AArch64",
      "and Xd, Xd, Xs (1 instruction)",
      "read Xd, Xs -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "or_x64", "stage1",
      "d = d | s on x86-64",
      "or d, s (1 instruction)",
      "read d, s -> write full 64-bit d", "read none; SF,ZF,PF computed; CF,OF=0; AF undef", "none", "none", "none", "sequential" },
    { "or_a64", "stage1",
      "d = d | s on AArch64",
      "orr Xd, Xd, Xs (1 instruction)",
      "read Xd, Xs -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "xor_x64", "stage1",
      "d = d ~ s on x86-64",
      "xor d, s (1 instruction)",
      "read d, s -> write full 64-bit d", "read none; SF,ZF,PF computed; CF,OF=0; AF undef", "none", "none", "none", "sequential" },
    { "xor_a64", "stage1",
      "d = d ~ s on AArch64",
      "eor Xd, Xd, Xs (1 instruction)",
      "read Xd, Xs -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "shl_x64", "stage1",
      "d = d << k on x86-64 (k in 0..63)",
      "shl d, k (1 instruction)",
      "read d -> write full 64-bit d (preserved at k=0)", "k=0: preserved; k=1: CF,SF,ZF,PF,OF computed, AF undef; k=2..63: CF,SF,ZF,PF computed, AF,OF undef", "none", "none", "none", "sequential" },
    { "shl_a64", "stage1",
      "d = d << k on AArch64 (k in 0..63)",
      "lsl Xd, Xd, #k (1 instruction via ubfm)",
      "read Xd -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "shr_x64", "stage1",
      "d = d >> k on x86-64 (k in 0..63)",
      "shr d, k (1 instruction)",
      "read d -> write full 64-bit d (preserved at k=0)", "k=0: preserved; k=1: CF,SF,ZF,PF,OF computed, AF undef; k=2..63: CF,SF,ZF,PF computed, AF,OF undef", "none", "none", "none", "sequential" },
    { "shr_a64", "stage1",
      "d = d >> k on AArch64 (k in 0..63)",
      "lsr Xd, Xd, #k (1 instruction via ubfm)",
      "read Xd -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },

    /* Core + Stage 1: false-branch guards F(g, target) */
    { "guard_nz_x64", "core",
      "F(r ~= 0, target) on x86-64",
      "test r, r; jz target (2 instructions)",
      "read full 64-bit r -> none", "in none / internal ZF; SF,ZF,PF computed, CF=0, OF=0, AF undef", "none", "none", "none", "branch target if r==0 else fallthrough" },
    { "guard_nz_a64", "core",
      "F(r ~= 0, target) on AArch64",
      "cbz Xr, target (1 instruction)",
      "read full 64-bit Xr -> none", "none / NZCV preserved", "none", "none", "none", "branch target if Xr==0 else fallthrough" },
    { "guard_eq0_x64", "core",
      "F(r == 0, target) on x86-64",
      "test r, r; jnz target (2 instructions)",
      "read full 64-bit r -> none", "in none / internal ZF; SF,ZF,PF computed, CF=0, OF=0, AF undef", "none", "none", "none", "branch target if r!=0 else fallthrough" },
    { "guard_eq0_a64", "core",
      "F(r == 0, target) on AArch64",
      "cbnz Xr, target (1 instruction)",
      "read full 64-bit Xr -> none", "none / NZCV preserved", "none", "none", "none", "branch target if Xr!=0 else fallthrough" },
    { "guard_fz_x64", "core",
      "F(flags.z, target) on x86-64",
      "jnz target (1 instruction)",
      "none", "in ZF / preserved", "none", "none", "none", "branch target if ZF==0 else fallthrough" },
    { "guard_fz_a64", "core",
      "F(flags.z, target) on AArch64",
      "b.ne target (1 instruction)",
      "none", "in Z / NZCV preserved", "none", "none", "none", "branch target if Z==0 else fallthrough" },
    { "guard_fc_x64", "stage1",
      "F(flags.c, target) on x86-64",
      "jnc target (1 instruction)",
      "none", "in CF / preserved", "none", "none", "none", "branch target if CF==0 else fallthrough" },
    { "guard_fc_a64", "stage1",
      "F(flags.c, target) on AArch64",
      "b.cc target (1 instruction)",
      "none", "in C / NZCV preserved", "none", "none", "none", "branch target if C==0 else fallthrough" },
    { "guard_fn_x64", "stage1",
      "F(flags.n, target) on x86-64",
      "jns target (1 instruction)",
      "none", "in SF / preserved", "none", "none", "none", "branch target if SF==0 else fallthrough" },
    { "guard_fn_a64", "stage1",
      "F(flags.n, target) on AArch64",
      "b.pl target (1 instruction)",
      "none", "in N / NZCV preserved", "none", "none", "none", "branch target if N==0 else fallthrough" },
    { "guard_fv_x64", "stage1",
      "F(flags.v, target) on x86-64",
      "jno target (1 instruction)",
      "none", "in OF / preserved", "none", "none", "none", "branch target if OF==0 else fallthrough" },
    { "guard_fv_a64", "stage1",
      "F(flags.v, target) on AArch64",
      "b.vc target (1 instruction)",
      "none", "in V / NZCV preserved", "none", "none", "none", "branch target if V==0 else fallthrough" },

    /* Core + Stage 2 + Stage 3: direct jump J & compound control flow */
    { "jump_x64", "stage2",
      "J(target) / break / continue / goto on x86-64",
      "jmp target (1 instruction)",
      "none", "none / preserved", "none", "none", "none", "unconditional direct branch, no link" },
    { "jump_a64", "stage2",
      "J(target) / break / continue / goto on AArch64",
      "b target (1 instruction)",
      "none", "none / NZCV preserved", "none", "none", "none", "unconditional direct branch, no link" },
    { "if_chain", "core+stage2",
      "if g then A [elseif g_i then A_i]* [else E] end on x86-64 / AArch64",
      "F(g,L1), A, [J(exit), L1:, F(g2,L2), A2, ...], [J(exit), Ln:, E], exit:; count = sum(F) + (h-1 + has_else)*J + bodies",
      "from executed guards & bodies only", "from executed guards & bodies only", "from executed bodies only", "none", "none", "structured multi-arm branch to common exit" },
    { "repeat_until", "core",
      "repeat A until g on x86-64 / AArch64",
      "head:, A, test:, F(g, head), exit:; count = A + F",
      "from body & guard only", "from body & guard only", "from body only", "none", "none", "post-tested loop; continue->test, break->exit" },
    { "while_do", "stage2",
      "while g do A end on x86-64 / AArch64",
      "test:, F(g, exit), A, J(test), exit:; count = F + A + 1",
      "from guard & body only", "from guard & body only", "from body only", "none", "none", "pre-tested loop; continue->test, break->exit" },

    /* Ergonomic extensions (#1-#5) */
    { "mov_imm_x64", "stage1",
      "d = k on x86-64 (integer literal or named constant)",
      "mov d, k (1 instruction)",
      "none -> write full 64-bit d", "none / preserved", "none", "none", "none", "sequential" },
    { "mov_imm_a64", "stage1",
      "d = k on AArch64 (single-instruction encodable immediate)",
      "mov Xd, #k (1 instruction: movz/movn/orr)",
      "none -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "mem_off_x64", "stage1",
      "d = memW[p +- expr] / memW[p +- expr] = s on x86-64",
      "mov/movzx with signed 32-bit disp (1 instruction)",
      "read p (and s on store) -> write d on load", "none / preserved", "1 W-bit access at p +- expr", "none", "none", "sequential" },
    { "mem_off_a64", "stage1",
      "d = memW[p +- expr] / memW[p +- expr] = s on AArch64",
      "ldr/ldrb/ldrh/str/strb/strh with scaled uimm12 or unscaled simm9 (1 instruction)",
      "read Xp (and Xs on store) -> write Xd on load", "none / NZCV preserved", "1 W-bit access at Xp +- expr", "none", "none", "sequential" },
    { "compound_update_x64", "stage1",
      "d += rhs, d -= rhs, d &= s, d |= s, d ~= s, d <<= k, d >>= k on x86-64",
      "exact sugar for d = d <op> rhs (1 instruction)",
      "read d (and s) -> write full 64-bit d", "same as underlying ALU/shift instruction", "none", "none", "none", "sequential" },
    { "compound_update_a64", "stage1",
      "d += rhs, d -= rhs, d &= s, d |= s, d ~= s, d <<= k, d >>= k on AArch64",
      "exact sugar for d = d <op> rhs (1 instruction)",
      "read Xd (and Xs) -> write full 64-bit Xd", "none / NZCV preserved", "none", "none", "none", "sequential" },
    { "guard_nflag_x64", "stage1",
      "F(~flags.{z,c,n,v}, target) on x86-64",
      "jz / jc / js / jo target (1 instruction)",
      "none", "in ZF/CF/SF/OF / preserved", "none", "none", "none", "branch target if flag==1 else fallthrough" },
    { "guard_nflag_a64", "stage1",
      "F(~flags.{z,c,n,v}, target) on AArch64",
      "b.eq / b.cs / b.mi / b.vs target (1 instruction)",
      "none", "in Z/C/N/V / NZCV preserved", "none", "none", "none", "branch target if flag==1 else fallthrough" },
    { "guard_cmp_x64", "stage2",
      "F(a ==/!=/<u/<=u/>u/>=u/<s/<=s/>s/>=s rhs, target) on x86-64",
      "cmp a, rhs; jcc target (2 instructions)",
      "read a (and rhs reg) -> none", "clobbers CF,PF,AF,ZF,SF,OF via cmp", "none", "none", "none", "branch target if comparison false else fallthrough" },
    { "guard_cmp_a64", "stage2",
      "F(a ==/!=/<u/<=u/>u/>=u/<s/<=s/>s/>=s rhs, target) on AArch64",
      "cmp Xa, rhs; b.cc target (2 instructions)",
      "read Xa (and rhs reg) -> none", "clobbers NZCV via cmp", "none", "none", "none", "branch target if comparison false else fallthrough" },
    { "match_when_x64", "stage2",
      "match r / when k1, k2 then A ... [else E] end on x86-64",
      "ordered linear cmp/test + jcc chain per arm, J(exit) between arms, no hidden jump table",
      "read r -> none", "does not preserve flags as a construct guarantee (test computes SF/ZF/PF, CF=OF=0, AF undef; cmp computes CF/PF/AF/ZF/SF/OF; live architectural state observed by arm)", "none", "none", "none", "structured multi-way constant dispatch to common exit; no implicit fallthrough" },
    { "match_when_a64", "stage2",
      "match r / when k1, k2 then A ... [else E] end on AArch64",
      "ordered linear cmp/cbz/cbnz + b.cc chain per arm, J(exit) between arms, no hidden jump table",
      "read Xr -> none", "does not preserve flags as a construct guarantee (cbz/cbnz preserves NZCV; cmp modifies NZCV; arm observes exact flag state left by executed comparisons)", "none", "none", "none", "structured multi-way constant dispatch to common exit; no implicit fallthrough" },
    { "match_when_goto_x64", "stage2",
      "match r / when k1, k2 goto L [else goto L2] end on x86-64",
      "test r, r; jz L (for literal 0) or cmp r, k; jz L directly per value; 0 skip/exit branches",
      "read r -> none", "does not preserve flags as a construct guarantee (test vs cmp flag effects remain live architectural state)", "none", "none", "none", "direct conditional branch to explicit label L; fallthrough to next arm on mismatch" },
    { "match_when_goto_a64", "stage2",
      "match r / when k1, k2 goto L [else goto L2] end on AArch64",
      "cbz Xr, L (1 insn for literal 0) or cmp Xr, k; b.eq L (2 insns) directly per value; 0 skip/exit branches",
      "read Xr -> none", "does not preserve flags as a construct guarantee (cbz preserves NZCV; cmp modifies NZCV; live architectural state)", "none", "none", "none", "direct conditional branch to explicit label L; fallthrough to next arm on mismatch" },
};

bool ext_validate_contracts(void) {
    size_t n = sizeof(EXT_CONTRACTS) / sizeof(EXT_CONTRACTS[0]);
    for (size_t i = 0; i < n; i++) {
        const ExtContract *c = &EXT_CONTRACTS[i];
        if (!c->id || !c->id[0]) return false;
        if (!c->stage || !c->stage[0]) return false;
        if (!c->form_target || !c->form_target[0]) return false;
        if (!c->expansion_and_count || !c->expansion_and_count[0]) return false;
        if (!c->regs_rw || !c->regs_rw[0]) return false;
        if (!c->flags_rw || !c->flags_rw[0]) return false;
        if (!c->memory || !c->memory[0]) return false;
        if (!c->scratch || !c->scratch[0]) return false;
        if (!c->stack || !c->stack[0]) return false;
        if (!c->control_flow || !c->control_flow[0]) return false;
    }
    return true;
}

const ExtContract *ext_get_contracts(size_t *out_count) {
    if (out_count) *out_count = sizeof(EXT_CONTRACTS) / sizeof(EXT_CONTRACTS[0]);
    return EXT_CONTRACTS;
}

/* ==== Lexical Scope & Loop Stack ==== */

typedef struct {
    char *name;  /* case-sensitive alias name */
    int reg_num; /* x86: 0..15 (excluding 4); aarch64: 0..30 */
} ExtAlias;

typedef enum {
    BLK_DO,
    BLK_IF,
    BLK_WHILE,
    BLK_REPEAT,
    BLK_MATCH,
} BlockKind;

typedef struct {
    BlockKind kind;
    SrcLoc open_loc;
    size_t alias_mark; /* alias stack depth when block/arm opened */

    /* IF / MATCH */
    int exit_lbl;
    int false_lbl;
    bool has_else;
    bool has_arm;           /* MATCH: true after first 'when' arm */
    bool last_arm_was_then; /* MATCH: true if current open arm is 'when ... then' (has body & false_lbl) */
    bool else_is_goto;      /* MATCH: true if 'else goto L' was used (only 'end' may follow) */
    int match_reg;          /* MATCH: scrutinized register number */
    int match_id;           /* MATCH: unique ID for duplicate-constant validation */
    MatchWhenArmMeta arm_meta; /* MATCH: advise metadata for active 'when ... then' arm */

    /* WHILE / REPEAT */
    int head_lbl;     /* repeat head */
    int test_lbl;     /* continue target */
} ExtBlock;

typedef struct {
    AsmContext *ctx;
    int mod_idx;
    int *cur_scope;
    int cur_bits;

    ExtAlias *aliases;
    size_t alias_len, alias_cap;

    ExtBlock *blocks;
    size_t blk_len, blk_cap;
} ExtEnv;

static void env_free(ExtEnv *env) {
    for (size_t i = 0; i < env->alias_len; i++) free(env->aliases[i].name);
    free(env->aliases);
    free(env->blocks);
}

static void env_pop_aliases(ExtEnv *env, size_t mark) {
    while (env->alias_len > mark) {
        env->alias_len--;
        free(env->aliases[env->alias_len].name);
    }
}

static void env_push_alias(ExtEnv *env, const char *name, int reg_num) {
    if (env->alias_len == env->alias_cap) {
        env->alias_cap = env->alias_cap ? env->alias_cap * 2 : 16;
        env->aliases = xrealloc(env->aliases, env->alias_cap * sizeof(ExtAlias));
    }
    env->aliases[env->alias_len++] = (ExtAlias){ .name = xstrdup(name), .reg_num = reg_num };
}

static void env_push_block(ExtEnv *env, ExtBlock blk) {
    if (env->blk_len == env->blk_cap) {
        env->blk_cap = env->blk_cap ? env->blk_cap * 2 : 16;
        env->blocks = xrealloc(env->blocks, env->blk_cap * sizeof(ExtBlock));
    }
    env->blocks[env->blk_len++] = blk;
}

static ExtBlock *env_find_loop(ExtEnv *env) {
    for (size_t i = env->blk_len; i > 0; i--) {
        BlockKind k = env->blocks[i - 1].kind;
        if (k == BLK_WHILE || k == BLK_REPEAT) return &env->blocks[i - 1];
    }
    return NULL;
}

/* Extension syntax words (case-sensitive? Check case-insensitively to prevent confusion?
 * Wait: spec says "Alias names are case-sensitive and must be distinct from active aliases,
 * register names and the extension's syntax words." Syntax words themselves are lowercase keywords. */
static bool is_ext_keyword(const char *s) {
    static const char *const kws[] = {
        "do", "end", "let", "if", "then", "else", "elseif",
        "repeat", "until", "while", "match", "when", "break", "continue", "goto",
        "flags", "mem8", "mem16", "mem32", "mem64",
    };
    for (size_t i = 0; i < sizeof(kws) / sizeof(kws[0]); i++) {
        if (strcmp(s, kws[i]) == 0) return true;
    }
    return false;
}

static int parse_mem_width(const char *s) {
    if (strcmp(s, "mem8") == 0)  return 8;
    if (strcmp(s, "mem16") == 0) return 16;
    if (strcmp(s, "mem32") == 0) return 32;
    if (strcmp(s, "mem64") == 0) return 64;
    return 0;
}

/* Check if `name` is an eligible physical 64-bit data register */
static bool parse_eligible_phys_reg(Arch arch, const char *name, int *out_reg_num) {
    if (arch == ARCH_X86) {
        X86Reg r;
        if (!x86_parse_reg(name, &r)) return false;
        if (r.cls != X86_REG_GP64) return false;
        if (r.num == 4) return false; /* exclude rsp */
        *out_reg_num = r.num;
        return true;
    } else {
        A64Reg r;
        if (!a64_parse_reg(name, &r)) return false;
        if (r.cls != A64_REG_X) return false;
        if (r.num == 31) return false; /* exclude xzr (sp is A64_REG_SP) */
        *out_reg_num = (int)r.num;
        return true;
    }
}

/* Resolve an extension register operand (active alias first, then eligible physical reg) */
static bool resolve_ext_reg(const ExtEnv *env, const char *name, int *out_reg_num) {
    for (size_t i = env->alias_len; i > 0; i--) {
        if (strcmp(env->aliases[i - 1].name, name) == 0) {
            *out_reg_num = env->aliases[i - 1].reg_num;
            return true;
        }
    }
    return parse_eligible_phys_reg(env->ctx->arch, name, out_reg_num);
}

/* ==== Native Instruction Builders (using the 3-primitive interface) ==== */

static const char *x64_r64_name(int n) {
    static const char *const t[16] = {
        "rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi",
        "r8","r9","r10","r11","r12","r13","r14","r15"
    };
    return t[n & 15];
}
static const char *x64_r32_name(int n) {
    static const char *const t[16] = {
        "eax","ecx","edx","ebx","esp","ebp","esi","edi",
        "r8d","r9d","r10d","r11d","r12d","r13d","r14d","r15d"
    };
    return t[n & 15];
}
static const char *x64_r16_name(int n) {
    static const char *const t[16] = {
        "ax","cx","dx","bx","sp","bp","si","di",
        "r8w","r9w","r10w","r11w","r12w","r13w","r14w","r15w"
    };
    return t[n & 15];
}
static const char *x64_r8_name(int n) {
    static const char *const t[16] = {
        "al","cl","dl","bl","spl","bpl","sil","dil",
        "r8b","r9b","r10b","r11b","r12b","r13b","r14b","r15b"
    };
    return t[n & 15];
}

static X86Insn *x64_new(const char *mnem, SrcLoc loc) {
    X86Insn *ins = xcalloc(1, sizeof(X86Insn));
    ins->loc = loc;
    ins->mnemonic = xstrdup(mnem);
    return ins;
}

static X86Operand x64_op_reg(X86RegClass cls, int num, SrcLoc loc) {
    X86Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = X86_OP_REG;
    o.loc = loc;
    o.seg_override = -1;
    o.reg = (X86Reg){ cls, num };
    return o;
}

static X86Operand x64_op_mem_base(int base_num, int size_bytes, SrcLoc loc) {
    X86Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = X86_OP_MEM;
    o.loc = loc;
    o.seg_override = -1;
    o.size_hint = size_bytes;
    o.base = (X86Reg){ X86_REG_GP64, base_num };
    o.scale = 1;
    return o;
}

static X86Operand x64_op_imm_expr(Expr *e, SrcLoc loc) {
    X86Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = X86_OP_IMM;
    o.loc = loc;
    o.seg_override = -1;
    o.imm = e;
    return o;
}

static A64Insn *a64_new(const char *mnem, SrcLoc loc) {
    A64Insn *ins = xcalloc(1, sizeof(A64Insn));
    ins->loc = loc;
    ins->mnemonic = xstrdup(mnem);
    return ins;
}

static A64Operand a64_op_reg(A64RegClass cls, uint32_t num, SrcLoc loc) {
    A64Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = A64_OP_REG;
    o.loc = loc;
    o.reg = (A64Reg){ .cls = cls, .num = num };
    return o;
}

static A64Operand a64_op_mem_base(uint32_t base_num, SrcLoc loc) {
    A64Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = A64_OP_MEM;
    o.loc = loc;
    o.mem_mode = A64_MEM_OFFSET;
    o.base = (A64Reg){ .cls = A64_REG_X, .num = base_num };
    return o;
}

static A64Operand a64_op_imm_expr(Expr *e, SrcLoc loc) {
    A64Operand o;
    memset(&o, 0, sizeof(o));
    o.kind = A64_OP_IMM;
    o.loc = loc;
    o.imm = e;
    return o;
}

static int emit_x64(ExtEnv *env, X86Insn *ins, const char *note) {
    int idx = asm_emit_insn_stmt(env->ctx, env->mod_idx, *env->cur_scope, env->cur_bits,
                                 ins->loc, ins, note);
    Stmt *st = asm_stmt_at(env->ctx, (size_t)idx);
    st->from_sugar = true;
    if (env->ctx->collect_advise) {
        st->adv.origin = EXT_ORIG_EXT_OTHER;
    }
    return idx;
}

static int emit_a64(ExtEnv *env, A64Insn *ins, const char *note) {
    int idx = asm_emit_insn_stmt(env->ctx, env->mod_idx, *env->cur_scope, env->cur_bits,
                                 ins->loc, ins, note);
    Stmt *st = asm_stmt_at(env->ctx, (size_t)idx);
    st->from_sugar = true;
    if (env->ctx->collect_advise) {
        st->adv.origin = EXT_ORIG_EXT_OTHER;
    }
    return idx;
}

/* Direct unconditional jump J(priv_lbl) or J(user_expr) */
static void emit_jump_expr(ExtEnv *env, Expr *tgt, SrcLoc loc, const char *note) {
    if (env->ctx->arch == ARCH_X86) {
        X86Insn *ins = x64_new("jmp", loc);
        ins->ops[0] = x64_op_imm_expr(tgt, loc);
        ins->op_count = 1;
        emit_x64(env, ins, note);
    } else {
        A64Insn *ins = a64_new("b", loc);
        ins->ops[0] = a64_op_imm_expr(tgt, loc);
        ins->op_count = 1;
        emit_a64(env, ins, note);
    }
}

static void emit_jump_priv(ExtEnv *env, int priv_lbl, SrcLoc loc) {
    char note[64];
    snprintf(note, sizeof(note), "%s .L%d",
             env->ctx->arch == ARCH_X86 ? "jmp" : "b", priv_lbl);
    emit_jump_expr(env, expr_make_priv_sym(priv_lbl, loc), loc, note);
}

/* ==== Guards F(g, target) ==== */

typedef enum {
    GUARD_REG_NE0 = 0,
    GUARD_REG_EQ0,
    GUARD_FLAG_Z,
    GUARD_FLAG_C,
    GUARD_FLAG_N,
    GUARD_FLAG_V,
    GUARD_NFLAG_Z,
    GUARD_NFLAG_C,
    GUARD_NFLAG_N,
    GUARD_NFLAG_V,
    GUARD_CMP_EQ,
    GUARD_CMP_NE,
    GUARD_CMP_ULT,
    GUARD_CMP_ULE,
    GUARD_CMP_UGT,
    GUARD_CMP_UGE,
    GUARD_CMP_SLT,
    GUARD_CMP_SLE,
    GUARD_CMP_SGT,
    GUARD_CMP_SGE,
} GuardKind;

typedef struct {
    GuardKind kind;
    int reg_num;
    const char *reg_text; /* authored alias or reg name for register guards */
    bool rhs_is_reg;
    int rhs_reg;
    Expr *rhs_expr;       /* owned until emitted or freed on parse error */
    SrcLoc loc;
} ExtGuard;

static bool is_guard_terminator(const Token *toks, size_t ntoks, size_t pos) {
    if (pos >= ntoks) return true;
    TokenKind k = toks[pos].kind;
    if (k == TOK_NEWLINE || k == TOK_EOF) return true;
    if (k == TOK_IDENT && (strcmp(toks[pos].text, "then") == 0 || strcmp(toks[pos].text, "do") == 0)) {
        return true;
    }
    return false;
}

static bool parse_guard(ExtEnv *env, const Token *toks, size_t ntoks, size_t *pos,
                        ExtGuard *out) {
    memset(out, 0, sizeof(*out));
    out->reg_num = -1;
    out->rhs_reg = -1;
    if (*pos >= ntoks) {
        diag_error(&env->ctx->diags, toks[ntoks ? ntoks - 1 : 0].loc,
                   "expected guard condition");
        return false;
    }
    const Token *t0 = &toks[*pos];
    out->loc = t0->loc;

    /* Negated flag guard: ~flags.<bit> */
    if (t0->kind == TOK_TILDE) {
        if (*pos + 3 >= ntoks || toks[*pos + 1].kind != TOK_IDENT ||
            strcmp(toks[*pos + 1].text, "flags") != 0 ||
            toks[*pos + 2].kind != TOK_DOT || toks[*pos + 3].kind != TOK_IDENT) {
            diag_error(&env->ctx->diags, t0->loc, "expected '~flags.z', '~flags.c', '~flags.n', or '~flags.v'");
            return false;
        }
        const char *bit = toks[*pos + 3].text;
        if (strcmp(bit, "z") == 0) out->kind = GUARD_NFLAG_Z;
        else if (strcmp(bit, "c") == 0) out->kind = GUARD_NFLAG_C;
        else if (strcmp(bit, "n") == 0) out->kind = GUARD_NFLAG_N;
        else if (strcmp(bit, "v") == 0) out->kind = GUARD_NFLAG_V;
        else {
            diag_error(&env->ctx->diags, toks[*pos + 3].loc,
                       "unknown flag guard '~flags.%s' (expected z, c, n, or v)", bit);
            return false;
        }
        *pos += 4;
        return true;
    }

    if (t0->kind != TOK_IDENT) {
        diag_error(&env->ctx->diags, t0->loc,
                   "expected guard condition (comparison or flags.z/c/n/v)");
        return false;
    }

    /* flags.<bit> */
    if (strcmp(t0->text, "flags") == 0) {
        if (*pos + 2 >= ntoks || toks[*pos + 1].kind != TOK_DOT ||
            toks[*pos + 2].kind != TOK_IDENT) {
            diag_error(&env->ctx->diags, t0->loc, "expected 'flags.z', 'flags.c', 'flags.n', or 'flags.v'");
            return false;
        }
        const char *bit = toks[*pos + 2].text;
        if (strcmp(bit, "z") == 0) out->kind = GUARD_FLAG_Z;
        else if (strcmp(bit, "c") == 0) out->kind = GUARD_FLAG_C;
        else if (strcmp(bit, "n") == 0) out->kind = GUARD_FLAG_N;
        else if (strcmp(bit, "v") == 0) out->kind = GUARD_FLAG_V;
        else {
            diag_error(&env->ctx->diags, toks[*pos + 2].loc,
                       "unknown flag guard 'flags.%s' (expected z, c, n, or v)", bit);
            return false;
        }
        *pos += 3;
        return true;
    }

    /* Register comparison guard: r == rhs | r ~= rhs | r <u/<=u/>u/>=u/<s/<=s/>s/>=s rhs */
    int rnum = 0;
    if (!resolve_ext_reg(env, t0->text, &rnum)) {
        diag_error(&env->ctx->diags, t0->loc,
                   "'%s' is not an eligible 64-bit register or active alias in guard", t0->text);
        return false;
    }
    out->reg_num = rnum;
    out->reg_text = t0->text;
    (*pos)++;
    if (*pos >= ntoks) {
        diag_error(&env->ctx->diags, t0->loc, "expected comparison operator in guard");
        return false;
    }

    TokenKind op = toks[*pos].kind;
    SrcLoc op_loc = toks[*pos].loc;
    if (op == TOK_EQEQ || op == TOK_NEQ) {
        (*pos)++;
        /* Preserve exact zero-guard fast path (`r == 0`, `r ~= 0`) -> test/cbz/cbnz */
        if (*pos < ntoks && toks[*pos].kind == TOK_INT && i128_is_zero(toks[*pos].int_val) &&
            is_guard_terminator(toks, ntoks, *pos + 1)) {
            out->kind = (op == TOK_NEQ) ? GUARD_REG_NE0 : GUARD_REG_EQ0;
            (*pos)++;
            return true;
        }
        out->kind = (op == TOK_EQEQ) ? GUARD_CMP_EQ : GUARD_CMP_NE;
    } else if (op == TOK_LT || op == TOK_LE || op == TOK_GT || op == TOK_GE) {
        (*pos)++;
        if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT ||
            (strcmp(toks[*pos].text, "u") != 0 && strcmp(toks[*pos].text, "s") != 0)) {
            diag_error(&env->ctx->diags, op_loc,
                       "ordered comparison requires explicit signedness: <u, <=u, >u, >=u, <s, <=s, >s, or >=s");
            return false;
        }
        bool is_s = (toks[*pos].text[0] == 's');
        (*pos)++;
        if (op == TOK_LT) out->kind = is_s ? GUARD_CMP_SLT : GUARD_CMP_ULT;
        else if (op == TOK_LE) out->kind = is_s ? GUARD_CMP_SLE : GUARD_CMP_ULE;
        else if (op == TOK_GT) out->kind = is_s ? GUARD_CMP_SGT : GUARD_CMP_UGT;
        else out->kind = is_s ? GUARD_CMP_SGE : GUARD_CMP_UGE;
    } else {
        diag_error(&env->ctx->diags, op_loc,
                   "expected '==', '~=', or signed/unsigned ordered comparison in guard");
        return false;
    }

    /* Parse RHS of general comparison (active alias / eligible reg OR constant expression) */
    if (*pos >= ntoks || is_guard_terminator(toks, ntoks, *pos)) {
        diag_error(&env->ctx->diags, op_loc, "expected right-hand side operand in comparison guard");
        return false;
    }
    int rhs_r = 0;
    if (toks[*pos].kind == TOK_IDENT && resolve_ext_reg(env, toks[*pos].text, &rhs_r) &&
        is_guard_terminator(toks, ntoks, *pos + 1)) {
        out->rhs_is_reg = true;
        out->rhs_reg = rhs_r;
        (*pos)++;
        return true;
    }
    Expr *rhs_e = expr_parse(toks, ntoks, pos, &env->ctx->diags);
    if (!rhs_e) return false;
    out->rhs_is_reg = false;
    out->rhs_expr = rhs_e;
    return true;
}

static void tag_repeat_until_meta(ExtEnv *env, int test_idx, int br_idx,
                                  const ExtGuard *g, const ExtBlock *blk, SrcLoc kw_loc) {
    if (!env->ctx->collect_advise) return;
    int gk = (int)g->kind + 1; /* 1..6 */
    if (test_idx >= 0) {
        AdviseStmtMeta *m = &asm_stmt_at(env->ctx, (size_t)test_idx)->adv;
        m->origin = EXT_ORIG_REPEAT_UNTIL_TEST;
        m->construct_loc = kw_loc;
        m->guard_kind = gk;
        m->guard_reg = g->reg_num;
        m->guard_alias = g->reg_text ? xstrdup(g->reg_text) : NULL;
        m->repeat_head_sym = blk->head_lbl;
        m->repeat_test_sym = blk->test_lbl;
        m->repeat_exit_sym = blk->exit_lbl;
    }
    if (br_idx >= 0) {
        AdviseStmtMeta *m = &asm_stmt_at(env->ctx, (size_t)br_idx)->adv;
        m->origin = EXT_ORIG_REPEAT_UNTIL_BRANCH;
        m->construct_loc = kw_loc;
        m->guard_kind = gk;
        m->guard_reg = g->reg_num;
        m->guard_alias = g->reg_text ? xstrdup(g->reg_text) : NULL;
        m->repeat_head_sym = blk->head_lbl;
        m->repeat_test_sym = blk->test_lbl;
        m->repeat_exit_sym = blk->exit_lbl;
        /* Snapshot active aliases by physical reg number for author-friendly messages */
        m->active_aliases = xcalloc(31, sizeof(char *));
        for (size_t i = 0; i < env->alias_len; i++) {
            int r = env->aliases[i].reg_num;
            if (r >= 0 && r < 31) {
                free(m->active_aliases[r]);
                m->active_aliases[r] = xstrdup(env->aliases[i].name);
            }
        }
    }
}

static void emit_false_branch_ex(ExtEnv *env, const ExtGuard *g, int target_lbl,
                                 const ExtBlock *repeat_blk, SrcLoc kw_loc) {
    char note[80];
    int test_idx = -1;
    int br_idx = -1;
    if (env->ctx->arch == ARCH_X86) {
        if (g->kind == GUARD_REG_NE0 || g->kind == GUARD_REG_EQ0) {
            X86Insn *t = x64_new("test", g->loc);
            t->ops[0] = x64_op_reg(X86_REG_GP64, g->reg_num, g->loc);
            t->ops[1] = x64_op_reg(X86_REG_GP64, g->reg_num, g->loc);
            t->op_count = 2;
            snprintf(note, sizeof(note), "test %s, %s", x64_r64_name(g->reg_num), x64_r64_name(g->reg_num));
            test_idx = emit_x64(env, t, note);

            const char *jmn = (g->kind == GUARD_REG_NE0) ? "jz" : "jnz";
            X86Insn *j = x64_new(jmn, g->loc);
            j->ops[0] = x64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            j->op_count = 1;
            snprintf(note, sizeof(note), "%s .L%d", jmn, target_lbl);
            br_idx = emit_x64(env, j, note);
        } else if (g->kind >= GUARD_CMP_EQ) {
            X86Insn *c = x64_new("cmp", g->loc);
            c->ops[0] = x64_op_reg(X86_REG_GP64, g->reg_num, g->loc);
            if (g->rhs_is_reg) {
                c->ops[1] = x64_op_reg(X86_REG_GP64, g->rhs_reg, g->loc);
                snprintf(note, sizeof(note), "cmp %s, %s", x64_r64_name(g->reg_num), x64_r64_name(g->rhs_reg));
            } else {
                c->ops[1] = x64_op_imm_expr(g->rhs_expr, g->loc);
                snprintf(note, sizeof(note), "cmp %s, <imm>", x64_r64_name(g->reg_num));
            }
            c->op_count = 2;
            emit_x64(env, c, note);

            const char *jmn = "jnz";
            switch (g->kind) {
            case GUARD_CMP_EQ:  jmn = "jnz"; break;
            case GUARD_CMP_NE:  jmn = "jz";  break;
            case GUARD_CMP_ULT: jmn = "jae"; break;
            case GUARD_CMP_ULE: jmn = "ja";  break;
            case GUARD_CMP_UGT: jmn = "jbe"; break;
            case GUARD_CMP_UGE: jmn = "jb";  break;
            case GUARD_CMP_SLT: jmn = "jge"; break;
            case GUARD_CMP_SLE: jmn = "jg";  break;
            case GUARD_CMP_SGT: jmn = "jle"; break;
            case GUARD_CMP_SGE: jmn = "jl";  break;
            default: break;
            }
            X86Insn *j = x64_new(jmn, g->loc);
            j->ops[0] = x64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            j->op_count = 1;
            snprintf(note, sizeof(note), "%s .L%d", jmn, target_lbl);
            br_idx = emit_x64(env, j, note);
        } else {
            const char *jmn = "jnz";
            switch (g->kind) {
            case GUARD_FLAG_Z:  jmn = "jnz"; break;
            case GUARD_FLAG_C:  jmn = "jnc"; break;
            case GUARD_FLAG_N:  jmn = "jns"; break;
            case GUARD_FLAG_V:  jmn = "jno"; break;
            case GUARD_NFLAG_Z: jmn = "jz";  break;
            case GUARD_NFLAG_C: jmn = "jc";  break;
            case GUARD_NFLAG_N: jmn = "js";  break;
            case GUARD_NFLAG_V: jmn = "jo";  break;
            default: break;
            }
            X86Insn *j = x64_new(jmn, g->loc);
            j->ops[0] = x64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            j->op_count = 1;
            snprintf(note, sizeof(note), "%s .L%d", jmn, target_lbl);
            br_idx = emit_x64(env, j, note);
        }
    } else {
        if (g->kind == GUARD_REG_NE0 || g->kind == GUARD_REG_EQ0) {
            const char *mn = (g->kind == GUARD_REG_NE0) ? "cbz" : "cbnz";
            A64Insn *ins = a64_new(mn, g->loc);
            ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)g->reg_num, g->loc);
            ins->ops[1] = a64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            ins->op_count = 2;
            snprintf(note, sizeof(note), "%s x%d, .L%d", mn, g->reg_num, target_lbl);
            br_idx = emit_a64(env, ins, note);
        } else if (g->kind >= GUARD_CMP_EQ) {
            A64Insn *c = a64_new("cmp", g->loc);
            c->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)g->reg_num, g->loc);
            if (g->rhs_is_reg) {
                c->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)g->rhs_reg, g->loc);
                snprintf(note, sizeof(note), "cmp x%d, x%d", g->reg_num, g->rhs_reg);
            } else {
                c->ops[1] = a64_op_imm_expr(g->rhs_expr, g->loc);
                snprintf(note, sizeof(note), "cmp x%d, #<imm>", g->reg_num);
            }
            c->op_count = 2;
            emit_a64(env, c, note);

            const char *mn = "b.ne";
            switch (g->kind) {
            case GUARD_CMP_EQ:  mn = "b.ne"; break;
            case GUARD_CMP_NE:  mn = "b.eq"; break;
            case GUARD_CMP_ULT: mn = "b.hs"; break;
            case GUARD_CMP_ULE: mn = "b.hi"; break;
            case GUARD_CMP_UGT: mn = "b.ls"; break;
            case GUARD_CMP_UGE: mn = "b.lo"; break;
            case GUARD_CMP_SLT: mn = "b.ge"; break;
            case GUARD_CMP_SLE: mn = "b.gt"; break;
            case GUARD_CMP_SGT: mn = "b.le"; break;
            case GUARD_CMP_SGE: mn = "b.lt"; break;
            default: break;
            }
            A64Insn *ins = a64_new(mn, g->loc);
            ins->ops[0] = a64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            ins->op_count = 1;
            snprintf(note, sizeof(note), "%s .L%d", mn, target_lbl);
            br_idx = emit_a64(env, ins, note);
        } else {
            const char *mn = "b.ne";
            switch (g->kind) {
            case GUARD_FLAG_Z:  mn = "b.ne"; break;
            case GUARD_FLAG_C:  mn = "b.cc"; break;
            case GUARD_FLAG_N:  mn = "b.pl"; break;
            case GUARD_FLAG_V:  mn = "b.vc"; break;
            case GUARD_NFLAG_Z: mn = "b.eq"; break;
            case GUARD_NFLAG_C: mn = "b.cs"; break;
            case GUARD_NFLAG_N: mn = "b.mi"; break;
            case GUARD_NFLAG_V: mn = "b.vs"; break;
            default: break;
            }
            A64Insn *ins = a64_new(mn, g->loc);
            ins->ops[0] = a64_op_imm_expr(expr_make_priv_sym(target_lbl, g->loc), g->loc);
            ins->op_count = 1;
            snprintf(note, sizeof(note), "%s .L%d", mn, target_lbl);
            br_idx = emit_a64(env, ins, note);
        }
    }
    if (repeat_blk) {
        tag_repeat_until_meta(env, test_idx, br_idx, g, repeat_blk, kw_loc);
    }
}

static void emit_false_branch(ExtEnv *env, const ExtGuard *g, int target_lbl) {
    emit_false_branch_ex(env, g, target_lbl, NULL, g->loc);
}

static Expr *clone_label_expr(const Expr *tpl) {
    Expr *e = xcalloc(1, sizeof(Expr));
    e->kind = tpl->kind;
    e->loc = tpl->loc;
    if (tpl->mod_name) e->mod_name = xstrdup(tpl->mod_name);
    if (tpl->sym_name) e->sym_name = xstrdup(tpl->sym_name);
    return e;
}

/* Direct match dispatch: branch to explicit target_expr if reg == case_val (0 or case_expr) */
static void emit_direct_match_branch(ExtEnv *env, int reg_num, bool is_zero_lit,
                                     Expr *case_expr, Expr *target_expr, SrcLoc loc) {
    char note[80];
    const char *tname = (target_expr && target_expr->sym_name) ? target_expr->sym_name : "label";
    if (env->ctx->arch == ARCH_X86) {
        if (is_zero_lit) {
            X86Insn *t = x64_new("test", loc);
            t->ops[0] = x64_op_reg(X86_REG_GP64, reg_num, loc);
            t->ops[1] = x64_op_reg(X86_REG_GP64, reg_num, loc);
            t->op_count = 2;
            snprintf(note, sizeof(note), "test %s, %s", x64_r64_name(reg_num), x64_r64_name(reg_num));
            emit_x64(env, t, note);
        } else {
            X86Insn *c = x64_new("cmp", loc);
            c->ops[0] = x64_op_reg(X86_REG_GP64, reg_num, loc);
            c->ops[1] = x64_op_imm_expr(case_expr, loc);
            c->op_count = 2;
            snprintf(note, sizeof(note), "cmp %s, <imm>", x64_r64_name(reg_num));
            emit_x64(env, c, note);
        }
        X86Insn *j = x64_new("jz", loc);
        j->ops[0] = x64_op_imm_expr(target_expr, loc);
        j->op_count = 1;
        snprintf(note, sizeof(note), "jz %s", tname);
        emit_x64(env, j, note);
    } else {
        if (is_zero_lit) {
            A64Insn *ins = a64_new("cbz", loc);
            ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)reg_num, loc);
            ins->ops[1] = a64_op_imm_expr(target_expr, loc);
            ins->op_count = 2;
            snprintf(note, sizeof(note), "cbz x%d, %s", reg_num, tname);
            emit_a64(env, ins, note);
        } else {
            A64Insn *c = a64_new("cmp", loc);
            c->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)reg_num, loc);
            c->ops[1] = a64_op_imm_expr(case_expr, loc);
            c->op_count = 2;
            snprintf(note, sizeof(note), "cmp x%d, #<imm>", reg_num);
            emit_a64(env, c, note);

            A64Insn *b = a64_new("b.eq", loc);
            b->ops[0] = a64_op_imm_expr(target_expr, loc);
            b->op_count = 1;
            snprintf(note, sizeof(note), "b.eq %s", tname);
            emit_a64(env, b, note);
        }
    }
}

/* ==== Helpers for Data Operations ==== */

static void skip_to_eol(const Token *toks, size_t ntoks, size_t *pos) {
    while (*pos < ntoks && toks[*pos].kind != TOK_NEWLINE && toks[*pos].kind != TOK_EOF) (*pos)++;
}

static bool expect_eol_ext(ExtEnv *env, const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return true;
    }
    diag_error(&env->ctx->diags, toks[*pos].loc, "unexpected %s at end of statement",
               token_kind_name(toks[*pos].kind));
    skip_to_eol(toks, ntoks, pos);
    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
    return false;
}

static bool parse_mem_access(ExtEnv *env, const Token *toks, size_t ntoks, size_t *pos,
                             int *out_width, int *out_ptr_reg, Expr **out_offset) {
    *out_offset = NULL;
    int w = parse_mem_width(toks[*pos].text);
    if (w == 0) return false;
    SrcLoc loc = toks[*pos].loc;
    (*pos)++;
    if (*pos >= ntoks || toks[*pos].kind != TOK_LBRACKET) {
        diag_error(&env->ctx->diags, loc, "expected '[' after mem%d", w);
        return false;
    }
    (*pos)++;
    if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
        diag_error(&env->ctx->diags, loc, "expected pointer register inside mem%d[...]", w);
        return false;
    }
    int preg = 0;
    if (!resolve_ext_reg(env, toks[*pos].text, &preg)) {
        diag_error(&env->ctx->diags, toks[*pos].loc,
                   "'%s' is not an eligible 64-bit register or active alias", toks[*pos].text);
        return false;
    }
    (*pos)++;

    /* Optional constant offset: + expr or - expr */
    Expr *off = NULL;
    if (*pos < ntoks && (toks[*pos].kind == TOK_PLUS || toks[*pos].kind == TOK_MINUS)) {
        bool is_sub = (toks[*pos].kind == TOK_MINUS);
        SrcLoc oloc = toks[*pos].loc;
        (*pos)++;
        off = expr_parse(toks, ntoks, pos, &env->ctx->diags);
        if (!off) return false;
        if (is_sub) off = expr_make_unary(TOK_MINUS, off, oloc);
    }

    if (*pos >= ntoks || toks[*pos].kind != TOK_RBRACKET) {
        expr_free(off);
        diag_error(&env->ctx->diags, loc, "expected ']' to close mem%d[...]", w);
        return false;
    }
    (*pos)++;
    *out_width = w;
    *out_ptr_reg = preg;
    *out_offset = off;
    return true;
}

static void emit_mem_load(ExtEnv *env, int dst, int width, int ptr, Expr *offset, SrcLoc loc) {
    char note[80];
    if (env->ctx->arch == ARCH_X86) {
        if (width == 8 || width == 16) {
            X86Insn *ins = x64_new("movzx", loc);
            ins->ops[0] = x64_op_reg(X86_REG_GP32, dst, loc);
            ins->ops[1] = x64_op_mem_base(ptr, width / 8, loc);
            ins->ops[1].disp = offset;
            ins->op_count = 2;
            snprintf(note, sizeof(note), "movzx %s, %s [%s%s]",
                     x64_r32_name(dst), width == 8 ? "byte" : "word",
                     x64_r64_name(ptr), offset ? " + off" : "");
            emit_x64(env, ins, note);
        } else if (width == 32) {
            X86Insn *ins = x64_new("mov", loc);
            ins->ops[0] = x64_op_reg(X86_REG_GP32, dst, loc);
            ins->ops[1] = x64_op_mem_base(ptr, 4, loc);
            ins->ops[1].disp = offset;
            ins->op_count = 2;
            snprintf(note, sizeof(note), "mov %s, dword [%s%s]",
                     x64_r32_name(dst), x64_r64_name(ptr), offset ? " + off" : "");
            emit_x64(env, ins, note);
        } else {
            X86Insn *ins = x64_new("mov", loc);
            ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
            ins->ops[1] = x64_op_mem_base(ptr, 8, loc);
            ins->ops[1].disp = offset;
            ins->op_count = 2;
            snprintf(note, sizeof(note), "mov %s, qword [%s%s]",
                     x64_r64_name(dst), x64_r64_name(ptr), offset ? " + off" : "");
            emit_x64(env, ins, note);
        }
    } else {
        const char *mn = (width == 8) ? "ldrb" : (width == 16) ? "ldrh" : "ldr";
        A64RegClass rc = (width == 64) ? A64_REG_X : A64_REG_W;
        A64Insn *ins = a64_new(mn, loc);
        ins->ops[0] = a64_op_reg(rc, (uint32_t)dst, loc);
        ins->ops[1] = a64_op_mem_base((uint32_t)ptr, loc);
        ins->ops[1].offset = offset;
        ins->op_count = 2;
        snprintf(note, sizeof(note), "%s %c%d, [x%d%s]",
                 mn, width == 64 ? 'x' : 'w', dst, ptr, offset ? ", #off" : "");
        emit_a64(env, ins, note);
    }
}

static void emit_mem_store(ExtEnv *env, int width, int ptr, Expr *offset, int src, SrcLoc loc) {
    char note[80];
    if (env->ctx->arch == ARCH_X86) {
        X86Insn *ins = x64_new("mov", loc);
        X86RegClass rc = (width == 8) ? X86_REG_GP8 : (width == 16) ? X86_REG_GP16 :
                         (width == 32) ? X86_REG_GP32 : X86_REG_GP64;
        ins->ops[0] = x64_op_mem_base(ptr, width / 8, loc);
        ins->ops[0].disp = offset;
        ins->ops[1] = x64_op_reg(rc, src, loc);
        ins->op_count = 2;
        const char *szs = (width == 8) ? "byte" : (width == 16) ? "word" :
                          (width == 32) ? "dword" : "qword";
        const char *rn = (width == 8) ? x64_r8_name(src) : (width == 16) ? x64_r16_name(src) :
                         (width == 32) ? x64_r32_name(src) : x64_r64_name(src);
        snprintf(note, sizeof(note), "mov %s [%s%s], %s",
                 szs, x64_r64_name(ptr), offset ? " + off" : "", rn);
        emit_x64(env, ins, note);
    } else {
        const char *mn = (width == 8) ? "strb" : (width == 16) ? "strh" : "str";
        A64RegClass rc = (width == 64) ? A64_REG_X : A64_REG_W;
        A64Insn *ins = a64_new(mn, loc);
        ins->ops[0] = a64_op_reg(rc, (uint32_t)src, loc);
        ins->ops[1] = a64_op_mem_base((uint32_t)ptr, loc);
        ins->ops[1].offset = offset;
        ins->op_count = 2;
        snprintf(note, sizeof(note), "%s %c%d, [x%d%s]",
                 mn, width == 64 ? 'x' : 'w', src, ptr, offset ? ", #off" : "");
        emit_a64(env, ins, note);
    }
}

static bool check_arith_imm(Arch arch, I128 val) {
    if (i128_is_neg(val)) return false;
    if (arch == ARCH_X86) {
        return i128_fits_signed(val, 32); /* nonnegative signed imm32: [0, 0x7fffffff] */
    }
    if (i128_fits_unsigned(val, 12)) return true;
    if (i128_fits_unsigned(val, 24) && (i128_to_u64(val) & 0xFFFu) == 0) return true;
    return false;
}

static bool parse_binop_rhs(ExtEnv *env, int dst, TokenKind op, SrcLoc loc, SrcLoc op_loc,
                            const Token *toks, size_t ntoks, size_t *pos) {
    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        diag_error(&env->ctx->diags, op_loc, "expected second operand after operator");
        return false;
    }

    /* Shifts: << k | >> k (k literal in 0..63) */
    if (op == TOK_SHL || op == TOK_SHR) {
        if (toks[*pos].kind != TOK_INT) {
            diag_error(&env->ctx->diags, toks[*pos].loc,
                       "shift count must be an integer literal in 0..63");
            return false;
        }
        I128 kv = toks[*pos].int_val;
        SrcLoc kloc = toks[*pos].loc;
        (*pos)++;
        if (!expect_eol_ext(env, toks, ntoks, pos)) return false;
        if (i128_is_neg(kv) || !i128_fits_u64(kv) || i128_to_u64(kv) > 63) {
            char vbuf[64];
            i128_format(kv, vbuf, sizeof(vbuf));
            diag_error(&env->ctx->diags, kloc, "shift count %s out of range [0, 63]", vbuf);
            return false;
        }
        uint64_t k = i128_to_u64(kv);
        char note[64];
        if (env->ctx->arch == ARCH_X86) {
            const char *mn = (op == TOK_SHL) ? "shl" : "shr";
            X86Insn *ins = x64_new(mn, loc);
            ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
            ins->ops[1] = x64_op_imm_expr(expr_make_int(kv, kloc), kloc);
            ins->op_count = 2;
            snprintf(note, sizeof(note), "%s %s, %llu", mn, x64_r64_name(dst), (unsigned long long)k);
            emit_x64(env, ins, note);
        } else {
            const char *mn = (op == TOK_SHL) ? "lsl" : "lsr";
            A64Insn *ins = a64_new(mn, loc);
            ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
            ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
            ins->ops[2] = a64_op_imm_expr(expr_make_int(kv, kloc), kloc);
            ins->op_count = 3;
            snprintf(note, sizeof(note), "%s x%d, x%d, #%llu", mn, dst, dst, (unsigned long long)k);
            emit_a64(env, ins, note);
        }
        return true;
    }

    /* Bitwise: & s | | s | ~ s */
    if (op == TOK_AMP || op == TOK_PIPE || op == TOK_TILDE) {
        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&env->ctx->diags, toks[*pos].loc,
                       "bitwise operation requires a register or active alias operand");
            return false;
        }
        int rhs = 0;
        if (!resolve_ext_reg(env, toks[*pos].text, &rhs)) {
            diag_error(&env->ctx->diags, toks[*pos].loc,
                       "'%s' is not an eligible 64-bit register or active alias", toks[*pos].text);
            return false;
        }
        (*pos)++;
        if (!expect_eol_ext(env, toks, ntoks, pos)) return false;
        char note[64];
        if (env->ctx->arch == ARCH_X86) {
            const char *mn = (op == TOK_AMP) ? "and" : (op == TOK_PIPE) ? "or" : "xor";
            X86Insn *ins = x64_new(mn, loc);
            ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
            ins->ops[1] = x64_op_reg(X86_REG_GP64, rhs, loc);
            ins->op_count = 2;
            snprintf(note, sizeof(note), "%s %s, %s", mn, x64_r64_name(dst), x64_r64_name(rhs));
            emit_x64(env, ins, note);
        } else {
            const char *mn = (op == TOK_AMP) ? "and" : (op == TOK_PIPE) ? "orr" : "eor";
            A64Insn *ins = a64_new(mn, loc);
            ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
            ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
            ins->ops[2] = a64_op_reg(A64_REG_X, (uint32_t)rhs, loc);
            ins->op_count = 3;
            snprintf(note, sizeof(note), "%s x%d, x%d, x%d", mn, dst, dst, rhs);
            emit_a64(env, ins, note);
        }
        return true;
    }

    /* Arithmetic: + s | - s | + k | - k | + const_expr | - const_expr */
    if (op == TOK_PLUS || op == TOK_MINUS) {
        const char *mn = (op == TOK_PLUS) ? "add" : "sub";
        bool next_is_eol = (*pos + 1 >= ntoks || toks[*pos + 1].kind == TOK_NEWLINE || toks[*pos + 1].kind == TOK_EOF);
        if (toks[*pos].kind == TOK_INT && next_is_eol) {
            I128 kv = toks[*pos].int_val;
            SrcLoc kloc = toks[*pos].loc;
            (*pos)++;
            if (!expect_eol_ext(env, toks, ntoks, pos)) return false;
            if (!check_arith_imm(env->ctx->arch, kv)) {
                char vbuf[64];
                i128_format(kv, vbuf, sizeof(vbuf));
                diag_error(&env->ctx->diags, kloc,
                           "immediate %s is not directly encodable by '%s'", vbuf, mn);
                return false;
            }
            char note[64];
            if (env->ctx->arch == ARCH_X86) {
                X86Insn *ins = x64_new(mn, loc);
                ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
                ins->ops[1] = x64_op_imm_expr(expr_make_int(kv, kloc), kloc);
                ins->op_count = 2;
                snprintf(note, sizeof(note), "%s %s, %llu", mn, x64_r64_name(dst), (unsigned long long)i128_to_u64(kv));
                emit_x64(env, ins, note);
            } else {
                A64Insn *ins = a64_new(mn, loc);
                ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[2] = a64_op_imm_expr(expr_make_int(kv, kloc), kloc);
                ins->op_count = 3;
                snprintf(note, sizeof(note), "%s x%d, x%d, #%llu", mn, dst, dst, (unsigned long long)i128_to_u64(kv));
                emit_a64(env, ins, note);
            }
            return true;
        }
        bool rhs_is_qual = (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT);
        int rhs = 0;
        if (toks[*pos].kind == TOK_IDENT && !rhs_is_qual && next_is_eol &&
            resolve_ext_reg(env, toks[*pos].text, &rhs)) {
            (*pos)++;
            if (!expect_eol_ext(env, toks, ntoks, pos)) return false;
            char note[64];
            if (env->ctx->arch == ARCH_X86) {
                X86Insn *ins = x64_new(mn, loc);
                ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
                ins->ops[1] = x64_op_reg(X86_REG_GP64, rhs, loc);
                ins->op_count = 2;
                snprintf(note, sizeof(note), "%s %s, %s", mn, x64_r64_name(dst), x64_r64_name(rhs));
                emit_x64(env, ins, note);
            } else {
                A64Insn *ins = a64_new(mn, loc);
                ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[2] = a64_op_reg(A64_REG_X, (uint32_t)rhs, loc);
                ins->op_count = 3;
                snprintf(note, sizeof(note), "%s x%d, x%d, x%d", mn, dst, dst, rhs);
                emit_a64(env, ins, note);
            }
            return true;
        }
        /* Named constant or constant expression (e.g., Struct.SIZE, mod.Enum.ITEM) */
        if (toks[*pos].kind == TOK_IDENT) {
            Expr *ce = expr_parse(toks, ntoks, pos, &env->ctx->diags);
            if (!ce) return false;
            if (!expect_eol_ext(env, toks, ntoks, pos)) {
                expr_free(ce);
                return false;
            }
            char note[64];
            if (env->ctx->arch == ARCH_X86) {
                X86Insn *ins = x64_new(mn, loc);
                ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
                ins->ops[1] = x64_op_imm_expr(ce, loc);
                ins->op_count = 2;
                snprintf(note, sizeof(note), "%s %s, <imm>", mn, x64_r64_name(dst));
                emit_x64(env, ins, note);
            } else {
                A64Insn *ins = a64_new(mn, loc);
                ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[2] = a64_op_imm_expr(ce, loc);
                ins->op_count = 3;
                snprintf(note, sizeof(note), "%s x%d, x%d, #<imm>", mn, dst, dst);
                emit_a64(env, ins, note);
            }
            return true;
        }
        diag_error(&env->ctx->diags, toks[*pos].loc,
                   "expected register, active alias, or nonnegative encodable integer literal");
        return false;
    }

    diag_error(&env->ctx->diags, op_loc,
               "unsupported operator %s in scoped extension assignment", token_kind_name(op));
    return false;
}

static bool parse_reg_assignment(ExtEnv *env, const Token *toks, size_t ntoks, size_t *pos) {
    SrcLoc loc = toks[*pos].loc;
    int dst = 0;
    if (!resolve_ext_reg(env, toks[*pos].text, &dst)) {
        diag_error(&env->ctx->diags, loc,
                   "'%s' is not an eligible 64-bit register or active alias (constants are not allowed inside 'do ... end')",
                   toks[*pos].text);
        return false;
    }
    *pos += 2; /* consume dst and '=' */
    if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
        diag_error(&env->ctx->diags, loc, "expected right-hand side after '='");
        return false;
    }

    /* Case 1: d = memW[p {+- off}] */
    if (toks[*pos].kind == TOK_IDENT && parse_mem_width(toks[*pos].text) > 0) {
        int w = 0, ptr = 0;
        Expr *off = NULL;
        if (!parse_mem_access(env, toks, ntoks, pos, &w, &ptr, &off)) return false;
        if (!expect_eol_ext(env, toks, ntoks, pos)) {
            expr_free(off);
            return false;
        }
        emit_mem_load(env, dst, w, ptr, off, loc);
        return true;
    }

    /* Case 2 & 3: RHS starts with an eligible register or active alias (not qualified mod.CONST) */
    int lhs = 0;
    bool rhs_is_qual = (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_DOT);
    if (toks[*pos].kind == TOK_IDENT && !rhs_is_qual && resolve_ext_reg(env, toks[*pos].text, &lhs)) {
        (*pos)++;
        /* Case 2: d = s (register copy) */
        if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            char note[64];
            if (env->ctx->arch == ARCH_X86) {
                X86Insn *ins = x64_new("mov", loc);
                ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
                ins->ops[1] = x64_op_reg(X86_REG_GP64, lhs, loc);
                ins->op_count = 2;
                snprintf(note, sizeof(note), "mov %s, %s", x64_r64_name(dst), x64_r64_name(lhs));
                emit_x64(env, ins, note);
            } else {
                A64Insn *ins = a64_new("mov", loc);
                ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
                ins->ops[1] = a64_op_reg(A64_REG_X, (uint32_t)lhs, loc);
                ins->op_count = 2;
                snprintf(note, sizeof(note), "mov x%d, x%d", dst, lhs);
                emit_a64(env, ins, note);
            }
            return true;
        }

        /* Case 3: d = d <op> rhs */
        if (lhs != dst) {
            diag_error(&env->ctx->diags, loc,
                       "binary operation must repeat destination register as its first operand (e.g. 'd = d + s')");
            return false;
        }
        TokenKind op = toks[*pos].kind;
        SrcLoc op_loc = toks[*pos].loc;
        (*pos)++;
        return parse_binop_rhs(env, dst, op, loc, op_loc, toks, ntoks, pos);
    }

    /* Case 4: d = k (immediate or named constant load -> single native `mov`) */
    Expr *imm = expr_parse(toks, ntoks, pos, &env->ctx->diags);
    if (!imm) return false;
    if (!expect_eol_ext(env, toks, ntoks, pos)) {
        expr_free(imm);
        return false;
    }
    char note[64];
    if (env->ctx->arch == ARCH_X86) {
        X86Insn *ins = x64_new("mov", loc);
        ins->ops[0] = x64_op_reg(X86_REG_GP64, dst, loc);
        ins->ops[1] = x64_op_imm_expr(imm, loc);
        ins->op_count = 2;
        snprintf(note, sizeof(note), "mov %s, <imm>", x64_r64_name(dst));
        emit_x64(env, ins, note);
    } else {
        A64Insn *ins = a64_new("mov", loc);
        ins->ops[0] = a64_op_reg(A64_REG_X, (uint32_t)dst, loc);
        ins->ops[1] = a64_op_imm_expr(imm, loc);
        ins->op_count = 2;
        snprintf(note, sizeof(note), "mov x%d, #<imm>", dst);
        emit_a64(env, ins, note);
    }
    return true;
}

static TokenKind compound_to_binop(TokenKind k) {
    switch (k) {
    case TOK_PLUSEQ:  return TOK_PLUS;
    case TOK_MINUSEQ: return TOK_MINUS;
    case TOK_AMPEQ:   return TOK_AMP;
    case TOK_PIPEEQ:  return TOK_PIPE;
    case TOK_NEQ:     return TOK_TILDE;
    case TOK_SHLEQ:   return TOK_SHL;
    case TOK_SHREQ:   return TOK_SHR;
    default:          return TOK_EOF;
    }
}

static bool parse_compound_update(ExtEnv *env, const Token *toks, size_t ntoks, size_t *pos) {
    SrcLoc loc = toks[*pos].loc;
    int dst = 0;
    if (!resolve_ext_reg(env, toks[*pos].text, &dst)) {
        diag_error(&env->ctx->diags, loc,
                   "'%s' is not an eligible 64-bit register or active alias", toks[*pos].text);
        return false;
    }
    TokenKind op = compound_to_binop(toks[*pos + 1].kind);
    SrcLoc op_loc = toks[*pos + 1].loc;
    *pos += 2;
    return parse_binop_rhs(env, dst, op, loc, op_loc, toks, ntoks, pos);
}

/* ==== Main Scoped Extension Block Parser (`do ... end`) ==== */

bool ext_parse_do_block(AsmContext *ctx, int mod_idx, int *cur_scope, int cur_bits,
                        const Token *toks, size_t ntoks, size_t *pos) {
    SrcLoc open_loc = toks[*pos].loc;
    (*pos)++; /* consume 'do' */

    if (ctx->arch == ARCH_X86 && cur_bits != 64) {
        diag_error(&ctx->diags, open_loc,
                   "scoped 'do ... end' extension requires 64-bit mode (current mode is bits %d)",
                   cur_bits);
        skip_to_eol(toks, ntoks, pos);
        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        return false;
    }

    ExtEnv env;
    memset(&env, 0, sizeof(env));
    env.ctx = ctx;
    env.mod_idx = mod_idx;
    env.cur_scope = cur_scope;
    env.cur_bits = cur_bits;

    expect_eol_ext(&env, toks, ntoks, pos);

    env_push_block(&env, (ExtBlock){
        .kind = BLK_DO,
        .open_loc = open_loc,
        .alias_mark = 0,
    });

    while (env.blk_len > 0 && *pos < ntoks && toks[*pos].kind != TOK_EOF) {
        if (toks[*pos].kind == TOK_NEWLINE) {
            (*pos)++;
            continue;
        }

        /* Leading user labels (ordinary or .local) allowed at any nesting depth */
        while (*pos + 1 < ntoks &&
               (toks[*pos].kind == TOK_IDENT || toks[*pos].kind == TOK_DOT_IDENT) &&
               toks[*pos + 1].kind == TOK_COLON) {
            asm_define_user_label(ctx, mod_idx, cur_scope, cur_bits, &toks[*pos]);
            *pos += 2;
        }

        if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF) {
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }

        if (toks[*pos].kind != TOK_IDENT) {
            diag_error(&ctx->diags, toks[*pos].loc,
                       "unexpected %s inside 'do ... end'", token_kind_name(toks[*pos].kind));
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }

        const char *kw = toks[*pos].text;
        SrcLoc kw_loc = toks[*pos].loc;
        bool next_is_eol = (*pos + 1 >= ntoks ||
                            toks[*pos + 1].kind == TOK_NEWLINE ||
                            toks[*pos + 1].kind == TOK_EOF);

        /* Inside 'match' when not inside an open 'when ... then' or 'else' body:
         * - before first 'when': only 'when' or 'end' allowed
         * - after 'when ... goto': only 'when', 'else', or 'end' allowed (no implicit fallthrough!)
         * - after 'else goto': only 'end' allowed */
        if (env.blocks[env.blk_len - 1].kind == BLK_MATCH) {
            const ExtBlock *mt = &env.blocks[env.blk_len - 1];
            if (mt->else_is_goto) {
                if (strcmp(kw, "end") != 0) {
                    diag_error(&ctx->diags, kw_loc, "expected 'end' after 'else goto' in 'match' block");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
            } else if (!mt->has_arm) {
                if (strcmp(kw, "when") != 0 && strcmp(kw, "end") != 0) {
                    diag_error(&ctx->diags, kw_loc, "expected 'when' arm inside 'match' block");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
            } else if (!mt->has_else && !mt->last_arm_was_then) {
                if (strcmp(kw, "when") != 0 && strcmp(kw, "else") != 0 && strcmp(kw, "end") != 0) {
                    diag_error(&ctx->diags, kw_loc,
                               "expected 'when', 'else', or 'end' after 'when ... goto' arm");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
            }
        }

        /* ---- Block closers / arm transitions ---- */
        if (strcmp(kw, "end") == 0 && next_is_eol) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            ExtBlock blk = env.blocks[--env.blk_len];
            env_pop_aliases(&env, blk.alias_mark);
            if (blk.kind == BLK_REPEAT) {
                diag_error(&ctx->diags, kw_loc, "'repeat' must be closed by 'until <guard>', not 'end'");
            } else if (blk.kind == BLK_IF) {
                if (!blk.has_else) {
                    asm_place_private_label(ctx, blk.false_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
                }
                asm_place_private_label(ctx, blk.exit_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            } else if (blk.kind == BLK_MATCH) {
                if (!blk.has_arm) {
                    diag_error(&ctx->diags, blk.open_loc, "'match' block requires at least one 'when' arm");
                } else if (blk.last_arm_was_then) {
                    if (ctx->collect_advise) {
                        blk.arm_meta.body_end = asm_stmt_count(ctx);
                        blk.arm_meta.has_exit_jump = false;
                        asm_record_match_arm(ctx, blk.arm_meta);
                    }
                    asm_place_private_label(ctx, blk.false_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
                }
                asm_place_private_label(ctx, blk.exit_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            } else if (blk.kind == BLK_WHILE) {
                emit_jump_priv(&env, blk.test_lbl, kw_loc);
                asm_place_private_label(ctx, blk.exit_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            }
            continue;
        }

        if (strcmp(kw, "elseif") == 0) {
            (*pos)++;
            ExtBlock *top = &env.blocks[env.blk_len - 1];
            if (top->kind != BLK_IF || top->has_else) {
                diag_error(&ctx->diags, kw_loc, "'elseif' without matching open 'if' arm");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            /* Close previous arm's scope BEFORE parsing elseif guard */
            env_pop_aliases(&env, top->alias_mark);
            /* Every nonfinal arm emits J(exit) */
            emit_jump_priv(&env, top->exit_lbl, kw_loc);
            asm_place_private_label(ctx, top->false_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);

            ExtGuard g;
            if (!parse_guard(&env, toks, ntoks, pos, &g)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT || strcmp(toks[*pos].text, "then") != 0) {
                expr_free(g.rhs_expr);
                diag_error(&ctx->diags, kw_loc, "expected 'then' after 'elseif' guard");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            expect_eol_ext(&env, toks, ntoks, pos);

            int next_false = asm_create_private_label(ctx, mod_idx, kw_loc);
            emit_false_branch(&env, &g, next_false);
            top->false_lbl = next_false;
            top->alias_mark = env.alias_len;
            continue;
        }

        if (strcmp(kw, "else") == 0) {
            bool is_else_goto = (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_IDENT &&
                                 strcmp(toks[*pos + 1].text, "goto") == 0);
            if (next_is_eol || is_else_goto) {
                (*pos)++;
                ExtBlock *top = &env.blocks[env.blk_len - 1];
                if ((top->kind != BLK_IF && !(top->kind == BLK_MATCH && top->has_arm)) || top->has_else) {
                    diag_error(&ctx->diags, kw_loc, "'else' without matching open 'if' or 'match' arm");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
                if (is_else_goto && top->kind != BLK_MATCH) {
                    diag_error(&ctx->diags, kw_loc, "'else goto' is only valid inside a 'match' block");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
                if (top->kind == BLK_IF || top->last_arm_was_then) {
                    if (top->kind == BLK_MATCH && ctx->collect_advise) {
                        top->arm_meta.body_end = asm_stmt_count(ctx);
                        top->arm_meta.has_exit_jump = true;
                        top->arm_meta.exit_jmp_idx = asm_stmt_count(ctx);
                    }
                    env_pop_aliases(&env, top->alias_mark);
                    emit_jump_priv(&env, top->exit_lbl, kw_loc);
                    if (top->kind == BLK_MATCH && ctx->collect_advise) {
                        asm_record_match_arm(ctx, top->arm_meta);
                    }
                    asm_place_private_label(ctx, top->false_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
                }
                top->has_else = true;
                top->last_arm_was_then = false;
                top->alias_mark = env.alias_len;
                if (is_else_goto) {
                    (*pos)++; /* consume 'goto' */
                    if (*pos >= ntoks ||
                        (toks[*pos].kind != TOK_IDENT && toks[*pos].kind != TOK_DOT_IDENT)) {
                        diag_error(&ctx->diags, kw_loc, "expected label name after 'else goto'");
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        continue;
                    }
                    size_t start_p = *pos;
                    Expr *tgt = expr_parse(toks, ntoks, pos, &ctx->diags);
                    if (!tgt || (tgt->kind != EXPR_SYM && tgt->kind != EXPR_LOCAL && tgt->kind != EXPR_QUAL)) {
                        diag_error(&ctx->diags, toks[start_p].loc,
                                   "'else goto' target must be an explicit assembly label");
                        expr_free(tgt);
                        skip_to_eol(toks, ntoks, pos);
                        if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                        continue;
                    }
                    expect_eol_ext(&env, toks, ntoks, pos);
                    char note[64];
                    snprintf(note, sizeof(note), "%s %s",
                             ctx->arch == ARCH_X86 ? "jmp" : "b", tgt->sym_name ? tgt->sym_name : "label");
                    emit_jump_expr(&env, tgt, kw_loc, note);
                    top->else_is_goto = true;
                } else {
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                }
                continue;
            }
        }

        if (strcmp(kw, "when") == 0) {
            (*pos)++;
            ExtBlock *top = &env.blocks[env.blk_len - 1];
            if (top->kind != BLK_MATCH || top->has_else) {
                diag_error(&ctx->diags, kw_loc, "'when' without matching open 'match' block");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            if (top->last_arm_was_then) {
                if (ctx->collect_advise) {
                    top->arm_meta.body_end = asm_stmt_count(ctx);
                    top->arm_meta.has_exit_jump = true;
                    top->arm_meta.exit_jmp_idx = asm_stmt_count(ctx);
                }
                env_pop_aliases(&env, top->alias_mark);
                emit_jump_priv(&env, top->exit_lbl, kw_loc);
                if (ctx->collect_advise) {
                    asm_record_match_arm(ctx, top->arm_meta);
                }
                asm_place_private_label(ctx, top->false_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            }

            /* Parse one or more comma-separated constant case expressions followed by 'then' or 'goto <label>' */
            bool is_zero_arr[64];
            Expr *expr_arr[64];
            SrcLoc loc_arr[64];
            size_t nvals = 0;
            bool ok_vals = true;
            for (;;) {
                if (nvals >= 64) {
                    diag_error(&ctx->diags, kw_loc, "too many case values in 'when' arm (max 64)");
                    ok_vals = false;
                    break;
                }
                if (*pos >= ntoks || toks[*pos].kind == TOK_NEWLINE || toks[*pos].kind == TOK_EOF ||
                    (toks[*pos].kind == TOK_IDENT &&
                     (strcmp(toks[*pos].text, "then") == 0 || strcmp(toks[*pos].text, "goto") == 0))) {
                    diag_error(&ctx->diags, kw_loc, "expected constant expression in 'when' arm");
                    ok_vals = false;
                    break;
                }
                loc_arr[nvals] = toks[*pos].loc;
                bool next_is_sep = (*pos + 1 < ntoks &&
                                    (toks[*pos + 1].kind == TOK_COMMA ||
                                     (toks[*pos + 1].kind == TOK_IDENT &&
                                      (strcmp(toks[*pos + 1].text, "then") == 0 ||
                                       strcmp(toks[*pos + 1].text, "goto") == 0))));
                if (toks[*pos].kind == TOK_INT && i128_is_zero(toks[*pos].int_val) && next_is_sep) {
                    is_zero_arr[nvals] = true;
                    expr_arr[nvals] = NULL;
                    (*pos)++;
                } else {
                    Expr *e = expr_parse(toks, ntoks, pos, &ctx->diags);
                    if (!e) {
                        ok_vals = false;
                        break;
                    }
                    is_zero_arr[nvals] = false;
                    expr_arr[nvals] = e;
                }
                nvals++;
                if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                    (*pos)++;
                    continue;
                }
                break;
            }
            bool is_goto_arm = false;
            if (ok_vals) {
                if (*pos < ntoks && toks[*pos].kind == TOK_IDENT && strcmp(toks[*pos].text, "goto") == 0) {
                    is_goto_arm = true;
                } else if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT || strcmp(toks[*pos].text, "then") != 0) {
                    diag_error(&ctx->diags, kw_loc, "expected 'then' or 'goto' after 'when' case values");
                    ok_vals = false;
                }
            }
            if (!ok_vals) {
                for (size_t vi = 0; vi < nvals; vi++) expr_free(expr_arr[vi]);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++; /* consume 'then' or 'goto' */

            if (is_goto_arm) {
                if (*pos >= ntoks ||
                    (toks[*pos].kind != TOK_IDENT && toks[*pos].kind != TOK_DOT_IDENT)) {
                    for (size_t vi = 0; vi < nvals; vi++) expr_free(expr_arr[vi]);
                    diag_error(&ctx->diags, kw_loc, "expected label name after 'when ... goto'");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
                size_t start_p = *pos;
                Expr *tgt = expr_parse(toks, ntoks, pos, &ctx->diags);
                if (!tgt || (tgt->kind != EXPR_SYM && tgt->kind != EXPR_LOCAL && tgt->kind != EXPR_QUAL)) {
                    for (size_t vi = 0; vi < nvals; vi++) expr_free(expr_arr[vi]);
                    expr_free(tgt);
                    diag_error(&ctx->diags, toks[start_p].loc,
                               "'when ... goto' target must be an explicit assembly label");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    continue;
                }
                expect_eol_ext(&env, toks, ntoks, pos);

                for (size_t vi = 0; vi < nvals; vi++) {
                    asm_record_match_case(ctx, (MatchCaseCheck){
                        .match_id = top->match_id,
                        .module_idx = mod_idx,
                        .scope_label_idx = *cur_scope,
                        .stmt_idx = asm_stmt_count(ctx),
                        .is_zero_lit = is_zero_arr[vi],
                        .expr = expr_arr[vi],
                        .loc = loc_arr[vi],
                    });
                    Expr *t_use = (vi + 1 == nvals) ? tgt : clone_label_expr(tgt);
                    emit_direct_match_branch(&env, top->match_reg, is_zero_arr[vi],
                                             expr_arr[vi], t_use, loc_arr[vi]);
                }
                top->false_lbl = -1;
                top->has_arm = true;
                top->last_arm_was_then = false;
                continue;
            }

            expect_eol_ext(&env, toks, ntoks, pos);

            size_t cmp_start = asm_stmt_count(ctx);
            int next_false = asm_create_private_label(ctx, mod_idx, kw_loc);
            int body_lbl = (nvals > 1) ? asm_create_private_label(ctx, mod_idx, kw_loc) : -1;
            for (size_t vi = 0; vi < nvals; vi++) {
                asm_record_match_case(ctx, (MatchCaseCheck){
                    .match_id = top->match_id,
                    .module_idx = mod_idx,
                    .scope_label_idx = *cur_scope,
                    .stmt_idx = asm_stmt_count(ctx),
                    .is_zero_lit = is_zero_arr[vi],
                    .expr = expr_arr[vi],
                    .loc = loc_arr[vi],
                });
                bool is_last = (vi + 1 == nvals);
                ExtGuard g;
                memset(&g, 0, sizeof(g));
                g.reg_num = top->match_reg;
                g.loc = loc_arr[vi];
                if (is_zero_arr[vi]) {
                    g.kind = is_last ? GUARD_REG_EQ0 : GUARD_REG_NE0;
                } else {
                    g.kind = is_last ? GUARD_CMP_EQ : GUARD_CMP_NE;
                    g.rhs_is_reg = false;
                    g.rhs_expr = expr_arr[vi];
                }
                emit_false_branch(&env, &g, is_last ? next_false : body_lbl);
            }
            if (body_lbl >= 0) {
                asm_place_private_label(ctx, body_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            }
            top->false_lbl = next_false;
            top->has_arm = true;
            top->last_arm_was_then = true;
            top->alias_mark = env.alias_len;
            if (ctx->collect_advise) {
                top->arm_meta = (MatchWhenArmMeta){
                    .when_loc = kw_loc,
                    .module_idx = mod_idx,
                    .match_reg = top->match_reg,
                    .body_lbl_sym = body_lbl,
                    .false_lbl_sym = next_false,
                    .exit_lbl_sym = top->exit_lbl,
                    .cmp_start = cmp_start,
                    .body_start = asm_stmt_count(ctx),
                    .body_end = asm_stmt_count(ctx),
                    .has_exit_jump = false,
                    .exit_jmp_idx = 0,
                    .nvals = nvals,
                };
            }
            continue;
        }

        if (strcmp(kw, "until") == 0) {
            (*pos)++;
            ExtBlock *top = &env.blocks[env.blk_len - 1];
            if (top->kind != BLK_REPEAT) {
                diag_error(&ctx->diags, kw_loc, "'until' without matching 'repeat'");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            /* Place bottom test label immediately before until guard; aliases stay visible through guard! */
            asm_place_private_label(ctx, top->test_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            ExtGuard g;
            if (parse_guard(&env, toks, ntoks, pos, &g)) {
                expect_eol_ext(&env, toks, ntoks, pos);
                emit_false_branch_ex(&env, &g, top->head_lbl, top, kw_loc);
            } else {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            }
            ExtBlock blk = env.blocks[--env.blk_len];
            env_pop_aliases(&env, blk.alias_mark);
            asm_place_private_label(ctx, blk.exit_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            continue;
        }

        /* ---- Nested block openers ---- */
        if (strcmp(kw, "do") == 0 && next_is_eol) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            env_push_block(&env, (ExtBlock){
                .kind = BLK_DO,
                .open_loc = kw_loc,
                .alias_mark = env.alias_len,
            });
            continue;
        }

        if (strcmp(kw, "if") == 0) {
            (*pos)++;
            ExtGuard g;
            if (!parse_guard(&env, toks, ntoks, pos, &g)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT || strcmp(toks[*pos].text, "then") != 0) {
                expr_free(g.rhs_expr);
                diag_error(&ctx->diags, kw_loc, "expected 'then' after 'if' guard");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            expect_eol_ext(&env, toks, ntoks, pos);

            int exit_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            int false_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            emit_false_branch(&env, &g, false_lbl);
            env_push_block(&env, (ExtBlock){
                .kind = BLK_IF,
                .open_loc = kw_loc,
                .alias_mark = env.alias_len,
                .exit_lbl = exit_lbl,
                .false_lbl = false_lbl,
                .has_else = false,
            });
            continue;
        }

        if (strcmp(kw, "repeat") == 0 && next_is_eol) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            int head_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            int test_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            int exit_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            asm_place_private_label(ctx, head_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            env_push_block(&env, (ExtBlock){
                .kind = BLK_REPEAT,
                .open_loc = kw_loc,
                .alias_mark = env.alias_len,
                .exit_lbl = exit_lbl,
                .head_lbl = head_lbl,
                .test_lbl = test_lbl,
            });
            continue;
        }

        if (strcmp(kw, "while") == 0) {
            (*pos)++;
            int test_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            int exit_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            asm_place_private_label(ctx, test_lbl, mod_idx, *cur_scope, cur_bits, kw_loc);
            ExtGuard g;
            if (!parse_guard(&env, toks, ntoks, pos, &g)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT || strcmp(toks[*pos].text, "do") != 0) {
                expr_free(g.rhs_expr);
                diag_error(&ctx->diags, kw_loc, "expected 'do' after 'while' guard");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            expect_eol_ext(&env, toks, ntoks, pos);
            emit_false_branch(&env, &g, exit_lbl);
            env_push_block(&env, (ExtBlock){
                .kind = BLK_WHILE,
                .open_loc = kw_loc,
                .alias_mark = env.alias_len,
                .exit_lbl = exit_lbl,
                .test_lbl = test_lbl,
            });
            continue;
        }

        if (strcmp(kw, "match") == 0) {
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                diag_error(&ctx->diags, kw_loc, "expected eligible 64-bit register or active alias after 'match'");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            int mreg = 0;
            if (!resolve_ext_reg(&env, toks[*pos].text, &mreg)) {
                diag_error(&ctx->diags, toks[*pos].loc,
                           "'%s' is not an eligible 64-bit register or active alias", toks[*pos].text);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            expect_eol_ext(&env, toks, ntoks, pos);
            int exit_lbl = asm_create_private_label(ctx, mod_idx, kw_loc);
            env_push_block(&env, (ExtBlock){
                .kind = BLK_MATCH,
                .open_loc = kw_loc,
                .alias_mark = env.alias_len,
                .exit_lbl = exit_lbl,
                .false_lbl = -1,
                .has_else = false,
                .has_arm = false,
                .last_arm_was_then = false,
                .else_is_goto = false,
                .match_reg = mreg,
                .match_id = asm_next_match_id(ctx),
            });
            continue;
        }

        /* ---- Alias binding: let name @ reg (, name @ reg)* ---- */
        if (strcmp(kw, "let") == 0) {
            (*pos)++;
            bool let_ok = true;
            for (;;) {
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, kw_loc, "expected alias name in 'let' binding");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    let_ok = false;
                    break;
                }
                const Token *nt = &toks[*pos];
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_AT) {
                    diag_error(&ctx->diags, nt->loc, "expected '@' after alias name '%s'", nt->text);
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    let_ok = false;
                    break;
                }
                (*pos)++;
                if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                    diag_error(&ctx->diags, nt->loc, "expected eligible 64-bit register after '@'");
                    skip_to_eol(toks, ntoks, pos);
                    if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                    let_ok = false;
                    break;
                }
                const Token *rt = &toks[*pos];
                (*pos)++;

                /* Validate alias name: distinct from active aliases, register names, and syntax words */
                bool bad = false;
                if (is_ext_keyword(nt->text)) {
                    diag_error(&ctx->diags, nt->loc, "'%s' is an extension syntax word and cannot be an alias", nt->text);
                    bad = true;
                } else if ((ctx->arch == ARCH_X86 && x86_is_reserved_reg(nt->text)) ||
                           (ctx->arch == ARCH_AARCH64 && a64_is_reserved_reg(nt->text))) {
                    diag_error(&ctx->diags, nt->loc, "'%s' is a register name and cannot be an alias", nt->text);
                    bad = true;
                } else {
                    for (size_t i = 0; i < env.alias_len; i++) {
                        if (strcmp(env.aliases[i].name, nt->text) == 0) {
                            diag_error(&ctx->diags, nt->loc, "alias '%s' is already active in this scope", nt->text);
                            bad = true;
                            break;
                        }
                    }
                }
                int rnum = 0;
                if (!bad) {
                    if (!parse_eligible_phys_reg(ctx->arch, rt->text, &rnum)) {
                        diag_error(&ctx->diags, rt->loc,
                                   "'%s' is not an eligible 64-bit data register (excludes sp/rsp, rip, xzr, narrow regs)",
                                   rt->text);
                        bad = true;
                    }
                }
                if (!bad) env_push_alias(&env, nt->text, rnum);

                if (*pos < ntoks && toks[*pos].kind == TOK_COMMA) {
                    (*pos)++;
                    continue;
                }
                break;
            }
            if (let_ok) expect_eol_ext(&env, toks, ntoks, pos);
            continue;
        }

        /* ---- Stage 3 explicit transfers: break / continue / goto ---- */
        if (strcmp(kw, "break") == 0 && next_is_eol) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            ExtBlock *lp = env_find_loop(&env);
            if (!lp) {
                diag_error(&ctx->diags, kw_loc, "'break' outside of any enclosing loop");
            } else {
                emit_jump_priv(&env, lp->exit_lbl, kw_loc);
            }
            continue;
        }

        if (strcmp(kw, "continue") == 0 && next_is_eol) {
            (*pos)++;
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            ExtBlock *lp = env_find_loop(&env);
            if (!lp) {
                diag_error(&ctx->diags, kw_loc, "'continue' outside of any enclosing loop");
            } else {
                emit_jump_priv(&env, lp->test_lbl, kw_loc);
            }
            continue;
        }

        if (strcmp(kw, "goto") == 0) {
            (*pos)++;
            if (*pos >= ntoks ||
                (toks[*pos].kind != TOK_IDENT && toks[*pos].kind != TOK_DOT_IDENT)) {
                diag_error(&ctx->diags, kw_loc, "expected label name after 'goto'");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            /* Parse explicit label reference (name, .local, or mod.name) */
            size_t start_p = *pos;
            Expr *tgt = expr_parse(toks, ntoks, pos, &ctx->diags);
            if (!tgt || (tgt->kind != EXPR_SYM && tgt->kind != EXPR_LOCAL && tgt->kind != EXPR_QUAL)) {
                diag_error(&ctx->diags, toks[start_p].loc, "'goto' target must be an explicit assembly label");
                expr_free(tgt);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            expect_eol_ext(&env, toks, ntoks, pos);
            char note[64];
            snprintf(note, sizeof(note), "%s %s",
                     ctx->arch == ARCH_X86 ? "jmp" : "b", tgt->sym_name ? tgt->sym_name : "label");
            emit_jump_expr(&env, tgt, kw_loc, note);
            continue;
        }

        /* ---- Memory store: memW[p {+- off}] = s ---- */
        if (parse_mem_width(kw) > 0 && *pos + 1 < ntoks && toks[*pos + 1].kind == TOK_LBRACKET) {
            int w = 0, ptr = 0;
            Expr *off = NULL;
            if (!parse_mem_access(&env, toks, ntoks, pos, &w, &ptr, &off)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            if (*pos >= ntoks || toks[*pos].kind != TOK_EQ) {
                expr_free(off);
                diag_error(&ctx->diags, kw_loc, "expected '=' after mem%d[...] store target", w);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            if (*pos >= ntoks || toks[*pos].kind != TOK_IDENT) {
                expr_free(off);
                diag_error(&ctx->diags, kw_loc, "expected source register or active alias after '='");
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            int src = 0;
            if (!resolve_ext_reg(&env, toks[*pos].text, &src)) {
                expr_free(off);
                diag_error(&ctx->diags, toks[*pos].loc,
                           "'%s' is not an eligible 64-bit register or active alias", toks[*pos].text);
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
                continue;
            }
            (*pos)++;
            if (!expect_eol_ext(&env, toks, ntoks, pos)) {
                expr_free(off);
                continue;
            }
            emit_mem_store(&env, w, ptr, off, src, kw_loc);
            continue;
        }

        /* ---- Register assignment: d = ... ---- */
        if (*pos + 1 < ntoks && toks[*pos + 1].kind == TOK_EQ) {
            if (!parse_reg_assignment(&env, toks, ntoks, pos)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            }
            continue;
        }

        /* ---- Compound register update: d += rhs, d -= rhs, d &= s, d |= s, d ~= s, d <<= k, d >>= k ---- */
        if (*pos + 1 < ntoks && compound_to_binop(toks[*pos + 1].kind) != TOK_EOF) {
            if (!parse_compound_update(&env, toks, ntoks, pos)) {
                skip_to_eol(toks, ntoks, pos);
                if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            }
            continue;
        }

        /* ---- Disallow directives inside do ... end ---- */
        if (asm_is_directive(kw)) {
            diag_error(&ctx->diags, kw_loc,
                       "directive '%s' is not permitted inside 'do ... end' in this edition", kw);
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
            continue;
        }

        /* ---- Raw instruction at any nesting depth ---- */
        /* Mechanical instruction expansions (addr, ldsym, movi) */
        if (asm_try_expand_mech_insn(ctx, mod_idx, *cur_scope, cur_bits, toks, ntoks, pos)) {
            continue;
        }

        void *insn = NULL;
        if (ctx->arch == ARCH_X86) {
            insn = x86_parse_insn(toks, ntoks, pos, cur_bits, &ctx->diags);
        } else {
            insn = a64_parse_insn(toks, ntoks, pos, &ctx->diags);
        }
        if (insn) {
            expect_eol_ext(&env, toks, ntoks, pos);
            asm_emit_insn_stmt(ctx, mod_idx, *cur_scope, cur_bits, kw_loc, insn, NULL);
        } else {
            skip_to_eol(toks, ntoks, pos);
            if (*pos < ntoks && toks[*pos].kind == TOK_NEWLINE) (*pos)++;
        }
    }

    if (env.blk_len > 0) {
        ExtBlock *unclosed = &env.blocks[env.blk_len - 1];
        diag_error(&ctx->diags, unclosed->open_loc,
                   "unterminated scoped block (missing matching '%s' before end of file)",
                   unclosed->kind == BLK_REPEAT ? "until" : "end");
    }

    env_free(&env);
    return ctx->diags.len == 0;
}
