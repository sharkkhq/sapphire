#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_toml_json_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & Direct Multi-ABI Pin-Safe Checks ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/toml.hydro" as toml
import "std/parse.hydro" as prs
import "std/json.hydro" as json
EOF

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
	sz="$(wc -c < "$TMP/imp_${target}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64 --contracts --pin-safe std/toml.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --pin-safe std/parse.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --pin-safe std/json.hydro

# Emitted pin-safe contract proof across 4 ABIs (toml + parse + json + text_writer + text_fmt)
cat > "$TMP/check_pin.asm" <<'EOF'
import "std/fmt_float.hydro" as ff
import "std/toml.hydro" as toml
import "std/parse.hydro" as prs
import "std/json.hydro" as json
pin rt @ sysv_x64:r15, darwin_x64:r15, aapcs64:x28, darwin_a64:x28
org 0x400000
emit ff.text
emit toml.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit json.text_fmt
emit json.text_writer
EOF
PIN_OUT="$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64 --contracts "$TMP/check_pin.asm" 2>&1)"
if printf '%s\n' "$PIN_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|pin-clobber|error:'; then
	printf '%s\n' "$PIN_OUT"
	echo "FAIL: pin-safe contract proof failed"
	exit 1
fi
SUM_CNT="$(printf '%s\n' "$PIN_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
if [ "$SUM_CNT" -ne 4 ]; then
	printf '%s\n' "$PIN_OUT"
	echo "FAIL: expected 4 clean target summaries, got $SUM_CNT"
	exit 1
fi
echo "PASS: 0-byte import & 100% PROVEN pin-safe contracts verified."

echo "=== 2. Hydro Direct Interop Check (std/toml.hydro, std/parse.hydro, std/json.hydro) ==="
cat > "$TMP/interop_ext.hydro" <<'EOF'
import "std/toml.hydro" as toml
import "std/parse.hydro" as prs
import "std/json.hydro" as json

region text
	function test_toml(p: *toml.TomlParser, ev: *toml.TomlEvent, src: *const u8, slen: usize, dst: *u8, dcap: usize): bool
		toml.init(p, src, slen)
		local tk: i64 = toml.next(p, ev)
		local ulen, uok = toml.unescape(src, slen, dst, dcap)
		return tk >= 0 and ulen >= 0 and uok
	end

	function test_parse(src: *const u8, end_p: *const u8): bool
		local p1: *const u8 = prs.skip_ws(src, end_p)
		local p2: *const u8 = prs.skip_hws(p1, end_p)
		local p3: *const u8 = prs.skip_hws_req(p2, end_p)
		local teq: bool = prs.tok_eq(p3, end_p, src)
		local n1, u32v = prs.scan_u32(src, end_p)
		local n2, u64v = prs.scan_u64(n1, end_p)
		local n3, i64v = prs.scan_i64(n2, end_p)
		local n4, hv = prs.scan_hex_u32(n3, end_p)
		local n5, f64b = prs.scan_f64_bits(n4, end_p)
		local n6, f32b = prs.scan_f32_bits(n5, end_p)
		return teq and u32v == 0 and u64v == 0 and i64v == 0 and hv == 0 and f64b == 0 and f32b == 0 and n6 == end_p
	end

	function test_json_parse(src: *const u8, slen: usize, doc: *json.JsonDoc, toks: *json.JsonToken): bool
		local valid: bool = json.validate(src, slen)
		local parsed: bool = json.parse(src, slen, toks, 64, doc)
		local fc: i64 = json.first_child(doc, 0)
		local nx: i64 = json.next(doc, 0)
		local og: i64 = json.object_get(doc, 0, src)
		local ag: i64 = json.array_get(doc, 0, 0)
		local bok, bval = json.as_bool(doc, 0)
		local uok2, uval = json.as_u32(doc, 0)
		local iok, ival = json.as_i64(doc, 0)
		local fbits, fok = json.as_f64_bits(doc, 0)
		return valid and parsed and fc == nx and og == ag and bok and bval and uok2 and uval == 0 and iok and ival == 0 and fok and fbits == 0
	end

	function test_json_writer(w: *json.JsonWriter, dst: *u8, dcap: usize, key: *const u8, klen: usize): bool
		json.writer_init(w, dst, dcap)
		json.writer_set_indent(w, 2)
		local w1: bool = json.writer_object_begin(w)
		local w2: bool = json.writer_key(w, key, klen)
		local w3: bool = json.writer_array_begin(w)
		local w4: bool = json.writer_u64(w, 42)
		local w5: bool = json.writer_i64(w, -7)
		local w6: bool = json.writer_bool(w, true)
		local w7: bool = json.writer_null(w)
		local w8: bool = json.writer_string(w, key, klen)
		local w9: bool = json.writer_f64_bits(w, 0)
		local w10: bool = json.writer_f32_bits(w, 0)
		local w11: bool = json.writer_array_end(w)
		local w12: bool = json.writer_object_end(w)
		return w1 and w2 and w3 and w4 and w5 and w6 and w7 and w8 and w9 and w10 and w11 and w12
	end
end
EOF
HYDRO_OUT="$("$HYDRO" check "$TMP/interop_ext.hydro" 2>&1)"
if [ "$HYDRO_OUT" != "ok" ]; then
	printf '%s\n' "$HYDRO_OUT"
	echo "FAIL: hydro check failed"
	exit 1
fi
echo "PASS: ./hydro check passed (ok) for std/toml.hydro + std/parse.hydro + std/json.hydro."

echo "=== 3. Dual-Arch Runtime Verification (TOML v1.0 + Structural JsonWriter) ==="
cat > "$TMP/driver.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/fmt_float.hydro" as ff
import "std/toml.hydro" as toml
import "std/parse.hydro" as prs
import "std/json.hydro" as json

org 0x400000

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit ff.text
emit toml.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit json.text_fmt
emit json.text_writer

fail_exit:
	do
		sys_trap lsys.SYS_EXIT_GROUP
	end

// mem_eq(a: arg0, b: arg1, len: arg2) -> ret0 = 1 if equal else 0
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

// ---- TOML v1.0 Fixture ----
toml_v1_doc:
	byte "[[products]]", 10
	byte "nested = [", 10
	byte "  [1, 2], # multiline array", 10
	byte "  [\"a\", \"b\"],", 10
	byte "]", 10
	byte "empty_arr = []", 10
	byte "pt = { x = 1, y = 2 }", 10
	byte "empty_tbl = {}", 10
	byte "f_pi = 3.14", 10
	byte "f_sci = 1e-5", 10
	byte "f_inf = inf", 10
	byte "f_ninf = -inf", 10
	byte "f_nan = nan", 10
	byte "i_hex = 0xDEAD_BEEF", 10
	byte "i_oct = 0o755", 10
	byte "i_bin = 0b1010_0101", 10
	byte "ml_basic = \"\"\"", 10
	byte "hello", 10
	byte "world\"\"\"", 10
	byte "ml_lit = '''", 10
	byte "raw\\nline'''", 10
	byte "\"a.b\" = 1", 10
	byte "'foo' = 2", 10
	byte "a.b.c = 3", 10
toml_v1_doc_end:

toml_neg_arr:  byte "a = [1, 2", 10
toml_neg_arr_end:
toml_neg_itbl: byte "t = { a = 1, }", 10
toml_neg_itbl_end:

exp_products: byte "products"
exp_ml_basic: byte "hello", 10, "world"
exp_ml_lit:   byte "raw\\nline"
exp_qkey1:    byte "a.b"
exp_qkey2:    byte "foo"
exp_dkey:     byte "a.b.c"

// Unescape Unicode vectors
u_src: byte "\\u00E9\\U0001F600\\b\\f"
u_src_end:
u_exp: byte 0xc3, 0xa9, 0xf0, 0x9f, 0x98, 0x80, 8, 12
u_exp_end:
u_bad_surr: byte "\\uD800"
u_bad_surr_end:

// JsonWriter expected outputs
jk_a:     byte "a"
jk_b:     byte "b"
jk_c:     byte "c"
jk_empty: byte "empty"
jv_hi:    byte "hi"

exp_json_compact:
	byte "{\"a\":1,\"b\":[-5,\"hi\",true,null],\"c\":{},\"empty\":[]}"
exp_json_compact_end:

exp_json_pretty:
	byte "{", 10
	byte "  \"a\": 1,", 10
	byte "  \"b\": [", 10
	byte "    -5,", 10
	byte "    \"hi\"", 10
	byte "  ],", 10
	byte "  \"empty\": []", 10
	byte "}"
exp_json_pretty_end:

k_a_z: byte "a", 0
k_b_z: byte "b", 0

align 4
_start:
if_arch x86
	and rsp, -16
end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let p @ abi.s0, ev @ abi.s1, w @ abi.s2, jbuf @ abi.s3, doc @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			addr.near @p, toml_parser_buf
			addr.near @ev, toml_event_buf
			addr.near @w, json_writer_buf
			addr.near @jbuf, json_out_buf
			addr.near @doc, json_doc_buf

			// ================================================================
			// PART A: TOML v1.0 Streaming Pull Parser Tests
			// ================================================================
			a0 = p
			addr.near @a1, toml_v1_doc
			addr.near @a2, toml_v1_doc_end
			a2 -= a1
			invoke toml.init

			// 1. [[products]] -> TOML_ARRAY_TABLE
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_TABLE then
				a0 = 1
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.key_len]
			if t0 ~= 8 then
				a0 = 2
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.key_ptr]
			addr.near @a1, exp_products
			a2 = 8
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 3
				invoke fail_exit
			end

			// 2. nested = [[1, 2], ["a", "b"],]
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_BEGIN then
				a0 = 4
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_BEGIN then
				a0 = 5
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 6
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 1 then
				a0 = 7
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 8
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 2 then
				a0 = 9
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_END then
				a0 = 10
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_BEGIN then
				a0 = 11
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_STR then
				a0 = 12
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.val_ptr]
			t0 = mem8[a0]
			if t0 ~= 'a' then
				a0 = 13
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_STR then
				a0 = 14
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.val_ptr]
			t0 = mem8[a0]
			if t0 ~= 'b' then
				a0 = 15
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_END then
				a0 = 16
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_END then
				a0 = 17
				invoke fail_exit
			end

			// 3. empty_arr = []
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_BEGIN then
				a0 = 18
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_ARRAY_END then
				a0 = 19
				invoke fail_exit
			end

			// 4. pt = { x = 1, y = 2 }
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_INLINE_TABLE_BEGIN then
				a0 = 20
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 21
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 1 then
				a0 = 22
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 23
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 2 then
				a0 = 24
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_INLINE_TABLE_END then
				a0 = 25
				invoke fail_exit
			end

			// 5. empty_tbl = {}
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_INLINE_TABLE_BEGIN then
				a0 = 26
				invoke fail_exit
			end
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_INLINE_TABLE_END then
				a0 = 27
				invoke fail_exit
			end

			// 6. Floats: 3.14, 1e-5, inf, -inf, nan
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_FLOAT then
				a0 = 28
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, f64_pi_bits
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 29
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_FLOAT then
				a0 = 30
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, f64_1em5_bits
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 31
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_FLOAT then
				a0 = 32
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, f64_inf_bits
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 33
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_FLOAT then
				a0 = 34
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, f64_ninf_bits
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 35
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_FLOAT then
				a0 = 36
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, f64_nan_bits
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 37
				invoke fail_exit
			end

			// 7. Radix integers: 0xDEAD_BEEF, 0o755, 0b1010_0101
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 38
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			addr.near @a0, u64_deadbeef
			t1 = mem64[a0]
			if t0 ~= t1 then
				a0 = 39
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 40
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 493 then
				a0 = 41
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 42
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.int_val]
			if t0 ~= 165 then
				a0 = 43
				invoke fail_exit
			end

			// 8. Multiline basic & literal strings (leading newline trimmed)
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_STR then
				a0 = 44
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.val_len]
			if t0 ~= 11 then
				a0 = 45
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.val_ptr]
			addr.near @a1, exp_ml_basic
			a2 = 11
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 46
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_STR then
				a0 = 47
				invoke fail_exit
			end
			t0 = mem64[ev + toml.TomlEvent.val_len]
			if t0 ~= 9 then
				a0 = 48
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.val_ptr]
			addr.near @a1, exp_ml_lit
			a2 = 9
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 49
				invoke fail_exit
			end

			// 9. Quoted keys ("a.b", 'foo') & dotted key (a.b.c)
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 50
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.key_ptr]
			addr.near @a1, exp_qkey1
			a2 = 3
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 51
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 52
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.key_ptr]
			addr.near @a1, exp_qkey2
			a2 = 3
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 53
				invoke fail_exit
			end

			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_KV_INT then
				a0 = 54
				invoke fail_exit
			end
			a0 = mem64[ev + toml.TomlEvent.key_ptr]
			addr.near @a1, exp_dkey
			a2 = 5
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 55
				invoke fail_exit
			end

			// EOF
			a0 = p
			a1 = ev
			invoke toml.next
			if r0 ~= toml.TOML_EOF then
				a0 = 56
				invoke fail_exit
			end

			// 10. Unicode escapes in toml.unescape (\u00E9, \U0001F600, \b, \f)
			addr.near @a0, u_src
			addr.near @a1, u_src_end
			a1 -= a0
			a2 = jbuf
			a3 = 64
			invoke toml.unescape
			if r1 ~= 1 then
				a0 = 57
				invoke fail_exit
			end
			if r0 ~= 8 then
				a0 = 58
				invoke fail_exit
			end
			a0 = jbuf
			addr.near @a1, u_exp
			a2 = 8
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 59
				invoke fail_exit
			end

			// Surrogate \uD800 must fail
			addr.near @a0, u_bad_surr
			addr.near @a1, u_bad_surr_end
			a1 -= a0
			a2 = jbuf
			a3 = 64
			invoke toml.unescape
			if r1 ~= 0 then
				a0 = 60
				invoke fail_exit
			end

			// Negative TOML tests: unclosed array & trailing comma in inline table
			a0 = p
			addr.near @a1, toml_neg_arr
			addr.near @a2, toml_neg_arr_end
			a2 -= a1
			invoke toml.init
			a0 = p
			a1 = ev
			invoke toml.next // ARRAY_BEGIN
			a0 = p
			a1 = ev
			invoke toml.next // 1
			a0 = p
			a1 = ev
			invoke toml.next // 2
			a0 = p
			a1 = ev
			invoke toml.next // ERR
			t0 = toml.TOML_ERR
			if r0 ~= t0 then
				a0 = 61
				invoke fail_exit
			end

			a0 = p
			addr.near @a1, toml_neg_itbl
			addr.near @a2, toml_neg_itbl_end
			a2 -= a1
			invoke toml.init
			a0 = p
			a1 = ev
			invoke toml.next // INLINE_TABLE_BEGIN
			a0 = p
			a1 = ev
			invoke toml.next // a = 1
			a0 = p
			a1 = ev
			invoke toml.next // ERR on trailing comma
			t0 = toml.TOML_ERR
			if r0 ~= t0 then
				a0 = 62
				invoke fail_exit
			end

			// ================================================================
			// PART B: Structural JsonWriter (Compact + Indented + Round-Trip)
			// ================================================================
			// 1. Compact mode
			a0 = w
			a1 = jbuf
			a2 = 512
			invoke json.writer_init
			a0 = w
			invoke json.writer_object_begin
			a0 = w
			addr.near @a1, jk_a
			a2 = 1
			invoke json.writer_key
			a0 = w
			a1 = 1
			invoke json.writer_u64
			a0 = w
			addr.near @a1, jk_b
			a2 = 1
			invoke json.writer_key
			a0 = w
			invoke json.writer_array_begin
			a0 = w
			a1 = -5
			invoke json.writer_i64
			a0 = w
			addr.near @a1, jv_hi
			a2 = 2
			invoke json.writer_string
			a0 = w
			a1 = 1
			invoke json.writer_bool
			a0 = w
			invoke json.writer_null
			a0 = w
			invoke json.writer_array_end
			a0 = w
			addr.near @a1, jk_c
			a2 = 1
			invoke json.writer_key
			a0 = w
			invoke json.writer_object_begin
			a0 = w
			invoke json.writer_object_end
			a0 = w
			addr.near @a1, jk_empty
			a2 = 5
			invoke json.writer_key
			a0 = w
			invoke json.writer_array_begin
			a0 = w
			invoke json.writer_array_end
			a0 = w
			invoke json.writer_object_end
			if r0 ~= 1 then
				a0 = 70
				invoke fail_exit
			end

			addr.near @a1, exp_json_compact
			addr.near @a2, exp_json_compact_end
			a2 -= a1
			t0 = mem64[w + json.JsonWriter.len]
			if t0 ~= a2 then
				a0 = 71
				invoke fail_exit
			end
			a0 = jbuf
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 72
				invoke fail_exit
			end

			// Round-trip compact JSON through json.validate & json.parse
			a0 = jbuf
			a1 = mem64[w + json.JsonWriter.len]
			invoke json.validate
			if r0 ~= 1 then
				a0 = 73
				invoke fail_exit
			end
			a0 = jbuf
			a1 = mem64[w + json.JsonWriter.len]
			addr.near @a2, json_tok_buf
			a3 = 64
			a4 = doc
			invoke json.parse
			if r0 ~= 1 then
				a0 = 74
				invoke fail_exit
			end
			a0 = doc
			a1 = 0
			addr.near @a2, k_a_z
			invoke json.object_get
			if r0 <s 0 then
				a0 = 75
				invoke fail_exit
			end
			a1 = r0
			a0 = doc
			invoke json.as_i64
			if r0 ~= 1 then
				a0 = 76
				invoke fail_exit
			end
			if r1 ~= 1 then
				a0 = 77
				invoke fail_exit
			end

			// 2. Pretty indented mode (indent = 2)
			a0 = w
			a1 = jbuf
			a2 = 512
			invoke json.writer_init
			a0 = w
			a1 = 2
			invoke json.writer_set_indent
			a0 = w
			invoke json.writer_object_begin
			a0 = w
			addr.near @a1, jk_a
			a2 = 1
			invoke json.writer_key
			a0 = w
			a1 = 1
			invoke json.writer_u64
			a0 = w
			addr.near @a1, jk_b
			a2 = 1
			invoke json.writer_key
			a0 = w
			invoke json.writer_array_begin
			a0 = w
			a1 = -5
			invoke json.writer_i64
			a0 = w
			addr.near @a1, jv_hi
			a2 = 2
			invoke json.writer_string
			a0 = w
			invoke json.writer_array_end
			a0 = w
			addr.near @a1, jk_empty
			a2 = 5
			invoke json.writer_key
			a0 = w
			invoke json.writer_array_begin
			a0 = w
			invoke json.writer_array_end
			a0 = w
			invoke json.writer_object_end
			if r0 ~= 1 then
				a0 = 80
				invoke fail_exit
			end

			addr.near @a1, exp_json_pretty
			addr.near @a2, exp_json_pretty_end
			a2 -= a1
			t0 = mem64[w + json.JsonWriter.len]
			if t0 ~= a2 then
				a0 = 81
				invoke fail_exit
			end
			a0 = jbuf
			invoke mem_eq
			if r0 ~= 1 then
				a0 = 82
				invoke fail_exit
			end

			// Round-trip indented JSON through json.validate & json.parse
			a0 = jbuf
			a1 = mem64[w + json.JsonWriter.len]
			invoke json.validate
			if r0 ~= 1 then
				a0 = 83
				invoke fail_exit
			end
			a0 = jbuf
			a1 = mem64[w + json.JsonWriter.len]
			addr.near @a2, json_tok_buf
			a3 = 64
			a4 = doc
			invoke json.parse
			if r0 ~= 1 then
				a0 = 84
				invoke fail_exit
			end
			a0 = doc
			a1 = 0
			addr.near @a2, k_b_z
			invoke json.object_get
			if r0 <s 0 then
				a0 = 85
				invoke fail_exit
			end
			a1 = r0
			a0 = doc
			a2 = 0
			invoke json.array_get
			if r0 <s 0 then
				a0 = 86
				invoke fail_exit
			end
			a1 = r0
			a0 = doc
			invoke json.as_i64
			if r0 ~= 1 then
				a0 = 87
				invoke fail_exit
			end
			t0 = -5
			if r1 ~= t0 then
				a0 = 88
				invoke fail_exit
			end

			// 3. Negative structural writer test: closing at depth 0 fails & latches err
			a0 = w
			invoke json.writer_object_end
			if r0 ~= 0 then
				a0 = 89
				invoke fail_exit
			end
			t0:32 = mem32[w + json.JsonWriter.err]
			if t0 ~= 1 then
				a0 = 90
				invoke fail_exit
			end

			// All tests passed!
			a0 = 0
			invoke fail_exit
		end
	end

align 8
f64_pi_bits:   qword 0x40091eb851eb851f
f64_1em5_bits: qword 0x3ee4f8b588e368f1
f64_inf_bits:  qword 0x7ff0000000000000
f64_ninf_bits: qword 0xfff0000000000000
f64_nan_bits:  qword 0x7ff8000000000000
u64_deadbeef:  qword 0xdeadbeef

text_end:
align 4096
toml_parser_buf: fill 32, 0
toml_event_buf:  fill 56, 0
json_writer_buf: fill 32, 0
json_doc_buf:    fill 32, 0
json_tok_buf:    fill 1536, 0
json_out_buf:    fill 512, 0
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/test_x64"
"$SAPPHIRE" build --target aapcs64  "$TMP/driver.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime verification passed (exit 0)."

run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 runtime verification passed (exit 0)."

echo "=== ALL TOML v1.0 & STRUCTURAL JSONWRITER TESTS PASSED ==="
