#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAP="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_arena.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# 1. 0-byte import check across all 6 ABIs
sapphire_zero_import "$SAP" std/alloc/arena.hydro "$TMP"

# 2. 6-ABI contract & lint proof
sapphire_six_abi_check "$SAP" std/alloc/arena.hydro --lint

# 3. Runtime verification (sysv_x64 native + aapcs64 via qemu-aarch64 if available)
cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/types.asm" as types
import "std/alloc/arena.hydro" as arena

pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)

// expect_alloc_fail(a, size, align) -> 1 if both alloc and alloc_zeroed fail without mutating cur/remaining
expect_alloc_fail:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let pa @ abi.s0, sz @ abi.s1, aln @ abi.s2, cur0 @ abi.s3, rem0 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			pa = a0
			sz = a1
			aln = a2
			cur0 = mem64[pa + types.Arena.cur]
			a0 = pa
			invoke arena.remaining
			rem0 = r0

			// Test arena.alloc
			a0 = pa
			a1 = sz
			a2 = aln
			invoke arena.alloc
			if r1 ~= 0 then
				r0 = 0
				goto .eaf_done
			end
			if r0 ~= 0 then
				r0 = 0
				goto .eaf_done
			end
			t0 = mem64[pa + types.Arena.cur]
			if t0 ~= cur0 then
				r0 = 0
				goto .eaf_done
			end
			a0 = pa
			invoke arena.remaining
			if r0 ~= rem0 then
				r0 = 0
				goto .eaf_done
			end

			// Test arena.alloc_zeroed
			a0 = pa
			a1 = sz
			a2 = aln
			invoke arena.alloc_zeroed
			if r0 ~= 0 then
				r0 = 0
				goto .eaf_done
			end
			t0 = mem64[pa + types.Arena.cur]
			if t0 ~= cur0 then
				r0 = 0
				goto .eaf_done
			end
			a0 = pa
			invoke arena.remaining
			if r0 ~= rem0 then
				r0 = 0
				goto .eaf_done
			end

			r0 = 1
			.eaf_done:
		end
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let pa @ abi.s0, pb @ abi.s1, sv @ abi.s2, i @ abi.s3, tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ar: u8[24], hi: u8[24], backing: u8[1024]), align 16
			addr_stack @pa, frame.ar
			addr_stack @pb, frame.backing

			// 1. Init & initial invariants
			a0 = pa
			a1 = pb
			a2 = 1024
			invoke arena.init
			a0 = pa
			invoke arena.remaining
			if r0 ~= 1024 then
				r0 = 1
				goto .done
			end
			a0 = pa
			invoke arena.mark
			if r0 ~= 0 then
				r0 = 2
				goto .done
			end

			// 2. Power-of-two alignments: 1, 2, 4, 8, 16, 64, 128
			a0 = pa
			a1 = 1
			a2 = 1
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 3
				goto .done
			end
			if r0 ~= pb then
				r0 = 4
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 2
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 5
				goto .done
			end
			t0 = r0
			t0 &= 1
			if t0 ~= 0 then
				r0 = 5
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 4
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 6
				goto .done
			end
			t0 = r0
			t0 &= 3
			if t0 ~= 0 then
				r0 = 6
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 8
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 7
				goto .done
			end
			t0 = r0
			t0 &= 7
			if t0 ~= 0 then
				r0 = 7
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 16
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 8
				goto .done
			end
			t0 = r0
			t0 &= 15
			if t0 ~= 0 then
				r0 = 8
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 64
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 9
				goto .done
			end
			t0 = r0
			t0 &= 63
			if t0 ~= 0 then
				r0 = 9
				goto .done
			end

			a0 = pa
			a1 = 1
			a2 = 128
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 10
				goto .done
			end
			t0 = r0
			t0 &= 127
			if t0 ~= 0 then
				r0 = 10
				goto .done
			end

			// 3. Non-power-of-two alignments (0, 3, 6, 24) rejected without mutation
			a0 = pa
			a1 = 16
			a2 = 0
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 11
				goto .done
			end
			a0 = pa
			a1 = 16
			a2 = 3
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 12
				goto .done
			end
			a0 = pa
			a1 = 16
			a2 = 6
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 13
				goto .done
			end
			a0 = pa
			a1 = 16
			a2 = 24
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 14
				goto .done
			end
			a0 = pa
			a1 = 0
			a2 = 0
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 15
				goto .done
			end
			a0 = pa
			a1 = 0
			a2 = 3
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 16
				goto .done
			end

			// 4. Overflow: size=usize.max, size=usize.max-7, cur+size wrap, alignment-rounding overflow
			a0 = pa
			a1 = -1
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 17
				goto .done
			end
			a0 = pa
			a1 = -1
			a2 = 16
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 18
				goto .done
			end
			a0 = pa
			a1 = -8
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 19
				goto .done
			end
			a0 = pa
			a1 = -8
			a2 = 8
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 20
				goto .done
			end
			// cur + size wrap past 0 into small address < endp
			t0 = -1
			t1 = mem64[pa + types.Arena.cur]
			t0 -= t1
			t0 += 16
			a0 = pa
			a1 = t0
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 21
				goto .done
			end

			// Synthetic high-address arena: alignment-rounding overflow (cur + (align-1) wraps!)
			addr_stack @tmp, frame.hi
			t0 = -16
			mem64[tmp + types.Arena.base] = t0
			t0 = -4
			mem64[tmp + types.Arena.cur] = t0
			t0 = -1
			mem64[tmp + types.Arena.endp] = t0
			a0 = tmp
			a1 = 1
			a2 = 16
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 22
				goto .done
			end
			a0 = tmp
			a1 = 0
			a2 = 16
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 23
				goto .done
			end
			a0 = tmp
			a1 = 8
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 24
				goto .done
			end
			t0 = mem64[tmp + types.Arena.cur]
			t1 = -4
			if t0 ~= t1 then
				r0 = 25
				goto .done
			end

			// 5. Exact-end allocation, remaining == 0, subsequent non-zero fail, zero-size alloc
			a0 = pa
			invoke arena.reset
			a0 = pa
			invoke arena.remaining
			if r0 ~= 1024 then
				r0 = 26
				goto .done
			end
			a0 = pa
			a1 = 1024
			a2 = 1
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 27
				goto .done
			end
			a0 = pa
			invoke arena.remaining
			if r0 ~= 0 then
				r0 = 28
				goto .done
			end
			a0 = pa
			invoke arena.mark
			if r0 ~= 1024 then
				r0 = 28
				goto .done
			end
			a0 = pa
			a1 = 1
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 29
				goto .done
			end
			// Zero-size alloc at exact end with align=1 succeeds with cur unchanged
			sv = mem64[pa + types.Arena.cur]
			a0 = pa
			a1 = 0
			a2 = 1
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 30
				goto .done
			end
			if r0 ~= sv then
				r0 = 30
				goto .done
			end
			t0 = mem64[pa + types.Arena.cur]
			if t0 ~= sv then
				r0 = 30
				goto .done
			end

			// 6. mark / rewind / reset / alloc_zeroed (dirty memory before rewind, verify zeroed)
			a0 = pa
			invoke arena.reset
			a0 = pa
			a1 = 32
			a2 = 8
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 31
				goto .done
			end
			a0 = pa
			invoke arena.mark
			sv = r0
			if sv <u 32 then
				r0 = 32
				goto .done
			end

			// Rewind with out-of-range mark (> used) must be a no-op
			tmp = mem64[pa + types.Arena.cur]
			a0 = pa
			a1 = sv
			a1 += 1
			invoke arena.rewind
			t0 = mem64[pa + types.Arena.cur]
			if t0 ~= tmp then
				r0 = 33
				goto .done
			end

			// Allocate 91 bytes (8-byte loop + 1-byte tail), dirty with 0xA5, rewind, re-alloc zeroed
			a0 = pa
			a1 = 91
			a2 = 16
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 34
				goto .done
			end
			tmp = r0
			i = 0
			t0 = 0xA5
			while i <u 91 do
				mem8[tmp + i] = t0:32
				i += 1
			end
			a0 = pa
			a1 = sv
			invoke arena.rewind
			a0 = pa
			invoke arena.mark
			if r0 ~= sv then
				r0 = 35
				goto .done
			end

			a0 = pa
			a1 = 91
			a2 = 16
			invoke arena.alloc_zeroed
			if r0 == 0 then
				r0 = 36
				goto .done
			end
			t0 = r0
			t0 &= 15
			if t0 ~= 0 then
				r0 = 36
				goto .done
			end
			if r0 ~= tmp then
				r0 = 37
				goto .done
			end
			i = 0
			while i <u 91 do
				t0:32 = mem8[tmp + i]
				if t0:32 ~= 0 then
					r0 = 38
					goto .done
				end
				i += 1
			end

			// Out-of-space alloc fails without mutating cur
			a0 = pa
			invoke arena.remaining
			a1 = r0
			a1 += 1
			a0 = pa
			a2 = 1
			invoke expect_alloc_fail
			if r0 == 0 then
				r0 = 39
				goto .done
			end

			// Reset returns full capacity
			a0 = pa
			invoke arena.reset
			a0 = pa
			invoke arena.remaining
			if r0 ~= 1024 then
				r0 = 40
				goto .done
			end
			a0 = pa
			invoke arena.mark
			if r0 ~= 0 then
				r0 = 40
				goto .done
			end

			r0 = 0
			.done:
		end
		ret
	end

emit arena.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

"$SAP" build --target sysv_x64 --prune --opt safe "$TMP/main.asm" -o "$TMP/sysv_x64"
chmod +x "$TMP/sysv_x64"
run_x64 "$TMP/sysv_x64"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 --prune --opt safe "$TMP/main.asm" -o "$TMP/aapcs64"
	chmod +x "$TMP/aapcs64"
	run_a64 "$TMP/aapcs64"
fi

# 4. Direct .hydro path: arena.alloc must achieve 0 stack bytes, 0 spills, 0 calls across all 6 ABIs
cat > "$TMP/arena_direct_emit.asm" <<'EOF'
import "std/alloc/arena.hydro" as arena
emit arena.text
EOF

for abi in $SIX_ABI_LIST; do
	cost_json="$("$SAP" inspect cost alloc --target "$abi" --json "$TMP/arena_direct_emit.asm")"
	python3 - "$cost_json" "$abi" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
abi = sys.argv[2]
rows = [r for r in data.get("routines", []) if r.get("symbol") == "alloc"]
if not rows:
    sys.exit(f"FAIL: direct arena.alloc ({abi}) missing from inspect cost JSON: {data}")
r = rows[0]
assert r["code_bytes"] > 0, f"empty code_bytes for direct arena.alloc ({abi}): {r}"
assert r["stack_peak"] == 0, f"non-zero stack_peak for direct arena.alloc ({abi}): {r}"
assert r["spills"] == 0, f"non-zero spills for direct arena.alloc ({abi}): {r}"
assert r["calls"] == 0, f"non-zero calls for direct arena.alloc ({abi}): {r}"
assert r["budget"] == "proven", f"budget not proven for direct arena.alloc ({abi}): {r}"
assert r["abi_status"] == "proven", f"abi_status not proven for direct arena.alloc ({abi}): {r}"
PY
	dbin="$TMP/arena_direct_${abi}.bin"
	"$SAP" build --target "$abi" --opt safe --no-cache "$TMP/arena_direct_emit.asm" -o "$dbin"
	dsz="$(wc -c < "$dbin")"
	if [ "$dsz" -eq 0 ]; then
		echo "FAIL: empty direct binary for arena ($abi)" >&2
		exit 1
	fi
	ddis="$("$SAP" inspect disasm --target "$abi" "$dbin")"
	if [ -z "$ddis" ]; then
		echo "FAIL: empty direct disassembly for arena ($abi)" >&2
		exit 1
	fi
	if printf '%s\n' "$ddis" | grep -qE '^[0-9a-f]+:[[:space:]]+(call|bl|blr)\b'; then
		echo "FAIL: direct disassembly of arena ($abi) contains a call instruction" >&2
		printf '%s\n' "$ddis" >&2
		exit 1
	fi
	echo "  arena.alloc[direct-hydro/$abi]: bytes=$dsz stack_peak=0 spills=0 calls=0"
done

# 5. Direct .hydro runtime verification (sysv_x64 + aapcs64 via QEMU if available)
sed 's|import "std/alloc/arena.hydro" as arena|import "std/alloc/arena.hydro" as arena|' "$TMP/main.asm" > "$TMP/main_direct.asm"
"$SAP" build --target sysv_x64 --prune --opt safe --no-cache "$TMP/main_direct.asm" -o "$TMP/sysv_x64_direct"
chmod +x "$TMP/sysv_x64_direct"
run_x64 "$TMP/sysv_x64_direct"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 --prune --opt safe --no-cache "$TMP/main_direct.asm" -o "$TMP/aapcs64_direct"
	chmod +x "$TMP/aapcs64_direct"
	run_a64 "$TMP/aapcs64_direct"
	echo "PASS: tests/test_std_arena.sh (6-ABI check, 0-byte import, direct-hydro 6-ABI 0-stack/0-spill/0-call, x64 + a64 runtime)"
else
	echo "PASS: tests/test_std_arena.sh (6-ABI check, 0-byte import, direct-hydro 6-ABI 0-stack/0-spill/0-call, x64 runtime; qemu-aarch64 unavailable)"
fi
