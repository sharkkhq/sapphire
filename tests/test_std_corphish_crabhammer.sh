#!/usr/bin/env bash
# tests/test_std_corphish_crabhammer.sh — Dual-Arch Verification Suite for std/compress/corphish/crabhammer.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
MOD="std/compress/corphish/crabhammer.hydro"
TMP="$(mktemp -d /tmp/opencode/test_std_corphish_crabhammer.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_corphish_crabhammer.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/corphish/crabhammer.hydro" as chm
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: $MOD contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -q 'abi\.s5'; then
	echo "FAIL: $MOD touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on all 4 ABIs; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$MOD" 2>&1)
printf '%s\n' "$out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out"
	echo "FAIL: direct 4-ABI check failed on $MOD"
	exit 1
fi
echo "PASS: direct 4-ABI proof + lint + fmt passed with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs (rans + format + entropy + crabhammer) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/enc/rans.hydro" as rans
import "std/compress/corphish/format.hydro" as fmt
import "std/compress/corphish/entropy.hydro" as ent
import "std/compress/corphish/crabhammer.hydro" as chm

org 0x400000

emit rans.text
emit fmt.text
emit ent.text
emit chm.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/corphish/crabhammer.hydro" as chm

region text
export function check_crabhammer_ffi(p: *const chm.CrabHammerParams): usize
	local es: usize = chm.enc_scratch_size(131072)
	local ds: usize = chm.dec_scratch_size(131072)
	local n1, ok1 = chm.encode_quantum(p)
	local n2, ok2 = chm.decode_quantum(p)
	if ok1 and ok2 then
		return es + ds + n1 + n2
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed."
fi

echo "=== 5. Build Dual-Arch Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/rans.hydro" as rans
import "std/compress/corphish/format.hydro" as fmt
import "std/compress/corphish/entropy.hydro" as ent
import "std/compress/corphish/crabhammer.hydro" as chm

BASE = 0x400000
org BASE

IN_CAP      = 262144
COMP_CAP    = 262144
OUT_CAP     = 262144
SCRATCH_CAP = 2621440
BSS_TOTAL   = IN_CAP + COMP_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit rans.text
emit fmt.text
emit ent.text
emit chm.text

// Modes (argv[1][0]):
//   'S': verify dec_scratch_size(1 << qlog) <= fmt.decompress_scratch_size(qlog) for qlog 15..20
//   'E': encode stdin (effort = argv[2][0] - '0', qflags = hex byte argv[3] or 0) -> stdout: [u32 chosen_qflags][comp_bytes]
//   'D': decode stdin (qflags = argv[2] decimal 0..255, expected_len = argv[3] decimal) -> stdout: decoded bytes (exit 2 on reject)
//   'X': cross-quantum 2x64KiB test (hist_pos=65536, persistent rep[0..6]) -> exit 0 on byte-exact round-trip
//   'O': >=65536 offset test (128 KiB with match at offset 79000) -> exit 0 on round-trip & compression
//   'A': adversarial suite (invalid ctx_mode 6/7, order-1 OOB bomb, unused trailing ctx byte, off==0, off>hist_pos, truncated, dst_cap too small) -> exit 0 iff ALL rejected

_parse_dec:
	do
		let s_in @ abi.arg0, s @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		s := s_in
		r0 = 0
		if s == 0 then
			ret
		end
		while s ~= 0 do
			t0 = mem8[s]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t0 -= 48
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			r0 += t0
			s += 1
		end
		ret
	end

_read_all:
	do
		let buf_in @ abi.arg0, cap_in @ abi.arg1
		let buf @ abi.s0, cap @ abi.s1, got @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			cap := cap_in
			got = 0
			while got <u cap do
				a0 = 0
				a1 := buf
				a1 += got
				a2 := cap
				a2 -= got
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				got += r0
			end
			r0 := got
		end
		ret
	end

_write_all:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1
		let buf @ abi.s0, len @ abi.s1, sent @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			len := len_in
			sent = 0
			while sent <u len do
				a0 = 1
				a1 := buf
				a1 += sent
				a2 := len
				a2 -= sent
				sys_trap sys.SYS_WRITE
				if r0 <=s 0 then
					break
				end
				sent += r0
			end
		end
		ret
	end

_exit:
	do
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let mode @ abi.s0, arg2_p @ abi.s1, arg3_p @ abi.s2, bss @ abi.s3, slen @ abi.s4

		// argc = [sp], argv[1] = [sp+16], argv[2] = [sp+24], argv[3] = [sp+32]
		if_arch x86
			mov rax, [rsp + 16]
			mov rbx, [rsp + 24]
			mov rcx, [rsp + 32]
		else
			ldr x0, [sp, #16]
			ldr x1, [sp, #24]
			ldr x2, [sp, #32]
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p: u64[11], qf_out: u64, rep_a: u32[8], rep_b: u32[8], tmp_len: u64), align 16
			if_arch x86
				mov @t0, rax
				mov @arg2_p, rbx
				mov @arg3_p, rcx
			else
				mov @t0, x0
				mov @arg2_p, x1
				mov @arg3_p, x2
			end
			mode = mem8[t0]
			addr.near @bss, bss_base

			// ---- Mode 'S': scratch bound verification ----
			if mode == 83 then
				t0 = 15
				while t0 <=u 20 do
					a0 = 1
					t1 = 0
					while t1 <u t0 do
						a0 <<= 1
						t1 += 1
					end
					mem64[stack + frame.tmp_len] = t0
					invoke chm.dec_scratch_size
					slen := r0
					a0 = mem64[stack + frame.tmp_len]
					invoke fmt.decompress_scratch_size
					if slen >u r0 then
						a0 = 10
						invoke _exit
					end
					t0 = mem64[stack + frame.tmp_len]
					t0 += 1
				end
				a0 = 0
				invoke _exit
			end

			// ---- Mode 'E': encode stdin -> [u32 chosen_qflags][comp_bytes] ----
			if mode == 69 then
				a0 := bss
				movi @a1, IN_CAP
				invoke _read_all
				slen := r0

				a0 := arg2_p
				invoke _parse_dec
				mem64[stack + frame.tmp_len] = r0

				a0 := arg3_p
				invoke _parse_dec
				t1 := r0

				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				mem64[a0 + chm.CrabHammerParams.src_len] = slen
				t0 := bss
				movi @a1, IN_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @a1, COMP_CAP
				mem64[a0 + chm.CrabHammerParams.dst_cap] = a1
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				movi @a1, SCRATCH_CAP
				mem64[a0 + chm.CrabHammerParams.scratch_len] = a1
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
				t0 = mem64[stack + frame.tmp_len]
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				mem32[a0 + chm.CrabHammerParams.qflags] = t1
				addr_stack @t0, frame.qf_out
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.encode_quantum
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				slen := r0

				addr_stack @a0, frame.qf_out
				a1 = 4
				invoke _write_all

				a0 := bss
				movi @t0, IN_CAP
				a0 += t0
				a1 := slen
				invoke _write_all

				a0 = 0
				invoke _exit
			end

			// ---- Mode 'D': decode stdin -> stdout ----
			if mode == 68 then
				a0 := bss
				movi @a1, IN_CAP
				invoke _read_all
				slen := r0

				a0 := arg2_p
				invoke _parse_dec
				mem64[stack + frame.qf_out] = r0

				a0 := arg3_p
				invoke _parse_dec
				mem64[stack + frame.tmp_len] = r0

				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				mem64[a0 + chm.CrabHammerParams.src_len] = slen
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				t0 = mem64[stack + frame.tmp_len]
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				movi @a1, SCRATCH_CAP
				mem64[a0 + chm.CrabHammerParams.scratch_len] = a1
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				t0 = mem64[stack + frame.qf_out]
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.decode_quantum
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				slen := r0

				a0 := bss
				movi @t0, IN_CAP + COMP_CAP
				a0 += t0
				a1 := slen
				invoke _write_all

				a0 = 0
				invoke _exit
			end

			// ---- Mode 'X': Cross-quantum 2x64KiB with hist_pos=65536 & persistent rep[0..6] ----
			if mode == 88 then
				// Fill IN[0..131072): Q0 = structured pattern, Q1 = shifted copy of Q0 + deltas
				t0 = 0
				movi @t1, 65536
				while t0 <u t1 do
					a0 := t0
					a1 = 37
					a0 *= a1
					a1 = 90
					a0 ^= a1
					a0 &= 255
					mem8[bss + t0] = a0
					t0 += 1
				end
				// Q1[0..65536) repeats chunks from Q0 (cross-quantum matches!)
				t0 = 0
				while t0 <u t1 do
					a0 := t0
					a0 &= 4095
					a1 := a0
					a1 += 1024
					a2 = mem8[bss + a1]
					a1 := t0
					a1 += t1
					mem8[bss + a1] = a2
					t0 += 1
				end

				// Init rep_a = {1, 4, 8, 12, 16, 24, 32}
				addr_stack @a1, frame.rep_a
				t0 = 1
				mem32[a1] = t0
				t0 = 4
				mem32[a1 + 4] = t0
				t0 = 8
				mem32[a1 + 8] = t0
				t0 = 12
				mem32[a1 + 12] = t0
				t0 = 16
				mem32[a1 + 16] = t0
				t0 = 24
				mem32[a1 + 20] = t0
				t0 = 32
				mem32[a1 + 24] = t0

				// Encode Q0 (65536B, hist_pos=0)
				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				movi @t0, 65536
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 := bss
				movi @a2, IN_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @t0, 131072
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 := bss
				movi @a2, IN_CAP + COMP_CAP + OUT_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				movi @t0, SCRATCH_CAP
				mem64[a0 + chm.CrabHammerParams.scratch_len] = t0
				mem64[a0 + chm.CrabHammerParams.hist_base] = bss
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = a1
				t0 = 7
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				t0 = 0
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				addr_stack @t0, frame.qf_out
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.encode_quantum
				if r1 == 0 then
					a0 = 21
					invoke _exit
				end
				slen := r0

				// Decode Q0 into OUT[0..65536) with rep_b
				addr_stack @a1, frame.rep_b
				t0 = 1
				mem32[a1] = t0
				t0 = 4
				mem32[a1 + 4] = t0
				t0 = 8
				mem32[a1 + 8] = t0
				t0 = 12
				mem32[a1 + 12] = t0
				t0 = 16
				mem32[a1 + 16] = t0
				t0 = 24
				mem32[a1 + 20] = t0
				t0 = 32
				mem32[a1 + 24] = t0

				addr_stack @a0, frame.p
				t0 := bss
				movi @a2, IN_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.src] = t0
				mem64[a0 + chm.CrabHammerParams.src_len] = slen
				t0 := bss
				movi @a2, IN_CAP + COMP_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @t1, 65536
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t1
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				t1 = 0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t1
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = a1
				t1 = mem32[stack + frame.qf_out]
				mem32[a0 + chm.CrabHammerParams.qflags] = t1
				invoke chm.decode_quantum
				if r1 == 0 then
					a0 = 22
					invoke _exit
				end

				// Encode Q1 (65536B at bss+65536, hist_base=bss, hist_pos=65536, persistent rep_a)
				addr_stack @a0, frame.p
				t0 := bss
				movi @a2, 65536
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.src] = t0
				mem64[a0 + chm.CrabHammerParams.src_len] = a2
				t0 := bss
				movi @a2, IN_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @t0, 131072
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				mem64[a0 + chm.CrabHammerParams.hist_base] = bss
				movi @t0, 65536
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				addr_stack @a1, frame.rep_a
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = a1
				t0 = 7
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				t0 = 0
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				addr_stack @t0, frame.qf_out
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.encode_quantum
				if r1 == 0 then
					a0 = 23
					invoke _exit
				end
				slen := r0

				// Decode Q1 into OUT+65536 with hist_base=OUT, hist_pos=65536, persistent rep_b
				addr_stack @a0, frame.p
				t0 := bss
				movi @a2, IN_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.src] = t0
				mem64[a0 + chm.CrabHammerParams.src_len] = slen
				t0 := bss
				movi @a2, IN_CAP + COMP_CAP
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				movi @a2, 65536
				t0 += a2
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				mem64[a0 + chm.CrabHammerParams.dst_cap] = a2
				mem64[a0 + chm.CrabHammerParams.hist_pos] = a2
				addr_stack @a1, frame.rep_b
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = a1
				t1 = mem32[stack + frame.qf_out]
				mem32[a0 + chm.CrabHammerParams.qflags] = t1
				invoke chm.decode_quantum
				if r1 == 0 then
					a0 = 24
					invoke _exit
				end

				// Verify ALL 131072 bytes match!
				t0 = 0
				movi @t1, 131072
				a0 := bss
				movi @a1, IN_CAP + COMP_CAP
				a0 += a1
				while t0 <u t1 do
					a1 = mem8[bss + t0]
					a2 = mem8[a0 + t0]
					if a1 ~= a2 then
						a0 = 25
						invoke _exit
					end
					t0 += 1
				end

				a0 = 0
				invoke _exit
			end

			// ---- Mode 'O': >= 65536 offset test (128 KiB with match at offset 79000) ----
			if mode == 79 then
				// Fill 131072B with LCG pseudo-random bytes
				t0 = 0
				movi @a1, 0x12345678
				movi @t1, 131072
				while t0 <u t1 do
					movi @a2, 1103515245
					a1 *= a2
					movi @a2, 12345
					a1 += a2
					a2 := a1
					a2 >>= 16
					a2 &= 255
					mem8[bss + t0] = a2
					t0 += 1
				end
				// Copy 4096 bytes from [1000..5096) to [80000..84096) => exact offset 79000 (>= 65536)!
				t0 = 0
				movi @t1, 4096
				while t0 <u t1 do
					a0 := t0
					a0 += 1000
					a2 = mem8[bss + a0]
					a0 := t0
					movi @a1, 80000
					a0 += a1
					mem8[bss + a0] = a2
					t0 += 1
				end

				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				movi @t0, 131072
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 := bss
				movi @a1, IN_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @a1, COMP_CAP
				mem64[a0 + chm.CrabHammerParams.dst_cap] = a1
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				movi @a1, SCRATCH_CAP
				mem64[a0 + chm.CrabHammerParams.scratch_len] = a1
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
				t0 = 5
				mem32[a0 + chm.CrabHammerParams.effort] = t0
				t0 = 0
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				addr_stack @t0, frame.qf_out
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
				invoke chm.encode_quantum
				if r1 == 0 then
					a0 = 31
					invoke _exit
				end
				slen := r0
				// Must actually compress the 4096B distant match (comp_len < 130000)!
				movi @t0, 130000
				if slen >=u t0 then
					a0 = 32
					invoke _exit
				end

				// Decode & verify byte-exact
				addr_stack @a0, frame.p
				t0 := bss
				movi @a1, IN_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.src] = t0
				mem64[a0 + chm.CrabHammerParams.src_len] = slen
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				movi @a1, 131072
				mem64[a0 + chm.CrabHammerParams.dst_cap] = a1
				t0 = mem32[stack + frame.qf_out]
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 == 0 then
					a0 = 33
					invoke _exit
				end

				t0 = 0
				movi @t1, 131072
				a0 := bss
				movi @a1, IN_CAP + COMP_CAP
				a0 += a1
				while t0 <u t1 do
					a1 = mem8[bss + t0]
					a2 = mem8[a0 + t0]
					if a1 ~= a2 then
						a0 = 34
						invoke _exit
					end
					t0 += 1
				end

				a0 = 0
				invoke _exit
			end

			// ---- Mode 'A': Adversarial Decoder Rejection Suite ----
			if mode == 65 then
				// Common setup pointers
				addr_stack @a0, frame.p
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.dst] = t0
				t0 := bss
				movi @a1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += a1
				mem64[a0 + chm.CrabHammerParams.scratch] = t0
				movi @a1, SCRATCH_CAP
				mem64[a0 + chm.CrabHammerParams.scratch_len] = a1
				t0 = 0
				mem64[a0 + chm.CrabHammerParams.hist_base] = t0
				mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
				mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
				mem64[a0 + chm.CrabHammerParams.qflags_out] = t0

				// A1: Invalid LIT_CTX_MODE = 6 (qflags = 12) and 7 (qflags = 14)
				mem64[a0 + chm.CrabHammerParams.src] = bss
				t0 = 16
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 = 12
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 41
					invoke _exit
				end
				addr_stack @a0, frame.p
				t0 = 14
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 42
					invoke _exit
				end

				// A2: Order-1 context OOB bomb (ctx_mode = 4 => 4 contexts; qflags = 8)
				// tokens = RAW(1): [0x80] (lit_len=2, ml_code=0, off_code=0)
				// lit[0] = RAW(1): [0x00] (prev_byte=0 => next ctx is ALSO 0, which is now exhausted!)
				// lit[1] = RAW(1): [0x41]
				// lit[2] = RAW(0), lit[3] = RAW(0)
				// off_lo = RAW(0), off_hi = RAW(0), off_ext = ULEB(0), lit_ex = RAW(0), ml_ex = RAW(0)
				t0 = 0
				mem8[bss + 0] = t0
				t0 = 1
				mem8[bss + 1] = t0
				t0 = 128
				mem8[bss + 2] = t0
				// lit[0]: 0, 1, 0x00
				t0 = 0
				mem8[bss + 3] = t0
				t0 = 1
				mem8[bss + 4] = t0
				t0 = 0
				mem8[bss + 5] = t0
				// lit[1]: 0, 1, 0x41
				t0 = 0
				mem8[bss + 6] = t0
				t0 = 1
				mem8[bss + 7] = t0
				t0 = 65
				mem8[bss + 8] = t0
				// lit[2], lit[3], off_lo, off_hi: 4x [0,0] = 8 bytes (9..16)
				// off_ext: [0] = 1 byte (17)
				// lit_ex, ml_ex: 2x [0,0] = 4 bytes (18..21) => total 22 bytes
				t0 = 9
				t1 = 0
				while t0 <u 22 do
					mem8[bss + t0] = t1
					t0 += 1
				end
				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				t0 = 22
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 = 2
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 = 8
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 43
					invoke _exit
				end

				// A3: Unused trailing context byte (ctx_mode = 1 => 2 contexts; qflags = 2)
				// tokens = RAW(1): [0x40] (lit_len=1, ml_code=0, off_code=0)
				// lit[0] = RAW(1): [0x41] (consumed!)
				// lit[1] = RAW(1): [0x42] (UNUSED trailing byte! Must reject!)
				// off_lo/hi = [0,0], off_ext = [0], lit_ex/ml_ex = [0,0] => total 18 bytes
				t0 = 0
				mem8[bss + 0] = t0
				t0 = 1
				mem8[bss + 1] = t0
				t0 = 64
				mem8[bss + 2] = t0
				t0 = 0
				mem8[bss + 3] = t0
				t0 = 1
				mem8[bss + 4] = t0
				t0 = 65
				mem8[bss + 5] = t0
				t0 = 0
				mem8[bss + 6] = t0
				t0 = 1
				mem8[bss + 7] = t0
				t0 = 66
				mem8[bss + 8] = t0
				t0 = 9
				t1 = 0
				while t0 <u 18 do
					mem8[bss + t0] = t1
					t0 += 1
				end
				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				t0 = 18
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 = 1
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 = 2
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 44
					invoke _exit
				end

				// A4: Explicit offset == 0 (ctx_mode = 0, qflags = 0)
				// tokens = RAW(1): [0x4F] (lit_len=1, ml_code=1=>ml=3, off_code=7=>explicit)
				// lit[0] = RAW(1): [0x41]
				// off_lo = RAW(1): [0x00]
				// off_hi = RAW(1): [0x00] => off = 0 (ILLEGAL!)
				// off_ext = [0], lit_ex = [0,0], ml_ex = [0,0] => total 17 bytes
				t0 = 0
				mem8[bss + 0] = t0
				t0 = 1
				mem8[bss + 1] = t0
				t0 = 79
				mem8[bss + 2] = t0
				t0 = 0
				mem8[bss + 3] = t0
				t0 = 1
				mem8[bss + 4] = t0
				t0 = 65
				mem8[bss + 5] = t0
				t0 = 0
				mem8[bss + 6] = t0
				t0 = 1
				mem8[bss + 7] = t0
				t0 = 0
				mem8[bss + 8] = t0
				t0 = 0
				mem8[bss + 9] = t0
				t0 = 1
				mem8[bss + 10] = t0
				t0 = 0
				mem8[bss + 11] = t0
				t0 = 12
				t1 = 0
				while t0 <u 17 do
					mem8[bss + t0] = t1
					t0 += 1
				end
				addr_stack @a0, frame.p
				mem64[a0 + chm.CrabHammerParams.src] = bss
				t0 = 17
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 = 4
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				t0 = 0
				mem32[a0 + chm.CrabHammerParams.qflags] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 45
					invoke _exit
				end

				// A5: Explicit offset > hist_pos (same stream with off_lo = 5 > dpos=1!)
				t0 = 5
				mem8[bss + 8] = t0
				addr_stack @a0, frame.p
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 46
					invoke _exit
				end

				// A6 & A7: Valid stream (off_lo = 1 => valid 4-byte RLE "AAAA"), then test truncated & dst_cap too small!
				t0 = 1
				mem8[bss + 8] = t0
				// First verify valid stream DOES succeed (sanity check!)
				addr_stack @a0, frame.p
				invoke chm.decode_quantum
				if r1 == 0 then
					a0 = 47
					invoke _exit
				end
				// A6: Truncated by 1 byte (src_len = 16 instead of 17)
				addr_stack @a0, frame.p
				t0 = 16
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 48
					invoke _exit
				end
				// A7: dst_cap too small (dst_cap = 3 instead of 4)
				addr_stack @a0, frame.p
				t0 = 17
				mem64[a0 + chm.CrabHammerParams.src_len] = t0
				t0 = 3
				mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
				invoke chm.decode_quantum
				if r1 ~= 0 then
					a0 = 49
					invoke _exit
				end

				a0 = 0
				invoke _exit
			end

			a0 = 99
			invoke _exit
		end
	end

file_end:
bss_base = (file_end + 4095) & ~4095
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: Built both sysv_x64 and aapcs64 runtime harnesses."

# Generate test corpora
python3 - "$TMP" <<'PY'
import os, sys, struct, random
tmp = sys.argv[1]

# 1. Empty + small 1..32B
open(f"{tmp}/empty.bin", "wb").write(b"")
for n in [1, 2, 3, 4, 7, 8, 15, 16, 31, 32]:
	open(f"{tmp}/small_{n}.bin", "wb").write(bytes([(i * 37 + 13) & 255 for i in range(n)]))

# 2. RLE overlaps (periods 1..7)
rle = bytearray()
for period in range(1, 8):
	pat = bytes([65 + period * 10 + j for j in range(period)])
	rle.extend(pat * (256 // period))
open(f"{tmp}/rle_overlaps.bin", "wb").write(rle)

# 3. English prose (~16 KiB)
prose_unit = (
	b"Corphish CrabHammer combines multi-context planar literal streams, "
	b"seven LRU repeat offsets, sub-literal prediction, and two-pass "
	b"iterative horizon-chunked forward arrival dynamic programming to "
	b"achieve Leviathan-class lossless compression ratios across x86-64 "
	b"and AArch64 without a single syscall or heap allocation.\n"
)
open(f"{tmp}/prose.bin", "wb").write(prose_unit * 48)

# 4. Structured 4-byte RGBA / float records (~16 KiB, where pos&3 + SUB_LITERAL shines!)
recs = bytearray()
for i in range(4096):
	r = (100 + (i // 16)) & 255
	g = (50 + ((i * 3) // 32)) & 255
	b = (200 - (i // 24)) & 255
	a = 255
	recs.extend((r, g, b, a))
open(f"{tmp}/rgba4.bin", "wb").write(recs)

# 5. 128 KiB mixed quantum (spans 32 horizon chunks!)
q128 = bytearray()
for i in range(32):
	q128.extend(prose_unit * 8)
	q128.extend(bytes([(j * 7 + i * 11) & 255 for j in range(1024)]))
open(f"{tmp}/q128k.bin", "wb").write(q128[:131072])
PY

run_roundtrip() {
	local arch="$1"
	local runner="$2"
	local bin="$3"
	local infile="$4"
	local effort="$5"
	local qflags_hint="$6"
	local label="$7"
	local raw_len
	raw_len=$(wc -c < "$infile")

	$runner "$bin" E "$effort" "$qflags_hint" < "$infile" > "$TMP/enc.bin"
	# First 4 bytes = u32_le chosen_qflags
	local qf
	qf=$(python3 -c 'import struct,sys; d=open(sys.argv[1],"rb").read(); print(struct.unpack("<I", d[:4])[0]); open(sys.argv[2],"wb").write(d[4:])' "$TMP/enc.bin" "$TMP/pay.bin")
	local comp_len
	comp_len=$(wc -c < "$TMP/pay.bin")

	$runner "$bin" D "$qf" "$raw_len" < "$TMP/pay.bin" > "$TMP/dec.bin"
	if ! cmp -s "$infile" "$TMP/dec.bin"; then
		echo "FAIL [$arch]: $label mismatch (raw=$raw_len comp=$comp_len qf=$qf)"
		exit 1
	fi
}

run_arch_suite() {
	local arch="$1"
	local runner="$2"
	local bin="$3"

	echo "=== 6. Runtime Suite ($arch) ==="
	$runner "$bin" S 0 0
	echo "  PASS [$arch]: dec_scratch_size(1<<qlog) <= format.decompress_scratch_size(qlog) for qlog 15..20"

	# All 6 LIT_CTX_MODE (0..5) x SUB_LITERAL (0..1) = 12 modes!
	# Use QFLAG_OVERRIDE (256) | (cm << 1) | sl so even (0,0) is explicitly forced!
	for cm in 0 1 2 3 4 5; do
		for sl in 0 1; do
			hint=$((256 + cm * 2 + sl))
			run_roundtrip "$arch" "$runner" "$bin" "$TMP/prose.bin" 5 "$hint" "prose cm=$cm sl=$sl eff=5"
			run_roundtrip "$arch" "$runner" "$bin" "$TMP/rgba4.bin" 8 "$hint" "rgba4 cm=$cm sl=$sl eff=8"
		done
	done
	echo "  PASS [$arch]: All 12 (LIT_CTX_MODE 0..5 x SUB_LITERAL 0..1) round-trips (1-pass & 2-pass DP)"

	# Empty + 1..32B
	run_roundtrip "$arch" "$runner" "$bin" "$TMP/empty.bin" 7 0 "empty"
	for n in 1 2 3 4 7 8 15 16 31 32; do
		run_roundtrip "$arch" "$runner" "$bin" "$TMP/small_${n}.bin" 7 0 "small_${n}"
	done
	echo "  PASS [$arch]: Empty + small 1..32B round-trips"

	# RLE overlaps (periods 1..7)
	run_roundtrip "$arch" "$runner" "$bin" "$TMP/rle_overlaps.bin" 8 0 "rle_overlaps"
	echo "  PASS [$arch]: RLE overlap periods 1..7 round-trip"

	# Auto-probe prose & RGBA4 compression check
	run_roundtrip "$arch" "$runner" "$bin" "$TMP/prose.bin" 8 0 "prose auto eff=8"
	prose_comp=$(wc -c < "$TMP/pay.bin")
	prose_raw=$(wc -c < "$TMP/prose.bin")
	run_roundtrip "$arch" "$runner" "$bin" "$TMP/rgba4.bin" 8 0 "rgba4 auto eff=8"
	rgba_comp=$(wc -c < "$TMP/pay.bin")
	rgba_raw=$(wc -c < "$TMP/rgba4.bin")
	if [ "$prose_comp" -ge $((prose_raw / 3)) ]; then
		echo "FAIL [$arch]: prose compression too weak ($prose_comp / $prose_raw)"
		exit 1
	fi
	if [ "$rgba_comp" -ge $((rgba_raw / 4)) ]; then
		echo "FAIL [$arch]: rgba4 compression too weak ($rgba_comp / $rgba_raw)"
		exit 1
	fi
	echo "  PASS [$arch]: Auto-probe compression (prose: ${prose_comp}/${prose_raw}B, rgba4: ${rgba_comp}/${rgba_raw}B)"

	# 128 KiB quantum (32 horizon chunks)
	run_roundtrip "$arch" "$runner" "$bin" "$TMP/q128k.bin" 5 0 "q128k eff=5"
	q128_comp=$(wc -c < "$TMP/pay.bin")
	echo "  PASS [$arch]: 128 KiB quantum round-trip (${q128_comp}/131072B)"

	# Cross-quantum history (2 x 64 KiB, hist_pos = 65536, persistent rep[0..6])
	$runner "$bin" X 0 0
	echo "  PASS [$arch]: Cross-quantum history (hist_pos=65536, persistent rep[0..6])"

	# >= 65536 offset test (offset 79000)
	$runner "$bin" O 0 0
	echo "  PASS [$arch]: >= 65536 offset (79000) match + decode"

	# Adversarial decoder rejection suite
	$runner "$bin" A 0 0
	echo "  PASS [$arch]: All adversarial bombs rejected (ctx_mode 6/7, order-1 OOB, unused ctx byte, off==0, off>hist_pos, truncated, dst_cap too small)"
}

run_arch_suite "sysv_x64" "" "$TMP/harness_x64"
run_arch_suite "aapcs64" "run_a64" "$TMP/harness_a64"

echo "ALL CRABHAMMER TESTS PASSED (sysv_x64 + aapcs64)!"
