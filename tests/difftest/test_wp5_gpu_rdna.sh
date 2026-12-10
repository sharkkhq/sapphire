#!/usr/bin/env bash
# Cross-host GPU lowering identity test for WP5 (std/gpu/amd/rdna.asm).
# Exercises all RDNA2 (GFX10.3) and RDNA3 (GFX11) lowering entry points, low-level encoders,
# compute/vertex/fragment workloads, provenance/reg-alloc buffers, and error cases on:
#   1. Native x86-64 (--abi sysv_x64, portable)
#   2. Emulated AArch64 (--abi aapcs64, portable)
#   3. Preserved pre-WP5 reference AArch64 (tests/difftest/ref/std/gpu/amd/rdna.asm)
# and requires byte-identical outputs across all three.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

KY="./sapphire"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp5_gpu_diff.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== WP5 Cross-Host GPU Lowering Identity (amd/rdna: RDNA2 + RDNA3) ==="

# 1. Verify strict contracts PROVEN on both ABIs (selfhost + C17 seed parity)
cat > "$TMP/wp5_contracts.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/amd/rdna.asm" as rdna
org 0x400000
emit rdna.text
EOF

for abi in aapcs64 sysv_x64; do
    "$KY" check --target "$abi" --contracts "$TMP/wp5_contracts.asm" > "$TMP/adv_strict_${abi}.txt"
    "$KY" advise --no-lint --no-fmt --target "$abi" --contracts "$TMP/wp5_contracts.asm" > "$TMP/adv_sh_${abi}.txt"
    ./bootstrap/sapphire advise --target "$abi" --contracts "$TMP/wp5_contracts.asm" > "$TMP/adv_c_${abi}.txt"
    cmp "$TMP/adv_sh_${abi}.txt" "$TMP/adv_c_${abi}.txt"
    cnt="$(grep -c '^\[PROVEN  \]' "$TMP/adv_strict_${abi}.txt")"
    if [ "$cnt" -ne 16 ] || ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/adv_strict_${abi}.txt"; then
        echo "FAIL: WP5 strict contracts on $abi (proven=$cnt)"
        cat "$TMP/adv_strict_${abi}.txt"
        exit 1
    fi
    echo "  PASS: advise --abi $abi --contracts --strict -> 16/16 PROVEN, 0 findings (selfhost == seed)"
done

# 2. Portable wrapper exporting rdna entry points + low-level encoders + shader_ir builders
cat > "$TMP/wp5_wrap_port.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/amd/rdna.asm" as rdna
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
export k_rdna_enc_vop1
export k_rdna_enc_vop2
export k_rdna_enc_vop3_pack
export k_rdna_enc_vcmp
export k_rdna_inline_imm
export k_rdna_patch_branch
export k_rdna_reg_push
export k_rdna_lower
export k_rdna3_lower
export k_rdna_lower_gen
export k_rdna_lower_prov

region text, alloc, exec, align=16
k_shir_init_desc:    do
                         tail_invoke shir.init_desc
                     end
k_shir_emit:         do
                         tail_invoke shir.emit_op
                     end
k_shir_mov_imm:      do
                         tail_invoke shir.mov_imm
                     end
k_shir_mov_reg:      do
                         tail_invoke shir.mov_reg
                     end
k_shir_mov_uniform:  do
                         tail_invoke shir.mov_uniform
                     end
k_shir_mov_sys:      do
                         tail_invoke shir.mov_sys
                     end
k_shir_binop:        do
                         tail_invoke shir.binop
                     end
k_shir_immop:        do
                         tail_invoke shir.immop
                     end
k_shir_store_u32:    do
                         tail_invoke shir.store_u32
                     end
k_shir_load_u32:     do
                         tail_invoke shir.load_u32
                     end
k_shir_end:          do
                         tail_invoke shir.end_shader
                     end
k_shir_unop:         do
                         tail_invoke shir.unop
                     end
k_shir_fma:          do
                         tail_invoke shir.fma
                     end
k_shir_if:           do
                         tail_invoke shir.emit_if
                     end
k_shir_else:         do
                         tail_invoke shir.emit_else
                     end
k_shir_endif:        do
                         tail_invoke shir.emit_endif
                     end
k_shir_while_begin:  do
                         tail_invoke shir.while_begin
                     end
k_shir_while_cond:   do
                         tail_invoke shir.while_cond
                     end
k_shir_while_end:    do
                         tail_invoke shir.while_end
                     end
k_shir_bary_f:       do
                         tail_invoke shir.bary_f
                     end
k_shir_set_stage:    do
                         tail_invoke shir.set_stage
                     end
k_shir_sample_tex2d: do
                         tail_invoke shir.sample_tex2d
                     end
k_rdna_enc_vop1:     do
                         tail_invoke rdna.enc_vop1
                     end
k_rdna_enc_vop2:     do
                         tail_invoke rdna.enc_vop2
                     end
k_rdna_enc_vop3_pack:
    do
        frame save abi.lr, align 16
            let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
            invoke rdna.enc_vop3
            t0 = r1
            t0 <<= 32
            r0 |= t0
        end
        ret
    end
k_rdna_enc_vcmp:     do
                         tail_invoke rdna.enc_vcmp
                     end
k_rdna_inline_imm:   do
                         tail_invoke rdna.inline_imm
                     end
k_rdna_patch_branch: do
                         tail_invoke rdna.patch_branch
                     end
k_rdna_reg_push:     do
                         tail_invoke rdna.reg_push
                     end
k_rdna_lower:        do
                         tail_invoke rdna.lower
                     end
k_rdna3_lower:       do
                         tail_invoke rdna.lower_rdna3
                     end
k_rdna_lower_gen:    do
                         tail_invoke rdna.lower_gen
                     end
k_rdna_lower_prov:   do
                         tail_invoke rdna.lower_with_prov
                     end
emit shir.text
emit rdna.text
end
EOF

# 3. C differential driver exercising all RDNA2 + RDNA3 workloads, encoders, provenance & error cases
cat > "$TMP/wp5_driver.c" << 'EOF'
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
    uint32_t *base; uint64_t count, cap, gen;
    ShaderProvSink *prov; uint32_t cur_op, cur_flags;
} RdnaOut;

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

extern uint32_t k_rdna_enc_vop1(uint32_t, uint32_t, uint32_t);
extern uint32_t k_rdna_enc_vop2(uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_rdna_enc_vop3_pack(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint32_t k_rdna_enc_vcmp(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint32_t k_rdna_inline_imm(uint32_t);
extern uint64_t k_rdna_patch_branch(RdnaOut*, uint64_t, uint64_t);
extern void     k_rdna_reg_push(ShaderProvSink*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_rdna_lower(ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*);
extern uint64_t k_rdna3_lower(ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*);
extern uint64_t k_rdna_lower_gen(ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*, uint32_t);
extern uint64_t k_rdna_lower_prov(ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*, uint32_t, ShaderProvSink*);

static void write_u64(FILE *f, uint64_t v) {
    assert(fwrite(&v, 8, 1, f) == 1);
}

static void run_case_gen(FILE *f, uint32_t tag, ShaderIr *ir, uint32_t gen, int mode) {
    uint32_t code[2048];
    ShaderArtifact art;
    ShaderProvRec recs[2048];
    ShaderRegRec  regs[128];
    ShaderProvSink sink;
    memset(code, 0xaa, sizeof(code));
    memset(&art, 0x55, sizeof(art));
    memset(recs, 0xcc, sizeof(recs));
    memset(regs, 0xdd, sizeof(regs));
    sink.recs = recs; sink.rec_cnt = 0; sink.rec_cap = 2048;
    sink.regs = regs; sink.reg_cnt = 0; sink.reg_cap = 128;

    uint64_t ok = 0;
    if (mode == 0) {
        ok = (gen == 11) ? k_rdna3_lower(ir, code, 2048, &art)
                         : k_rdna_lower(ir, code, 2048, &art);
    } else if (mode == 1) {
        ok = k_rdna_lower_gen(ir, code, 2048, &art, gen);
    } else {
        ok = k_rdna_lower_prov(ir, code, 2048, &art, gen, &sink);
    }

    write_u64(f, tag);
    write_u64(f, gen);
    write_u64(f, (uint64_t)mode);
    write_u64(f, ok);
    if (ok) {
        assert(art.code_bytes > 0 && art.code_bytes <= sizeof(code));
        assert((art.code_bytes & 255) == 0);
        assert(fwrite(&art, sizeof(art), 1, f) == 1);
        assert(fwrite(code, 1, art.code_bytes, f) == art.code_bytes);
        if (mode == 2) {
            write_u64(f, sink.rec_cnt);
            write_u64(f, sink.reg_cnt);
            if (sink.rec_cnt > 0)
                assert(fwrite(recs, sizeof(ShaderProvRec), sink.rec_cnt, f) == sink.rec_cnt);
            if (sink.reg_cnt > 0)
                assert(fwrite(regs, sizeof(ShaderRegRec), sink.reg_cnt, f) == sink.reg_cnt);
        }
    }
}

static void run_both(FILE *f, uint32_t tag, ShaderIr *ir) {
    run_case_gen(f, tag, ir, 10, 0);
    run_case_gen(f, tag, ir, 10, 2);
    run_case_gen(f, tag, ir, 11, 0);
    run_case_gen(f, tag, ir, 11, 2);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    FILE *out = fopen(argv[1], "wb");
    assert(out != NULL);

    /* 0. Direct encoder & helper unit tests */
    write_u64(out, k_rdna_enc_vop1(0x01, 7, 0x104));
    write_u64(out, k_rdna_enc_vop1(0x35, 19, 0x114));
    write_u64(out, k_rdna_enc_vop2(0x25, 8, 0x104, 9));
    write_u64(out, k_rdna_enc_vop2(0x03, 12, 0xff, 15));
    write_u64(out, k_rdna_enc_vop3_pack(0x30f, 20, 0x6a, 2, 0x104, 0x80));
    write_u64(out, k_rdna_enc_vop3_pack(0x213, 10, 0, 0x105, 0x106, 0x107));
    for (uint32_t g = 10; g <= 11; g++) {
        for (uint32_t ct = 0; ct < 3; ct++) {
            for (uint32_t op = 0; op < 6; op++) {
                write_u64(out, k_rdna_enc_vcmp(op, ct, 5, 9, g));
            }
        }
    }
    const uint32_t imms[] = {
        0, 1, 64, 65, (uint32_t)-1, (uint32_t)-16, (uint32_t)-17,
        0x3f000000u, 0xbf000000u, 0x3f800000u, 0xbf800000u,
        0x40000000u, 0xc0000000u, 0x40800000u, 0xc0800000u,
        0x3e22f983u, 0x12345678u, 0x80000000u, 0x7fffffffu
    };
    for (size_t i = 0; i < sizeof(imms)/sizeof(imms[0]); i++) {
        write_u64(out, k_rdna_inline_imm(imms[i]));
    }
    {
        uint32_t buf[4] = { 0xbf820000u, 0xbfa50000u, 0xbf880000u, 0 };
        RdnaOut o = { .base = buf, .count = 4, .cap = 4, .gen = 10, .prov = NULL, .cur_op = 0, .cur_flags = 0 };
        write_u64(out, k_rdna_patch_branch(&o, 0, 10));
        write_u64(out, k_rdna_patch_branch(&o, 2, 0));
        write_u64(out, k_rdna_patch_branch(&o, 0, 40000));
        write_u64(out, k_rdna_patch_branch(&o, 40000, 0));
        write_u64(out, buf[0]);
        write_u64(out, buf[2]);
    }
    {
        ShaderRegRec g[2]; memset(g, 0, sizeof(g));
        ShaderProvSink s = { .recs = NULL, .rec_cnt = 0, .rec_cap = 0, .regs = g, .reg_cnt = 0, .reg_cap = 2 };
        k_rdna_reg_push(NULL, 0, 64, 0, 4);
        k_rdna_reg_push(&s, 0, 64, 0x000001u, 5);
        k_rdna_reg_push(&s, 0, 64, 0x010002u, 6);
        k_rdna_reg_push(&s, 0, 64, 0x020003u, 7);
        write_u64(out, s.reg_cnt);
        assert(fwrite(g, sizeof(ShaderRegRec), 2, out) == 2);
    }

    ShaderIrOp ops[256];
    ShaderIr ir;

    /* Case 1: Compute XOR RGBA + all sys IDs (local/wg/global x/y/z), inline & lit32 imm, LOAD/STORE */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 2) == 1);
    assert(k_shir_mov_sys(&ir, 0, 6) == 1);  /* global_id.x */
    assert(k_shir_mov_sys(&ir, 1, 7) == 1);  /* global_id.y */
    assert(k_shir_mov_sys(&ir, 2, 8) == 1);  /* global_id.z */
    assert(k_shir_mov_sys(&ir, 8, 0) == 1);  /* local_id.x */
    assert(k_shir_mov_sys(&ir, 9, 3) == 1);  /* wg_id.x */
    assert(k_shir_mov_uniform(&ir, 3, 0) == 1);
    assert(k_shir_binop(&ir, 6, 4, 1, 3) == 1);  /* MUL_U32 */
    assert(k_shir_binop(&ir, 4, 5, 4, 0) == 1);  /* ADD_U32 */
    assert(k_shir_binop(&ir, 5, 10, 5, 8) == 1); /* SUB_U32 */
    assert(k_shir_binop(&ir, 7, 11, 10, 9) == 1);/* AND_U32 */
    assert(k_shir_binop(&ir, 8, 11, 11, 2) == 1);/* OR_U32 */
    assert(k_shir_binop(&ir, 9, 11, 11, 0) == 1);/* XOR_U32 */
    assert(k_shir_immop(&ir, 10, 6, 5, 2) == 1); /* SHL_U32_IMM */
    assert(k_shir_immop(&ir, 11, 12, 6, 1) == 1);/* SHR_U32_IMM */
    assert(k_shir_load_u32(&ir, 7, 0, 6) == 1);
    assert(k_shir_immop(&ir, 14, 7, 7, 0xff000000u) == 1);
    assert(k_shir_immop(&ir, 12, 7, 7, (uint32_t)-5) == 1);
    assert(k_shir_immop(&ir, 13, 7, 7, 0x00ffffffu) == 1);
    assert(k_shir_mov_reg(&ir, 13, 7) == 1);
    assert(k_shir_store_u32(&ir, 1, 6, 13) == 1);
    assert(k_shir_end(&ir) == 1);
    run_both(out, 1, &ir);
    run_case_gen(out, 101, &ir, 10, 1);
    run_case_gen(out, 102, &ir, 11, 1);

    /* Case 2: Compute f32 + SFU + trig + conversions + nested if/else/while + 40-VGPR tier */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 1) == 1);
    assert(k_shir_mov_sys(&ir, 0, 6) == 1);
    assert(k_shir_unop(&ir, 30, 1, 0) == 1);          /* U32_TO_F32 */
    assert(k_shir_mov_imm(&ir, 2, 0x40200000u) == 1); /* 2.5f (lit32) */
    assert(k_shir_mov_imm(&ir, 3, 0x3f800000u) == 1); /* 1.0f (inline) */
    assert(k_shir_fma(&ir, 24, 1, 2, 3) == 1);
    assert(k_shir_binop(&ir, 18, 24, 24, 2) == 1);    /* FADD */
    assert(k_shir_binop(&ir, 19, 24, 24, 3) == 1);    /* FSUB */
    assert(k_shir_binop(&ir, 20, 24, 24, 2) == 1);    /* FMUL */
    assert(k_shir_binop(&ir, 21, 24, 24, 2) == 1);    /* FMIN */
    assert(k_shir_binop(&ir, 22, 24, 24, 3) == 1);    /* FMAX */
    assert(k_shir_unop(&ir, 24, 24, 24) == 1);        /* FNEG */
    assert(k_shir_unop(&ir, 25, 24, 24) == 1);        /* FABS */
    assert(k_shir_unop(&ir, 29, 24, 24) == 1);        /* FFLOOR */
    assert(k_shir_unop(&ir, 26, 27, 2) == 1);         /* FRCP */
    assert(k_shir_unop(&ir, 27, 28, 2) == 1);         /* FRSQ */
    assert(k_shir_unop(&ir, 28, 29, 2) == 1);         /* FSQRT */
    assert(k_shir_unop(&ir, 47, 27, 2) == 1);         /* FSIN */
    assert(k_shir_unop(&ir, 48, 28, 2) == 1);         /* FCOS */
    assert(k_shir_unop(&ir, 49, 29, 2) == 1);         /* FEXP2 */
    assert(k_shir_unop(&ir, 50, 27, 2) == 1);         /* FLOG2 */
    assert(k_shir_unop(&ir, 51, 28, 2) == 1);         /* FFRACT */
    assert(k_shir_unop(&ir, 31, 30, 24) == 1);        /* F32_TO_U32 */
    assert(k_shir_unop(&ir, 32, 31, 30) == 1);        /* S32_TO_F32 */
    assert(k_shir_unop(&ir, 33, 10, 31) == 1);        /* F32_TO_S32 */
    assert(k_shir_mov_imm(&ir, 25, 0) == 1);
    assert(k_shir_mov_imm(&ir, 26, 0) == 1);
    assert(k_shir_if(&ir, 1, 0, 1, 2) == 1);
    assert(k_shir_if(&ir, 0, 5, 0, 25) == 1);
    assert(k_shir_mov_imm(&ir, 25, 10) == 1);
    assert(k_shir_else(&ir) == 1);
    assert(k_shir_mov_imm(&ir, 25, 20) == 1);
    assert(k_shir_endif(&ir) == 1);
    assert(k_shir_else(&ir) == 1);
    assert(k_shir_while_begin(&ir) == 1);
    assert(k_shir_while_cond(&ir, 2, 5, 26, 0) == 1);
    assert(k_shir_binop(&ir, 4, 25, 25, 26) == 1);
    assert(k_shir_immop(&ir, 12, 26, 26, 1) == 1);
    assert(k_shir_while_end(&ir) == 1);
    assert(k_shir_endif(&ir) == 1);
    assert(k_shir_store_u32(&ir, 0, 0, 25) == 1);
    assert(k_shir_end(&ir) == 1);
    run_both(out, 2, &ir);

    /* Case 3: Compute LDS + barrier + global atomic_add + high VGPR tier (v40 -> 56 VGPRs) */
    assert(k_shir_init(&ir, ops, 256, 16, 1, 1, 2) == 1);
    assert(k_shir_emit(&ir, 44, 0, 0, 0, 4096) == 1); /* SHARED_BYTES */
    assert(k_shir_mov_sys(&ir, 0, 0) == 1);
    assert(k_shir_immop(&ir, 10, 1, 0, 2) == 1);
    assert(k_shir_emit(&ir, 41, 0, 1, 0, 0) == 1);    /* STORE_SHARED_U32 */
    assert(k_shir_emit(&ir, 42, 0, 0, 0, 0) == 1);    /* BARRIER */
    assert(k_shir_emit(&ir, 40, 40, 1, 0, 0) == 1);   /* LOAD_SHARED_U32 into v40 */
    assert(k_shir_emit(&ir, 43, 3, 1, 40, 1) == 1);   /* ATOMIC_ADD_U32 buf1 */
    assert(k_shir_store_u32(&ir, 0, 1, 3) == 1);
    assert(k_shir_end(&ir) == 1);
    run_both(out, 3, &ir);

    /* Case 4: Vertex shader (in_pos/in_col/in_uv/instance_id, VS uniform, VS load_u32, VS sample2d, vs_params=3) */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 2) == 1);
    assert(k_shir_set_stage(&ir, 1) == 1);            /* VERTEX */
    assert(k_shir_mov_sys(&ir, 4, 9) == 1);           /* IN_POS_X (attr_off=0) */
    assert(k_shir_mov_sys(&ir, 5, 10) == 1);          /* IN_POS_Y (attr_off=4) */
    assert(k_shir_mov_sys(&ir, 6, 13) == 1);          /* IN_COL_X */
    assert(k_shir_mov_sys(&ir, 7, 17) == 1);          /* IN_UV_X */
    assert(k_shir_mov_sys(&ir, 8, 21) == 1);          /* INSTANCE_ID */
    assert(k_shir_mov_uniform(&ir, 9, 3) == 1);       /* VS uniform */
    assert(k_shir_load_u32(&ir, 10, 0, 8) == 1);      /* VS buf0 -> s[4:5] */
    assert(k_shir_sample_tex2d(&ir, 12, 4, 5, 1) == 1); /* VS image_sample_lz -> v12..v15 */
    assert(k_shir_mov_reg(&ir, 17, 6) == 1);          /* triggers vs_params=3 */
    assert(k_shir_end(&ir) == 1);
    run_both(out, 4, &ir);

    /* Case 5: Fragment shader (prologue/WQM, BARY_F, FS uniform, FS sample2d, FS DDX/DDY, epilogue MRT0) */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_set_stage(&ir, 2) == 1);            /* FRAGMENT */
    assert(k_shir_bary_f(&ir, 0, 0, 0) == 1);
    assert(k_shir_bary_f(&ir, 1, 5, 1) == 1);
    assert(k_shir_mov_uniform(&ir, 2, 7) == 1);
    assert(k_shir_sample_tex2d(&ir, 4, 0, 1, 2) == 1);
    assert(k_shir_emit(&ir, 56, 8, 0, 0, 0) == 1);    /* FS DDX */
    assert(k_shir_emit(&ir, 57, 9, 1, 0, 0) == 1);    /* FS DDY */
    assert(k_shir_binop(&ir, 18, 0, 4, 8) == 1);
    assert(k_shir_binop(&ir, 18, 1, 5, 9) == 1);
    assert(k_shir_end(&ir) == 1);
    run_both(out, 5, &ir);

    /* Case 6: Extended compute ops (SELECT, F16_LO/HI/PACK, compute DDX/DDY, CMP, F*_IMM, FMAMK/FMAAK/FNMA/FSIN_TURN/FCOS_TURN) */
    assert(k_shir_init(&ir, ops, 256, 8, 8, 1, 1) == 1);
    assert(k_shir_mov_imm(&ir, 0, 0x3f800000u) == 1);
    assert(k_shir_mov_imm(&ir, 1, 0x40000000u) == 1);
    assert(k_shir_mov_imm(&ir, 2, 1) == 1);
    assert(k_shir_emit(&ir, 52, 3, 2, 0, 1) == 1);              /* SELECT */
    assert(k_shir_emit(&ir, 53, 4, 0, 0, 0) == 1);              /* F16_LO_TO_F32 */
    assert(k_shir_emit(&ir, 54, 5, 0, 0, 0) == 1);              /* F16_HI_TO_F32 */
    assert(k_shir_emit(&ir, 55, 6, 4, 5, 0) == 1);              /* PACK_F16 */
    assert(k_shir_emit(&ir, 56, 7, 0, 0, 0) == 1);              /* compute DDX */
    assert(k_shir_emit(&ir, 57, 8, 1, 0, 0) == 1);              /* compute DDY */
    assert(k_shir_emit(&ir, 58, 9, 0, 1, (1u << 8) | 0u) == 1); /* CMP f32 LT */
    assert(k_shir_emit(&ir, 59, 10, 0, 0, 0x3f000000u) == 1);   /* FADD_IMM (inline) */
    assert(k_shir_emit(&ir, 60, 10, 10, 0, 0x3f100000u) == 1);  /* FSUB_IMM (lit32) */
    assert(k_shir_emit(&ir, 61, 10, 10, 0, 0x40000000u) == 1);  /* FMUL_IMM */
    assert(k_shir_emit(&ir, 62, 10, 10, 0, 0x40400000u) == 1);  /* FMIN_IMM */
    assert(k_shir_emit(&ir, 63, 10, 10, 0, 0xbf800000u) == 1);  /* FMAX_IMM */
    assert(k_shir_emit(&ir, 64, 10, 10, 0, 0x3f800000u) == 1);  /* FRSUB_IMM */
    assert(k_shir_emit(&ir, 65, 11, 0, 1, 0x3f000000u) == 1);   /* FMAMK */
    assert(k_shir_emit(&ir, 66, 12, 0, 1, 0x3f000000u) == 1);   /* FMAAK */
    assert(k_shir_emit(&ir, 67, 13, 0, 1, 10) == 1);            /* FNMA */
    assert(k_shir_emit(&ir, 68, 14, 0, 0, 0) == 1);             /* FSIN_TURN */
    assert(k_shir_emit(&ir, 69, 15, 0, 0, 0) == 1);             /* FCOS_TURN */
    assert(k_shir_end(&ir) == 1);
    run_both(out, 6, &ir);

    /* Case 7: Error / boundary rejections */
    /* 7a: missing SH_OP_END */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_mov_imm(&ir, 0, 1) == 1);
    run_case_gen(out, 701, &ir, 10, 0);
    /* 7b: unclosed IF */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_if(&ir, 0, 0, 0, 1) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case_gen(out, 702, &ir, 10, 0);
    /* 7c: BARY_F in compute */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_bary_f(&ir, 0, 0, 0) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case_gen(out, 703, &ir, 11, 0);
    /* 7d: SHARED_BYTES > 32768 */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_emit(&ir, 44, 0, 0, 0, 65536) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case_gen(out, 704, &ir, 10, 0);
    /* 7e: DDX in vertex */
    assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
    assert(k_shir_set_stage(&ir, 1) == 1);
    assert(k_shir_emit(&ir, 56, 0, 0, 0, 0) == 1);
    assert(k_shir_end(&ir) == 1);
    run_case_gen(out, 705, &ir, 10, 0);
    /* 7f: output buffer overflow */
    {
        uint32_t tiny[4]; ShaderArtifact art;
        assert(k_shir_init(&ir, ops, 256, 1, 1, 1, 0) == 1);
        assert(k_shir_end(&ir) == 1);
        write_u64(out, k_rdna_lower(&ir, tiny, 4, &art));
        write_u64(out, k_rdna_lower(NULL, tiny, 4, &art));
    }

    fclose(out);
    return 0;
}
EOF

# 4. Build & run native x86-64 (--abi sysv_x64)
"$KY" build --target sysv_x64 --emit obj "$TMP/wp5_wrap_port.asm" -o "$TMP/wp5_x64.o"
gcc -O2 "$TMP/wp5_driver.c" "$TMP/wp5_x64.o" -o "$TMP/wp5_drv_x64"
"$TMP/wp5_drv_x64" "$TMP/out_x64.bin"
sz_x64="$(wc -c < "$TMP/out_x64.bin")"
echo "  RUN:  sysv_x64 [NATIVE]   -> ${sz_x64} bytes"

# 5. Build & run emulated AArch64 (--abi aapcs64)
if [ "$A64_CAN_RUN" = "1" ]; then
    "$KY" build --target aapcs64 --emit obj "$TMP/wp5_wrap_port.asm" -o "$TMP/wp5_a64.o"
    $A64_CC -O2 "$TMP/wp5_driver.c" "$TMP/wp5_a64.o" -o "$TMP/wp5_drv_a64"
    run_a64 "$TMP/wp5_drv_a64" "$TMP/out_a64.bin"
    sz_a64="$(wc -c < "$TMP/out_a64.bin")"
    echo "  RUN:  aapcs64  [EMULATED] -> ${sz_a64} bytes"
    cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
    echo "  PASS: sysv_x64 (NATIVE) == aapcs64 (EMULATED) byte-for-byte (${sz_x64} bytes)"

    # 6. Reference mode vs preserved pre-WP5 native AArch64 lowerer
    if [ -f tests/difftest/ref/std/gpu/amd/rdna.asm ] && [ -f tests/difftest/ref/std/gpu/shader_ir.asm ]; then
        mkdir -p "$TMP/ref/std/gpu/amd"
        cp tests/difftest/ref/std/gpu/shader_ir.asm "$TMP/ref/std/gpu/shader_ir.asm"
        cp tests/difftest/ref/std/gpu/amd/rdna.asm "$TMP/ref/std/gpu/amd/rdna.asm"
        cat > "$TMP/wp5_wrap_ref.asm" << 'EOF'
import "ref/std/gpu/shader_ir.asm" as shir
import "ref/std/gpu/amd/rdna.asm" as rdna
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
export k_rdna_enc_vop1
export k_rdna_enc_vop2
export k_rdna_enc_vop3_pack
export k_rdna_enc_vcmp
export k_rdna_inline_imm
export k_rdna_patch_branch
export k_rdna_reg_push
export k_rdna_lower
export k_rdna3_lower
export k_rdna_lower_gen
export k_rdna_lower_prov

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
k_rdna_enc_vop1:     b rdna.rdna_enc_vop1
k_rdna_enc_vop2:     b rdna.rdna_enc_vop2
k_rdna_enc_vop3_pack:
    stp x29, x30, [sp, -16]!
    bl rdna.rdna_enc_vop3
    orr x0, x0, x1, lsl 32
    ldp x29, x30, [sp], 16
    ret
k_rdna_enc_vcmp:     b rdna.rdna_enc_vcmp
k_rdna_inline_imm:   b rdna.rdna_inline_imm
k_rdna_patch_branch: b rdna.rdna_patch_branch
k_rdna_reg_push:     b rdna.rdna_reg_push
k_rdna_lower:        b rdna.rdna_lower_shader_ir
k_rdna3_lower:       b rdna.rdna3_lower_shader_ir
k_rdna_lower_gen:    b rdna.rdna_lower_shader_ir_gen
k_rdna_lower_prov:   b rdna.rdna_lower_shader_ir_prov
emit shir.text
emit rdna.text
end
EOF
        "$KY" build --target aapcs64 -I "$TMP/ref" --emit obj "$TMP/wp5_wrap_ref.asm" -o "$TMP/wp5_ref.o"
        $A64_CC -O2 "$TMP/wp5_driver.c" "$TMP/wp5_ref.o" -o "$TMP/wp5_drv_ref"
        run_a64 "$TMP/wp5_drv_ref" "$TMP/out_ref.bin"
        sz_ref="$(wc -c < "$TMP/out_ref.bin")"
        echo "  RUN:  pre-WP5  [EMULATED] -> ${sz_ref} bytes"
        cmp "$TMP/out_x64.bin" "$TMP/out_ref.bin"
        cmp "$TMP/out_a64.bin" "$TMP/out_ref.bin"
        echo "  PASS: portable (sysv_x64 + aapcs64) == pre-WP5 reference byte-for-byte (${sz_ref} bytes)"
    else
        echo "FAIL: tests/difftest/ref/std/gpu/amd/rdna.asm reference copy missing" >&2
        exit 1
    fi
else
    echo "  SKIP: AArch64 cross-compiler/qemu not available"
fi
