#!/usr/bin/env bash
set -euo pipefail

SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
QEMU_A64="${QEMU_A64:-qemu-aarch64}"
TMP="$(mktemp -d /tmp/opencode/opt_safe.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }

echo "=== Sapphire Phase 1: --opt safe & align N, nop verification ==="

# ---------------------------------------------------------------------------
# 1. Portable executable exercising EVERY x86-64 & AArch64 peephole rule +
#    soundness edge cases (flag-preserving contract, 32-bit zero-ext store,
#    clobbered-base ldr pair, signed overflow flags, single-reg frame, etc.)
# ---------------------------------------------------------------------------
cat > "$TMP/peephole_suite.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

// Flag-preserving contract (omits `flags`): x64-zero-idiom MUST NOT clobber flags!
contract flag_preserving_zero
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0
	stack_max 0
	stack_net 0
end
align 4
flag_preserving_zero:
	do
		let dst @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = 0
		mem64[dst] = t0
		r0 = 0
		ret
	end

// Flag-preserving contract with inner non-dot SYM_LABEL (adversarial test #2):
// inner_label MUST NOT reset flag-preserving tracking!
contract flag_preserving_inner
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0
	stack_max 0
	stack_net 0
end
align 4
flag_preserving_inner:
	do
		let dst @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		goto fp_inner_lbl
	fp_inner_lbl:
		t0 = 0
		mem64[dst] = t0
		r0 = 0
		ret
	end

// Live flags across `invoke flag_preserving_zero` + native `jz`/`b.eq` (adversarial test #1):
// `t0 = 0` before `invoke flag_preserving_zero` MUST NOT clobber ZF!
contract live_flags_across_call
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
live_flags_across_call:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			if_arch x86
				cmp @a1, 5
			elseif_arch aarch64
				cmp @a1, 5
			end
			t0 = 0
			invoke flag_preserving_zero
			if_arch x86
				jz .lfc_eq
			elseif_arch aarch64
				b.eq .lfc_eq
			end
			r0 = 11
			goto .lfc_done
		.lfc_eq:
			r0 = 77
		.lfc_done:
		end
		ret
	end

// Exercises: zero-idiom, mov-imm-store (incl. 32-bit 0xffffffff -> qword edge case!),
// mov-addsub-to-lea, mov-shl1-to-lea, cmp-zero-to-test, alu-redundant-test,
// A64 3-addr, str xzr, tbz/tbnz (and-pow2 + cmp0-sign), shifted-reg (3->1),
// madd/msub, adj ldp/stp, single-reg frame pre/post-index, and base-clobber ldr guard.
contract kernel_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
kernel_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_x @ abi.s1, s_y @ abi.s2, s_acc @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(slot0: u64, slot1: u64, slot2: u64), align 16
			s_buf := a0
			s_x := a1
			s_y := a2
			s_acc = 0

			// 1. mov 0 + str xzr / mov [mem], 0 + adj stp
			t0 = 0
			mem64[stack + frame.slot0] = t0
			t1 = 0
			mem64[stack + frame.slot1] = t1

			// 2. 32-bit zero-extended 0xffffffff stored as qword MUST remain 0x00000000ffffffff (NOT -1!)
			movi @t0:32, 0xffffffff
			mem64[stack + frame.slot2] = t0
			t1 = mem64[stack + frame.slot2]
			s_acc += t1

			// 3. 3-addr & lea: d = s + imm, d = s - imm, d = s + r, d = s << 1
			t0 = s_x
			t0 += 17
			s_acc += t0
			t0 = s_x
			t0 -= 9
			s_acc += t0
			t0 = s_x
			t0 += s_y
			s_acc += t0
			t0 = s_y
			t0 <<= 1
			s_acc += t0

			// 4. 3->1 A64 shifted-reg cascade: mov + lsl + add
			t0 = s_x
			t0 <<= 3
			t0 += s_y
			s_acc += t0

			// 5. mul + add (madd) & mul + sub (msub)
			t0 = s_x
			t0 *= s_y
			s_acc += t0
			t0 = s_y
			t0 *= s_x
			s_acc -= t0

			// 6. and pow2 + cbz/cbnz -> tbz/tbnz (A64) & redundant test elision (x64)
			t0 = s_x
			t0 &= 8
			if t0 ~= 0 then
				s_acc += 101
			end
			t0 = s_y
			t0 &= 16
			if t0 == 0 then
				s_acc += 202
			end

			// 7. cmp 0 + b.lt / b.ge -> tbnz/tbz #63 (A64) & test r, r (x64)
			if s_x <s 0 then
				s_acc += 303
			end
			if s_y >=s 0 then
				s_acc += 404
			end

			// 8. Adjacent stores -> stp, adjacent loads -> ldp (ascending & descending)
			mem64[s_buf + 0] = s_x
			mem64[s_buf + 8] = s_y
			t0 = mem64[s_buf + 0]
			t1 = mem64[s_buf + 8]
			s_acc += t0
			s_acc += t1

			mem64[s_buf + 24] = s_acc
			mem64[s_buf + 16] = s_x
			t1 = mem64[s_buf + 24]
			t0 = mem64[s_buf + 16]
			s_acc ^= t0
			s_acc += t1

			// 9. Base-clobbering adjacent loads MUST NOT fuse into ldp!
			// buf[32] points to buf+48; buf[40] is decoy 999; buf[48+8]=777.
			t0 = s_buf
			t0 += 48
			mem64[s_buf + 32] = t0
			t1 = 999
			mem64[s_buf + 40] = t1
			t1 = 777
			mem64[s_buf + 56] = t1
			t0 = s_buf
			t0 += 32
			t0 = mem64[t0 + 0]      // overwrites base t0 -> buf+48!
			t1 = mem64[t0 + 8]      // reads buf[56] == 777 (NOT buf[40] == 999!)
			s_acc += t1

			// 10. Call flag-preserving routines + live flags across call + single-reg frame leaf
			a0 = s_buf
			a0 += 64
			invoke flag_preserving_zero
			t0 = mem64[s_buf + 64]
			s_acc += t0
			a0 = s_buf
			a0 += 72
			invoke flag_preserving_inner
			t0 = mem64[s_buf + 72]
			s_acc += t0
			a0 = s_buf
			a0 += 80
			a1 = 5
			invoke live_flags_across_call
			s_acc += r0
			a0 = s_buf
			a0 += 80
			a1 = 6
			invoke live_flags_across_call
			s_acc += r0
			a0 = s_acc
			invoke single_lr_wrapper
			r0 := r0
		end
		ret
	end

// Single-reg `abi.lr` frame -> A64 `str x30, [sp, #-16]!` / `ldr x30, [sp], #16`
contract single_lr_wrapper
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
single_lr_wrapper:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke leaf_mix
		end
		ret
	end

contract leaf_mix
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end
align 4
leaf_mix:
	do
		let x @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = x
		t0 = -t0
		t0 = ~t0
		r0 := t0
		ret
	end

// Exercises --opt max features: while loop rotation (with break/continue),
// jump threading, x64 load+cmp / load+alu / load+alu+store RMW / 64-bit cmov,
// A64 pre/post-index pointer stepping & 64-bit csel, plus 32-bit cmov/csel safety guard!
contract opt_max_kernel
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
align 4
opt_max_kernel:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_ptr @ abi.s0, s_n @ abi.s1, s_sum @ abi.s2, s_i @ abi.s3, s_best @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, limit: u64), align 16
			s_ptr := a0
			s_n := a1
			s_sum = 0
			s_i = 0
			s_best = 0
			mem64[stack + frame.cnt] = s_sum
			mem64[stack + frame.limit] = s_n

			// Fill array using post-index pointer stepping (`str; add ptr, 8`) inside rotated while loop
			t0 = s_ptr
			while s_i <s s_n do
				t1 = s_i
				t1 *= s_i
				t1 += 3
				mem64[t0] = t1
				t0 += 8
				// RMW counter: load -> add -> store -> x64 `add qword [rsp + off], 1`
				t1 = mem64[stack + frame.cnt]
				t1 += 1
				mem64[stack + frame.cnt] = t1
				s_i += 1
			end

			// Load+cmp fold & single-arm 64-bit cmov/csel + while with continue/break
			t0 = mem64[stack + frame.cnt]
			if t0 == s_n then
				s_sum += 1000
			end
			s_i = 0
			t0 = s_ptr
			while s_i <s s_n do
				t1 = mem64[t0]
				t0 += 8
				s_i += 1
				if s_i == 2 then
					continue
				end
				if t1 >s s_best then
					s_best = t1             // single-arm 64-bit cmov / csel!
				end
				if s_i == 7 then
					break
				end
				s_sum += t1
			end

			// Load+alu fold: load into dead temp then add to accumulator
			t0 = mem64[stack + frame.cnt]
			s_sum += t0
			s_sum += s_best

			// 32-bit upper-bits preservation guard: `if cond then d:32 = s:32 end`
			// MUST NOT turn into 32-bit cmov/csel (which would zero upper 32 bits when skipped!).
			movi @t0, 0x0000000500000001
			t1 = 9
			if s_n == 999 then
				t0:32 = t1:32
			end
			s_sum ^= t0

			// Pre-index pointer stepping (`sub ptr, 8; ldr`)
			t0 = s_ptr
			t0 += 32
			t0 -= 8
			t1 = mem64[t0]
			s_sum += t1

			r0 := s_sum
		end
		ret
	end

// Explicit `align 16, nop` inside executable fallthrough path!
contract nop_align_check
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end
align 16, nop
nop_align_check:
	do
		let x @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = x
		t0 += 1
		goto .after
		.after:
	end
	align 16, nop
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		t0 += 2
		r0 := t0
		ret
	end

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let s_i @ abi.s0, s_hash @ abi.s1, s_buf @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[128]), align 16
			addr_stack @s_buf, frame.buf
			s_hash = 0
			s_i = 0
			while s_i <s 64 do
				a0 = s_buf
				a1 = s_i
				a1 -= 32
				a2 = s_i
				a2 *= a1
				a2 += 13
				invoke kernel_all
				s_hash ^= r0
				t0 = s_hash
				t0 <<= 5
				s_hash += t0
				a0 = s_hash
				invoke nop_align_check
				s_hash ^= r0
				s_i += 1
			end
			a0 = s_buf
			a1 = 8
			invoke opt_max_kernel
			s_hash ^= r0
			// Write exact 8-byte deterministic hash to stdout & return 0
			mem64[s_buf] = s_hash
			a0 = 1
			a1 = s_buf
			a2 = 8
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

code_end:
align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

# 1a. Verify contracts PROVEN under --opt safe AND --opt max on both ABIs
for abi in sysv_x64 aapcs64; do
	for lvl in safe max; do
		if "$SAP" check --target "$abi" --opt "$lvl" --contracts --failures-only "$TMP/peephole_suite.asm" > "$TMP/chk_${abi}_${lvl}.out" 2>&1; then
			ok "contracts PROVEN under --opt $lvl ($abi)"
		else
			cat "$TMP/chk_${abi}_${lvl}.out" >&2
			bad "contracts failed under --opt $lvl ($abi)"
		fi
	done
done

# 1b. Build --opt none vs --opt safe vs --opt max on sysv_x64 and aapcs64
for lvl in none safe max; do
	"$SAP" build --target sysv_x64 --opt "$lvl" "$TMP/peephole_suite.asm" -o "$TMP/suite_x64_$lvl" -l "$TMP/suite_x64_$lvl.lst" -m "$TMP/suite_x64_$lvl.map"
	"$SAP" build --target aapcs64  --opt "$lvl" "$TMP/peephole_suite.asm" -o "$TMP/suite_a64_$lvl" -l "$TMP/suite_a64_$lvl.lst" -m "$TMP/suite_a64_$lvl.map"
	chmod +x "$TMP/suite_x64_$lvl" "$TMP/suite_a64_$lvl"
done

code_bytes() { sed -n 's/^breakdown:[[:space:]]*code=\([0-9]*\).*/\1/p' "$1"; }
sz_x64_n=$(code_bytes "$TMP/suite_x64_none.map")
sz_x64_s=$(code_bytes "$TMP/suite_x64_safe.map")
sz_x64_m=$(code_bytes "$TMP/suite_x64_max.map")
sz_a64_n=$(code_bytes "$TMP/suite_a64_none.map")
sz_a64_s=$(code_bytes "$TMP/suite_a64_safe.map")
sz_a64_m=$(code_bytes "$TMP/suite_a64_max.map")

if [ "$sz_x64_s" -lt "$sz_x64_n" ] && [ "$sz_x64_m" -lt "$sz_x64_n" ]; then
	ok "x86-64 binary shrunk under --opt safe & --opt max (${sz_x64_n}B -> ${sz_x64_s}B / ${sz_x64_m}B)"
else
	bad "x86-64 binary did not shrink (${sz_x64_n}B -> ${sz_x64_s}B / ${sz_x64_m}B)"
fi

if [ "$sz_a64_s" -lt "$sz_a64_n" ] && [ "$sz_a64_m" -lt "$sz_a64_n" ]; then
	ok "AArch64 binary shrunk under --opt safe & --opt max (${sz_a64_n}B -> ${sz_a64_s}B / ${sz_a64_m}B)"
else
	bad "AArch64 binary did not shrink (${sz_a64_n}B -> ${sz_a64_s}B / ${sz_a64_m}B)"
fi

# 1c. Verify specific optimized instructions actually appeared in listings
grep -qE 'xor (e[a-z]{2}|r[0-9]+d), \1' "$TMP/suite_x64_safe.lst" && ok "x64-zero-idiom emitted" || bad "x64-zero-idiom missing"
grep -qE 'lea r[a-z0-9]+, \[' "$TMP/suite_x64_safe.lst" && ok "x64-mov-addsub-to-lea emitted" || bad "x64-lea missing"
grep -qE 'mov qword \[.*\], 0x0' "$TMP/suite_x64_safe.lst" && ok "x64-mov-imm-store emitted" || bad "x64-mov-imm-store missing"
grep -qE 'bytes \(nop\)' "$TMP/suite_x64_safe.lst" && ok "x64 align N, nop listed" || bad "x64 align N, nop missing"

grep -qE '(str xzr,|stp xzr, xzr,) \[' "$TMP/suite_a64_safe.lst" && ok "a64-mov0-store-xzr (+ stp xzr cascade) emitted" || bad "a64-str-xzr missing"
grep -qE 'tb(n)?z [xw][0-9]+, [0-9]+,' "$TMP/suite_a64_safe.lst" && ok "a64-tbz/tbnz (and-pow2 + cmp0-sign) emitted" || bad "a64-tbz/tbnz missing"
grep -qE 'add x[0-9]+, x[0-9]+, x[0-9]+, lsl 3' "$TMP/suite_a64_safe.lst" && ok "a64-shift-alu-to-shifted (3->1) emitted" || bad "a64-shifted-reg missing"
grep -qE 'madd x[0-9]+,' "$TMP/suite_a64_safe.lst" && ok "a64-madd emitted" || bad "a64-madd missing"
grep -qE 'msub x[0-9]+,' "$TMP/suite_a64_safe.lst" && ok "a64-msub emitted" || bad "a64-msub missing"
grep -qE 'stp x[0-9]+, x[0-9]+,' "$TMP/suite_a64_safe.lst" && ok "a64-stp emitted" || bad "a64-stp missing"
grep -qE 'ldp x[0-9]+, x[0-9]+,' "$TMP/suite_a64_safe.lst" && ok "a64-ldp emitted" || bad "a64-ldp missing"
grep -qE 'str x30, \[sp, -(16|0x10)\]!' "$TMP/suite_a64_safe.lst" && ok "a64-single-frame-preidx emitted" || bad "a64-single-frame-preidx missing"
grep -qE 'ldr x30, \[sp\], (16|0x10)' "$TMP/suite_a64_safe.lst" && ok "a64-single-frame-postidx emitted" || bad "a64-single-frame-postidx missing"
grep -qE 'bytes \(nop\)' "$TMP/suite_a64_safe.lst" && ok "a64 align N, nop listed" || bad "a64 align N, nop missing"

# 1c2. Verify --opt max specific instructions appeared
grep -qE 'cmov[a-z]+ r[a-z0-9]+, r[a-z0-9]+' "$TMP/suite_x64_max.lst" && ok "x64-cmov-single emitted (--opt max)" || bad "x64-cmov-single missing"
grep -qE 'cmp (qword )?\[.*\], r[a-z0-9]+' "$TMP/suite_x64_max.lst" && ok "x64-load-cmp-fold emitted (--opt max)" || bad "x64-load-cmp-fold missing"
grep -qE 'add qword \[.*\], 0x1' "$TMP/suite_x64_max.lst" && ok "x64-rmw-fold emitted (--opt max)" || bad "x64-rmw-fold missing"
grep -qE 'add r[a-z0-9]+, \[.*\]' "$TMP/suite_x64_max.lst" && ok "x64-load-alu-fold emitted (--opt max)" || bad "x64-load-alu-fold missing"
grep -qE 'csel x[0-9]+, x[0-9]+, x[0-9]+,' "$TMP/suite_a64_max.lst" && ok "a64-csel-single emitted (--opt max)" || bad "a64-csel-single missing"
grep -qE 'str x[0-9]+, \[x[0-9]+\], (8|0x8)' "$TMP/suite_a64_max.lst" && ok "a64-postidx-ldst emitted (--opt max)" || bad "a64-postidx-ldst missing"
grep -qE 'ldr x[0-9]+, \[x[0-9]+, -(8|0x8)\]!' "$TMP/suite_a64_max.lst" && ok "a64-preidx-ldst emitted (--opt max)" || bad "a64-preidx-ldst missing"

# 1d. Differential runtime equivalence: x64 none == safe == max == a64 none == safe == max!
"$TMP/suite_x64_none" > "$TMP/out_x64_none.bin"
"$TMP/suite_x64_safe" > "$TMP/out_x64_safe.bin"
"$TMP/suite_x64_max"  > "$TMP/out_x64_max.bin"
if cmp "$TMP/out_x64_none.bin" "$TMP/out_x64_safe.bin" && cmp "$TMP/out_x64_none.bin" "$TMP/out_x64_max.bin"; then
	ok "x86-64 differential runtime bit-identical (--opt none == safe == max)"
else
	bad "x86-64 differential runtime MISMATCH!"
fi

if command -v "$QEMU_A64" >/dev/null 2>&1; then
	"$QEMU_A64" "$TMP/suite_a64_none" > "$TMP/out_a64_none.bin"
	"$QEMU_A64" "$TMP/suite_a64_safe" > "$TMP/out_a64_safe.bin"
	"$QEMU_A64" "$TMP/suite_a64_max"  > "$TMP/out_a64_max.bin"
	if cmp "$TMP/out_a64_none.bin" "$TMP/out_a64_safe.bin" && cmp "$TMP/out_a64_none.bin" "$TMP/out_a64_max.bin" && cmp "$TMP/out_x64_none.bin" "$TMP/out_a64_max.bin"; then
		ok "AArch64 QEMU + cross-arch differential bit-identical (x64 == a64 none == safe == max)"
	else
		bad "AArch64 differential runtime MISMATCH!"
	fi
fi

# ---------------------------------------------------------------------------
# 2. Verify exact canonical x86-64 multi-byte NOP encodings (1..9 bytes) and
#    AArch64 0xD503201F `nop` word encodings via `align 16, nop`.
# ---------------------------------------------------------------------------
cat > "$TMP/nop_enc.asm" <<'EOF'
fill 15, 0x90
align 16, nop    // 1B: 90
fill 14, 0x90
align 16, nop    // 2B: 66 90
fill 13, 0x90
align 16, nop    // 3B: 0f 1f 00
fill 12, 0x90
align 16, nop    // 4B: 0f 1f 40 00
fill 11, 0x90
align 16, nop    // 5B: 0f 1f 44 00 00
fill 10, 0x90
align 16, nop    // 6B: 66 0f 1f 44 00 00
fill 9, 0x90
align 16, nop    // 7B: 0f 1f 80 00 00 00 00
fill 8, 0x90
align 16, nop    // 8B: 0f 1f 84 00 00 00 00 00
fill 7, 0x90
align 16, nop    // 9B: 66 0f 1f 84 00 00 00 00 00
fill 5, 0x90
align 16, nop    // 11B: 9B + 2B
EOF
"$SAP" build --target sysv_x64 "$TMP/nop_enc.asm" -o "$TMP/nop_x64.bin"
python3 - "$TMP/nop_x64.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
nops = [
    b'\x90',
    b'\x66\x90',
    b'\x0f\x1f\x00',
    b'\x0f\x1f\x40\x00',
    b'\x0f\x1f\x44\x00\x00',
    b'\x66\x0f\x1f\x44\x00\x00',
    b'\x0f\x1f\x80\x00\x00\x00\x00',
    b'\x0f\x1f\x84\x00\x00\x00\x00\x00',
    b'\x66\x0f\x1f\x84\x00\x00\x00\x00\x00',
]
want = b''.join(b'\x90' * (16 - k) + nops[k - 1] for k in range(1, 10))
want += b'\x90' * 5 + nops[8] + nops[1]
assert b == want, f"mismatch:\ngot:  {b.hex()}\nwant: {want.hex()}"
PY
ok "canonical x86-64 1..9-byte (+ 11-byte chunked) multi-byte NOPs exact"

cat > "$TMP/nop_a64.asm" <<'EOF'
nop
align 16, nop
EOF
"$SAP" build --target aapcs64 "$TMP/nop_a64.asm" -o "$TMP/nop_a64.bin"
python3 - "$TMP/nop_a64.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
assert b == b'\x1f\x20\x03\xd5' * 4, f"bad a64 nop pad: {b.hex()}"
PY
ok "canonical AArch64 0xD503201F NOP pad exact"

# Adversarial #3: x86 16-bit mode `align 16, nop` MUST emit 0x90 (not 32/64-bit SIB 0F 1F)
cat > "$TMP/nop_16.asm" <<'EOF'
bits 16
fill 11, 0x90
align 16, nop
EOF
"$SAP" build --target x86 "$TMP/nop_16.asm" -o "$TMP/nop_16.bin"
python3 - "$TMP/nop_16.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
assert b == b'\x90' * 16, f"bad 16-bit nop pad: {b.hex()}"
PY
ok "x86 16-bit 'align 16, nop' emits valid 0x90 bytes"

# Adversarial #4: user-defined constant `nop` & `align 4, nop + 1` NOT shadowed!
cat > "$TMP/nop_const.asm" <<'EOF'
nop = 0xcc
byte 0x01
align 4, nop
byte 0x02
align 8, nop + 1
EOF
"$SAP" build --target sysv_x64 "$TMP/nop_const.asm" -o "$TMP/nop_const.bin"
python3 - "$TMP/nop_const.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
assert b == b'\x01\xcc\xcc\xcc\x02\xcd\xcd\xcd', f"user const nop shadowed: {b.hex()}"
PY
ok "user constant 'nop' & 'nop + 1' not shadowed by 'align N, nop'"

# Adversarial MMIO ISV=1 preservation test under --opt max (x64 & aarch64):
# mmio* MUST NEVER fold into CISC RMW (`or dword [p], 1`), `cmp [p]`, `ldp`/`stp`, or post-index `[p], #4`!
cat > "$TMP/mmio_safe.asm" <<'EOF'
contract mmio_test
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
mmio_test:
	do
		let p @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// Must stay mov + or + mov (NEVER `or dword [p], 1`) and NEVER post-index `ldr w, [p], #4`
		t0 = mmio32[p]
		t0 |= 1
		mmio32[p] = t0
		t0 = mmio32[p]
		p += 4
		// Must stay two separate `ldr`s (NEVER `ldp` which has ISV=0 on ARMv8!)
		t0 = mmio64[p + 0]
		t1 = mmio64[p + 8]
		r0 = t0
		r0 += t1
		ret
	end
EOF
"$SAP" build --target sysv_x64 --opt max "$TMP/mmio_safe.asm" -o "$TMP/mmio_x64.bin" -l "$TMP/mmio_x64.lst"
"$SAP" build --target aapcs64  --opt max "$TMP/mmio_safe.asm" -o "$TMP/mmio_a64.bin" -l "$TMP/mmio_a64.lst"
if grep -qE 'or (dword )?\[.*\], 0x1' "$TMP/mmio_x64.lst"; then
	bad "mmio32 illegally folded into x64 CISC RMW!"
else
	ok "mmio32 preserved from x64 CISC RMW folding under --opt max"
fi
if grep -qE '(ldp |stp |\[x[0-9]+\], (4|0x4))' "$TMP/mmio_a64.lst"; then
	bad "mmio32/64 illegally folded into AArch64 ISV=0 ldp/post-index!"
else
	ok "mmio32/64 preserved from AArch64 ISV=0 ldp & post-index under --opt max"
fi

# ---------------------------------------------------------------------------
# 3. CLI & object-emission checks (--emit obj --opt safe, invalid --opt rejected)
# ---------------------------------------------------------------------------
if "$SAP" build --target sysv_x64 --opt bogus "$TMP/nop_enc.asm" -o "$TMP/bad.bin" 2>/dev/null; then
	bad "--opt bogus should have failed"
else
	ok "--opt bogus rejected cleanly"
fi

cat > "$TMP/obj_test.asm" <<'EOF'
export fn_add
region text, exec, align=16
fn_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		t0 += a1
		r0 := t0
		ret
	end
end
EOF
"$SAP" build --target sysv_x64 --emit obj --opt safe "$TMP/obj_test.asm" -o "$TMP/obj_x64.o"
"$SAP" build --target aapcs64  --emit obj --opt safe "$TMP/obj_test.asm" -o "$TMP/obj_a64.o"
ok "--emit obj --opt safe succeeds on sysv_x64 and aapcs64"

# ---------------------------------------------------------------------------
# 4. Hydro differential test (if ./hydro is present)
# ---------------------------------------------------------------------------
if [ -x "$HYDRO" ] && [ -f tests/hydro/fixtures/tier1_regalloc.hydro ]; then
	"$HYDRO" compile tests/hydro/fixtures/tier1_regalloc.hydro -o "$TMP/tier1.asm"
	cat > "$TMP/tier1_drv.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "$TMP/tier1.asm" as t1

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)
emit t1.text

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, locals(out: u64), align 16
			invoke t1.tier1_main
			mem64[stack + frame.out] = r0
			a0 = 1
			addr_stack @a1, frame.out
			a2 = 8
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

code_end:
align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF
	"$SAP" build --target sysv_x64 --opt none "$TMP/tier1_drv.asm" -o "$TMP/t1_x64_none" -m "$TMP/t1_x64_none.map"
	"$SAP" build --target sysv_x64 --opt safe "$TMP/tier1_drv.asm" -o "$TMP/t1_x64_safe" -m "$TMP/t1_x64_safe.map"
	"$SAP" build --target aapcs64  --opt none "$TMP/tier1_drv.asm" -o "$TMP/t1_a64_none" -m "$TMP/t1_a64_none.map"
	"$SAP" build --target aapcs64  --opt safe "$TMP/tier1_drv.asm" -o "$TMP/t1_a64_safe" -m "$TMP/t1_a64_safe.map"
	chmod +x "$TMP/t1_x64_none" "$TMP/t1_x64_safe" "$TMP/t1_a64_none" "$TMP/t1_a64_safe"
	"$TMP/t1_x64_none" > "$TMP/ht1_x64_n.out"
	"$TMP/t1_x64_safe" > "$TMP/ht1_x64_s.out"
	tx_n=$(code_bytes "$TMP/t1_x64_none.map"); tx_s=$(code_bytes "$TMP/t1_x64_safe.map")
	if cmp "$TMP/ht1_x64_n.out" "$TMP/ht1_x64_s.out" && [ "$tx_s" -lt "$tx_n" ]; then
		ok "Hydro tier1_regalloc x86-64 differential pass (code ${tx_n}B -> ${tx_s}B)"
	else
		bad "Hydro tier1_regalloc x86-64 differential mismatch!"
	fi
	if command -v "$QEMU_A64" >/dev/null 2>&1; then
		"$QEMU_A64" "$TMP/t1_a64_none" > "$TMP/ht1_a64_n.out"
		"$QEMU_A64" "$TMP/t1_a64_safe" > "$TMP/ht1_a64_s.out"
		ta_n=$(code_bytes "$TMP/t1_a64_none.map"); ta_s=$(code_bytes "$TMP/t1_a64_safe.map")
		if cmp "$TMP/ht1_a64_n.out" "$TMP/ht1_a64_s.out" && cmp "$TMP/ht1_x64_n.out" "$TMP/ht1_a64_s.out" && [ "$ta_s" -lt "$ta_n" ]; then
			ok "Hydro tier1_regalloc AArch64 QEMU differential pass (code ${ta_n}B -> ${ta_s}B)"
		else
			bad "Hydro tier1_regalloc AArch64 differential mismatch!"
		fi
	fi
fi

# ---------------------------------------------------------------------------
# 5. Issue #233: forward label-difference immediates must NEVER fold to 0
#    under --opt safe / --opt max (on x86-64 or AArch64), while literal 0 still
#    optimizes cleanly.
# ---------------------------------------------------------------------------
cat > "$TMP/label_diff_233.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

BLOB_A_SZ = blob_a_end - blob_a
BLOB_B_SZ = blob_b_end - blob_b

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke main
		a0 := r0
		sys_trap lsys.SYS_EXIT
	end

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, locals(out: u64[4]), align 16
			// Direct forward label-difference immediates (exact #233 reproducer)
			movi @t0, blob_a_end - blob_a
			movi @t1, blob_b_end - blob_b
			mem64[stack + frame.out + 0] = t0
			mem64[stack + frame.out + 8] = t1

			// Named consts holding forward label-differences + immediate store path
			movi @t0, BLOB_A_SZ
			mem64[stack + frame.out + 16] = t0
			movi @t1, BLOB_B_SZ
			mem64[stack + frame.out + 24] = t1

			a0 = 1
			addr_stack @a1, frame.out
			a2 = 32
			sys_trap lsys.SYS_WRITE
			r0 = 0
		end
		ret
	end

align 4
blob_a:
	fill 0x168, 0xAA
blob_a_end:

align 4
blob_b:
	fill 0xE2E, 0x55
blob_b_end:

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

for opt in none safe max; do
	"$SAP" build --target sysv_x64 --prune --opt "$opt" "$TMP/label_diff_233.asm" -o "$TMP/ld233_x64_$opt"
	"$SAP" build --target aapcs64  --prune --opt "$opt" "$TMP/label_diff_233.asm" -o "$TMP/ld233_a64_$opt"
	chmod +x "$TMP/ld233_x64_$opt" "$TMP/ld233_a64_$opt"
	"$TMP/ld233_x64_$opt" > "$TMP/ld233_x64_${opt}.out"
done
python3 - "$TMP/ld233_x64_none.out" "$TMP/ld233_x64_safe.out" "$TMP/ld233_x64_max.out" <<'PY' && ok "issue #233: x86-64 forward label-diff immediates exact under --opt none/safe/max (0x168, 0xe2e)" || bad "issue #233: x86-64 label-diff miscompiled!"
import struct, sys
want = (0x168, 0xe2e, 0x168, 0xe2e)
for p in sys.argv[1:]:
    got = struct.unpack("<4Q", open(p, "rb").read())
    assert got == want, f"{p}: got {got}, want {want}"
PY
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	for opt in none safe max; do
		"$QEMU_A64" "$TMP/ld233_a64_$opt" > "$TMP/ld233_a64_${opt}.out"
	done
	python3 - "$TMP/ld233_a64_none.out" "$TMP/ld233_a64_safe.out" "$TMP/ld233_a64_max.out" <<'PY' && ok "issue #233: AArch64 forward label-diff immediates exact under --opt none/safe/max (0x168, 0xe2e)" || bad "issue #233: AArch64 label-diff miscompiled!"
import struct, sys
want = (0x168, 0xe2e, 0x168, 0xe2e)
for p in sys.argv[1:]:
    got = struct.unpack("<4Q", open(p, "rb").read())
    assert got == want, f"{p}: got {got}, want {want}"
PY
fi

# ---------------------------------------------------------------------------
# 6. Issue #236: --opt max aligns rotated x86-64 while loop body to 32B op-cache
#    boundary (after unconditional jmp -> 0 executed NOPs) and promotes .text sh_addralign
# ---------------------------------------------------------------------------
cat > "$TMP/loop_align_236.asm" <<'EOF'
export sum_n, function
region text, alloc, exec, align=16
sum_n:
	do
		let n @ abi.arg0, r @ abi.ret0, i @ abi.t0
		r = 0
		i = 0
		while i <u n do
			r += i
			i += 1
		end
		ret
	end
end
EOF
"$SAP" build --emit obj --opt max --target sysv_x64 "$TMP/loop_align_236.asm" -o "$TMP/loop_236_x64.o"
"$SAP" build --emit obj --opt max --target aapcs64 "$TMP/loop_align_236.asm" -o "$TMP/loop_236_a64.o"
if readelf -WS "$TMP/loop_236_x64.o" | awk '/ \.text /{print $NF}' | grep -qx "32"; then
	ok "issue #236: --opt max promotes x86-64 .text alignment to 32B for rotated while loop"
else
	bad "issue #236: expected .text sh_addralign == 32 on sysv_x64 --opt max"
fi
if objdump -d "$TMP/loop_236_x64.o" | grep -qE '^\s*20:\s+4c 01 d0'; then
	ok "issue #236: rotated while loop body starts cleanly on 32B boundary (0x20)"
else
	bad "issue #236: rotated while loop body not aligned to 0x20"
fi
if readelf -WS "$TMP/loop_236_a64.o" | awk '/ \.text /{print $NF}' | grep -qx "16"; then
	ok "issue #236: AArch64 --opt max preserves 16B .text alignment (no x86 NOP pad)"
else
	bad "issue #236: unexpected AArch64 .text alignment"
fi

# ---------------------------------------------------------------------------
# 7. Compact x86-64 CISC folding (S9 load-test->cmp0, S10 mov-imm-alu + 0x80000000
#    sign-ext guard, S11 shl+add->lea) & M3 contract-preserving REX-trimming pass
# ---------------------------------------------------------------------------
cat > "$TMP/x64_compact_m2m3.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

contract narrow_t0_only
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract wide_compact_ops
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
narrow_t0_only:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0:32 = 7
		r0 := a0
		r0 += t0
		ret
	end

wide_compact_ops:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(slot: u64, out_v: u64), align 16
			mem64[stack + frame.slot] = a0
			mem64[stack + frame.out_v] = a1 // separate store so S9 tests non-adjacent load-test fold (not S-SLF)
			// S9: mov t0, [mem]; test t0, t0 -> cmp [mem], 0
			t0 = mem64[stack + frame.slot]
			if t0 == 0 then
				r0 = 999
				goto .done
			end
			// S10: mov t0, imm; add/or dst, t0 -> add/or dst, imm
			t0 = 1234
			a0 += t0
			// S10 negative guard: 32-bit zero-ext 0x80000000 MUST NOT fold to sign-extended add r64, -2^31!
			movi @t0:32, 0x80000000
			a0 += t0
			// S11: shl t0, 3; add a0, t0 -> lea a0, [a0 + t0*8]
			t0 := a1
			t0 <<= 3
			a0 += t0
			// M3 overlapping r10/r11 32-bit windows (must NOT collide on eax!)
			t0:32 = 0x1111
			t1:32 = 0x2222
			t0:32 += 1
			t1:32 += 2
			a0 += t0
			a0 += t1
			r0 := a0
			.done:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, align 16
			a0 = 10
			invoke narrow_t0_only         // 17
			sv0 := r0
			a0 = 100
			a1 = 5
			invoke wide_compact_ops       // 100 + 1234 + 0x80000000 + 40 + 0x1112 + 0x2224
			sv0 += r0
			addr @a0, out_q
			mem64[a0] = sv0
			a0 = 1
			addr @a1, out_q
			a2 = 8
			sys_trap lsys.SYS_WRITE
			a0 = 0
			sys_trap lsys.SYS_EXIT
		end
	end
end

emit text
align 4096
text_end:
region bss, address=text_end
	out_q: reserve u8[16], align=16
mem_end:
end
EOF

# Contract proofs under --opt safe & --opt max on sysv_x64 and win64_x64 (tests narrow_t0_only & Win64 rsi/rdi!)
if "$SAP" check --target sysv_x64 --opt safe --failures-only --contracts "$TMP/x64_compact_m2m3.asm" >/dev/null 2>&1 \
   && "$SAP" check --target sysv_x64 --opt max --failures-only --contracts "$TMP/x64_compact_m2m3.asm" >/dev/null 2>&1; then
	ok "M2+M3: narrow_t0_only & wide_compact_ops contracts PROVEN under --opt safe/max (sysv_x64)"
else
	bad "M2+M3: contract violation on narrow_t0_only or wide_compact_ops!"
fi

for opt in none safe max; do
	"$SAP" build --target sysv_x64 --opt "$opt" --list "$TMP/cm_${opt}.lst" "$TMP/x64_compact_m2m3.asm" -o "$TMP/cm_${opt}"
	chmod +x "$TMP/cm_${opt}"
	"$TMP/cm_${opt}" > "$TMP/cm_${opt}.out"
done
python3 - "$TMP/cm_none.out" "$TMP/cm_safe.out" "$TMP/cm_max.out" <<'PY' && ok "M2+M3: exact 64-bit runtime (incl. 0x80000000 guard & overlapping r10/r11) across none/safe/max" || bad "M2+M3: runtime mismatch!"
import struct, sys
want = 17 + 100 + 1234 + 0x80000000 + 40 + 0x1112 + 0x2224
for p in sys.argv[1:]:
    got = struct.unpack("<Q", open(p, "rb").read())[0]
    assert got == want, f"{p}: got {hex(got)}, want {hex(want)}"
PY

if grep -qE "cmp qword \[rsp" "$TMP/cm_safe.lst"; then
	ok "M2 S9 (x64-load-test-to-cmp0): cmp qword [rsp+...], 0 emitted under --opt safe"
else
	bad "M2 S9: missing cmp qword [rsp+...], 0 under --opt safe"
fi
if grep -qE "add rdi, 0x4d2" "$TMP/cm_safe.lst"; then
	ok "M2 S10 (x64-mov-imm-alu-fold): add rdi, 0x4d2 emitted under --opt safe"
else
	bad "M2 S10: missing add rdi, 0x4d2 under --opt safe"
fi
if grep -qE "lea rdi, \[rdi \+ r[a-z0-9]+\*8\]" "$TMP/cm_safe.lst"; then
	ok "M2 S11 (x64-shl-add-to-lea): scaled-index lea [base + idx*8] emitted under --opt safe"
else
	bad "M2 S11: missing scaled-index lea under --opt safe"
fi
if grep -qE "mov eax, 0x1111" "$TMP/cm_safe.lst" && grep -qE "mov ecx, 0x2222" "$TMP/cm_safe.lst"; then
	ok "M3 (opt_x64_lowreg_pass): overlapping r10d/r11d renamed to REX-free eax/ecx under --opt safe"
else
	bad "M3: expected REX-free low-reg rename of 0x1111/0x2222 under --opt safe"
fi
if ! grep -qE "cmov[a-z]+ r" "$TMP/suite_x64_safe.lst"; then
	ok "M2: M4 cmov remains gated on --opt max (0 cmov in --opt safe)"
else
	bad "M2: unexpected cmov emitted under --opt safe"
fi

# Standalone 3-ABI (sysv_x64, darwin_x64, win64_x64) test:
# 1. Post-call narrow contract preserving rax (Flash adversarial case!)
# 2. Win64 rsi/rdi preservation when rax/rcx/rdx are busy
cat > "$TMP/x64_abi_guards.asm" <<'EOF'
contract callee_clob_rax
	inputs    none
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract post_call_preserves_rax
	inputs    abi.arg1
	outputs   abi.arg1
	clobbers  abi.t0, flags
	stack_max 64
	stack_net 0
end

contract busy_rax_rcx_rdx
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16
callee_clob_rax:
	do
		let r0 @ abi.ret0
		r0 = 0x55
		ret
	end

post_call_preserves_rax:
	do
		let a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(sv_rax: u64), align 16
			mem64[stack + frame.sv_rax] = r0
			invoke callee_clob_rax
			r0 = mem64[stack + frame.sv_rax]
			// Post-call r10d window MUST NOT rename to eax (contract preserves rax!)
			t0:32 = 0x1111
			t0:32 += 1
			a1 += t0
		end
		ret
	end

busy_rax_rcx_rdx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		// On win64_x64: arg0=rcx, arg1=rdx, and r0=rax live across t0:32 window -> rsi/rdi MUST NOT be used!
		r0 := a0
		t0:32 = 0x3333
		t0:32 += 5
		r0 += a1
		r0 += a2
		r0 += t0
		ret
	end
end
emit text
EOF

for abi in sysv_x64 darwin_x64 win64_x64; do
	if "$SAP" check --target "$abi" --opt none --failures-only --contracts "$TMP/x64_abi_guards.asm" >/dev/null 2>&1 \
	   && "$SAP" check --target "$abi" --opt safe --failures-only --contracts "$TMP/x64_abi_guards.asm" >/dev/null 2>&1 \
	   && "$SAP" check --target "$abi" --opt max --failures-only --contracts "$TMP/x64_abi_guards.asm" >/dev/null 2>&1; then
		ok "M3 ($abi): post-call rax-preserving & busy-rcx/rdx contracts PROVEN under none/safe/max"
	else
		bad "M3 ($abi): contract violation on post_call_preserves_rax or busy_rax_rcx_rdx!"
	fi
done
"$SAP" build --target win64_x64 --opt safe --list "$TMP/w64_guards.lst" "$TMP/x64_abi_guards.asm" -o "$TMP/w64_guards.bin"
if ! grep -qE "mov (esi|edi), 0x3333" "$TMP/w64_guards.lst"; then
	ok "M3 (win64_x64): callee-saved rsi/rdi never chosen when rax/rcx/rdx busy"
else
	bad "M3 (win64_x64): renamed t0 to callee-saved esi/edi!"
fi

# Wave 2 Dual-Arch (x86-64 + AArch64) Proof, Listing & Adversarial Runtime Verification
# Covers: movabs->C7/0, x64/A64 zext32, S13a/b (incl. signed 0x80 <s 0x2d adversarial guard!),
# S14a/b (imul->shl/imul3), S15a/b (and->test8/32), S16 (lea->mem), S17 (copy-prop),
# Rule 7b (comm lea), A-ubfx (incl. k+w>bits clamp!), A-mul-const (lsl + add lsl),
# A-addr-fold (incl. store rt==t adversarial guard!), and branch-over-jmp inversion.
cat > "$TMP/wave2_opt.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/abi/linux.asm" as lsys

org host.ORG_BASE
emit host.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

contract wave2_suite
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

region text, align=16
wave2_suite:
	do
		let ptr @ abi.arg0, idx @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let acc @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32], slot: u64), align 16
			// Initialize stack buf: [0x2d, 0x80, 0x55, 0xaa, ...]
			t0 = 0x2d
			mem8[stack + frame.buf] = t0
			t0 = 0x80
			mem8[stack + frame.buf + 1] = t0
			movi @t0, 0xaa550123
			mem32[stack + frame.buf + 4] = t0
			acc = 0

			// 1. S13a: unsigned/eq byte compare (`movzx` + `cmp` -> `cmp byte [mem], 0x2d`)
			t0 = mem8[stack + frame.buf]
			if t0 == 0x2d then
				acc += 1
			end

			// 2. S13a ADVERSARIAL SIGNED GUARD: byte is 0x80 (128u), MUST NOT be <s 0x2d (45)!
			t0 = mem8[stack + frame.buf + 1]
			if t0 <s 0x2d then
				acc += 1000            // MUST NOT execute!
			else
				acc += 2
			end

			// 3. S13b: live `r` after `movzx` + `cmp r64, imm31`
			t0 = mem8[stack + frame.buf]
			if t0 == 0x2d then
				acc += t0              // +45 (keeps t0 live!)
			end

			// 4. S14a & A-mul-const pow2: `t1 = 32; t0 *= t1` -> `shl`/`lsl 5`
			t0 := idx
			t1 = 32
			t0 *= t1
			acc += t0                  // idx*32

			// 5. S14b: `t1 = 80; t0 *= t1` -> x64 3-op `imul dst, dst, 0x50`
			t0 := idx
			t1 = 80
			t0 *= t1
			acc += t0                  // idx*80

			// 6. A-mul-const 1+2^k: `t1 = 5; t0 *= t1` -> A64 `add d, x, x, lsl #2`
			t0 := idx
			t1 = 5
			t0 *= t1
			acc += t0                  // idx*5

			// 7. S15a/b: `and r, 0x40; je` -> `test r8, 0x40` & `and r, 0x10000; je` -> `test r32, 0x10000`
			t0 := idx
			t0 &= 0x40
			if t0 ~= 0 then
				acc += 4
			end
			t0 := ptr
			t0 &= 0x10000
			if t0 ~= 0 then
				acc += 8
			end

			// 8. A-ubfx: `(x >> 8) & 0xff` -> `ubfx` AND adversarial clamp `(x >> 28) & 0xff` (28+8 > 32!)
			t0 = mem32[stack + frame.buf + 4]
			t0 >>= 8
			t0 &= 0xff
			acc += t0                  // +0x01
			t0:32 = mem32[stack + frame.buf + 4]
			t0:32 >>= 28
			t0:32 &= 0xff
			acc += t0                  // +0x0a (clamped width = 4!)

			// 9. zext32 fold (`add`/`shl` + `t0:32 := t0:32`) + negative guard (`shr` MUST keep upper-bit shift!)
			t0 := ptr
			t0 += idx
			t0:32 := t0:32
			acc += t0
			t0 := ptr
			t0 <<= 4
			t0:32 := t0:32
			acc += t0
			t0 = 0
			t0 -= 1                   // 0xffffffffffffffff
			t0 >>= 32                 // 0x00000000ffffffff (shr depends on upper 32 bits!)
			t0:32 := t0:32
			acc += t0

			// 10. S16 & A-addr-fold: `addr_stack + idx` + byte load, AND adversarial `str t, [t]` guard!
			addr_stack @t0, frame.buf
			t0 += 1
			t0 = mem8[t0]             // loads 0x80 into t0 (rt == t on load!)
			acc += t0
			addr_stack @t0, frame.slot
			mem64[t0] = t0            // stores own address; verify exact readback!
			t1 = mem64[stack + frame.slot]
			addr_stack @t0, frame.slot
			if t1 == t0 then
				acc += 16
			end

			// 11. Rule 7b commutative lea (`mov t0, 0x18; add t0, idx`) + movabs->C7/0 (`movi -2`)
			t0 = 0x18
			t0 += idx
			acc += t0
			movi @t0, 18446744073709551614
			acc += t0                  // -2

			// 12. Branch-over-jmp inversion: `if idx == 0 then goto .skip_add end`
			if idx ~= 0 then
				goto .did_nz
			end
			acc += 999
			.did_nz:
			r0 := acc
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, align 16
			movi @a0, 0x100010005
			a1 = 0x43
			invoke wave2_suite
			addr @a1, out_w2
			mem64[a1] = r0
			a0 = 1
			a2 = 8
			sys_trap lsys.SYS_WRITE
			a0 = 0
			sys_trap lsys.SYS_EXIT
		end
	end
end

emit text
align 4096
text_end:
region bss, address=text_end
	out_w2: reserve u8[16], align=16
mem_end:
end
EOF

for abi in sysv_x64 aapcs64; do
	if "$SAP" check --target "$abi" --opt safe --failures-only --contracts "$TMP/wave2_opt.asm" >/dev/null 2>&1 \
	   && "$SAP" check --target "$abi" --opt max --failures-only --contracts "$TMP/wave2_opt.asm" >/dev/null 2>&1; then
		ok "Wave 2 ($abi): contracts PROVEN under --opt safe & --opt max"
	else
		bad "Wave 2 ($abi): contract violation!"
	fi
done

for opt in none safe max; do
	"$SAP" build --target sysv_x64 --opt "$opt" --list "$TMP/w2_x64_${opt}.lst" "$TMP/wave2_opt.asm" -o "$TMP/w2_x64_${opt}"
	chmod +x "$TMP/w2_x64_${opt}"
	"$TMP/w2_x64_${opt}" > "$TMP/w2_x64_${opt}.out"
	"$SAP" build --target aapcs64 --opt "$opt" --list "$TMP/w2_a64_${opt}.lst" "$TMP/wave2_opt.asm" -o "$TMP/w2_a64_${opt}"
	chmod +x "$TMP/w2_a64_${opt}"
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/w2_a64_${opt}" > "$TMP/w2_a64_${opt}.out"
	fi
done

if cmp -s "$TMP/w2_x64_none.out" "$TMP/w2_x64_safe.out" && cmp -s "$TMP/w2_x64_none.out" "$TMP/w2_x64_max.out"; then
	ok "Wave 2 (x86-64): differential runtime bit-identical across none/safe/max (incl. signed 0x80 & str [t],t guards)"
else
	bad "Wave 2 (x86-64): runtime MISMATCH across none/safe/max!"
fi
if command -v qemu-aarch64 >/dev/null 2>&1; then
	if cmp -s "$TMP/w2_x64_none.out" "$TMP/w2_a64_none.out" \
	   && cmp -s "$TMP/w2_a64_none.out" "$TMP/w2_a64_safe.out" \
	   && cmp -s "$TMP/w2_a64_none.out" "$TMP/w2_a64_max.out"; then
		ok "Wave 2 (AArch64 QEMU): differential runtime bit-identical with x86-64 across none/safe/max"
	else
		bad "Wave 2 (AArch64 QEMU): runtime MISMATCH!"
	fi
fi

# Verify Wave 2 emissions in --opt safe listings!
if grep -qE "cmp byte \[rsp" "$TMP/w2_x64_safe.lst"; then
	ok "Wave 2 x64 S13a: cmp byte [rsp+...], imm emitted under --opt safe"
else
	bad "Wave 2 x64 S13a: missing cmp byte [rsp+...]"
fi
if grep -qE "imul r[a-z0-9]+, r[a-z0-9]+, 0x50" "$TMP/w2_x64_safe.lst" && grep -qE "shl r[a-z0-9]+, 0x5" "$TMP/w2_x64_safe.lst"; then
	ok "Wave 2 x64 S14a/b: pow2->shl and 3-op imul dst, dst, 0x50 emitted under --opt safe"
else
	bad "Wave 2 x64 S14a/b: missing shl 5 or 3-op imul 0x50"
fi
if grep -qE "test [a-z0-9]+, 0x40" "$TMP/w2_x64_safe.lst" && grep -qE "test e[a-z]+|test r[0-9]+d, 0x10000" "$TMP/w2_x64_safe.lst"; then
	ok "Wave 2 x64 S15a/b: and->test8/test32 macro-fusion emitted under --opt safe"
else
	bad "Wave 2 x64 S15a/b: missing test8 or test32"
fi
if grep -qE "4[89] c7 c[0-7] fe ff ff ff" "$TMP/w2_x64_safe.lst"; then
	ok "Wave 2 x64 movabs fix: movi -2u encoded as 7B C7 /0 id (not 10B movabs)"
else
	bad "Wave 2 x64 movabs fix: expected 7B C7 /0 id for movi 18446744073709551614"
fi
if grep -qE "\bubfx " "$TMP/w2_a64_safe.lst"; then
	ok "Wave 2 A64 A-ubfx: ubfx bitfield extract emitted under --opt safe"
else
	bad "Wave 2 A64 A-ubfx: missing ubfx under --opt safe"
fi
if grep -qE "add x[0-9]+, x[0-9]+, x[0-9]+, lsl 5\b|lsl x[0-9]+, x[0-9]+, 5\b" "$TMP/w2_a64_safe.lst" && grep -qE "add x[0-9]+, x[0-9]+, x[0-9]+, lsl 2\b" "$TMP/w2_a64_safe.lst"; then
	ok "Wave 2 A64 A-mul-const: pow2->lsl 5 (+ shifted-add cascade!) and *5->add lsl 2 emitted under --opt safe"
else
	bad "Wave 2 A64 A-mul-const: missing lsl 5 or add lsl 2"
fi
if ! grep -qE "\bcsel " "$TMP/suite_a64_safe.lst"; then
	ok "Wave 2 A64: A3 csel remains gated on --opt max (0 csel in --opt safe)"
else
	bad "Wave 2 A64: unexpected csel emitted under --opt safe"
fi

# Adversarial AArch64 review regression tests (Hydrogen #1/#2 & Neon #2):
# 1. `add x0, x1, x2; ldr d0, [x0]` with x0 LIVE MUST NOT delete `add x0, x1, x2`!
# 2. `mov x1, x0; str x1, [x0, #8]!` MUST NOT rewrite to UNPREDICTABLE `str x0, [x0, #8]!`!
# 3. `and x0, x1, #0x5555555555555555; mov w0, w0` MUST truncate imm to 32-bit `0x55555555`!
cat > "$TMP/a64_adv_guards.asm" <<'EOF'
contract a64_adv_check
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16
a64_adv_check:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(buf: u8[32]), align 16
			// Positive control: matching 64-bit classes and no writeback.
			t1 := a1
			mem64[a0] = t1
			// 1. Writeback store with `mov t, s`: `add s, s, #8; str t, [s]` -> `str t, [s, #8]!`
			//    MUST NOT copy-prop into UNPREDICTABLE `str x9, [x9, #8]!`!
			addr_stack @t0, frame.buf
			t1 := t0
			t0 += 8
			mem64[t0] = t1
			// 2. Negative 64-bit bitmask (-2 = 0xfffffffffffffffe) narrowed by zext32:
			//    MUST truncate imm to u32 `0xfffffffe` for 32-bit AArch64 `and w, w, #imm`!
			t0 := a1
			t0 &= -2
			t0:32 := t0:32
			r0 := a0
			r0 += t0
		end
		ret
	end
end
emit text
EOF
if "$SAP" build --target aapcs64 --opt safe --list "$TMP/a64_adv.lst" "$TMP/a64_adv_guards.asm" -o "$TMP/a64_adv.bin" >/dev/null 2>&1 \
   && "$SAP" check --target aapcs64 --opt safe --failures-only --contracts "$TMP/a64_adv_guards.asm" >/dev/null 2>&1; then
	ok "Wave 2 A64 adversarial guards: 64-bit bitmask zext32 & writeback build+prove cleanly"
else
	bad "Wave 2 A64 adversarial guards: build or contract check FAILED!"
fi
if grep -qE "and w[0-9]+, w[0-9]+, 0xfffffffe\b" "$TMP/a64_adv.lst"; then
	ok "Wave 2 A64 adversarial guard: negative 64-bit bitmask (-2) truncated cleanly to 32-bit 0xfffffffe"
else
	bad "Wave 2 A64 adversarial guard: expected narrowed 32-bit and 0xfffffffe"
fi
if grep -qF 'str x1, [x0]' "$TMP/a64_adv.lst"; then
	ok "A64 store copy propagation reads the previous operand's register class"
else
	bad "A64 store copy propagation missed a matching 64-bit register class"
fi
if ! grep -qE "str (x[0-9]+), \[\1, .*\]!" "$TMP/a64_adv.lst"; then
	ok "Wave 2 A64 adversarial guard: zero UNPREDICTABLE str Xt, [Xt, #imm]!"
else
	bad "Wave 2 A64 adversarial guard: emitted UNPREDICTABLE str Xt, [Xt, #imm]!"
fi

# Issue #245 guards:
# 1. AArch64 stp/ldp requires 16-byte aligned min_off (never emits misaligned `[sp, 8]` pair!)
# 2. AArch64 --opt max rotated while loop body starts on a 16-byte boundary (VA & 15 == 0)
cat > "$TMP/a64_245_guard.asm" <<'EOF'
contract a64_245_stp_align
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16
a64_245_stp_align:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(p0: u64, p1: u64, p2: u64, p3: u64), align 16
			// Aligned pair [sp+0, sp+8] -> stp/ldp ALLOWED
			mem64[stack + frame.p0] = a0
			mem64[stack + frame.p1] = a1
			// Misaligned pair [sp+8, sp+16] (min_off=8, 8 mod 16) -> MUST NOT fuse to stp/ldp!
			mem64[stack + frame.p1] = a1
			mem64[stack + frame.p2] = a0
			t0 = mem64[stack + frame.p1]
			t1 = mem64[stack + frame.p2]
			r0 := t0
			r0 += t1
		end
		ret
	end
end
emit text
EOF
"$SAP" build --target aapcs64 --opt safe --list "$TMP/a64_245.lst" "$TMP/a64_245_guard.asm" -o "$TMP/a64_245.bin"
if ! grep -qE "(stp|ldp) .*\[sp, (8|0x8)\]" "$TMP/a64_245.lst"; then
	ok "issue #245: AArch64 stp/ldp skips misaligned 8-mod-16 [sp, 8] pair (no L1D/cacheline split)"
else
	bad "issue #245: emitted misaligned stp/ldp [sp, 8]!"
fi
if command -v llvm-objdump >/dev/null 2>&1; then
	if ! llvm-objdump -d "$TMP/loop_236_a64.o" | grep -qE '\bnop\b'; then
		ok "issue #247: AArch64 --opt max rotates while loops without per-while NOP bloat"
	else
		bad "issue #247: AArch64 --opt max emitted unexpected NOP padding in rotated while loop!"
	fi
fi

# ---- Issue #246: Same-block stack store-to-load forwarding (Rule A-SLF & Rule S-SLF) ----
cat > "$TMP/slf_246.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end)

region text
	align 4
	slf_check:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			frame locals(s0: u64, s1: u64, w0: u32, pad: u32), align 16
				// 1. 64-bit same-reg roundtrip -> drop redundant load
				t0 := a0
				mem64[stack + frame.s0] = t0
				t0 = mem64[stack + frame.s0]
				// 2. 64-bit diff-reg roundtrip -> forward via mov (preserve stack slot)
				mem64[stack + frame.s1] = t0
				t1 = mem64[stack + frame.s1]
				// 3. 32-bit same-reg roundtrip with dirty upper 32 bits -> MUST zero-extend upper 32 bits!
				// a1 = 0x12345678_AABBCCDD -> after store32 + load32, a1 MUST be 0x00000000_AABBCCDD!
				mem32[stack + frame.w0] = a1:32
				a1:32 = mem32[stack + frame.w0]
				// Combine: t0 + t1 + a1 + later reload of s0 (proving store stayed live!) + s1
				r0 := t0
				r0 += t1
				r0 += a1
				t0 = mem64[stack + frame.s0]
				r0 += t0
				t1 = mem64[stack + frame.s1]
				r0 += t1
			end
			ret
		end

	align 4
	slf_label_barrier:
		do
			let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
			frame locals(s0: u64, s1: u64), align 16
				// Label-separated store/load MUST NOT fold across label!
				mem64[stack + frame.s0] = a0
				.mid:
				t0 = mem64[stack + frame.s0]
				r0 := t0
			end
			ret
		end

	align 4
	_start:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
			movi @a0, 0x100
			movi @a1, 0x12345678AABBCCDD
			invoke slf_check
			// Expected: 4 * 0x100 + 0x00000000AABBCCDD = 0x00000000AABBDD0D -> wait: 0x400 + 0xAABBCCDD = 0xAABB D0DD
			movi @t0, 0x00000000AABBD0DD
			if r0 ~= t0 then
				a0 = 1
				invoke proc.exit
			end
			movi @a0, 42
			invoke slf_label_barrier
			if r0 ~= 42 then
				a0 = 2
				invoke proc.exit
			end
			a0 = 0
			invoke proc.exit
		end
end
emit text
emit proc.text
align 4096
text_end:
EOF
"$SAP" build --target sysv_x64 --opt safe --list "$TMP/slf_246_x64.lst" "$TMP/slf_246.asm" -o "$TMP/slf_246_x64.bin"
"$SAP" build --target aapcs64  --opt safe --list "$TMP/slf_246_a64.lst" "$TMP/slf_246.asm" -o "$TMP/slf_246_a64.bin"
chmod +x "$TMP/slf_246_x64.bin" "$TMP/slf_246_a64.bin"
if "$TMP/slf_246_x64.bin"; then
	ok "issue #246: x86-64 --opt safe Rule S-SLF runtime semantics (incl. 32-bit zero-ext & live stack)"
else
	bad "issue #246: x86-64 --opt safe Rule S-SLF runtime check failed!"
fi
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	if "$QEMU_A64" "$TMP/slf_246_a64.bin"; then
		ok "issue #246: AArch64 --opt safe Rule A-SLF runtime semantics (incl. 32-bit zero-ext & live stack)"
	else
		bad "issue #246: AArch64 --opt safe Rule A-SLF runtime check failed!"
	fi
fi
# Verify adjacent store+reload of [sp+0] / [rsp+0] inside slf_check was eliminated (leaving only the later reload!)
if [ "$(awk '/slf_check:/,/slf_label_barrier:/' "$TMP/slf_246_a64.lst" | grep -cE 'ldr\s+x[0-9]+,\s*\[sp\]')" -eq 1 ]; then
	ok "issue #246: AArch64 Rule A-SLF dropped adjacent str x, [sp]; ldr x, [sp] roundtrip"
else
	bad "issue #246: AArch64 Rule A-SLF did not drop adjacent str/ldr [sp] roundtrip!"
fi
if [ "$(awk '/slf_check:/,/slf_label_barrier:/' "$TMP/slf_246_x64.lst" | grep -cE 'mov\s+r[0-9a-z]+,\s*qword \[rsp\]')" -eq 1 ] \
   || [ "$(awk '/slf_check:/,/slf_label_barrier:/' "$TMP/slf_246_x64.lst" | grep -cE 'mov\s+r[0-9a-z]+,\s*qword \[rsp\]')" -eq 0 ]; then
	ok "issue #246: x86-64 Rule S-SLF dropped adjacent mov [rsp], r; mov r, [rsp] roundtrip"
else
	bad "issue #246: x86-64 Rule S-SLF did not drop adjacent mov [rsp]/mov r,[rsp] roundtrip!"
fi
# Verify label-separated load in slf_label_barrier was preserved
if awk '/slf_label_barrier:/,/_start:/' "$TMP/slf_246_a64.lst" | grep -qE 'ldr\s+x[0-9]+,\s*\[sp\]'; then
	ok "issue #246: AArch64 Rule A-SLF preserves label-separated str/ldr across .mid:"
else
	bad "issue #246: AArch64 Rule A-SLF illegally folded across label .mid:!"
fi

# ============================================================================
# Wave 3: S17e/3d copy-prop-rhs, S16-lea-add, 2b-shr/A-zext32-lsr,
#         S-and-all1/A-and-all1, and S/A-dead-zext-store (+ adversarial guards)
# ============================================================================
cat > "$TMP/wave3_opt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

contract w3_folds
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract w3_adversarial
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// Exercises S17e/3d, S16-lea-add, 2b-shr/A-zext32-lsr, S/A-and-all1, S/A-dead-zext-store
w3_folds:
	do
		let p @ abi.arg0, off @ abi.arg1, val @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(tmp: u64), align 16
			// S17e + S16-lea-add (x64) / Rule 3d (A64): p + (off + 1)
			t0 := off
			t0 += 1
			t1 := p
			t0 += t1
			mem64[stack + frame.tmp] = t0

			// Dead zext8 before adjacent mem8 store
			t0 := val
			t0 = zext8(t0)
			mem8[p + off] = t0

			// Dead zext8 across 1 non-interfering reload + mem8 store
			t0 := val
			t0 >>= 8
			t0 = zext8(t0)
			t1 = mem64[stack + frame.tmp]
			mem8[t1] = t0

			// Dead zext16 before adjacent mem16 store
			t0 := val
			t0 >>= 16
			t0 = zext16(t0)
			mem16[p + 2] = t0

			// 2b-shr / A-zext32-lsr: shr by 32 followed by redundant 32-bit zero-ext
			t0 := val
			t0 >>= 32
			t0:32 := t0:32
			mem64[stack + frame.tmp] = t0

			// S-and-all1 / A-and-all1: & 0xffffffff followed by 32-bit zero-ext
			t0 := val
			movi @t1, 0xffffffff
			t0 &= t1
			t0:32 := t0:32

			// S17e/A-copy-prop-cmp
			t1 = mem64[stack + frame.tmp]
			if t0 <u t1 then
				t0 += t1
			else
				t0 ^= t1
			end
			r0 := t0
		end
		ret
	end

// Adversarial cases that MUST NOT mis-fold!
w3_adversarial:
	do
		let p @ abi.arg0, val @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let acc @ abi.s0
		frame save abi.s0, align 16
			acc = 0
			// 1. shr by 31 leaves bit 32 set when bit 63 is 1 -> zext32 MUST be kept!
			t0 := val
			t0 >>= 31
			t0:32 := t0:32
			acc += t0

			// 2. zext8 value is LIVE after mem8 store -> zext8 MUST be kept!
			t0 := val
			t0 = zext8(t0)
			mem8[p] = t0
			acc += t0

			// 3. lea dst, [base + 1]; add dst, dst (idx == dst!) -> MUST NOT fold to lea [base + dst + 1]!
			t0 := val
			t0 &= 0xff
			t0 += 1
			t0 += t0
			acc += t0

			r0 := acc
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0
		frame save abi.s0, locals(buf: u8[16]), align 16
			addr_stack @st, frame.buf
			a0 := st
			a1 = 0
			movi @a2, 0x0000000211223344
			invoke w3_folds
			// lo=0x11223344, hi=2 -> !(lo <u hi) -> lo ^ hi = 0x11223346
			movi @t0, 0x11223346
			if r0 ~= t0 then
				a0 = 1
				invoke proc.exit
			end
			// Verify bytes stored: buf[0]=0x44, buf[1]=0x33, buf[2]=0x22, buf[3]=0x11
			t0 = mem32[st]
			movi @t1, 0x11223344
			if t0 ~= t1 then
				a0 = 2
				invoke proc.exit
			end

			// Adversarial: val = 0x8000000000000105
			// 1: (val >> 31) as u32 = 0 (NOT 0x100000000!)
			// 2: zext8(val) = 0x05 (NOT 0x8000000000000105!)
			// 3: ((0x05) + 1) * 2 = 12 (NOT 11!)
			// total = 0 + 5 + 12 = 17
			a0 := st
			movi @a1, 0x8000000000000105
			invoke w3_adversarial
			if r0 ~= 17 then
				a0 = 3
				invoke proc.exit
			end
			t0 = mem8[st]
			if t0 ~= 5 then
				a0 = 4
				invoke proc.exit
			end

			a0 = 0
			invoke proc.exit
		end
	end

emit proc.text
align 4096
text_end:
mem_end:
EOF

if "$SAP" check --target sysv_x64 --opt safe --contracts "$TMP/wave3_opt.asm" >/dev/null 2>&1 \
   && "$SAP" check --target sysv_x64 --opt max --contracts "$TMP/wave3_opt.asm" >/dev/null 2>&1; then
	ok "Wave 3 (sysv_x64): contracts PROVEN under --opt safe & --opt max"
else
	bad "Wave 3 (sysv_x64): contract check failed!"
fi
if "$SAP" check --target aapcs64 --opt safe --contracts "$TMP/wave3_opt.asm" >/dev/null 2>&1 \
   && "$SAP" check --target aapcs64 --opt max --contracts "$TMP/wave3_opt.asm" >/dev/null 2>&1; then
	ok "Wave 3 (aapcs64): contracts PROVEN under --opt safe & --opt max"
else
	bad "Wave 3 (aapcs64): contract check failed!"
fi

"$SAP" build --target sysv_x64 --opt none "$TMP/wave3_opt.asm" -o "$TMP/w3_x64_none"
"$SAP" build --target sysv_x64 --opt safe --list "$TMP/w3_x64_safe.lst" "$TMP/wave3_opt.asm" -o "$TMP/w3_x64_safe"
"$SAP" build --target sysv_x64 --opt max  --list "$TMP/w3_x64_max.lst"  "$TMP/wave3_opt.asm" -o "$TMP/w3_x64_max"
"$SAP" build --target aapcs64  --opt safe --list "$TMP/w3_a64_safe.lst" "$TMP/wave3_opt.asm" -o "$TMP/w3_a64_safe"
"$SAP" build --target aapcs64  --opt max  --list "$TMP/w3_a64_max.lst"  "$TMP/wave3_opt.asm" -o "$TMP/w3_a64_max"
chmod +x "$TMP/w3_x64_none" "$TMP/w3_x64_safe" "$TMP/w3_x64_max" "$TMP/w3_a64_safe" "$TMP/w3_a64_max"

if "$TMP/w3_x64_none" && "$TMP/w3_x64_safe" && "$TMP/w3_x64_max"; then
	ok "Wave 3 (x86-64): differential runtime pass across none/safe/max (incl. shr31/live-zext8/add-self guards)"
else
	bad "Wave 3 (x86-64): runtime verification failed!"
fi
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	if "$QEMU_A64" "$TMP/w3_a64_safe" && "$QEMU_A64" "$TMP/w3_a64_max"; then
		ok "Wave 3 (aapcs64): runtime pass under safe/max (incl. lsr31/live-uxtb guards)"
	else
		bad "Wave 3 (aapcs64): runtime verification failed!"
	fi
fi
if awk '/w3_folds:/,/w3_adversarial:/' "$TMP/w3_x64_safe.lst" | grep -E 'lea\s+r[0-9a-z]+,\s*\[rsi \+ rdi( \* 1)? \+ (0x)?1\]' >/dev/null; then
	ok "Wave 3 x64 S17e+S16-lea-add: folded mov+add into 3-component lea [rsi + rdi + 1]"
else
	bad "Wave 3 x64 S17e+S16-lea-add: expected folded lea in w3_folds!"
fi
if ! awk '/w3_folds:/,/w3_adversarial:/' "$TMP/w3_x64_safe.lst" | grep -E '\bmovzx\b' >/dev/null; then
	ok "Wave 3 x64 S-dead-zext-store: eliminated adjacent & across-reload movzx before byte/word stores"
else
	bad "Wave 3 x64 S-dead-zext-store: unexpected movzx remained in w3_folds!"
fi
if ! awk '/w3_folds:/,/w3_adversarial:/' "$TMP/w3_a64_safe.lst" | grep -E '\b(uxtb|uxth)\b' >/dev/null; then
	ok "Wave 3 A64 A-dead-zext-store: eliminated adjacent & across-reload uxtb/uxth before strb/strh"
else
	bad "Wave 3 A64 A-dead-zext-store: unexpected uxtb/uxth remained in w3_folds!"
fi
if ! awk '/w3_folds:/,/w3_adversarial:/' "$TMP/w3_a64_safe.lst" | grep -E '0xffffffff|4294967295' >/dev/null; then
	ok "Wave 3 A64 A-and-all1: folded mov #0xffffffff + and W into mov W"
else
	bad "Wave 3 A64 A-and-all1: unexpected 0xffffffff mask remained in w3_folds!"
fi

# ============================================================================
# Issue #275: AArch64 `addr` (both native `addr xN, sym` in std/bifrost/drivers/cpu_pixel.hydro
# and portable `addr @r, sym`) across a >1.5 MiB .text -> .rodata gap with
# `fill`/`align` padding MUST stay `adrp+add` under --opt safe & --opt max
# (never relaxed to out-of-range +-1 MiB `adr`).
# ============================================================================
cat > "$TMP/a64_addr_275.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/bifrost/drivers/cpu_pixel.hydro" as px

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)
emit px.text

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(src: u8[16], dst: u8[64]), align 16
			// Input pixel: R=255, G=0, B=128, A=255 -> RGBA8 = 0xff8000ff
			movi @t0, 0xff8000ff
			mem32[stack + frame.src] = t0
			addr_stack @a0, frame.dst
			addr_stack @a1, frame.src
			a2 = 1
			invoke px.rgba8_srgb_to_f32x4
			// Verify R == 1.0f (0x3f800000), G == 0.0f (0), B == 0x3e5d0a89, A == 1.0f (0x3f800000)
			t0:32 = mem32[stack + frame.dst + 0]
			movi @t1, 0x3f800000
			if t0 ~= t1 then
				r0 = 1
				goto .done
			end
			t0:32 = mem32[stack + frame.dst + 4]
			if t0 ~= 0 then
				r0 = 2
				goto .done
			end
			t0:32 = mem32[stack + frame.dst + 8]
			movi @t1, 0x3e5d0a89
			if t0 ~= t1 then
				r0 = 3
				goto .done
			end
			// Portable `addr @t0, far_magic` across >1.5 MiB gap
			addr @t0, far_magic
			t0:32 = mem32[t0]
			movi @t1, 0x12345678
			if t0 ~= t1 then
				r0 = 4
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

// >1.5 MiB gap with alignment padding between .text and .rodata
fill 0x180000, 0
align 4096
emit px.rodata
align 16
far_magic:
	dword 0x12345678

align hex.PAGE_SIZE
text_end:
emit hex.footer
mem_end:
EOF

for opt in none safe max; do
	if "$SAP" build --target aapcs64 --no-prune --opt "$opt" --list "$TMP/a64_275_${opt}.lst" "$TMP/a64_addr_275.asm" -o "$TMP/a64_275_${opt}" >/dev/null 2>&1; then
		chmod +x "$TMP/a64_275_${opt}"
		ok "issue #275: AArch64 >1.5 MiB addr + std/bifrost/drivers/cpu_pixel.hydro builds cleanly under --opt $opt"
	else
		bad "issue #275: AArch64 >1.5 MiB addr + std/bifrost/drivers/cpu_pixel.hydro failed under --opt $opt!"
	fi
done
if grep -q "adrp " "$TMP/a64_275_safe.lst"; then
	ok "issue #275: std/bifrost/drivers/cpu_pixel.hydro keeps adrp+add under --opt safe (never OOB adr)"
else
	bad "issue #275: std/bifrost/drivers/cpu_pixel.hydro did not emit adrp under --opt safe!"
fi
if command -v "$QEMU_A64" >/dev/null 2>&1; then
	if "$QEMU_A64" "$TMP/a64_275_none" && "$QEMU_A64" "$TMP/a64_275_safe" && "$QEMU_A64" "$TMP/a64_275_max"; then
		ok "issue #275: AArch64 >1.5 MiB std/bifrost/drivers/cpu_pixel.hydro + portable addr runtime pass under qemu-aarch64 (none/safe/max)"
	else
		bad "issue #275: AArch64 >1.5 MiB runtime check failed under qemu-aarch64!"
	fi
fi

echo "=== Summary: $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
