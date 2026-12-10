#!/usr/bin/env bash
# Cross-host GPU lowering identity test for WP4 (std/gpu/shader_ir.asm + std/gpu/adreno/ir3.asm).
# Runs the exact same C test suite exercising all shader_ir builders and ir3_lower_shader_ir(_prov)
# across 6 real shader workloads + edge/error cases on:
#   1. Native x86-64 (--abi sysv_x64, portable)
#   2. Emulated AArch64 (--abi aapcs64, portable)
#   3. Reference AArch64 (original pre-WP4 routines from git `main`, if available)
# and requires byte-identical ShaderIrOp streams, lowered ir3 GPU binaries, ShaderArtifact
# metadata, and ShaderProvRec/ShaderRegRec provenance buffers across all three.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

KY="./sapphire"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp4_gpu_diff.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== WP4 Cross-Host GPU Lowering Identity (shader_ir + adreno/ir3) ==="

# 1. Verify strict contracts PROVEN on both ABIs (selfhost + C17 seed parity)
cat > "$TMP/wp4_contracts.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
org 0x400000
emit shir.text
emit ir3.text
EOF

for abi in aapcs64 sysv_x64; do
    "$KY" check --target "$abi" --contracts "$TMP/wp4_contracts.asm" > "$TMP/adv_strict_${abi}.txt"
    "$KY" advise --no-lint --no-fmt --target "$abi" --contracts "$TMP/wp4_contracts.asm" > "$TMP/adv_sh_${abi}.txt"
    ./bootstrap/sapphire advise --target "$abi" --contracts "$TMP/wp4_contracts.asm" > "$TMP/adv_c_${abi}.txt"
    cmp "$TMP/adv_sh_${abi}.txt" "$TMP/adv_c_${abi}.txt"
    cnt="$(grep -c '^\[PROVEN  \]' "$TMP/adv_strict_${abi}.txt")"
    if [ "$cnt" -ne 58 ] || ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/adv_strict_${abi}.txt"; then
        echo "FAIL: WP4 strict contracts on $abi (proven=$cnt)"
        cat "$TMP/adv_strict_${abi}.txt"
        exit 1
    fi
    echo "  PASS: advise --abi $abi --contracts --strict -> 58/58 PROVEN, 0 findings (selfhost == seed)"
done

# 2. Portable wrapper exporting all shader_ir builders + ir3_lower_shader_ir(_prov)
cat > "$TMP/wp4_wrap_port.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
export k_shir_init_desc
export k_shir_emit
export k_shir_mov_imm
export k_shir_mov_reg
export k_shir_mov_uniform
export k_shir_mov_sys
export k_shir_binop
export k_shir_immop
export k_shir_store_u32
export k_shir_load_u32
export k_shir_end
export k_shir_unop
export k_shir_fma
export k_shir_if
export k_shir_else
export k_shir_endif
export k_shir_while_begin
export k_shir_while_cond
export k_shir_while_end
export k_shir_bary_f
export k_shir_set_stage
export k_shir_sample_tex2d
export k_shir_prov_push
export k_shir_reg_push
export k_ir3_lower
export k_ir3_lower_prov

region text, alloc, exec, align=16
k_shir_init_desc:
    do
        tail_invoke shir.init_desc
    end
k_shir_emit:
    do
        tail_invoke shir.emit_op
    end
k_shir_mov_imm:
    do
        tail_invoke shir.mov_imm
    end
k_shir_mov_reg:
    do
        tail_invoke shir.mov_reg
    end
k_shir_mov_uniform:
    do
        tail_invoke shir.mov_uniform
    end
k_shir_mov_sys:
    do
        tail_invoke shir.mov_sys
    end
k_shir_binop:
    do
        tail_invoke shir.binop
    end
k_shir_immop:
    do
        tail_invoke shir.immop
    end
k_shir_store_u32:
    do
        tail_invoke shir.store_u32
    end
k_shir_load_u32:
    do
        tail_invoke shir.load_u32
    end
k_shir_end:
    do
        tail_invoke shir.end_shader
    end
k_shir_unop:
    do
        tail_invoke shir.unop
    end
k_shir_fma:
    do
        tail_invoke shir.fma
    end
k_shir_if:
    do
        tail_invoke shir.emit_if
    end
k_shir_else:
    do
        tail_invoke shir.emit_else
    end
k_shir_endif:
    do
        tail_invoke shir.emit_endif
    end
k_shir_while_begin:
    do
        tail_invoke shir.while_begin
    end
k_shir_while_cond:
    do
        tail_invoke shir.while_cond
    end
k_shir_while_end:
    do
        tail_invoke shir.while_end
    end
k_shir_bary_f:
    do
        tail_invoke shir.bary_f
    end
k_shir_set_stage:
    do
        tail_invoke shir.set_stage
    end
k_shir_sample_tex2d:
    do
        tail_invoke shir.sample_tex2d
    end
k_shir_prov_push:
    do
        tail_invoke shir.prov_push
    end
k_shir_reg_push:
    do
        tail_invoke shir.reg_push
    end
k_ir3_lower:
    do
        tail_invoke ir3.lower
    end
k_ir3_lower_prov:
    do
        tail_invoke ir3.lower_with_prov
    end
emit shir.text
emit ir3.text
end
EOF

# 3. C differential driver exercising all builders + 6 real shader workloads + edge cases
cat > "$TMP/wp4_driver.c" << 'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint8_t op, dst, src0, src1; uint32_t imm32; } ShaderIrOp;
typedef struct {
    ShaderIrOp *ops; uint64_t count; uint64_t cap;
    uint32_t local_x, local_y, local_z, num_bufs;
} ShaderIr;
typedef struct {
    uint64_t code_bytes;
    uint32_t instr_units, full_regs, const_vec4s, buf_cbase, user_cbase, flags;
} ShaderArtifact;
typedef struct { uint32_t byte_off, byte_len, ir_op_idx, flags; } ShaderProvRec;
typedef struct { uint32_t start_off, end_off; uint16_t vreg; uint8_t hw_class, flags; uint32_t hw_reg; } ShaderRegRec;
typedef struct {
    ShaderProvRec *recs; uint64_t rec_cnt, rec_cap;
    ShaderRegRec  *regs; uint64_t reg_cnt, reg_cap;
} ShaderProvSink;

typedef struct {
    ShaderIrOp *ops_buf;
    uint32_t cap, local_x, local_y, local_z, num_bufs, _pad;
} ShaderIrDesc;

extern uint64_t k_shir_init_desc(ShaderIr*, const ShaderIrDesc*);
static uint64_t k_shir_init(ShaderIr *ir, ShaderIrOp *ops, uint32_t cap,
                            uint32_t lx, uint32_t ly, uint32_t lz, uint32_t nb) {
    ShaderIrDesc d = { ops, cap, lx, ly, lz, nb, 0 };
    return k_shir_init_desc(ir, &d);
}
extern uint64_t k_shir_emit(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_mov_imm(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_reg(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_uniform(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_sys(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_binop(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_immop(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_store_u32(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_load_u32(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_end(ShaderIr*);
extern uint64_t k_shir_unop(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_fma(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_if(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_else(ShaderIr*);
extern uint64_t k_shir_endif(ShaderIr*);
extern uint64_t k_shir_while_begin(ShaderIr*);
extern uint64_t k_shir_while_cond(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_while_end(ShaderIr*);
extern uint64_t k_shir_bary_f(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_set_stage(ShaderIr*, uint32_t);
extern uint64_t k_shir_sample_tex2d(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern void     k_shir_prov_push(ShaderProvSink*, uint32_t, uint32_t, uint32_t, uint32_t);
extern void     k_shir_reg_push(ShaderProvSink*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_ir3_lower(ShaderIr*, uint64_t*, uint64_t, ShaderArtifact*);
extern uint64_t k_ir3_lower_prov(ShaderIr*, uint64_t*, uint64_t, ShaderArtifact*, ShaderProvSink*);

static void write_u64(FILE *f, uint64_t v) {
    assert(fwrite(&v, 8, 1, f) == 1);
}

static void run_case(FILE *f, uint32_t tag, ShaderIr *ir, int use_prov) {
    uint64_t code[1024];
    ShaderArtifact art;
    ShaderProvRec recs[1024];
    ShaderRegRec  regs[64];
    ShaderProvSink sink;
    memset(code, 0xaa, sizeof(code));
    memset(&art, 0x55, sizeof(art));
    memset(recs, 0xcc, sizeof(recs));
    memset(regs, 0xdd, sizeof(regs));
    sink.recs = recs; sink.rec_cnt = 0; sink.rec_cap = 1024;
    sink.regs = regs; sink.reg_cnt = 0; sink.reg_cap = 64;

    uint64_t ok = use_prov
        ? k_ir3_lower_prov(ir, code, 1024, &art, &sink)
        : k_ir3_lower(ir, code, 1024, &art);

    write_u64(f, tag);
    write_u64(f, ok);
    write_u64(f, ir->count);
    if (ir->count > 0) {
        assert(fwrite(ir->ops, sizeof(ShaderIrOp), ir->count, f) == ir->count);
    }
    if (ok) {
        assert(art.code_bytes > 0 && art.code_bytes <= sizeof(code));
        assert(fwrite(&art, sizeof(art), 1, f) == 1);
        assert(fwrite(code, 1, art.code_bytes, f) == art.code_bytes);
        if (use_prov) {
            write_u64(f, sink.rec_cnt);
            write_u64(f, sink.reg_cnt);
            if (sink.rec_cnt > 0)
                assert(fwrite(recs, sizeof(ShaderProvRec), sink.rec_cnt, f) == sink.rec_cnt);
            if (sink.reg_cnt > 0)
                assert(fwrite(regs, sizeof(ShaderRegRec), sink.reg_cnt, f) == sink.reg_cnt);
        }
    }
}

int main(int argc, char **argv) {
    assert(argc == 2);
    FILE *out = fopen(argv[1], "wb");
    assert(out != NULL);

    ShaderIrOp ops[256];
    ShaderIr ir;

    /* 0. Builder validation + shir_prov_push / shir_reg_push direct tests */
    write_u64(out, k_shir_init(&ir, ops, 256, 0, 8, 1, 1));
    write_u64(out, k_shir_init(&ir, ops, 256, 8, 0, 1, 1));
    write_u64(out, k_shir_init(&ir, ops, 256, 8, 8, 0, 1));
    write_u64(out, k_shir_init(&ir, ops, 256, 8, 8, 1, 5));
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 2) == 1);
    write_u64(out, k_shir_mov_imm(&ir, 128, 1));
    write_u64(out, k_shir_mov_reg(&ir, 0, 128));
    write_u64(out, k_shir_mov_uniform(&ir, 0, 64));
    write_u64(out, k_shir_mov_sys(&ir, 0, 23));
    write_u64(out, k_shir_store_u32(&ir, 2, 0, 0));
    write_u64(out, k_shir_load_u32(&ir, 0, 2, 0));
    write_u64(out, k_shir_unop(&ir, 1, 0, 0));
    write_u64(out, k_shir_set_stage(&ir, 3));
    assert(ir.count == 0);
    {
        ShaderProvRec r[2]; ShaderRegRec g[2];
        memset(r, 0, sizeof(r)); memset(g, 0, sizeof(g));
        ShaderProvSink s = { .recs = r, .rec_cnt = 0, .rec_cap = 2, .regs = g, .reg_cnt = 0, .reg_cap = 2 };
        k_shir_prov_push(NULL, 0, 8, 0, 1);
        k_shir_reg_push(NULL, 0, 8, 0, 4);
        k_shir_prov_push(&s, 0, 8, 1, 2);
        k_shir_prov_push(&s, 8, 8, 2, 4);
        k_shir_prov_push(&s, 16, 8, 3, 8); /* cap=2 -> dropped */
        k_shir_reg_push(&s, 0, 16, 0x020001u, 5);
        k_shir_reg_push(&s, 0, 16, 0x020002u, 6);
        k_shir_reg_push(&s, 0, 16, 0x020003u, 7); /* cap=2 -> dropped */
        write_u64(out, s.rec_cnt);
        write_u64(out, s.reg_cnt);
        assert(fwrite(r, sizeof(ShaderProvRec), 2, out) == 2);
        assert(fwrite(g, sizeof(ShaderRegRec), 2, out) == 2);
    }

    /* Case 1: Phase 2 compute XOR RGBA shader (6-reg tier, MUL_U32, inline & materialized imm32, LOAD/STORE) */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 1) == 1);
    assert(k_shir_mov_sys(&ir, 0, 6) == 1);
    assert(k_shir_mov_sys(&ir, 1, 7) == 1);
    assert(k_shir_mov_sys(&ir, 8, 0) == 1);
    assert(k_shir_mov_sys(&ir, 9, 3) == 1);
    assert(k_shir_mov_uniform(&ir, 2, 0) == 1);
    assert(k_shir_binop(&ir, 6, 3, 1, 2) == 1);
    assert(k_shir_binop(&ir, 4, 4, 3, 0) == 1);
    assert(k_shir_binop(&ir, 5, 10, 4, 8) == 1);
    assert(k_shir_binop(&ir, 7, 11, 10, 9) == 1);
    assert(k_shir_immop(&ir, 10, 5, 4, 2) == 1);
    assert(k_shir_immop(&ir, 11, 12, 5, 1) == 1);
    assert(k_shir_load_u32(&ir, 6, 0, 5) == 1);
    assert(k_shir_binop(&ir, 9, 7, 0, 1) == 1);
    assert(k_shir_immop(&ir, 14, 7, 7, 0xff000000u) == 1);
    assert(k_shir_immop(&ir, 12, 7, 7, (uint32_t)-5) == 1);
    assert(k_shir_immop(&ir, 13, 7, 7, 0x00ffffffu) == 1);
    assert(k_shir_mov_reg(&ir, 13, 7) == 1);
    assert(k_shir_store_u32(&ir, 0, 5, 13) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 1, &ir, 0);
    run_case(out, 101, &ir, 1);

    /* Case 2: Phase 3 f32 + SFU + nested if/else/while + v0..v31 (10-reg tier + provenance) */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 1) == 1);
    assert(k_shir_mov_sys(&ir, 0, 6) == 1);
    assert(k_shir_unop(&ir, 30, 1, 0) == 1);       /* U32_TO_F32 */
    assert(k_shir_mov_imm(&ir, 2, 0x40200000u) == 1); /* 2.5f */
    assert(k_shir_mov_imm(&ir, 3, 0xbe800000u) == 1); /* -0.25f */
    assert(k_shir_fma(&ir, 24, 1, 2, 3) == 1);
    assert(k_shir_binop(&ir, 18, 24, 24, 2) == 1); /* FADD */
    assert(k_shir_binop(&ir, 19, 24, 24, 3) == 1); /* FSUB */
    assert(k_shir_binop(&ir, 20, 24, 24, 2) == 1); /* FMUL */
    assert(k_shir_binop(&ir, 21, 24, 24, 2) == 1); /* FMIN */
    assert(k_shir_binop(&ir, 22, 24, 24, 3) == 1); /* FMAX */
    assert(k_shir_unop(&ir, 24, 24, 24) == 1);     /* FNEG */
    assert(k_shir_unop(&ir, 25, 24, 24) == 1);     /* FABS */
    assert(k_shir_unop(&ir, 29, 24, 24) == 1);     /* FFLOOR */
    assert(k_shir_unop(&ir, 26, 27, 2) == 1);      /* FRCP */
    assert(k_shir_unop(&ir, 27, 28, 2) == 1);      /* FRSQ */
    assert(k_shir_unop(&ir, 28, 29, 2) == 1);      /* FSQRT */
    assert(k_shir_unop(&ir, 47, 27, 2) == 1);      /* FSIN */
    assert(k_shir_unop(&ir, 48, 28, 2) == 1);      /* FCOS */
    assert(k_shir_unop(&ir, 49, 29, 2) == 1);      /* FEXP2 */
    assert(k_shir_unop(&ir, 50, 27, 2) == 1);      /* FLOG2 */
    assert(k_shir_unop(&ir, 51, 28, 2) == 1);      /* FFRACT */
    assert(k_shir_unop(&ir, 31, 30, 24) == 1);     /* F32_TO_U32 */
    assert(k_shir_unop(&ir, 32, 31, 30) == 1);     /* S32_TO_F32 */
    assert(k_shir_unop(&ir, 33, 10, 31) == 1);     /* F32_TO_S32 */
    assert(k_shir_mov_imm(&ir, 25, 0) == 1);
    assert(k_shir_mov_imm(&ir, 26, 0) == 1);
    assert(k_shir_if(&ir, 1, 0, 1, 2) == 1);       /* if f32 v1 < v2 */
    assert(k_shir_if(&ir, 0, 5, 0, 25) == 1);      /* if u32 v0 != v25 */
    assert(k_shir_mov_imm(&ir, 25, 10) == 1);
    assert(k_shir_else(&ir) == 1);
    assert(k_shir_mov_imm(&ir, 25, 20) == 1);
    assert(k_shir_endif(&ir) == 1);
    assert(k_shir_else(&ir) == 1);
    assert(k_shir_while_begin(&ir) == 1);
    assert(k_shir_while_cond(&ir, 2, 5, 26, 0) == 1); /* while s32 v26 != v0 */
    assert(k_shir_binop(&ir, 4, 25, 25, 26) == 1);
    assert(k_shir_immop(&ir, 12, 26, 26, 1) == 1);
    assert(k_shir_while_end(&ir) == 1);
    assert(k_shir_endif(&ir) == 1);
    assert(k_shir_store_u32(&ir, 0, 0, 25) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 2, &ir, 1);

    /* Case 3: Track 3 LDS + barrier + global atomic_add */
    assert(k_shir_init(&ir, ops, 256, 16, 1, 1, 2) == 1);
    assert(k_shir_emit(&ir, 44, 0, 0, 0, 4096) == 1); /* SHARED_BYTES = 4096 */
    assert(k_shir_mov_sys(&ir, 0, 0) == 1);
    assert(k_shir_immop(&ir, 10, 1, 0, 2) == 1);
    assert(k_shir_emit(&ir, 41, 0, 1, 0, 0) == 1);    /* STORE_SHARED_U32 */
    assert(k_shir_emit(&ir, 42, 0, 0, 0, 0) == 1);    /* BARRIER */
    assert(k_shir_emit(&ir, 40, 2, 1, 0, 0) == 1);    /* LOAD_SHARED_U32 */
    assert(k_shir_emit(&ir, 43, 3, 1, 2, 1) == 1);    /* ATOMIC_ADD_U32 buf1 */
    assert(k_shir_store_u32(&ir, 0, 1, 3) == 1);
    /* Intentionally omit SH_OP_END to test auto-end generation */
    run_case(out, 3, &ir, 1);

    /* Case 4: Track 4/5 Vertex + Fragment (in_pos/in_col, bary_f, sample_tex2d, high uniform cslot >= 16) */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_set_stage(&ir, 2) == 1); /* FRAGMENT */
    assert(k_shir_bary_f(&ir, 0, 0, 0) == 1);
    assert(k_shir_bary_f(&ir, 1, 1, 1) == 1);
    assert(k_shir_mov_uniform(&ir, 2, 18) == 1); /* triggers const_vec4s = 8 */
    assert(k_shir_sample_tex2d(&ir, 4, 0, 1, 2) == 1);
    assert(k_shir_mov_sys(&ir, 8, 9) == 1);  /* IN_POS_X */
    assert(k_shir_mov_sys(&ir, 9, 13) == 1); /* IN_COL_X */
    assert(k_shir_end(&ir) == 1);
    run_case(out, 4, &ir, 1);

    /* Case 5: Extended ops (SELECT, F16_LO/HI/PACK, DDX/DDY, CMP, F*_IMM, FMAMK/FMAAK/FNMA/FSIN_TURN/FCOS_TURN) */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 1) == 1);
    assert(k_shir_mov_imm(&ir, 0, 0x3f800000u) == 1);
    assert(k_shir_mov_imm(&ir, 1, 0x40000000u) == 1);
    assert(k_shir_mov_imm(&ir, 2, 1) == 1);
    assert(k_shir_emit(&ir, 52, 3, 2, 0, 1) == 1);          /* SELECT */
    assert(k_shir_emit(&ir, 53, 4, 0, 0, 0) == 1);          /* F16_LO_TO_F32 */
    assert(k_shir_emit(&ir, 54, 5, 0, 0, 0) == 1);          /* F16_HI_TO_F32 */
    assert(k_shir_emit(&ir, 55, 6, 4, 5, 0) == 1);          /* PACK_F16 */
    assert(k_shir_emit(&ir, 56, 7, 0, 0, 0) == 1);          /* DDX */
    assert(k_shir_emit(&ir, 57, 8, 1, 0, 0) == 1);          /* DDY */
    assert(k_shir_emit(&ir, 58, 9, 0, 1, (1u << 8) | 0u) == 1); /* CMP f32 LT */
    assert(k_shir_emit(&ir, 59, 10, 0, 0, 0x3f000000u) == 1); /* FADD_IMM */
    assert(k_shir_emit(&ir, 60, 10, 10, 0, 0x3f000000u) == 1); /* FSUB_IMM */
    assert(k_shir_emit(&ir, 61, 10, 10, 0, 0x40000000u) == 1); /* FMUL_IMM */
    assert(k_shir_emit(&ir, 62, 10, 10, 0, 0x40400000u) == 1); /* FMIN_IMM */
    assert(k_shir_emit(&ir, 63, 10, 10, 0, 0xbf800000u) == 1); /* FMAX_IMM */
    assert(k_shir_emit(&ir, 64, 10, 10, 0, 0x3f800000u) == 1); /* FRSUB_IMM */
    assert(k_shir_emit(&ir, 65, 11, 0, 1, 0x3f000000u) == 1);  /* FMAMK */
    assert(k_shir_emit(&ir, 66, 12, 0, 1, 0x3f000000u) == 1);  /* FMAAK */
    assert(k_shir_emit(&ir, 67, 13, 0, 1, 10) == 1);           /* FNMA */
    assert(k_shir_emit(&ir, 68, 14, 0, 0, 0) == 1);            /* FSIN_TURN */
    assert(k_shir_emit(&ir, 69, 15, 0, 0, 0) == 1);            /* FCOS_TURN */
    assert(k_shir_end(&ir) == 1);
    run_case(out, 5, &ir, 1);

    /* Case 6: Error / boundary rejections */
    /* 6a: unclosed IF */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_if(&ir, 0, 0, 0, 1) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 601, &ir, 0);
    /* 6b: bary after ei */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_bary_f(&ir, 0, 0, 1) == 1);
    assert(k_shir_bary_f(&ir, 1, 1, 0) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 602, &ir, 0);
    /* 6c: vreg >= 32 */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_mov_imm(&ir, 32, 0) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 603, &ir, 0);
    /* 6d: unaligned SHARED_BYTES */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_emit(&ir, 44, 0, 0, 0, 7) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case(out, 604, &ir, 0);

    fclose(out);
    return 0;
}
EOF

# 4. Build & run native x86-64 (--abi sysv_x64)
"$KY" build --target sysv_x64 --emit obj "$TMP/wp4_wrap_port.asm" -o "$TMP/wp4_x64.o"
gcc -O2 "$TMP/wp4_driver.c" "$TMP/wp4_x64.o" -o "$TMP/wp4_drv_x64"
"$TMP/wp4_drv_x64" "$TMP/out_x64.bin"
sz_x64="$(wc -c < "$TMP/out_x64.bin")"
echo "  RUN:  sysv_x64 [NATIVE]   -> ${sz_x64} bytes"

# 5. Build & run emulated AArch64 (--abi aapcs64)
if [ "$A64_CAN_RUN" = "1" ]; then
    "$KY" build --target aapcs64 --emit obj "$TMP/wp4_wrap_port.asm" -o "$TMP/wp4_a64.o"
    $A64_CC -O2 "$TMP/wp4_driver.c" "$TMP/wp4_a64.o" -o "$TMP/wp4_drv_a64"
    run_a64 "$TMP/wp4_drv_a64" "$TMP/out_a64.bin"
    sz_a64="$(wc -c < "$TMP/out_a64.bin")"
    echo "  RUN:  aapcs64  [EMULATED] -> ${sz_a64} bytes"
    cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
    echo "  PASS: sysv_x64 (NATIVE) == aapcs64 (EMULATED) byte-for-byte (${sz_x64} bytes)"

    # 6. Reference mode vs the preserved pre-WP4 native AArch64 lowerers
    if [ -f tests/difftest/ref/std/gpu/adreno/ir3.asm ]; then
        mkdir -p "$TMP/ref/std/gpu/adreno"
        cp tests/difftest/ref/std/gpu/shader_ir.asm "$TMP/ref/std/gpu/shader_ir.asm"
        cp tests/difftest/ref/std/gpu/adreno/ir3.asm "$TMP/ref/std/gpu/adreno/ir3.asm"
        cat > "$TMP/wp4_wrap_ref.asm" << 'EOF'
import "ref/std/gpu/shader_ir.asm" as shir
import "ref/std/gpu/adreno/ir3.asm" as ir3
export k_shir_init_desc
export k_shir_emit
export k_shir_mov_imm
export k_shir_mov_reg
export k_shir_mov_uniform
export k_shir_mov_sys
export k_shir_binop
export k_shir_immop
export k_shir_store_u32
export k_shir_load_u32
export k_shir_end
export k_shir_unop
export k_shir_fma
export k_shir_if
export k_shir_else
export k_shir_endif
export k_shir_while_begin
export k_shir_while_cond
export k_shir_while_end
export k_shir_bary_f
export k_shir_set_stage
export k_shir_sample_tex2d
export k_shir_prov_push
export k_shir_reg_push
export k_ir3_lower
export k_ir3_lower_prov

region text, alloc, exec, align=16
k_shir_init_desc:
    mov x7, x1
    ldr x1, [x7, 0]
    ldr w2, [x7, 8]
    ldr w3, [x7, 12]
    ldr w4, [x7, 16]
    ldr w5, [x7, 20]
    ldr w6, [x7, 24]
    b shir.shir_init
k_shir_emit:         b shir.shir_emit
k_shir_mov_imm:      b shir.shir_mov_imm
k_shir_mov_reg:      b shir.shir_mov_reg
k_shir_mov_uniform:  b shir.shir_mov_uniform
k_shir_mov_sys:      b shir.shir_mov_sys
k_shir_binop:        b shir.shir_binop
k_shir_immop:        b shir.shir_immop
k_shir_store_u32:    b shir.shir_store_u32
k_shir_load_u32:     b shir.shir_load_u32
k_shir_end:          b shir.shir_end
k_shir_unop:         b shir.shir_unop
k_shir_fma:          b shir.shir_fma
k_shir_if:           b shir.shir_if
k_shir_else:         b shir.shir_else
k_shir_endif:        b shir.shir_endif
k_shir_while_begin:  b shir.shir_while_begin
k_shir_while_cond:   b shir.shir_while_cond
k_shir_while_end:    b shir.shir_while_end
k_shir_bary_f:       b shir.shir_bary_f
k_shir_set_stage:    b shir.shir_set_stage
k_shir_sample_tex2d: b shir.shir_sample_tex2d
k_shir_prov_push:    b shir.shir_prov_push
k_shir_reg_push:     b shir.shir_reg_push
k_ir3_lower:         b ir3.ir3_lower_shader_ir
k_ir3_lower_prov:    b ir3.ir3_lower_shader_ir_prov
emit shir.text
emit ir3.text
end
EOF
        "$KY" build --target aapcs64 -I "$TMP/ref" --emit obj "$TMP/wp4_wrap_ref.asm" -o "$TMP/wp4_ref.o"
        $A64_CC -O2 "$TMP/wp4_driver.c" "$TMP/wp4_ref.o" -o "$TMP/wp4_drv_ref"
        run_a64 "$TMP/wp4_drv_ref" "$TMP/out_ref.bin"
        sz_ref="$(wc -c < "$TMP/out_ref.bin")"
        echo "  RUN:  main-ref [EMULATED] -> ${sz_ref} bytes"
        cmp "$TMP/out_x64.bin" "$TMP/out_ref.bin"
        cmp "$TMP/out_a64.bin" "$TMP/out_ref.bin"
        echo "  PASS: portable (sysv_x64 + aapcs64) == pre-WP4 reference byte-for-byte (${sz_ref} bytes)"
    else
        echo "FAIL: tests/difftest/ref/std/gpu reference copies missing" >&2
        exit 1
    fi
else
    echo "  SKIP: AArch64 cross-compiler/qemu not available"
fi
