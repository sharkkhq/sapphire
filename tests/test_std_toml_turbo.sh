#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_toml_turbo.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
ALL5="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_a64"

echo "=== 1. std/toml.hydro & std/toml_writer.hydro: 0-Byte Import & Layer 1 Freestanding Boundary ==="
cat > "$TMP/imp_toml.asm" <<'EOF'
import "std/toml.hydro" as toml
EOF
cat > "$TMP/imp_writer.asm" <<'EOF'
import "std/toml_writer.hydro" as tw
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_toml.asm" -o "$TMP/imp_toml_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_toml_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/toml.hydro emitted $sz bytes on $tgt"; exit 1
	fi
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_writer.asm" -o "$TMP/imp_writer_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_writer_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/toml_writer.hydro emitted $sz bytes on $tgt"; exit 1
	fi
done
for mod in std/toml.hydro std/toml_writer.hydro; do
	if grep -rnE '(os/linux|abi/linux|\bsys_trap\b|^[[:space:]]*(syscall|svc|pin)\b|^[[:space:]]*region[[:space:]]+(data|bss)\b)' "$mod"; then
		echo "FAIL: $mod violates Layer 1 freestanding boundary"; exit 1
	fi
done
echo "PASS: 0-byte import (sysv_x64 + aapcs64) and Layer 1 freestanding boundary verified."

echo "=== 2. 6-ABI Static Proof (--contracts --pin-safe --lint --fmt) + Emitted Pin Check ==="
for mod in std/toml.hydro std/toml_writer.hydro std/scan.hydro std/fmt.hydro std/parse.hydro std/fmt_float.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL6" --pin-safe --lint --fmt --contracts --check-unemitted --failures-only "$mod" 2>&1) || {
		printf '%s\n' "$out"; echo "FAIL: sapphire check failed for $mod"; exit 1
	}
	if printf '%s\n' "$out" | grep -qE 'VIOLATED|UNPROVEN|pin-clobber|error:'; then
		printf '%s\n' "$out"; echo "FAIL: findings in $mod"; exit 1
	fi
	n_ok=$(printf '%s\n' "$out" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
	if [ "$n_ok" -ne 6 ]; then
		printf '%s\n' "$out"; echo "FAIL: expected 6 clean target summaries for $mod, got $n_ok"; exit 1
	fi
done
out=$("$SAPPHIRE" check --target "$ALL5" --pin-safe --lint --fmt --contracts --check-unemitted --failures-only std/unicode.hydro 2>&1) || {
	printf '%s\n' "$out"; echo "FAIL: sapphire check failed for std/unicode.hydro"; exit 1
}
if printf '%s\n' "$out" | grep -qE 'VIOLATED|UNPROVEN|pin-clobber|error:'; then
	printf '%s\n' "$out"; echo "FAIL: findings in std/unicode.hydro"; exit 1
fi
n_ok=$(printf '%s\n' "$out" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$n_ok" -ne 5 ]; then
	printf '%s\n' "$out"; echo "FAIL: expected 5 clean target summaries for std/unicode.hydro, got $n_ok"; exit 1
fi

cat > "$TMP/check_pin.asm" <<'EOF'
import "std/scan.hydro" as scan
import "std/fmt.hydro" as fmt
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/unicode.hydro" as uni
import "std/toml.hydro" as toml
pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit scan.rodata
emit scan.text
emit scan.text_simd
if_arch x86_64
	emit scan.text_sse41
	emit scan.text_avx2
end
emit fmt.text
emit ff.text
emit prs.text
emit prs.text_fp
emit uni.rodata
emit uni.text
emit uni.text_simd
if_arch x86_64
	emit uni.text_avx2
end
emit toml.text
emit toml.text_doc
emit toml.text_simd
if_arch x86_64
	emit toml.text_avx2
end
emit toml.text_writer
emit toml.text_writer_simd
if_arch x86_64
	emit toml.text_writer_avx2
end
EOF
PIN_OUT="$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64 --contracts "$TMP/check_pin.asm" 2>&1)" || {
	printf '%s\n' "$PIN_OUT"; echo "FAIL: pin harness check errored"; exit 1
}
if printf '%s\n' "$PIN_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|pin-clobber|error:'; then
	printf '%s\n' "$PIN_OUT"; echo "FAIL: emitted pin-safe contract proof failed"; exit 1
fi
PIN_SUM=$(printf '%s\n' "$PIN_OUT" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$PIN_SUM" -ne 4 ]; then
	printf '%s\n' "$PIN_OUT"; echo "FAIL: expected 4 clean pin-harness summaries, got $PIN_SUM"; exit 1
fi
echo "PASS: 6-ABI static proofs clean and emitted r15/x28 pin harness 100% PROVEN (reader+writer+SIMD+AVX2)."

echo "=== 3. Hydro FFI Interop Check (Reader + Writer via unified std/toml.hydro) ==="
cat > "$TMP/interop_turbo.hydro" <<'EOF'
import "std/toml.hydro" as toml
import "std/toml/types.asm" as tt
import "std/toml_writer.hydro" as tw

const assert(sizeof(toml.TomlDateTime) == sizeof(tw.TomlDateTime))
const assert(sizeof(toml.TomlWriter) == sizeof(tw.TomlWriter))
const assert(sizeof(toml.TomlToken) == sizeof(tt.TomlToken))

region text
	function test_reader(p: *toml.TomlParser, ev: *toml.TomlEvent, src: *const u8, slen: usize, toks: *toml.TomlToken, doc: *toml.TomlDoc, out: *u8, cap: usize, idx: *u32, dt: *toml.TomlDateTime): bool
		toml.init(p, src, slen)
		local tk: i64 = toml.next(p, ev)
		local okv: bool = toml.validate(src, slen)
		local okd: bool = toml.parse_doc(src, slen, toks, 64, doc)
		local ti: i64 = toml.table_get(doc, -1, src, 1)
		local iv, iok = toml.as_i64(doc, 0)
		local fb, fok = toml.as_f64_bits(doc, 0)
		local bv, bok = toml.as_bool(doc, 0)
		local dok: bool = toml.as_datetime(doc, 0, dt)
		local ul, uok = toml.unescape_tok(doc, 0, out, cap)
		local cnt: i64 = toml.index_structural(src, slen, idx, 64)
		local reader: *tt.TomlParser = p
		local simd: bool = toml.parse_doc_simd(src, slen, toks, 64, doc)
		local avx: bool = toml.parse_doc_avx2(src, slen, toks, 64, doc)
		toml.init(reader, src, slen)
		return tk >= -1 and okv and okd and ti >= -1 and iok and iv == 0 and fok and fb == 0 and bok and bv and dok and uok and ul >= 0 and cnt >= -2 and simd and avx
	end

	function test_writer(w: *toml.TomlWriter, dst: *u8, cap: usize, key: *const u8, klen: usize, dt: *toml.TomlDateTime, kvs: *const toml.TomlStrKv, count: usize, stk: *u8, scap: usize): bool
		local writer: *tw.TomlWriter = w
		local kv: *const tw.TomlStrKv = kvs
		toml.writer_init(writer, dst, cap)
		toml.writer_set_stack(w, stk, scap)
		local l1: usize = toml.writer_len(w)
		local o1: bool = toml.writer_ok(w)
		local r1: bool = toml.writer_table(w, key, klen)
		local r2: bool = toml.writer_array_table(w, key, klen)
		local r3: bool = toml.writer_key(w, key, klen)
		local r4: bool = toml.writer_str(w, key, klen)
		local r5: bool = toml.writer_literal_str(w, key, klen)
		local r6: bool = toml.writer_i64(w, -42)
		local r7: bool = toml.writer_u64(w, 42)
		local r8: bool = toml.writer_hex_u64(w, 255)
		local r9: bool = toml.writer_bool(w, true)
		local r10: bool = toml.writer_f64_bits(w, 0)
		local r11: bool = toml.writer_datetime(w, dt)
		local r12: bool = toml.writer_array_begin(w)
		local r13: bool = toml.writer_array_end(w)
		local r14: bool = toml.writer_inline_table_begin(w)
		local r15: bool = toml.writer_inline_table_end(w)
		local r16: bool = toml.writer_kv_i64(w, key, klen, -7)
		local r17: bool = toml.writer_kv_u64(w, key, klen, 7)
		local r18: bool = toml.writer_kv_bool(w, key, klen, true)
		local r19: bool = toml.writer_kv_f64_bits(w, key, klen, 0)
		local r20: bool = toml.writer_kv_datetime(w, key, klen, dt)
		local r21: bool = toml.writer_kv_str(w, kvs)
		local r22: bool = toml.writer_kv_str_batch(w, kvs, count)
		local r23: bool = toml.writer_key_simd(w, key, klen)
		local r24: bool = toml.writer_str_simd(w, key, klen)
		local r25: bool = toml.writer_kv_str_simd(w, kv)
		local r26: bool = toml.writer_kv_str_batch_simd(w, kvs, count)
		local r27: bool = toml.writer_key_avx2(w, key, klen)
		local r28: bool = toml.writer_str_avx2(w, key, klen)
		local r29: bool = toml.writer_kv_str_avx2(w, kvs)
		local r30: bool = toml.writer_kv_str_batch_avx2(w, kvs, count)
		return l1 >= 0 and o1 and r1 and r2 and r3 and r4 and r5 and r6 and r7 and r8 and r9 and r10 and r11 and r12 and r13 and r14 and r15 and r16 and r17 and r18 and r19 and r20 and r21 and r22 and r23 and r24 and r25 and r26 and r27 and r28 and r29 and r30
	end
end
EOF
HYDRO_OUT="$("$HYDRO" check "$TMP/interop_turbo.hydro" 2>&1)"
if [ "$HYDRO_OUT" != "ok" ]; then
	printf '%s\n' "$HYDRO_OUT"
	echo "FAIL: hydro check failed"; exit 1
fi
echo "PASS: ./hydro check passed (reader + writer FFI via unified std/toml.hydro)."

echo "=== 4. Dual-Arch Runtime Verification (sysv_x64 native + qemu-aarch64) ==="
cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/mem.hydro" as mem
import "std/fmt.hydro" as fmt
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs
import "std/unicode.hydro" as uni
import "std/toml.hydro" as toml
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
			movi @a0, 1
			addr @a1, msg_fail_pre
			movi @a2, 10
			invoke osio.write_all
			a0 := code
			invoke write_u64_stdout
			movi @a0, 1
			addr @a1, msg_nl
			movi @a2, 1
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
			a0 = 1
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

// mem_eq(a: arg0, b: arg1, len: arg2) -> ret0 = 1 if equal else 0
align 4
mem_eq:
	do
		let a @ abi.arg0, b @ abi.arg1, n @ abi.arg2
		let va @ abi.t0, vb @ abi.t1
		let res @ abi.ret0
		while n >u 0 do
			va = mem8[a]
			vb = mem8[b]
			if va ~= vb then
				res = 0
				ret
			end
			a += 1
			b += 1
			n -= 1
		end
		res = 1
		ret
	end

// Arch-specific best (AVX2 when available on x86_64, else SIMD/NEON) wrappers
align 4
call_toml_index_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.index_structural_avx2
		jmp toml.index_structural_simd
	elseif_arch aarch64
		b toml.index_structural_simd
	end

align 4
call_toml_validate_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.validate_avx2
		jmp toml.validate_simd
	elseif_arch aarch64
		b toml.validate_simd
	end

align 4
call_toml_parse_doc_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.parse_doc_avx2
		jmp toml.parse_doc_simd
	elseif_arch aarch64
		b toml.parse_doc_simd
	end

align 4
call_scan_bare_key_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.scan_bare_key_avx2
		jmp scan.scan_bare_key_simd
	elseif_arch aarch64
		b scan.scan_bare_key_simd
	end

align 4
call_scan_toml_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.scan_toml_str_avx2
		jmp scan.scan_toml_str_simd
	elseif_arch aarch64
		b scan.scan_toml_str_simd
	end

align 4
call_scan_lit_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.scan_lit_str_avx2
		jmp scan.scan_lit_str_simd
	elseif_arch aarch64
		b scan.scan_lit_str_simd
	end

align 4
call_copy_escape_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz scan.copy_escape_quoted_avx2
		jmp scan.copy_escape_quoted_simd
	elseif_arch aarch64
		b scan.copy_escape_quoted_simd
	end

align 4
call_utf8_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz uni.validate_utf8_avx2
		jmp uni.validate_utf8_simd
	elseif_arch aarch64
		b uni.validate_utf8_simd
	end

align 4
call_writer_key_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.writer_key_avx2
		jmp toml.writer_key_simd
	elseif_arch aarch64
		b toml.writer_key_simd
	end

align 4
call_writer_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.writer_str_avx2
		jmp toml.writer_str_simd
	elseif_arch aarch64
		b toml.writer_str_simd
	end

align 4
call_writer_kv_str_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.writer_kv_str_avx2
		jmp toml.writer_kv_str_simd
	elseif_arch aarch64
		b toml.writer_kv_str_simd
	end

align 4
call_writer_kv_str_batch_best:
	if_arch x86_64
		mov rax, qword [rip + has_avx2]
		test rax, rax
		jnz toml.writer_kv_str_batch_avx2
		jmp toml.writer_kv_str_batch_simd
	elseif_arch aarch64
		b toml.writer_kv_str_batch_simd
	end

// check_scan_parity(ptr, len, expected (-1=auto), code, kind 0=bare 1=toml_str 2=lit_str)
align 4
check_scan_parity:
	do
		let ptr @ abi.s0, slen @ abi.s1, expected @ abi.s2, code @ abi.s3, kind @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ptr := a0
			slen := a1
			expected := a2
			code := a3
			kind := a4
			if kind == 0 then
				a0 := ptr
				a1 := slen
				invoke scan.scan_bare_key
				movi @t0, -1
				if expected == t0 then
					expected := r0
				elseif r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke scan.scan_bare_key_simd
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke call_scan_bare_key_best
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
			elseif kind == 1 then
				a0 := ptr
				a1 := slen
				invoke scan.scan_toml_str
				movi @t0, -1
				if expected == t0 then
					expected := r0
				elseif r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke scan.scan_toml_str_simd
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke call_scan_toml_str_best
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
			else
				a0 := ptr
				a1 := slen
				invoke scan.scan_lit_str
				movi @t0, -1
				if expected == t0 then
					expected := r0
				elseif r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke scan.scan_lit_str_simd
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
				a0 := ptr
				a1 := slen
				invoke call_scan_lit_str_best
				if r0 ~= expected then
					a0 := code
					invoke fail_code
				end
			end
			r0 := expected
		end
		ret
	end

// check_utf8_parity(ptr, len, expected (-1=auto), code)
align 4
check_utf8_parity:
	do
		let ptr @ abi.s0, slen @ abi.s1, expected @ abi.s2, code @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ptr := a0
			slen := a1
			expected := a2
			code := a3
			a0 := ptr
			a1 := slen
			invoke uni.validate_utf8
			movi @t0, -1
			if expected == t0 then
				expected := r0
			elseif r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			invoke uni.validate_utf8_simd
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := ptr
			a1 := slen
			invoke call_utf8_best
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			r0 := expected
		end
		ret
	end

// check_copy_vector(src, srclen, exp_ptr, exp_len, code)
align 4
check_copy_vector:
	do
		let src @ abi.s0, slen @ abi.s1, eptr @ abi.s2, elen @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := a0
			slen := a1
			eptr := a2
			elen := a3
			code := a4
			// scalar
			addr @a0, copy_out1
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke scan.copy_escape_quoted
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out1
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			// simd
			addr @a0, copy_out2
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke scan.copy_escape_quoted_simd
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out2
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out1
			addr @a1, copy_out2
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			// best
			addr @a0, copy_out3
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke call_copy_escape_best
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out3
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out1
			addr @a1, copy_out3
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

// check_copy_auto(src, srclen, code) — parity across scalar/simd/best
align 4
check_copy_auto:
	do
		let src @ abi.s0, slen @ abi.s1, code @ abi.s2, rlen @ abi.s3, rok @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := a0
			slen := a1
			code := a2
			addr @a0, copy_out1
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke scan.copy_escape_quoted
			rlen := r0
			rok := r1
			addr @a0, copy_out2
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke scan.copy_escape_quoted_simd
			if r0 ~= rlen then
				a0 := code
				invoke fail_code
			end
			if r1 ~= rok then
				a0 := code
				invoke fail_code
			end
			addr @a0, copy_out3
			movi @a1, 1024
			a2 := src
			a3 := slen
			invoke call_copy_escape_best
			if r0 ~= rlen then
				a0 := code
				invoke fail_code
			end
			if r1 ~= rok then
				a0 := code
				invoke fail_code
			end
			if rok ~= 0 then
				addr @a0, copy_out1
				addr @a1, copy_out2
				a2 := rlen
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
				addr @a0, copy_out1
				addr @a1, copy_out3
				a2 := rlen
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
			end
		end
		ret
	end

// call_fmt_kind(dst:arg0, cap:arg1, val:arg2, kind:arg3) -> (len, ok)
align 4
call_fmt_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			if a3 == 0 then
				invoke fmt.u64_dec
			elseif a3 == 1 then
				invoke fmt.i64_dec
			elseif a3 == 2 then
				invoke fmt.u64_hex
			elseif a3 == 3 then
				invoke fmt.u64_dec2
			else
				invoke fmt.u64_dec4
			end
		end
		ret
	end

// check_fmt_one(kind, val, exp_ptr, exp_len, code)
align 4
check_fmt_one:
	do
		let kind @ abi.s0, val @ abi.s1, eptr @ abi.s2, elen @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out: u8[64]), align 16
			kind := a0
			val := a1
			eptr := a2
			elen := a3
			code := a4
			// full cap=64
			addr_stack @a0, frame.out
			movi @a1, 64
			a2 := val
			a3 := kind
			invoke call_fmt_kind
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr_stack @a0, frame.out
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			// exact fit cap=elen
			addr_stack @a0, frame.out
			a1 := elen
			a2 := val
			a3 := kind
			invoke call_fmt_kind
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			// cap=elen-1 must fail (ok=0,len=0)
			addr_stack @a0, frame.out
			a1 := elen
			a1 -= 1
			a2 := val
			a3 := kind
			invoke call_fmt_kind
			if r1 ~= 0 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= 0 then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

// stream_next_valid(src, len) -> ret0 = 1 if streaming next reaches EOF without ERR
align 4
stream_next_valid:
	do
		let src @ abi.s0, slen @ abi.s1, p @ abi.s2, ev @ abi.s3, iter @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := a0
			slen := a1
			addr @p, parser_buf
			addr @ev, event_buf
			a0 := p
			a1 := src
			a2 := slen
			invoke toml.init
			iter = 0
			.loop:
			movi @t0, 4096
			if iter >=u t0 then
				r0 = 0
				goto .done
			end
			a0 := p
			a1 := ev
			invoke toml.next
			movi @t0, -1
			if r0 == t0 then
				r0 = 0
				goto .done
			end
			if r0 == toml.TOML_EOF then
				r0 = 1
				goto .done
			end
			iter += 1
			goto .loop
			.done:
		end
		ret
	end

// check_parse_dec(ptr, avail, exp_val, exp_ok, code, kind 0=dec2 1=dec4)
align 4
check_parse_dec:
	do
		let ptr @ abi.s0, avail @ abi.s1, expv @ abi.s2, expo @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kind_v: u64), align 16
			ptr := a0
			avail := a1
			expv := a2
			expo := a3
			code := a4
			mem64[stack + frame.kind_v] = a5
			a0 := ptr
			a1 := ptr
			a1 += avail
			a2 = mem64[stack + frame.kind_v]
			if a2 == 0 then
				invoke prs.parse_dec2
			else
				invoke prs.parse_dec4
			end
			if r0 ~= expv then
				a0 := code
				invoke fail_code
			end
			if r1 ~= expo then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

// check_f64_shortest(fbits, exp_ptr, exp_len, code)
align 4
check_f64_shortest:
	do
		let fbits @ abi.s0, eptr @ abi.s1, elen @ abi.s2, code @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(out: u8[64]), align 16
			fbits := a0
			eptr := a1
			elen := a2
			code := a3
			a0 := fbits
			addr_stack @a1, frame.out
			movi @a2, 64
			invoke ff.write_f64_shortest
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr_stack @a0, frame.out
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

// ---- Test M1 Primitives ----
align 4
test_m1:
	do
		let tptr @ abi.s0, tend @ abi.s1, code @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// scan_bare_key vectors
			addr @tptr, scan_bare_table
			addr @tend, scan_bare_table_end
			code = 100
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				movi @a4, 0
				invoke check_scan_parity
				tptr += 24
				code += 1
			end
			// scan_toml_str vectors
			addr @tptr, scan_toml_table
			addr @tend, scan_toml_table_end
			code = 120
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				movi @a4, 1
				invoke check_scan_parity
				tptr += 24
				code += 1
			end
			// scan_lit_str vectors
			addr @tptr, scan_lit_table
			addr @tend, scan_lit_table_end
			code = 140
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				movi @a4, 2
				invoke check_scan_parity
				tptr += 24
				code += 1
			end
			// copy_escape_quoted vectors
			addr @tptr, copy_vec_table
			addr @tend, copy_vec_table_end
			code = 160
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 = mem64[tptr + 24]
				a4 := code
				invoke check_copy_vector
				tptr += 32
				code += 1
			end
			// validate_utf8 vectors
			addr @tptr, utf8_vec_table
			addr @tend, utf8_vec_table_end
			code = 180
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				invoke check_utf8_parity
				tptr += 24
				code += 1
			end
			// fmt u64_dec/i64_dec/u64_hex/u64_dec2/u64_dec4 vectors
			addr @tptr, fmt_vec_table
			addr @tend, fmt_vec_table_end
			code = 200
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 = mem64[tptr + 24]
				a4 := code
				invoke check_fmt_one
				tptr += 32
				code += 1
			end
			// scale_f64_bits vectors
			addr @tptr, scale_vec_table
			addr @tend, scale_vec_table_end
			code = 220
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				invoke prs.scale_f64_bits
				t0 = mem64[tptr + 24]
				if r0 ~= t0 then
					a0 := code
					invoke fail_code
				end
				tptr += 32
				code += 1
			end
			// parse_dec2 / parse_dec4 exact spans & malformed
			addr @a0, dec2_ok
			movi @a1, 2
			movi @a2, 42
			movi @a3, 1
			movi @a4, 240
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec2_ok3
			movi @a1, 3
			movi @a2, 42
			movi @a3, 1
			movi @a4, 241
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec2_07
			movi @a1, 2
			movi @a2, 7
			movi @a3, 1
			movi @a4, 242
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec2_ok
			movi @a1, 1
			movi @a2, 0
			movi @a3, 0
			movi @a4, 243
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec2_bad
			movi @a1, 2
			movi @a2, 0
			movi @a3, 0
			movi @a4, 244
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec2_ok
			movi @a1, 0
			movi @a2, 0
			movi @a3, 0
			movi @a4, 245
			movi @a5, 0
			invoke check_parse_dec
			addr @a0, dec4_ok
			movi @a1, 4
			movi @a2, 2026
			movi @a3, 1
			movi @a4, 246
			movi @a5, 1
			invoke check_parse_dec
			addr @a0, dec4_0007
			movi @a1, 4
			movi @a2, 7
			movi @a3, 1
			movi @a4, 247
			movi @a5, 1
			invoke check_parse_dec
			addr @a0, dec4_ok5
			movi @a1, 5
			movi @a2, 2026
			movi @a3, 1
			movi @a4, 248
			movi @a5, 1
			invoke check_parse_dec
			addr @a0, dec4_bad
			movi @a1, 4
			movi @a2, 0
			movi @a3, 0
			movi @a4, 249
			movi @a5, 1
			invoke check_parse_dec
			addr @a0, dec4_ok
			movi @a1, 3
			movi @a2, 0
			movi @a3, 0
			movi @a4, 250
			movi @a5, 1
			invoke check_parse_dec
			// write_f64_shortest vectors
			addr @tptr, f64_vec_table
			addr @tend, f64_vec_table_end
			code = 260
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				invoke check_f64_shortest
				tptr += 24
				code += 1
			end
		end
		ret
	end

// ---- Test TOML v1.0 Compliance & Parity ----

// check_toml_vector(src, len, expected (0/1), code)
align 4
check_toml_vector:
	do
		let src @ abi.s0, slen @ abi.s1, expected @ abi.s2, code @ abi.s3, ic @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, nbytes: u64), align 16
			src := a0
			slen := a1
			expected := a2
			code := a3
			// validate scalar / simd / best
			a0 := src
			a1 := slen
			invoke toml.validate
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			invoke toml.validate_simd
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			invoke call_toml_validate_best
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			// parse_doc scalar / simd / best
			a0 := src
			a1 := slen
			addr @a2, tok_sc
			movi @a3, 512
			addr @a4, doc_sc
			invoke toml.parse_doc
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			addr @a2, tok_simd
			movi @a3, 512
			addr @a4, doc_simd
			invoke toml.parse_doc_simd
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
			// compare token tapes when valid
			if expected ~= 0 then
				addr @t0, doc_sc
				t0:32 = mem32[t0 + toml.TomlDoc.count]
				mem64[stack + frame.cnt] = t0
				addr @t1, doc_simd
				t1:32 = mem32[t1 + toml.TomlDoc.count]
				if t0 ~= t1 then
					a0 := code
					invoke fail_code
				end
				addr @t1, doc_best
				t1:32 = mem32[t1 + toml.TomlDoc.count]
				if t0 ~= t1 then
					a0 := code
					invoke fail_code
				end
				t0 = mem64[stack + frame.cnt]
				t0 <<= 5
				mem64[stack + frame.nbytes] = t0
				addr @a0, tok_sc
				addr @a1, tok_simd
				a2 = mem64[stack + frame.nbytes]
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
				addr @a0, tok_sc
				addr @a1, tok_best
				a2 = mem64[stack + frame.nbytes]
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
			end
			// index_structural scalar/simd/best parity
			a0 := src
			a1 := slen
			addr @a2, idx_sc
			movi @a3, 4096
			invoke toml.index_structural
			ic := r0
			a0 := src
			a1 := slen
			addr @a2, idx_simd
			movi @a3, 4096
			invoke toml.index_structural_simd
			if r0 ~= ic then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			addr @a2, idx_best
			movi @a3, 4096
			invoke call_toml_index_best
			if r0 ~= ic then
				a0 := code
				invoke fail_code
			end
			if ic >=s 0 then
				t0 := ic
				t0 <<= 2
				addr @a0, idx_sc
				addr @a1, idx_simd
				a2 := t0
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
				addr @a0, idx_sc
				addr @a1, idx_best
				a2 := t0
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
			end
			// streaming next validity parity
			a0 := src
			a1 := slen
			invoke stream_next_valid
			if r0 ~= expected then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
test_toml_compliance:
	do
		let tptr @ abi.s0, tend @ abi.s1, code @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			addr @tptr, toml_vec_table
			addr @tend, toml_vec_table_end
			code = 300
			while tptr <u tend do
				a0 = mem64[tptr + 0]
				a1 = mem64[tptr + 8]
				a2 = mem64[tptr + 16]
				a3 := code
				invoke check_toml_vector
				tptr += 24
				code += 1
			end
			// exact float bits for 9007199254740993.0 -> 9007199254740992.0
			addr @a0, vec_float_big_odd
			addr @a1, vec_float_big_odd_end
			a1 -= a0
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 380
				invoke fail_code
			end
			addr @a0, doc_best
			movi @a1, -1
			addr @a2, k_f
			movi @a3, 1
			invoke toml.table_get
			if r0 <s 0 then
				movi @a0, 381
				invoke fail_code
			end
			a1 := r0
			addr @a0, doc_best
			invoke toml.as_f64_bits
			if r1 ~= 1 then
				movi @a0, 382
				invoke fail_code
			end
			addr @t0, c_bits_big_odd
			t1 = mem64[t0]
			if r0 ~= t1 then
				movi @a0, 383
				invoke fail_code
			end
			// leap second datetime typed check (1998-12-31T23:59:60Z)
			addr @a0, vec_leap_sec
			addr @a1, vec_leap_sec_end
			a1 -= a0
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 384
				invoke fail_code
			end
			addr @a0, doc_best
			movi @a1, -1
			addr @a2, k_dt
			movi @a3, 2
			invoke toml.table_get
			if r0 <s 0 then
				movi @a0, 385
				invoke fail_code
			end
			a1 := r0
			addr @a0, doc_best
			addr @a2, dt_check_buf
			invoke toml.as_datetime
			if r0 ~= 1 then
				movi @a0, 386
				invoke fail_code
			end
			addr @t0, dt_check_buf
			t1 = mem8[t0 + toml.TomlDateTime.second]
			if t1 ~= 60 then
				movi @a0, 387
				invoke fail_code
			end
			// multiline start-line newline trim (LF, literal, CRLF)
			addr @a0, vec_ml_trim
			addr @a1, vec_ml_trim_end
			a1 -= a0
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 388
				invoke fail_code
			end
			addr @a0, doc_best
			addr @a1, k_mlb
			movi @a2, 3
			addr @a3, exp_mlb
			addr @a4, exp_mlb_end
			a4 -= a3
			movi @a5, 389
			invoke rt_check_str
			addr @a0, doc_best
			addr @a1, k_mll
			movi @a2, 3
			addr @a3, exp_mll
			addr @a4, exp_mll_end
			a4 -= a3
			movi @a5, 390
			invoke rt_check_str
			addr @a0, doc_best
			addr @a1, k_mlc
			movi @a2, 3
			addr @a3, exp_mlc
			addr @a4, exp_mlc_end
			a4 -= a3
			movi @a5, 391
			invoke rt_check_str
		end
		ret
	end

// ---- Round-trip Helpers ----
align 4
rt_table_get:
	do
		let doc @ abi.s0, tbl @ abi.s1, keyp @ abi.s2, klen @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			doc := a0
			tbl := a1
			keyp := a2
			klen := a3
			code := a4
			a0 := doc
			a1 := tbl
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 := code
				invoke fail_code
			end
			r0 := r0
		end
		ret
	end

align 4
rt_check_i64:
	do
		let doc @ abi.s0, keyp @ abi.s1, klen @ abi.s2, exp @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			doc := a0
			keyp := a1
			klen := a2
			exp := a3
			code := a4
			a0 := doc
			movi @a1, -1
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 := code
				invoke fail_code
			end
			a1 := r0
			a0 := doc
			invoke toml.as_i64
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_f64:
	do
		let doc @ abi.s0, keyp @ abi.s1, klen @ abi.s2, exp @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			doc := a0
			keyp := a1
			klen := a2
			exp := a3
			code := a4
			a0 := doc
			movi @a1, -1
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 := code
				invoke fail_code
			end
			a1 := r0
			a0 := doc
			invoke toml.as_f64_bits
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_bool:
	do
		let doc @ abi.s0, keyp @ abi.s1, klen @ abi.s2, exp @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			doc := a0
			keyp := a1
			klen := a2
			exp := a3
			code := a4
			a0 := doc
			movi @a1, -1
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 := code
				invoke fail_code
			end
			a1 := r0
			a0 := doc
			invoke toml.as_bool
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_dt:
	do
		let doc @ abi.s0, keyp @ abi.s1, klen @ abi.s2, eptr @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_dt: u8[16], i: u64), align 16
			doc := a0
			keyp := a1
			klen := a2
			eptr := a3
			code := a4
			a0 := doc
			movi @a1, -1
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 := code
				invoke fail_code
			end
			a1 := r0
			a0 := doc
			addr @a2, dt_check_buf
			invoke toml.as_datetime
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
			// copy expected dt to scratch, normalizing kind (writer 1..4 vs parsed TOML_KV_* 11..14)
			t1 = 0
			while t1 <u 16 do
				t0 = mem8[eptr + t1]
				addr_stack @a0, frame.tmp_dt
				mem8[a0 + t1] = t0
				t1 += 1
			end
			addr @t0, dt_check_buf
			t0 = mem8[t0 + toml.TomlDateTime.kind]
			t1 = mem8[eptr + toml.TomlDateTime.kind]
			if t0 ~= t1 then
				t1 += 10
				if t0 ~= t1 then
					a0 := code
					invoke fail_code
				end
				addr_stack @a0, frame.tmp_dt
				mem8[a0 + toml.TomlDateTime.kind] = t0
			end
			addr @a0, dt_check_buf
			addr_stack @a1, frame.tmp_dt
			movi @a2, 16
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end
align 4
rt_check_str:
	do
		let doc @ abi.s0, keyp @ abi.s1, klen @ abi.s2, eptr @ abi.s3, elen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(code_v: u64), align 16
			doc := a0
			keyp := a1
			klen := a2
			eptr := a3
			elen := a4
			mem64[stack + frame.code_v] = a5
			a0 := doc
			movi @a1, -1
			a2 := keyp
			a3 := klen
			invoke toml.table_get
			if r0 <s 0 then
				a0 = mem64[stack + frame.code_v]
				invoke fail_code
			end
			a1 := r0
			a0 := doc
			addr @a2, rt_strbuf
			movi @a3, 512
			invoke toml.unescape_tok
			if r1 ~= 1 then
				a0 = mem64[stack + frame.code_v]
				invoke fail_code
			end
			if r0 ~= elen then
				a0 = mem64[stack + frame.code_v]
				invoke fail_code
			end
			addr @a0, rt_strbuf
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 = mem64[stack + frame.code_v]
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_tok_kind:
	do
		let doc @ abi.s0, idx @ abi.s1, exp @ abi.s2, code @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			doc := a0
			idx := a1
			exp := a2
			code := a3
			t0 = mem64[doc + toml.TomlDoc.tokens]
			t1 := idx
			t1 <<= 5
			t0 += t1
			t1 = mem8[t0 + toml.TomlToken.kind]
			if t1 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_tok_i64:
	do
		let doc @ abi.s0, idx @ abi.s1, exp @ abi.s2, code @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			doc := a0
			idx := a1
			exp := a2
			code := a3
			a0 := doc
			a1 := idx
			invoke toml.as_i64
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_tok_bool:
	do
		let doc @ abi.s0, idx @ abi.s1, exp @ abi.s2, code @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			doc := a0
			idx := a1
			exp := a2
			code := a3
			a0 := doc
			a1 := idx
			invoke toml.as_bool
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= exp then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

align 4
rt_check_tok_str:
	do
		let doc @ abi.s0, idx @ abi.s1, eptr @ abi.s2, elen @ abi.s3, code @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			doc := a0
			idx := a1
			eptr := a2
			elen := a3
			code := a4
			a0 := doc
			a1 := idx
			addr @a2, rt_strbuf
			movi @a3, 512
			invoke toml.unescape_tok
			if r1 ~= 1 then
				a0 := code
				invoke fail_code
			end
			if r0 ~= elen then
				a0 := code
				invoke fail_code
			end
			addr @a0, rt_strbuf
			a1 := eptr
			a2 := elen
			invoke mem_eq
			if r0 ~= 1 then
				a0 := code
				invoke fail_code
			end
		end
		ret
	end

// build_roundtrip(w: arg0, dst: arg1, cap: arg2) -> ret0 = 1 if all writer ops succeed
align 4
build_roundtrip:
	do
		let w @ abi.s0, ok @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			w := a0
			ok = 1
			invoke toml.writer_init
			// str_esc = escaped source (quote, backslash, controls)
			a0 := w
			addr @a1, k_str_esc
			movi @a2, 7
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, str_esc_src
			addr @a2, str_esc_end
			a2 -= a1
			invoke toml.writer_str
			if r0 == 0 then
				ok = 0
			end
			// lit = literal string
			a0 := w
			addr @a1, k_lit
			movi @a2, 3
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, lit_src
			addr @a2, lit_src_end
			a2 -= a1
			invoke toml.writer_literal_str
			if r0 == 0 then
				ok = 0
			end
			// lit2 = literal fallback (contains single quote)
			a0 := w
			addr @a1, k_lit2
			movi @a2, 4
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, lit2_src
			addr @a2, lit2_src_end
			a2 -= a1
			invoke toml.writer_literal_str
			if r0 == 0 then
				ok = 0
			end
			// ints: I64_MIN, I64_MAX, 0, -42
			a0 := w
			addr @a1, k_i_min
			movi @a2, 5
			addr @t0, c_i64_min
			a3 = mem64[t0]
			invoke toml.writer_kv_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_i_max
			movi @a2, 5
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @t0, c_i64_max
			a1 = mem64[t0]
			a0 := w
			invoke toml.writer_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_i_zero
			movi @a2, 6
			a3 = 0
			invoke toml.writer_kv_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_i_neg
			movi @a2, 5
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a1 = -42
			a0 := w
			invoke toml.writer_i64
			if r0 == 0 then
				ok = 0
			end
			// u64 + hex u64
			a0 := w
			addr @a1, k_u_val
			movi @a2, 5
			movi @a3, 123456789
			invoke toml.writer_kv_u64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_hex_val
			movi @a2, 7
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @t0, c_hex_val
			a1 = mem64[t0]
			a0 := w
			invoke toml.writer_hex_u64
			if r0 == 0 then
				ok = 0
			end
			// bools
			a0 := w
			addr @a1, k_b_true
			movi @a2, 6
			a3 = 1
			invoke toml.writer_kv_bool
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_b_false
			movi @a2, 7
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a1 = 0
			a0 := w
			invoke toml.writer_bool
			if r0 == 0 then
				ok = 0
			end
			// floats: 0.0, -0.0, 42.0, pi, inf, -inf, nan
			a0 := w
			addr @a1, k_f_zero
			movi @a2, 6
			addr @t0, c_bits_zero
			a3 = mem64[t0]
			invoke toml.writer_kv_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_nzero
			movi @a2, 7
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @t0, c_bits_nzero
			a1 = mem64[t0]
			a0 := w
			invoke toml.writer_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_42
			movi @a2, 4
			addr @t0, c_bits_42
			a3 = mem64[t0]
			invoke toml.writer_kv_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_pi
			movi @a2, 4
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @t0, c_bits_pi
			a1 = mem64[t0]
			a0 := w
			invoke toml.writer_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_inf
			movi @a2, 5
			addr @t0, c_bits_inf
			a3 = mem64[t0]
			invoke toml.writer_kv_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_ninf
			movi @a2, 6
			addr @t0, c_bits_ninf
			a3 = mem64[t0]
			invoke toml.writer_kv_f64_bits
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_f_nan
			movi @a2, 5
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @t0, c_bits_nan
			a1 = mem64[t0]
			a0 := w
			invoke toml.writer_f64_bits
			if r0 == 0 then
				ok = 0
			end
			// datetimes: all 4 kinds (+ Z/leap second)
			a0 := w
			addr @a1, k_dt_off
			movi @a2, 6
			addr @a3, dt_off_val
			invoke toml.writer_kv_datetime
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_dt_z
			movi @a2, 4
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @a1, dt_z_val
			a0 := w
			invoke toml.writer_datetime
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_dt_local
			movi @a2, 8
			addr @a3, dt_local_val
			invoke toml.writer_kv_datetime
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_dt_date
			movi @a2, 7
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			addr @a1, dt_date_val
			a0 := w
			invoke toml.writer_datetime
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_dt_time
			movi @a2, 7
			addr @a3, dt_time_val
			invoke toml.writer_kv_datetime
			if r0 == 0 then
				ok = 0
			end
			// single kv_str + batch kv_str
			a0 := w
			addr @a1, kv_single
			invoke toml.writer_kv_str
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, batch_kvs
			movi @a2, 3
			invoke toml.writer_kv_str_batch
			if r0 == 0 then
				ok = 0
			end
			// array
			a0 := w
			addr @a1, k_arr
			movi @a2, 3
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			invoke toml.writer_array_begin
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			a1 = 1
			invoke toml.writer_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, v_two
			movi @a2, 3
			invoke toml.writer_str
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			a1 = 1
			invoke toml.writer_bool
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			invoke toml.writer_array_end
			if r0 == 0 then
				ok = 0
			end
			// inline table
			a0 := w
			addr @a1, k_inl
			movi @a2, 3
			invoke toml.writer_key
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			invoke toml.writer_inline_table_begin
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_x
			movi @a2, 1
			movi @a3, 7
			invoke toml.writer_kv_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, kv_y_z
			invoke toml.writer_kv_str
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			invoke toml.writer_inline_table_end
			if r0 == 0 then
				ok = 0
			end
			// table & array table
			a0 := w
			addr @a1, k_meta
			movi @a2, 4
			invoke toml.writer_table
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_meta_n
			movi @a2, 6
			movi @a3, 99
			invoke toml.writer_kv_i64
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_items
			movi @a2, 5
			invoke toml.writer_array_table
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_ok
			movi @a2, 2
			a3 = 1
			invoke toml.writer_kv_bool
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_quoted_tbl
			movi @a2, 5
			invoke toml.writer_table
			if r0 == 0 then
				ok = 0
			end
			a0 := w
			addr @a1, k_q
			movi @a2, 1
			movi @a3, 9
			invoke toml.writer_kv_i64
			if r0 == 0 then
				ok = 0
			end
			r0 := ok
		end
		ret
	end

// build_key_str_mode(w: arg0, dst: arg1, cap: arg2, mode: arg3) -> ret0 bool
align 4
build_key_str_mode:
	do
		let w @ abi.s0, ok @ abi.s1, mode @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			w := a0
			mode := a3
			ok = 1
			invoke toml.writer_init
			if mode == 0 then
				a0 := w
				addr @a1, k_k1
				movi @a2, 2
				invoke toml.writer_key
			elseif mode == 1 then
				a0 := w
				addr @a1, k_k1
				movi @a2, 2
				invoke toml.writer_key_simd
			else
				a0 := w
				addr @a1, k_k1
				movi @a2, 2
				invoke call_writer_key_best
			end
			if r0 == 0 then
				ok = 0
			end
			if mode == 0 then
				a0 := w
				addr @a1, str_esc_src
				addr @a2, str_esc_end
				a2 -= a1
				invoke toml.writer_str
			elseif mode == 1 then
				a0 := w
				addr @a1, str_esc_src
				addr @a2, str_esc_end
				a2 -= a1
				invoke toml.writer_str_simd
			else
				a0 := w
				addr @a1, str_esc_src
				addr @a2, str_esc_end
				a2 -= a1
				invoke call_writer_str_best
			end
			if r0 == 0 then
				ok = 0
			end
			if mode == 0 then
				a0 := w
				addr @a1, k_k2
				movi @a2, 2
				invoke toml.writer_key
			elseif mode == 1 then
				a0 := w
				addr @a1, k_k2
				movi @a2, 2
				invoke toml.writer_key_simd
			else
				a0 := w
				addr @a1, k_k2
				movi @a2, 2
				invoke call_writer_key_best
			end
			if r0 == 0 then
				ok = 0
			end
			if mode == 0 then
				a0 := w
				addr @a1, lit_src
				addr @a2, lit_src_end
				a2 -= a1
				invoke toml.writer_str
			elseif mode == 1 then
				a0 := w
				addr @a1, lit_src
				addr @a2, lit_src_end
				a2 -= a1
				invoke toml.writer_str_simd
			else
				a0 := w
				addr @a1, lit_src
				addr @a2, lit_src_end
				a2 -= a1
				invoke call_writer_str_best
			end
			if r0 == 0 then
				ok = 0
			end
			r0 := ok
		end
		ret
	end

// build_batch_mode(w: arg0, dst: arg1, cap: arg2, mode: arg3) -> ret0 bool
align 4
build_batch_mode:
	do
		let w @ abi.s0, ok @ abi.s1, mode @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			w := a0
			mode := a3
			invoke toml.writer_init
			a0 := w
			addr @a1, batch_kvs
			movi @a2, 3
			if mode == 0 then
				invoke toml.writer_kv_str_batch
			elseif mode == 1 then
				invoke toml.writer_kv_str_batch_simd
			else
				invoke call_writer_kv_str_batch_best
			end
			r0 := r0
		end
		ret
	end

align 4
test_writer_parity:
	do
		let w @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, locals(l0: u64, l1: u64, l2: u64, off: u64), align 16
			addr @w, writer_buf
			// key/str parity: scalar vs simd vs best
			a0 := w
			addr @a1, wp_out_sc
			movi @a2, 2048
			movi @a3, 0
			invoke build_key_str_mode
			if r0 ~= 1 then
				movi @a0, 360
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l0] = r0
			a0 := w
			addr @a1, wp_out_simd
			movi @a2, 2048
			movi @a3, 1
			invoke build_key_str_mode
			if r0 ~= 1 then
				movi @a0, 361
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l1] = r0
			a0 := w
			addr @a1, wp_out_best
			movi @a2, 2048
			movi @a3, 2
			invoke build_key_str_mode
			if r0 ~= 1 then
				movi @a0, 362
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l2] = r0
			t0 = mem64[stack + frame.l0]
			t1 = mem64[stack + frame.l1]
			if t0 ~= t1 then
				movi @a0, 363
				invoke fail_code
			end
			t1 = mem64[stack + frame.l2]
			if t0 ~= t1 then
				movi @a0, 364
				invoke fail_code
			end
			addr @a0, wp_out_sc
			addr @a1, wp_out_simd
			a2 = mem64[stack + frame.l0]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 365
				invoke fail_code
			end
			addr @a0, wp_out_sc
			addr @a1, wp_out_best
			a2 = mem64[stack + frame.l0]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 366
				invoke fail_code
			end
			// batch parity: scalar vs simd vs best
			a0 := w
			addr @a1, wp_out_sc
			movi @a2, 1024
			movi @a3, 0
			invoke build_batch_mode
			if r0 ~= 1 then
				movi @a0, 367
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l0] = r0
			a0 := w
			addr @a1, wp_out_simd
			movi @a2, 1024
			movi @a3, 1
			invoke build_batch_mode
			if r0 ~= 1 then
				movi @a0, 368
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l1] = r0
			a0 := w
			addr @a1, wp_out_best
			movi @a2, 1024
			movi @a3, 2
			invoke build_batch_mode
			if r0 ~= 1 then
				movi @a0, 369
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.l2] = r0
			t0 = mem64[stack + frame.l0]
			t1 = mem64[stack + frame.l1]
			if t0 ~= t1 then
				movi @a0, 370
				invoke fail_code
			end
			t1 = mem64[stack + frame.l2]
			if t0 ~= t1 then
				movi @a0, 371
				invoke fail_code
			end
			addr @a0, wp_out_sc
			addr @a1, wp_out_simd
			a2 = mem64[stack + frame.l0]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 372
				invoke fail_code
			end
			addr @a0, wp_out_sc
			addr @a1, wp_out_best
			a2 = mem64[stack + frame.l0]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 373
				invoke fail_code
			end
		end
		ret
	end

align 4
test_roundtrip:
	do
		let w @ abi.s0, docp @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, locals(rlen: u64, arr_idx: u64, ch: u64, inl_idx: u64), align 16
			addr @w, writer_buf
			a0 := w
			addr @a1, wout_sc
			movi @a2, 8192
			invoke build_roundtrip
			if r0 ~= 1 then
				movi @a0, 350
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_ok
			if r0 ~= 1 then
				movi @a0, 351
				invoke fail_code
			end
			a0 := w
			invoke toml.writer_len
			mem64[stack + frame.rlen] = r0
			addr @t0, rt_doc_len
			mem64[t0] = r0
			// parse_doc scalar
			addr @a0, wout_sc
			a1 = mem64[stack + frame.rlen]
			addr @a2, tok_sc
			movi @a3, 512
			addr @a4, doc_sc
			invoke toml.parse_doc
			if r0 ~= 1 then
				movi @a0, 352
				invoke fail_code
			end
			// parse_doc_simd
			addr @a0, wout_sc
			a1 = mem64[stack + frame.rlen]
			addr @a2, tok_simd
			movi @a3, 512
			addr @a4, doc_simd
			invoke toml.parse_doc_simd
			if r0 ~= 1 then
				movi @a0, 353
				invoke fail_code
			end
			// parse_doc_best (avx2 on x86 / simd on aarch64)
			addr @a0, wout_sc
			a1 = mem64[stack + frame.rlen]
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 354
				invoke fail_code
			end
			// token tape parity scalar == simd == best
			addr @t0, doc_sc
			t0:32 = mem32[t0 + toml.TomlDoc.count]
			addr @t1, doc_simd
			t1:32 = mem32[t1 + toml.TomlDoc.count]
			if t0 ~= t1 then
				movi @a0, 355
				invoke fail_code
			end
			addr @t1, doc_best
			t1:32 = mem32[t1 + toml.TomlDoc.count]
			if t0 ~= t1 then
				movi @a0, 356
				invoke fail_code
			end
			t0 <<= 5
			addr @a0, tok_sc
			addr @a1, tok_simd
			a2 := t0
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 357
				invoke fail_code
			end
			addr @a0, tok_sc
			addr @a1, tok_best
			a2 := t0
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 358
				invoke fail_code
			end
			addr @docp, doc_best
			// strings
			a0 := docp
			addr @a1, k_str_esc
			movi @a2, 7
			addr @a3, str_esc_src
			addr @a4, str_esc_end
			a4 -= a3
			movi @a5, 400
			invoke rt_check_str
			a0 := docp
			addr @a1, k_lit
			movi @a2, 3
			addr @a3, lit_src
			addr @a4, lit_src_end
			a4 -= a3
			movi @a5, 401
			invoke rt_check_str
			a0 := docp
			addr @a1, k_lit2
			movi @a2, 4
			addr @a3, lit2_src
			addr @a4, lit2_src_end
			a4 -= a3
			movi @a5, 402
			invoke rt_check_str
			// ints
			a0 := docp
			addr @a1, k_i_min
			movi @a2, 5
			addr @t0, c_i64_min
			a3 = mem64[t0]
			movi @a4, 403
			invoke rt_check_i64
			a0 := docp
			addr @a1, k_i_max
			movi @a2, 5
			addr @t0, c_i64_max
			a3 = mem64[t0]
			movi @a4, 404
			invoke rt_check_i64
			a0 := docp
			addr @a1, k_i_zero
			movi @a2, 6
			a3 = 0
			movi @a4, 405
			invoke rt_check_i64
			a0 := docp
			addr @a1, k_i_neg
			movi @a2, 5
			a3 = -42
			movi @a4, 406
			invoke rt_check_i64
			a0 := docp
			addr @a1, k_u_val
			movi @a2, 5
			movi @a3, 123456789
			movi @a4, 407
			invoke rt_check_i64
			a0 := docp
			addr @a1, k_hex_val
			movi @a2, 7
			addr @t0, c_hex_val
			a3 = mem64[t0]
			movi @a4, 408
			invoke rt_check_i64
			// bools
			a0 := docp
			addr @a1, k_b_true
			movi @a2, 6
			a3 = 1
			movi @a4, 409
			invoke rt_check_bool
			a0 := docp
			addr @a1, k_b_false
			movi @a2, 7
			a3 = 0
			movi @a4, 410
			invoke rt_check_bool
			// floats
			a0 := docp
			addr @a1, k_f_zero
			movi @a2, 6
			addr @t0, c_bits_zero
			a3 = mem64[t0]
			movi @a4, 411
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_nzero
			movi @a2, 7
			addr @t0, c_bits_nzero
			a3 = mem64[t0]
			movi @a4, 412
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_42
			movi @a2, 4
			addr @t0, c_bits_42
			a3 = mem64[t0]
			movi @a4, 413
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_pi
			movi @a2, 4
			addr @t0, c_bits_pi
			a3 = mem64[t0]
			movi @a4, 414
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_inf
			movi @a2, 5
			addr @t0, c_bits_inf
			a3 = mem64[t0]
			movi @a4, 415
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_ninf
			movi @a2, 6
			addr @t0, c_bits_ninf
			a3 = mem64[t0]
			movi @a4, 416
			invoke rt_check_f64
			a0 := docp
			addr @a1, k_f_nan
			movi @a2, 5
			addr @t0, c_bits_nan
			a3 = mem64[t0]
			movi @a4, 417
			invoke rt_check_f64
			// datetimes
			a0 := docp
			addr @a1, k_dt_off
			movi @a2, 6
			addr @a3, dt_off_val
			movi @a4, 418
			invoke rt_check_dt
			a0 := docp
			addr @a1, k_dt_z
			movi @a2, 4
			addr @a3, dt_z_val
			movi @a4, 419
			invoke rt_check_dt
			a0 := docp
			addr @a1, k_dt_local
			movi @a2, 8
			addr @a3, dt_local_val
			movi @a4, 420
			invoke rt_check_dt
			a0 := docp
			addr @a1, k_dt_date
			movi @a2, 7
			addr @a3, dt_date_val
			movi @a4, 421
			invoke rt_check_dt
			a0 := docp
			addr @a1, k_dt_time
			movi @a2, 7
			addr @a3, dt_time_val
			movi @a4, 422
			invoke rt_check_dt
			// strings single + batch
			a0 := docp
			addr @a1, k_single
			movi @a2, 6
			addr @a3, v_single
			movi @a4, 6
			movi @a5, 430
			invoke rt_check_str
			a0 := docp
			addr @a1, k_bk0
			movi @a2, 3
			addr @a3, bv0
			addr @a4, bv0_end
			a4 -= a3
			movi @a5, 431
			invoke rt_check_str
			a0 := docp
			addr @a1, k_bk1
			movi @a2, 3
			addr @a3, bv1
			addr @a4, bv1_end
			a4 -= a3
			movi @a5, 432
			invoke rt_check_str
			a0 := docp
			addr @a1, k_bk2
			movi @a2, 3
			addr @a3, bv2
			addr @a4, bv2_end
			a4 -= a3
			movi @a5, 433
			invoke rt_check_str
			// array traversal
			a0 := docp
			movi @a1, -1
			addr @a2, k_arr
			movi @a3, 3
			movi @a4, 440
			invoke rt_table_get
			mem64[stack + frame.arr_idx] = r0
			a0 := docp
			a1 = mem64[stack + frame.arr_idx]
			movi @a2, toml.TOML_ARRAY_BEGIN
			movi @a3, 441
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.arr_idx]
			invoke toml.first_child
			if r0 <s 0 then
				movi @a0, 442
				invoke fail_code
			end
			mem64[stack + frame.ch] = r0
			a0 := docp
			a1 = mem64[stack + frame.ch]
			movi @a2, toml.TOML_KV_INT
			movi @a3, 443
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.ch]
			a2 = 1
			movi @a3, 444
			invoke rt_check_tok_i64
			a0 := docp
			a1 = mem64[stack + frame.ch]
			invoke toml.next_sibling
			if r0 <s 0 then
				movi @a0, 445
				invoke fail_code
			end
			mem64[stack + frame.ch] = r0
			a0 := docp
			a1 = mem64[stack + frame.ch]
			movi @a2, toml.TOML_KV_STR
			movi @a3, 446
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.ch]
			addr @a2, v_two
			movi @a3, 3
			movi @a4, 447
			invoke rt_check_tok_str
			a0 := docp
			a1 = mem64[stack + frame.ch]
			invoke toml.next_sibling
			if r0 <s 0 then
				movi @a0, 448
				invoke fail_code
			end
			mem64[stack + frame.ch] = r0
			a0 := docp
			a1 = mem64[stack + frame.ch]
			movi @a2, toml.TOML_KV_BOOL
			movi @a3, 449
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.ch]
			a2 = 1
			movi @a3, 450
			invoke rt_check_tok_bool
			a0 := docp
			a1 = mem64[stack + frame.ch]
			invoke toml.next_sibling
			movi @t0, -1
			if r0 ~= t0 then
				movi @a0, 451
				invoke fail_code
			end
			// inline table
			a0 := docp
			movi @a1, -1
			addr @a2, k_inl
			movi @a3, 3
			movi @a4, 452
			invoke rt_table_get
			mem64[stack + frame.inl_idx] = r0
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			movi @a2, toml.TOML_INLINE_TABLE_BEGIN
			movi @a3, 453
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			addr @a2, k_x
			movi @a3, 1
			movi @a4, 454
			invoke rt_table_get
			a1 := r0
			a0 := docp
			a2 = 7
			movi @a3, 455
			invoke rt_check_tok_i64
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			addr @a2, k_y
			movi @a3, 1
			movi @a4, 456
			invoke rt_table_get
			mem64[stack + frame.ch] = r0
			a0 := docp
			a1 = mem64[stack + frame.ch]
			movi @a2, toml.TOML_KV_STR
			movi @a3, 457
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.ch]
			addr @a2, v_z
			movi @a3, 1
			movi @a4, 458
			invoke rt_check_tok_str
			// meta table
			a0 := docp
			movi @a1, -1
			addr @a2, k_meta
			movi @a3, 4
			movi @a4, 459
			invoke rt_table_get
			mem64[stack + frame.inl_idx] = r0
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			movi @a2, toml.TOML_TABLE
			movi @a3, 460
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			addr @a2, k_meta_n
			movi @a3, 6
			movi @a4, 461
			invoke rt_table_get
			a1 := r0
			a0 := docp
			a2 = 99
			movi @a3, 462
			invoke rt_check_tok_i64
			// items array table
			a0 := docp
			movi @a1, -1
			addr @a2, k_items
			movi @a3, 5
			movi @a4, 463
			invoke rt_table_get
			mem64[stack + frame.inl_idx] = r0
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			movi @a2, toml.TOML_ARRAY_TABLE
			movi @a3, 464
			invoke rt_check_tok_kind
			a0 := docp
			a1 = mem64[stack + frame.inl_idx]
			addr @a2, k_ok
			movi @a3, 2
			movi @a4, 465
			invoke rt_table_get
			a1 := r0
			a0 := docp
			a2 = 1
			movi @a3, 466
			invoke rt_check_tok_bool
		end
		ret
	end

// check_reader_parity(src, len, code) — validate/parse_doc/index_structural scalar/simd/best + next
align 4
check_reader_parity:
	do
		let src @ abi.s0, slen @ abi.s1, code @ abi.s2, ic @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(vres: u64, pres: u64, nbytes: u64), align 16
			src := a0
			slen := a1
			code := a2
			// validate parity
			a0 := src
			a1 := slen
			invoke toml.validate
			mem64[stack + frame.vres] = r0
			a0 := src
			a1 := slen
			invoke toml.validate_simd
			t0 = mem64[stack + frame.vres]
			if r0 ~= t0 then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			invoke call_toml_validate_best
			t0 = mem64[stack + frame.vres]
			if r0 ~= t0 then
				a0 := code
				invoke fail_code
			end
			// parse_doc parity
			a0 := src
			a1 := slen
			addr @a2, tok_sc
			movi @a3, 512
			addr @a4, doc_sc
			invoke toml.parse_doc
			mem64[stack + frame.pres] = r0
			a0 := src
			a1 := slen
			addr @a2, tok_simd
			movi @a3, 512
			addr @a4, doc_simd
			invoke toml.parse_doc_simd
			t0 = mem64[stack + frame.pres]
			if r0 ~= t0 then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			t0 = mem64[stack + frame.pres]
			if r0 ~= t0 then
				a0 := code
				invoke fail_code
			end
			t0 = mem64[stack + frame.pres]
			if t0 ~= 0 then
				addr @t0, doc_sc
				t0:32 = mem32[t0 + toml.TomlDoc.count]
				addr @t1, doc_simd
				t1:32 = mem32[t1 + toml.TomlDoc.count]
				if t0 ~= t1 then
					a0 := code
					invoke fail_code
				end
				addr @t1, doc_best
				t1:32 = mem32[t1 + toml.TomlDoc.count]
				if t0 ~= t1 then
					a0 := code
					invoke fail_code
				end
				t0 <<= 5
				mem64[stack + frame.nbytes] = t0
				addr @a0, tok_sc
				addr @a1, tok_simd
				a2 = mem64[stack + frame.nbytes]
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
				addr @a0, tok_sc
				addr @a1, tok_best
				a2 = mem64[stack + frame.nbytes]
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
			end
			// index_structural parity
			a0 := src
			a1 := slen
			addr @a2, idx_sc
			movi @a3, 4096
			invoke toml.index_structural
			ic := r0
			a0 := src
			a1 := slen
			addr @a2, idx_simd
			movi @a3, 4096
			invoke toml.index_structural_simd
			if r0 ~= ic then
				a0 := code
				invoke fail_code
			end
			a0 := src
			a1 := slen
			addr @a2, idx_best
			movi @a3, 4096
			invoke call_toml_index_best
			if r0 ~= ic then
				a0 := code
				invoke fail_code
			end
			if ic >=s 0 then
				t0 := ic
				t0 <<= 2
				addr @a0, idx_sc
				addr @a1, idx_simd
				a2 := t0
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
				addr @a0, idx_sc
				addr @a1, idx_best
				a2 := t0
				invoke mem_eq
				if r0 ~= 1 then
					a0 := code
					invoke fail_code
				end
			end
			// streaming next must not fault
			a0 := src
			a1 := slen
			invoke stream_next_valid
		end
		ret
	end

// ---- Depth Tests: parse_doc depth-120 arrays + TomlWriter depth-72/65 ----
align 4
test_depth:
	do
		let dst @ abi.s0, pos @ abi.s1, i @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cnt: u64, nbytes: u64), align 16
			// Build depth-120 nested array doc: "a = [[[...1...]]]\n"
			addr @dst, depth_doc
			t0 = 'a'
			mem8[dst + 0] = t0
			t0 = ' '
			mem8[dst + 1] = t0
			t0 = '='
			mem8[dst + 2] = t0
			t0 = ' '
			mem8[dst + 3] = t0
			pos = 4
			i = 0
			while i <u 120 do
				t0 = '['
				mem8[dst + pos] = t0
				pos += 1
				i += 1
			end
			t0 = '1'
			mem8[dst + pos] = t0
			pos += 1
			i = 0
			while i <u 120 do
				t0 = ']'
				mem8[dst + pos] = t0
				pos += 1
				i += 1
			end
			t0 = 10
			mem8[dst + pos] = t0
			pos += 1
			// validate scalar/simd/best
			a0 := dst
			a1 := pos
			invoke toml.validate
			if r0 ~= 1 then
				movi @a0, 600
				invoke fail_code
			end
			a0 := dst
			a1 := pos
			invoke toml.validate_simd
			if r0 ~= 1 then
				movi @a0, 601
				invoke fail_code
			end
			a0 := dst
			a1 := pos
			invoke call_toml_validate_best
			if r0 ~= 1 then
				movi @a0, 602
				invoke fail_code
			end
			// parse_doc scalar/simd/best
			a0 := dst
			a1 := pos
			addr @a2, tok_sc
			movi @a3, 512
			addr @a4, doc_sc
			invoke toml.parse_doc
			if r0 ~= 1 then
				movi @a0, 603
				invoke fail_code
			end
			a0 := dst
			a1 := pos
			addr @a2, tok_simd
			movi @a3, 512
			addr @a4, doc_simd
			invoke toml.parse_doc_simd
			if r0 ~= 1 then
				movi @a0, 604
				invoke fail_code
			end
			a0 := dst
			a1 := pos
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 605
				invoke fail_code
			end
			addr @t0, doc_sc
			t0:32 = mem32[t0 + toml.TomlDoc.count]
			if t0 ~= 121 then
				movi @a0, 606
				invoke fail_code
			end
			addr @t1, doc_simd
			t1:32 = mem32[t1 + toml.TomlDoc.count]
			if t0 ~= t1 then
				movi @a0, 607
				invoke fail_code
			end
			addr @t1, doc_best
			t1:32 = mem32[t1 + toml.TomlDoc.count]
			if t0 ~= t1 then
				movi @a0, 608
				invoke fail_code
			end
			t0 <<= 5
			mem64[stack + frame.nbytes] = t0
			addr @a0, tok_sc
			addr @a1, tok_simd
			a2 = mem64[stack + frame.nbytes]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 609
				invoke fail_code
			end
			addr @a0, tok_sc
			addr @a1, tok_best
			a2 = mem64[stack + frame.nbytes]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 610
				invoke fail_code
			end
			// TomlWriter depth-72 with writer_set_stack
			addr @a0, writer_buf
			addr @a1, wdepth_buf
			movi @a2, 4096
			invoke toml.writer_init
			addr @a0, writer_buf
			addr @a1, ext_stack
			movi @a2, 8
			invoke toml.writer_set_stack
			addr @a0, writer_buf
			addr @a1, k_a
			movi @a2, 1
			invoke toml.writer_key
			if r0 ~= 1 then
				movi @a0, 611
				invoke fail_code
			end
			i = 0
			while i <u 72 do
				addr @a0, writer_buf
				invoke toml.writer_array_begin
				if r0 ~= 1 then
					movi @a0, 612
					invoke fail_code
				end
				i += 1
			end
			addr @a0, writer_buf
			movi @a1, 1
			invoke toml.writer_i64
			if r0 ~= 1 then
				movi @a0, 613
				invoke fail_code
			end
			i = 0
			while i <u 72 do
				addr @a0, writer_buf
				invoke toml.writer_array_end
				if r0 ~= 1 then
					movi @a0, 614
					invoke fail_code
				end
				i += 1
			end
			addr @a0, writer_buf
			invoke toml.writer_ok
			if r0 ~= 1 then
				movi @a0, 615
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_len
			mem64[stack + frame.cnt] = r0
			addr @a0, wdepth_buf
			a1 = mem64[stack + frame.cnt]
			addr @a2, tok_simd
			movi @a3, 512
			addr @a4, doc_simd
			invoke toml.parse_doc_simd
			if r0 ~= 1 then
				movi @a0, 616
				invoke fail_code
			end
			addr @a0, wdepth_buf
			a1 = mem64[stack + frame.cnt]
			addr @a2, tok_best
			movi @a3, 512
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 617
				invoke fail_code
			end
			addr @t0, doc_simd
			t0:32 = mem32[t0 + toml.TomlDoc.count]
			if t0 ~= 73 then
				movi @a0, 618
				invoke fail_code
			end
			addr @t1, doc_best
			t1:32 = mem32[t1 + toml.TomlDoc.count]
			if t0 ~= t1 then
				movi @a0, 619
				invoke fail_code
			end
			// Without ext_stack, depth 64 succeeds and 65th fails cleanly
			addr @a0, writer_buf
			addr @a1, wdepth_buf
			movi @a2, 4096
			invoke toml.writer_init
			addr @a0, writer_buf
			addr @a1, k_a
			movi @a2, 1
			invoke toml.writer_key
			i = 0
			while i <u 64 do
				addr @a0, writer_buf
				invoke toml.writer_array_begin
				if r0 ~= 1 then
					movi @a0, 620
					invoke fail_code
				end
				i += 1
			end
			addr @a0, writer_buf
			invoke toml.writer_array_begin
			if r0 ~= 0 then
				movi @a0, 621
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_ok
			if r0 ~= 0 then
				movi @a0, 622
				invoke fail_code
			end
		end
		ret
	end

// ---- PROT_NONE Guard-Page Stress (reader flush src + writer flush dst+cap) ----
align 4
test_guards:
	do
		let guard_end @ abi.s0, middle @ abi.s1, len @ abi.s2, pat @ abi.s3, buf @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(n: u64), align 16
			// allocate 3 pages (RW middle, PROT_NONE edges)
			movi @a0, 12288
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 700
				invoke fail_code
			end
			middle := r0
			a0 := middle
			movi @a1, 4096
			invoke mprotect_none
			t0 := middle
			movi @t1, 8192
			t0 += t1
			a0 := t0
			movi @a1, 4096
			invoke mprotect_none
			guard_end := middle
			movi @t1, 8192
			guard_end += t1
			movi @t1, 4096
			middle += t1

			// ---- Reader right-flush: TOML pattern, lengths 0..140 ----
			addr @pat, guard_toml_pattern
			len = 0
			while len <=u 140 do
				buf := guard_end
				buf -= len
				t1 = 0
				while t1 <u len do
					t0 = mem8[pat + t1]
					mem8[buf + t1] = t0
					t1 += 1
				end
				a0 := buf
				a1 := len
				movi @a2, -1
				movi @a3, 710
				movi @a4, 0
				invoke check_scan_parity
				a0 := buf
				a1 := len
				movi @a2, -1
				movi @a3, 711
				movi @a4, 1
				invoke check_scan_parity
				a0 := buf
				a1 := len
				movi @a2, -1
				movi @a3, 712
				movi @a4, 2
				invoke check_scan_parity
				a0 := buf
				a1 := len
				movi @a2, 713
				invoke check_copy_auto
				a0 := buf
				a1 := len
				movi @a2, 714
				invoke check_reader_parity
				len += 1
			end

			// ---- Reader right-flush: valid UTF-8 pattern (runtime built), lengths 0..140 ----
			addr @pat, guard_utf8_pat
			t1 = 0
			while t1 <u 160 do
				t0 = 'a'
				mem8[pat + t1] = t0
				t1 += 1
			end
			t0 = 0xc3
			mem8[pat + 10] = t0
			t0 = 0xa9
			mem8[pat + 11] = t0
			t0 = 0xe2
			mem8[pat + 30] = t0
			t0 = 0x82
			mem8[pat + 31] = t0
			t0 = 0xac
			mem8[pat + 32] = t0
			t0 = 0xf0
			mem8[pat + 50] = t0
			t0 = 0x9f
			mem8[pat + 51] = t0
			t0 = 0x98
			mem8[pat + 52] = t0
			t0 = 0x80
			mem8[pat + 53] = t0
			t0 = 0xc3
			mem8[pat + 80] = t0
			t0 = 0xa9
			mem8[pat + 81] = t0
			t0 = 0xe2
			mem8[pat + 110] = t0
			t0 = 0x82
			mem8[pat + 111] = t0
			t0 = 0xac
			mem8[pat + 112] = t0
			t0 = 0xf0
			mem8[pat + 140] = t0
			t0 = 0x9f
			mem8[pat + 141] = t0
			t0 = 0x98
			mem8[pat + 142] = t0
			t0 = 0x80
			mem8[pat + 143] = t0
			len = 0
			while len <=u 140 do
				buf := guard_end
				buf -= len
				t1 = 0
				while t1 <u len do
					t0 = mem8[pat + t1]
					mem8[buf + t1] = t0
					t1 += 1
				end
				a0 := buf
				a1 := len
				movi @a2, -1
				movi @a3, 720
				invoke check_utf8_parity
				len += 1
			end

			// ---- Reader left-flush (under-read guard): lengths 0..64 ----
			addr @pat, guard_toml_pattern
			len = 0
			while len <=u 64 do
				buf := middle
				t1 = 0
				while t1 <u len do
					t0 = mem8[pat + t1]
					mem8[buf + t1] = t0
					t1 += 1
				end
				a0 := buf
				a1 := len
				movi @a2, 725
				invoke check_reader_parity
				len += 1
			end

			// ---- Writer guard: single-call exact/overflow/atomicity caps 0..20 ----
			len = 0
			while len <=u 20 do
				buf := guard_end
				buf -= len
				addr @a0, writer_buf
				a1 := buf
				a2 := len
				invoke toml.writer_init
				addr @a0, writer_buf
				addr @a1, k_key
				movi @a2, 3
				movi @a3, -12345
				invoke toml.writer_kv_i64
				if len <u 13 then
					if r0 ~= 0 then
						movi @a0, 730
						invoke fail_code
					end
					addr @a0, writer_buf
					invoke toml.writer_ok
					if r0 ~= 0 then
						movi @a0, 731
						invoke fail_code
					end
					addr @a0, writer_buf
					invoke toml.writer_len
					if r0 ~= 0 then
						movi @a0, 732
						invoke fail_code
					end
					// sticky error: repeat call must also return 0
					addr @a0, writer_buf
					addr @a1, k_key
					movi @a2, 3
					movi @a3, -12345
					invoke toml.writer_kv_i64
					if r0 ~= 0 then
						movi @a0, 733
						invoke fail_code
					end
				else
					if r0 ~= 1 then
						movi @a0, 734
						invoke fail_code
					end
					addr @a0, writer_buf
					invoke toml.writer_ok
					if r0 ~= 1 then
						movi @a0, 735
						invoke fail_code
					end
					addr @a0, writer_buf
					invoke toml.writer_len
					if r0 ~= 13 then
						movi @a0, 736
						invoke fail_code
					end
					a0 := buf
					addr @a1, exp_kv
					movi @a2, 13
					invoke mem_eq
					if r0 ~= 1 then
						movi @a0, 737
						invoke fail_code
					end
				end
				len += 1
			end

			// ---- Writer guard: full round-trip doc flush right (exact, overflow) & flush left ----
			addr @a0, writer_buf
			addr @a1, wout_sc
			movi @a2, 8192
			invoke build_roundtrip
			if r0 ~= 1 then
				movi @a0, 740
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_len
			mem64[stack + frame.n] = r0
			// exact fit: dst + n == guard_end
			buf := guard_end
			t0 = mem64[stack + frame.n]
			buf -= t0
			addr @a0, writer_buf
			a1 := buf
			a2 = mem64[stack + frame.n]
			invoke build_roundtrip
			if r0 ~= 1 then
				movi @a0, 741
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_ok
			if r0 ~= 1 then
				movi @a0, 742
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_len
			t0 = mem64[stack + frame.n]
			if r0 ~= t0 then
				movi @a0, 743
				invoke fail_code
			end
			addr @a0, wout_sc
			a1 := buf
			a2 = mem64[stack + frame.n]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 744
				invoke fail_code
			end
			// cap = n - 1 flush right must fail atomically without overrun
			buf := guard_end
			t0 = mem64[stack + frame.n]
			buf -= t0
			buf += 1
			addr @a0, writer_buf
			a1 := buf
			a2 = mem64[stack + frame.n]
			a2 -= 1
			invoke build_roundtrip
			if r0 ~= 0 then
				movi @a0, 745
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_ok
			if r0 ~= 0 then
				movi @a0, 746
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_len
			t0 = mem64[stack + frame.n]
			t0 -= 1
			if r0 >u t0 then
				movi @a0, 747
				invoke fail_code
			end
			// flush left after left guard page
			addr @a0, writer_buf
			a1 := middle
			movi @a2, 4096
			invoke build_roundtrip
			if r0 ~= 1 then
				movi @a0, 748
				invoke fail_code
			end
			addr @a0, writer_buf
			invoke toml.writer_len
			t0 = mem64[stack + frame.n]
			if r0 ~= t0 then
				movi @a0, 749
				invoke fail_code
			end
			addr @a0, wout_sc
			a1 := middle
			a2 = mem64[stack + frame.n]
			invoke mem_eq
			if r0 ~= 1 then
				movi @a0, 750
				invoke fail_code
			end

			// ---- copy_escape_quoted dst + cap guard (exact fit & fail atomic) ----
			len = 0
			while len <=u 66 do
				buf := guard_end
				buf -= len
				a0 := buf
				a1 := len
				addr @a2, s_a64
				movi @a3, 64
				invoke scan.copy_escape_quoted
				if len <u 64 then
					if r1 ~= 0 then
						movi @a0, 760
						invoke fail_code
					end
					if r0 ~= 0 then
						movi @a0, 761
						invoke fail_code
					end
				else
					if r1 ~= 1 then
						movi @a0, 762
						invoke fail_code
					end
					if r0 ~= 64 then
						movi @a0, 763
						invoke fail_code
					end
					a0 := buf
					addr @a1, s_a64
					movi @a2, 64
					invoke mem_eq
					if r0 ~= 1 then
						movi @a0, 764
						invoke fail_code
					end
				end
				len += 1
			end
			// escaped vec: src len 3 -> out len 6; cap 0..8
			len = 0
			while len <=u 8 do
				buf := guard_end
				buf -= len
				a0 := buf
				a1 := len
				addr @a2, cv_esc_src
				movi @a3, 3
				invoke scan.copy_escape_quoted
				if len <u 6 then
					if r1 ~= 0 then
						movi @a0, 765
						invoke fail_code
					end
					if r0 ~= 0 then
						movi @a0, 766
						invoke fail_code
					end
				else
					if r1 ~= 1 then
						movi @a0, 767
						invoke fail_code
					end
					if r0 ~= 6 then
						movi @a0, 768
						invoke fail_code
					end
					a0 := buf
					addr @a1, cv_esc_exp
					movi @a2, 6
					invoke mem_eq
					if r0 ~= 1 then
						movi @a0, 769
						invoke fail_code
					end
				end
				len += 1
			end

			// ---- write_f64_shortest dst + cap guard ----
			// "1" len=1
			len = 0
			while len <=u 4 do
				buf := guard_end
				buf -= len
				addr @t0, c_bits_one
				a0 = mem64[t0]
				a1 := buf
				a2 := len
				invoke ff.write_f64_shortest
				if len <u 1 then
					if r1 ~= 0 then
						movi @a0, 770
						invoke fail_code
					end
					if r0 ~= 0 then
						movi @a0, 771
						invoke fail_code
					end
				else
					if r1 ~= 1 then
						movi @a0, 772
						invoke fail_code
					end
					if r0 ~= 1 then
						movi @a0, 773
						invoke fail_code
					end
					t0 = mem8[buf]
					if t0 ~= '1' then
						movi @a0, 774
						invoke fail_code
					end
				end
				len += 1
			end
			// pi string len=17 "3.141592653589793"
			len = 0
			while len <=u 20 do
				buf := guard_end
				buf -= len
				addr @t0, c_bits_math_pi
				a0 = mem64[t0]
				a1 := buf
				a2 := len
				invoke ff.write_f64_shortest
				if len <u 17 then
					if r1 ~= 0 then
						movi @a0, 775
						invoke fail_code
					end
					if r0 ~= 0 then
						movi @a0, 776
						invoke fail_code
					end
				else
					if r1 ~= 1 then
						movi @a0, 777
						invoke fail_code
					end
					if r0 ~= 17 then
						movi @a0, 778
						invoke fail_code
					end
					a0 := buf
					addr @a1, f64_pi_str
					movi @a2, 17
					invoke mem_eq
					if r0 ~= 1 then
						movi @a0, 779
						invoke fail_code
					end
				end
				len += 1
			end
		end
		ret
	end

// ---- Live MB/s Throughput Benchmark ----
align 4
test_bench:
	do
		let buf @ abi.s0, tok @ abi.s1, idx @ abi.s2, line_len @ abi.s3, it @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(big_buf: u64, big_tok: u64, big_idx: u64, t0ns: u64, mbs: u64, doc_len: u64), align 16
			movi @a0, 262144
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 800
				invoke fail_code
			end
			mem64[stack + frame.big_buf] = r0
			movi @a0, 1048576
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 801
				invoke fail_code
			end
			mem64[stack + frame.big_tok] = r0
			movi @a0, 1048576
			invoke osvm.alloc_rw
			if r0 == 0 then
				movi @a0, 802
				invoke fail_code
			end
			mem64[stack + frame.big_idx] = r0
			buf = mem64[stack + frame.big_buf]
			tok = mem64[stack + frame.big_tok]
			idx = mem64[stack + frame.big_idx]
			addr @t0, bench_line
			addr @t1, bench_line_end
			t1 -= t0
			line_len := t1
			t0 = 0
			mem64[stack + frame.doc_len] = t0
			.build_lp:
			t0 = mem64[stack + frame.doc_len]
			t1 := t0
			t1 += line_len
			movi @a0, 262144
			if t1 >u a0 then
				goto .build_done
			end
			a0 := buf
			a0 += t0
			addr @a1, bench_line
			a2 := line_len
			invoke mem.copy
			t0 = mem64[stack + frame.doc_len]
			t0 += line_len
			mem64[stack + frame.doc_len] = t0
			goto .build_lp
			.build_done:
			// verify parse once
			a0 := buf
			a1 = mem64[stack + frame.doc_len]
			a2 := tok
			movi @a3, 32768
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			if r0 ~= 1 then
				movi @a0, 803
				invoke fail_code
			end
			// warmup + time 4 iterations of parse_doc best
			a0 := buf
			a1 = mem64[stack + frame.doc_len]
			a2 := tok
			movi @a3, 32768
			addr @a4, doc_best
			invoke call_toml_parse_doc_best
			invoke clock_monotonic_ns
			mem64[stack + frame.t0ns] = r0
			it = 0
			while it <u 4 do
				a0 := buf
				a1 = mem64[stack + frame.doc_len]
				a2 := tok
				movi @a3, 32768
				addr @a4, doc_best
				invoke call_toml_parse_doc_best
				if r0 ~= 1 then
					movi @a0, 804
					invoke fail_code
				end
				it += 1
			end
			invoke clock_monotonic_ns
			t0 = mem64[stack + frame.t0ns]
			r0 -= t0
			if r0 == 0 then
				r0 = 1
			end
			a1 := r0
			a0 = mem64[stack + frame.doc_len]
			a0 <<= 2
			movi @t0, 1000
			a0 *= t0
			invoke div_u64
			mem64[stack + frame.mbs] = r0
			movi @a0, 1
			addr @a1, msg_bench_parse_pre
			addr @a2, msg_bench_parse_pre_end
			a2 -= a1
			invoke osio.write_all
			a0 = mem64[stack + frame.mbs]
			invoke write_u64_stdout
			movi @a0, 1
			addr @a1, msg_bench_suf
			addr @a2, msg_bench_suf_end
			a2 -= a1
			invoke osio.write_all
			// index_structural best warmup + time 4 iterations
			a0 := buf
			a1 = mem64[stack + frame.doc_len]
			a2 := idx
			movi @a3, 131072
			invoke call_toml_index_best
			if r0 <=s 0 then
				movi @a0, 805
				invoke fail_code
			end
			invoke clock_monotonic_ns
			mem64[stack + frame.t0ns] = r0
			it = 0
			while it <u 4 do
				a0 := buf
				a1 = mem64[stack + frame.doc_len]
				a2 := idx
				movi @a3, 131072
				invoke call_toml_index_best
				if r0 <=s 0 then
					movi @a0, 806
					invoke fail_code
				end
				it += 1
			end
			invoke clock_monotonic_ns
			t0 = mem64[stack + frame.t0ns]
			r0 -= t0
			if r0 == 0 then
				r0 = 1
			end
			a1 := r0
			a0 = mem64[stack + frame.doc_len]
			a0 <<= 2
			movi @t0, 1000
			a0 *= t0
			invoke div_u64
			mem64[stack + frame.mbs] = r0
			movi @a0, 1
			addr @a1, msg_bench_index_pre
			addr @a2, msg_bench_index_pre_end
			a2 -= a1
			invoke osio.write_all
			a0 = mem64[stack + frame.mbs]
			invoke write_u64_stdout
			movi @a0, 1
			addr @a1, msg_bench_suf
			addr @a2, msg_bench_suf_end
			a2 -= a1
			invoke osio.write_all
		end
		ret
	end

align 4
test_hydrogen_regressions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(doc: toml.TomlDoc, toks: u8[1024], dt: toml.TomlDateTime, w: toml.TomlWriter, wbuf: u8[128], idx_s: u32[32], idx_v: u32[32]), align 16
			// 1. DateTime lookahead regressions: [10, -0, 30], 10 #-comment, 1#:comment, 1_0#-comment
			addr @a0, hyd_dt_lookahead
			addr @a1, hyd_dt_lookahead_end
			a1 -= a0
			invoke toml.validate
			if r0 ~= 1 then
				movi @a0, 901
				invoke fail_code
			end
			addr @a0, hyd_dt_lookahead
			addr @a1, hyd_dt_lookahead_end
			a1 -= a0
			invoke toml.validate_simd
			if r0 ~= 1 then
				movi @a0, 902
				invoke fail_code
			end
			addr @a0, hyd_dt_lookahead
			addr @a1, hyd_dt_lookahead_end
			a1 -= a0
			invoke call_toml_validate_best
			if r0 ~= 1 then
				movi @a0, 903
				invoke fail_code
			end

			// 2. index_structural scalar == simd == avx2 parity with stray '\\' in state 0
			addr @a0, hyd_bs_state0
			addr @a1, hyd_bs_state0_end
			a1 -= a0
			addr_stack @a2, frame.idx_s
			movi @a3, 32
			invoke toml.index_structural
			if r0 ~= 1 then
				movi @a0, 904
				invoke fail_code
			end
			addr @a0, hyd_bs_state0
			addr @a1, hyd_bs_state0_end
			a1 -= a0
			addr_stack @a2, frame.idx_v
			movi @a3, 32
			invoke toml.index_structural_simd
			if r0 ~= 1 then
				movi @a0, 905
				invoke fail_code
			end
			addr @a0, hyd_bs_state0
			addr @a1, hyd_bs_state0_end
			a1 -= a0
			addr_stack @a2, frame.idx_v
			movi @a3, 32
			invoke call_toml_index_best
			if r0 ~= 1 then
				movi @a0, 906
				invoke fail_code
			end

			// 3. Direct parse_datetime (kind 11..14) -> writer_kv_datetime round-trip
			addr @a0, hyd_dt_str
			addr @a1, hyd_dt_str_end
			a1 -= a0
			addr_stack @a2, frame.dt
			invoke toml.parse_datetime
			if r0 ~= 1 then
				movi @a0, 907
				invoke fail_code
			end
			addr_stack @a0, frame.w
			addr_stack @a1, frame.wbuf
			movi @a2, 128
			invoke toml.writer_init
			addr_stack @a0, frame.w
			addr @a1, hyd_dt_key
			movi @a2, 2
			addr_stack @a3, frame.dt
			invoke toml.writer_kv_datetime
			if r0 ~= 1 then
				movi @a0, 908
				invoke fail_code
			end
		end
		ret
	end

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			invoke cpu.features
			t0 := r0
			t0 &= cpu.FEAT_AVX2
			addr @t1, has_avx2
			mem64[t1] = t0
			invoke test_m1
			invoke test_toml_compliance
			invoke test_writer_parity
			invoke test_roundtrip
			invoke test_depth
			invoke test_guards
			invoke test_hydrogen_regressions
			invoke test_bench
			movi @a0, 1
			addr @a1, msg_pass
			addr @a2, msg_pass_end
			a2 -= a1
			invoke osio.write_all
			r0 = 0
		end
		ret
	end

emit cpu.text
emit mem.text
emit scan.rodata
emit scan.text
emit scan.text_simd
if_arch x86_64
	emit scan.text_sse41
	emit scan.text_avx2
end
emit fmt.text
emit ff.text
emit prs.text
emit prs.text_fp
emit uni.rodata
emit uni.text
emit uni.text_simd
if_arch x86_64
	emit uni.text_avx2
end
emit toml.text
emit toml.text_doc
emit toml.text_simd
if_arch x86_64
	emit toml.text_avx2
end
emit toml.text_writer
emit toml.text_writer_simd
if_arch x86_64
	emit toml.text_writer_avx2
end
emit osio.text
emit osvm.text

// ---- Failure / Status / Bench Messages ----
align 16
msg_fail_pre: byte "FAIL code="
msg_nl:       byte 10
msg_bench_parse_pre: byte "BENCH: TOML parse_doc (SIMD/AVX2): "
msg_bench_parse_pre_end:
msg_bench_index_pre: byte "BENCH: TOML index_structural (SIMD/AVX2): "
msg_bench_index_pre_end:
msg_bench_suf: byte " MB/s", 10
msg_bench_suf_end:
msg_pass: byte "PASS: std/toml turbo runtime OK (M1+parity+roundtrip+depth+guard+bench)", 10
msg_pass_end:

hyd_dt_lookahead:
	byte "a = [10, -0, 30]", 10
	byte "b = 10 #-comment", 10
	byte "c = 1#:comment", 10
	byte "d = 1_0#-comment", 10
hyd_dt_lookahead_end:
hyd_bs_state0: byte "a", 92, " = 1"
hyd_bs_state0_end:
hyd_dt_str: byte "2024-02-29T23:59:60.000000001-05:30"
hyd_dt_str_end:
hyd_dt_key: byte "dt"

// ---- M1 Scan Vectors ----
align 16
s_a64: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa"
s_a64_end:
s_a64x: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "!"
s_a64x_end:
s_a64q: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", 34
s_a64q_end:
s_a64sq: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", 39
s_a64sq_end:
sb_ok:     byte "abc_123-XYZ"
sb_ok_end:
sb_dot:    byte "abc.def"
sb_dot_end:
sb_space:  byte "abc def"
sb_space_end:
sb_eq:     byte "abc=1"
sb_eq_end:
sb_utf8:   byte "abc", 0xc3, 0xa9
sb_utf8_end:
sb_under:  byte "_"
sb_under_end:
sb_digit:  byte "9"
sb_digit_end:
st_plain:  byte "hello_world"
st_plain_end:
st_quote:  byte "abc", 34, "def"
st_quote_end:
st_bs:     byte "abc", 92, "def"
st_bs_end:
st_ctl:    byte "abc", 0x1f, "def"
st_ctl_end:
st_tab:    byte "abc", 9, "def"
st_tab_end:
st_del:    byte "abc", 0x7f, "def"
st_del_end:
sl_plain:  byte "hello_world"
sl_plain_end:
sl_tab:    byte "abc", 9, "def"
sl_tab_end:
sl_quote:  byte "abc", 39, "def"
sl_quote_end:
sl_nl:     byte "abc", 10, "def"
sl_nl_end:
sl_del:    byte "abc", 0x7f, "def"
sl_del_end:

align 8
scan_bare_table:
	qword sb_ok, sb_ok_end - sb_ok, 11
	qword sb_dot, sb_dot_end - sb_dot, 3
	qword sb_space, sb_space_end - sb_space, 3
	qword sb_eq, sb_eq_end - sb_eq, 3
	qword sb_utf8, sb_utf8_end - sb_utf8, 3
	qword sb_under, sb_under_end - sb_under, 1
	qword sb_digit, sb_digit_end - sb_digit, 1
	qword s_a64x, s_a64x_end - s_a64x, 64
scan_bare_table_end:

scan_toml_table:
	qword st_plain, st_plain_end - st_plain, 11
	qword st_quote, st_quote_end - st_quote, 3
	qword st_bs, st_bs_end - st_bs, 3
	qword st_ctl, st_ctl_end - st_ctl, 3
	qword st_tab, st_tab_end - st_tab, 3
	qword st_del, st_del_end - st_del, 3
	qword s_a64q, s_a64q_end - s_a64q, 64
scan_toml_table_end:

scan_lit_table:
	qword sl_plain, sl_plain_end - sl_plain, 11
	qword sl_tab, sl_tab_end - sl_tab, 7
	qword sl_quote, sl_quote_end - sl_quote, 3
	qword sl_nl, sl_nl_end - sl_nl, 3
	qword sl_del, sl_del_end - sl_del, 3
	qword s_a64sq, s_a64sq_end - s_a64sq, 64
scan_lit_table_end:

// ---- copy_escape_quoted Vectors ----
align 16
cv_plain: byte "plain"
cv_plain_end:
cv_mixed_src: byte "a", 34, "b", 92, "c", 10, 9, 13, 8, 12
cv_mixed_src_end:
cv_mixed_exp: byte "a", "\\\"", "b", "\\\\", "c", "\\n", "\\t", "\\r", "\\b", "\\f"
cv_mixed_exp_end:
cv_ctl_src: byte "x", 0, 1, 0x1f, "y"
cv_ctl_src_end:
cv_ctl_exp: byte "x", "\\u0000", "\\u0001", "\\u001f", "y"
cv_ctl_exp_end:
cv_del_src: byte "z", 0x7f, "w"
cv_del_src_end:
cv_del_exp: byte "z", "\\u007f", "w"
cv_del_exp_end:
cv_esc_src: byte 34, 92, 10
cv_esc_src_end:
cv_esc_exp: byte "\\\"", "\\\\", "\\n"
cv_esc_exp_end:
cv_a64q_src: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", 34
cv_a64q_src_end:
cv_a64q_exp: byte "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", "\\\""
cv_a64q_exp_end:

align 8
copy_vec_table:
	qword cv_plain, cv_plain_end - cv_plain, cv_plain, cv_plain_end - cv_plain
	qword cv_mixed_src, cv_mixed_src_end - cv_mixed_src, cv_mixed_exp, cv_mixed_exp_end - cv_mixed_exp
	qword cv_ctl_src, cv_ctl_src_end - cv_ctl_src, cv_ctl_exp, cv_ctl_exp_end - cv_ctl_exp
	qword cv_del_src, cv_del_src_end - cv_del_src, cv_del_exp, cv_del_exp_end - cv_del_exp
	qword s_a64, s_a64_end - s_a64, s_a64, s_a64_end - s_a64
	qword cv_a64q_src, cv_a64q_src_end - cv_a64q_src, cv_a64q_exp, cv_a64q_exp_end - cv_a64q_exp
	// empty vector
	qword cv_plain, 0, cv_plain, 0
copy_vec_table_end:

// ---- UTF-8 Vectors ----
align 16
uv_ascii: byte "hello_world"
uv_ascii_end:
uv_2: byte 0xc3, 0xa9
uv_2_end:
uv_3: byte 0xe2, 0x82, 0xac
uv_3_end:
uv_4: byte 0xf0, 0x9f, 0x98, 0x80
uv_4_end:
uv_mix: byte "abc", 0xc3, 0xa9, 0xe2, 0x82, 0xac, 0xf0, 0x9f, 0x98, 0x80, "xyz"
uv_mix_end:
uv_bad_ff: byte 0xff
uv_bad_ff_end:
uv_bad_c0: byte 0xc0, 0xaf
uv_bad_c0_end:
uv_bad_ed: byte 0xed, 0xa0, 0x80
uv_bad_ed_end:
uv_bad_80: byte 0x80
uv_bad_80_end:
uv_bad_trunc3: byte 0xe2, 0x82
uv_bad_trunc3_end:
uv_bad_trunc4: byte 0xf0, 0x9f, 0x98
uv_bad_trunc4_end:
uv_bad_gt: byte 0xf4, 0x90, 0x80, 0x80
uv_bad_gt_end:
uv_bad_cont: byte 0xc3, 0x20
uv_bad_cont_end:
uv_bad_f5: byte 0xf5, 0x80, 0x80, 0x80
uv_bad_f5_end:
uv_long: byte "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "aaaaaaaaaaaaaaaa", 0xc3, 0xa9, "zzzz"
uv_long_end:

align 8
utf8_vec_table:
	qword uv_ascii, uv_ascii_end - uv_ascii, 1
	qword uv_2, uv_2_end - uv_2, 1
	qword uv_3, uv_3_end - uv_3, 1
	qword uv_4, uv_4_end - uv_4, 1
	qword uv_mix, uv_mix_end - uv_mix, 1
	qword uv_long, uv_long_end - uv_long, 1
	qword uv_bad_ff, uv_bad_ff_end - uv_bad_ff, 0
	qword uv_bad_c0, uv_bad_c0_end - uv_bad_c0, 0
	qword uv_bad_ed, uv_bad_ed_end - uv_bad_ed, 0
	qword uv_bad_80, uv_bad_80_end - uv_bad_80, 0
	qword uv_bad_trunc3, uv_bad_trunc3_end - uv_bad_trunc3, 0
	qword uv_bad_trunc4, uv_bad_trunc4_end - uv_bad_trunc4, 0
	qword uv_bad_gt, uv_bad_gt_end - uv_bad_gt, 0
	qword uv_bad_cont, uv_bad_cont_end - uv_bad_cont, 0
	qword uv_bad_f5, uv_bad_f5_end - uv_bad_f5, 0
utf8_vec_table_end:

// ---- fmt integer vectors ----
align 16
fe_fmt_0: byte "0"
fe_fmt_0_end:
fe_fmt_42: byte "42"
fe_fmt_42_end:
fe_fmt_u64max: byte "18446744073709551615"
fe_fmt_u64max_end:
fe_fmt_neg42: byte "-42"
fe_fmt_neg42_end:
fe_fmt_i64max: byte "9223372036854775807"
fe_fmt_i64max_end:
fe_fmt_i64min: byte "-9223372036854775808"
fe_fmt_i64min_end:
fe_fmt_hex_dead: byte "deadbeef"
fe_fmt_hex_dead_end:
fe_fmt_hex_max: byte "ffffffffffffffff"
fe_fmt_hex_max_end:
fe_fmt_00: byte "00"
fe_fmt_00_end:
fe_fmt_05: byte "05"
fe_fmt_05_end:
fe_fmt_99: byte "99"
fe_fmt_99_end:
fe_fmt_0000: byte "0000"
fe_fmt_0000_end:
fe_fmt_0007: byte "0007"
fe_fmt_0007_end:
fe_fmt_2026: byte "2026"
fe_fmt_2026_end:
fe_fmt_9999: byte "9999"
fe_fmt_9999_end:

align 8
fmt_vec_table:
	qword 0, 0, fe_fmt_0, fe_fmt_0_end - fe_fmt_0
	qword 0, 42, fe_fmt_42, fe_fmt_42_end - fe_fmt_42
	qword 0, 0xffffffffffffffff, fe_fmt_u64max, fe_fmt_u64max_end - fe_fmt_u64max
	qword 1, 0, fe_fmt_0, fe_fmt_0_end - fe_fmt_0
	qword 1, 0xffffffffffffffd6, fe_fmt_neg42, fe_fmt_neg42_end - fe_fmt_neg42
	qword 1, 0x7fffffffffffffff, fe_fmt_i64max, fe_fmt_i64max_end - fe_fmt_i64max
	qword 1, 0x8000000000000000, fe_fmt_i64min, fe_fmt_i64min_end - fe_fmt_i64min
	qword 2, 0, fe_fmt_0, fe_fmt_0_end - fe_fmt_0
	qword 2, 0xdeadbeef, fe_fmt_hex_dead, fe_fmt_hex_dead_end - fe_fmt_hex_dead
	qword 2, 0xffffffffffffffff, fe_fmt_hex_max, fe_fmt_hex_max_end - fe_fmt_hex_max
	qword 3, 0, fe_fmt_00, fe_fmt_00_end - fe_fmt_00
	qword 3, 5, fe_fmt_05, fe_fmt_05_end - fe_fmt_05
	qword 3, 99, fe_fmt_99, fe_fmt_99_end - fe_fmt_99
	qword 4, 0, fe_fmt_0000, fe_fmt_0000_end - fe_fmt_0000
	qword 4, 7, fe_fmt_0007, fe_fmt_0007_end - fe_fmt_0007
	qword 4, 2026, fe_fmt_2026, fe_fmt_2026_end - fe_fmt_2026
	qword 4, 9999, fe_fmt_9999, fe_fmt_9999_end - fe_fmt_9999
fmt_vec_table_end:

// ---- parse_dec2/4 vectors ----
dec2_ok:  byte "42"
dec2_ok3: byte "42x"
dec2_07:  byte "07"
dec2_bad: byte "4a"
dec4_ok:  byte "2026"
dec4_ok5: byte "2026x"
dec4_0007: byte "0007"
dec4_bad: byte "20a6"

// ---- scale_f64_bits vectors ----
align 8
scale_vec_table:
	qword 0, 0, 0, 0x0000000000000000
	qword 0, 0, 1, 0x8000000000000000
	qword 1, 0, 0, 0x3ff0000000000000
	qword 42, 0, 0, 0x4045000000000000
	qword 314159265, 0xfffffffffffffff8, 0, 0x400921fb53c8d4f1
	qword 314159265, 0xfffffffffffffff8, 1, 0xc00921fb53c8d4f1
	qword 1, 308, 0, 0x7fe1ccf385ebc8a0
	qword 1, 309, 0, 0x7ff0000000000000
	qword 1, 0xfffffffffffffebc, 0, 0x0000000000000000
	qword 5, 0xfffffffffffffebc, 0, 0x0000000000000001
	qword 9007199254740993, 0, 0, 0x4340000000000000
	qword 1234567890123456789, 0, 0, 0x43b12210f47de981
	qword 12345678901234567890, 0xfffffffffffffff6, 0, 0x41d26580b487e6b7
	qword 1, 1000, 0, 0x7ff0000000000000
	qword 1, 0xfffffffffffffc18, 0, 0x0000000000000000
scale_vec_table_end:

// ---- write_f64_shortest vectors ----
align 16
fe_f64_one: byte "1"
fe_f64_one_end:
fe_f64_negzero: byte "-0"
fe_f64_negzero_end:
fe_f64_01: byte "0.1"
fe_f64_01_end:
fe_f64_pi: byte "3.141592653589793"
fe_f64_pi_end:
fe_f64_oneulp: byte "1.0000000000000002"
fe_f64_oneulp_end:
fe_f64_2p53: byte "9007199254740992"
fe_f64_2p53_end:
fe_f64_inf: byte "inf"
fe_f64_inf_end:
fe_f64_ninf: byte "-inf"
fe_f64_ninf_end:
fe_f64_nan: byte "nan"
fe_f64_nan_end:
fe_f64_max: byte "1.7976931348623157e308"
fe_f64_max_end:
fe_f64_minnorm: byte "-2.2250738585072014e-308"
fe_f64_minnorm_end:
f64_pi_str: byte "3.141592653589793"
f64_pi_str_end:

align 8
f64_vec_table:
	qword 0x0000000000000000, fe_fmt_0, fe_fmt_0_end - fe_fmt_0
	qword 0x8000000000000000, fe_f64_negzero, fe_f64_negzero_end - fe_f64_negzero
	qword 0x3ff0000000000000, fe_f64_one, fe_f64_one_end - fe_f64_one
	qword 0x3fb999999999999a, fe_f64_01, fe_f64_01_end - fe_f64_01
	qword 0x400921fb54442d18, fe_f64_pi, fe_f64_pi_end - fe_f64_pi
	qword 0x3ff0000000000001, fe_f64_oneulp, fe_f64_oneulp_end - fe_f64_oneulp
	qword 0x4340000000000000, fe_f64_2p53, fe_f64_2p53_end - fe_f64_2p53
	qword 0x7ff0000000000000, fe_f64_inf, fe_f64_inf_end - fe_f64_inf
	qword 0xfff0000000000000, fe_f64_ninf, fe_f64_ninf_end - fe_f64_ninf
	qword 0x7ff8000000000000, fe_f64_nan, fe_f64_nan_end - fe_f64_nan
	qword 0x7fefffffffffffff, fe_f64_max, fe_f64_max_end - fe_f64_max
	qword 0x8010000000000000, fe_f64_minnorm, fe_f64_minnorm_end - fe_f64_minnorm
f64_vec_table_end:

// ---- TOML v1.0 Positive & Negative Vectors ----
align 16
tv_empty:
tv_empty_end:
tv_comment_ws: byte "# c", 13, 10, " ", 9, 13, 10
tv_comment_ws_end:
tv_kv_basic:
	byte "a = 1", 10
	byte "b = -42", 10
	byte "c = true", 10
	byte "d = false", 10
	byte "e = \"hi\"", 10
	byte "f = 'raw'", 10
tv_kv_basic_end:
tv_radix:
	byte "hex = 0xDEAD_BEEF", 10
	byte "oct = 0o755", 10
	byte "bin = 0b1010_0101", 10
tv_radix_end:
tv_int_limits:
	byte "max = 9223372036854775807", 10
	byte "min = -9223372036854775808", 10
	byte "hexmax = 0x7fffffffffffffff", 10
	byte "octmax = 0o", "7777777", "7777777", "7777777", 10
	byte "binmax = 0b", "111111111", "111111111", "111111111", "111111111", "111111111", "111111111", "111111111", 10
tv_int_limits_end:
tv_floats:
	byte "a = 0.0", 10
	byte "b = -0.0", 10
	byte "c = +1.5", 10
	byte "d = 3.14159265", 10
	byte "e = 1e-5", 10
	byte "f = 6.626e-34", 10
	byte "g = inf", 10
	byte "h = +inf", 10
	byte "i = -inf", 10
	byte "j = nan", 10
	byte "k = -nan", 10
	byte "l = 9007199254740993.0", 10
	byte "m = 1_000.5", 10
tv_floats_end:
tv_datetimes:
	byte "odt = 1979-05-27T07:32:00Z", 10
	byte "odt2 = 1979-05-27 07:32:00.123456789+05:45", 10
	byte "ldt = 2024-02-29T23:59:60", 10
	byte "ldt2 = 2023-01-01t00:00:00", 10
	byte "ld = 2000-02-29", 10
	byte "lt = 12:34:56.789", 10
	byte "leap = 1998-12-31T23:59:60Z", 10
tv_datetimes_end:
tv_ml_strings:
	byte "mlb = \"\"\"", 10, "hello", 10, "world\"\"\"", 10
	byte "mll = '''", 10, "raw\\nline'''", 10
	byte "mlb_inline = \"\"\"abc\"\"\"", 10
	byte "mlb_crlf = \"\"\"", 13, 10, "hi", 13, 10, "\"\"\"", 10
tv_ml_strings_end:
tv_keys_tables:
	byte "\"a.b\" = 1", 10
	byte "'foo' = 2", 10
	byte "a.b.c = 3", 10
	byte "[table]", 10
	byte "x = 1", 10
	byte "[[arr_tbl]]", 10
	byte "y = [1, 2, [3, 4], {k = 5}]", 10
tv_keys_tables_end:
tv_array_trailing:
	byte "arr = [", 10
	byte " 1, # comment", 10
	byte " 2,", 10
	byte "]", 10
tv_array_trailing_end:
tv_empty_containers:
	byte "a = []", 10
	byte "b = {}", 10
tv_empty_containers_end:
tv_escapes:
	byte "esc = ", 34, "\\b\\t\\n\\f\\r", "\\\"", "\\\\", "\\u00E9", "\\U0001F600", 34, 10
	byte "path = 'C:\\Users\\nodejs'", 10
tv_escapes_end:
vec_float_big_odd: byte "f = 9007199254740993.0", 10
vec_float_big_odd_end:
vec_leap_sec: byte "dt = 1998-12-31T23:59:60Z", 10
vec_leap_sec_end:
k_f: byte "f"
k_dt: byte "dt"

// Negative vectors
tv_neg_lead01: byte "a = 01", 10
tv_neg_lead01_end:
tv_neg_neg01: byte "a = -01", 10
tv_neg_neg01_end:
tv_neg_plus01: byte "a = +01", 10
tv_neg_plus01_end:
tv_neg_00: byte "a = 00", 10
tv_neg_00_end:
tv_neg_us0: byte "a = 0_1", 10
tv_neg_us0_end:
tv_neg_uphex: byte "a = 0X1", 10
tv_neg_uphex_end:
tv_neg_upoct: byte "a = 0O7", 10
tv_neg_upoct_end:
tv_neg_upbin: byte "a = 0B1", 10
tv_neg_upbin_end:
tv_neg_hex_empty: byte "a = 0x", 10
tv_neg_hex_empty_end:
tv_neg_hex_us: byte "a = 0x_1", 10
tv_neg_hex_us_end:
tv_neg_hex_trail: byte "a = 0x1_", 10
tv_neg_hex_trail_end:
tv_neg_hex_ovf: byte "a = 0x8000000000000000", 10
tv_neg_hex_ovf_end:
tv_neg_dec_ovf: byte "a = 9223372036854775808", 10
tv_neg_dec_ovf_end:
tv_neg_neg_ovf: byte "a = -9223372036854775809", 10
tv_neg_neg_ovf_end:
tv_neg_u64_ovf: byte "a = 18446744073709551616", 10
tv_neg_u64_ovf_end:
tv_neg_float_dot: byte "a = 1.", 10
tv_neg_float_dot_end:
tv_neg_float_nodot: byte "a = .5", 10
tv_neg_float_nodot_end:
tv_neg_float_e: byte "a = 1e", 10
tv_neg_float_e_end:
tv_neg_double_us: byte "a = 1__0", 10
tv_neg_double_us_end:
tv_neg_float_lead0: byte "a = 01.0", 10
tv_neg_float_lead0_end:
tv_neg_float_us_e: byte "a = 1e_5", 10
tv_neg_float_us_e_end:
tv_neg_dt_feb30: byte "a = 2024-02-30", 10
tv_neg_dt_feb30_end:
tv_neg_dt_feb29: byte "a = 2023-02-29", 10
tv_neg_dt_feb29_end:
tv_neg_dt_1900: byte "a = 1900-02-29", 10
tv_neg_dt_1900_end:
tv_neg_dt_month13: byte "a = 2024-13-01", 10
tv_neg_dt_month13_end:
tv_neg_dt_hour24: byte "a = 2024-01-01T24:00:00", 10
tv_neg_dt_hour24_end:
tv_neg_dt_min60: byte "a = 2024-01-01T00:60:00", 10
tv_neg_dt_min60_end:
tv_neg_dt_sec61: byte "a = 2024-01-01T00:00:61", 10
tv_neg_dt_sec61_end:
tv_neg_dt_tz24: byte "a = 2024-01-01T00:00:00+24:00", 10
tv_neg_dt_tz24_end:
tv_neg_dt_tz60: byte "a = 2024-01-01T00:00:00+00:60", 10
tv_neg_dt_tz60_end:
tv_neg_dt_lt_tz: byte "a = 12:34:56Z", 10
tv_neg_dt_lt_tz_end:
tv_neg_dt_short_tz: byte "a = 2024-01-01T00:00:00+05", 10
tv_neg_dt_short_tz_end:
tv_neg_dt_trail: byte "a = 2024-01-01T00:00:00Zx", 10
tv_neg_dt_trail_end:
tv_neg_ctl_basic: byte "a = \"x", 1, "y\"", 10
tv_neg_ctl_basic_end:
tv_neg_ctl_lit: byte "a = 'x", 0x7f, "y'", 10
tv_neg_ctl_lit_end:
tv_neg_utf8_str: byte "a = \"x", 0xff, "y\"", 10
tv_neg_utf8_str_end:
tv_neg_utf8_key: byte 0xc3, 0x28, " = 1", 10
tv_neg_utf8_key_end:
tv_neg_ml_unclosed: byte "a = \"\"\"unterminated", 10
tv_neg_ml_unclosed_end:
tv_neg_mll_unclosed: byte "a = '''unterminated", 10
tv_neg_mll_unclosed_end:
tv_neg_ml_ctl: byte "a = \"\"\"x", 1, "y\"\"\"", 10
tv_neg_ml_ctl_end:
tv_neg_unclosed_arr: byte "a = [1, 2", 10
tv_neg_unclosed_arr_end:
tv_neg_missing_val: byte "a =", 10
tv_neg_missing_val_end:
tv_neg_missing_key: byte "= 1", 10
tv_neg_missing_key_end:
tv_neg_no_eq: byte "a 1", 10
tv_neg_no_eq_end:
tv_neg_trailing: byte "a = 1 garbage", 10
tv_neg_trailing_end:
tv_neg_itbl_trail: byte "t = { a = 1, }", 10
tv_neg_itbl_trail_end:
tv_neg_itbl_unclosed: byte "t = { a = 1", 10
tv_neg_itbl_unclosed_end:
tv_neg_bare_cr: byte "a = 1", 13, "b = 2", 10
tv_neg_bare_cr_end:
tv_neg_bad_key: byte "a$b = 1", 10
tv_neg_bad_key_end:
tv_neg_unclosed_str: byte "a = \"abc", 10
tv_neg_unclosed_str_end:
tv_neg_unclosed_lit: byte "a = 'abc", 10
tv_neg_unclosed_lit_end:
tv_neg_bad_esc: byte "a = \"\\q\"", 10
tv_neg_bad_esc_end:
tv_neg_surrogate: byte "a = \"\\uD800\"", 10
tv_neg_surrogate_end:
tv_neg_short_u: byte "a = \"\\u12\"", 10
tv_neg_short_u_end:
tv_neg_tbl_unclosed: byte "[broken", 10
tv_neg_tbl_unclosed_end:

align 8
toml_vec_table:
	qword tv_empty, tv_empty_end - tv_empty, 1
	qword tv_comment_ws, tv_comment_ws_end - tv_comment_ws, 1
	qword tv_kv_basic, tv_kv_basic_end - tv_kv_basic, 1
	qword tv_radix, tv_radix_end - tv_radix, 1
	qword tv_int_limits, tv_int_limits_end - tv_int_limits, 1
	qword tv_floats, tv_floats_end - tv_floats, 1
	qword tv_datetimes, tv_datetimes_end - tv_datetimes, 1
	qword tv_ml_strings, tv_ml_strings_end - tv_ml_strings, 1
	qword tv_keys_tables, tv_keys_tables_end - tv_keys_tables, 1
	qword tv_array_trailing, tv_array_trailing_end - tv_array_trailing, 1
	qword tv_empty_containers, tv_empty_containers_end - tv_empty_containers, 1
	qword tv_escapes, tv_escapes_end - tv_escapes, 1
	qword tv_neg_lead01, tv_neg_lead01_end - tv_neg_lead01, 0
	qword tv_neg_neg01, tv_neg_neg01_end - tv_neg_neg01, 0
	qword tv_neg_plus01, tv_neg_plus01_end - tv_neg_plus01, 0
	qword tv_neg_00, tv_neg_00_end - tv_neg_00, 0
	qword tv_neg_us0, tv_neg_us0_end - tv_neg_us0, 0
	qword tv_neg_uphex, tv_neg_uphex_end - tv_neg_uphex, 0
	qword tv_neg_upoct, tv_neg_upoct_end - tv_neg_upoct, 0
	qword tv_neg_upbin, tv_neg_upbin_end - tv_neg_upbin, 0
	qword tv_neg_hex_empty, tv_neg_hex_empty_end - tv_neg_hex_empty, 0
	qword tv_neg_hex_us, tv_neg_hex_us_end - tv_neg_hex_us, 0
	qword tv_neg_hex_trail, tv_neg_hex_trail_end - tv_neg_hex_trail, 0
	qword tv_neg_hex_ovf, tv_neg_hex_ovf_end - tv_neg_hex_ovf, 0
	qword tv_neg_dec_ovf, tv_neg_dec_ovf_end - tv_neg_dec_ovf, 0
	qword tv_neg_neg_ovf, tv_neg_neg_ovf_end - tv_neg_neg_ovf, 0
	qword tv_neg_u64_ovf, tv_neg_u64_ovf_end - tv_neg_u64_ovf, 0
	qword tv_neg_float_dot, tv_neg_float_dot_end - tv_neg_float_dot, 0
	qword tv_neg_float_nodot, tv_neg_float_nodot_end - tv_neg_float_nodot, 0
	qword tv_neg_float_e, tv_neg_float_e_end - tv_neg_float_e, 0
	qword tv_neg_double_us, tv_neg_double_us_end - tv_neg_double_us, 0
	qword tv_neg_float_lead0, tv_neg_float_lead0_end - tv_neg_float_lead0, 0
	qword tv_neg_float_us_e, tv_neg_float_us_e_end - tv_neg_float_us_e, 0
	qword tv_neg_dt_feb30, tv_neg_dt_feb30_end - tv_neg_dt_feb30, 0
	qword tv_neg_dt_feb29, tv_neg_dt_feb29_end - tv_neg_dt_feb29, 0
	qword tv_neg_dt_1900, tv_neg_dt_1900_end - tv_neg_dt_1900, 0
	qword tv_neg_dt_month13, tv_neg_dt_month13_end - tv_neg_dt_month13, 0
	qword tv_neg_dt_hour24, tv_neg_dt_hour24_end - tv_neg_dt_hour24, 0
	qword tv_neg_dt_min60, tv_neg_dt_min60_end - tv_neg_dt_min60, 0
	qword tv_neg_dt_sec61, tv_neg_dt_sec61_end - tv_neg_dt_sec61, 0
	qword tv_neg_dt_tz24, tv_neg_dt_tz24_end - tv_neg_dt_tz24, 0
	qword tv_neg_dt_tz60, tv_neg_dt_tz60_end - tv_neg_dt_tz60, 0
	qword tv_neg_dt_lt_tz, tv_neg_dt_lt_tz_end - tv_neg_dt_lt_tz, 0
	qword tv_neg_dt_short_tz, tv_neg_dt_short_tz_end - tv_neg_dt_short_tz, 0
	qword tv_neg_dt_trail, tv_neg_dt_trail_end - tv_neg_dt_trail, 0
	qword tv_neg_ctl_basic, tv_neg_ctl_basic_end - tv_neg_ctl_basic, 0
	qword tv_neg_ctl_lit, tv_neg_ctl_lit_end - tv_neg_ctl_lit, 0
	qword tv_neg_utf8_str, tv_neg_utf8_str_end - tv_neg_utf8_str, 0
	qword tv_neg_utf8_key, tv_neg_utf8_key_end - tv_neg_utf8_key, 0
	qword tv_neg_ml_unclosed, tv_neg_ml_unclosed_end - tv_neg_ml_unclosed, 0
	qword tv_neg_mll_unclosed, tv_neg_mll_unclosed_end - tv_neg_mll_unclosed, 0
	qword tv_neg_ml_ctl, tv_neg_ml_ctl_end - tv_neg_ml_ctl, 0
	qword tv_neg_unclosed_arr, tv_neg_unclosed_arr_end - tv_neg_unclosed_arr, 0
	qword tv_neg_missing_val, tv_neg_missing_val_end - tv_neg_missing_val, 0
	qword tv_neg_missing_key, tv_neg_missing_key_end - tv_neg_missing_key, 0
	qword tv_neg_no_eq, tv_neg_no_eq_end - tv_neg_no_eq, 0
	qword tv_neg_trailing, tv_neg_trailing_end - tv_neg_trailing, 0
	qword tv_neg_itbl_trail, tv_neg_itbl_trail_end - tv_neg_itbl_trail, 0
	qword tv_neg_itbl_unclosed, tv_neg_itbl_unclosed_end - tv_neg_itbl_unclosed, 0
	qword tv_neg_bare_cr, tv_neg_bare_cr_end - tv_neg_bare_cr, 0
	qword tv_neg_bad_key, tv_neg_bad_key_end - tv_neg_bad_key, 0
	qword tv_neg_unclosed_str, tv_neg_unclosed_str_end - tv_neg_unclosed_str, 0
	qword tv_neg_unclosed_lit, tv_neg_unclosed_lit_end - tv_neg_unclosed_lit, 0
	qword tv_neg_bad_esc, tv_neg_bad_esc_end - tv_neg_bad_esc, 0
	qword tv_neg_surrogate, tv_neg_surrogate_end - tv_neg_surrogate, 0
	qword tv_neg_short_u, tv_neg_short_u_end - tv_neg_short_u, 0
	qword tv_neg_tbl_unclosed, tv_neg_tbl_unclosed_end - tv_neg_tbl_unclosed, 0
toml_vec_table_end:

// ---- Round-trip keys, values, constants, datetimes, batch KVs ----
align 16
k_str_esc: byte "str_esc"
k_lit:     byte "lit"
k_lit2:    byte "lit2"
k_i_min:   byte "i_min"
k_i_max:   byte "i_max"
k_i_zero:  byte "i_zero"
k_i_neg:   byte "i_neg"
k_u_val:   byte "u_val"
k_hex_val: byte "hex_val"
k_b_true:  byte "b_true"
k_b_false: byte "b_false"
k_f_zero:  byte "f_zero"
k_f_nzero: byte "f_nzero"
k_f_42:    byte "f_42"
k_f_pi:    byte "f_pi"
k_f_inf:   byte "f_inf"
k_f_ninf:  byte "f_ninf"
k_f_nan:   byte "f_nan"
k_dt_off:  byte "dt_off"
k_dt_z:    byte "dt_z"
k_dt_local: byte "dt_local"
k_dt_date: byte "dt_date"
k_dt_time: byte "dt_time"
k_arr:     byte "arr"
k_inl:     byte "inl"
k_x:       byte "x"
k_y:       byte "y"
k_meta:    byte "meta"
k_meta_n:  byte "meta_n"
k_items:   byte "items"
k_ok:      byte "ok"
k_quoted_tbl: byte "a.b c"
k_q:       byte "q"
k_single:  byte "single"
k_bk0:     byte "bk0"
k_bk1:     byte "bk1"
k_bk2:     byte "bk2"
k_k1:      byte "k1"
k_k2:      byte "k2"
k_key:     byte "key"
k_a:       byte "a"
v_two:     byte "two"
v_z:       byte "z"
v_single:  byte "hello!"
exp_kv:    byte "key = -12345", 10
exp_kv_end:

str_esc_src: byte "he said ", 34, "hi", 34, 92, "path", 10, 9, 13, 8, 12, 1, "end"
str_esc_end:
lit_src: byte "raw", 92, "path", 92, "nline"
lit_src_end:
lit2_src: byte "it's", 92, "fine"
lit2_src_end:
bv0: byte "alpha"
bv0_end:
bv1: byte "beta gamma"
bv1_end:
bv2: byte "delta", 34, "quote", 10, "line"
bv2_end:

align 8
c_i64_min:      qword 0x8000000000000000
c_i64_max:      qword 0x7fffffffffffffff
c_hex_val:      qword 0xdeadbeef
c_bits_zero:    qword 0x0000000000000000
c_bits_nzero:   qword 0x8000000000000000
c_bits_42:      qword 0x4045000000000000
c_bits_pi:      qword 0x400921fb53c8d4f1
c_bits_math_pi: qword 0x400921fb54442d18
c_bits_inf:     qword 0x7ff0000000000000
c_bits_ninf:    qword 0xfff0000000000000
c_bits_nan:     qword 0x7ff8000000000000
c_bits_big_odd: qword 0x4340000000000000
c_bits_one:     qword 0x3ff0000000000000

dt_off_val:
	word 1979
	byte 5, 27, 7, 32, 0, 1
	dword 500000000
	word 345
	byte 0, 0
dt_z_val:
	word 2024
	byte 2, 29, 23, 59, 60, 1
	dword 123456789
	word 0
	byte 1, 0
dt_local_val:
	word 2024
	byte 12, 31, 23, 59, 59, 2
	dword 0
	word 0
	byte 0, 0
dt_date_val:
	word 2000
	byte 2, 29, 0, 0, 0, 3
	dword 0
	word 0
	byte 0, 0
dt_time_val:
	word 0
	byte 0, 0, 12, 34, 56, 4
	dword 789000000
	word 0
	byte 0, 0

kv_y_z:
	qword k_y, 1, v_z, 1
kv_single:
	qword k_single, 6, v_single, 6
batch_kvs:
	qword k_bk0, 3, bv0, bv0_end - bv0
	qword k_bk1, 3, bv1, bv1_end - bv1
	qword k_bk2, 3, bv2, bv2_end - bv2

// ---- Guard-page pattern & benchmark line ----
align 16
guard_toml_pattern:
	byte "a=1", 10, "k = [1, 2, {x=3}]", 10, "# comment 0123456789", 10
	byte "a=1", 10, "k = [1, 2, {x=3}]", 10, "# comment 0123456789", 10
	byte "a=1", 10, "k = [1, 2, {x=3}]", 10, "# comment 0123456789", 10
	byte "a=1", 10, "k = [1, 2, {x=3}]", 10, "# comment 0123456789", 10
	byte "a=1", 10, "k = [1, 2, {x=3}]", 10, "# comment 0123456789", 10
guard_toml_pattern_end:

bench_line: byte "k = \"alpha_beta_0123456789\"", 10
bench_line_end:

vec_ml_trim:
	byte "mlb = \"\"\"", 10, "hello", 10, "world\"\"\"", 10
	byte "mll = '''", 10, "raw\\nline'''", 10
	byte "mlc = \"\"\"", 13, 10, "hi\"\"\"", 10
vec_ml_trim_end:
k_mlb: byte "mlb"
k_mll: byte "mll"
k_mlc: byte "mlc"
exp_mlb: byte "hello", 10, "world"
exp_mlb_end:
exp_mll: byte "raw\\nline"
exp_mll_end:
exp_mlc: byte "hi"
exp_mlc_end:

text_end:
align 4096

region bss, nobits, align=16
	has_avx2:     reserve u64
	tok_sc:       reserve u8[16384]
	tok_simd:     reserve u8[16384]
	tok_best:     reserve u8[16384]
	doc_sc:       reserve u8[32]
	doc_simd:     reserve u8[32]
	doc_best:     reserve u8[32]
	idx_sc:       reserve u32[4096]
	idx_simd:     reserve u32[4096]
	idx_best:     reserve u32[4096]
	parser_buf:   reserve u8[32]
	event_buf:    reserve u8[56]
	writer_buf:   reserve u8[56]
	dt_check_buf: reserve u8[16]
	rt_strbuf:    reserve u8[512]
	rt_doc_len:   reserve u64
	ext_stack:    reserve u8[16]
	depth_doc:    reserve u8[512]
	wdepth_buf:   reserve u8[4096]
	copy_out1:    reserve u8[1024]
	copy_out2:    reserve u8[1024]
	copy_out3:    reserve u8[1024]
	wout_sc:      reserve u8[8192]
	wout_simd:    reserve u8[8192]
	wout_best:    reserve u8[8192]
	wp_out_sc:    reserve u8[2048]
	wp_out_simd:  reserve u8[2048]
	wp_out_best:  reserve u8[2048]
	guard_utf8_pat: reserve u8[160]
end
emit bss

mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/toml_turbo_x64"
chmod +x "$TMP/toml_turbo_x64"
echo "--- Running native sysv_x64 ---"
run_x64 "$TMP/toml_turbo_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/toml_turbo_a64"
chmod +x "$TMP/toml_turbo_a64"
echo "--- Running qemu-aarch64 ---"
run_a64 "$TMP/toml_turbo_a64"

echo "=== 5. TOML Writer UTF-8 Validation (Scalar + SIMD + AVX2, sysv_x64 + aapcs64) ==="
cat > "$TMP/utf8_writer_test.hydro" <<'EOF'
import "std/toml.hydro" as toml

const BAD_FF: [1]u8 = { 0xff }
const BAD_CONT: [1]u8 = { 0x80 }
const BAD_OVER2: [2]u8 = { 0xc0, 0xaf }
const BAD_OVER2B: [2]u8 = { 0xc1, 0xbf }
const BAD_OVER3: [3]u8 = { 0xe0, 0x9f, 0x80 }
const BAD_SUR_LO: [3]u8 = { 0xed, 0xa0, 0x80 }
const BAD_SUR_HI: [3]u8 = { 0xed, 0xbf, 0xbf }
const BAD_OVER4: [4]u8 = { 0xf0, 0x8f, 0xbf, 0xbf }
const BAD_HIGH4: [4]u8 = { 0xf4, 0x90, 0x80, 0x80 }
const BAD_F5: [4]u8 = { 0xf5, 0x80, 0x80, 0x80 }
const BAD_TRUNC2: [1]u8 = { 0xc3 }
const BAD_TRUNC3: [2]u8 = { 0xe2, 0x82 }
const BAD_TRUNC4: [3]u8 = { 0xf0, 0x9f, 0x98 }
const BAD_MIDCONT: [3]u8 = { 0xe2, 0x82, 0x20 }
const BAD_DOTTED: [5]u8 = { 97, 46, 0xed, 0xa0, 0x80 }
// >32 ASCII bytes followed by invalid UTF-8 to exercise AVX2 32B/16B/8B/4B/1B loops
const BAD_LONG36: [36]u8 = {
	65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65,
	65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65, 65,
	65, 0xed, 0xa0, 0x80
}
// Valid boundary codepoints: U+0080, U+07FF, U+0800, U+D7FF, U+E000, U+FFFF, U+10000, U+10FFFF
const GOOD_UTF8: [24]u8 = {
	0xc2, 0x80,
	0xdf, 0xbf,
	0xe0, 0xa0, 0x80,
	0xed, 0x9f, 0xbf,
	0xee, 0x80, 0x80,
	0xef, 0xbf, 0xbf,
	0xf0, 0x90, 0x80, 0x80,
	0xf4, 0x8f, 0xbf, 0xbf
}
// >32 ASCII bytes + valid UTF-8 + more ASCII (tests AVX2 resume after .val_utf8)
const GOOD_LONG44: [44]u8 = {
	97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97,
	97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97, 97,
	0xc3, 0xa9, 0xe2, 0x82, 0xac, 0xf0, 0x9f, 0x98, 0x80, 120, 121, 122
}
const GOOD_KEY: [1]u8 = { 107 }
const GOOD_VAL: [2]u8 = { 111, 107 }
const BAD_LIT_FALLBACK: [3]u8 = { 39, 0xff, 97 }

region text, align=16

function check_bad_common(bad: *const u8, blen: usize): i64
	local w: toml.TomlWriter
	local buf: [512]u8

	// 1. writer_str (scalar)
	toml.writer_init(&w, &buf[0], 512)
	if not toml.writer_key(&w, &GOOD_KEY[0], 1) then return 10 end
	local before = toml.writer_len(&w)
	if toml.writer_str(&w, bad, blen) then return 11 end
	if toml.writer_ok(&w) then return 12 end
	if toml.writer_len(&w) ~= before then return 13 end

	// 2. writer_literal_str (scalar)
	toml.writer_init(&w, &buf[0], 512)
	if not toml.writer_key(&w, &GOOD_KEY[0], 1) then return 20 end
	before = toml.writer_len(&w)
	if toml.writer_literal_str(&w, bad, blen) then return 21 end
	if toml.writer_ok(&w) then return 22 end
	if toml.writer_len(&w) ~= before then return 23 end

	// 3. writer_key (scalar)
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_key(&w, bad, blen) then return 31 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 32 end

	// 4. writer_table & writer_array_table
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_table(&w, bad, blen) then return 41 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 42 end

	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_array_table(&w, bad, blen) then return 43 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 44 end

	// 5. writer_kv_i64 (invalid key)
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_i64(&w, bad, blen, 42) then return 51 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 52 end

	// 6. writer_kv_str_batch (scalar): 2-item batch where item 0 is valid and item 1 has bad key or bad value
	local kvs: [2]toml.TomlStrKv
	kvs[0].key_ptr = &GOOD_KEY[0] as u64
	kvs[0].key_len = 1
	kvs[0].val_ptr = &GOOD_VAL[0] as u64
	kvs[0].val_len = 2
	kvs[1].key_ptr = bad as u64
	kvs[1].key_len = blen as u64
	kvs[1].val_ptr = &GOOD_VAL[0] as u64
	kvs[1].val_len = 2
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch(&w, &kvs[0], 2) then return 61 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 62 end

	kvs[1].key_ptr = &GOOD_KEY[0] as u64
	kvs[1].key_len = 1
	kvs[1].val_ptr = bad as u64
	kvs[1].val_len = blen as u64
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch(&w, &kvs[0], 2) then return 63 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 64 end

	// 7. SIMD paths (writer_key_simd, writer_str_simd, writer_kv_str_batch_simd)
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_key_simd(&w, bad, blen) then return 71 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 72 end

	toml.writer_init(&w, &buf[0], 512)
	if not toml.writer_key_simd(&w, &GOOD_KEY[0], 1) then return 73 end
	before = toml.writer_len(&w)
	if toml.writer_str_simd(&w, bad, blen) then return 74 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= before then return 75 end

	kvs[1].key_ptr = bad as u64
	kvs[1].key_len = blen as u64
	kvs[1].val_ptr = &GOOD_VAL[0] as u64
	kvs[1].val_len = 2
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch_simd(&w, &kvs[0], 2) then return 76 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 77 end

	kvs[1].key_ptr = &GOOD_KEY[0] as u64
	kvs[1].key_len = 1
	kvs[1].val_ptr = bad as u64
	kvs[1].val_len = blen as u64
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch_simd(&w, &kvs[0], 2) then return 78 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 79 end

	return 0
end

export function run_utf8_tests(): i64
	local rc: i64 = 0
	rc = check_bad_common(&BAD_FF[0], 1)
	if rc ~= 0 then return 100 + rc end
	rc = check_bad_common(&BAD_CONT[0], 1)
	if rc ~= 0 then return 200 + rc end
	rc = check_bad_common(&BAD_OVER2[0], 2)
	if rc ~= 0 then return 300 + rc end
	rc = check_bad_common(&BAD_OVER2B[0], 2)
	if rc ~= 0 then return 400 + rc end
	rc = check_bad_common(&BAD_OVER3[0], 3)
	if rc ~= 0 then return 500 + rc end
	rc = check_bad_common(&BAD_SUR_LO[0], 3)
	if rc ~= 0 then return 600 + rc end
	rc = check_bad_common(&BAD_SUR_HI[0], 3)
	if rc ~= 0 then return 700 + rc end
	rc = check_bad_common(&BAD_OVER4[0], 4)
	if rc ~= 0 then return 800 + rc end
	rc = check_bad_common(&BAD_HIGH4[0], 4)
	if rc ~= 0 then return 900 + rc end
	rc = check_bad_common(&BAD_F5[0], 4)
	if rc ~= 0 then return 1000 + rc end
	rc = check_bad_common(&BAD_TRUNC2[0], 1)
	if rc ~= 0 then return 1100 + rc end
	rc = check_bad_common(&BAD_TRUNC3[0], 2)
	if rc ~= 0 then return 1200 + rc end
	rc = check_bad_common(&BAD_TRUNC4[0], 3)
	if rc ~= 0 then return 1300 + rc end
	rc = check_bad_common(&BAD_MIDCONT[0], 3)
	if rc ~= 0 then return 1400 + rc end
	rc = check_bad_common(&BAD_DOTTED[0], 5)
	if rc ~= 0 then return 1500 + rc end
	rc = check_bad_common(&BAD_LONG36[0], 36)
	if rc ~= 0 then return 1600 + rc end
	rc = check_bad_common(&BAD_LIT_FALLBACK[0], 3)
	if rc ~= 0 then return 1700 + rc end

	// Positive tests: valid boundary UTF-8 accepted by scalar and SIMD & byte-identical
	local w1: toml.TomlWriter
	local w2: toml.TomlWriter
	local b1: [1024]u8
	local b2: [1024]u8
	local kv: [2]toml.TomlStrKv
	kv[0].key_ptr = &GOOD_UTF8[0] as u64
	kv[0].key_len = 24
	kv[0].val_ptr = &GOOD_UTF8[0] as u64
	kv[0].val_len = 24
	kv[1].key_ptr = &GOOD_KEY[0] as u64
	kv[1].key_len = 1
	kv[1].val_ptr = &GOOD_LONG44[0] as u64
	kv[1].val_len = 44

	toml.writer_init(&w1, &b1[0], 1024)
	if not toml.writer_kv_str_batch(&w1, &kv[0], 2) then return 2001 end
	toml.writer_init(&w2, &b2[0], 1024)
	if not toml.writer_kv_str_batch_simd(&w2, &kv[0], 2) then return 2002 end
	local n1 = toml.writer_len(&w1)
	if toml.writer_len(&w2) ~= n1 then return 2003 end
	for i in 0 ..< n1 do
		if b1[i] ~= b2[i] then return 2004 end
	end

	// Valid UTF-8 in writer_literal_str & writer_table
	toml.writer_init(&w1, &b1[0], 1024)
	if not toml.writer_table(&w1, &GOOD_UTF8[0], 24) then return 2010 end
	if not toml.writer_key(&w1, &GOOD_KEY[0], 1) then return 2011 end
	if not toml.writer_literal_str(&w1, &GOOD_UTF8[0], 24) then return 2012 end
	if not toml.writer_ok(&w1) then return 2013 end

	return 0
end
end

region text_avx2, align=16

function check_bad_avx2(bad: *const u8, blen: usize): i64
	local w: toml.TomlWriter
	local buf: [512]u8
	local kvs: [2]toml.TomlStrKv
	kvs[0].key_ptr = &GOOD_KEY[0] as u64
	kvs[0].key_len = 1
	kvs[0].val_ptr = &GOOD_VAL[0] as u64
	kvs[0].val_len = 2

	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_key_avx2(&w, bad, blen) then return 81 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 82 end

	toml.writer_init(&w, &buf[0], 512)
	if not toml.writer_key_avx2(&w, &GOOD_KEY[0], 1) then return 83 end
	local before = toml.writer_len(&w)
	if toml.writer_str_avx2(&w, bad, blen) then return 84 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= before then return 85 end

	kvs[1].key_ptr = bad as u64
	kvs[1].key_len = blen as u64
	kvs[1].val_ptr = &GOOD_VAL[0] as u64
	kvs[1].val_len = 2
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch_avx2(&w, &kvs[0], 2) then return 86 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 87 end

	kvs[1].key_ptr = &GOOD_KEY[0] as u64
	kvs[1].key_len = 1
	kvs[1].val_ptr = bad as u64
	kvs[1].val_len = blen as u64
	toml.writer_init(&w, &buf[0], 512)
	if toml.writer_kv_str_batch_avx2(&w, &kvs[0], 2) then return 88 end
	if toml.writer_ok(&w) or toml.writer_len(&w) ~= 0 then return 89 end
	return 0
end

export function run_utf8_tests_avx2(): i64
	local rc: i64 = 0
	rc = check_bad_avx2(&BAD_FF[0], 1)
	if rc ~= 0 then return 100 + rc end
	rc = check_bad_avx2(&BAD_CONT[0], 1)
	if rc ~= 0 then return 200 + rc end
	rc = check_bad_avx2(&BAD_OVER2[0], 2)
	if rc ~= 0 then return 300 + rc end
	rc = check_bad_avx2(&BAD_OVER2B[0], 2)
	if rc ~= 0 then return 400 + rc end
	rc = check_bad_avx2(&BAD_OVER3[0], 3)
	if rc ~= 0 then return 500 + rc end
	rc = check_bad_avx2(&BAD_SUR_LO[0], 3)
	if rc ~= 0 then return 600 + rc end
	rc = check_bad_avx2(&BAD_SUR_HI[0], 3)
	if rc ~= 0 then return 700 + rc end
	rc = check_bad_avx2(&BAD_OVER4[0], 4)
	if rc ~= 0 then return 800 + rc end
	rc = check_bad_avx2(&BAD_HIGH4[0], 4)
	if rc ~= 0 then return 900 + rc end
	rc = check_bad_avx2(&BAD_F5[0], 4)
	if rc ~= 0 then return 1000 + rc end
	rc = check_bad_avx2(&BAD_TRUNC2[0], 1)
	if rc ~= 0 then return 1100 + rc end
	rc = check_bad_avx2(&BAD_TRUNC3[0], 2)
	if rc ~= 0 then return 1200 + rc end
	rc = check_bad_avx2(&BAD_TRUNC4[0], 3)
	if rc ~= 0 then return 1300 + rc end
	rc = check_bad_avx2(&BAD_MIDCONT[0], 3)
	if rc ~= 0 then return 1400 + rc end
	rc = check_bad_avx2(&BAD_DOTTED[0], 5)
	if rc ~= 0 then return 1500 + rc end
	rc = check_bad_avx2(&BAD_LONG36[0], 36)
	if rc ~= 0 then return 1600 + rc end
	rc = check_bad_avx2(&BAD_LIT_FALLBACK[0], 3)
	if rc ~= 0 then return 1700 + rc end

	// Positive parity: scalar == AVX2 on valid boundary & >32B UTF-8
	local w1: toml.TomlWriter
	local w3: toml.TomlWriter
	local b1: [1024]u8
	local b3: [1024]u8
	local kv: [2]toml.TomlStrKv
	kv[0].key_ptr = &GOOD_UTF8[0] as u64
	kv[0].key_len = 24
	kv[0].val_ptr = &GOOD_UTF8[0] as u64
	kv[0].val_len = 24
	kv[1].key_ptr = &GOOD_KEY[0] as u64
	kv[1].key_len = 1
	kv[1].val_ptr = &GOOD_LONG44[0] as u64
	kv[1].val_len = 44

	toml.writer_init(&w1, &b1[0], 1024)
	if not toml.writer_kv_str_batch(&w1, &kv[0], 2) then return 2001 end
	toml.writer_init(&w3, &b3[0], 1024)
	if not toml.writer_kv_str_batch_avx2(&w3, &kv[0], 2) then return 2005 end
	local n1 = toml.writer_len(&w1)
	if toml.writer_len(&w3) ~= n1 then return 2006 end
	for i in 0 ..< n1 do
		if b1[i] ~= b3[i] then return 2007 end
	end
	return 0
end
end
EOF

cat > "$TMP/utf8_driver.asm" <<EOF
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/scan.hydro" as scan
import "std/fmt.hydro" as fmt
import "std/fmt_float.hydro" as ff
import "std/toml.hydro" as toml
import "$TMP/utf8_writer_test.hydro" as ut

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

if_arch x86_64
align 4
run_avx2_opt:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke cpu.has_avx2
			if r0 ~= 0 then
				invoke ut.run_utf8_tests_avx2
			end
		end
		ret
	end
else
align 4
run_avx2_opt:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
end

align 4
main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke ut.run_utf8_tests
			if r0 == 0 then
				invoke run_avx2_opt
			end
		end
		ret
	end

emit ut.rodata
emit ut.text
if_arch x86_64
	emit ut.text_avx2
end
emit cpu.text
emit scan.rodata
emit scan.text
emit scan.text_simd
if_arch x86_64
	emit scan.text_avx2
end
emit fmt.text
emit ff.text
emit toml.text_writer
emit toml.text_writer_simd
if_arch x86_64
	emit toml.text_writer_avx2
end
text_end:
align 4096
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/utf8_driver.asm" -o "$TMP/utf8_x64"
chmod +x "$TMP/utf8_x64"
run_x64 "$TMP/utf8_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/utf8_driver.asm" -o "$TMP/utf8_a64"
chmod +x "$TMP/utf8_a64"
run_a64 "$TMP/utf8_a64"
echo "PASS: TOML writer UTF-8 validation (scalar + SIMD + AVX2) verified on sysv_x64 + aapcs64."

echo "=== ALL std/toml TURBO TESTS PASSED (sysv_x64 + aapcs64) ==="
