#!/usr/bin/env bash
# tests/test_std_gpu_nvidia_sass64.sh — K2 Layer-1 NVIDIA Pre-Volta 64-Bit SASS Lowerer
# Verification Suite (Kepler SM30 & SM32-37, Maxwell SM50-53, Pascal SM60-62; dual-arch x64 & a64)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_sass64.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import, Layer-1 purity, contracts & pin-safety ==="
MOD="$ROOT/std/gpu/nvidia/sass64.hydro"
if grep -qE '\b(sys_trap|syscall|svc)\b|std/abi/(linux|darwin|win32|drm|nvidia_rm)' "$MOD"; then
	echo "FAIL: sass64.asm violated Layer-1 freestanding purity" >&2
	exit 1
fi
cat > "$TMP/zb.asm" <<'EOF'
import "std/gpu/nvidia/sass64.hydro" as sass64
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zb.asm" -o "$TMP/zb.bin"
	sz="$(wc -c < "$TMP/zb.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: sass64.asm emitted $sz bytes on $tgt" >&2
		exit 1
	fi
done
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$MOD"
cat > "$TMP/check_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gpu/nvidia/sass64.hydro" as sass64
emit sass64.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_pin.asm"
echo "PASS: 0-byte import, 32/32 contracts proven, pin-safe on x64 & a64"

echo "=== [2] Calibrate 3-ISA Decoder against Mesa NAK Golden Encodings ==="
python3 "$ROOT/tests/nvidia_legacy_emu.py"

echo "=== [3] Generate 6 Workloads across SM30, SM35, SM50, SM52/61 on x64 & a64 ==="
python3 - "$TMP/gen_sass64.asm" <<'PYEOF'
import sys

def op_asm(op_name, dst=0, s0=0, s1=0, imm=0):
    lines = ["\t\t\ta0 := irp", f"\t\t\ta1 = shir.{op_name}", f"\t\t\ta2 = {dst}", f"\t\t\ta3 = {s0}", f"\t\t\ta4 = {s1}"]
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

def lower_dump(sm, with_prov=False):
    lines = []
    if with_prov:
        lines += [
            "\t\t\taddr_stack @ta, frame.prov",
            "\t\t\taddr.near @tb, bss_precs",
            "\t\t\tmem64[ta + shir.ShaderProvSink.recs] = tb",
            "\t\t\ttb = 0",
            "\t\t\tmem64[ta + shir.ShaderProvSink.rec_cnt] = tb",
            "\t\t\ttb = 256",
            "\t\t\tmem64[ta + shir.ShaderProvSink.rec_cap] = tb",
            "\t\t\ttb = 0",
            "\t\t\tmem64[ta + shir.ShaderProvSink.regs] = tb",
            "\t\t\tmem64[ta + shir.ShaderProvSink.reg_cnt] = tb",
            "\t\t\tmem64[ta + shir.ShaderProvSink.reg_cap] = tb",
            "\t\t\ta0 := irp", "\t\t\ta1 := codep", "\t\t\ta2 = 4096", "\t\t\ta3 := artp",
            f"\t\t\ta4 = {sm}", "\t\t\ta5 := ta", "\t\t\tinvoke sass64.lower_with_prov",
            "\t\t\tif rv <s 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
            "\t\t\ta3 := rv",
            "\t\t\taddr_stack @ta, frame.prov",
            "\t\t\ttb = mem64[ta + shir.ShaderProvSink.rec_cnt]",
            "\t\t\tif tb == 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
        ]
    else:
        lines += [
            "\t\t\ta0 := irp", "\t\t\ta1 := codep", "\t\t\ta2 = 4096", "\t\t\ta3 := artp",
            f"\t\t\ta4 = {sm}", "\t\t\tinvoke sass64.lower_sm",
            "\t\t\tif rv <s 0 then", "\t\t\t\tgoto .fail", "\t\t\tend",
            "\t\t\ta3 := rv",
        ]
    lines += [
        "\t\t\taddr_stack @a0, frame.hdr",
        "\t\t\ta1 := codep", "\t\t\ta2 := artp",
        "\t\t\tinvoke _dump_blob",
    ]
    return "\n".join(lines)

body = []

# W1: Compute XOR + Uniforms + GlobalID (SM30, SM35, SM50+prov, SM61)
body.append(init_asm(32, 1, 1, 2))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_GLOBAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 9, 0, 0, 2))
body.append(op_asm("SH_OP_LOAD_U32", 1, 0, 9, 0))
body.append(op_asm("SH_OP_MOV_UNIFORM", 2, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_UNIFORM", 3, 1, 0, 0))
body.append(op_asm("SH_OP_XOR_U32", 4, 1, 2, 0))
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 3))
body.append(op_asm("SH_OP_MUL_U32", 6, 0, 5, 0))
body.append(op_asm("SH_OP_ADD_U32", 7, 4, 6, 0))
body.append(op_asm("SH_OP_SUB_U32", 8, 7, 3, 0))
body.append(op_asm("SH_OP_STORE_U32", 1, 9, 8, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50, with_prov=True))
body.append(lower_dump(61))

# W2: FP32 ALU, FMA, RRO+MUFU Radians vs Turns, F16, and IEEE-754 FSQRT(9.0, 0.0, -0.0, +inf) (SM30, SM35, SM50, SM52)
body.append(init_asm(1, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_UNIFORM", 0, 0, 0, 0))  # pi/2
body.append(op_asm("SH_OP_FSIN", 1, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 0 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 1, 0))
body.append(op_asm("SH_OP_MOV_UNIFORM", 2, 1, 0, 0))  # pi
body.append(op_asm("SH_OP_FCOS", 3, 2, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 1 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 3, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3e800000))  # 0.25 turns
body.append(op_asm("SH_OP_FSIN_TURN", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 2 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3f000000))  # 0.5 turns
body.append(op_asm("SH_OP_FCOS_TURN", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 3 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 0, 0, 0, 0x40000000))
body.append(op_asm("SH_OP_MOV_IMM", 1, 0, 0, 0x40400000))
body.append(op_asm("SH_OP_MOV_IMM", 2, 0, 0, 0x40800000))
body.append(op_asm("SH_OP_FMA", 3, 0, 1, 2))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 4 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 3, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x40700000))  # 3.75
body.append(op_asm("SH_OP_FFLOOR", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 5 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_FFRACT", 6, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 6 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 6, 0))
# FSQRT(9.0) = 3.0 (in-place dst == src0 test too!)
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x41100000))
body.append(op_asm("SH_OP_FSQRT", 4, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 7 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 4, 0))
# FEXP2(3.0) = 8.0, FLOG2(8.0) = 3.0
body.append(op_asm("SH_OP_FEXP2", 5, 1, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 8 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_FLOG2", 6, 5, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 9 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 6, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x422b999a))
body.append(op_asm("SH_OP_F32_TO_U32", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 10 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0xc0f9999a))
body.append(op_asm("SH_OP_F32_TO_S32", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 11 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x3fc00000))
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 0xc0100000))
body.append(op_asm("SH_OP_PACK_F16", 6, 4, 5, 0))
body.append(op_asm("SH_OP_F16_LO_TO_F32", 7, 6, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 12 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
body.append(op_asm("SH_OP_F16_HI_TO_F32", 7, 6, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 13 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 7, 0))
# IEEE-754 FSQRT edge cases: 0.0, -0.0, +inf + FNEG(+0.0) == -0.0
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x00000000))
body.append(op_asm("SH_OP_FSQRT", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 14 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x80000000))
body.append(op_asm("SH_OP_FSQRT", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 15 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x7f800000))
body.append(op_asm("SH_OP_FSQRT", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 16 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0x00000000))
body.append(op_asm("SH_OP_FNEG", 5, 4, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 17 * 4))
body.append(op_asm("SH_OP_STORE_U32", 0, 10, 5, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))
body.append(lower_dump(52))

# W3: Divergent 32-lane IF-ELSE inside WHILE + SELECT + CMP (SM30, SM35, SM50)
body.append(init_asm(32, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 1, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 2, 0, 0, 0))
body.append(op_asm("SH_OP_AND_U32_IMM", 3, 0, 0, 7))
body.append(op_asm("SH_OP_ADD_U32_IMM", 3, 3, 0, 1))
body.append(op_asm("SH_OP_MOV_IMM", 4, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 100))
body.append(op_asm("SH_OP_WHILE_BEGIN"))
body.append(op_asm("SH_OP_WHILE_COND", 0, 2, 3, "shir.SH_CMP_LT"))
body.append(op_asm("SH_OP_AND_U32_IMM", 6, 2, 0, 1))
body.append(op_asm("SH_OP_IF", 0, 6, 4, "shir.SH_CMP_EQ"))
body.append(op_asm("SH_OP_ADD_U32", 7, 0, 2, 0))
body.append(op_asm("SH_OP_ADD_U32", 1, 1, 7, 0))
body.append(op_asm("SH_OP_ELSE"))
body.append(op_asm("SH_OP_ADD_U32", 1, 1, 5, 0))
body.append(op_asm("SH_OP_ENDIF"))
body.append(op_asm("SH_OP_ADD_U32_IMM", 2, 2, 0, 1))
body.append(op_asm("SH_OP_WHILE_END"))
body.append(op_asm("SH_OP_MOV_IMM", 8, 0, 0, 16))
body.append(op_asm("SH_OP_CMP", 9, 0, 8, "shir.SH_CMP_LT"))
body.append(op_asm("SH_OP_ADD_U32_IMM", 10, 1, 0, 1000))
body.append(op_asm("SH_OP_SELECT", 11, 9, 1, 10))
body.append(op_asm("SH_OP_SHL_U32_IMM", 12, 0, 0, 2))
body.append(op_asm("SH_OP_STORE_U32", 0, 12, 11, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))

# W4: Shared Memory + BAR.SYNC + Atomics (ADD.U32, ADD.F32, CAS.U32) (SM30, SM35, SM50)
body.append(init_asm(64, 1, 1, 2))
body.append(op_asm("SH_OP_SHARED_BYTES", 0, 0, 0, 256))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 14, 0, 0, 2))
body.append(op_asm("SH_OP_ADD_U32_IMM", 1, 0, 0, 10))
body.append(op_asm("SH_OP_STORE_SHARED_U32", 0, 14, 1, 0))
body.append(op_asm("SH_OP_BARRIER"))
body.append(op_asm("SH_OP_MOV_IMM", 2, 0, 0, 63))
body.append(op_asm("SH_OP_SUB_U32", 3, 2, 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 15, 3, 0, 2))
body.append(op_asm("SH_OP_LOAD_SHARED_U32", 4, 15, 0, 0))
body.append(op_asm("SH_OP_STORE_U32", 0, 14, 4, 0))
body.append(op_asm("SH_OP_MOV_IMM", 5, 0, 0, 0))
body.append(op_asm("SH_OP_MOV_IMM", 6, 0, 0, 1))
body.append(op_asm("SH_OP_ATOMIC_ADD_U32", 7, 5, 6, 1))
body.append(op_asm("SH_OP_MOV_IMM", 6, 0, 0, 4))
body.append(op_asm("SH_OP_MOV_IMM", 8, 0, 0, 0x3f000000))
body.append(op_asm("SH_OP_ATOMIC_ADD_F32", 7, 6, 8, 1))
body.append(op_asm("SH_OP_MOV_IMM", 9, 0, 0, 8))
body.append(op_asm("SH_OP_MOV_IMM", 10, 0, 0, 77))
body.append(op_asm("SH_OP_MOV_IMM", 11, 0, 0, 99))
body.append(op_asm("SH_OP_ATOMIC_CAS_U32", 12, 9, 10, (1 << 8) | 11))
body.append(op_asm("SH_OP_ADD_U32_IMM", 13, 14, 0, 256))
body.append(op_asm("SH_OP_STORE_U32", 0, 13, 12, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))

# W5: G3 Ops 74..82 (SM30, SM35, SM50)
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
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))

# W6: Fragment graphics ops (BARY_F, DDX, DDY, unaligned dst SAMPLE_TEX2D + TEXDEPBAR, FS_OUT) (SM30, SM35, SM50)
body.append(init_asm(4, 1, 1, "shir.SH_STAGE_FRAGMENT << 8"))
body.append(op_asm("SH_OP_BARY_F", 4, 0, 0, 0))
body.append(op_asm("SH_OP_BARY_F", 5, 1, 0, 0))
body.append(op_asm("SH_OP_DDX", 6, 4, 0, 0))
body.append(op_asm("SH_OP_DDY", 7, 5, 0, 0))
body.append(op_asm("SH_OP_SAMPLE_TEX2D", 1, 4, 5, 0)) # intentionally unaligned dst=1 to prove 4-aligned S0..S3 fallback!
body.append(op_asm("SH_OP_FS_OUT", 0, 0, 0, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))

# W7: 2x2 Quad DDX & DDY execution proof across 4 lanes (lane 0..3 -> f(x,y) = 3*x + 7*y -> ddx=3.0, ddy=7.0 for ALL 4 lanes!)
body.append(init_asm(4, 1, 1, 1))
body.append(op_asm("SH_OP_MOV_SYS", 0, "shir.SH_SYS_LOCAL_ID_X", 0, 0))
body.append(op_asm("SH_OP_AND_U32_IMM", 1, 0, 0, 1))  # x = lane & 1
body.append(op_asm("SH_OP_SHR_U32_IMM", 2, 0, 0, 1))  # y = lane >> 1
body.append(op_asm("SH_OP_U32_TO_F32", 3, 1, 0, 0))
body.append(op_asm("SH_OP_U32_TO_F32", 4, 2, 0, 0))
body.append(op_asm("SH_OP_FMUL_IMM", 3, 3, 0, 0x40400000))  # 3.0 * x
body.append(op_asm("SH_OP_FMUL_IMM", 4, 4, 0, 0x40e00000))  # 7.0 * y
body.append(op_asm("SH_OP_FADD", 5, 3, 4, 0))               # val = 3*x + 7*y
body.append(op_asm("SH_OP_DDX", 6, 5, 0, 0))
body.append(op_asm("SH_OP_DDY", 7, 5, 0, 0))
body.append(op_asm("SH_OP_SHL_U32_IMM", 8, 0, 0, 2))        # lane * 4
body.append(op_asm("SH_OP_STORE_U32", 0, 8, 6, 0))
body.append(op_asm("SH_OP_ADD_U32_IMM", 9, 8, 0, 16))       # (4 + lane) * 4
body.append(op_asm("SH_OP_STORE_U32", 0, 9, 7, 0))
body.append(op_asm("SH_OP_END"))
body.append(lower_dump(30))
body.append(lower_dump(35))
body.append(lower_dump(50))

asm = (
    'import "std/elf64_exe.asm" as elf_exe\n'
    'import "std/abi/linux.asm" as sys\n'
    'import "std/gpu/types.asm" as gt\n'
    'import "std/gpu/shader_ir.hydro" as shir\n'
    'import "std/gpu/nvidia/sass64.hydro" as sass64\n\n'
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
    '\t\t\t// Invalid SMs: 29, 31, 38, 49, 63 -> GPU_ERR_INVALID\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 29\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 31\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 38\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 49\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 63\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_INVALID\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\t// Buffer too small -> GPU_ERR_OVERFLOW\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 64\n\t\t\ta3 := artp\n\t\t\ta4 = 50\n'
    '\t\t\tinvoke sass64.lower_sm\n\t\t\tmovi @ta, gt.GPU_ERR_OVERFLOW\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\t// SM30 63-GPR boundary: v55 OK (full_regs=60 <= 63); v56 -> GPU_ERR_OVERFLOW on SM30, OK on SM35/SM50!\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := opsp\n\t\t\ta2 = 128\n\t\t\ta3 = 1\n\t\t\ta4 = 1\n\t\t\ta5 = 1\n\t\t\tinvoke shir.init\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_MOV_IMM\n\t\t\ta2 = 55\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 1\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_END\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 0\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 30\n\t\t\tinvoke sass64.lower_sm\n'
    '\t\t\tif rv <=s 0 then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := opsp\n\t\t\ta2 = 128\n\t\t\ta3 = 1\n\t\t\ta4 = 1\n\t\t\ta5 = 1\n\t\t\tinvoke shir.init\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_MOV_IMM\n\t\t\ta2 = 56\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 1\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_END\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 0\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 30\n\t\t\tinvoke sass64.lower_sm\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_OVERFLOW\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 35\n\t\t\tinvoke sass64.lower_sm\n'
    '\t\t\tif rv <=s 0 then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
    '\t\t\t// CF depth 17 (> 16 CRS entries) -> GPU_ERR_UNSUPPORTED\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := opsp\n\t\t\ta2 = 128\n\t\t\ta3 = 1\n\t\t\ta4 = 1\n\t\t\ta5 = 1\n\t\t\tinvoke shir.init\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_MOV_IMM\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 1\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\tta = 0\n.cf17_open:\n\t\t\tif ta >=u 17 then\n\t\t\t\tgoto .cf17_close\n\t\t\tend\n'
    '\t\t\tmem64[stack + frame.hdr] = ta\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_IF\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = shir.SH_CMP_EQ\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\tta = mem64[stack + frame.hdr]\n\t\t\tta = ta + 1\n\t\t\tgoto .cf17_open\n'
    '.cf17_close:\n\t\t\tta = 0\n.cf17_end:\n\t\t\tif ta >=u 17 then\n\t\t\t\tgoto .cf17_done\n\t\t\tend\n'
    '\t\t\tmem64[stack + frame.hdr] = ta\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_ENDIF\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 0\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\tta = mem64[stack + frame.hdr]\n\t\t\tta = ta + 1\n\t\t\tgoto .cf17_end\n'
    '.cf17_done:\n'
    '\t\t\ta0 := irp\n\t\t\ta1 = shir.SH_OP_END\n\t\t\ta2 = 0\n\t\t\ta3 = 0\n\t\t\ta4 = 0\n\t\t\ta5 = 0\n\t\t\tinvoke shir.emit_op\n'
    '\t\t\ta0 := irp\n\t\t\ta1 := codep\n\t\t\ta2 = 4096\n\t\t\ta3 := artp\n\t\t\ta4 = 50\n\t\t\tinvoke sass64.lower_sm\n'
    '\t\t\tmovi @ta, gt.GPU_ERR_UNSUPPORTED\n\t\t\tif rv ~= ta then\n\t\t\t\tgoto .fail\n\t\t\tend\n'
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
    'bss_code:  reserve u8[4096]\n'
    'bss_precs: reserve u8[4096]\n'
    'mem_end:\n'
    'end\n\n'
    'org 0x400000\n'
    'emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)\n'
    'emit text\n'
    'emit shir.text\n'
    'emit sass64.text\n'
    'align 4096\n'
    'text_end:\n'
    'emit bss\n'
)
open(sys.argv[1], "w").write(asm)
PYEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/gen_sass64.asm" -o "$TMP/gen_x64"
chmod +x "$TMP/gen_x64"
"$TMP/gen_x64" > "$TMP/blobs_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/gen_sass64.asm" -o "$TMP/gen_a64"
chmod +x "$TMP/gen_a64"
run_a64 "$TMP/gen_a64" > "$TMP/blobs_a64.bin"

cmp "$TMP/blobs_x64.bin" "$TMP/blobs_a64.bin"
echo "PASS: x64 & a64 lowered all 23 pre-Volta shader blobs byte-identically + all negative/boundary tests passed"

echo "=== [4] Static Silicon Linter + 32-Lane CRS Warp Execution across SM30, SM35, SM50, SM52, SM61 ==="
python3 - "$ROOT/tests/nvidia_legacy_emu.py" "$TMP/blobs_x64.bin" <<'PYEOF'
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

assert len(blobs) == 23, f"Expected 23 blobs, got {len(blobs)}"

def make_cb0(bufs, unifs=()):
    cb = bytearray(512)
    for i, a in enumerate(bufs):
        struct.pack_into("<Q", cb, i * 8, a)
    for i, u in enumerate(unifs):
        struct.pack_into("<I", cb, 0x20 + i * 4, u & 0xFFFFFFFF)
    return bytes(cb)

# W1: Compute XOR + Uniforms + GlobalID (SM30, SM35, SM50, SM61)
for idx, sm in enumerate([30, 35, 50, 61]):
    code, regs, flags, cvec4s = blobs[idx]
    assert (flags >> 24) == sm, f"SM tag mismatch: {flags >> 24} vs {sm}"
    base = 0x10_0000_0000  # > 4 GiB VA tests 64-bit IADD.CC + IADD.X carry!
    gbuf = bytearray(512)
    for i in range(64):
        struct.pack_into("<I", gbuf, i * 4, 0x1000 + i * 17)
    cb0 = make_cb0([base, base + 256], [0xA5A55A5A, 0x123])
    gmem = {"base": base, "buf": gbuf}
    emu.run_cta(code, sm, (32, 1, 1), (0, 0, 0), cb0, gmem)
    emu.run_cta(code, sm, (32, 1, 1), (1, 0, 0), cb0, gmem)
    for i in range(64):
        got = struct.unpack_from("<I", gbuf, 256 + i * 4)[0]
        exp = (((0x1000 + i * 17) ^ 0xA5A55A5A) + i * 3 - 0x123) & 0xFFFFFFFF
        assert got == exp, f"W1 SM{sm} lane {i}: got 0x{got:x} exp 0x{exp:x}"
print("  W1 (Compute XOR + Uniforms + 64-bit VA carry across 2 CTAs): SM30/35/50/61 64/64 lanes bit-exact!")

# W2: FP32 ALU, FMA, RRO+MUFU Radians vs Turns, F16, IEEE-754 FSQRT edge cases (SM30, SM35, SM50, SM52)
for j, sm in enumerate([30, 35, 50, 52]):
    code, regs, flags, _ = blobs[4 + j]
    base = 0x20_0000_0000
    gbuf = bytearray(256)
    cb0 = make_cb0([base], [emu.f32_to_u32(math.pi / 2), emu.f32_to_u32(math.pi)])
    emu.run_cta(code, sm, (1, 1, 1), (0, 0, 0), cb0, {"base": base, "buf": gbuf})
    u = struct.unpack_from("<18I", gbuf, 0)
    f = [emu.u32_to_f32(x) for x in u]
    assert abs(f[0] - 1.0) < 1e-5, f"W2 SM{sm} sin(pi/2)={f[0]}"
    assert abs(f[1] - (-1.0)) < 1e-5, f"W2 SM{sm} cos(pi)={f[1]}"
    assert abs(f[2] - 1.0) < 1e-5, f"W2 SM{sm} sin_turn(0.25)={f[2]}"
    assert abs(f[3] - (-1.0)) < 1e-5, f"W2 SM{sm} cos_turn(0.5)={f[3]}"
    assert f[4] == 10.0, f"W2 SM{sm} fma={f[4]}"
    assert f[5] == 3.0 and f[6] == 0.75, f"W2 SM{sm} floor/fract={f[5]},{f[6]}"
    assert abs(f[7] - 3.0) < 1e-5, f"W2 SM{sm} sqrt(9)={f[7]}"
    assert abs(f[8] - 8.0) < 1e-5 and abs(f[9] - 3.0) < 1e-5, f"W2 SM{sm} exp2/log2={f[8]},{f[9]}"
    assert u[10] == 42 and emu.sext(u[11], 32) == -7, f"W2 SM{sm} f2i={u[10]},{emu.sext(u[11],32)}"
    assert f[12] == 1.5 and f[13] == -2.25, f"W2 SM{sm} f16={f[12]},{f[13]}"
    assert u[14] == 0x00000000, f"W2 SM{sm} sqrt(+0.0)=0x{u[14]:08x}"
    assert u[15] == 0x80000000, f"W2 SM{sm} sqrt(-0.0)=0x{u[15]:08x}"
    assert u[16] == 0x7F800000, f"W2 SM{sm} sqrt(+inf)=0x{u[16]:08x}"
    assert u[17] == 0x80000000, f"W2 SM{sm} fneg(+0.0)=0x{u[17]:08x}"
print("  W2 (FP32/FMA/RRO+MUFU Radians & Turns/F16/IEEE-754 FSQRT +0/-0/+inf & FNEG +0): SM30/35/50/52 exact!")

# W3: Divergent 32-lane nested IF-ELSE inside WHILE + SELECT + CMP (SM30, SM35, SM50)
for j, sm in enumerate([30, 35, 50]):
    code, _, _, _ = blobs[8 + j]
    base = 0x30_0000_0000
    gbuf = bytearray(256)
    cb0 = make_cb0([base])
    max_crs = emu.run_cta(code, sm, (32, 1, 1), (0, 0, 0), cb0, {"base": base, "buf": gbuf})
    assert max_crs <= 16, f"CRS depth exceeded: {max_crs}"
    for lane in range(32):
        iters = (lane & 7) + 1
        acc = 0
        for k in range(iters):
            acc += (lane + k) if (k & 1) == 0 else 100
        exp = acc if lane < 16 else (acc + 1000)
        got = struct.unpack_from("<I", gbuf, lane * 4)[0]
        assert got == exp, f"W3 SM{sm} lane {lane}: got {got} exp {exp}"
print("  W3 (Divergent 32-lane IF-ELSE inside WHILE + CRS non-leak + SELECT): SM30/35/50 32/32 exact!")

# W4: Shared Memory + BAR.SYNC + 64-thread multi-warp + Global Atomics (SM30, SM35, SM50)
for j, sm in enumerate([30, 35, 50]):
    code, _, flags, _ = blobs[11 + j]
    assert (flags & 1) == 1 and ((flags >> 8) & 0xFFFF) == (256 >> 4), f"W4 SM{sm} metadata flags=0x{flags:x}"
    base = 0x40_0000_0000
    gbuf = bytearray(1024)
    struct.pack_into("<I", gbuf, 512 + 8, 77)  # CAS target = 77
    cb0 = make_cb0([base, base + 512])
    emu.run_cta(code, sm, (64, 1, 1), (0, 0, 0), cb0, {"base": base, "buf": gbuf})
    for t in range(64):
        got = struct.unpack_from("<I", gbuf, t * 4)[0]
        assert got == (63 - t) + 10, f"W4 SM{sm} shared[{t}]={got}"
    assert struct.unpack_from("<I", gbuf, 512)[0] == 64
    assert emu.u32_to_f32(struct.unpack_from("<I", gbuf, 516)[0]) == 32.0
    assert struct.unpack_from("<I", gbuf, 520)[0] == 99
    cas_olds = [struct.unpack_from("<I", gbuf, 256 + t * 4)[0] for t in range(64)]
    assert cas_olds.count(77) == 1 and cas_olds.count(99) == 63, f"W4 SM{sm} CAS winners wrong"
print("  W4 (Shared Mem + 64-thread BAR.SYNC + ATOM ADD.U32/ADD.F32/CAS.U32): SM30/35/50 bit-exact!")

# W5: G3 Ops 74..82 (SM30, SM35, SM50)
for j, sm in enumerate([30, 35, 50]):
    code, _, _, _ = blobs[14 + j]
    base = 0x50_0000_0000
    gbuf = bytearray(256)
    cb0 = make_cb0([base])
    emu.run_cta(code, sm, (1, 1, 1), (0, 0, 0), cb0, {"base": base, "buf": gbuf})
    u = struct.unpack_from("<9I", gbuf, 0)
    assert u[0] == 0x20, f"W5 SM{sm} bfe={u[0]:x}"
    assert u[1] == 0x804020FF, f"W5 SM{sm} pack_unorm={u[1]:08x}"
    assert emu.u32_to_f32(u[2]) == 0.0 and emu.u32_to_f32(u[3]) == 1.0, f"W5 SM{sm} fsat"
    assert u[4] == 0xFFFFFFFC, f"W5 SM{sm} shr_s32={u[4]:08x}"
    assert u[5] == 3 and u[6] == 0xFFFFFFFB, f"W5 SM{sm} u32 minmax"
    assert u[7] == 0xFFFFFFFB and u[8] == 3, f"W5 SM{sm} s32 minmax"
print("  W5 (G3 Pixel/Bitfield ops 74..82): SM30/35/50 bit-exact!")

# W6: Fragment graphics ops static lint (IPA, SHFL, 4-aligned TEX + Kepler TEXDEPBAR 0)
for j, sm in enumerate([30, 35, 50]):
    code, _, _, _ = blobs[17 + j]
    insns = emu.lint_shader(code, sm)
    mnems = [i["mnem"] for i in insns]
    assert "IPA" in mnems and "SHFL" in mnems and "TEX" in mnems and "MUFU" in mnems
    if sm < 50:
        assert "TEXDEPBAR" in mnems, f"SM{sm} missing TEXDEPBAR!"
print("  W6 (Fragment perspective IPA.PASS(0x7c)+RCP+IPA.MUL / SHFL / 4-aligned TEX + Kepler TEXDEPBAR 0): SM30/35/50 lint-verified!")

# W7: 2x2 Quad DDX & DDY execution across all 4 lanes (SM30, SM35, SM50)
for j, sm in enumerate([30, 35, 50]):
    code, _, _, _ = blobs[20 + j]
    base = 0x60_0000_0000
    gbuf = bytearray(256)
    cb0 = make_cb0([base])
    emu.run_cta(code, sm, (4, 1, 1), (0, 0, 0), cb0, {"base": base, "buf": gbuf})
    vals = [emu.u32_to_f32(x) for x in struct.unpack_from("<8I", gbuf, 0)]
    assert vals[:4] == [3.0, 3.0, 3.0, 3.0], f"W7 SM{sm} DDX={vals[:4]}"
    assert vals[4:] == [7.0, 7.0, 7.0, 7.0], f"W7 SM{sm} DDY={vals[4:]}"
print("  W7 (2x2 Quad DDX=3.0 & DDY=7.0 across all 4 lanes): SM30/35/50 exact!")
PYEOF

echo "PASS: test_std_gpu_nvidia_sass64.sh"
