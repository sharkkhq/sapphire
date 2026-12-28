#!/usr/bin/env bash
# Regression & structural verification test for Issue #130:
# std/gpu/spirv.hydro uniform backing:
#   - 1 <= uses_unif <= 16:  PushConstant u32[16] (64 bytes, ArrayStride 4)
#   - 17 <= uses_unif <= 32: PushConstant u32[32] (128 bytes, ArrayStride 4, Vulkan 1.0-1.3 minimum)
#   - 33 <= uses_unif <= 64: DescriptorSet 0 Binding 8 Uniform Block uvec4[16] (256B std140 UBO, ArrayStride 16)
#                            or opt-in PushConstant u32[64] via OPT_PUSH_CONST_256 (4)
# Runs on both sysv_x64 (native) and aapcs64 (qemu-aarch64) and validates EVERY module
# with spirv-val --target-env vulkan1.0 when installed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/sapphire_spirv_unif.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #130: std/gpu/spirv.hydro PushConstant 128B Cap & std140 UBO Fallback ==="

# 1. Direct check (--contracts --lint --fmt --pin-safe) + 0-bytes-on-import + 18/18 PROVEN under pin rt
"$KY" check --target sysv_x64,aapcs64,darwin_a64 --contracts --lint --fmt --pin-safe std/gpu/spirv.hydro > "$TMP/direct_check.txt"
if [ "$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/direct_check.txt")" -ne 3 ]; then
    echo "FAIL: direct check on std/gpu/spirv.hydro did not report 0 findings on all 3 targets" >&2
    cat "$TMP/direct_check.txt" >&2
    exit 1
fi
echo "  PASS: direct check (sysv_x64, aapcs64, darwin_a64) -> 0 violated, 0 unproven, 0 findings"

cat > "$TMP/zero_import.asm" << 'EOF'
import "std/gpu/spirv.hydro" as gspv
EOF
"$KY" build --target sysv_x64 "$TMP/zero_import.asm" -o "$TMP/zero_x64.bin"
"$KY" build --target aapcs64  "$TMP/zero_import.asm" -o "$TMP/zero_a64.bin"
if [ "$(wc -c < "$TMP/zero_x64.bin")" -ne 0 ] || [ "$(wc -c < "$TMP/zero_a64.bin")" -ne 0 ]; then
    echo "FAIL: std/gpu/spirv.hydro emitted nonzero bytes on import" >&2
    exit 1
fi
echo "  PASS: 0 bytes emitted on import (sysv_x64 & aapcs64)"

cat > "$TMP/pin_check.asm" << 'EOF'
import "std/gpu/spirv.hydro" as gspv
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
org 0x400000
emit gspv.text
EOF
"$KY" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/pin_check.asm" > "$TMP/pin_check.txt"
if [ "$(grep -c '18 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_check.txt")" -ne 3 ]; then
    echo "FAIL: pinned contract check did not prove 18/18 on all 3 targets" >&2
    cat "$TMP/pin_check.txt" >&2
    exit 1
fi
echo "  PASS: 18/18 contracts PROVEN under pin rt (sysv_x64, aapcs64, darwin_a64)"

# 2. Portable wrapper exporting spirv.lower & spirv.lower_ext
cat > "$TMP/wrap.asm" << 'EOF'
import "std/gpu/spirv.hydro" as gspv
export k_spirv_lower
export k_spirv_lower_ext

region text, alloc, exec, align=16
k_spirv_lower:
	do
		tail_invoke gspv.lower
	end
k_spirv_lower_ext:
	do
		tail_invoke gspv.lower_ext
	end
emit gspv.text
end
EOF

# 3. C structural verifier & SPIR-V binary emitter
cat > "$TMP/driver.c" << 'EOF'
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

extern uint64_t k_spirv_lower(const ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*);
extern uint64_t k_spirv_lower_ext(const ShaderIr*, uint32_t*, uint64_t, ShaderArtifact*, void*, uint64_t);

/* SPIR-V opcodes, storage classes, decorations, and fixed IDs from std/gpu/spirv.hydro */
enum {
    OP_TYPE_VECTOR      = 23,
    OP_TYPE_ARRAY       = 28,
    OP_TYPE_STRUCT      = 30,
    OP_TYPE_POINTER     = 32,
    OP_CONSTANT         = 43,
    OP_VARIABLE         = 59,
    OP_ACCESS_CHAIN     = 65,
    OP_DECORATE         = 71,
    OP_MEMBER_DECORATE  = 72,

    SC_UNIFORM          = 2,
    SC_PUSH_CONSTANT    = 9,

    DEC_BLOCK           = 2,
    DEC_ARRAY_STRIDE    = 6,
    DEC_BINDING         = 33,
    DEC_DESC_SET        = 34,
    DEC_OFFSET          = 35,

    ID_T_U32            = 5,
    ID_T_U32_ARR        = 15,
    ID_T_UNIF_BLK       = 16,
    ID_PTR_UNIF_BLK     = 17,
    ID_PTR_UNIF_U32     = 18,
    ID_T_UVEC4          = 19,
    ID_C_16             = 20,
    ID_V_UNIF           = 28,

    UBO_BINDING         = 20,
    OPT_COMPUTE_QUADS   = 1,
    OPT_PUSH_CONST_256  = 4
};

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

typedef struct {
    int has_arr_stride;
    uint32_t arr_stride;
    int has_blk_dec;
    int has_member_off0;
    int has_desc_set;
    uint32_t desc_set;
    int has_binding;
    uint32_t binding;
    int has_uvec4;
    int has_arr;
    uint32_t arr_elem_id;
    uint32_t arr_len_id;
    uint32_t arr_len_val;
    uint32_t c16_val;
    int has_ptr_blk;
    uint32_t ptr_blk_sc;
    int has_ptr_u32;
    uint32_t ptr_u32_sc;
    int has_var;
    uint32_t var_sc;
    int access_cnt;
    uint32_t access_slots[16];
    int binding_collision;
} UnifInspect;

static void inspect_spv(const uint32_t *w, uint32_t nwords, UnifInspect *out) {
    memset(out, 0, sizeof(*out));
    assert(nwords >= 5);
    assert(w[0] == 0x07230203u);

    uint32_t cval[512];
    uint8_t  chas[512];
    memset(cval, 0, sizeof(cval));
    memset(chas, 0, sizeof(chas));

    uint32_t used_bindings = 0;

    uint32_t i = 5;
    while (i < nwords) {
        uint32_t hdr = w[i];
        uint32_t wc = hdr >> 16;
        uint32_t op = hdr & 0xffffu;
        assert(wc >= 1 && i + wc <= nwords);

        if (op == OP_CONSTANT && wc == 4 && w[i + 1] == ID_T_U32 && w[i + 2] < 512) {
            cval[w[i + 2]] = w[i + 3];
            chas[w[i + 2]] = 1;
        } else if (op == OP_DECORATE) {
            uint32_t tgt = w[i + 1];
            uint32_t dec = w[i + 2];
            if (tgt == ID_T_U32_ARR && dec == DEC_ARRAY_STRIDE && wc == 4) {
                out->has_arr_stride = 1;
                out->arr_stride = w[i + 3];
            } else if (tgt == ID_T_UNIF_BLK && dec == DEC_BLOCK && wc == 3) {
                out->has_blk_dec = 1;
            } else if (tgt == ID_V_UNIF && dec == DEC_DESC_SET && wc == 4) {
                out->has_desc_set = 1;
                out->desc_set = w[i + 3];
            } else if (tgt == ID_V_UNIF && dec == DEC_BINDING && wc == 4) {
                out->has_binding = 1;
                out->binding = w[i + 3];
            } else if (tgt != ID_V_UNIF && dec == DEC_BINDING && wc == 4 && w[i + 3] < 32) {
                used_bindings |= (1u << w[i + 3]);
            }
        } else if (op == OP_MEMBER_DECORATE && wc == 5) {
            if (w[i + 1] == ID_T_UNIF_BLK && w[i + 2] == 0 && w[i + 3] == DEC_OFFSET && w[i + 4] == 0)
                out->has_member_off0 = 1;
        } else if (op == OP_TYPE_VECTOR && wc == 4 && w[i + 1] == ID_T_UVEC4) {
            assert(w[i + 2] == ID_T_U32 && w[i + 3] == 4);
            out->has_uvec4 = 1;
        } else if (op == OP_TYPE_ARRAY && wc == 4 && w[i + 1] == ID_T_U32_ARR) {
            out->has_arr = 1;
            out->arr_elem_id = w[i + 2];
            out->arr_len_id = w[i + 3];
        } else if (op == OP_TYPE_POINTER && wc == 4) {
            if (w[i + 1] == ID_PTR_UNIF_BLK) {
                out->has_ptr_blk = 1;
                out->ptr_blk_sc = w[i + 2];
                assert(w[i + 3] == ID_T_UNIF_BLK);
            } else if (w[i + 1] == ID_PTR_UNIF_U32) {
                out->has_ptr_u32 = 1;
                out->ptr_u32_sc = w[i + 2];
                assert(w[i + 3] == ID_T_U32);
            }
        } else if (op == OP_VARIABLE && wc == 4 && w[i + 2] == ID_V_UNIF) {
            out->has_var = 1;
            assert(w[i + 1] == ID_PTR_UNIF_BLK);
            out->var_sc = w[i + 3];
        } else if (op == OP_ACCESS_CHAIN && w[i + 3] == ID_V_UNIF) {
            assert(w[i + 1] == ID_PTR_UNIF_U32);
            assert(out->access_cnt < 16);
            if (wc == 6) {
                uint32_t slot_id = w[i + 5];
                assert(slot_id < 512 && chas[slot_id]);
                out->access_slots[out->access_cnt++] = cval[slot_id];
            } else if (wc == 7) {
                uint32_t vec_id = w[i + 5];
                uint32_t lane_id = w[i + 6];
                assert(vec_id < 512 && chas[vec_id]);
                assert(lane_id < 512 && chas[lane_id]);
                assert(cval[vec_id] < 16 && cval[lane_id] < 4);
                out->access_slots[out->access_cnt++] = (cval[vec_id] << 2) | cval[lane_id];
            } else {
                assert(0 && "unexpected OpAccessChain word count");
            }
        }
        i += wc;
    }

    assert(chas[ID_C_16]);
    out->c16_val = cval[ID_C_16];
    if (out->has_arr) {
        assert(out->arr_len_id < 512 && chas[out->arr_len_id]);
        out->arr_len_val = cval[out->arr_len_id];
    }
    if (out->has_binding && out->binding < 32 && (used_bindings & (1u << out->binding)))
        out->binding_collision = 1;
}

static void build_stage_shader(ShaderIr *ir, ShaderIrOp *ops, uint32_t stage, uint32_t unif_slot, int use_unif) {
    if (stage == 0) {
        ir_init(ir, ops, 128, 8, 1, 1, 4, 0);
        ir_emit(ir, 3, 0, 6, 0, 0);                /* MOV_SYS GLOBAL_ID_X -> v0 */
        ir_emit(ir, 10, 1, 0, 0, 2);               /* SHL v1 = v0 << 2 */
        if (use_unif) {
            ir_emit(ir, 2, 2, (uint8_t)unif_slot, 0, 0);
        } else {
            ir_emit(ir, 1, 2, 0, 0, 42);
        }
        ir_emit(ir, 15, 0, 1, 2, 0);               /* STORE_U32 buf0[v1] = v2 */
        ir_emit(ir, 15, 3, 1, 2, 0);               /* STORE_U32 buf3[v1] = v2 */
        ir_emit(ir, 0, 0, 0, 0, 0);                /* END */
    } else if (stage == 1) {
        ir_init(ir, ops, 128, 1, 1, 1, 0, 1);
        ir_emit(ir, 3, 4, 9, 0, 0);
        ir_emit(ir, 3, 5, 10, 0, 0);
        ir_emit(ir, 3, 6, 11, 0, 0);
        ir_emit(ir, 3, 7, 12, 0, 0);
        if (use_unif) {
            ir_emit(ir, 2, 8, (uint8_t)unif_slot, 0, 0);
            ir_emit(ir, 18, 4, 4, 8, 0);
        }
        ir_emit(ir, 46, 12, 4, 5, 3);              /* SAMPLE_TEX2D tex3 (binding 7) */
        ir_emit(ir, 0, 0, 0, 0, 0);
    } else {
        ir_init(ir, ops, 128, 1, 1, 1, 0, 2);
        ir_emit(ir, 45, 0, 0, 0, 0);
        ir_emit(ir, 45, 1, 1, 0, 1);
        ir_emit(ir, 46, 4, 0, 1, 3);               /* SAMPLE_TEX2D tex3 (binding 7) */
        if (use_unif) {
            ir_emit(ir, 2, 8, (uint8_t)unif_slot, 0, 0);
            ir_emit(ir, 18, 0, 4, 8, 0);
        } else {
            ir_emit(ir, 17, 0, 4, 0, 0);
        }
        ir_emit(ir, 17, 1, 5, 0, 0);
        ir_emit(ir, 17, 2, 6, 0, 0);
        ir_emit(ir, 17, 3, 7, 0, 0);
        ir_emit(ir, 0, 0, 0, 0, 0);
    }
}

static void record_and_verify(FILE *out, const char *spv_dir, const char *name,
                              const ShaderIr *ir, uint64_t ext_flags,
                              int use_unif, uint32_t exp_arr_len, uint32_t exp_sc,
                              const uint32_t *exp_slots, int exp_slot_cnt) {
    uint32_t words[4096];
    ShaderArtifact art;
    memset(words, 0xaa, sizeof(words));
    memset(&art, 0x55, sizeof(art));

    uint64_t ok = ext_flags
        ? k_spirv_lower_ext(ir, words, 4096, &art, NULL, ext_flags)
        : k_spirv_lower(ir, words, 4096, &art);
    assert(ok == 1);
    assert(art.code_bytes >= 20 && (art.code_bytes & 3) == 0);
    uint32_t nwords = (uint32_t)(art.code_bytes / 4);
    assert(art.instr_units == nwords);

    UnifInspect ins;
    inspect_spv(words, nwords, &ins);
    assert(ins.c16_val == 16);

    if (!use_unif) {
        assert(!ins.has_arr && !ins.has_var && !ins.has_desc_set && !ins.has_binding);
    } else {
        assert(ins.has_blk_dec == 1);
        assert(ins.has_member_off0 == 1);
        assert(ins.has_arr == 1);
        assert(ins.arr_len_val == exp_arr_len);
        assert(ins.has_ptr_blk == 1 && ins.ptr_blk_sc == exp_sc);
        assert(ins.has_ptr_u32 == 1 && ins.ptr_u32_sc == exp_sc);
        assert(ins.has_var == 1 && ins.var_sc == exp_sc);
        assert(ins.access_cnt == exp_slot_cnt);
        for (int k = 0; k < exp_slot_cnt; k++) {
            assert(ins.access_slots[k] == exp_slots[k]);
        }
        if (exp_sc == SC_UNIFORM) {
            assert(ins.has_uvec4 == 1);
            assert(ins.arr_elem_id == ID_T_UVEC4);
            assert(ins.has_arr_stride == 1 && ins.arr_stride == 16);
            assert(ins.has_desc_set == 1 && ins.desc_set == 0);
            assert(ins.has_binding == 1 && ins.binding == UBO_BINDING);
            assert(ins.binding_collision == 0);
        } else {
            assert(ins.has_uvec4 == 0);
            assert(ins.arr_elem_id == ID_T_U32);
            assert(ins.has_arr_stride == 1 && ins.arr_stride == 4);
            assert(ins.has_desc_set == 0 && ins.has_binding == 0);
        }
    }

    uint32_t tag_len = (uint32_t)strlen(name);
    assert(fwrite(&tag_len, 4, 1, out) == 1);
    assert(fwrite(name, 1, tag_len, out) == tag_len);
    assert(fwrite(&art, sizeof(art), 1, out) == 1);
    assert(fwrite(words, 1, art.code_bytes, out) == art.code_bytes);

    if (spv_dir && spv_dir[0]) {
        char path[512];
        snprintf(path, sizeof(path), "%s/%s.spv", spv_dir, name);
        FILE *sf = fopen(path, "wb");
        assert(sf != NULL);
        assert(fwrite(words, 1, art.code_bytes, sf) == art.code_bytes);
        fclose(sf);
    }
}

static void run_stage_case(FILE *out, const char *spv_dir, const char *name,
                           uint32_t stage, uint32_t unif_slot, int use_unif,
                           uint64_t ext_flags, uint32_t exp_arr_len, uint32_t exp_sc) {
    ShaderIrOp ops[128];
    ShaderIr ir;
    build_stage_shader(&ir, ops, stage, unif_slot, use_unif);
    record_and_verify(out, spv_dir, name, &ir, ext_flags, use_unif, exp_arr_len, exp_sc,
                      &unif_slot, use_unif ? 1 : 0);
}

int main(int argc, char **argv) {
    assert(argc >= 2);
    FILE *out = fopen(argv[1], "wb");
    assert(out != NULL);
    const char *spv_dir = (argc >= 3) ? argv[2] : NULL;

    /* 0 uniforms (compute) */
    run_stage_case(out, spv_dir, "comp_u0",  0, 0,  0, 0, 0, 0);

    /* uses_unif = 16 (slot 15) -> PushConstant u32[16] (64B) */
    run_stage_case(out, spv_dir, "comp_u16", 0, 15, 1, 0, 16, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "vert_u16", 1, 15, 1, 0, 16, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "frag_u16", 2, 15, 1, 0, 16, SC_PUSH_CONSTANT);

    /* uses_unif = 17 (slot 16) -> PushConstant u32[32] (128B) */
    run_stage_case(out, spv_dir, "comp_u17", 0, 16, 1, 0, 32, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "vert_u17", 1, 16, 1, 0, 32, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "frag_u17", 2, 16, 1, 0, 32, SC_PUSH_CONSTANT);

    /* uses_unif = 32 (slot 31) -> PushConstant u32[32] (128B) */
    run_stage_case(out, spv_dir, "comp_u32", 0, 31, 1, 0, 32, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "vert_u32", 1, 31, 1, 0, 32, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "frag_u32", 2, 31, 1, 0, 32, SC_PUSH_CONSTANT);

    /* uses_unif = 33..64 -> std140 UBO uvec4[16] (ArrayStride 16, Set 0 Binding 8) */
    run_stage_case(out, spv_dir, "comp_u33_ubo", 0, 32, 1, 0, 16, SC_UNIFORM);
    run_stage_case(out, spv_dir, "comp_u64_ubo", 0, 63, 1, 0, 16, SC_UNIFORM);
    run_stage_case(out, spv_dir, "vert_u64_ubo", 1, 63, 1, 0, 16, SC_UNIFORM);
    run_stage_case(out, spv_dir, "frag_u64_ubo", 2, 63, 1, 0, 16, SC_UNIFORM);

    /* UBO multi-lane coverage: slots 32, 33, 34, 35 (all 4 lanes) + slot 63 + MOV_IMM 16 */
    {
        ShaderIrOp ops[128];
        ShaderIr ir;
        ir_init(&ir, ops, 128, 8, 1, 1, 1, 0);
        ir_emit(&ir, 3, 0, 6, 0, 0);               /* GLOBAL_ID_X -> v0 */
        ir_emit(&ir, 10, 1, 0, 0, 2);              /* v1 = v0 << 2 */
        ir_emit(&ir, 1, 2, 0, 0, 16);              /* MOV_IMM 16 -> v2 (checks ID_C_16 == 16!) */
        ir_emit(&ir, 2, 3, 32, 0, 0);              /* u[32] -> vec 8, lane 0 */
        ir_emit(&ir, 2, 4, 33, 0, 0);              /* u[33] -> vec 8, lane 1 */
        ir_emit(&ir, 2, 5, 34, 0, 0);              /* u[34] -> vec 8, lane 2 */
        ir_emit(&ir, 2, 6, 35, 0, 0);              /* u[35] -> vec 8, lane 3 */
        ir_emit(&ir, 2, 7, 63, 0, 0);              /* u[63] -> vec 15, lane 3 */
        ir_emit(&ir, 4, 2, 2, 3, 0);
        ir_emit(&ir, 4, 2, 2, 4, 0);
        ir_emit(&ir, 4, 2, 2, 5, 0);
        ir_emit(&ir, 4, 2, 2, 6, 0);
        ir_emit(&ir, 4, 2, 2, 7, 0);
        ir_emit(&ir, 15, 0, 1, 2, 0);
        ir_emit(&ir, 0, 0, 0, 0, 0);
        uint32_t exp_slots[5] = { 32, 33, 34, 35, 63 };
        record_and_verify(out, spv_dir, "comp_u64_all_lanes_ubo", &ir, 0, 1, 16, SC_UNIFORM, exp_slots, 5);
    }

    /* uses_unif = 64 with explicit OPT_PUSH_CONST_256 -> PushConstant u32[64] (256B) */
    run_stage_case(out, spv_dir, "comp_u64_pc256", 0, 63, 1, OPT_PUSH_CONST_256, 64, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "vert_u64_pc256", 1, 63, 1, OPT_PUSH_CONST_256, 64, SC_PUSH_CONSTANT);
    run_stage_case(out, spv_dir, "frag_u64_pc256", 2, 63, 1, OPT_PUSH_CONST_256, 64, SC_PUSH_CONSTANT);

    /* Combined ext_flags = 5 (SPV_COMPUTE_DERIV_QUADS | OPT_PUSH_CONST_256) */
    {
        ShaderIrOp ops[128];
        ShaderIr ir;
        ir_init(&ir, ops, 128, 8, 8, 1, 1, 0);
        ir_emit(&ir, 3, 0, 6, 0, 0);               /* GLOBAL_ID_X */
        ir_emit(&ir, 30, 1, 0, 0, 0);              /* U32_TO_F32 */
        ir_emit(&ir, 56, 2, 1, 0, 0);              /* DDX */
        ir_emit(&ir, 2, 3, 63, 0, 0);              /* u[63] */
        ir_emit(&ir, 18, 4, 2, 3, 0);              /* FADD */
        ir_emit(&ir, 15, 0, 0, 4, 0);
        ir_emit(&ir, 0, 0, 0, 0, 0);
        uint32_t exp_slot = 63;
        record_and_verify(out, spv_dir, "comp_deriv_quads_pc256", &ir,
                          OPT_COMPUTE_QUADS | OPT_PUSH_CONST_256, 1, 64, SC_PUSH_CONSTANT, &exp_slot, 1);
    }

    /* Invalid ext_flags must be rejected (including 64-bit upper bits 1ULL << 32) */
    {
        ShaderIrOp ops[16];
        ShaderIr ir;
        uint32_t words[256];
        ShaderArtifact art;
        build_stage_shader(&ir, ops, 0, 0, 1);
        assert(k_spirv_lower_ext(&ir, words, 256, &art, NULL, 3) == 0);
        assert(k_spirv_lower_ext(&ir, words, 256, &art, NULL, 7) == 0);
        assert(k_spirv_lower_ext(&ir, words, 256, &art, NULL, 8) == 0);
        assert(k_spirv_lower_ext(&ir, words, 256, &art, NULL, (uint64_t)1ULL << 32) == 0);
    }

    fclose(out);
    return 0;
}
EOF

# 4. Build & run native sysv_x64 + validate EVERY module with spirv-val --target-env vulkan1.0
mkdir -p "$TMP/spv_mods"
"$KY" build --target sysv_x64 --emit obj "$TMP/wrap.asm" -o "$TMP/wrap_x64.o"
gcc -O2 "$TMP/driver.c" "$TMP/wrap_x64.o" -o "$TMP/drv_x64"
"$TMP/drv_x64" "$TMP/out_x64.bin" "$TMP/spv_mods"
sz_x64="$(wc -c < "$TMP/out_x64.bin")"
echo "  PASS: sysv_x64 [NATIVE] structural assertions passed (${sz_x64} bytes across 19 shaders)"

if command -v spirv-val >/dev/null 2>&1; then
    mod_cnt=0
    for spv_f in "$TMP"/spv_mods/*.spv; do
        spirv-val "$spv_f"
        spirv-val --target-env vulkan1.0 "$spv_f"
        mod_cnt=$((mod_cnt + 1))
    done
    if [ "$mod_cnt" -ne 19 ]; then
        echo "FAIL: expected 19 SPIR-V modules, got ${mod_cnt}" >&2
        exit 1
    fi
    echo "  PASS: spirv-val + spirv-val --target-env vulkan1.0 validated ${mod_cnt}/19 modules (100%, including all std140 UBOs)"
else
    echo "  SKIP: spirv-val not installed"
fi

# 5. Build & run emulated aapcs64 (qemu-aarch64) + byte-identity check
if [ "$A64_CAN_RUN" = "1" ]; then
    "$KY" build --target aapcs64 --emit obj "$TMP/wrap.asm" -o "$TMP/wrap_a64.o"
    $A64_CC -O2 "$TMP/driver.c" "$TMP/wrap_a64.o" -o "$TMP/drv_a64"
    run_a64 "$TMP/drv_a64" "$TMP/out_a64.bin"
    cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
    echo "  PASS: aapcs64 [EMULATED] == sysv_x64 [NATIVE] byte-for-byte (${sz_x64} bytes)"
else
    echo "  SKIP: AArch64 cross-compiler/qemu not available"
fi

echo "=== ALL ISSUE #130 SPIR-V UNIFORM TESTS PASSED ==="
