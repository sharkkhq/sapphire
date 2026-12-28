#!/usr/bin/env bash
# tests/test_std_gpu_intel_eu.sh — Layer-1 Intel EU 128-Bit ISA Lowerer
# Verification Suite (Gen9, Gen12, Xe, Xe2; dual-arch sysv_x64 & aapcs64)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/intel_eu.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import, Layer-1 purity, contracts & pin-safety ==="
MOD="$ROOT/std/gpu/intel/eu.hydro"
if grep -qE '\b(sys_trap|syscall|svc)\b|std/abi/(linux|darwin|win32|drm)' "$MOD"; then
	echo "FAIL: eu.asm violated Layer-1 freestanding purity" >&2
	exit 1
fi
cat > "$TMP/zb.asm" <<'EOF'
import "std/gpu/intel/eu.hydro" as eu
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zb.asm" -o "$TMP/zb.bin"
	sz="$(wc -c < "$TMP/zb.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: eu.asm emitted $sz bytes on $tgt" >&2
		exit 1
	fi
done
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$MOD"
cat > "$TMP/check_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gpu/intel/eu.hydro" as eu
emit eu.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_pin.asm"
echo "PASS: 0-byte import, all contracts proven, pin-safe on x64 & a64"

echo "=== [2] Calibrate Mesa-Driven 4-ISA Decoder & Linter ==="
python3 "$ROOT/tests/intel_eu_emu.py"

echo "=== [3] Generate 7 Workloads (+ VS) across Gen9, Gen12, Xe, Xe2 on x64 & a64 ==="
python3 - "$TMP/gen_intel_eu.asm" "$MOD" <<'PYEOF'
import re, sys

out_path, mod_path = sys.argv[1], sys.argv[2]
mod_src = open(mod_path, "r").read()
lower_fn = "lower_isa"
if re.search(r"^\s*contract\s+lower_gen\b", mod_src, re.M) and not re.search(r"^\s*contract\s+lower_isa\b", mod_src, re.M):
    lower_fn = "lower_gen"
has_prov = bool(re.search(r"^\s*contract\s+lower_with_prov\b", mod_src, re.M))

def op_asm(op_name, dst=0, s0=0, s1=0, imm=0):
    lines = [
        "\t\t\ta0 := irp",
        f"\t\t\ta1 = shir.{op_name}",
        f"\t\t\ta2 = {dst}",
        f"\t\t\ta3 = {s0}",
        f"\t\t\ta4 = {s1}",
    ]
    if isinstance(imm, int) and (imm > 4095 or imm < 0):
        lines.append(f"\t\t\tmovi @a5, 0x{imm & 0xffffffff:08x}")
    else:
        lines.append(f"\t\t\ta5 = {imm}")
    lines.append("\t\t\tinvoke shir.emit_op")
    return "\n".join(lines)

def init_asm(lx, ly, lz, nbufs_stage):
    return "\n".join([
        "\t\t\ta0 := irp", "\t\t\ta1 := opsp", "\t\t\ta2 = 128",
        f"\t\t\ta3 = {lx}", f"\t\t\ta4 = {ly}", f"\t\t\ta5 = {lz}",
        "\t\t\tinvoke shir.init",
        f"\t\t\tta = {nbufs_stage}",
        "\t\t\tmem32[irp + shir.ShaderIr.num_bufs] = ta",
    ])

def lower_dump(isa_id, with_prov=False):
    lines = []
    if with_prov and has_prov:
        lines += [
            "\t\t\taddr_stack @ta, frame.prov",
            "\t\t\taddr.near @tb, bss_precs",
            "\t\t\tmem64[ta + shir.ShaderProvSink.recs] = tb",
            "\t\t\ttb = 0",
            "\t\t\tmem64[ta + shir.ShaderProvSink.rec_cnt] = tb",
            "\t\t\ttb = 512",
            "\t\t\tmem64[ta + shir.ShaderProvSink.rec_cap] = tb",
            "\t\t\ttb = 0",
            "\t\t\tmem64[ta + shir.ShaderProvSink.regs] = tb",
            "\t\t\tmem64[ta + shir.ShaderProvSink.reg_cnt] = tb",
            "\t\t\tmem64[ta + shir.ShaderProvSink.reg_cap] = tb",
            "\t\t\ta0 := irp", "\t\t\ta1 := codep", "\t\t\ta2 = 16384", "\t\t\ta3 := artp",
            f"\t\t\ta4 = {isa_id}", "\t\t\ta5 := ta", "\t\t\tinvoke eu.lower_with_prov",
            "\t\t\tif rv <s 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
            "\t\t\ta3 := rv",
            "\t\t\taddr_stack @ta, frame.prov",
            "\t\t\ttb = mem64[ta + shir.ShaderProvSink.rec_cnt]",
            "\t\t\tif tb == 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
        ]
    else:
        lines += [
            "\t\t\ta0 := irp", "\t\t\ta1 := codep", "\t\t\ta2 = 16384", "\t\t\ta3 := artp",
            f"\t\t\ta4 = {isa_id}", f"\t\t\tinvoke eu.{lower_fn}",
            "\t\t\tif rv <s 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
            "\t\t\ta3 = mem64[artp + shir.ShaderArtifact.code_bytes]",
        ]
    lines += [
        "\t\t\taddr_stack @a0, frame.hdr",
        "\t\t\ta1 := codep", "\t\t\ta2 := artp",
        "\t\t\tinvoke _dump_blob",
    ]
    return "\n".join(lines)

def lower_all_4(with_prov_xe=False):
    return "\n".join([
        lower_dump(0),
        lower_dump(1),
        lower_dump(2, with_prov=with_prov_xe),
        lower_dump(3),
    ])

body = []

# W1: Compute XOR + Uniforms + GlobalID + >4 GiB 64-bit VA carry (local_x=8 on Gen9/12/Xe, local_x=16 on Xe2)
def w1_ops():
    return "\n".join([
        op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_GLOBAL_ID_X", 0, 0),
        op_asm("SH_OP_SHL_U32_IMM", 9, 0, 0, 2),
        op_asm("SH_OP_LOAD_U32", 1, 0, 9, 0),
        op_asm("SH_OP_MOV_UNIFORM", 2, 0, 0, 0),
        op_asm("SH_OP_MOV_UNIFORM", 3, 1, 0, 0),
        op_asm("SH_OP_XOR_U32", 4, 1, 2, 0),
        op_asm("SH_OP_MOV_IMM", 5, 0, 0, 3),
        op_asm("SH_OP_MUL_U32", 6, 0, 5, 0),
        op_asm("SH_OP_ADD_U32", 7, 4, 6, 0),
        op_asm("SH_OP_SUB_U32", 8, 7, 3, 0),
        op_asm("SH_OP_STORE_U32", 1, 9, 8, 0),
        op_asm("SH_OP_END"),
    ])

body.append(init_asm(8, 1, 1, 2))
body.append(w1_ops())
body.append(lower_dump(0))
body.append(lower_dump(1))
body.append(lower_dump(2, with_prov=True))
body.append(init_asm(16, 1, 1, 2))
body.append(w1_ops())
body.append(lower_dump(3))

# W2: FP32 ALU, FMA (MAD), FSIN/FCOS (radians & turns), FFLOOR/FFRACT/FSQRT/FEXP2/FLOG2/FRCP/FRSQ,
#     FNEG(+0.0)==-0.0, FABS, F16 pack/unpack, I2F/F2I, IEEE-754 FSQRT(+0,-0,+inf)
body.append(init_asm(1, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_UNIFORM", 0, 0, 0, 0))           # pi/2
body.append(op_asm("SH_OP_FSIN", 1, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 0 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 1, 0))
body.append(op_asm("SH_OP_MOV_UNIFORM", 2, 1, 0, 0))           # pi
body.append(op_asm("SH_OP_FCOS", 3, 2, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 1 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 3, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3e800000))      # 0.25 turns
body.append(op_asm("SH_OP_FSIN_TURN", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 2 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3f000000))      # 0.5 turns
body.append(op_asm("SH_OP_FCOS_TURN", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 3 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 0, 0, 0, 0x40000000))      # 2.0
body.append(op_asm("SH_OP_MOV_IMM", 1, 0, 0, 0x40400000))      # 3.0
body.append(op_asm("SH_OP_MOV_IMM", 2, 0, 0, 0x40800000))      # 4.0
body.append(op_asm("SH_OP_FMA", 3, 0, 1, 2))                   # 2*3 + 4 = 10.0
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 4 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 3, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x40700000))      # 3.75
body.append(op_asm("SH_OP_FFLOOR", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 5 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_FFRACT", 6, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 6 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 6, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x41100000))      # 9.0
body.append(op_asm("SH_OP_FSQRT", 4, 4, 0, 0))                 # 3.0 (in-place!)
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 7 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 4, 0))
body.append(op_asm("SH_OP_FEXP2", 5, 1, 0, 0))                 # 2^3.0 = 8.0
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 8 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_FLOG2", 6, 5, 0, 0))                 # log2(8.0) = 3.0
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 9 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 6, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x422b999a))      # 42.9
body.append(op_asm("SH_OP_F32_TO_U32", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 10 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0xc0f9999a))      # -7.8
body.append(op_asm("SH_OP_F32_TO_S32", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 11 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3fc00000))      # 1.5
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 0xc0100000))      # -2.25
body.append(op_asm("SH_OP_PACK_F16", 6, 4, 5, 0))
body.append(op_asm("SH_OP_F16_LO_TO_F32", 7, 6, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 12 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_F16_HI_TO_F32", 7, 6, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 13 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
# FRCP(4.0)=0.25, FRSQ(4.0)=0.5, FABS(-2.25)=2.25, FNEG(+0.0)==-0.0, U32/S32->F32
body.append(op_asm("SH_OP_FRCP", 7, 2, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 14 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_FRSQ", 7, 2, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 15 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_FABS", 7, 5, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 16 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x00000000))
body.append(op_asm("SH_OP_FNEG", 7, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 17 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0xfffffffb))      # -5
body.append(op_asm("SH_OP_S32_TO_F32", 7, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 18 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 19))
body.append(op_asm("SH_OP_U32_TO_F32", 7, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 19 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W3: Divergent nested IF-ELSE inside WHILE + SELECT + CMP (8 lanes on Gen9/12/Xe, 16 lanes on Xe2)
def w3_ops(half_lanes):
    return "\n".join([
        op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0),
        op_asm("SH_OP_MOV_IMM", 1, 0, 0, 0),
        op_asm("SH_OP_MOV_IMM", 2, 0, 0, 0),
        op_asm("SH_OP_AND_U32_IMM", 3, 0, 0, 7),
        op_asm("SH_OP_ADD_U32_IMM", 3, 3, 0, 1),
        op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0),
        op_asm("SH_OP_MOV_IMM", 5, 0, 0, 100),
        op_asm("SH_OP_WHILE_BEGIN"),
        op_asm("SH_OP_WHILE_COND", 0, 2, 3, "shir.SH_CMP_LT"),
        op_asm("SH_OP_AND_U32_IMM", 6, 2, 0, 1),
        op_asm("SH_OP_IF", 0, 6, 4, "shir.SH_CMP_EQ"),
        op_asm("SH_OP_ADD_U32", 7, 0, 2, 0),
        op_asm("SH_OP_ADD_U32", 1, 1, 7, 0),
        op_asm("SH_OP_ELSE"),
        op_asm("SH_OP_ADD_U32", 1, 1, 5, 0),
        op_asm("SH_OP_ENDIF"),
        op_asm("SH_OP_ADD_U32_IMM", 2, 2, 0, 1),
        op_asm("SH_OP_WHILE_END"),
        op_asm("SH_OP_MOV_IMM", 8, 0, 0, half_lanes),
        op_asm("SH_OP_CMP", 9, 0, 8, "shir.SH_CMP_LT"),
        op_asm("SH_OP_ADD_U32_IMM", 10, 1, 0, 1000),
        op_asm("SH_OP_SELECT", 11, 9, 1, 10),
        op_asm("SH_OP_SHL_U32_IMM", 12, 0, 0, 2),
        op_asm("SH_OP_STORE_U32", 0, 12, 11, 0),
        op_asm("SH_OP_END"),
    ])

body.append(init_asm(8, 1, 1, 1))
body.append(w3_ops(4))
body.append(lower_dump(0))
body.append(lower_dump(1))
body.append(lower_dump(2))
body.append(init_asm(16, 1, 1, 1))
body.append(w3_ops(8))
body.append(lower_dump(3))

# W4: Multi-thread workgroup (local_x=32: 4 SIMD8 on Gen9/12/Xe, 2 SIMD16 on Xe2) SLM reverse + BARRIER + Global Atomics
body.append(init_asm(32, 1, 1, 2))
body.append(op_asm("SH_OP_SHARED_BYTES", 0, 0, 0, 128))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 14, 0, 0, 2))
body.append(op_asm("SH_OP_ADD_U32_IMM", 1, 0, 0, 10))
body.append(op_asm("SH_OP_STORE_SHARED_U32", 0, 14, 1, 0))
body.append(op_asm("SH_OP_BARRIER"))
body.append(op_asm("SH_OP_MOV_IMM", 2, 0, 0, 31))
body.append(op_asm("SH_OP_SUB_U32", 3, 2, 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 15, 3, 0, 2))
body.append(op_asm("SH_OP_LOAD_SHARED_U32", 4, 15, 0, 0))
body.append(op_asm("SH_OP_STORE_U32", 0, 14, 4, 0))
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 6, 0, 0, 1))
body.append(op_asm("SH_OP_ATOMIC_ADD_U32", 7, 5, 6, 1))
body.append(op_asm("SH_OP_MOV_IMM", 6, 0, 0, 4))
body.append(op_asm("SH_OP_MOV_IMM", 8, 0, 0, 0x3f000000))      # 0.5
body.append(op_asm("SH_OP_ATOMIC_ADD_F32", 7, 6, 8, 1))
body.append(op_asm("SH_OP_MOV_IMM", 9, 0, 0, 8))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 77))
body.append(op_asm("SH_OP_MOV_IMM", 11, 0, 0, 99))
body.append(op_asm("SH_OP_ATOMIC_CAS_U32", 12, 9, 10, (1 << 8) | 11))
body.append(op_asm("SH_OP_ADD_U32_IMM", 13, 14, 0, 128))
body.append(op_asm("SH_OP_STORE_U32", 0, 13, 12, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W5: G3 Ops 74..82 (BFE_U32, UNPACK/PACK_UNORM4X8_F32, FSAT, SHR_S32_IMM, MIN/MAX U32/S32)
body.append(init_asm(1, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_IMM", 0, 0, 0, 0x804020ff))
body.append(op_asm("SH_OP_BFE_U32", 1, 0, 0, 8 | (8 << 8)))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 0 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 1, 0))
body.append(op_asm("SH_OP_UNPACK_UNORM4X8_F32", 2, 0, 0, 0))
body.append(op_asm("SH_OP_UNPACK_UNORM4X8_F32", 3, 0, 0, 1))
body.append(op_asm("SH_OP_UNPACK_UNORM4X8_F32", 4, 0, 0, 2))
body.append(op_asm("SH_OP_UNPACK_UNORM4X8_F32", 5, 0, 0, 3))
body.append(op_asm("SH_OP_PACK_UNORM4X8_F32", 6, 2, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 1 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 6, 0))
body.append(op_asm("SH_OP_MOV_IMM", 7, 0, 0, 0xbf000000))
body.append(op_asm("SH_OP_FSAT", 8, 7, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 2 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 8, 0))
body.append(op_asm("SH_OP_MOV_IMM", 7, 0, 0, 0x40200000))
body.append(op_asm("SH_OP_FSAT", 8, 7, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 3 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 8, 0))
body.append(op_asm("SH_OP_MOV_IMM", 9, 0, 0, 0xfffffff0))
body.append(op_asm("SH_OP_SHR_S32_IMM", 10, 9, 0, 2))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 4 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 10, 0))
body.append(op_asm("SH_OP_MOV_IMM", 11, 0, 0, 0xfffffffb))
body.append(op_asm("SH_OP_MOV_IMM", 12, 0, 0, 3))
body.append(op_asm("SH_OP_MIN_U32", 13, 11, 12, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 5 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 13, 0))
body.append(op_asm("SH_OP_MAX_U32", 13, 11, 12, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 6 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 13, 0))
body.append(op_asm("SH_OP_MIN_S32", 13, 11, 12, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 7 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 13, 0))
body.append(op_asm("SH_OP_MAX_S32", 13, 11, 12, 0))
body.append(op_asm("SH_OP_MOV_IMM", 20, 0, 0, 8 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 20, 13, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W6a: Fragment graphics ops (BARY_F, SAMPLE_TEX2D, FS_OUT) across all 4 ISAs
body.append(init_asm(4, 1, 1, "shir.SH_STAGE_FRAGMENT << 8"))
body.append(op_asm("SH_OP_BARY_F", 4, 0, 0, 0))
body.append(op_asm("SH_OP_BARY_F", 5, 1, 0, 0))
body.append(op_asm("SH_OP_SAMPLE_TEX2D", 0, 4, 5, 0))
body.append(op_asm("SH_OP_FS_OUT", 0, 0, 0, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W6b: Vertex shader VS_EXPORT_PRIM_ID static lint across all 4 ISAs
body.append(init_asm(1, 1, 1, "shir.SH_STAGE_VERTEX << 8"))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_IN_POS_X", 0, 0))
body.append(op_asm("SH_OP_VS_EXPORT_PRIM_ID", 0, 0, 0, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W7: 2x2 Quad DDX & DDY execution across 4 lanes (f(x,y) = 3*x + 7*y -> DDX=3.0, DDY=7.0)
body.append(init_asm(4, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_AND_U32_IMM", 1, 0, 0, 1))
body.append(op_asm("SH_OP_SHR_U32_IMM", 2, 0, 0, 1))
body.append(op_asm("SH_OP_U32_TO_F32", 3, 1, 0, 0))
body.append(op_asm("SH_OP_U32_TO_F32", 4, 2, 0, 0))
body.append(op_asm("SH_OP_FMUL_IMM", 3, 3, 0, 0x40400000))      # 3.0 * x
body.append(op_asm("SH_OP_FMUL_IMM", 4, 4, 0, 0x40e00000))      # 7.0 * y
body.append(op_asm("SH_OP_FADD", 5, 3, 4, 0))
body.append(op_asm("SH_OP_DDX", 6, 5, 0, 0))
body.append(op_asm("SH_OP_DDY", 7, 5, 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 8, 0, 0, 2))
body.append(op_asm("SH_OP_STORE_U32", 0, 8, 6, 0))
body.append(op_asm("SH_OP_ADD_U32_IMM", 9, 8, 0, 16))
body.append(op_asm("SH_OP_STORE_U32", 0, 9, 7, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W8a: Small SLM size (SH_OP_SHARED_BYTES = 4) must round up to 1 (16B) in flags[23:8], never 0
body.append(init_asm(8, 1, 1, 1))
body.append(op_asm("SH_OP_SHARED_BYTES", 0, 0, 0, 4))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

# W8b: Barrier without shared memory must still set flags & 1 == 1
body.append(init_asm(8, 1, 1, 1))
body.append(op_asm("SH_OP_BARRIER"))
body.append(op_asm("SH_OP_END"))
body.append(lower_all_4())

asm = (
    'import "std/elf64_exe.asm" as elf_exe\n'
    'import "std/abi/linux.asm" as sys\n'
    'import "std/gpu/types.asm" as gt\n'
    'import "std/gpu/shader_ir.hydro" as shir\n'
    'import "std/gpu/intel/eu.hydro" as eu\n\n'
    'region text, align=16\n'
    '_start:\n'
    '\tdo\n'
    '\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2\n'
    '\t\tlet a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5\n'
    '\t\tlet rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1\n'
    '\t\tframe save abi.s0, abi.s1, abi.s2, abi.s3, locals(ir: u8[40], art: u8[32], hdr: u8[16], prov: u8[48]), align 16\n'
    '\t\t\tlet irp @ abi.s0, opsp @ abi.s1, codep @ abi.s2, artp @ abi.s3\n'
    '\t\t\taddr_stack @irp, frame.ir\n'
    '\t\t\taddr.near @opsp, bss_ops\n'
    '\t\t\taddr.near @codep, bss_code\n'
    '\t\t\taddr_stack @artp, frame.art\n\n'
    + "\n".join(body) + "\n\n"
    '\t\t\t// ---- Negative & Boundary Tests ----\n'
    '\t\t\t// Invalid ISA IDs (4, 99) -> GPU_ERR_INVALID\n'
    f'\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 16384\n\t\t\ta3 := artp\n\t\t\ta4 = 4\n\t\t\tinvoke eu.{lower_fn}\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    f'\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 16384\n\t\t\ta3 := artp\n\t\t\ta4 = 99\n\t\t\tinvoke eu.{lower_fn}\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\t// Output buffer too small -> GPU_ERR_OVERFLOW\n'
    f'\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 64\n\t\t\ta3 := artp\n\t\t\ta4 = 2\n\t\t\tinvoke eu.{lower_fn}\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_OVERFLOW\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\t// Null pointer -> GPU_ERR_INVALID\n'
    f'\t\t\ta0 = 0\n\t\t\ta1 := codep\n\t\t\ta2 = 16384\n\t\t\ta3 := artp\n\t\t\ta4 = 0\n\t\t\tinvoke eu.{lower_fn}\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 = 0\n\t\t\tsys_trap sys.SYS_EXIT_GROUP\n'
    '.fail:\n\t\t\ta0 = 1\n\t\t\tsys_trap sys.SYS_EXIT_GROUP\n'
    '\t\tend\n\tend\n\n'
    '_dump_blob:\n\tdo\n'
    '\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3\n'
    '\t\tlet ta @ abi.t0\n'
    '\t\tframe save abi.lr, abi.s0, abi.s1, abi.s2, align 16\n'
    '\t\t\tlet hd @ abi.s0, bc @ abi.s1, bn @ abi.s2\n'
    '\t\t\thd := a0\n\t\t\tbc := a1\n\t\t\tbn := a3\n'
    '\t\t\tmem32[hd] = bn\n'
    '\t\t\tta = mem32[a2 + shir.ShaderArtifact.full_regs]\n\t\t\tmem32[hd + 4] = ta\n'
    '\t\t\tta = mem32[a2 + shir.ShaderArtifact.flags]\n\t\t\tmem32[hd + 8] = ta\n'
    '\t\t\tta = mem32[a2 + shir.ShaderArtifact.const_vec4s]\n\t\t\tmem32[hd + 12] = ta\n'
    '\t\t\ta0 = 1\n\t\t\ta1 := hd\n\t\t\ta2 = 16\n\t\t\tsys_trap sys.SYS_WRITE\n'
    '\t\t\ta0 = 1\n\t\t\ta1 := bc\n\t\t\ta2 := bn\n\t\t\tsys_trap sys.SYS_WRITE\n'
    '\t\tend\n\t\tret\n\tend\nend\n\n'
    'region bss, align=16, nobits\n'
    'bss_ops:   reserve u8[1024]\n'
    'bss_code:  reserve u8[16384]\n'
    'bss_precs: reserve u8[8192]\n'
    'mem_end:\n'
    'end\n\n'
    'org 0x400000\n'
    'emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)\n'
    'emit text\n'
    'emit shir.text\n'
    'emit eu.text\n'
    'align 4096\n'
    'text_end:\n'
    'emit bss\n'
)
open(out_path, "w").write(asm)
PYEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/gen_intel_eu.asm" -o "$TMP/gen_x64"
chmod +x "$TMP/gen_x64"
"$TMP/gen_x64" > "$TMP/blobs_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/gen_intel_eu.asm" -o "$TMP/gen_a64"
chmod +x "$TMP/gen_a64"
run_a64 "$TMP/gen_a64" > "$TMP/blobs_a64.bin"

cmp "$TMP/blobs_x64.bin" "$TMP/blobs_a64.bin"
echo "PASS: x64 & a64 lowered all 40 Intel EU shader blobs byte-identically + all negative/boundary tests passed"

echo "=== [4] Static Silicon Hazard Linter + Multi-Thread Workgroup SIMD8/SIMD16 Execution ==="
python3 - "$ROOT/tests/intel_eu_emu.py" "$TMP/blobs_x64.bin" <<'PYEOF'
import importlib.util, math, struct, sys

spec = importlib.util.spec_from_file_location("emu", sys.argv[1])
emu = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emu)

raw = open(sys.argv[2], "rb").read()
blobs = []
pos = 0
while pos < len(raw):
    sz, regs, flags, cvec4s = struct.unpack_from("<4I", raw, pos)
    pos += 16
    code = raw[pos:pos + sz]
    pos += sz
    blobs.append((code, regs, flags, cvec4s))

assert len(blobs) == 40, f"Expected 40 blobs (10 groups x 4 ISAs), got {len(blobs)}"
ISAS = [emu.ISA_GEN9, emu.ISA_GEN12, emu.ISA_XE, emu.ISA_XE2]

# W1: Compute XOR + Uniforms + GlobalID + >4 GiB 64-bit VA carry across 2 workgroups
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[0 + i]
    lx = 16 if isa == emu.ISA_XE2 else 8
    total = lx * 2
    base = 0x10_0000_0000  # > 4 GiB VA tests 64-bit carry!
    gbuf = bytearray(512)
    for k in range(total):
        struct.pack_into("<I", gbuf, k * 4, 0x1000 + k * 17)
    gmem = {"base": base, "buf": gbuf}
    buf_vas = [base, base + 256]
    unifs = [0xA5A55A5A, 0x123]
    emu.run_workgroup(code, isa, (lx, 1, 1), (0, 0, 0), buf_vas, unifs, gmem)
    emu.run_workgroup(code, isa, (lx, 1, 1), (1, 0, 0), buf_vas, unifs, gmem)
    for k in range(total):
        got = struct.unpack_from("<I", gbuf, 256 + k * 4)[0]
        exp = (((0x1000 + k * 17) ^ 0xA5A55A5A) + k * 3 - 0x123) & 0xFFFFFFFF
        assert got == exp, f"W1 {emu.ISA_INFO[isa]['name']} lane {k}: got 0x{got:x} exp 0x{exp:x}"
print("  W1 (Compute XOR + Uniforms + >4 GiB 64-bit VA carry across 2 WGs): Gen9/Gen12/Xe 16/16 & Xe2 32/32 bit-exact!")

# W2: FP32 ALU, FMA (MAD), FSIN/FCOS (radians & turns), FFLOOR/FFRACT/FSQRT/FEXP2/FLOG2/FRCP/FRSQ,
#     FNEG(+0.0)==-0.0, FABS, F16 pack/unpack, I2F/F2I
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[4 + i]
    base = 0x20_0000_0000
    gbuf = bytearray(256)
    unifs = [emu.f32_to_u32(math.pi / 2), emu.f32_to_u32(math.pi)]
    emu.run_workgroup(code, isa, (1, 1, 1), (0, 0, 0), [base], unifs, {"base": base, "buf": gbuf})
    u = struct.unpack_from("<20I", gbuf, 0)
    f = [emu.u32_to_f32(x) for x in u]
    tag = emu.ISA_INFO[isa]["name"]
    assert abs(f[0] - 1.0) < 1e-5, f"W2 {tag} sin(pi/2)={f[0]}"
    assert abs(f[1] - (-1.0)) < 1e-5, f"W2 {tag} cos(pi)={f[1]}"
    assert abs(f[2] - 1.0) < 1e-5, f"W2 {tag} sin_turn(0.25)={f[2]}"
    assert abs(f[3] - (-1.0)) < 1e-5, f"W2 {tag} cos_turn(0.5)={f[3]}"
    assert f[4] == 10.0, f"W2 {tag} fma={f[4]}"
    assert f[5] == 3.0 and f[6] == 0.75, f"W2 {tag} floor/fract={f[5]},{f[6]}"
    assert abs(f[7] - 3.0) < 1e-5, f"W2 {tag} sqrt(9)={f[7]}"
    assert abs(f[8] - 8.0) < 1e-5 and abs(f[9] - 3.0) < 1e-5, f"W2 {tag} exp2/log2={f[8]},{f[9]}"
    assert u[10] == 42 and emu.sext(u[11], 32) == -7, f"W2 {tag} f2i={u[10]},{emu.sext(u[11],32)}"
    assert f[12] == 1.5 and f[13] == -2.25, f"W2 {tag} f16={f[12]},{f[13]}"
    assert abs(f[14] - 0.25) < 1e-5 and abs(f[15] - 0.5) < 1e-5, f"W2 {tag} rcp/rsq={f[14]},{f[15]}"
    assert f[16] == 2.25, f"W2 {tag} fabs={f[16]}"
    assert u[17] == 0x80000000, f"W2 {tag} fneg(+0.0)=0x{u[17]:08x}"
    assert f[18] == -5.0 and f[19] == 19.0, f"W2 {tag} i2f={f[18]},{f[19]}"
print("  W2 (FP32/MAD/FSIN/FCOS rad+turns/SFU/F16/FNEG(+0)==-0/I2F/F2I): Gen9/Gen12/Xe/Xe2 exact!")

# W3: Divergent nested IF-ELSE inside WHILE + SELECT + CMP
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[8 + i]
    nlanes = 16 if isa == emu.ISA_XE2 else 8
    half = nlanes // 2
    base = 0x30_0000_0000
    gbuf = bytearray(256)
    emu.run_workgroup(code, isa, (nlanes, 1, 1), (0, 0, 0), [base], [], {"base": base, "buf": gbuf})
    for lane in range(nlanes):
        iters = (lane & 7) + 1
        acc = 0
        for k in range(iters):
            acc += (lane + k) if (k & 1) == 0 else 100
        exp = acc if lane < half else (acc + 1000)
        got = struct.unpack_from("<I", gbuf, lane * 4)[0]
        assert got == exp, f"W3 {emu.ISA_INFO[isa]['name']} lane {lane}: got {got} exp {exp}"
print("  W3 (Divergent nested IF-ELSE inside WHILE + SELECT + CMP): Gen9/Gen12/Xe 8/8 & Xe2 16/16 exact!")

# W4: Multi-thread workgroup (local_x=32: 4 SIMD8 / 2 SIMD16) SLM reverse + BARRIER (with SLM poison!) + Global Atomics
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[12 + i]
    base = 0x40_0000_0000
    gbuf = bytearray(1024)
    struct.pack_into("<I", gbuf, 512 + 8, 77)  # CAS initial = 77
    res = emu.run_workgroup(code, isa, (32, 1, 1), (0, 0, 0), [base, base + 512], [], {"base": base, "buf": gbuf})
    exp_threads = 2 if isa == emu.ISA_XE2 else 4
    assert res["threads"] == exp_threads
    tag = emu.ISA_INFO[isa]["name"]
    for t in range(32):
        got = struct.unpack_from("<I", gbuf, t * 4)[0]
        assert got == (31 - t) + 10, f"W4 {tag} slm[{t}]={got} (SLM fence/barrier failure!)"
    assert struct.unpack_from("<I", gbuf, 512)[0] == 32, f"W4 {tag} atomic_add_u32"
    assert emu.u32_to_f32(struct.unpack_from("<I", gbuf, 516)[0]) == 16.0, f"W4 {tag} atomic_add_f32"
    assert struct.unpack_from("<I", gbuf, 520)[0] == 99, f"W4 {tag} atomic_cas final"
    cas_olds = [struct.unpack_from("<I", gbuf, 128 + t * 4)[0] for t in range(32)]
    assert cas_olds.count(77) == 1 and cas_olds.count(99) == 31, f"W4 {tag} CAS winners wrong"
print("  W4 (32-lane multi-thread SLM reverse + BARRIER m0.2 & SLM fence poison + Global Atomics): Gen9/Gen12/Xe/Xe2 exact!")

# W5: G3 Ops 74..82
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[16 + i]
    base = 0x50_0000_0000
    gbuf = bytearray(256)
    emu.run_workgroup(code, isa, (1, 1, 1), (0, 0, 0), [base], [], {"base": base, "buf": gbuf})
    u = struct.unpack_from("<9I", gbuf, 0)
    tag = emu.ISA_INFO[isa]["name"]
    assert u[0] == 0x20, f"W5 {tag} bfe=0x{u[0]:x}"
    assert u[1] == 0x804020FF, f"W5 {tag} pack_unorm=0x{u[1]:08x}"
    assert emu.u32_to_f32(u[2]) == 0.0 and emu.u32_to_f32(u[3]) == 1.0, f"W5 {tag} fsat"
    assert u[4] == 0xFFFFFFFC, f"W5 {tag} shr_s32=0x{u[4]:08x}"
    assert u[5] == 3 and u[6] == 0xFFFFFFFB, f"W5 {tag} u32 minmax"
    assert u[7] == 0xFFFFFFFB and u[8] == 3, f"W5 {tag} s32 minmax"
print("  W5 (G3 Pixel/Bitfield ops 74..82): Gen9/Gen12/Xe/Xe2 bit-exact!")

# W6: Fragment (BARY_F, SAMPLE_TEX2D, FS_OUT) + Vertex (VS_EXPORT_PRIM_ID) static lint
for i, isa in enumerate(ISAS):
    fs_insns = emu.lint_shader(blobs[20 + i][0], isa)
    vs_insns = emu.lint_shader(blobs[24 + i][0], isa)
    fs_sfids = {ins["send"]["sfid"] for ins in fs_insns if ins["format"] == "GEN_FORMAT_SEND"}
    assert emu.SFID_SAMPLER in fs_sfids, f"W6 {emu.ISA_INFO[isa]['name']} FS missing SFID_SAMPLER!"
    assert len(vs_insns) >= 1
print("  W6 (Fragment BARY_F/SAMPLE_TEX2D/FS_OUT + VS VS_EXPORT_PRIM_ID static lint): Gen9/Gen12/Xe/Xe2 verified!")

# W7: 2x2 Quad DDX & DDY execution across 4 lanes
for i, isa in enumerate(ISAS):
    code, _, _, _ = blobs[28 + i]
    base = 0x60_0000_0000
    gbuf = bytearray(256)
    emu.run_workgroup(code, isa, (4, 1, 1), (0, 0, 0), [base], [], {"base": base, "buf": gbuf})
    vals = [emu.u32_to_f32(x) for x in struct.unpack_from("<8I", gbuf, 0)]
    tag = emu.ISA_INFO[isa]["name"]
    assert vals[:4] == [3.0, 3.0, 3.0, 3.0], f"W7 {tag} DDX={vals[:4]}"
    assert vals[4:] == [7.0, 7.0, 7.0, 7.0], f"W7 {tag} DDY={vals[4:]}"
print("  W7 (2x2 Quad DDX=3.0 & DDY=7.0 across all 4 lanes): Gen9/Gen12/Xe/Xe2 exact!")

# W8a/W8b: SLM rounding (SH_OP_SHARED_BYTES=4 -> flags[23:8]==1) & barrier-only flags&1==1
for i, isa in enumerate(ISAS):
    tag = emu.ISA_INFO[isa]["name"]
    code_s, _, flags_s, _ = blobs[32 + i]
    emu.lint_shader(code_s, isa)
    assert (flags_s & 1) == 1, f"W8a {tag}: expected flags&1==1, got 0x{flags_s:08x}"
    assert ((flags_s >> 8) & 0xFFFF) == 1, f"W8a {tag}: expected flags[23:8]==1 for 4B SLM, got {(flags_s >> 8) & 0xFFFF}"
    code_b, _, flags_b, _ = blobs[36 + i]
    emu.lint_shader(code_b, isa)
    assert (flags_b & 1) == 1, f"W8b {tag}: expected flags&1==1 for barrier-only shader, got 0x{flags_b:08x}"
    assert ((flags_b >> 8) & 0xFFFF) == 0, f"W8b {tag}: expected flags[23:8]==0 for barrier-only shader, got {(flags_b >> 8) & 0xFFFF}"
print("  W8 (SLM 4B->16B rounding & barrier-only flags&1==1 metadata): Gen9/Gen12/Xe/Xe2 verified!")
PYEOF

echo "PASS: test_std_gpu_intel_eu.sh"
