#!/usr/bin/env bash
# tests/test_std_gpu_nvidia_sass.sh — M2 Layer-1 NVIDIA SM70-SM89 SASS Lowerer,
# Independent Decoder, Static Hazard Linter & 32-Lane Independent Warp Execution Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_sass.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import, Layer-1 purity, contracts & pin-safety ==="
if grep -qE '\b(sys_trap|syscall|svc)\b|std/abi/(linux|darwin|win32|drm|nvidia_rm)' "$ROOT/std/gpu/nvidia/sass.hydro"; then
	echo "FAIL: std/gpu/nvidia/sass.hydro violated Layer-1 freestanding purity" >&2
	exit 1
fi
cat > "$TMP/zb.asm" <<'EOF'
import "std/gpu/nvidia/sass.hydro" as sass
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zb.asm" -o "$TMP/zb.bin"
	sz="$(wc -c < "$TMP/zb.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: sass.asm emitted $sz bytes on $tgt" >&2
		exit 1
	fi
done
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/gpu/nvidia/sass.hydro"
cat > "$TMP/pin_check.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gpu/nvidia/sass.hydro" as sass
emit sass.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_check.asm"
echo "PASS: 0-byte import, 11/11 contracts proven, pin-safe on x64 & a64"

echo "=== [2] Calibrate Python SASS decoder & 32-lane warp emulator on real nvcc SM70 binary ==="
NV_HELLO="${NV_HELLO:-/tmp/opencode/nvdriver/src/nvidia/src/compute/native_hello_sm70.bin}"
if [ -f "$NV_HELLO" ]; then
	python3 "$ROOT/tests/nvidia_sass_emu.py" --calibrate "$NV_HELLO"
else
	echo "SKIP: $NV_HELLO not present (calibration skipped)"
fi

echo "=== [3] Dual-arch x64 + a64 lowering of 6 comprehensive shader workloads + negative tests ==="
cat > "$TMP/gen_shaders.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/gpu/types.asm" as gt
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/nvidia/sass.hydro" as sass

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let rv @ abi.ret0, ta @ abi.t0, tb @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(ir: u8[40], art: u8[32], hdr: u8[16], prov: u8[48]), align 16
			let irp @ abi.s0, opsp @ abi.s1, codep @ abi.s2, artp @ abi.s3
			addr_stack @irp, frame.ir
			addr.near @opsp, bss_ops
			addr.near @codep, bss_code
			addr_stack @artp, frame.art

			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 32
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = 2
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_MOV_SYS
			a2 = 0
			a3 = shir.SH_SYS_GLOBAL_ID_X
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SHL_U32_IMM
			a2 = 9
			a3 = 0
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_LOAD_U32
			a2 = 1
			a3 = 0
			a4 = 9
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_UNIFORM
			a2 = 2
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_UNIFORM
			a2 = 3
			a3 = 1
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_XOR_U32
			a2 = 4
			a3 = 1
			a4 = 2
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 5
			a3 = 0
			a4 = 0
			a5 = 3
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MUL_U32
			a2 = 6
			a3 = 0
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32
			a2 = 7
			a3 = 4
			a4 = 6
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SUB_U32
			a2 = 8
			a3 = 7
			a4 = 3
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 1
			a3 = 9
			a4 = 8
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 70
			invoke sass.lower_sm
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 75
			invoke sass.lower_sm
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			addr_stack @ta, frame.prov
			addr.near @tb, bss_precs
			mem64[ta + shir.ShaderProvSink.recs] = tb
			tb = 0
			mem64[ta + shir.ShaderProvSink.rec_cnt] = tb
			tb = 128
			mem64[ta + shir.ShaderProvSink.rec_cap] = tb
			tb = 0
			mem64[ta + shir.ShaderProvSink.regs] = tb
			mem64[ta + shir.ShaderProvSink.reg_cnt] = tb
			mem64[ta + shir.ShaderProvSink.reg_cap] = tb
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 80
			a5 := ta
			invoke sass.lower_with_prov
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @ta, frame.prov
			tb = mem64[ta + shir.ShaderProvSink.rec_cnt]
			if tb == 0 then
				goto .fail
			end
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = 1
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_MOV_UNIFORM
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FSIN
			a2 = 1
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 1
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_UNIFORM
			a2 = 2
			a3 = 1
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FCOS
			a2 = 3
			a3 = 2
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 4
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 3
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x3e800000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FSIN_TURN
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 8
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x3f000000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FCOS_TURN
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 12
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 0
			a3 = 0
			a4 = 0
			movi @a5, 0x40000000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 1
			a3 = 0
			a4 = 0
			movi @a5, 0x40400000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 2
			a3 = 0
			a4 = 0
			movi @a5, 0x40800000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FMA
			a2 = 3
			a3 = 0
			a4 = 1
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 16
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 3
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x40700000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FFLOOR
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 20
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FFRACT
			a2 = 6
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 24
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 6
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x41100000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FSQRT
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 28
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FEXP2
			a2 = 5
			a3 = 1
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 32
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FLOG2
			a2 = 6
			a3 = 5
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 36
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 6
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x422b999a
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_F32_TO_U32
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 40
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0xc0f9999a
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_F32_TO_S32
			a2 = 5
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 44
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			movi @a5, 0x3fc00000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 5
			a3 = 0
			a4 = 0
			movi @a5, 0xc0100000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_PACK_F16
			a2 = 6
			a3 = 4
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_F16_LO_TO_F32
			a2 = 7
			a3 = 6
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 48
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 7
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_F16_HI_TO_F32
			a2 = 7
			a3 = 6
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 52
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 10
			a4 = 7
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			invoke sass.lower
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 32
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = 1
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_MOV_SYS
			a2 = 0
			a3 = shir.SH_SYS_LOCAL_ID_X
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 1
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 2
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_AND_U32_IMM
			a2 = 3
			a3 = 0
			a4 = 0
			a5 = 7
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 3
			a3 = 3
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 4
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 5
			a3 = 0
			a4 = 0
			a5 = 100
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_WHILE_BEGIN
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_WHILE_COND
			a2 = 0
			a3 = 2
			a4 = 3
			a5 = shir.SH_CMP_LT
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_AND_U32_IMM
			a2 = 6
			a3 = 2
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_IF
			a2 = 0
			a3 = 6
			a4 = 4
			a5 = shir.SH_CMP_EQ
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32
			a2 = 7
			a3 = 0
			a4 = 2
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32
			a2 = 1
			a3 = 1
			a4 = 7
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ELSE
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32
			a2 = 1
			a3 = 1
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ENDIF
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 2
			a3 = 2
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_WHILE_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 8
			a3 = 0
			a4 = 0
			a5 = 16
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_CMP
			a2 = 9
			a3 = 0
			a4 = 8
			a5 = shir.SH_CMP_LT
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 10
			a3 = 1
			a4 = 0
			a5 = 1000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SELECT
			a2 = 11
			a3 = 9
			a4 = 1
			a5 = 10
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SHL_U32_IMM
			a2 = 12
			a3 = 0
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 12
			a4 = 11
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			invoke sass.lower
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 64
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = 2
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_SHARED_BYTES
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 256
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_SYS
			a2 = 0
			a3 = shir.SH_SYS_LOCAL_ID_X
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SHL_U32_IMM
			a2 = 14
			a3 = 0
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 1
			a3 = 0
			a4 = 0
			a5 = 10
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_SHARED_U32
			a2 = 0
			a3 = 14
			a4 = 1
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_BARRIER
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 2
			a3 = 0
			a4 = 0
			a5 = 63
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SUB_U32
			a2 = 3
			a3 = 2
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SHL_U32_IMM
			a2 = 15
			a3 = 3
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_LOAD_SHARED_U32
			a2 = 4
			a3 = 15
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 14
			a4 = 4
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 5
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 6
			a3 = 0
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ATOMIC_ADD_U32
			a2 = 7
			a3 = 5
			a4 = 6
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 6
			a3 = 0
			a4 = 0
			a5 = 4
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 8
			a3 = 0
			a4 = 0
			movi @a5, 0x3f000000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ATOMIC_ADD_F32
			a2 = 7
			a3 = 6
			a4 = 8
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 9
			a3 = 0
			a4 = 0
			a5 = 8
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 10
			a3 = 0
			a4 = 0
			a5 = 77
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 11
			a3 = 0
			a4 = 0
			a5 = 99
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ATOMIC_CAS_U32
			a2 = 12
			a3 = 9
			a4 = 10
			a5 = 267
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_ADD_U32_IMM
			a2 = 13
			a3 = 14
			a4 = 0
			a5 = 256
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 13
			a4 = 12
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			invoke sass.lower
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = 1
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 0
			a3 = 0
			a4 = 0
			movi @a5, 0x804020ff
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_BFE_U32
			a2 = 1
			a3 = 0
			a4 = 0
			a5 = 2056
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 1
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_UNPACK_UNORM4X8_F32
			a2 = 2
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_UNPACK_UNORM4X8_F32
			a2 = 3
			a3 = 0
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_UNPACK_UNORM4X8_F32
			a2 = 4
			a3 = 0
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_UNPACK_UNORM4X8_F32
			a2 = 5
			a3 = 0
			a4 = 0
			a5 = 3
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_PACK_UNORM4X8_F32
			a2 = 6
			a3 = 2
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 4
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 6
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 7
			a3 = 0
			a4 = 0
			movi @a5, 0xbf000000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FSAT
			a2 = 8
			a3 = 7
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 8
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 8
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 7
			a3 = 0
			a4 = 0
			movi @a5, 0x40200000
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FSAT
			a2 = 8
			a3 = 7
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 12
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 8
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 9
			a3 = 0
			a4 = 0
			movi @a5, 0xfffffff0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SHR_S32_IMM
			a2 = 10
			a3 = 9
			a4 = 0
			a5 = 2
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 16
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 10
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 11
			a3 = 0
			a4 = 0
			movi @a5, 0xfffffffb
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 12
			a3 = 0
			a4 = 0
			a5 = 3
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MIN_U32
			a2 = 13
			a3 = 11
			a4 = 12
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 20
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 13
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MAX_U32
			a2 = 13
			a3 = 11
			a4 = 12
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 24
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 13
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MIN_S32
			a2 = 13
			a3 = 11
			a4 = 12
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 28
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 13
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MAX_S32
			a2 = 13
			a3 = 11
			a4 = 12
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 20
			a3 = 0
			a4 = 0
			a5 = 32
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_STORE_U32
			a2 = 0
			a3 = 20
			a4 = 13
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 70
			invoke sass.lower_sm
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 80
			invoke sass.lower_sm
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			ta = shir.SH_STAGE_FRAGMENT << 8
			mem32[irp + shir.ShaderIr.num_bufs] = ta
			a0 := irp
			a1 = shir.SH_OP_BARY_F
			a2 = 4
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_BARY_F
			a2 = 5
			a3 = 1
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_DDX
			a2 = 6
			a3 = 4
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_DDY
			a2 = 7
			a3 = 5
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_SAMPLE_TEX2D
			a2 = 0
			a3 = 4
			a4 = 5
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_FS_OUT
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			invoke sass.lower
			if rv <s 0 then
				goto .fail
			end
			a3 := rv
			addr_stack @a0, frame.hdr
			a1 := codep
			a2 := artp
			invoke _dump_blob

			// Negative / Boundary Tests
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 69
			invoke sass.lower_sm
			movi @ta, gt.GPU_ERR_INVALID
			if rv ~= ta then
				goto .fail
			end
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 90
			invoke sass.lower_sm
			movi @ta, gt.GPU_ERR_INVALID
			if rv ~= ta then
				goto .fail
			end
			a0 := irp
			a1 := codep
			a2 = 16
			a3 := artp
			a4 = 80
			invoke sass.lower_sm
			movi @ta, gt.GPU_ERR_OVERFLOW
			if rv ~= ta then
				goto .fail
			end
			// CF depth 17 (> 16 convergence barriers) -> GPU_ERR_UNSUPPORTED
			a0 := irp
			a1 := opsp
			a2 = 128
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			a0 := irp
			a1 = shir.SH_OP_MOV_IMM
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 1
			invoke shir.emit_op
			ta = 0
.cf17_open:
			if ta >=u 17 then
				goto .cf17_close
			end
			mem64[stack + frame.hdr] = ta
			a0 := irp
			a1 = shir.SH_OP_IF
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = shir.SH_CMP_EQ
			invoke shir.emit_op
			ta = mem64[stack + frame.hdr]
			ta = ta + 1
			goto .cf17_open
.cf17_close:
			ta = 0
.cf17_end:
			if ta >=u 17 then
				goto .cf17_done
			end
			mem64[stack + frame.hdr] = ta
			a0 := irp
			a1 = shir.SH_OP_ENDIF
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			ta = mem64[stack + frame.hdr]
			ta = ta + 1
			goto .cf17_end
.cf17_done:
			a0 := irp
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			a4 = 0
			a5 = 0
			invoke shir.emit_op
			a0 := irp
			a1 := codep
			a2 = 4096
			a3 := artp
			a4 = 80
			invoke sass.lower_sm
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end
			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end

_dump_blob:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let ta @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let hd @ abi.s0, bc @ abi.s1, bn @ abi.s2
			hd := a0
			bc := a1
			bn := a3
			mem32[hd] = bn
			ta = mem32[a2 + shir.ShaderArtifact.full_regs]
			mem32[hd + 4] = ta
			ta = mem32[a2 + shir.ShaderArtifact.flags]
			mem32[hd + 8] = ta
			ta = mem32[a2 + shir.ShaderArtifact.const_vec4s]
			mem32[hd + 12] = ta
			a0 = 1
			a1 := hd
			a2 = 16
			sys_trap sys.SYS_WRITE
			a0 = 1
			a1 := bc
			a2 := bn
			sys_trap sys.SYS_WRITE
		end
		ret
	end
end

region bss, align=16, nobits
bss_ops:   reserve u8[1024]
bss_code:  reserve u8[4096]
bss_precs: reserve u8[2048]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit shir.text
emit sass.text
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/gen_shaders.asm" -o "$TMP/gen_x64"
chmod +x "$TMP/gen_x64"
"$TMP/gen_x64" > "$TMP/blobs_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/gen_shaders.asm" -o "$TMP/gen_a64"
chmod +x "$TMP/gen_a64"
run_a64 "$TMP/gen_a64" > "$TMP/blobs_a64.bin"

cmp "$TMP/blobs_x64.bin" "$TMP/blobs_a64.bin"
echo "PASS: x64 & a64 lowered all 8 NVIDIA SASS shader blobs byte-identically ($(wc -c < "$TMP/blobs_x64.bin") bytes)"

echo "=== [4] Static SASS decode, hazard lint & 32-lane independent warp execution proof ==="
python3 - "$ROOT/tests/nvidia_sass_emu.py" "$TMP/blobs_x64.bin" <<'EOF'
import importlib.util, math, struct, sys

spec = importlib.util.spec_from_file_location("emu", sys.argv[1])
emu = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emu)

raw = open(sys.argv[2], "rb").read()
pos = 0
blobs = []
while pos < len(raw):
    sz, full_regs, flags, cvec4s = struct.unpack_from("<4I", raw, pos)
    pos += 16
    code = raw[pos:pos + sz]
    pos += sz
    blobs.append((code, full_regs, flags, cvec4s))

assert len(blobs) == 9, f"Expected 9 shader blobs, got {len(blobs)}"

def make_cb0(bufs, unifs=()):
    cb0 = bytearray(512)
    for i, va in enumerate(bufs):
        struct.pack_into("<Q", cb0, i * 8, va)
    for i, uv in enumerate(unifs):
        struct.pack_into("<I", cb0, 0x20 + i * 4, emu.u32(uv))
    return cb0

# 1. Workload 1 across SM70, SM75, SM80
for idx, sm in [(0, 70), (1, 75), (2, 80)]:
    code, regs, flags, cvec4s = blobs[idx]
    assert regs >= 8 and cvec4s == 32
    emu.lint_shader(code, sm=sm, strict_sapphire=True)
    mem = {}
    in_va, out_va = 0x10000, 0x20000
    u0, u1 = 0xA5A55A5A, 17
    for i in range(64):
        mem[in_va + i * 4] = emu.u32(i * 0x13579BDF + 7)
    w = emu.WarpEmulator(code, sm=sm, cb0=make_cb0([in_va, out_va], [u0, u1]), mem=mem)
    w.run_grid(grid=(2, 1, 1), block=(32, 1, 1))
    for i in range(64):
        exp = emu.u32((mem[in_va + i * 4] ^ u0) + i * 3 - u1)
        got = w.read_mem32(out_va + i * 4)
        assert got == exp, f"W1 SM{sm} lane {i}: got 0x{got:08x} exp 0x{exp:08x}"
print("  W1 (Compute XOR/Uniforms/GlobalID on SM70, SM75, SM80): 64/64 lanes bit-exact x3!")

# 2. Workload 2: FP32, FMA, Transcendentals, Turns vs Radians, F16
code, regs, _, _ = blobs[3]
emu.lint_shader(code, sm=80, strict_sapphire=True)
out_va = 0x30000
pi_2 = emu.u32_from_f32(math.pi / 2.0)
w = emu.WarpEmulator(code, sm=80, cb0=make_cb0([out_va], [pi_2, 0]))
w.run_grid(grid=(1, 1, 1), block=(1, 1, 1))
def f_at(i): return emu.f32_from_u32(w.read_mem32(out_va + i * 4))
assert abs(f_at(0) - 1.0) < 1e-5, f"fsin(pi/2)={f_at(0)}"
assert abs(f_at(1) - 1.0) < 1e-5, f"fcos(0)={f_at(1)}"
assert abs(f_at(2) - 1.0) < 1e-5, f"fsin_turn(0.25)={f_at(2)}"
assert abs(f_at(3) - (-1.0)) < 1e-5, f"fcos_turn(0.5)={f_at(3)}"
assert f_at(4) == 10.0, f"fma={f_at(4)}"
assert f_at(5) == 3.0, f"ffloor={f_at(5)}"
assert f_at(6) == 0.75, f"ffract={f_at(6)}"
assert abs(f_at(7) - 3.0) < 1e-5, f"fsqrt={f_at(7)}"
assert abs(f_at(8) - 8.0) < 1e-5, f"fexp2={f_at(8)}"
assert abs(f_at(9) - 3.0) < 1e-5, f"flog2={f_at(9)}"
assert w.read_mem32(out_va + 10 * 4) == 42
assert emu.s32(w.read_mem32(out_va + 11 * 4)) == -7
assert f_at(12) == 1.5, f"f16_lo={f_at(12)}"
assert f_at(13) == -2.25, f"f16_hi={f_at(13)}"
print("  W2 (FP32/FMA/Trig turns+radians/SFU/Casts/F16): 14/14 checks bit-exact!")

# 3. Workload 3: Divergent 32-lane IF-ELSE inside WHILE + SELECT + CMP
code, _, _, _ = blobs[4]
emu.lint_shader(code, sm=80, strict_sapphire=True)
out_va = 0x40000
w = emu.WarpEmulator(code, sm=80, cb0=make_cb0([out_va]))
w.run_grid(grid=(1, 1, 1), block=(32, 1, 1))
for tid in range(32):
    acc = 0
    lim = (tid & 7) + 1
    for i in range(lim):
        acc += (tid + i) if (i & 1) == 0 else 100
    exp = acc if tid < 16 else acc + 1000
    got = w.read_mem32(out_va + tid * 4)
    assert got == exp, f"W3 lane {tid}: got {got} exp {exp}"
print("  W3 (Divergent 32-lane nested IF-ELSE inside WHILE + SELECT/CMP): 32/32 lanes converged, 0 deadlocks!")

# 4. Workload 4: Shared Memory + BAR.SYNC + Atomics (ADD.U32, ADD.F32, CAS.U32)
code, _, flags, _ = blobs[5]
assert (flags & 1) == 1, "used_barrier flag must be set"
assert ((flags >> 8) << 4) == 256, "shared_bytes must be 256"
emu.lint_shader(code, sm=80, strict_sapphire=True)
out_va, atom_va = 0x50000, 0x60000
mem = {atom_va: 0, atom_va + 4: 0, atom_va + 8: 77}
w = emu.WarpEmulator(code, sm=80, cb0=make_cb0([out_va, atom_va]), mem=mem, shared_bytes=256)
w.run_grid(grid=(1, 1, 1), block=(64, 1, 1))
for tid in range(64):
    assert w.read_mem32(out_va + tid * 4) == (63 - tid) + 10
assert w.read_mem32(atom_va) == 64
assert abs(emu.f32_from_u32(w.read_mem32(atom_va + 4)) - 32.0) < 1e-5
assert w.read_mem32(atom_va + 8) == 99
cas_olds = [w.read_mem32(out_va + (64 + t) * 4) for t in range(64)]
assert cas_olds.count(77) == 1 and cas_olds.count(99) == 63
print("  W4 (Shared Mem + BAR.SYNC + ATOMG U32/F32/CAS): 64/64 lanes & atomics bit-exact!")

# 5. Workload 5: G3 Ops 74..82 on SM70 (ISETP+SEL) AND SM80 (IMNMX)
for idx, sm in [(6, 70), (7, 80)]:
    code, _, _, _ = blobs[idx]
    insns = emu.lint_shader(code, sm=sm, strict_sapphire=True)
    has_imnmx = any(ins["mnem"] == "IMNMX" for ins in insns)
    if sm == 70:
        assert not has_imnmx, "SM70 must not emit IMNMX"
    else:
        assert has_imnmx, "SM80 should emit IMNMX"
    out_va = 0x70000
    w = emu.WarpEmulator(code, sm=sm, cb0=make_cb0([out_va]))
    w.run_grid(grid=(1, 1, 1), block=(1, 1, 1))
    assert w.read_mem32(out_va + 0 * 4) == 0x20, f"BFE got 0x{w.read_mem32(out_va):x}"
    assert w.read_mem32(out_va + 1 * 4) == 0x804020FF, f"UNORM4X8 roundtrip got 0x{w.read_mem32(out_va + 4):x}"
    assert emu.f32_from_u32(w.read_mem32(out_va + 2 * 4)) == 0.0
    assert emu.f32_from_u32(w.read_mem32(out_va + 3 * 4)) == 1.0
    assert emu.s32(w.read_mem32(out_va + 4 * 4)) == -4, f"SHR_S32 got {emu.s32(w.read_mem32(out_va + 16))}"
    assert w.read_mem32(out_va + 5 * 4) == 3, "MIN_U32(-5, 3) == 3"
    assert w.read_mem32(out_va + 6 * 4) == 0xFFFFFFFB, "MAX_U32(-5, 3) == -5u"
    assert emu.s32(w.read_mem32(out_va + 7 * 4)) == -5, "MIN_S32(-5, 3) == -5"
    assert emu.s32(w.read_mem32(out_va + 8 * 4)) == 3, "MAX_S32(-5, 3) == 3"
print("  W5 (G3 Ops 74..82 on SM70 fallback & SM80 IMNMX): 9/9 checks bit-exact x2!")

# 6. Workload 6: Fragment graphics ops (IPA, SHFL.BFLY DDX/DDY, TEX.B, FS_OUT -> R0..R3)
code, regs, _, _ = blobs[8]
insns = emu.lint_shader(code, sm=80, strict_sapphire=True)
mnems = [ins["mnem"] for ins in insns]
assert "IPA" in mnems and "SHFL" in mnems and "TEX.B" in mnems
print(f"  W6 (Fragment IPA/SHFL/TEX.B/FS_OUT): decoded {len(insns)} insns, 0 hazards!")
EOF

echo "PASS: test_std_gpu_nvidia_sass.sh"
