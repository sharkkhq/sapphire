#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_writer.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

sapphire_zero_import "$SAP" std/ds/writer.hydro "$TMP"
sapphire_six_abi_check "$SAP" std/ds/writer.hydro --lint
sapphire_hydro_parity "$HYDRO" "$SAP" std/ds/writer.hydro std/ds/writer.hydro "$TMP"

cat > "$TMP/test.hydro" <<'EOF'
module_version 1, 0, 0

import "std/ds/writer.hydro" as writer
import "std/mem.hydro" as mem
import "std/str.hydro" as strings

region text
	function check_str(buf: *const u8, len: usize, expected: *const u8): bool
		local elen = strings.len(expected)
		if len ~= elen then return false end
		return mem.eq(buf, expected, elen)
	end

	function fill_canary(buf: *u8, n: usize, mark: u8)
		local i: usize = 0
		while i < n do
			buf[i] = mark
			i += 1
		end
	end

	function check_canary(buf: *const u8, start: usize, stop: usize, mark: u8): bool
		local i = start
		while i < stop do
			if buf[i] ~= mark then return false end
			i += 1
		end
		return true
	end

	function emit_sample(w: *writer.Writer)
		local raw: [3]u8
		raw[0] = 65
		raw[1] = 0
		raw[2] = 66
		writer.text(w, "hi:")
		writer.put_byte(w, 32)
		writer.append(w, &raw[0], 3)
		writer.put_byte(w, 44)
		writer.unsigned(w, 0)
		writer.put_byte(w, 44)
		writer.unsigned(w, ~(0 as u64))
		writer.put_byte(w, 44)
		writer.number(w, 0)
		writer.put_byte(w, 44)
		writer.number(w, 9223372036854775807)
		writer.put_byte(w, 44)
		writer.number(w, (0 - 9223372036854775807) - 1)
		writer.put_byte(w, 44)
		writer.hex(w, 0x12ab34, 6, false)
		writer.put_byte(w, 44)
		writer.hex(w, 0x12ab3480, 8, true)
	end

	export function run_all(): u32
		local w: writer.Writer
		local buf: [256]u8

		// 1. Nil writer safety & INVALID status.
		writer.init(nil, nil, 0)
		writer.put_byte(nil, 65)
		writer.append(nil, &buf[0], 4)
		writer.text(nil, "abc")
		writer.unsigned(nil, 123)
		writer.number(nil, -123)
		writer.hex(nil, 0x1a, 4, true)
		local n, st = writer.status(nil)
		if n ~= 0 or st ~= writer.INVALID then return 1 end

		// 2. Sizing pass (output == nil, with both 0 and non-zero capacity).
		writer.init(&w, nil, 0)
		emit_sample(&w)
		local needed, st2 = writer.status(&w)
		if st2 ~= writer.OK or needed == 0 or needed > 256 then return 2 end

		writer.init(&w, nil, 4)
		emit_sample(&w)
		local needed2, st3 = writer.status(&w)
		if st3 ~= writer.OK or needed2 ~= needed then return 3 end

		// 3. Exact-fit write & byte verification (including embedded NUL).
		fill_canary(&buf[0], 256, 0xA5)
		writer.init(&w, &buf[0], needed)
		emit_sample(&w)
		local written, st4 = writer.status(&w)
		if st4 ~= writer.OK or written ~= needed then return 4 end
		if not check_canary(&buf[0], needed, 256, 0xA5) then return 5 end
		// Check embedded NUL at offset 5 ("hi: A\0B,...")
		if buf[0] ~= 104 or buf[1] ~= 105 or buf[2] ~= 58 or buf[3] ~= 32 or buf[4] ~= 65 or buf[5] ~= 0 or buf[6] ~= 66 then
			return 6
		end
		local tail = ",0,18446744073709551615,0,9223372036854775807,-9223372036854775808,12ab34,12AB3480"
		if not check_str(&buf[7], needed - 7, tail) then return 7 end

		// 4. Truncation & exact prefix across every capacity 0..needed-1.
		local short_buf: [256]u8
		local cap: usize = 0
		while cap < needed do
			fill_canary(&short_buf[0], 256, 0x5A)
			writer.init(&w, &short_buf[0], cap)
			emit_sample(&w)
			local req, st_short = writer.status(&w)
			if st_short ~= writer.NO_SPACE or req ~= needed then return 8 end
			if cap > 0 and not mem.eq(&short_buf[0], &buf[0], cap) then return 9 end
			if not check_canary(&short_buf[0], cap, 256, 0x5A) then return 10 end
			cap += 1
		end

		// 5. Zero-capacity non-nil buffer with 0 bytes written is OK; 1 byte is NO_SPACE.
		fill_canary(&short_buf[0], 16, 0xCC)
		writer.init(&w, &short_buf[0], 0)
		writer.append(&w, nil, 0)
		writer.text(&w, "")
		local zlen, zst = writer.status(&w)
		if zlen ~= 0 or zst ~= writer.OK then return 11 end
		writer.put_byte(&w, 88)
		local zlen2, zst2 = writer.status(&w)
		if zlen2 ~= 1 or zst2 ~= writer.NO_SPACE or short_buf[0] ~= 0xCC then return 12 end

		// 6. Hex edge cases: minimal width, fixed padding, >16 padding, no truncation, case.
		writer.init(&w, &buf[0], 256)
		writer.hex(&w, 0, 0, false)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0, 6, false)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0x010203, 6, false)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0x123456, 4, false)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0xdeadbeefcafebabe, 0, false)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0xdeadbeefcafebabe, 16, true)
		writer.put_byte(&w, 44)
		writer.hex(&w, 0x1a, 20, false)
		local hlen, hst = writer.status(&w)
		if hst ~= writer.OK then return 13 end
		if not check_str(&buf[0], hlen, "0,000000,010203,123456,deadbeefcafebabe,DEADBEEFCAFEBABE,0000000000000000001a") then
			return 14
		end

		// 7. Hex >16 padding straddling capacity boundary (both inside extra zeros and inside digits).
		fill_canary(&short_buf[0], 32, 0xEE)
		writer.init(&w, &short_buf[0], 3)
		writer.hex(&w, 0x1a, 20, true)
		local hreq0, hshort0 = writer.status(&w)
		if hshort0 ~= writer.NO_SPACE or hreq0 ~= 20 then return 15 end
		if not check_str(&short_buf[0], 3, "000") then return 16 end
		if not check_canary(&short_buf[0], 3, 32, 0xEE) then return 17 end

		fill_canary(&short_buf[0], 32, 0xEE)
		writer.init(&w, &short_buf[0], 19)
		writer.hex(&w, 0x1a, 20, true)
		local hreq, hshort = writer.status(&w)
		if hshort ~= writer.NO_SPACE or hreq ~= 20 then return 30 end
		if not check_str(&short_buf[0], 19, "0000000000000000001") then return 31 end
		if not check_canary(&short_buf[0], 19, 32, 0xEE) then return 32 end

		// 8. Signed/unsigned boundary edge cases.
		writer.init(&w, &buf[0], 256)
		writer.number(&w, -1)
		writer.put_byte(&w, 44)
		writer.number(&w, 1)
		writer.put_byte(&w, 44)
		writer.number(&w, -42)
		writer.put_byte(&w, 44)
		writer.unsigned(&w, 10)
		local nlen, nst = writer.status(&w)
		if nst ~= writer.OK or not check_str(&buf[0], nlen, "-1,1,-42,10") then return 18 end

		// 9. Counter overflow detection & stickiness.
		local max_len: usize = ~(0 as usize)
		writer.init(&w, nil, 0)
		w.length = max_len - 2
		writer.append(&w, "ab", 2)
		local olen, ost = writer.status(&w)
		if ost ~= writer.OK or olen ~= max_len then return 19 end
		writer.put_byte(&w, 99)
		local olen2, ost2 = writer.status(&w)
		if ost2 ~= writer.OVERFLOW or olen2 ~= 0 then return 20 end
		// Sticky after overflow.
		writer.put_byte(&w, 100)
		local olen3, ost3 = writer.status(&w)
		if ost3 ~= writer.OVERFLOW or olen3 ~= 0 then return 21 end

		// Overflow via append, text, number, hex.
		writer.init(&w, nil, 0)
		w.length = max_len - 2
		writer.append(&w, "abc", 3)
		local _, ost4 = writer.status(&w)
		if ost4 ~= writer.OVERFLOW then return 22 end

		writer.init(&w, nil, 0)
		w.length = max_len - 2
		writer.text(&w, "abc")
		local _, ost5 = writer.status(&w)
		if ost5 ~= writer.OVERFLOW then return 23 end

		writer.init(&w, nil, 0)
		w.length = max_len - 3
		writer.number(&w, -1234)
		local _, ost6 = writer.status(&w)
		if ost6 ~= writer.OVERFLOW then return 24 end

		writer.init(&w, nil, 0)
		w.length = max_len - 3
		writer.hex(&w, 0x1a, 20, false)
		local _, ost7 = writer.status(&w)
		if ost7 ~= writer.OVERFLOW then return 25 end

		// 10. Invalid pointer arguments are sticky, and init() cleanly resets state.
		writer.init(&w, &buf[0], 16)
		writer.append(&w, nil, 5)
		local ilen, ist = writer.status(&w)
		if ilen ~= 0 or ist ~= writer.INVALID then return 26 end
		writer.text(&w, "ok")
		local ilen2, ist2 = writer.status(&w)
		if ilen2 ~= 0 or ist2 ~= writer.INVALID then return 27 end

		writer.init(&w, &buf[0], 16)
		writer.text(&w, nil)
		local ilen3, ist3 = writer.status(&w)
		if ilen3 ~= 0 or ist3 ~= writer.INVALID then return 28 end

		// Reuse after invalid/overflow resets cleanly.
		writer.init(&w, &buf[0], 16)
		writer.text(&w, "reset")
		local rlen, rst = writer.status(&w)
		if rst ~= writer.OK or not check_str(&buf[0], rlen, "reset") then return 29 end

		// 11. Explicit null/count-only put_byte (output == nil, capacity 0 and non-zero).
		writer.init(&w, nil, 0)
		writer.put_byte(&w, 65)
		writer.put_byte(&w, 66)
		local n0, st_n0 = writer.status(&w)
		if st_n0 ~= writer.OK or n0 ~= 2 or w.capacity ~= 0 then return 33 end

		writer.init(&w, nil, 1024)
		writer.put_byte(&w, 67)
		writer.put_byte(&w, 68)
		writer.put_byte(&w, 69)
		local n1, st_n1 = writer.status(&w)
		if st_n1 ~= writer.OK or n1 ~= 3 or w.capacity ~= 0 then return 34 end

		// 12. put_byte exact capacity, full buffer, truncation prefix & canary preservation.
		fill_canary(&short_buf[0], 32, 0xDD)
		writer.init(&w, &short_buf[0], 4)
		writer.put_byte(&w, 65)
		writer.put_byte(&w, 66)
		writer.put_byte(&w, 67)
		writer.put_byte(&w, 68)
		local flen, fst = writer.status(&w)
		if fst ~= writer.OK or flen ~= 4 then return 35 end
		if not check_str(&short_buf[0], 4, "ABCD") then return 36 end
		if not check_canary(&short_buf[0], 4, 32, 0xDD) then return 37 end
		writer.put_byte(&w, 69)
		writer.put_byte(&w, 70)
		local tlen, tst = writer.status(&w)
		if tst ~= writer.NO_SPACE or tlen ~= 6 then return 38 end
		if not check_str(&short_buf[0], 4, "ABCD") then return 39 end
		if not check_canary(&short_buf[0], 4, 32, 0xDD) then return 40 end

		// 13. usize.max overflow edge case with non-nil buffer: no wrap, no OOB write.
		fill_canary(&short_buf[0], 16, 0x7E)
		writer.init(&w, &short_buf[0], 16)
		w.length = max_len - 1
		writer.put_byte(&w, 0x41)
		if w.overflow or w.length ~= max_len then return 41 end
		if not check_canary(&short_buf[0], 0, 16, 0x7E) then return 42 end
		writer.put_byte(&w, 0x42)
		if not w.overflow or w.length ~= max_len then return 43 end
		local ovlen, ovst = writer.status(&w)
		if ovst ~= writer.OVERFLOW or ovlen ~= 0 then return 44 end
		if not check_canary(&short_buf[0], 0, 16, 0x7E) then return 45 end

		return 0
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/test.hydro" -o "$TMP/test.asm"

cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/ds/writer.hydro" as writer
import "std/mem.hydro" as mem
import "std/str.hydro" as strings
import "std/fmt.hydro" as fmt
import "./test.asm" as test
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		frame save abi.lr, align 16
			invoke test.run_all
		end
		ret
	end
emit writer.text
emit mem.text
emit strings.text
emit fmt.text
emit test.text
emit test.rodata
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --prune --opt safe "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done

run_x64 "$TMP/sysv_x64"
run_a64 "$TMP/aapcs64"

# Dual-spelling writer.put_byte 6-ABI codegen, contract & disassembly check:
#   - direct: w.output[w.length] = value
#   - local:  local output = w.output; output[w.length] = value
# Enforce stack_max == 0 && spills == 0 on all 6 ABIs by default (Milestone 3 gate).
WRITER_STRICT_ZERO_SPILL="${WRITER_STRICT_ZERO_SPILL:-1}"

cat > "$TMP/pb_direct.hydro" <<'EOF'
module_version 1, 0, 0
export struct Writer
	output: *u8
	capacity: usize
	length: usize
	overflow: bool
	invalid: bool
end
region text
	export function put_byte(w: *Writer, value: u8)
		stack_max 0
		spills 0
		calls none
		if w == nil or w.overflow or w.invalid then return end
		local max_len: usize = ~(0 as usize)
		if w.length == max_len then
			w.overflow = true
			return
		end
		if w.output ~= nil and w.length < w.capacity then
			w.output[w.length] = value
		end
		w.length += 1
	end
end
EOF

cat > "$TMP/pb_local.hydro" <<'EOF'
module_version 1, 0, 0
export struct Writer
	output: *u8
	capacity: usize
	length: usize
	overflow: bool
	invalid: bool
end
region text
	export function put_byte(w: *Writer, value: u8)
		stack_max 0
		spills 0
		calls none
		if w == nil or w.overflow or w.invalid then return end
		local max_len: usize = ~(0 as usize)
		if w.length == max_len then
			w.overflow = true
			return
		end
		if w.output ~= nil and w.length < w.capacity then
			local output = w.output
			output[w.length] = value
		end
		w.length += 1
	end
end
EOF

for kind in direct local; do
	"$HYDRO" compile --reproducible "$TMP/pb_${kind}.hydro" -o "$TMP/pb_${kind}.asm"
	sapphire_six_abi_check "$SAP" "$TMP/pb_${kind}.asm"
	# Count stack spill slots in generated Hydro assembly (locals(...) or frame.e*)
	spills="$(grep -c 'frame\.e[0-9]' "$TMP/pb_${kind}.asm" || true)"
	calls="$(grep -cE '^[[:space:]]*(invoke|tail_invoke|invoke_ind|call|bl)[[:space:]]' "$TMP/pb_${kind}.asm" || true)"
	stack_max="$(awk '/^[[:space:]]*contract put_byte/{in_c=1} in_c && /stack_max/{print $2; exit}' "$TMP/pb_${kind}.asm")"
	if [ -z "$stack_max" ]; then
		echo "FAIL: writer.put_byte ($kind) missing stack_max in contract put_byte" >&2
		exit 1
	fi
	if [ "$calls" -ne 0 ]; then
		echo "FAIL: writer.put_byte ($kind) emitted $calls call(s), expected 0" >&2
		exit 1
	fi
	if [ "$WRITER_STRICT_ZERO_SPILL" = "1" ] && { [ "$stack_max" -ne 0 ] || [ "$spills" -ne 0 ]; }; then
		echo "FAIL: writer.put_byte ($kind) strict gate failed: stack_max=$stack_max spills=$spills" >&2
		exit 1
	fi
	cat > "$TMP/pb_${kind}_emit.asm" <<EOF
import "$TMP/pb_${kind}.asm" as pb
emit pb.text
EOF
	for abi in $SIX_ABI_LIST; do
		bin="$TMP/pb_${kind}_${abi}.bin"
		"$SAP" build --target "$abi" --opt safe "$TMP/pb_${kind}_emit.asm" -o "$bin"
		sz="$(wc -c < "$bin")"
		if [ "$sz" -eq 0 ]; then
			echo "FAIL: empty binary for writer.put_byte ($kind, $abi)" >&2
			exit 1
		fi
		# Verify disassembly has zero call/bl/blr instructions
		if ! dis="$("$SAP" inspect disasm --target "$abi" "$bin")"; then
			echo "FAIL: disassembly failed for writer.put_byte ($kind, $abi)" >&2
			exit 1
		fi
		if [ -z "$dis" ]; then
			echo "FAIL: empty disassembly for writer.put_byte ($kind, $abi)" >&2
			exit 1
		fi
		if printf '%s\n' "$dis" | grep -qE '^[0-9a-f]+:[[:space:]]+(call|bl|blr)\b'; then
			echo "FAIL: disassembly of writer.put_byte ($kind, $abi) contains a call instruction" >&2
			printf '%s\n' "$dis" >&2
			exit 1
		fi
		echo "  put_byte[$kind/$abi]: bytes=$sz stack_max=$stack_max spills=$spills calls=0"
	done

	# Direct .hydro lowering path: 0 stack bytes, 0 spills, 0 calls across all 6 ABIs
	cat > "$TMP/pb_${kind}_direct_emit.asm" <<EOF
import "$TMP/pb_${kind}.hydro" as pb
emit pb.text
EOF
	for abi in $SIX_ABI_LIST; do
		cost_json="$("$SAP" inspect cost put_byte --target "$abi" --json "$TMP/pb_${kind}_direct_emit.asm")"
		python3 - "$cost_json" "$kind" "$abi" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
kind, abi = sys.argv[2], sys.argv[3]
rows = [r for r in data.get("routines", []) if r.get("symbol") == "put_byte"]
if not rows:
    sys.exit(f"FAIL: direct put_byte ({kind}/{abi}) missing from inspect cost JSON: {data}")
r = rows[0]
assert r["code_bytes"] > 0, f"empty code_bytes for direct put_byte ({kind}/{abi}): {r}"
assert r["stack_peak"] == 0, f"non-zero stack_peak for direct put_byte ({kind}/{abi}): {r}"
assert r["spills"] == 0, f"non-zero spills for direct put_byte ({kind}/{abi}): {r}"
assert r["calls"] == 0, f"non-zero calls for direct put_byte ({kind}/{abi}): {r}"
assert r["budget"] == "proven", f"budget not proven for direct put_byte ({kind}/{abi}): {r}"
assert r["abi_status"] == "proven", f"abi_status not proven for direct put_byte ({kind}/{abi}): {r}"
PY
		dbin="$TMP/pb_${kind}_direct_${abi}.bin"
		"$SAP" build --target "$abi" --opt safe --no-cache "$TMP/pb_${kind}_direct_emit.asm" -o "$dbin"
		dsz="$(wc -c < "$dbin")"
		if [ "$dsz" -eq 0 ]; then
			echo "FAIL: empty direct binary for writer.put_byte ($kind, $abi)" >&2
			exit 1
		fi
		ddis="$("$SAP" inspect disasm --target "$abi" "$dbin")"
		if [ -z "$ddis" ]; then
			echo "FAIL: empty direct disassembly for writer.put_byte ($kind, $abi)" >&2
			exit 1
		fi
		if printf '%s\n' "$ddis" | grep -qE '^[0-9a-f]+:[[:space:]]+(call|bl|blr)\b'; then
			echo "FAIL: direct disassembly of writer.put_byte ($kind, $abi) contains a call" >&2
			printf '%s\n' "$ddis" >&2
			exit 1
		fi
		echo "  put_byte[direct-hydro/$kind/$abi]: bytes=$dsz stack_peak=0 spills=0 calls=0"
	done
done

# Runtime check of both direct .hydro put_byte spellings (x64 + a64)
cat > "$TMP/pb_direct_rt.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/pb_direct.hydro" as pbd
import "$TMP/pb_local.hydro" as pbl
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let pw @ abi.s0, pb @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(w: u8[32], buf: u8[8]), align 16
			addr_stack @pw, frame.w
			addr_stack @pb, frame.buf
			// Init writer (output=pb, capacity=2, length=0, overflow=0, invalid=0)
			mem64[pw] = pb
			t0 = 2
			mem64[pw + 8] = t0
			t0 = 0
			mem64[pw + 16] = t0
			mem64[pw + 24] = t0
			a0 = pw
			a1 = 65
			invoke pbd.put_byte
			a0 = pw
			a1 = 66
			invoke pbl.put_byte
			a0 = pw
			a1 = 67
			invoke pbd.put_byte
			t0:32 = mem8[pb]
			if t0:32 ~= 65 then
				r0 = 1
				goto .done
			end
			t0:32 = mem8[pb + 1]
			if t0:32 ~= 66 then
				r0 = 2
				goto .done
			end
			t0 = mem64[pw + 16]
			if t0 ~= 3 then
				r0 = 3
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end
emit pbd.text
emit pbl.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --opt safe --no-cache "$TMP/pb_direct_rt.asm" -o "$TMP/pb_direct_rt_$target"
	chmod +x "$TMP/pb_direct_rt_$target"
done
run_x64 "$TMP/pb_direct_rt_sysv_x64"
run_a64 "$TMP/pb_direct_rt_aapcs64"

echo "PASS: tests/test_std_writer.sh (6-ABI check, 0-byte import, dual-spelling put_byte asm+direct-hydro, x64 + a64 runtime)"
