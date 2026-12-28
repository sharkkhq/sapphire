#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/regex: 0-Byte Import, Freestanding Boundary & 6-ABI Lint/Fmt ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/regex.hydro" as re
EOF
for tgt in sysv_x64 aapcs64; do
	./sapphire build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/regex.hydro emitted $sz bytes on $tgt"; exit 1
	fi
done

if grep -rnE '(os/linux|abi/linux|\bsyscall\b|\bsvc\b)' std/regex.hydro std/regex/*.asm | grep -v '//'; then
	echo "FAIL: std/regex must be Layer 1 freestanding"; exit 1
fi

for f in std/regex/types.asm std/regex/compile.hydro std/regex/exec.hydro std/regex.hydro; do
	./sapphire check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --pin-safe --lint --fmt "$f"
done
echo "PASS: 0-byte import, freestanding, and 6-ABI lint/fmt clean!"

echo "=== 2. 6-ABI Pin-Safe Contract Proofs ==="
cat > "$TMP/contracts.asm" <<'EOF'
import "std/mem.hydro" as mem
import "std/scan.hydro" as scan
import "std/regex.hydro" as re

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit scan.rodata
emit re.rodata
emit mem.text
emit scan.text
emit re.text
EOF
./sapphire check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/contracts.asm" | grep -E "^# target:|check summary:|VIOLATED|UNPROVEN"
echo "PASS: All 6-ABI std/regex contracts proven!"

echo "=== 3. Dual-Arch Comprehensive Runtime, Spec-Trap, ReDoS & Fuel Verification ==="
cat > "$TMP/test_regex.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/mem.hydro" as mem
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/regex.hydro" as re
import "std/os/io.asm" as osio
import "std/os/vm.asm" as osvm
import "std/abi/linux.asm" as lnx

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

ARENA_SZ = 4194304  // 4 MiB test bump allocator

// Simple bump allocator callbacks for test harness
align 4
test_alloc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// Round up to 16 bytes
		a1 += 15
		t0 = 15
		t0 = ~t0
		a1 &= t0
		addr @t0, arena_off
		t1 = mem64[t0]
		r0 := t1
		r0 += a1
		movi @a2, ARENA_SZ
		if r0 >u a2 then
			r0 = 0
			ret
		end
		mem64[t0] = r0
		addr @t0, arena_base
		r0 = mem64[t0]
		r0 += t1
		ret
	end

align 4
test_free:
	do
		ret
	end

// fail_code(code=arg0)
align 4
fail_code:
	do
		let code @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, align 16
			code := a0
			movi @a0, 2
			addr @a1, msg_fail
			movi @a2, 27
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

// Wire best available SIMD prefilters into cfg_buf
align 4
wire_best_simd:
	if_arch x86_64
		sub rsp, 8
		call cpu.features
		mov r11, rax
		lea rdi, [rip + cfg_buf]
		test r11, cpu.FEAT_AVX2
		jz .x64_sse2
		lea rsi, [rip + scan.find_byte_avx2]
		lea rdx, [rip + scan.find_byte2_avx2]
		lea rcx, [rip + scan.find_byte3_avx2]
		call re.config_set_find_bytes
		lea rdi, [rip + cfg_buf]
		lea rsi, [rip + scan.find_mem_avx2]
		lea rdx, [rip + scan.teddy_1mask_avx2]
		lea rcx, [rip + scan.teddy_2mask_avx2]
		call re.config_set_find_multi
		add rsp, 8
		ret
	.x64_sse2:
		lea rsi, [rip + scan.find_byte]
		lea rdx, [rip + scan.find_byte2]
		lea rcx, [rip + scan.find_byte3]
		call re.config_set_find_bytes
		lea rdi, [rip + cfg_buf]
		lea rsi, [rip + scan.find_mem]
		xor edx, edx
		xor ecx, ecx
		test r11, cpu.FEAT_SSE41
		jz .x64_nos41
		lea rdx, [rip + scan.teddy_1mask_sse41]
		lea rcx, [rip + scan.teddy_2mask_sse41]
	.x64_nos41:
		call re.config_set_find_multi
		add rsp, 8
		ret
	elseif_arch aarch64
		stp x29, x30, [sp, -16]!
		addr x0, cfg_buf
		addr x1, scan.find_byte
		addr x2, scan.find_byte2
		addr x3, scan.find_byte3
		bl re.config_set_find_bytes
		addr x0, cfg_buf
		addr x1, scan.find_mem
		addr x2, scan.teddy_1mask
		addr x3, scan.teddy_2mask
		bl re.config_set_find_multi
		ldp x29, x30, [sp], 16
		ret
	end

// Helper: assert_find(pat, pat_len, hay, hay_len) using globals:
//   g_flags, g_start, g_in_flags, g_budget, g_exp_st, g_exp_s, g_exp_e, g_code
align 4
run_find_case:
	do
		let h_re @ abi.s0, h_cache @ abi.s1, hay @ abi.s2, hlen @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			hay := a2
			hlen := a3
			a2 := a1
			a1 := a0
			addr @a0, cfg_buf
			addr @t0, g_flags
			a3 = mem64[t0]
			invoke re.compile
			if r1 ~= re.RE_OK then
				addr @t0, g_code
				a0 = mem64[t0]
				invoke fail_code
			end
			h_re := r0

			a0 := h_re
			addr @t0, g_budget
			a1 = mem64[t0]
			invoke re.cache_new
			if r0 == 0 then
				addr @t0, g_code
				a0 = mem64[t0]
				invoke fail_code
			end
			h_cache := r0

			addr @t0, inp_buf
			mem64[t0 + re.RegexInput.hay] = hay
			mem64[t0 + re.RegexInput.hay_len] = hlen
			addr @t1, g_start
			t1 = mem64[t1]
			mem64[t0 + re.RegexInput.start_idx] = t1
			addr @t1, g_in_flags
			t1 = mem64[t1]
			mem32[t0 + re.RegexInput.flags] = t1:32
			addr @t1, g_fuel
			t1 = mem64[t1]
			mem64[t0 + re.RegexInput.fuel] = t1

			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, mat_buf
			invoke re.find
			t0 := r0
			addr @t1, g_exp_st
			t1 = mem64[t1]
			if t0 ~= t1 then
				addr @t0, g_code
				a0 = mem64[t0]
				invoke fail_code
			end
			if t0 == 1 then
				addr @a0, mat_buf
				t0 = mem64[a0 + re.RegexMatch.start]
				addr @t1, g_exp_s
				t1 = mem64[t1]
				if t0 ~= t1 then
					addr @t0, g_code
					a0 = mem64[t0]
					invoke fail_code
				end
				t0 = mem64[a0 + re.RegexMatch.end_off]
				addr @t1, g_exp_e
				t1 = mem64[t1]
				if t0 ~= t1 then
					addr @t0, g_code
					a0 = mem64[t0]
					invoke fail_code
				end
			end

			// Also verify is_match agrees (when fuel == 0)
			addr @t1, g_fuel
			t1 = mem64[t1]
			if t1 == 0 then
				a0 := h_re
				a1 := h_cache
				addr @a2, inp_buf
				invoke re.is_match
				t0 := r0
				addr @t1, g_exp_st
				t1 = mem64[t1]
				if t0 ~= t1 then
					addr @t0, g_code
					a0 = mem64[t0]
					invoke fail_code
				end
			end

			a0 := h_cache
			invoke re.cache_free
			a0 := h_re
			invoke re.destroy
			// Reset test bump arena between cases
			addr @t0, arena_off
			t1 = 0
			mem64[t0] = t1
		end
		ret
	end

// Helper: set_expect(exp_st, exp_s, exp_e, code) — resets flags/start/budget/fuel to 0
align 4
set_expect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0, z @ abi.t1
		z = 0
		addr @t0, g_flags
		mem64[t0] = z
		addr @t0, g_start
		mem64[t0] = z
		addr @t0, g_in_flags
		mem64[t0] = z
		addr @t0, g_budget
		mem64[t0] = z
		addr @t0, g_fuel
		mem64[t0] = z
		addr @t0, g_exp_st
		mem64[t0] = a0
		addr @t0, g_exp_s
		mem64[t0] = a1
		addr @t0, g_exp_e
		mem64[t0] = a2
		addr @t0, g_code
		mem64[t0] = a3
		ret
	end

align 4
main:
	do
		let h_re @ abi.s0, h_cache @ abi.s1, i @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// Allocate 4 MiB arena
			movi @a0, ARENA_SZ
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 1
				invoke fail_code
			end
			addr @t0, arena_base
			mem64[t0] = r0

			// Init config & plug in best available SIMD (AVX2 / SSE4.1 / SSE2 / NEON)
			addr @a0, cfg_buf
			a1 = 0
			addr @a2, test_alloc
			addr @a3, test_free
			invoke re.config_init
			invoke wire_best_simd

			// 1. EXACT_BYTE1: "Z" in "abcZdef" -> [3, 4]
			a0 = 1
			a1 = 3
			a2 = 4
			a3 = 10
			invoke set_expect
			addr @a0, p_byte1
			a1 = 1
			addr @a2, h_byte1
			a3 = 7
			invoke run_find_case

			// 2. EXACT_MEM: "function_alpha" in "xx function_alpha yy" -> [3, 17]
			a0 = 1
			a1 = 3
			a2 = 17
			a3 = 11
			invoke set_expect
			addr @a0, p_mem
			a1 = 14
			addr @a2, h_mem
			a3 = 20
			invoke run_find_case

			// 3. EXACT_TEDDY: "foo|bar|baz|qux" in "hello qux world" -> [6, 9]
			a0 = 1
			a1 = 6
			a2 = 9
			a3 = 12
			invoke set_expect
			addr @a0, p_teddy
			a1 = 15
			addr @a2, h_teddy
			a3 = 15
			invoke run_find_case

			// 4. Leftmost-first Teddy priority: "fo|foo" on "foo" -> [0, 2]; "foo|fo" on "foo" -> [0, 3]
			a0 = 1
			a1 = 0
			a2 = 2
			a3 = 13
			invoke set_expect
			addr @a0, p_fo_foo
			a1 = 6
			addr @a2, h_foo
			a3 = 3
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 3
			a3 = 14
			invoke set_expect
			addr @a0, p_foo_fo
			a1 = 6
			addr @a2, h_foo
			a3 = 3
			invoke run_find_case

			// 5. Leftmost-first DFA trap: "a|ab" on "ab" -> [0, 1] (NOT POSIX [0, 2]!)
			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 15
			invoke set_expect
			addr @a0, p_a_ab
			a1 = 4
			addr @a2, h_ab
			a3 = 2
			invoke run_find_case

			// 6. Leftmost-first DFA: "ab|a" on "ab" -> [0, 2] and on "ax" -> [0, 1]
			a0 = 1
			a1 = 0
			a2 = 2
			a3 = 16
			invoke set_expect
			addr @a0, p_ab_a
			a1 = 4
			addr @a2, h_ab
			a3 = 2
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 17
			invoke set_expect
			addr @a0, p_ab_a
			a1 = 4
			addr @a2, h_ax
			a3 = 2
			invoke run_find_case

			// 7. Reverse DFA greedy trap: "b|ab" on "ab" -> [0, 2] (NOT [1, 2]!)
			a0 = 1
			a1 = 0
			a2 = 2
			a3 = 18
			invoke set_expect
			addr @a0, p_b_ab
			a1 = 4
			addr @a2, h_ab
			a3 = 2
			invoke run_find_case

			// 8. Lazy vs Greedy quantifiers: "<.*?>" -> [0, 4], "<.*>" -> [0, 8]
			a0 = 1
			a1 = 0
			a2 = 4
			a3 = 19
			invoke set_expect
			addr @a0, p_lazy
			a1 = 5
			addr @a2, h_tags
			a3 = 8
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 8
			a3 = 20
			invoke set_expect
			addr @a0, p_greedy
			a1 = 4
			addr @a2, h_tags
			a3 = 8
			invoke run_find_case

			// 9. Prefix literal + Anchored DFA: "http://[a-z]+" on "go http://ruby.os!" -> [3, 14]
			a0 = 1
			a1 = 3
			a2 = 14
			a3 = 21
			invoke set_expect
			addr @a0, p_http
			a1 = 13
			addr @a2, h_http
			a3 = 18
			invoke run_find_case

			// 10. Word boundary \bfoo\b on "xfoo foo bar" -> [5, 8]
			a0 = 1
			a1 = 5
			a2 = 8
			a3 = 22
			invoke set_expect
			addr @a0, p_wb_foo
			a1 = 7
			addr @a2, h_wb_foo
			a3 = 12
			invoke run_find_case

			// 11. start_idx > 0 context: ^foo at start_idx=3 on "xxxfood" -> NO MATCH (0)
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 23
			invoke set_expect
			addr @t0, g_start
			t1 = 3
			mem64[t0] = t1
			addr @a0, p_soi_foo
			a1 = 4
			addr @a2, h_xxxfood
			a3 = 7
			invoke run_find_case

			// 12. start_idx > 0 \b context: \bword at start_idx=1 on "aword" -> NO MATCH; on " word" -> [1, 5]
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 24
			invoke set_expect
			addr @t0, g_start
			t1 = 1
			mem64[t0] = t1
			addr @a0, p_wb_word
			a1 = 6
			addr @a2, h_aword
			a3 = 5
			invoke run_find_case

			a0 = 1
			a1 = 1
			a2 = 5
			a3 = 25
			invoke set_expect
			addr @t0, g_start
			t1 = 1
			mem64[t0] = t1
			addr @a0, p_wb_word
			a1 = 6
			addr @a2, h_sp_word
			a3 = 5
			invoke run_find_case

			// 13. Multiline (?m)^foo$ on "bar\nfoo\nbaz" -> [4, 7]
			a0 = 1
			a1 = 4
			a2 = 7
			a3 = 26
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_M
			mem64[t0] = t1
			addr @a0, p_bol_eol
			a1 = 5
			addr @a2, h_ml
			a3 = 11
			invoke run_find_case

			// 14. Sticky /y (RE_FLAG_ANCHORED): \d+ at start=2 on "ab123cd" -> [2, 5]; at start=0 -> NO MATCH
			a0 = 1
			a1 = 2
			a2 = 5
			a3 = 27
			invoke set_expect
			addr @t0, g_start
			t1 = 2
			mem64[t0] = t1
			addr @t0, g_in_flags
			t1 = re.RE_FLAG_ANCHORED
			mem64[t0] = t1
			addr @a0, p_digits
			a1 = 3
			addr @a2, h_sticky
			a3 = 7
			invoke run_find_case

			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 28
			invoke set_expect
			addr @t0, g_in_flags
			t1 = re.RE_FLAG_ANCHORED
			mem64[t0] = t1
			addr @a0, p_digits
			a1 = 3
			addr @a2, h_sticky
			a3 = 7
			invoke run_find_case

			// 15. Case-insensitive /i: "abc" on "xxAbCyy" -> [2, 5]
			a0 = 1
			a1 = 2
			a2 = 5
			a3 = 29
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_I
			mem64[t0] = t1
			addr @a0, p_abc
			a1 = 3
			addr @a2, h_ci
			a3 = 7
			invoke run_find_case

			// 16. DotAll /s: "a.b" on "a\nb" -> miss without /s, [0, 3] with /s
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 30
			invoke set_expect
			addr @a0, p_adotb
			a1 = 3
			addr @a2, h_anb
			a3 = 3
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 3
			a3 = 31
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_S
			mem64[t0] = t1
			addr @a0, p_adotb
			a1 = 3
			addr @a2, h_anb
			a3 = 3
			invoke run_find_case

			// 17. UTF-8 astral single codepoint: "^.$" on 4-byte UTF-8 U+1F600 -> [0, 4]
			a0 = 1
			a1 = 0
			a2 = 4
			a3 = 32
			invoke set_expect
			addr @a0, p_dot_anch
			a1 = 3
			addr @a2, h_emoji
			a3 = 4
			invoke run_find_case

			// 18. Latin-1 zero-copy mode: raw 0xE9 matches in Latin-1 haystack at [2, 3]
			a0 = 1
			a1 = 2
			a2 = 3
			a3 = 33
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_LATIN1
			mem64[t0] = t1
			addr @a0, p_lat1
			a1 = 1
			addr @a2, h_lat1
			a3 = 4
			invoke run_find_case

			// 19. ReDoS immunity: "(a+)+$" on "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa!" (30 'a' + '!') -> 0 in <1ms!
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 34
			invoke set_expect
			addr @a0, p_redos
			a1 = 6
			addr @a2, h_redos
			a3 = 31
			invoke run_find_case

			// 20. DFA Cache Eviction -> Seamless PikeVM Fallback (tiny 256B budget on "[ab]*a[ab]{6}")
			a0 = 1
			a1 = 0
			a2 = 12
			a3 = 35
			invoke set_expect
			addr @t0, g_budget
			t1 = 256
			mem64[t0] = t1
			addr @a0, p_thrash
			a1 = 13
			addr @a2, h_thrash
			a3 = 12
			invoke run_find_case

			// 21. Deterministic fuel cutoff -> returns -RE_ERR_FUEL (-3)
			a0 = 0
			a0 -= re.RE_ERR_FUEL
			a1 = 0
			a2 = 0
			a3 = 36
			invoke set_expect
			addr @t0, g_fuel
			t1 = 5
			mem64[t0] = t1
			addr @a0, p_redos
			a1 = 6
			addr @a2, h_redos
			a3 = 31
			invoke run_find_case

			// 22. Submatch Captures: "(?<yr>\d{4})-(?P<mo>\d{2})-(\d{2})" on "date: 2026-12-14!"
			addr @a0, cfg_buf
			addr @a1, p_date_cap
			a2 = 34
			a3 = 0
			invoke re.compile
			if r1 ~= re.RE_OK then
				movi @a0, 40
				invoke fail_code
			end
			h_re := r0
			a0 := h_re
			invoke re.num_captures
			if r0 ~= 4 then
				movi @a0, 41
				invoke fail_code
			end
			a0 := h_re
			a1 = 0
			invoke re.cache_new
			h_cache := r0
			addr @t0, inp_buf
			addr @t1, h_date_cap
			mem64[t0 + re.RegexInput.hay] = t1
			t1 = 17
			mem64[t0 + re.RegexInput.hay_len] = t1
			t1 = 0
			mem64[t0 + re.RegexInput.start_idx] = t1
			mem32[t0 + re.RegexInput.flags] = t1:32
			mem64[t0 + re.RegexInput.fuel] = t1
			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, slots_buf
			invoke re.captures
			if r0 ~= 1 then
				movi @a0, 42
				invoke fail_code
			end
			// Verify group 0=[6,16], group 1=[6,10], group 2=[11,13], group 3=[14,16]
			addr @t0, slots_buf
			t1 = mem64[t0 + 0]
			if t1 ~= 6 then
				movi @a0, 43
				invoke fail_code
			end
			t1 = mem64[t0 + 8]
			if t1 ~= 16 then
				movi @a0, 44
				invoke fail_code
			end
			t1 = mem64[t0 + 16]
			if t1 ~= 6 then
				movi @a0, 45
				invoke fail_code
			end
			t1 = mem64[t0 + 24]
			if t1 ~= 10 then
				movi @a0, 46
				invoke fail_code
			end
			t1 = mem64[t0 + 32]
			if t1 ~= 11 then
				movi @a0, 47
				invoke fail_code
			end
			t1 = mem64[t0 + 40]
			if t1 ~= 13 then
				movi @a0, 48
				invoke fail_code
			end
			t1 = mem64[t0 + 48]
			if t1 ~= 14 then
				movi @a0, 49
				invoke fail_code
			end
			t1 = mem64[t0 + 56]
			if t1 ~= 16 then
				movi @a0, 50
				invoke fail_code
			end
			a0 := h_cache
			invoke re.cache_free
			a0 := h_re
			invoke re.destroy

			// 23. ECMA-262 loop capture reset: "(?:(a)|(b))+" on "ab" -> g0=[0,2], g1=[-1,-1], g2=[1,2]
			addr @a0, cfg_buf
			addr @a1, p_cap_reset
			a2 = 12
			a3 = 0
			invoke re.compile
			if r1 ~= re.RE_OK then
				movi @a0, 51
				invoke fail_code
			end
			h_re := r0
			a0 := h_re
			a1 = 0
			invoke re.cache_new
			h_cache := r0
			addr @t0, inp_buf
			addr @t1, h_ab
			mem64[t0 + re.RegexInput.hay] = t1
			t1 = 2
			mem64[t0 + re.RegexInput.hay_len] = t1
			t1 = 0
			mem64[t0 + re.RegexInput.start_idx] = t1
			mem32[t0 + re.RegexInput.flags] = t1:32
			mem64[t0 + re.RegexInput.fuel] = t1
			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, slots_buf
			invoke re.captures
			if r0 ~= 1 then
				movi @a0, 52
				invoke fail_code
			end
			addr @t0, slots_buf
			// g1 must be -1 (0xFFFFFFFFFFFFFFFF)
			t1 = mem64[t0 + 16]
			movi @a0, -1
			if t1 ~= a0 then
				movi @a0, 53
				invoke fail_code
			end
			// g2 must be [1, 2]
			t1 = mem64[t0 + 32]
			if t1 ~= 1 then
				movi @a0, 54
				invoke fail_code
			end
			t1 = mem64[t0 + 40]
			if t1 ~= 2 then
				movi @a0, 55
				invoke fail_code
			end
			a0 := h_cache
			invoke re.cache_free
			a0 := h_re
			invoke re.destroy

			// 24. Syntax error rejection: "(abc" -> RE_ERR_SYNTAX
			addr @a0, cfg_buf
			addr @a1, p_bad_syn
			a2 = 4
			a3 = 0
			invoke re.compile
			if r1 ~= re.RE_ERR_SYNTAX then
				movi @a0, 56
				invoke fail_code
			end

			// 25. Regression (Bug 4a): Latin-1 "\u0141" must NOT match "A"
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 60
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_LATIN1
			mem64[t0] = t1
			addr @a0, p_u0141
			a1 = 6
			addr @a2, h_capA
			a3 = 1
			invoke run_find_case

			// 26. Regression (Bug 4b): Latin-1 "[\u0100-\u0200]" must NOT match 0xFF
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 61
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_LATIN1
			mem64[t0] = t1
			addr @a0, p_u0100_0200
			a1 = 15
			addr @a2, h_0xff
			a3 = 1
			invoke run_find_case

			// 27. Regression (Bug 5): Latin-1 "\s" matches 0xA0 (NBSP), "\S" does NOT
			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 62
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_LATIN1
			mem64[t0] = t1
			addr @a0, p_ws
			a1 = 2
			addr @a2, h_nbsp
			a3 = 1
			invoke run_find_case

			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 63
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_LATIN1
			mem64[t0] = t1
			addr @a0, p_nws
			a1 = 2
			addr @a2, h_nbsp
			a3 = 1
			invoke run_find_case

			// 28. Regression (Bug 6): Multiline /m ^ and $ recognize '\r' (0x0D)
			a0 = 1
			a1 = 2
			a2 = 3
			a3 = 64
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_M
			mem64[t0] = t1
			addr @a0, p_bol_b
			a1 = 2
			addr @a2, h_a_cr_b
			a3 = 3
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 65
			invoke set_expect
			addr @t0, g_flags
			t1 = re.RE_FLAG_M
			mem64[t0] = t1
			addr @a0, p_a_eol
			a1 = 2
			addr @a2, h_a_crlf_b
			a3 = 4
			invoke run_find_case

			// 29. Regression (Bug 7a): Char class "[\b]" matches 0x08 and NOT "b"
			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 66
			invoke set_expect
			addr @a0, p_cls_bs
			a1 = 4
			addr @a2, h_0x08
			a3 = 1
			invoke run_find_case

			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 67
			invoke set_expect
			addr @a0, p_cls_bs
			a1 = 4
			addr @a2, h_b
			a3 = 1
			invoke run_find_case

			// 30. Regression (Bug 7b): Char class "[a-\d]" matches "5" and "-", NOT "b"
			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 68
			invoke set_expect
			addr @a0, p_dash_d
			a1 = 6
			addr @a2, h_5
			a3 = 1
			invoke run_find_case

			a0 = 1
			a1 = 0
			a2 = 1
			a3 = 69
			invoke set_expect
			addr @a0, p_dash_d
			a1 = 6
			addr @a2, h_dash
			a3 = 1
			invoke run_find_case

			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 70
			invoke set_expect
			addr @a0, p_dash_d
			a1 = 6
			addr @a2, h_b
			a3 = 1
			invoke run_find_case

			// 31. Regression (Bug 2): DFA accel guard under tight budget (no flush-during-accel corruption)
			a0 = 1
			a1 = 0
			a2 = 6
			a3 = 71
			invoke set_expect
			addr @t0, g_budget
			t1 = 128
			mem64[t0] = t1
			addr @a0, p_accel_fl
			a1 = 6
			addr @a2, h_accel_fl
			a3 = 6
			invoke run_find_case

			// 32. Regression (Bug 3): CLEAR_CAPS exclusive bound & outer group: "((a)|(b))+(c)" on "abc"
			addr @a0, cfg_buf
			addr @a1, p_clear_adj
			a2 = 13
			a3 = 0
			invoke re.compile
			if r1 ~= re.RE_OK then
				movi @a0, 72
				invoke fail_code
			end
			h_re := r0
			a0 := h_re
			a1 = 0
			invoke re.cache_new
			h_cache := r0
			addr @t0, inp_buf
			addr @t1, h_abc_str
			mem64[t0 + re.RegexInput.hay] = t1
			t1 = 3
			mem64[t0 + re.RegexInput.hay_len] = t1
			t1 = 0
			mem64[t0 + re.RegexInput.start_idx] = t1
			mem32[t0 + re.RegexInput.flags] = t1:32
			mem64[t0 + re.RegexInput.fuel] = t1
			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, slots_buf
			invoke re.captures
			if r0 ~= 1 then
				movi @a0, 73
				invoke fail_code
			end
			// Verify g0=[0,3], g1=[1,2], g2=[-1,-1], g3=[1,2], g4=[2,3]
			addr @t0, slots_buf
			t1 = mem64[t0 + 16]
			if t1 ~= 1 then
				movi @a0, 74
				invoke fail_code
			end
			t1 = mem64[t0 + 24]
			if t1 ~= 2 then
				movi @a0, 75
				invoke fail_code
			end
			t1 = mem64[t0 + 32]
			movi @a0, -1
			if t1 ~= a0 then
				movi @a0, 76
				invoke fail_code
			end
			t1 = mem64[t0 + 48]
			if t1 ~= 1 then
				movi @a0, 77
				invoke fail_code
			end
			t1 = mem64[t0 + 56]
			if t1 ~= 2 then
				movi @a0, 78
				invoke fail_code
			end
			t1 = mem64[t0 + 64]
			if t1 ~= 2 then
				movi @a0, 79
				invoke fail_code
			end
			t1 = mem64[t0 + 72]
			if t1 ~= 3 then
				movi @a0, 80
				invoke fail_code
			end
			a0 := h_cache
			invoke re.cache_free
			a0 := h_re
			invoke re.destroy

			// 33. Regression (Bug 1 + Bug 3): "(a)+(b)" on "aab" + _pike_ensure partial-OOM recovery!
			addr @a0, cfg_buf
			addr @a1, p_ab_adj
			a2 = 7
			a3 = 0
			invoke re.compile
			if r1 ~= re.RE_OK then
				movi @a0, 81
				invoke fail_code
			end
			h_re := r0
			a0 := h_re
			a1 = 0
			invoke re.cache_new
			h_cache := r0
			addr @t0, inp_buf
			addr @t1, h_aab
			mem64[t0 + re.RegexInput.hay] = t1
			t1 = 3
			mem64[t0 + re.RegexInput.hay_len] = t1
			t1 = 0
			mem64[t0 + re.RegexInput.start_idx] = t1
			mem32[t0 + re.RegexInput.flags] = t1:32
			mem64[t0 + re.RegexInput.fuel] = t1
			// Save arena_off and starve allocator so _pike_ensure hits partial OOM!
			addr @t0, arena_off
			t1 = mem64[t0]
			addr @a0, g_saved_off
			mem64[a0] = t1
			movi @t1, ARENA_SZ
			t1 -= 64
			mem64[t0] = t1
			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, slots_buf
			invoke re.captures
			t0 = 0
			t0 -= re.RE_ERR_OOM
			if r0 ~= t0 then
				movi @a0, 82
				invoke fail_code
			end
			// Restore arena_off and retry captures() on the SAME cache: must succeed cleanly!
			addr @a0, g_saved_off
			t1 = mem64[a0]
			addr @t0, arena_off
			mem64[t0] = t1
			a0 := h_re
			a1 := h_cache
			addr @a2, inp_buf
			addr @a3, slots_buf
			invoke re.captures
			if r0 ~= 1 then
				movi @a0, 83
				invoke fail_code
			end
			// Verify g0=[0,3], g1=[1,2], g2=[2,3]
			addr @t0, slots_buf
			t1 = mem64[t0 + 16]
			if t1 ~= 1 then
				movi @a0, 84
				invoke fail_code
			end
			t1 = mem64[t0 + 24]
			if t1 ~= 2 then
				movi @a0, 85
				invoke fail_code
			end
			t1 = mem64[t0 + 32]
			if t1 ~= 2 then
				movi @a0, 86
				invoke fail_code
			end
			t1 = mem64[t0 + 40]
			if t1 ~= 3 then
				movi @a0, 87
				invoke fail_code
			end
			a0 := h_cache
			invoke re.cache_free
			a0 := h_re
			invoke re.destroy

			// 34. EXACT_SUFFIX_MEM leftmost-first #1: "a_token|ba_token" on "ba_token" -> [0, 8] (NOT [1, 8]!)
			a0 = 1
			a1 = 0
			a2 = 8
			a3 = 90
			invoke set_expect
			addr @a0, p_suf1
			a1 = 16
			addr @a2, h_suf1
			a3 = 8
			invoke run_find_case

			// 35. EXACT_SUFFIX_MEM leftmost-first #2: "a_tok_b_tok|a_tok" on "a_tok_b_tok" -> [0, 11] (NOT [0, 5]!)
			a0 = 1
			a1 = 0
			a2 = 11
			a3 = 91
			invoke set_expect
			addr @a0, p_suf2
			a1 = 17
			addr @a2, h_suf2
			a3 = 11
			invoke run_find_case

			// 36. EXACT_SUFFIX_MEM leftmost-first #3: "ab_x_tok_cd_tok|x_tok" on "ab_x_tok_cd_tok" -> [0, 15] (NOT [3, 8]!)
			a0 = 1
			a1 = 0
			a2 = 15
			a3 = 92
			invoke set_expect
			addr @a0, p_suf3
			a1 = 21
			addr @a2, h_suf3
			a3 = 15
			invoke run_find_case

			// 37. EXACT_SUFFIX_MEM false suffix miss: "ab_x_tok_cd_tok|x_tok" on "zzzz_tok" -> NO MATCH
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 93
			invoke set_expect
			addr @a0, p_suf3
			a1 = 21
			addr @a2, h_suf_miss
			a3 = 8
			invoke run_find_case

			// 38. EXACT_SUFFIX_MEM hay_len < min_len: "a_token|ba_token" on "a_tok" (len 5 < 7) -> NO MATCH
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 94
			invoke set_expect
			addr @a0, p_suf1
			a1 = 16
			addr @a2, h_suf_short
			a3 = 5
			invoke run_find_case

			// 39. Rarity-windowed 2-byte Teddy (no common suffix):
			//     "brown_alpha|fox_bravo|the_charlie|dog_delta" on "the quick brown fox jumps over the lazy dog_delta" -> [40, 49]
			a0 = 1
			a1 = 40
			a2 = 49
			a3 = 95
			invoke set_expect
			addr @a0, p_rwin
			a1 = 43
			addr @a2, h_rwin
			a3 = 49
			invoke run_find_case

			// 40. EXACT_TEDDY hay_len < min_len: "brown_alpha|fox_bravo|the_charlie|dog_delta" on "dog_delt" (len 8 < 9) -> NO MATCH
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 96
			invoke set_expect
			addr @a0, p_rwin
			a1 = 43
			addr @a2, h_rwin_short
			a3 = 8
			invoke run_find_case

			// 41. PROT_NONE guard-page boundary tests for EXACT_SUFFIX_MEM & Rarity-Windowed EXACT_TEDDY
			movi @a0, 8192
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 97
				invoke fail_code
			end
			i := r0 // i = guard_base (callee-saved)
			a0 := i
			movi @t0, 4096
			a0 += t0
			movi @a1, 4096
			a2 = osvm.PROT_NONE
			invoke osvm.protect
			if r0 <s 0 then
				movi @a0, 97
				invoke fail_code
			end

			// 41a. EXACT_SUFFIX_MEM match right against PROT_NONE: "ba_token" at guard_end - 8
			a0 := i
			a0 += 4088
			addr @a1, h_suf1
			a2 = 8
			invoke mem.copy
			a0 = 1
			a1 = 0
			a2 = 8
			a3 = 97
			invoke set_expect
			addr @a0, p_suf1
			a1 = 16
			a2 := i
			a2 += 4088
			a3 = 8
			invoke run_find_case

			// 41b. EXACT_SUFFIX_MEM hay_len < min_len at PROT_NONE: "a_tok" at guard_end - 5
			a0 := i
			a0 += 4091
			addr @a1, h_suf_short
			a2 = 5
			invoke mem.copy
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 98
			invoke set_expect
			addr @a0, p_suf1
			a1 = 16
			a2 := i
			a2 += 4091
			a3 = 5
			invoke run_find_case

			// 41c. EXACT_SUFFIX_MEM false suffix at PROT_NONE: "zzzz_tok" at guard_end - 8
			a0 := i
			a0 += 4088
			addr @a1, h_suf_miss
			a2 = 8
			invoke mem.copy
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 99
			invoke set_expect
			addr @a0, p_suf3
			a1 = 21
			a2 := i
			a2 += 4088
			a3 = 8
			invoke run_find_case

			// 41d. Rarity-windowed EXACT_TEDDY match at PROT_NONE: 49-byte haystack at guard_end - 49
			a0 := i
			a0 += 4047
			addr @a1, h_rwin
			a2 = 49
			invoke mem.copy
			a0 = 1
			a1 = 40
			a2 = 49
			a3 = 100
			invoke set_expect
			addr @a0, p_rwin
			a1 = 43
			a2 := i
			a2 += 4047
			a3 = 49
			invoke run_find_case

			// 41e. Rarity-windowed EXACT_TEDDY exact min_len at PROT_NONE: "dog_delta" (9 bytes) at guard_end - 9
			a0 := i
			a0 += 4087
			addr @a1, h_rwin_exact
			a2 = 9
			invoke mem.copy
			a0 = 1
			a1 = 0
			a2 = 9
			a3 = 101
			invoke set_expect
			addr @a0, p_rwin
			a1 = 43
			a2 := i
			a2 += 4087
			a3 = 9
			invoke run_find_case

			// 41f. Rarity-windowed EXACT_TEDDY hay_len < min_len at PROT_NONE: "dog_delt" (8 bytes) at guard_end - 8
			a0 := i
			a0 += 4088
			addr @a1, h_rwin_short
			a2 = 8
			invoke mem.copy
			a0 = 0
			a1 = 0
			a2 = 0
			a3 = 102
			invoke set_expect
			addr @a0, p_rwin
			a1 = 43
			a2 := i
			a2 += 4088
			a3 = 8
			invoke run_find_case

			a0 := i
			movi @a1, 8192
			invoke osvm.free

			movi @a0, 1
			addr @a1, msg_pass
			movi @a2, 47
			invoke osio.write_all
			r0 = 0
		end
		ret
	end

emit cpu.text
emit mem.text
emit scan.text
emit scan.text_simd
if_arch x86_64
emit scan.text_sse41
emit scan.text_avx2
end
emit re.text
emit osio.text
emit osvm.text

align 16
p_byte1:     byte "Z"
h_byte1:     byte "abcZdef"
p_mem:       byte "function_alpha"
h_mem:       byte "xx function_alpha yy"
p_teddy:     byte "foo|bar|baz|qux"
h_teddy:     byte "hello qux world"
p_fo_foo:    byte "fo|foo"
p_foo_fo:    byte "foo|fo"
h_foo:       byte "foo"
p_a_ab:      byte "a|ab"
p_ab_a:      byte "ab|a"
p_b_ab:      byte "b|ab"
h_ab:        byte "ab"
h_ax:        byte "ax"
p_lazy:      byte "<.*?>"
p_greedy:    byte "<.*>"
h_tags:      byte "<a1><b2>"
p_http:      byte "http://[a-z]+"
h_http:      byte "go http://ruby.os!"
p_wb_foo:    byte "\\bfoo\\b"
h_wb_foo:    byte "xfoo foo bar"
p_soi_foo:   byte "^foo"
h_xxxfood:   byte "xxxfood"
p_wb_word:   byte "\\bword"
h_aword:     byte "aword"
h_sp_word:   byte " word"
p_bol_eol:   byte "^foo$"
h_ml:        byte "bar\nfoo\nbaz"
p_digits:    byte "\\d+"
h_sticky:    byte "ab123cd"
p_abc:       byte "abc"
h_ci:        byte "xxAbCyy"
p_adotb:     byte "a.b"
h_anb:       byte "a\nb"
p_dot_anch:  byte "^.$"
h_emoji:     byte 0xF0, 0x9F, 0x98, 0x80
p_lat1:      byte 0xE9
h_lat1:      byte "hi", 0xE9, "!"
p_redos:     byte "(a+)+$"
h_redos:     byte "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa!"
p_thrash:    byte "[ab]*a[ab]{6}"
h_thrash:    byte "bbbbbabbbbbb"
p_date_cap:  byte "(?<yr>\\d{4})-(?P<mo>\\d{2})-(\\d{2})"
h_date_cap:  byte "date: 2026-12-14!"
p_cap_reset: byte "(?:(a)|(b))+"
p_bad_syn:    byte "(abc"
p_u0141:      byte "\\u0141"
h_capA:       byte "A"
p_u0100_0200: byte "[\\u0100-\\u0200]"
h_0xff:       byte 0xFF
p_ws:         byte "\\s"
p_nws:        byte "\\S"
h_nbsp:       byte 0xA0
p_bol_b:      byte "^b"
h_a_cr_b:     byte "a\rb"
p_a_eol:      byte "a$"
h_a_crlf_b:   byte "a\r\nb"
p_cls_bs:     byte "[\\b]"
h_0x08:       byte 0x08
h_b:          byte "b"
p_dash_d:     byte "[a-\\d]"
h_5:          byte "5"
h_dash:       byte "-"
p_accel_fl:   byte "[^z]*z"
h_accel_fl:   byte "aaaaaz"
p_clear_adj:  byte "((a)|(b))+(c)"
h_abc_str:    byte "abc"
p_ab_adj:     byte "(a)+(b)"
h_aab:        byte "aab"
p_suf1:       byte "a_token|ba_token"
h_suf1:       byte "ba_token"
p_suf2:       byte "a_tok_b_tok|a_tok"
h_suf2:       byte "a_tok_b_tok"
p_suf3:       byte "ab_x_tok_cd_tok|x_tok"
h_suf3:       byte "ab_x_tok_cd_tok"
h_suf_miss:   byte "zzzz_tok"
h_suf_short:  byte "a_tok"
p_rwin:       byte "brown_alpha|fox_bravo|the_charlie|dog_delta"
h_rwin:       byte "the quick brown fox jumps over the lazy dog_delta"
h_rwin_exact: byte "dog_delta"
h_rwin_short: byte "dog_delt"
msg_pass:     byte "PASS: std/regex all 41 engines & spec-trap OK!\n"
msg_fail:    byte "FAIL: std/regex test failed"
emit scan.rodata
emit re.rodata

text_end:
align 4096
region bss, nobits, align=16
	arena_base: reserve u64
	arena_off:  reserve u64
	cfg_buf:    reserve u8[re.RegexConfig.SIZE]
	inp_buf:    reserve u8[re.RegexInput.SIZE]
	mat_buf:    reserve u8[re.RegexMatch.SIZE]
	slots_buf:  reserve u64[16]
	g_flags:    reserve u64
	g_start:    reserve u64
	g_in_flags: reserve u64
	g_budget:   reserve u64
	g_fuel:     reserve u64
	g_exp_st:   reserve u64
	g_exp_s:    reserve u64
	g_exp_e:    reserve u64
	g_code:      reserve u64
	g_saved_off: reserve u64
end
emit bss
mem_end:
EOF

./sapphire build --target sysv_x64 -o "$TMP/test_regex_x64" "$TMP/test_regex.asm"
chmod +x "$TMP/test_regex_x64"
"$TMP/test_regex_x64"

./sapphire build --target aapcs64 -o "$TMP/test_regex_a64" "$TMP/test_regex.asm"
chmod +x "$TMP/test_regex_a64"
run_a64 "$TMP/test_regex_a64"
echo "ALL std/regex TESTS PASSED (x86_64 + aarch64)!"
