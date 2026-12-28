#!/usr/bin/env bash
# tests/test_std_jit.sh — Dual-Arch verification of std/jit/{codebuf,x64,a64}.asm (Milestone U2, Unit 1)
#   - 0-byte import across all 6 ABIs for all 3 modules
#   - Standalone contract, std-pin, pin-safe, lint & fmt checks across all 6 ABIs (0 findings)
#   - Dual-arch (sysv_x64 + aapcs64) live execution via std/alloc/jit_slab.asm:
#     * HOT/COLD split function f(x) with cross-section patches (REL32 on x64, B19+B26 on AArch64)
#     * Floating-point hypot g(a, b) = sqrt(a*a + b*b) via SSE2 (x64) and scalar FP (AArch64)
#     * Stack frame + memory addressing (RSP/RBP SIB/disp on x64, STP/LDP/STR/LDR on AArch64)
#     * Negative bounds: buffer overflow, hot+cold merge overflow, patch overflow, misaligned/OOR B19/B26
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_jit.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_jit.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (all 6 ABIs, all 3 modules) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/jit/codebuf.hydro" as cb
import "std/jit/x64.hydro" as x64
import "std/jit/a64.hydro" as a64
EOF
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Standalone Check (--check-unemitted --std-pin --pin-safe --lint --fmt, all 6 ABIs) ==="
for mod in std/jit/codebuf.hydro std/jit/x64.hydro std/jit/a64.hydro; do
	out=$("$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$mod" 2>&1)
	for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
		summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
			$0 == t { in_t = 1; next }
			/^# target: / { in_t = 0 }
			in_t && /^# check summary:/ { print }
		')
		if ! printf '%s\n' "$summary" | grep -q '0 violated, 0 unproven, 0 findings'; then
			echo "FAIL [$mod][$tgt]: $summary"
			printf '%s\n' "$out"
			exit 1
		fi
	done
	echo "PASS [$mod]: 0 violated, 0 unproven, 0 findings across all 6 ABIs."
done

echo "=== 3. Dual-Arch Live Execution Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/vm.asm" as osvm
import "std/mem.hydro" as mem
import "std/alloc/jit_slab.asm" as jslab
import "std/jit/codebuf.hydro" as cb
import "std/jit/x64.hydro" as x64
import "std/jit/a64.hydro" as a64

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

contract emit_fn_hot_cold
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract emit_fn_hypot
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract emit_fn_stack
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

if_arch x86_64
emit_fn_hot_cold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let buf_p @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, epi @ abi.s3, cold_o @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf_p = a0

			// cmp rdi, 100
			a0 := buf_p
			a1 = x64.Reg.RDI
			a2 = 100
			invoke x64.cmp_ri64

			// jge cold_entry
			a0 := buf_p
			a1 = x64.CC_GE
			invoke x64.jcc_rel32_stub
			p1 = res

			// HOT: mov eax, 3; imul rax, rdi; add rax, 7
			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = 3
			invoke x64.mov_ri32

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Reg.RDI
			invoke x64.imul_rr64

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = 7
			invoke x64.add_ri64

			// Shared epilogue: ret
			a0 := buf_p
			invoke cb.pos
			epi = res

			a0 := buf_p
			invoke x64.ret_op

			// COLD: mov rax, rdi; sub rax, 50; jmp epilogue
			a0 := buf_p
			invoke cb.cold_enter
			cold_o = res

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Reg.RDI
			invoke x64.mov_rr64

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = 50
			invoke x64.sub_ri64

			a0 := buf_p
			invoke x64.jmp_rel32_stub
			p2 = res

			a0 := buf_p
			invoke cb.cold_leave

			a0 := buf_p
			a1 = cb.PATCH_HOT_TO_COLD_REL32
			a2 = p1
			a3 = cold_o
			invoke cb.add_patch

			a0 := buf_p
			a1 = cb.PATCH_COLD_TO_HOT_REL32
			a2 = p2
			a3 = epi
			invoke cb.add_patch
		end
		ret
	end

emit_fn_hypot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let buf_p @ abi.s0

		frame save abi.lr, abi.s0, align 16
			buf_p = a0

			a0 := buf_p
			a1 = x64.Xmm.XMM0
			a2 = x64.Reg.RDI
			invoke x64.movq_xmm_r64

			a0 := buf_p
			a1 = x64.Xmm.XMM1
			a2 = x64.Reg.RSI
			invoke x64.movq_xmm_r64

			a0 := buf_p
			a1 = x64.Xmm.XMM0
			a2 = x64.Xmm.XMM0
			invoke x64.mulsd

			a0 := buf_p
			a1 = x64.Xmm.XMM1
			a2 = x64.Xmm.XMM1
			invoke x64.mulsd

			a0 := buf_p
			a1 = x64.Xmm.XMM0
			a2 = x64.Xmm.XMM1
			invoke x64.addsd

			a0 := buf_p
			a1 = x64.Xmm.XMM0
			a2 = x64.Xmm.XMM0
			invoke x64.sqrtsd

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Xmm.XMM0
			invoke x64.movq_r64_xmm

			a0 := buf_p
			invoke x64.ret_op
		end
		ret
	end

emit_fn_stack:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let buf_p @ abi.s0

		frame save abi.lr, abi.s0, align 16
			buf_p = a0

			a0 := buf_p
			a1 = x64.Reg.RBP
			invoke x64.push_r64

			a0 := buf_p
			a1 = x64.Reg.RBP
			a2 = x64.Reg.RSP
			invoke x64.mov_rr64

			a0 := buf_p
			a1 = x64.Reg.RSP
			a2 = 16
			invoke x64.sub_ri64

			// [rsp + 0] = rdi (tests SIB with RSP + disp=0)
			a0 := buf_p
			a1 = x64.Reg.RSP
			a2 = 0
			a3 = x64.Reg.RDI
			invoke x64.mov_mr64

			// [rbp - 8] = rsi (tests RBP + disp8)
			a0 := buf_p
			a1 = x64.Reg.RBP
			a2 = -8
			a3 = x64.Reg.RSI
			invoke x64.mov_mr64

			// rax = [rsp + 0]
			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Reg.RSP
			a3 = 0
			invoke x64.mov_rm64

			// rcx = [rbp - 8]
			a0 := buf_p
			a1 = x64.Reg.RCX
			a2 = x64.Reg.RBP
			a3 = -8
			invoke x64.mov_rm64

			// rax += rcx; rcx <<= 1; rax += rcx
			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Reg.RCX
			invoke x64.add_rr64

			a0 := buf_p
			a1 = x64.Reg.RCX
			a2 = 1
			invoke x64.shl_ri64

			a0 := buf_p
			a1 = x64.Reg.RAX
			a2 = x64.Reg.RCX
			invoke x64.add_rr64

			a0 := buf_p
			a1 = x64.Reg.RSP
			a2 = 16
			invoke x64.add_ri64

			a0 := buf_p
			a1 = x64.Reg.RBP
			invoke x64.pop_r64

			a0 := buf_p
			invoke x64.ret_op
		end
		ret
	end

elseif_arch aarch64
emit_fn_hot_cold:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let buf_p @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, epi @ abi.s3, cold_o @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf_p = a0

			// cmp x0, #100
			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = 100
			invoke a64.cmp_imm

			// b.ge cold_entry
			a0 := buf_p
			a1 = a64.Cc.GE
			invoke a64.bcond_stub
			p1 = res

			// HOT: movz x1, #3; mul x0, x0, x1; add x0, x0, #7
			a0 := buf_p
			a1 = a64.Reg.X1
			a2 = 3
			a3 = 0
			invoke a64.movz

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.X0
			a3 = a64.Reg.X1
			invoke a64.mul_rr

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.X0
			a3 = 7
			invoke a64.add_imm

			// Shared epilogue: ret
			a0 := buf_p
			invoke cb.pos
			epi = res

			a0 := buf_p
			invoke a64.ret_op

			// COLD: sub x0, x0, #50; b epilogue
			a0 := buf_p
			invoke cb.cold_enter
			cold_o = res

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.X0
			a3 = 50
			invoke a64.sub_imm

			a0 := buf_p
			invoke a64.b_stub
			p2 = res

			a0 := buf_p
			invoke cb.cold_leave

			// Record cross-section patches (B19 hot->cold, B26 cold->hot)
			a0 := buf_p
			a1 = cb.PATCH_HOT_TO_COLD_B19
			a2 = p1
			a3 = cold_o
			invoke cb.add_patch

			a0 := buf_p
			a1 = cb.PATCH_COLD_TO_HOT_B26
			a2 = p2
			a3 = epi
			invoke cb.add_patch
		end
		ret
	end

emit_fn_hypot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let buf_p @ abi.s0

		frame save abi.lr, abi.s0, align 16
			buf_p = a0

			a0 := buf_p
			a1 = a64.FReg.D0
			a2 = a64.Reg.X0
			invoke a64.fmov_d_x

			a0 := buf_p
			a1 = a64.FReg.D1
			a2 = a64.Reg.X1
			invoke a64.fmov_d_x

			a0 := buf_p
			a1 = a64.FReg.D0
			a2 = a64.FReg.D0
			a3 = a64.FReg.D0
			invoke a64.fmul_d

			a0 := buf_p
			a1 = a64.FReg.D1
			a2 = a64.FReg.D1
			a3 = a64.FReg.D1
			invoke a64.fmul_d

			a0 := buf_p
			a1 = a64.FReg.D0
			a2 = a64.FReg.D0
			a3 = a64.FReg.D1
			invoke a64.fadd_d

			a0 := buf_p
			a1 = a64.FReg.D0
			a2 = a64.FReg.D0
			invoke a64.fsqrt_d

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.FReg.D0
			invoke a64.fmov_x_d

			a0 := buf_p
			invoke a64.ret_op
		end
		ret
	end

emit_fn_stack:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let buf_p @ abi.s0

		frame save abi.lr, abi.s0, align 16
			buf_p = a0

			a0 := buf_p
			a1 = a64.Reg.X29
			a2 = a64.Reg.X30
			a3 = -16
			invoke a64.stp_pre

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.SP
			a3 = 0
			invoke a64.str64

			a0 := buf_p
			a1 = a64.Reg.X2
			a2 = a64.Reg.SP
			a3 = 0
			invoke a64.ldr64

			a0 := buf_p
			a1 = a64.Reg.X3
			a2 = a64.Reg.X1
			a3 = 1
			invoke a64.lsl_imm

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.X2
			a3 = a64.Reg.X1
			invoke a64.add_rr

			a0 := buf_p
			a1 = a64.Reg.X0
			a2 = a64.Reg.X0
			a3 = a64.Reg.X3
			invoke a64.add_rr

			a0 := buf_p
			a1 = a64.Reg.X29
			a2 = a64.Reg.X30
			a3 = 16
			invoke a64.ldp_post

			a0 := buf_p
			invoke a64.ret_op
		end
		ret
	end
end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0
		let pool_p @ abi.s0, buf_p @ abi.s1, fn_p @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16

			// Initialize JIT slab pool (4 slabs, no Darwin JitProcs)
			addr @pool_p, g_pool
			a0 := pool_p
			addr @a1, g_slabs
			a2 = 4
			a3 = 0
			invoke jslab.init

			// =============================================================
			// Test A: HOT/COLD split function f(x)
			// =============================================================
			addr @buf_p, g_cb
			a0 := buf_p
			addr @a1, g_hot
			a2 = 1024
			invoke cb.init

			a0 := buf_p
			addr @a1, g_cold
			a2 = 512
			invoke cb.set_cold

			a0 := buf_p
			addr @a1, g_patches
			a2 = 16
			invoke cb.set_patches

			a0 := buf_p
			invoke emit_fn_hot_cold

			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 1 then
				a0 = 10
				invoke exit_with
			end
			if res == 0 then
				a0 = 11
				invoke exit_with
			end

			a2 = res
			a0 := pool_p
			addr @a1, g_hot
			invoke jslab.publish
			if res == 0 then
				a0 = 12
				invoke exit_with
			end
			fn_p = res

			// HOT path: f(10) == 37
			a0 = 10
			invoke_ind @fn_p
			if res ~= 37 then
				a0 = 13
				invoke exit_with
			end

			// HOT boundary: f(99) == 304
			a0 = 99
			invoke_ind @fn_p
			if res ~= 304 then
				a0 = 14
				invoke exit_with
			end

			// COLD boundary: f(100) == 50
			a0 = 100
			invoke_ind @fn_p
			if res ~= 50 then
				a0 = 15
				invoke exit_with
			end

			// COLD path: f(250) == 200
			a0 = 250
			invoke_ind @fn_p
			if res ~= 200 then
				a0 = 16
				invoke exit_with
			end

			// =============================================================
			// Test B: Floating-point g(a_bits, b_bits) = sqrt(a*a + b*b)
			// =============================================================
			a0 := buf_p
			addr @a1, g_hot
			a2 = 1024
			invoke cb.init

			a0 := buf_p
			invoke emit_fn_hypot

			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 1 then
				a0 = 20
				invoke exit_with
			end

			a2 = res
			a0 := pool_p
			addr @a1, g_hot
			invoke jslab.publish
			if res == 0 then
				a0 = 21
				invoke exit_with
			end
			fn_p = res

			// g(3.0, 4.0) == 5.0 (0x4014000000000000)
			movi @a0, 0x4008000000000000
			movi @a1, 0x4010000000000000
			invoke_ind @fn_p
			movi @t0, 0x4014000000000000
			if res ~= t0 then
				a0 = 22
				invoke exit_with
			end

			// g(5.0, 12.0) == 13.0 (0x402A000000000000)
			movi @a0, 0x4014000000000000
			movi @a1, 0x4028000000000000
			invoke_ind @fn_p
			movi @t0, 0x402A000000000000
			if res ~= t0 then
				a0 = 23
				invoke exit_with
			end

			// =============================================================
			// Test C: Stack frame + ModRM/SIB / STP+LDP+STR+LDR
			//   h(a, b) = a + 3*b
			// =============================================================
			a0 := buf_p
			addr @a1, g_hot
			a2 = 1024
			invoke cb.init

			a0 := buf_p
			invoke emit_fn_stack

			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 1 then
				a0 = 30
				invoke exit_with
			end

			a2 = res
			a0 := pool_p
			addr @a1, g_hot
			invoke jslab.publish
			if res == 0 then
				a0 = 31
				invoke exit_with
			end
			fn_p = res

			// h(7, 11) == 7 + 33 == 40
			a0 = 7
			a1 = 11
			invoke_ind @fn_p
			if res ~= 40 then
				a0 = 32
				invoke exit_with
			end

			// =============================================================
			// Test D: Negative / Overflow / Out-of-Range Error Handling
			// =============================================================

			// D1: Write overflow (4-byte hot buffer, write_u64)
			a0 := buf_p
			addr @a1, g_hot
			a2 = 4
			invoke cb.init

			a0 := buf_p
			a1 = 42
			invoke cb.write_u64

			t0 = mem8[buf_p + cb.CodeBuf.overflow]
			if t0 ~= 1 then
				a0 = 40
				invoke exit_with
			end
			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 0 then
				a0 = 41
				invoke exit_with
			end

			// D2: Hot + Cold merge overflow (hot_cap=8, hot=6B, cold=4B)
			a0 := buf_p
			addr @a1, g_hot
			a2 = 8
			invoke cb.init
			a0 := buf_p
			addr @a1, g_cold
			a2 = 16
			invoke cb.set_cold

			a0 := buf_p
			a1 = 1
			invoke cb.write_u32
			a0 := buf_p
			a1 = 2
			invoke cb.write_u16
			a0 := buf_p
			invoke cb.cold_enter
			a0 := buf_p
			a1 = 3
			invoke cb.write_u32
			a0 := buf_p
			invoke cb.cold_leave

			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 0 then
				a0 = 42
				invoke exit_with
			end

			// D3: Patch table overflow (patch_cap=1, add 2 patches)
			a0 := buf_p
			addr @a1, g_hot
			a2 = 64
			invoke cb.init
			a0 := buf_p
			addr @a1, g_patches
			a2 = 1
			invoke cb.set_patches

			a0 := buf_p
			a1 = cb.PATCH_HOT_TO_COLD_REL32
			a2 = 0
			a3 = 0
			invoke cb.add_patch
			a0 := buf_p
			a1 = cb.PATCH_HOT_TO_COLD_REL32
			a2 = 0
			a3 = 0
			invoke cb.add_patch

			t0 = mem8[buf_p + cb.CodeBuf.overflow]
			if t0 ~= 1 then
				a0 = 43
				invoke exit_with
			end
			a0 := buf_p
			invoke cb.finalize
			if res1 ~= 0 then
				a0 = 44
				invoke exit_with
			end

			// D4: Misaligned AArch64 B19 patch (target_off = 2)
			a0 := buf_p
			addr @a1, g_hot
			a2 = 64
			invoke cb.init
			a0 := buf_p
			movi @a1, 0x54000000
			invoke cb.write_u32
			a0 := buf_p
			a1 = 0
			a2 = 2
			invoke cb.patch_b19
			t0 = mem8[buf_p + cb.CodeBuf.overflow]
			if t0 ~= 1 then
				a0 = 45
				invoke exit_with
			end

			// D5: Out-of-range AArch64 B19 patch (target_off = 0x200000, > 1 MiB)
			a0 := buf_p
			addr @a1, g_hot
			a2 = 64
			invoke cb.init
			a0 := buf_p
			movi @a1, 0x54000000
			invoke cb.write_u32
			a0 := buf_p
			a1 = 0
			movi @a2, 0x200000
			invoke cb.patch_b19
			t0 = mem8[buf_p + cb.CodeBuf.overflow]
			if t0 ~= 1 then
				a0 = 46
				invoke exit_with
			end

			// Clean teardown
			a0 := pool_p
			invoke jslab.destroy

			a0 = 0
			invoke exit_with
		end
	end

emit osvm.text
emit osvm.text_jit
emit mem.text
emit jslab.text
emit cb.text
if_arch x86_64
	emit x64.text
elseif_arch aarch64
	emit a64.text
end

_text_end:
align 4096
align 16
g_pool:
	fill jslab.JitSlabPool.SIZE, 0
align 16
g_slabs:
	fill jslab.JitSlab.SIZE * 4, 0
align 16
g_cb:
	fill cb.CodeBuf.SIZE, 0
align 16
g_patches:
	fill cb.CodePatch.SIZE * 16, 0
align 16
g_hot:
	fill 1024, 0
align 16
g_cold:
	fill 512, 0

_mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$KY" build --target sysv_x64 "$TMP/test_rt.asm" -o "$TMP/test_x64"
	chmod +x "$TMP/test_x64"
	run_x64 "$TMP/test_x64"
	echo "PASS [sysv_x64]: HOT/COLD split, SSE2 hypot, stack/SIB, and error handling verified live."
else
	echo "SKIP [sysv_x64]: cannot run x86-64 binaries on this host."
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$KY" build --target aapcs64 "$TMP/test_rt.asm" -o "$TMP/test_a64"
	chmod +x "$TMP/test_a64"
	run_a64 "$TMP/test_a64"
	echo "PASS [aapcs64]: HOT/COLD split, scalar FP hypot, STP/LDP/STR/LDR, and error handling verified live."
else
	echo "SKIP [aapcs64]: cannot run AArch64 binaries on this host."
fi

echo "ALL std/jit TESTS PASSED!"
