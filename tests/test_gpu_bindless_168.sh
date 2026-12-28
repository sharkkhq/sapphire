#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/gpu_bindless_168.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Pin-Safe Contract Proofs (ShaderIr2 + 5 Bindless Backends) ==="
cat > "$TMP/chk_v2.asm" << 'EOF'
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/spirv_v2.hydro" as spv2
import "std/gpu/apple/msl_v2.hydro" as msl2
import "std/gpu/amd/rdna_v2.hydro" as rdna2
import "std/gpu/adreno/ir3_v2.hydro" as ir3_2
import "std/gpu/intel/eu_v2.hydro" as eu2

pin rt @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28
emit shir.text
emit spv2.text
emit msl2.text
emit rdna2.text
emit ir3_2.text
emit eu2.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts "$TMP/chk_v2.asm" >/dev/null \
		|| { echo "FAIL: ShaderIr2 contracts failed on $abi"; exit 1; }
done
echo "  PASS: ShaderIr2 + SPIR-V 1.5 + MSL 3.1 + RDNA + Adreno ir3 + Intel Xe 100% PROVEN across all 6 ABIs"

echo "=== 2. Dual-Arch Runtime Lowering (>256 vregs, >32 CF depth, Bindless, BDA, NonUniform, Spilling) ==="
cat > "$TMP/rt_v2.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/spirv_v2.hydro" as spv2
import "std/gpu/apple/msl_v2.hydro" as msl2
import "std/gpu/amd/rdna_v2.hydro" as rdna2
import "std/gpu/adreno/ir3_v2.hydro" as ir3_2
import "std/gpu/intel/eu_v2.hydro" as eu2

org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)

// Helper: emit_op(a0=ir2, a1=op, a2=dst, a3=src0) with imm32=0, src1=0, flags=0
push_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame save abi.lr, locals(op: shir.ShaderIrOp2), align 16
			addr_stack @t0, frame.op
			mem16[t0 + shir.ShaderIrOp2.op] = a1:32
			a1 = 0
			mem16[t0 + shir.ShaderIrOp2.flags] = a1:32
			mem32[t0 + shir.ShaderIrOp2.dst] = a2:32
			mem32[t0 + shir.ShaderIrOp2.src0] = a3:32
			mem32[t0 + shir.ShaderIrOp2.src1] = a1:32
			mem32[t0 + shir.ShaderIrOp2.imm32] = a1:32
			a1 := t0
			invoke shir.emit_v2
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ir2: shir.ShaderIr2, op: shir.ShaderIrOp2, desc: shir.ShaderLowerDesc, art: shir.ShaderArtifact), align 16
			addr_stack @a0, frame.ir2
			addr.near @a1, ops_buf
			movi @a2, 512
			a3 = shir.SH_STAGE_COMPUTE
			invoke shir.init_v2

			// Emit 34 simultaneously live vregs (v270..v303, exceeding v1 128-vreg cap AND Adreno 28-GPR cap!)
			sv0 = 270
			while sv0 <u 304 do
				addr_stack @a1, frame.op
				t0 = shir.SH_OP_MOV_IMM
				mem16[a1 + shir.ShaderIrOp2.op] = t0:32
				t0 = 0
				mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
				mem32[a1 + shir.ShaderIrOp2.dst] = sv0:32
				mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
				mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
				mem32[a1 + shir.ShaderIrOp2.imm32] = sv0:32
				addr_stack @a0, frame.ir2
				invoke shir.emit_v2
				sv0 += 1
			end

			// Push constant load + NonUniform bindless load/store + BDA load/store + Sample bindless
			addr_stack @a1, frame.op
			t0 = shir.SH_OP_LOAD_PC_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = 0
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 304
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 8
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			addr_stack @a1, frame.op
			t0 = shir.SH_OP_LOAD_BINDLESS_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = shir.SH_FLG_NONUNIFORM
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 305
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 270
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			t0 = 304
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			addr_stack @a1, frame.op
			t0 = shir.SH_OP_LOAD_BDA_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = 0
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 306
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 271
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			t0 = 272
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			// Reduce all 34 live vregs so they stay live across the whole body (forces spilling on Adreno!)
			sv0 = 270
			while sv0 <u 304 do
				addr_stack @a1, frame.op
				t0 = shir.SH_OP_ADD_U32
				mem16[a1 + shir.ShaderIrOp2.op] = t0:32
				t0 = 0
				mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
				t0 = 305
				mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
				mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
				mem32[a1 + shir.ShaderIrOp2.src1] = sv0:32
				t0 = 0
				mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
				addr_stack @a0, frame.ir2
				invoke shir.emit_v2
				sv0 += 1
			end

			addr_stack @a1, frame.op
			t0 = shir.SH_OP_STORE_BINDLESS_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = shir.SH_FLG_NONUNIFORM
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 305
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 270
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			t0 = 304
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			addr_stack @a1, frame.op
			t0 = shir.SH_OP_STORE_BDA_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = 0
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 306
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 271
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			t0 = 272
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			// 40-deep nested IF (exceeds v1 SH_CF_MAX_DEPTH = 32!)
			sv0 = 0
			while sv0 <u 40 do
				addr_stack @a0, frame.ir2
				a1 = shir.SH_OP_IF
				a2 = 0
				a3 = 270
				invoke push_op
				sv0 += 1
			end
			sv0 = 0
			while sv0 <u 40 do
				addr_stack @a0, frame.ir2
				a1 = shir.SH_OP_ENDIF
				a2 = 0
				a3 = 0
				invoke push_op
				sv0 += 1
			end

			addr_stack @a0, frame.ir2
			a1 = shir.SH_OP_END
			a2 = 0
			a3 = 0
			invoke push_op

			// Populate ShaderLowerDesc
			addr_stack @sv1, frame.desc
			addr_stack @t0, frame.ir2
			mem64[sv1 + shir.ShaderLowerDesc.ir_ptr] = t0
			addr.near @t0, out_buf
			mem64[sv1 + shir.ShaderLowerDesc.out_buf] = t0
			movi @t0, 65536
			mem64[sv1 + shir.ShaderLowerDesc.out_cap] = t0
			addr.near @t0, scratch_buf
			mem64[sv1 + shir.ShaderLowerDesc.scratch] = t0
			movi @t0, 65536
			mem64[sv1 + shir.ShaderLowerDesc.scratch_bytes] = t0
			addr_stack @t0, frame.art
			mem64[sv1 + shir.ShaderLowerDesc.artifact] = t0

			// 1. SPIR-V 1.5 bindless -> write to stdout for spirv-val!
			a0 := sv1
			invoke spv2.lower_v2
			if r0 <=s 0 then
				a0 = 1
				invoke osproc.exit
			end
			a2 := r0
			a0 = 1
			addr.near @a1, out_buf
			invoke osio.write_all

			// 2. Apple MSL 3.1 bindless
			a0 := sv1
			invoke msl2.lower_v2
			if r0 <=s 0 then
				a0 = 2
				invoke osproc.exit
			end

			// 3. AMD RDNA2/3 bindless + NONUNIFORM waterfall
			a0 := sv1
			invoke rdna2.lower_v2
			if r0 <=s 0 then
				a0 = 3
				invoke osproc.exit
			end

			// 4. Adreno ir3 bindless + register spilling (34 live > 28 GPRs)
			a0 := sv1
			invoke ir3_2.lower_v2
			if r0 <=s 0 then
				a0 = 4
				invoke osproc.exit
			end
			t0:32 = mem32[stack + frame.ir2 + shir.ShaderIr2.spill_bytes]
			if t0:32 == 0 then
				a0 = 5
				invoke osproc.exit
			end

			// 5. Intel Xe bindless
			a0 := sv1
			invoke eu2.lower_v2
			if r0 <=s 0 then
				a0 = 6
				invoke osproc.exit
			end

			a0 = 42
			invoke osproc.exit
		end
	end

emit shir.text
emit spv2.text
emit msl2.text
emit rdna2.text
emit ir3_2.text
emit eu2.text
emit osproc.text
emit osio.text
align 4096
text_end:
align 8
ops_buf:     fill 512 * 20, 0
out_buf:     fill 65536, 0
scratch_buf: fill 65536, 0
file_end:
EOF

"$KY" build --target sysv_x64 "$TMP/rt_v2.asm" -o "$TMP/rt_x64"
"$KY" build --target aapcs64 "$TMP/rt_v2.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_x64" "$TMP/rt_a64"
set +e
run_x64 "$TMP/rt_x64" > "$TMP/out_x64.spv"; rc_x64=$?
run_a64 "$TMP/rt_a64" > "$TMP/out_a64.spv"; rc_a64=$?
set -e
if [ "$rc_x64" -ne 42 ] || [ "$rc_a64" -ne 42 ]; then
	echo "FAIL: ShaderIr2 dual-arch runtime failed (x64=$rc_x64, a64=$rc_a64)"
	exit 1
fi
cmp "$TMP/out_x64.spv" "$TMP/out_a64.spv" || { echo "FAIL: x64 vs a64 SPIR-V 1.5 mismatch"; exit 1; }
echo "  PASS: All 5 bindless backends (SPIR-V 1.5, MSL 3.1, RDNA, Adreno ir3 w/ spilling, Intel Xe) PASS on x64 & a64 (byte-identical)"

if command -v spirv-val >/dev/null 2>&1; then
	spirv-val --target-env vulkan1.2 "$TMP/out_x64.spv"
	echo "  PASS: spirv-val --target-env vulkan1.2 validated emitted SPIR-V 1.5 bindless + BDA + NonUniform + 40-deep CF"
fi
echo "=== ALL ISSUE #168 UNBOUNDED BINDLESS SHADERIR2 TESTS PASSED ==="
