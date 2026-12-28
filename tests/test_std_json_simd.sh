#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_json_simd.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/json.hydro: 0-Byte Import & 6-ABI Pin-Safe/Lint/Fmt/Contracts ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/json.hydro" as json
EOF
for tgt in sysv_x64 aapcs64; do
	./sapphire build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/json.hydro emitted $sz bytes on $tgt"; exit 1
	fi
done

./sapphire check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--pin-safe --lint --fmt --contracts --check-unemitted --failures-only std/json.hydro
echo "PASS: 0-byte import and 6-ABI contracts/lint/fmt clean!"

echo "=== 2. Dual-Arch SIMD JSON Runtime Parity, Edge Cases, Guard-Page & Benchmark ==="
cat > "$TMP/test_json_simd.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/mem.hydro" as mem
import "std/parse.hydro" as prs
import "std/json.hydro" as json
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
			movi @a2, 30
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

// clock_monotonic_ns() -> ret0 = nanoseconds
align 4
clock_monotonic_ns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(ts: u64[2]), align 16
			a0 = 1 // CLOCK_MONOTONIC
			addr_stack @a1, frame.ts
			if_arch x86_64
				mov eax, lnx.SYS_CLOCK_GETTIME
				syscall
			elseif_arch aarch64
				mov x8, lnx.SYS_CLOCK_GETTIME
				svc 0
			end
			t0 = mem64[stack + frame.ts]
			movi @t1, 1000000000
			t0 *= t1
			t1 = mem64[stack + frame.ts + 8]
			t0 += t1
			r0 := t0
		end
		ret
	end

align 4
call_index_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz json.json_index_structural_avx2
		jmp json.json_index_structural_simd
	elseif_arch aarch64
		b json.json_index_structural_simd
	end

align 4
call_validate_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz json.validate_avx2
		jmp json.validate_simd
	elseif_arch aarch64
		b json.validate_simd
	end

align 4
call_writer_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz json.writer_string_avx2
		jmp json.writer_string_simd
	elseif_arch aarch64
		b json.writer_string_simd
	end

// check_index_parity(arg0=src, arg1=len, arg2=err_code) -> verifies scalar == simd == best
align 4
check_index_parity:
	do
		let src @ abi.s0, slen @ abi.s1, code @ abi.s2, n_sc @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := a0
			slen := a1
			code := a2

			a0 := src
			a1 := slen
			addr @a2, idx_sc
			movi @a3, 4096
			invoke json.json_index_structural
			n_sc := r0

			a0 := src
			a1 := slen
			addr @a2, idx_simd
			movi @a3, 4096
			invoke json.json_index_structural_simd
			if r0 ~= n_sc then
				a0 := code
				invoke fail_code
			end

			a0 := src
			a1 := slen
			addr @a2, idx_best
			movi @a3, 4096
			invoke call_index_best
			if r0 ~= n_sc then
				a0 := code
				invoke fail_code
			end

			if n_sc >s 0 then
				i = 0
				while i <u n_sc do
					a0 := i
					a0 <<= 2
					addr @a1, idx_sc
					t0:32 = mem32[a1 + a0]
					addr @a2, idx_simd
					t1:32 = mem32[a2 + a0]
					if t0 ~= t1 then
						a0 := code
						invoke fail_code
					end
					addr @a2, idx_best
					t1:32 = mem32[a2 + a0]
					if t0 ~= t1 then
						a0 := code
						invoke fail_code
					end
					i += 1
				end
			end
		end
		ret
	end

// div_u64(arg0=num, arg1=den) -> ret0=quot
align 4
div_u64:
	if_arch x86_64
		mov rax, rdi
		xor edx, edx
		div rsi
		ret
	elseif_arch aarch64
		udiv x0, x0, x1
		ret
	end

// write_u64_stdout(arg0=val)
align 4
write_u64_stdout:
	do
		let val @ abi.s0, p @ abi.s1, end_p @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dbuf: u8[32]), align 16
			val := a0
			addr_stack @end_p, frame.dbuf
			end_p += 32
			p := end_p
			if val == 0 then
				p -= 1
				t0 = '0'
				mem8[p] = t0
			else
				while val >u 0 do
					a0 := val
					movi @a1, 10
					invoke div_u64
					t0 := r0
					t1 := t0
					movi @a1, 10
					t1 *= a1
					a0 := val
					a0 -= t1
					a0 += '0'
					p -= 1
					mem8[p] = a0
					val := t0
				end
			end
			movi @a0, 1
			a1 := p
			a2 := end_p
			a2 -= p
			invoke osio.write_all
		end
		ret
	end

align 4
main:
	do
		let mid @ abi.s0, buf @ abi.s1, len @ abi.s2, i @ abi.s3, t_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(t0_ns: u64, t1_ns: u64, big_buf: u64, big_idx: u64), align 16
			invoke cpu.features
			t0 := r0
			t0 &= cpu.FEAT_AVX2
			addr @a0, has_avx2
			mem64[a0] = t0

			// ---- Test 1: Stage-1 Structural Indexer Parity on Tricky Cases ----
			addr @a0, j_basic
			movi @a1, 31
			movi @a2, 10
			invoke check_index_parity

			// Verify exact token count (15) on {"a":123, "b":[true, "", null]}
			addr @a0, j_basic
			movi @a1, 31
			addr @a2, idx_simd
			movi @a3, 4096
			invoke json.json_index_structural_simd
			if r0 ~= 15 then
				movi @a0, 11
				invoke fail_code
			end

			// Tricky escapes: \\", \\\", empty strings, nested objects
			addr @a0, j_tricky_esc
			movi @a1, 44
			movi @a2, 12
			invoke check_index_parity

			// 64-byte block-boundary backslashes (odd & even runs spanning offset 63->64!)
			addr @a0, j_blk_odd
			movi @a1, 80
			movi @a2, 13
			invoke check_index_parity

			addr @a0, j_blk_even
			movi @a1, 80
			movi @a2, 14
			invoke check_index_parity

			// 64 consecutive backslashes inside string spanning 2 blocks
			addr @a0, j_blk_64bs
			movi @a1, 76
			movi @a2, 15
			invoke check_index_parity

			// Primitive number spanning 64-byte block boundary (offset 63->64)
			addr @a0, j_blk_prim
			movi @a1, 76
			movi @a2, 16
			invoke check_index_parity

			// Error -1 on out_cap overflow
			addr @a0, j_basic
			movi @a1, 31
			addr @a2, idx_simd
			movi @a3, 3
			invoke json.json_index_structural_simd
			movi @t0, -1
			if r0 ~= t0 then
				movi @a0, 17
				invoke fail_code
			end
			addr @a0, j_basic
			movi @a1, 31
			addr @a2, idx_best
			movi @a3, 3
			invoke call_index_best
			movi @t0, -1
			if r0 ~= t0 then
				movi @a0, 18
				invoke fail_code
			end

			// Error -2 on unclosed string at EOF (including trailing \")
			addr @a0, j_unclosed
			movi @a1, 10
			addr @a2, idx_sc
			movi @a3, 64
			invoke json.json_index_structural
			movi @t0, -2
			if r0 ~= t0 then
				movi @a0, 19
				invoke fail_code
			end
			addr @a0, j_unclosed
			movi @a1, 10
			addr @a2, idx_simd
			movi @a3, 64
			invoke json.json_index_structural_simd
			movi @t0, -2
			if r0 ~= t0 then
				movi @a0, 20
				invoke fail_code
			end
			addr @a0, j_unclosed
			movi @a1, 10
			addr @a2, idx_best
			movi @a3, 64
			invoke call_index_best
			movi @t0, -2
			if r0 ~= t0 then
				movi @a0, 21
				invoke fail_code
			end

			// ---- Test 2: PROT_NONE Guard-Page Stress (lengths 0..140) ----
			movi @a0, 12288
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 22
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

			len = 0
			while len <=u 140 do
				buf := mid
				movi @t0, 4096
				buf += t0
				buf -= len
				i = 0
				while i <u len do
					t0 := i
					t0 &= 7
					if t0 == 0 then
						t1 = '['
					elseif t0 == 1 then
						t1 = '1'
					elseif t0 == 2 then
						t1 = ','
					elseif t0 == 3 then
						t1 = ' '
					elseif t0 == 4 then
						t1 = '"'
					elseif t0 == 5 then
						t1 = 'a'
					elseif t0 == 6 then
						t1 = '"'
					else
						t1 = ']'
					end
					mem8[buf + i] = t1
					i += 1
				end
				a0 := buf
				a1 := len
				movi @a2, 23
				invoke check_index_parity
				len += 1
			end

			// ---- Test 3: validate_simd / validate_avx2 (RFC 8259 + Strict UTF-8!) ----
			// Valid JSON cases
			addr @a0, j_basic
			movi @a1, 31
			invoke json.validate_simd
			if r0 ~= 1 then
				movi @a0, 30
				invoke fail_code
			end
			addr @a0, j_basic
			movi @a1, 31
			invoke call_validate_best
			if r0 ~= 1 then
				movi @a0, 31
				invoke fail_code
			end

			addr @a0, j_valid_utf8
			movi @a1, 42
			invoke json.validate_simd
			if r0 ~= 1 then
				movi @a0, 32
				invoke fail_code
			end
			addr @a0, j_valid_utf8
			movi @a1, 42
			invoke call_validate_best
			if r0 ~= 1 then
				movi @a0, 33
				invoke fail_code
			end

			// Invalid UTF-8: 0xFF
			addr @a0, j_bad_utf8_ff
			movi @a1, 19
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 34
				invoke fail_code
			end
			addr @a0, j_bad_utf8_ff
			movi @a1, 19
			invoke call_validate_best
			if r0 ~= 0 then
				movi @a0, 35
				invoke fail_code
			end

			// Invalid UTF-8: overlong 0xC0 0xAF
			addr @a0, j_bad_utf8_c0
			movi @a1, 19
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 36
				invoke fail_code
			end
			addr @a0, j_bad_utf8_c0
			movi @a1, 19
			invoke call_validate_best
			if r0 ~= 0 then
				movi @a0, 37
				invoke fail_code
			end

			// Invalid UTF-8: surrogate 0xED 0xA0 0x80
			addr @a0, j_bad_utf8_ed
			movi @a1, 20
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 38
				invoke fail_code
			end
			addr @a0, j_bad_utf8_ed
			movi @a1, 20
			invoke call_validate_best
			if r0 ~= 0 then
				movi @a0, 39
				invoke fail_code
			end

			// Invalid JSON: control char < 0x20, leading zero, trailing comma
			addr @a0, j_bad_ctl
			movi @a1, 6
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 40
				invoke fail_code
			end
			addr @a0, j_bad_num
			movi @a1, 4
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 41
				invoke fail_code
			end
			addr @a0, j_bad_comma
			movi @a1, 4
			invoke json.validate_simd
			if r0 ~= 0 then
				movi @a0, 42
				invoke fail_code
			end

			// ---- Test 4: writer_string_simd / writer_string_avx2 Parity & Atomic Overflow ----
			addr @a0, w_sc
			addr @a1, out_sc
			movi @a2, 512
			invoke json.writer_init
			addr @a0, w_sc
			addr @a1, str_mixed
			movi @a2, 67
			invoke json.writer_string
			if r0 ~= 1 then
				movi @a0, 50
				invoke fail_code
			end

			addr @a0, w_simd
			addr @a1, out_simd
			movi @a2, 512
			invoke json.writer_init
			addr @a0, w_simd
			addr @a1, str_mixed
			movi @a2, 67
			invoke json.writer_string_simd
			if r0 ~= 1 then
				movi @a0, 51
				invoke fail_code
			end

			addr @a0, w_best
			addr @a1, out_best
			movi @a2, 512
			invoke json.writer_init
			addr @a0, w_best
			addr @a1, str_mixed
			movi @a2, 67
			invoke call_writer_str_best
			if r0 ~= 1 then
				movi @a0, 52
				invoke fail_code
			end

			// Compare writer_string_simd vs writer_string_avx2 byte-for-byte, validate & round-trip unescape!
			addr @a0, w_simd
			t0 = mem64[a0 + json.JsonWriter.len]
			addr @a1, w_best
			t1 = mem64[a1 + json.JsonWriter.len]
			if t0 ~= t1 then
				movi @a0, 53
				invoke fail_code
			end
			i = 0
			while i <u t0 do
				addr @a0, out_simd
				a1 = mem8[a0 + i]
				addr @a2, out_best
				a3 = mem8[a2 + i]
				if a1 ~= a3 then
					movi @a0, 54
					invoke fail_code
				end
				i += 1
			end
			// Validate serialized JSON string with validate_simd
			addr @a0, out_simd
			a1 := t0
			invoke json.validate_simd
			if r0 ~= 1 then
				movi @a0, 55
				invoke fail_code
			end
			// Unescape inner span [out_simd + 1 .. out_simd + len - 1) and verify exact 67-byte round-trip!
			addr @a0, w_simd
			t0 = mem64[a0 + json.JsonWriter.len]
			addr @a0, out_simd
			a1 := a0
			a1 += t0
			a1 -= 1
			a0 += 1
			addr @a2, out_sc
			movi @a3, 512
			invoke json.unescape_span
			if r0 ~= 67 then
				movi @a0, 56
				invoke fail_code
			end
			i = 0
			while i <u 67 do
				addr @a0, out_sc
				a1 = mem8[a0 + i]
				addr @a2, str_mixed
				a3 = mem8[a2 + i]
				if a1 ~= a3 then
					movi @a0, 56
					invoke fail_code
				end
				i += 1
			end

			// Atomic overflow rollback test (cap = 10 on 68-byte string)
			addr @a0, w_simd
			addr @a1, out_simd
			movi @a2, 10
			invoke json.writer_init
			addr @a0, w_simd
			addr @a1, str_mixed
			movi @a2, 68
			invoke json.writer_string_simd
			if r0 ~= 0 then
				movi @a0, 57
				invoke fail_code
			end
			addr @a0, w_simd
			t0 = mem64[a0 + json.JsonWriter.len]
			if t0 ~= 0 then
				movi @a0, 58
				invoke fail_code
			end
			t0:32 = mem32[a0 + json.JsonWriter.err]
			if t0 ~= 1 then
				movi @a0, 59
				invoke fail_code
			end

			// ---- Test 5: 1 MiB Throughput Benchmark (Stage-1 Indexer, MB/s) ----
			movi @a0, 1048576
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 60
				invoke fail_code
			end
			mem64[stack + frame.big_buf] = r0
			buf := r0

			movi @a0, 2097152
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 61
				invoke fail_code
			end
			mem64[stack + frame.big_idx] = r0

			// Fill 1 MiB with valid JSON array of objects: [ {"id":12345,"name":"alpha_beta_gamma_0123456789","ok":true}, ... ]
			t0 = '['
			mem8[buf] = t0
			len = 1
			movi @t_s, 1048500
			while len <u t_s do
				if len >u 1 then
					t0 = ','
					mem8[buf + len] = t0
					len += 1
				end
				a0 := buf
				a0 += len
				addr @a1, bench_item
				movi @a2, 60
				invoke mem.copy
				len += 60
			end
			t0 = ']'
			mem8[buf + len] = t0
			len += 1

			// Warmup + verify valid_simd on 1 MiB payload!
			a0 := buf
			a1 := len
			invoke call_validate_best
			if r0 ~= 1 then
				movi @a0, 62
				invoke fail_code
			end

			// Time 8 iterations of Stage-1 indexer (8 MiB total)
			invoke clock_monotonic_ns
			mem64[stack + frame.t0_ns] = r0
			i = 0
			while i <u 8 do
				a0 = mem64[stack + frame.big_buf]
				a1 := len
				a2 = mem64[stack + frame.big_idx]
				movi @a3, 524288
				invoke call_index_best
				if r0 <=s 0 then
					movi @a0, 63
					invoke fail_code
				end
				i += 1
			end
			invoke clock_monotonic_ns
			t0 = mem64[stack + frame.t0_ns]
			r0 -= t0
			if r0 == 0 then
				r0 = 1
			end
			// MB/s = (len * 8 * 1000) / elapsed_ns
			a1 := r0
			a0 := len
			a0 <<= 3
			movi @t0, 1000
			a0 *= t0
			invoke div_u64
			t_s := r0

			movi @a0, 1
			addr @a1, msg_bench_pre
			movi @a2, 34
			invoke osio.write_all
			a0 := t_s
			invoke write_u64_stdout
			movi @a0, 1
			addr @a1, msg_bench_suf
			movi @a2, 6
			invoke osio.write_all

			movi @a0, 1
			addr @a1, msg_pass
			movi @a2, 57
			invoke osio.write_all
			r0 = 0
		end
		ret
	end

emit cpu.text
emit mem.text
emit prs.text
emit scan.rodata
emit scan.text
emit scan.text_simd
emit json.text
emit json.text_simd
if_arch x86_64
	emit scan.text_avx2
	emit json.text_avx2
end
emit osio.text
emit osvm.text

align 16
j_basic:      byte "{\"a\":123, \"b\":[true, \"\", null]}"
j_tricky_esc: byte "{\"x\":\"a\\\\\",\"y\":\"b\\\\\\\"c\",\"z\":\"\",\"w\":-42.5e1}"
// 60 bytes prefix + \\\ (3 backslashes at 61..63) + " at 64 (escaped!) + closing " at 68
j_blk_odd:    byte "{\"k\":\"0123456789012345678901234567890123456789012345678901234\\\\\\\"end\",\"b\":1}    "
// 60 bytes prefix + \\ (2 backslashes at 62..63) + " at 64 (CLOSES string!) + ,\"b\":1}
j_blk_even:   byte "{\"k\":\"012345678901234567890123456789012345678901234567890123456\\\\\",\"b\":123456} "
// 64 backslashes inside string: "{\"s\":\"" (6) + 64 '\' (6..69) + "\",1}" (6) = 76
j_blk_64bs:   byte "{\"s\":\"", "\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\\", "\",1}  "
// Primitive spanning offset 63->64: 60 bytes + "123456789" at 60..68
j_blk_prim:   byte "[                                                           123456789, true]"
j_unclosed:   byte "{\"a\":\"hi\\\""

// Valid UTF-8 (51 bytes): {"s":"hello_world_0123456789_é_€_😀"}
j_valid_utf8: byte "{\"s\":\"hello_world_0123456789_", 0xc3, 0xa9, "_", 0xe2, 0x82, 0xac, "_", 0xf0, 0x9f, 0x98, 0x80, "\"}"
// Invalid UTF-8 cases
j_bad_utf8_ff: byte "{\"s\":\"abcdef0123", 0xff, "\"}"
j_bad_utf8_c0: byte "{\"s\":\"abcdef012", 0xc0, 0xaf, "\"}"
j_bad_utf8_ed: byte "{\"s\":\"abcdef012", 0xed, 0xa0, 0x80, "\"}"
j_bad_ctl:     byte "\"ab", 0x01, "c\""
j_bad_num:     byte "[01]"
j_bad_comma:   byte "[1,]"

// 68-byte mixed string for writer_string_simd parity
str_mixed:    byte "long_unescaped_prefix_0123456789abcdef_\"quote\"_\\slash\\_", 0x08, 0x0c, 0x0a, 0x0d, 0x09, 0x00, 0x1f, "_end!"
// 60-byte benchmark item
bench_item:   byte "{\"id\":12345,\"name\":\"alpha_beta_gamma_0123456789\",\"ok\":true} "

msg_bench_pre: byte "BENCH: Stage-1 SIMD JSON indexer: "
msg_bench_suf: byte " MB/s\n"
msg_pass:      byte "PASS: std/json SIMD Stage-1 + validate + writer + guard!\n"
msg_fail:      byte "FAIL: std/json SIMD mismatch!\n"

text_end:
align 4096

region bss, nobits, align=16
	has_avx2: reserve u64
	idx_sc:   reserve u32[4096]
	idx_simd: reserve u32[4096]
	idx_best: reserve u32[4096]
	w_sc:     reserve u8[json.JsonWriter.SIZE]
	w_simd:   reserve u8[json.JsonWriter.SIZE]
	w_best:   reserve u8[json.JsonWriter.SIZE]
	out_sc:   reserve u8[512]
	out_simd: reserve u8[512]
	out_best: reserve u8[512]
end
emit bss

mem_end:
EOF

./sapphire build --target sysv_x64 -o "$TMP/test_json_simd_x64" "$TMP/test_json_simd.asm"
chmod +x "$TMP/test_json_simd_x64"
echo "--- Running native x86_64 (SSE2 + AVX2) ---"
"$TMP/test_json_simd_x64"

./sapphire build --target aapcs64 -o "$TMP/test_json_simd_a64" "$TMP/test_json_simd.asm"
chmod +x "$TMP/test_json_simd_a64"
echo "--- Running qemu-aarch64 (NEON) ---"
run_a64 "$TMP/test_json_simd_a64"

echo "ALL std/json SIMD TESTS PASSED (x86_64 + aarch64)!"
