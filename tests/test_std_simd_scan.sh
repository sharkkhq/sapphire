#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/scan.hydro: 0-Byte Import, Freestanding Boundary & Lint/Fmt ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/scan.hydro" as scan
EOF
for tgt in sysv_x64 aapcs64; do
	./sapphire build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/scan.hydro emitted $sz bytes on $tgt"; exit 1
	fi
done

if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/scan.hydro; then
	echo "FAIL: std/scan.hydro must be Layer 1 freestanding"; exit 1
fi

./sapphire check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --pin-safe --lint --fmt std/scan.hydro
echo "PASS: 0-byte import, freestanding, and 6-ABI lint/fmt clean!"

echo "=== 2. 6-ABI Contract Verification ==="
cat > "$TMP/contracts.asm" <<'EOF'
import "std/scan.hydro" as scan

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit scan.rodata
emit scan.text
emit scan.text_simd
if_arch x86_64
emit scan.text_sse41
emit scan.text_avx2
end
EOF
./sapphire check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/contracts.asm" | grep -E "^# target:|check summary:|VIOLATED|UNPROVEN"
echo "PASS: All 6-ABI contracts proven!"

echo "=== 3. Dual-Arch Runtime Correctness, Differential Parity & PROT_NONE Guard-Page Stress ==="
cat > "$TMP/test_scan.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/os/io.asm" as osio
import "std/os/vm.asm" as osvm
import "std/abi/linux.asm" as lnx

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

align 4
fail_code:
	do
		let code @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, align 16
			code := a0
			movi @a0, 2
			addr @a1, msg_fail
			movi @a2, 29
			invoke osio.write_all
			a0 := code
			if_arch x86_64
				mov eax, lnx.SYS_EXIT
				syscall
			elseif_arch aarch64
				mov x8, lnx.SYS_EXIT
				svc 0
			end
		end
		ret
	end

align 4
mprotect_none:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		movi @a2, 0
		if_arch x86_64
			mov eax, lnx.SYS_MPROTECT
			syscall
		elseif_arch aarch64
			mov x8, lnx.SYS_MPROTECT
			svc 0
		end
		ret
	end

align 4
check_pair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		frame save abi.lr, align 16
			if a0 ~= a2 then
				a0 := a4
				invoke fail_code
			end
			if a1 ~= a3 then
				a0 := a4
				invoke fail_code
			end
		end
		ret
	end

// Arch-specific AVX2 / SSE4.1 / NEON wrappers (clean outside portable do!)
align 4
call_find_byte_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.find_byte_avx2
		jmp scan.find_byte
	elseif_arch aarch64
		b scan.find_byte
	end

align 4
call_find_byte2_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.find_byte2_avx2
		jmp scan.find_byte2
	elseif_arch aarch64
		b scan.find_byte2
	end

align 4
call_find_byte3_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.find_byte3_avx2
		jmp scan.find_byte3
	elseif_arch aarch64
		b scan.find_byte3
	end

align 4
call_find_mem_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.find_mem_avx2
		jmp scan.find_mem
	elseif_arch aarch64
		b scan.find_mem
	end

align 4
call_find_mem_raw_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.find_mem_raw_avx2
		jmp scan.find_mem_raw
	elseif_arch aarch64
		b scan.find_mem_raw
	end

align 4
verify_raw_match:
	do
		let hay @ abi.s0, hlen @ abi.s1, nptr @ abi.s2, nlen @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(exp_idx: u64, exp_ok: u64), align 16
			hay  := a0
			hlen := a1
			nptr := a2
			nlen := a3
			mem64[stack + frame.exp_idx] = a4
			mem64[stack + frame.exp_ok] = a5

			a0 := hay
			a1 := hlen
			a2 := nptr
			a3 := nlen
			invoke scan.find_mem_raw_scalar
			a0 := r0
			a1 := r1
			a2 = mem64[stack + frame.exp_idx]
			a3 = mem64[stack + frame.exp_ok]
			movi @a4, 101
			invoke check_pair

			a0 := hay
			a1 := hlen
			a2 := nptr
			a3 := nlen
			invoke scan.find_mem_raw
			a0 := r0
			a1 := r1
			a2 = mem64[stack + frame.exp_idx]
			a3 = mem64[stack + frame.exp_ok]
			movi @a4, 102
			invoke check_pair

			a0 := hay
			a1 := hlen
			a2 := nptr
			a3 := nlen
			invoke call_find_mem_raw_best
			a0 := r0
			a1 := r1
			a2 = mem64[stack + frame.exp_idx]
			a3 = mem64[stack + frame.exp_ok]
			movi @a4, 103
			invoke check_pair
		end
		ret
	end

align 4
call_teddy1_s41_or_neon:
	if_arch x86_64
		mov rax, qword [rip + has_s41]
		test rax, rax
		jnz scan.teddy_1mask_sse41
		jmp scan.teddy_1mask_scalar
	elseif_arch aarch64
		b scan.teddy_1mask
	end

align 4
call_teddy2_s41_or_neon:
	if_arch x86_64
		mov rax, qword [rip + has_s41]
		test rax, rax
		jnz scan.teddy_2mask_sse41
		jmp scan.teddy_2mask_scalar
	elseif_arch aarch64
		b scan.teddy_2mask
	end

align 4
call_teddy1_avx2_or_neon:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.teddy_1mask_avx2
		jmp scan.teddy_1mask_scalar
	elseif_arch aarch64
		b scan.teddy_1mask
	end

align 4
call_teddy2_avx2_or_neon:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.teddy_2mask_avx2
		jmp scan.teddy_2mask_scalar
	elseif_arch aarch64
		b scan.teddy_2mask
	end

align 4
call_scan_json_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.scan_json_str_avx2
		jmp scan.scan_json_str_simd
	elseif_arch aarch64
		b scan.scan_json_str_simd
	end

align 4
call_skip_json_ws_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.skip_json_ws_avx2
		jmp scan.skip_json_ws_simd
	elseif_arch aarch64
		b scan.skip_json_ws_simd
	end

align 4
call_scan_json_str_u16_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.scan_json_str_u16_avx2
		jmp scan.scan_json_str_u16_simd
	elseif_arch aarch64
		b scan.scan_json_str_u16_simd
	end

align 4
main:
	do
		let mid @ abi.s0, len @ abi.s1, pos @ abi.s2, buf @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sc_idx: u64, sc_ok: u64), align 16
			invoke cpu.features
			t0 := r0
			t1 := t0
			t1 &= cpu.FEAT_SSE41
			addr @a0, has_s41
			mem64[a0] = t1
			t1 := t0
			t1 &= cpu.FEAT_AVX2
			addr @a0, has_avx2
			mem64[a0] = t1

			// Allocate 3 pages (12288B): [PROT_NONE | RW (4096B) | PROT_NONE]
			movi @a0, 12288
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 10
				invoke fail_code
			end
			mid := r0
			a0 := mid
			movi @a1, 4096
			invoke mprotect_none
			a0 := mid
			movi @t0, 8192
			a0 += t0
			movi @a1, 4096
			invoke mprotect_none
			movi @t0, 4096
			mid += t0

			// ---- Test A: Exhaustive guard-page & differential parity for find_byte/2/3 ----
			len = 0
			while len <=u 140 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					t0 = '.'
					mem8[buf + i] = t0
					i += 1
				end

				// 1) All-miss flush against right PROT_NONE guard page
				a0 := buf
				a1 := len
				a2 = 'X'
				invoke scan.find_byte_scalar
				mem64[stack + frame.sc_idx] = r0
				mem64[stack + frame.sc_ok] = r1

				a0 := buf
				a1 := len
				a2 = 'X'
				invoke scan.find_byte
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 11
				invoke check_pair

				a0 := buf
				a1 := len
				a2 = 'X'
				invoke call_find_byte_best
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 12
				invoke check_pair

				a0 := buf
				a1 := len
				a2 = 'X'
				a3 = 'Y'
				invoke scan.find_byte2_scalar
				mem64[stack + frame.sc_idx] = r0
				mem64[stack + frame.sc_ok] = r1

				a0 := buf
				a1 := len
				a2 = 'X'
				a3 = 'Y'
				invoke scan.find_byte2
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 13
				invoke check_pair

				a0 := buf
				a1 := len
				a2 = 'X'
				a3 = 'Y'
				invoke call_find_byte2_best
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 14
				invoke check_pair

				a0 := buf
				a1 := len
				movi @a2, 0x5A5958
				invoke scan.find_byte3_scalar
				mem64[stack + frame.sc_idx] = r0
				mem64[stack + frame.sc_ok] = r1

				a0 := buf
				a1 := len
				movi @a2, 0x5A5958
				invoke scan.find_byte3
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 15
				invoke check_pair

				a0 := buf
				a1 := len
				movi @a2, 0x5A5958
				invoke call_find_byte3_best
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 16
				invoke check_pair

				// 2) Hit at last byte (len - 1)
				if len >u 0 then
					pos := len
					pos -= 1
					t0 = 'Z'
					mem8[buf + pos] = t0

					a0 := buf
					a1 := len
					a2 = 'Z'
					invoke scan.find_byte
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 17
					invoke check_pair

					a0 := buf
					a1 := len
					a2 = 'Z'
					invoke call_find_byte_best
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 18
					invoke check_pair

					a0 := buf
					a1 := len
					a2 = 'X'
					a3 = 'Z'
					invoke scan.find_byte2
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 19
					invoke check_pair

					a0 := buf
					a1 := len
					a2 = 'X'
					a3 = 'Z'
					invoke call_find_byte2_best
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 20
					invoke check_pair

					a0 := buf
					a1 := len
					movi @a2, 0x5A5958
					invoke scan.find_byte3
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 21
					invoke check_pair

					a0 := buf
					a1 := len
					movi @a2, 0x5A5958
					invoke call_find_byte3_best
					a0 := r0
					a1 := r1
					a2 := pos
					a3 = 1
					movi @a4, 22
					invoke check_pair
				end
				len += 1
			end

			// ---- Test B: find_mem (empty, repeated "aaaaab", 17-byte needle) ----
			addr @a0, nd_buf
			addr @a1, needle_empty
			a2 = 0
			invoke scan.mem_needle_init
			a0 := mid
			a1 = 0
			addr @a2, nd_buf
			invoke scan.find_mem
			a0 := r0
			a1 := r1
			a2 = 0
			a3 = 1
			movi @a4, 30
			invoke check_pair

			addr @a0, nd_buf
			addr @a1, needle_rep
			a2 = 6
			invoke scan.mem_needle_init
			len = 0
			while len <=u 96 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					t0 = 'a'
					mem8[buf + i] = t0
					i += 1
				end
				if len >=u 6 then
					pos := len
					pos -= 1
					t0 = 'b'
					mem8[buf + pos] = t0
				end
				a0 := buf
				a1 := len
				addr @a2, nd_buf
				invoke scan.find_mem_scalar
				mem64[stack + frame.sc_idx] = r0
				mem64[stack + frame.sc_ok] = r1

				a0 := buf
				a1 := len
				addr @a2, nd_buf
				invoke scan.find_mem
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 31
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, nd_buf
				invoke call_find_mem_best
				a0 := r0
				a1 := r1
				a2 = mem64[stack + frame.sc_idx]
				a3 = mem64[stack + frame.sc_ok]
				movi @a4, 32
				invoke check_pair
				len += 1
			end

			// 17-byte needle at offset 33 in 64B flush-right buffer
			addr @a0, nd_buf
			addr @a1, needle_long
			a2 = 17
			invoke scan.mem_needle_init
			buf := mid
			movi @t0, 4096
			buf += t0
			buf -= 64
			i = 0
			while i <u 64 do
				t0 = 'x'
				mem8[buf + i] = t0
				i += 1
			end
			i = 0
			addr @t1, needle_long
			while i <u 17 do
				t0 = mem8[t1 + i]
				a0 := buf
				a0 += 33
				mem8[a0 + i] = t0
				i += 1
			end
			a0 := buf
			a1 = 64
			addr @a2, nd_buf
			invoke scan.find_mem
			a0 := r0
			a1 := r1
			a2 = 33
			a3 = 1
			movi @a4, 33
			invoke check_pair

			a0 := buf
			a1 = 64
			addr @a2, nd_buf
			invoke call_find_mem_best
			a0 := r0
			a1 := r1
			a2 = 33
			a3 = 1
			movi @a4, 34
			invoke check_pair

			// ---- Test C: Teddy 1-mask & 2-mask across EVERY offset 0..78 (incl. 15->16 & 31->32!) ----
			addr @a0, teddy_buf
			invoke scan.teddy_init
			addr @a0, teddy_buf
			a1 = 0
			a2 = 'f'
			a3 = 'o'
			invoke scan.teddy_add
			addr @a0, teddy_buf
			a1 = 1
			a2 = 'b'
			a3 = 'a'
			invoke scan.teddy_add
			addr @a0, teddy_buf
			a1 = 2
			a2 = 'q'
			a3 = 'u'
			invoke scan.teddy_add

			len = 80
			buf := mid
			movi @t0, 4096
			buf += t0
			buf -= len
			pos = 0
			while pos <=u 78 do
				i = 0
				while i <u len do
					t0 = '.'
					mem8[buf + i] = t0
					i += 1
				end
				t0 = 'q'
				mem8[buf + pos] = t0
				t0 = 'u'
				a0 := buf
				a0 += pos
				mem8[a0 + 1] = t0

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke scan.teddy_1mask_scalar
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 40
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy1_s41_or_neon
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 41
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy1_avx2_or_neon
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 42
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke scan.teddy_2mask_scalar
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 43
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy2_s41_or_neon
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 44
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy2_avx2_or_neon
				a0 := r0
				a1 := r1
				a2 := pos
				a3 = 4
				movi @a4, 45
				invoke check_pair

				pos += 1
			end

			// Teddy guard-page lengths 0..66 (miss) flush right!
			len = 0
			while len <=u 66 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					t0 = 'z'
					mem8[buf + i] = t0
					i += 1
				end

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy2_s41_or_neon
				a0 := r0
				a1 := r1
				a2 = 0
				a3 = 0
				movi @a4, 50
				invoke check_pair

				a0 := buf
				a1 := len
				addr @a2, teddy_buf
				invoke call_teddy2_avx2_or_neon
				a0 := r0
				a1 := r1
				a2 = 0
				a3 = 0
				movi @a4, 51
				invoke check_pair

				len += 1
			end

			// ---- Test D: scan_json_str & skip_json_ws guard-page + parity (lengths 0..140) ----
			len = 0
			while len <=u 140 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					// Fill with safe non-escape printable & high UTF-8 bytes (0x20, 'a', 0x80, 0xFF)
					t0 := i
					t0 &= 3
					if t0 == 0 then
						t1 = 'a'
					elseif t0 == 1 then
						t1 = 0x20
					elseif t0 == 2 then
						t1 = 0x80
					else
						t1 = 0xff
					end
					mem8[buf + i] = t1
					i += 1
				end

				// D1: All-clean string flush against right PROT_NONE guard page -> must return len
				a0 := buf
				a1 := len
				invoke scan.scan_json_str
				mem64[stack + frame.sc_idx] = r0
				if r0 ~= len then
					movi @a0, 60
					invoke fail_code
				end

				a0 := buf
				a1 := len
				invoke scan.scan_json_str_simd
				if r0 ~= len then
					movi @a0, 61
					invoke fail_code
				end

				a0 := buf
				a1 := len
				invoke call_scan_json_str_best
				if r0 ~= len then
					movi @a0, 62
					invoke fail_code
				end

				// D2: Trigger bytes ('"', '\', 0x00, 0x1F) at last byte (len - 1)
				if len >u 0 then
					pos := len
					pos -= 1
					t0 = '"'
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_simd
					if r0 ~= pos then
						movi @a0, 63
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_best
					if r0 ~= pos then
						movi @a0, 64
						invoke fail_code
					end

					t0 = '\\'
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_simd
					if r0 ~= pos then
						movi @a0, 65
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_best
					if r0 ~= pos then
						movi @a0, 66
						invoke fail_code
					end

					t0 = 0x1f
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_simd
					if r0 ~= pos then
						movi @a0, 67
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_best
					if r0 ~= pos then
						movi @a0, 68
						invoke fail_code
					end

					t0 = 0x00
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_simd
					if r0 ~= pos then
						movi @a0, 69
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_best
					if r0 ~= pos then
						movi @a0, 70
						invoke fail_code
					end
				end

				// D3: skip_json_ws all-whitespace (cycling 0x20, 0x09, 0x0A, 0x0D) flush against right guard page
				i = 0
				while i <u len do
					t0 := i
					t0 &= 3
					if t0 == 0 then
						t1 = 0x20
					elseif t0 == 1 then
						t1 = 0x09
					elseif t0 == 2 then
						t1 = 0x0a
					else
						t1 = 0x0d
					end
					mem8[buf + i] = t1
					i += 1
				end

				a0 := buf
				a1 := len
				invoke scan.skip_json_ws
				if r0 ~= len then
					movi @a0, 71
					invoke fail_code
				end

				a0 := buf
				a1 := len
				invoke scan.skip_json_ws_simd
				if r0 ~= len then
					movi @a0, 72
					invoke fail_code
				end

				a0 := buf
				a1 := len
				invoke call_skip_json_ws_best
				if r0 ~= len then
					movi @a0, 73
					invoke fail_code
				end

				// D4: non-ws at last byte (0x0B, 0x0C, '{')
				if len >u 0 then
					pos := len
					pos -= 1
					t0 = 0x0b
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.skip_json_ws_simd
					if r0 ~= pos then
						movi @a0, 74
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_skip_json_ws_best
					if r0 ~= pos then
						movi @a0, 75
						invoke fail_code
					end

					t0 = '{'
					mem8[buf + pos] = t0
					a0 := buf
					a1 := len
					invoke scan.skip_json_ws_simd
					if r0 ~= pos then
						movi @a0, 76
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_skip_json_ws_best
					if r0 ~= pos then
						movi @a0, 77
						invoke fail_code
					end
				end

				len += 1
			end

			// ---- Test E: scan_json_str_u16 (scalar, SSE2/NEON, AVX2) flush-right guard-page ----
			len = 0
			while len <=u 48 do
				buf := mid
				movi @t0, 4096
				buf += t0
				t1 := len
				t1 <<= 1
				buf -= t1
				// Fill with clean u16 boundary values: 0x0020, 0xD7FF, 0xE000, 0xFFFF, 0x3042
				i = 0
				while i <u len do
					t0 := i
					t0 &= 3
					if t0 == 0 then
						movi @t1, 0x0020
					elseif t0 == 1 then
						movi @t1, 0xd7ff
					elseif t0 == 2 then
						movi @t1, 0xe000
					else
						movi @t1, 0xffff
					end
					a0 := i
					a0 <<= 1
					mem16[buf + a0] = t1
					i += 1
				end

				a0 := buf
				a1 := len
				invoke scan.scan_json_str_u16
				if r0 ~= len then
					movi @a0, 80
					invoke fail_code
				end
				a0 := buf
				a1 := len
				invoke scan.scan_json_str_u16_simd
				if r0 ~= len then
					movi @a0, 81
					invoke fail_code
				end
				a0 := buf
				a1 := len
				invoke call_scan_json_str_u16_best
				if r0 ~= len then
					movi @a0, 82
					invoke fail_code
				end

				// Trigger code units at last position (len - 1): '"', '\', 0x001F, 0x0000, 0xD800, 0xDFFF
				if len >u 0 then
					pos := len
					pos -= 1
					a2 := pos
					a2 <<= 1

					movi @t0, 0x0022
					mem16[buf + a2] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16_simd
					if r0 ~= pos then
						movi @a0, 83
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_u16_best
					if r0 ~= pos then
						movi @a0, 84
						invoke fail_code
					end

					a2 := pos
					a2 <<= 1
					movi @t0, 0x005c
					mem16[buf + a2] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16_simd
					if r0 ~= pos then
						movi @a0, 85
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_u16_best
					if r0 ~= pos then
						movi @a0, 86
						invoke fail_code
					end

					a2 := pos
					a2 <<= 1
					movi @t0, 0x001f
					mem16[buf + a2] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16_simd
					if r0 ~= pos then
						movi @a0, 87
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_u16_best
					if r0 ~= pos then
						movi @a0, 88
						invoke fail_code
					end

					a2 := pos
					a2 <<= 1
					movi @t0, 0xd800
					mem16[buf + a2] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16_simd
					if r0 ~= pos then
						movi @a0, 89
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_u16_best
					if r0 ~= pos then
						movi @a0, 90
						invoke fail_code
					end

					a2 := pos
					a2 <<= 1
					movi @t0, 0xdfff
					mem16[buf + a2] = t0
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16
					if r0 ~= pos then
						movi @a0, 91
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke scan.scan_json_str_u16_simd
					if r0 ~= pos then
						movi @a0, 92
						invoke fail_code
					end
					a0 := buf
					a1 := len
					invoke call_scan_json_str_u16_best
					if r0 ~= pos then
						movi @a0, 93
						invoke fail_code
					end
				end

				len += 1
			end

			// ---- Test F: find_mem_raw_scalar / find_mem_raw / find_mem_raw_avx2 ----
			// F1: empty needle (needle_len == 0)
			a0 := mid
			a1 = 0
			addr @a2, needle_empty
			a3 = 0
			a4 = 0
			a5 = 1
			invoke verify_raw_match

			a0 := mid
			a1 = 64
			addr @a2, needle_empty
			a3 = 0
			a4 = 0
			a5 = 1
			invoke verify_raw_match

			// F2: needle_len > hay_len
			a0 := mid
			a1 = 0
			addr @a2, needle_long
			a3 = 1
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			a0 := mid
			a1 = 1
			addr @a2, needle_long
			a3 = 2
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			a0 := mid
			a1 = 15
			addr @a2, needle_long
			a3 = 16
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			a0 := mid
			a1 = 64
			addr @a2, raw_needle
			a3 = 65
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			// F3: needle_len in {1, 2, 3, 15, 16, 17, 32, 65} — miss, match@0, match@end, match@33, exact-fit
			pos = 0
			while pos <u 8 do
				addr @t0, raw_lens
				len = mem8[t0 + pos]

				// Build deterministic needle of length `len` in raw_needle
				addr @t1, raw_needle
				i = 0
				while i <u len do
					t0 := i
					t0 &= 15
					t0 += 'A'
					mem8[t1 + i] = t0
					i += 1
				end
				t0 = 'Z'
				mem8[t1] = t0
				if len >u 1 then
					t0 := len
					t0 -= 1
					a0 = 'Q'
					mem8[t1 + t0] = a0
				end

				// Flush-right buffer of length (len + 80)
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				buf -= 80
				a1 := len
				a1 += 80

				// 1) Not found
				i = 0
				while i <u a1 do
					t0 = '.'
					mem8[buf + i] = t0
					i += 1
				end
				a0 := buf
				addr @a2, raw_needle
				a3 := len
				a4 = 0
				a5 = 0
				invoke verify_raw_match

				// 2) Match at offset 0
				addr @t1, raw_needle
				i = 0
				while i <u len do
					t0 = mem8[t1 + i]
					mem8[buf + i] = t0
					i += 1
				end
				a0 := buf
				a1 := len
				a1 += 80
				addr @a2, raw_needle
				a3 := len
				a4 = 0
				a5 = 1
				invoke verify_raw_match

				// 3) Match at end (offset 80, flush against right PROT_NONE guard page)
				a1 := len
				a1 += 80
				i = 0
				while i <u a1 do
					t0 = '.'
					mem8[buf + i] = t0
					i += 1
				end
				addr @t1, raw_needle
				i = 0
				while i <u len do
					t0 = mem8[t1 + i]
					a0 := buf
					a0 += 80
					mem8[a0 + i] = t0
					i += 1
				end
				a0 := buf
				a1 := len
				a1 += 80
				addr @a2, raw_needle
				a3 := len
				a4 = 80
				a5 = 1
				invoke verify_raw_match

				// 4) Match at offset 33 (straddling 16B & 32B SIMD boundaries)
				a1 := len
				a1 += 80
				i = 0
				while i <u a1 do
					t0 = '.'
					mem8[buf + i] = t0
					i += 1
				end
				addr @t1, raw_needle
				i = 0
				while i <u len do
					t0 = mem8[t1 + i]
					a0 := buf
					a0 += 33
					mem8[a0 + i] = t0
					i += 1
				end
				a0 := buf
				a1 := len
				a1 += 80
				addr @a2, raw_needle
				a3 := len
				a4 = 33
				a5 = 1
				invoke verify_raw_match

				// 5) Exact fit (hay_len == needle_len, flush against right PROT_NONE guard page)
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				addr @t1, raw_needle
				i = 0
				while i <u len do
					t0 = mem8[t1 + i]
					mem8[buf + i] = t0
					i += 1
				end
				a0 := buf
				a1 := len
				addr @a2, raw_needle
				a3 := len
				a4 = 0
				a5 = 1
				invoke verify_raw_match

				pos += 1
			end

			// F4: Partial-prefix overlaps ("aaaaab" in "aaaa...aaab" for len 0..96)
			len = 0
			while len <=u 96 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					t0 = 'a'
					mem8[buf + i] = t0
					i += 1
				end
				if len >=u 6 then
					pos := len
					pos -= 1
					t0 = 'b'
					mem8[buf + pos] = t0
					a4 := len
					a4 -= 6
					a5 = 1
				else
					a4 = 0
					a5 = 0
				end
				a0 := buf
				a1 := len
				addr @a2, needle_rep
				a3 = 6
				invoke verify_raw_match
				len += 1
			end

			// F5: Embedded NUL bytes (needle = {0, 'a', 0, 'b', 0} in all-NUL haystack — worst-case SIMD prefilter stress)
			buf := mid
			movi @t0, 4096
			buf += t0
			buf -= 70
			i = 0
			while i <u 70 do
				t0 = 0
				mem8[buf + i] = t0
				i += 1
			end
			// All-NUL haystack -> not found
			a0 := buf
			a1 = 70
			addr @a2, needle_nul5
			a3 = 5
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			// Match at offset 65 (flush against guard page)
			t0 = 'a'
			mem8[buf + 66] = t0
			t0 = 'b'
			mem8[buf + 68] = t0
			a0 := buf
			a1 = 70
			addr @a2, needle_nul5
			a3 = 5
			a4 = 65
			a5 = 1
			invoke verify_raw_match

			// Match at offset 31 (straddling 32B AVX2 boundary)
			t0 = 'a'
			mem8[buf + 32] = t0
			t0 = 'b'
			mem8[buf + 34] = t0
			a0 := buf
			a1 = 70
			addr @a2, needle_nul5
			a3 = 5
			a4 = 31
			a5 = 1
			invoke verify_raw_match

			// Match at offset 0
			t0 = 'a'
			mem8[buf + 1] = t0
			t0 = 'b'
			mem8[buf + 3] = t0
			a0 := buf
			a1 = 70
			addr @a2, needle_nul5
			a3 = 5
			a4 = 0
			a5 = 1
			invoke verify_raw_match

			// 1-byte NUL needle
			buf := mid
			movi @t0, 4096
			buf += t0
			buf -= 64
			i = 0
			while i <u 64 do
				t0 = 'x'
				mem8[buf + i] = t0
				i += 1
			end
			a0 := buf
			a1 = 64
			addr @a2, needle_empty
			a3 = 1
			a4 = 0
			a5 = 0
			invoke verify_raw_match

			t0 = 0
			mem8[buf + 63] = t0
			a0 := buf
			a1 = 64
			addr @a2, needle_empty
			a3 = 1
			a4 = 63
			a5 = 1
			invoke verify_raw_match

			movi @a0, 1
			addr @a1, msg_pass
			movi @a2, 53
			invoke osio.write_all
			r0 = 0
		end
		ret
	end

emit cpu.text
emit scan.text
emit scan.text_simd
if_arch x86_64
emit scan.text_sse41
emit scan.text_avx2
end
emit osio.text
emit osvm.text

align 16
needle_empty: byte 0
needle_long:  byte "function_alpha_42", 0
needle_rep:   byte "aaaaab", 0
needle_nul5:  byte 0, 'a', 0, 'b', 0
raw_lens:     byte 1, 2, 3, 15, 16, 17, 32, 65
msg_pass:     byte "PASS: std/simd/scan runtime + guard-page + parity OK\n"
msg_fail:     byte "FAIL: std/simd/scan mismatch\n"
emit scan.rodata

text_end:
align 4096

region bss, nobits, align=16
	nd_buf:     reserve u8[scan.MemNeedle.SIZE]
	teddy_buf:  reserve u8[scan.TeddyTable.SIZE]
	raw_needle: reserve u8[80]
	has_s41:    reserve u64
	has_avx2:   reserve u64
end
emit bss

mem_end:
EOF

./sapphire build --target sysv_x64 -o "$TMP/test_scan_x64" "$TMP/test_scan.asm"
chmod +x "$TMP/test_scan_x64"
"$TMP/test_scan_x64"

./sapphire build --target aapcs64 -o "$TMP/test_scan_a64" "$TMP/test_scan.asm"
chmod +x "$TMP/test_scan_a64"
run_a64 "$TMP/test_scan_a64"
echo "ALL std/simd/scan TESTS PASSED (x86_64 + aarch64)!"
