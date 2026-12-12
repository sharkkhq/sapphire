#!/usr/bin/env bash
# Cross-host GPU lowering identity test for WP6 (std/gpu/spirv.asm).
# Runs the exact same C test suite exercising spirv_lower_shader_ir(_prov) across
# compute, f32/SFU/structured-CF, LDS/barrier/atomic, vertex, fragment, extended ops,
# and error/boundary rejections on:
#   1. Native x86-64 (--abi sysv_x64, portable)
#   2. Emulated AArch64 (--abi aapcs64, portable)
#   3. Reference AArch64 (preserved pre-WP6 native AArch64 under tests/difftest/ref/)
# Requires byte-identical SPIR-V words, ShaderArtifact metadata, and ShaderProvRec/ShaderRegRec
# provenance across all three, plus spirv-val validation on every generated SPIR-V module.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

KY="./sapphire"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp6_spv_diff.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== WP6 Cross-Host GPU Lowering Identity (std/gpu/spirv.asm) ==="

# 1. Verify strict contracts PROVEN on both ABIs (selfhost + C17 seed parity)
cat > "$TMP/wp6_contracts.asm" << 'EOF'
import "std/gpu/spirv.asm" as gspv
org 0x400000
emit gspv.text
EOF

for abi in aapcs64 sysv_x64; do
    "$KY" check --target "$abi" --contracts "$TMP/wp6_contracts.asm" > "$TMP/adv_strict_${abi}.txt"
    "$KY" advise --no-lint --no-fmt --target "$abi" --contracts "$TMP/wp6_contracts.asm" > "$TMP/adv_sh_${abi}.txt"
    ./bootstrap/sapphire advise --target "$abi" --contracts "$TMP/wp6_contracts.asm" > "$TMP/adv_c_${abi}.txt"
    cmp "$TMP/adv_sh_${abi}.txt" "$TMP/adv_c_${abi}.txt"
    cnt="$(grep -c '^\[PROVEN  \]' "$TMP/adv_strict_${abi}.txt")"
    if [ "$cnt" -ne 18 ] || ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/adv_strict_${abi}.txt"; then
        echo "FAIL: WP6 strict contracts on $abi (proven=$cnt)"
        cat "$TMP/adv_strict_${abi}.txt"
        exit 1
    fi
    echo "  PASS: advise --abi $abi --contracts --strict -> 18/18 PROVEN, 0 findings (selfhost == seed)"
done

# 2. Portable wrapper exporting spirv_lower_shader_ir(_prov|_ext)
cat > "$TMP/wp6_wrap_port.asm" << 'EOF'
import "std/gpu/spirv.asm" as gspv
export k_spirv_lower
export k_spirv_lower_prov
export k_spirv_lower_ext

region text, alloc, exec, align=16
k_spirv_lower:
    do
        tail_invoke gspv.lower
    end
k_spirv_lower_prov:
    do
        tail_invoke gspv.lower_with_prov
    end
k_spirv_lower_ext:
    do
        tail_invoke gspv.lower_ext
    end
emit gspv.text
end
EOF

# 3. C differential driver exercising all SPIR-V workloads + edge/error cases
cat > "$TMP/wp6_driver.c" << 'EOF'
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

extern uint64_t k_spirv_lower(const ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*);
extern uint64_t k_spirv_lower_prov(const ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*, ShaderProvSink*);
#ifdef TEST_EXT
extern uint64_t k_spirv_lower_ext(const ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*, ShaderProvSink*, uint64_t);
#endif

static void ir_init(ShaderIr *ir, ShaderIrOp *buf, uint64_t cap,
                    uint32_t lx, uint32_t ly, uint32_t lz, uint32_t num_bufs, uint32_t stage) {
    ir->ops = buf; ir->count = 0; ir->cap = cap;
    ir->local_x = lx; ir->local_y = ly; ir->local_z = lz;
    ir->num_bufs = (num_bufs & 0xffu) | (stage << 8);
}

static void ir_emit(ShaderIr *ir, uint8_t op, uint8_t dst, uint8_t src0, uint8_t src1, uint32_t imm32) {
    assert(ir->count < ir->cap);
    ir->ops[ir->count++] = (ShaderIrOp){ op, dst, src0, src1, imm32 };
}

static void write_u64(FILE *f, uint64_t v) {
    assert(fwrite(&v, 8, 1, f) == 1);
}

static void run_case(FILE *f, const char *spv_dir, uint32_t tag, ShaderIr *ir, int use_prov, uint64_t cap_words) {
    uint32_t words[4096];
    ShaderArtifact art;
    ShaderProvRec recs[2048];
    ShaderRegRec  regs[64];
    ShaderProvSink sink;
    memset(words, 0xaa, sizeof(words));
    memset(&art, 0x55, sizeof(art));
    memset(recs, 0xcc, sizeof(recs));
    memset(regs, 0xdd, sizeof(regs));
    sink.recs = recs; sink.rec_cnt = 0; sink.rec_cap = 2048;
    sink.regs = regs; sink.reg_cnt = 0; sink.reg_cap = 64;

    uint64_t ok = use_prov
        ? k_spirv_lower_prov(ir, words, cap_words, &art, &sink)
        : k_spirv_lower(ir, words, cap_words, &art);

    write_u64(f, tag);
    write_u64(f, ok);
    if (ok) {
        assert(art.code_bytes >= 20 && (art.code_bytes & 3) == 0 && art.code_bytes <= sizeof(words));
        assert(art.instr_units == art.code_bytes / 4);
        assert(words[0] == 0x07230203u);
        assert(fwrite(&art, sizeof(art), 1, f) == 1);
        assert(fwrite(words, 1, art.code_bytes, f) == art.code_bytes);
        if (spv_dir && spv_dir[0]) {
            char path[512];
            snprintf(path, sizeof(path), "%s/case_%u.spv", spv_dir, tag);
            FILE *sf = fopen(path, "wb");
            assert(sf != NULL);
            assert(fwrite(words, 1, art.code_bytes, sf) == art.code_bytes);
            fclose(sf);
        }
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

#ifdef TEST_EXT
static uint64_t run_case_ext(FILE *f, const char *spv_dir, uint32_t tag, ShaderIr *ir, int use_prov, uint64_t cap_words, uint64_t ext_flags) {
    uint32_t words[4096];
    ShaderArtifact art;
    ShaderProvRec recs[2048];
    ShaderRegRec  regs[64];
    ShaderProvSink sink;
    memset(words, 0xaa, sizeof(words));
    memset(&art, 0x55, sizeof(art));
    memset(recs, 0xcc, sizeof(recs));
    memset(regs, 0xdd, sizeof(regs));
    sink.recs = recs; sink.rec_cnt = 0; sink.rec_cap = 2048;
    sink.regs = regs; sink.reg_cnt = 0; sink.reg_cap = 64;

    uint64_t ok = k_spirv_lower_ext(ir, words, cap_words, &art, use_prov ? &sink : NULL, ext_flags);

    write_u64(f, tag);
    write_u64(f, ok);
    if (ok) {
        assert(art.code_bytes >= 20 && (art.code_bytes & 3) == 0 && art.code_bytes <= sizeof(words));
        assert(art.instr_units == art.code_bytes / 4);
        assert(words[0] == 0x07230203u);
        assert(fwrite(&art, sizeof(art), 1, f) == 1);
        assert(fwrite(words, 1, art.code_bytes, f) == art.code_bytes);
        if (spv_dir && spv_dir[0]) {
            char path[512];
            snprintf(path, sizeof(path), "%s/case_%u.spv", spv_dir, tag);
            FILE *sf = fopen(path, "wb");
            assert(sf != NULL);
            assert(fwrite(words, 1, art.code_bytes, sf) == art.code_bytes);
            fclose(sf);
        }
        if (use_prov) {
            write_u64(f, sink.rec_cnt);
            write_u64(f, sink.reg_cnt);
            if (sink.rec_cnt > 0)
                assert(fwrite(recs, sizeof(ShaderProvRec), sink.rec_cnt, f) == sink.rec_cnt);
            if (sink.reg_cnt > 0)
                assert(fwrite(regs, sizeof(ShaderRegRec), sink.reg_cnt, f) == sink.reg_cnt);
        }
    }
    return ok;
}
#endif

int main(int argc, char **argv) {
#ifdef TEST_EXT
    assert(argc == 3 || argc == 4);
    const char *spv_dir = (argc == 4) ? argv[3] : NULL;
#else
    assert(argc == 2 || argc == 3);
    const char *spv_dir = (argc == 3) ? argv[2] : NULL;
#endif
    FILE *out = fopen(argv[1], "wb");
    assert(out != NULL);

    ShaderIrOp ops[256];
    ShaderIr ir;

    /* Case 1: Compute XOR RGBA + all integer ALU/imm/sys/unif/load/store (no prov + with prov) */
    ir_init(&ir, ops, 256, 8, 8, 1, 2, 0);
    ir_emit(&ir, 3, 0, 6, 0, 0);           /* MOV_SYS GLOBAL_ID_X */
    ir_emit(&ir, 3, 1, 7, 0, 0);           /* MOV_SYS GLOBAL_ID_Y */
    ir_emit(&ir, 3, 8, 0, 0, 0);           /* MOV_SYS LOCAL_ID_X */
    ir_emit(&ir, 3, 9, 3, 0, 0);           /* MOV_SYS WG_ID_X */
    ir_emit(&ir, 2, 2, 0, 0, 0);           /* MOV_UNIFORM u0 */
    ir_emit(&ir, 6, 3, 1, 2, 0);           /* MUL_U32 */
    ir_emit(&ir, 4, 4, 3, 0, 0);           /* ADD_U32 */
    ir_emit(&ir, 5, 10, 4, 8, 0);          /* SUB_U32 */
    ir_emit(&ir, 7, 11, 10, 9, 0);         /* AND_U32 */
    ir_emit(&ir, 8, 11, 11, 8, 0);         /* OR_U32 */
    ir_emit(&ir, 10, 5, 4, 0, 2);          /* SHL_U32_IMM */
    ir_emit(&ir, 11, 12, 5, 0, 1);         /* SHR_U32_IMM */
    ir_emit(&ir, 16, 6, 0, 5, 0);          /* LOAD_U32 buf0 */
    ir_emit(&ir, 9, 7, 0, 1, 0);           /* XOR_U32 */
    ir_emit(&ir, 14, 7, 7, 0, 0xff000000u);/* OR_U32_IMM */
    ir_emit(&ir, 12, 7, 7, 0, (uint32_t)-5);/* ADD_U32_IMM */
    ir_emit(&ir, 13, 7, 7, 0, 0x00ffffffu);/* AND_U32_IMM */
    ir_emit(&ir, 17, 13, 7, 0, 0);         /* MOV_REG */
    ir_emit(&ir, 15, 1, 5, 13, 0);         /* STORE_U32 buf1 */
    ir_emit(&ir, 0, 0, 0, 0, 0);           /* END */
    run_case(out, spv_dir, 1, &ir, 0, 4096);
    run_case(out, NULL, 101, &ir, 1, 4096);

    /* Case 2: Phase 3 f32 + SFU + nested if/else/endif + if-without-else + while + conversions */
    ir_init(&ir, ops, 256, 8, 8, 1, 1, 0);
    ir_emit(&ir, 3, 0, 6, 0, 0);
    ir_emit(&ir, 30, 1, 0, 0, 0);          /* U32_TO_F32 */
    ir_emit(&ir, 1, 2, 0, 0, 0x40200000u); /* 2.5f */
    ir_emit(&ir, 1, 3, 0, 0, 0xbe800000u); /* -0.25f */
    ir_emit(&ir, 23, 24, 1, 2, 3);         /* FMA */
    ir_emit(&ir, 18, 24, 24, 2, 0);        /* FADD */
    ir_emit(&ir, 19, 24, 24, 3, 0);        /* FSUB */
    ir_emit(&ir, 20, 24, 24, 2, 0);        /* FMUL */
    ir_emit(&ir, 21, 24, 24, 2, 0);        /* FMIN */
    ir_emit(&ir, 22, 24, 24, 3, 0);        /* FMAX */
    ir_emit(&ir, 24, 24, 24, 0, 0);        /* FNEG */
    ir_emit(&ir, 25, 24, 24, 0, 0);        /* FABS */
    ir_emit(&ir, 29, 24, 24, 0, 0);        /* FFLOOR */
    ir_emit(&ir, 26, 27, 2, 0, 0);         /* FRCP */
    ir_emit(&ir, 27, 28, 2, 0, 0);         /* FRSQ */
    ir_emit(&ir, 28, 29, 2, 0, 0);         /* FSQRT */
    ir_emit(&ir, 47, 27, 2, 0, 0);         /* FSIN */
    ir_emit(&ir, 48, 28, 2, 0, 0);         /* FCOS */
    ir_emit(&ir, 49, 29, 2, 0, 0);         /* FEXP2 */
    ir_emit(&ir, 50, 27, 2, 0, 0);         /* FLOG2 */
    ir_emit(&ir, 51, 28, 2, 0, 0);         /* FFRACT */
    ir_emit(&ir, 31, 30, 24, 0, 0);        /* F32_TO_U32 */
    ir_emit(&ir, 32, 31, 30, 0, 0);        /* S32_TO_F32 */
    ir_emit(&ir, 33, 10, 31, 0, 0);        /* F32_TO_S32 */
    ir_emit(&ir, 1, 25, 0, 0, 0);
    ir_emit(&ir, 1, 26, 0, 0, 0);
    ir_emit(&ir, 34, 0, 1, 2, (1u << 8) | 0u);  /* IF f32 LT */
    ir_emit(&ir, 34, 0, 0, 25, (0u << 8) | 5u); /* IF u32 NE */
    ir_emit(&ir, 1, 25, 0, 0, 10);
    ir_emit(&ir, 35, 0, 0, 0, 0);               /* ELSE */
    ir_emit(&ir, 1, 25, 0, 0, 20);
    ir_emit(&ir, 36, 0, 0, 0, 0);               /* ENDIF */
    ir_emit(&ir, 34, 0, 0, 25, (2u << 8) | 2u); /* IF s32 GT (no else) */
    ir_emit(&ir, 1, 25, 0, 0, 30);
    ir_emit(&ir, 36, 0, 0, 0, 0);               /* ENDIF */
    ir_emit(&ir, 35, 0, 0, 0, 0);               /* ELSE */
    ir_emit(&ir, 37, 0, 0, 0, 0);               /* WHILE_BEGIN */
    ir_emit(&ir, 38, 0, 26, 0, (2u << 8) | 5u); /* WHILE_COND s32 NE */
    ir_emit(&ir, 4, 25, 25, 26, 0);
    ir_emit(&ir, 12, 26, 26, 0, 1);
    ir_emit(&ir, 39, 0, 0, 0, 0);               /* WHILE_END */
    ir_emit(&ir, 36, 0, 0, 0, 0);               /* ENDIF */
    ir_emit(&ir, 15, 0, 0, 25, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, spv_dir, 2, &ir, 1, 4096);

    /* Case 3: Track 3 LDS + barrier + global atomic_add */
    ir_init(&ir, ops, 256, 16, 1, 1, 2, 0);
    ir_emit(&ir, 44, 0, 0, 0, 4096);       /* SHARED_BYTES = 4096 */
    ir_emit(&ir, 3, 0, 0, 0, 0);
    ir_emit(&ir, 10, 1, 0, 0, 2);
    ir_emit(&ir, 41, 0, 1, 0, 0);          /* STORE_SHARED_U32 */
    ir_emit(&ir, 42, 0, 0, 0, 0);          /* BARRIER */
    ir_emit(&ir, 40, 2, 1, 0, 0);          /* LOAD_SHARED_U32 */
    ir_emit(&ir, 43, 3, 1, 2, 1);          /* ATOMIC_ADD_U32 buf1 */
    ir_emit(&ir, 15, 0, 1, 3, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, spv_dir, 3, &ir, 1, 4096);

    /* Case 4a: Track 5 Vertex shader (IN_POS, IN_COL, IN_UV, varying outputs, tex2d explicit LOD, unif slot 15) */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 1);
    ir_emit(&ir, 3, 4, 9, 0, 0);           /* IN_POS_X -> v4 */
    ir_emit(&ir, 3, 5, 10, 0, 0);          /* IN_POS_Y -> v5 */
    ir_emit(&ir, 3, 6, 11, 0, 0);          /* IN_POS_Z -> v6 */
    ir_emit(&ir, 3, 7, 12, 0, 0);          /* IN_POS_W -> v7 */
    ir_emit(&ir, 3, 8, 13, 0, 0);          /* IN_COL_X -> v8 (varying 0) */
    ir_emit(&ir, 3, 12, 17, 0, 0);         /* IN_UV_X  -> v12 (varying 1) */
    ir_emit(&ir, 3, 13, 18, 0, 0);         /* IN_UV_Y  -> v13 */
    ir_emit(&ir, 2, 20, 15, 0, 0);         /* uniform slot 15 (<=16, pre-#130 ref parity) */
    ir_emit(&ir, 46, 16, 12, 13, 1);       /* SAMPLE_TEX2D tex1 explicit LOD -> v16..v19 (varying 2) */
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, spv_dir, 401, &ir, 1, 4096);

    /* Case 4b: Track 5 Fragment shader (BARY_F, SAMPLE_TEX2D implicit LOD, DDX, DDY) */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 2);
    ir_emit(&ir, 45, 0, 0, 0, 0);          /* BARY_F slot 0 */
    ir_emit(&ir, 45, 1, 5, 0, 1);          /* BARY_F slot 5, ei=1 */
    ir_emit(&ir, 46, 4, 0, 1, 2);          /* SAMPLE_TEX2D tex2 implicit LOD */
    ir_emit(&ir, 56, 0, 4, 0, 0);          /* DDX */
    ir_emit(&ir, 57, 1, 5, 0, 0);          /* DDY */
    ir_emit(&ir, 17, 2, 6, 0, 0);
    ir_emit(&ir, 17, 3, 7, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, spv_dir, 402, &ir, 1, 4096);

    /* Case 5: Extended ops in compute (SELECT, F16_LO/HI/PACK, CMP, F*_IMM, FMAMK/FMAAK/FNMA/FSIN_TURN/FCOS_TURN) */
    ir_init(&ir, ops, 256, 8, 8, 1, 1, 0);
    ir_emit(&ir, 1, 0, 0, 0, 0x3f800000u);
    ir_emit(&ir, 1, 1, 0, 0, 0x40000000u);
    ir_emit(&ir, 1, 2, 0, 0, 1);
    ir_emit(&ir, 52, 3, 2, 0, 1);          /* SELECT */
    ir_emit(&ir, 53, 4, 0, 0, 0);          /* F16_LO_TO_F32 */
    ir_emit(&ir, 54, 5, 0, 0, 0);          /* F16_HI_TO_F32 */
    ir_emit(&ir, 55, 6, 4, 5, 0);          /* PACK_F16 */
    ir_emit(&ir, 58, 9, 0, 1, (1u << 8) | 0u); /* CMP f32 LT */
    ir_emit(&ir, 59, 10, 0, 0, 0x3f000000u);   /* FADD_IMM */
    ir_emit(&ir, 60, 10, 10, 0, 0x3f000000u);  /* FSUB_IMM */
    ir_emit(&ir, 61, 10, 10, 0, 0x40000000u);  /* FMUL_IMM */
    ir_emit(&ir, 62, 10, 10, 0, 0x40400000u);  /* FMIN_IMM */
    ir_emit(&ir, 63, 10, 10, 0, 0xbf800000u);  /* FMAX_IMM */
    ir_emit(&ir, 64, 10, 10, 0, 0x3f800000u);  /* FRSUB_IMM */
    ir_emit(&ir, 65, 11, 0, 1, 0x3f000000u);   /* FMAMK */
    ir_emit(&ir, 66, 12, 0, 1, 0x3f000000u);   /* FMAAK */
    ir_emit(&ir, 67, 13, 0, 1, 10);            /* FNMA */
    ir_emit(&ir, 68, 14, 0, 0, 0);             /* FSIN_TURN */
    ir_emit(&ir, 69, 15, 0, 0, 0);             /* FCOS_TURN */
    ir_emit(&ir, 15, 0, 2, 15, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, spv_dir, 5, &ir, 1, 4096);

    /* Case 6: Error / boundary rejections */
    /* 6a: unclosed IF */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 34, 0, 0, 1, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 601, &ir, 0, 4096);

    /* 6b: bary after ei=1 */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 2);
    ir_emit(&ir, 45, 0, 0, 0, 1);
    ir_emit(&ir, 45, 1, 1, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 602, &ir, 0, 4096);

    /* 6c: vreg >= 32 */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 1, 32, 0, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 603, &ir, 0, 4096);

    /* 6d: unaligned SHARED_BYTES */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 44, 0, 0, 0, 7);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 604, &ir, 0, 4096);

    /* 6e: buffer overflow (cap=64 words for non-trivial shader) */
    ir_init(&ir, ops, 256, 8, 8, 1, 1, 0);
    ir_emit(&ir, 1, 0, 0, 0, 42);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 605, &ir, 0, 64);

    /* 6f: missing SH_OP_END */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 1, 0, 0, 0, 1);
    run_case(out, NULL, 606, &ir, 0, 4096);

    /* 6g: DDX in compute stage */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 56, 0, 0, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 607, &ir, 0, 4096);

    /* 6h: LOAD_SHARED_U32 without SHARED_BYTES */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 40, 0, 1, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 608, &ir, 0, 4096);

    /* 6i: WHILE_END without WHILE_COND */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 0);
    ir_emit(&ir, 37, 0, 0, 0, 0);
    ir_emit(&ir, 39, 0, 0, 0, 0);
    ir_emit(&ir, 0, 0, 0, 0, 0);
    run_case(out, NULL, 609, &ir, 0, 4096);

    fclose(out);

#ifdef TEST_EXT
    FILE *ext_out = fopen(argv[2], "wb");
    assert(ext_out != NULL);

    /* 6j: Compute shader with local=(8,8,1) using DDX + DDY with SPV_COMPUTE_DERIV_QUADS (1) -> ok = 1 */
    ir_init(&ir, ops, 256, 8, 8, 1, 1, 0);
    ir_emit(&ir, 3, 0, 6, 0, 0);           /* MOV_SYS GLOBAL_ID_X */
    ir_emit(&ir, 30, 1, 0, 0, 0);          /* U32_TO_F32 */
    ir_emit(&ir, 56, 2, 1, 0, 0);          /* DDX */
    ir_emit(&ir, 57, 3, 1, 0, 0);          /* DDY */
    ir_emit(&ir, 18, 4, 2, 3, 0);          /* FADD */
    ir_emit(&ir, 15, 0, 0, 4, 0);          /* STORE_U32 buf0 */
    ir_emit(&ir, 0, 0, 0, 0, 0);           /* END */
    assert(run_case_ext(ext_out, spv_dir, 610, &ir, 1, 4096, 1) == 1);

    /* 6k: Compute shader with local=(4,1,1) using DDX with SPV_COMPUTE_DERIV_LINEAR (2) -> ok = 1 */
    ir_init(&ir, ops, 256, 4, 1, 1, 1, 0);
    ir_emit(&ir, 3, 0, 6, 0, 0);           /* MOV_SYS GLOBAL_ID_X */
    ir_emit(&ir, 30, 1, 0, 0, 0);          /* U32_TO_F32 */
    ir_emit(&ir, 56, 2, 1, 0, 0);          /* DDX */
    ir_emit(&ir, 15, 0, 0, 2, 0);          /* STORE_U32 buf0 */
    ir_emit(&ir, 0, 0, 0, 0, 0);           /* END */
    assert(run_case_ext(ext_out, spv_dir, 611, &ir, 1, 4096, 2) == 1);

    /* 6l: Compute shader with odd local=(3,4,1) with SPV_COMPUTE_DERIV_QUADS (1) -> rejected (ok = 0) */
    ir_init(&ir, ops, 256, 3, 4, 1, 1, 0);
    ir_emit(&ir, 56, 0, 0, 0, 0);          /* DDX */
    ir_emit(&ir, 0, 0, 0, 0, 0);           /* END */
    assert(run_case_ext(ext_out, NULL, 612, &ir, 0, 4096, 1) == 0);

    /* 6m: Compute shader with local=(3,1,1) with SPV_COMPUTE_DERIV_LINEAR (2) -> rejected (ok = 0) */
    ir_init(&ir, ops, 256, 3, 1, 1, 1, 0);
    ir_emit(&ir, 56, 0, 0, 0, 0);          /* DDX */
    ir_emit(&ir, 0, 0, 0, 0, 0);           /* END */
    assert(run_case_ext(ext_out, NULL, 613, &ir, 0, 4096, 2) == 0);

    /* 6n: Vertex shader with high uniform slot 18 (>16, Issue #130 128B PushConstant) -> ok = 1 */
    ir_init(&ir, ops, 256, 1, 1, 1, 0, 1);
    ir_emit(&ir, 3, 4, 9, 0, 0);           /* IN_POS_X -> v4 */
    ir_emit(&ir, 3, 5, 10, 0, 0);          /* IN_POS_Y -> v5 */
    ir_emit(&ir, 3, 6, 11, 0, 0);          /* IN_POS_Z -> v6 */
    ir_emit(&ir, 3, 7, 12, 0, 0);          /* IN_POS_W -> v7 */
    ir_emit(&ir, 3, 8, 13, 0, 0);          /* IN_COL_X -> v8 (varying 0) */
    ir_emit(&ir, 3, 12, 17, 0, 0);         /* IN_UV_X  -> v12 (varying 1) */
    ir_emit(&ir, 3, 13, 18, 0, 0);         /* IN_UV_Y  -> v13 */
    ir_emit(&ir, 2, 20, 18, 0, 0);         /* high uniform slot 18 (128B PushConstant) */
    ir_emit(&ir, 46, 16, 12, 13, 1);       /* SAMPLE_TEX2D tex1 explicit LOD -> v16..v19 (varying 2) */
    ir_emit(&ir, 0, 0, 0, 0, 0);
    assert(run_case_ext(ext_out, spv_dir, 614, &ir, 1, 4096, 0) == 1);

    fclose(ext_out);
#endif
    return 0;
}
EOF

# 4. Build & run native x86-64 (--abi sysv_x64) + dump SPIR-V modules for spirv-val
mkdir -p "$TMP/spv_mods"
"$KY" build --target sysv_x64 --emit obj "$TMP/wp6_wrap_port.asm" -o "$TMP/wp6_x64.o"
gcc -O2 -DTEST_EXT "$TMP/wp6_driver.c" "$TMP/wp6_x64.o" -o "$TMP/wp6_drv_x64"
"$TMP/wp6_drv_x64" "$TMP/out_x64.bin" "$TMP/ext_x64.bin" "$TMP/spv_mods"
sz_x64="$(wc -c < "$TMP/out_x64.bin")"
sz_ext_x64="$(wc -c < "$TMP/ext_x64.bin")"
echo "  RUN:  sysv_x64 [NATIVE]   -> ${sz_x64} bytes (core), ${sz_ext_x64} bytes (ext)"

if command -v spirv-val >/dev/null 2>&1; then
    mod_cnt=0
    for spv_f in "$TMP"/spv_mods/case_*.spv; do
        spirv-val "$spv_f"
        spirv-val --target-env vulkan1.0 "$spv_f"
        mod_cnt=$((mod_cnt + 1))
    done
    if [ "$mod_cnt" -ne 9 ]; then
        echo "FAIL: expected 9 generated SPIR-V modules, got ${mod_cnt}" >&2
        exit 1
    fi
    echo "  PASS: spirv-val (+ vulkan1.0) validated ${mod_cnt}/9 generated SPIR-V modules (6 core + 2 compute-deriv KHR + 1 high-unif)"
fi

# 5. Build & run emulated AArch64 (--target aapcs64)
if [ "$A64_CAN_RUN" = "1" ]; then
    "$KY" build --target aapcs64 --emit obj "$TMP/wp6_wrap_port.asm" -o "$TMP/wp6_a64.o"
    $A64_CC -O2 -DTEST_EXT "$TMP/wp6_driver.c" "$TMP/wp6_a64.o" -o "$TMP/wp6_drv_a64"
    run_a64 "$TMP/wp6_drv_a64" "$TMP/out_a64.bin" "$TMP/ext_a64.bin"
    sz_a64="$(wc -c < "$TMP/out_a64.bin")"
    sz_ext_a64="$(wc -c < "$TMP/ext_a64.bin")"
    echo "  RUN:  aapcs64  [EMULATED] -> ${sz_a64} bytes (core), ${sz_ext_a64} bytes (ext)"
    cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
    cmp "$TMP/ext_x64.bin" "$TMP/ext_a64.bin"
    echo "  PASS: sysv_x64 (NATIVE) == aapcs64 (EMULATED) byte-for-byte (${sz_x64} core + ${sz_ext_x64} ext bytes)"

    # 6. Reference mode vs preserved pre-WP6 native AArch64 lowerer
    if [ -f tests/difftest/ref/std/gpu/spirv.asm ]; then
        mkdir -p "$TMP/ref/std/gpu" "$TMP/ref/std/gfx"
        cp std/gfx/spirv.asm "$TMP/ref/std/gfx/spirv.asm"
        cp tests/difftest/ref/std/gpu/shader_ir.asm "$TMP/ref/std/gpu/shader_ir.asm"
        cp tests/difftest/ref/std/gpu/spirv.asm "$TMP/ref/std/gpu/spirv.asm"
        cat > "$TMP/wp6_wrap_ref.asm" << 'EOF'
import "ref/std/gpu/spirv.asm" as gspv
export k_spirv_lower
export k_spirv_lower_prov

region text, alloc, exec, align=16
k_spirv_lower:      b gspv.spirv_lower_shader_ir
k_spirv_lower_prov: b gspv.spirv_lower_shader_ir_prov
emit gspv.text
end
EOF
        "$KY" build --target aapcs64 -I "$TMP/ref" --emit obj "$TMP/wp6_wrap_ref.asm" -o "$TMP/wp6_ref.o"
        $A64_CC -O2 "$TMP/wp6_driver.c" "$TMP/wp6_ref.o" -o "$TMP/wp6_drv_ref"
        run_a64 "$TMP/wp6_drv_ref" "$TMP/out_ref.bin"
        sz_ref="$(wc -c < "$TMP/out_ref.bin")"
        echo "  RUN:  pre-WP6  [EMULATED] -> ${sz_ref} bytes"
        cmp "$TMP/out_x64.bin" "$TMP/out_ref.bin"
        cmp "$TMP/out_a64.bin" "$TMP/out_ref.bin"
        echo "  PASS: portable (sysv_x64 + aapcs64) == pre-WP6 reference byte-for-byte (${sz_ref} bytes)"
    else
        echo "FAIL: tests/difftest/ref/std/gpu/spirv.asm reference copy missing" >&2
        exit 1
    fi
else
    echo "  SKIP: AArch64 cross-compiler/qemu not available"
fi
