#!/usr/bin/env bash
# tests/test_std_vec_outbuf.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding L1 Vec & OutBuf Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP=$(mktemp -d /tmp/opencode/test_std_vec_outbuf.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_vec_outbuf.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Check (aapcs64 + sysv_x64) ==="
for mod in std/ds/vec.hydro std/ds/outbuf.hydro; do
	if grep -qE 'std/os/' "$mod"; then
		echo "FAIL: $mod must not import std/os/* (Layer 1 freestanding)"
		exit 1
	fi
	if grep -qE '^\s*region\s+(data|bss)\b' "$mod"; then
		echo "FAIL: $mod must have zero mutable globals"
		exit 1
	fi
	if ! grep -qE '^module_version 1, 0, 0$' "$mod"; then
		echo "FAIL: $mod must declare module_version 1, 0, 0"
		exit 1
	fi
done

cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/vec.hydro" as vec
import "std/ds/outbuf.hydro" as ob
EOF

for tgt in aapcs64 sysv_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding checks passed on aapcs64 & sysv_x64"

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Verification ==="
for mod in std/ds/vec.hydro std/ds/outbuf.hydro; do
	"$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$mod" >/dev/null
	echo "PASS: 6-ABI pin-safe check passed for $mod"
done

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 + aapcs64) ==="
cat > "$TMP/driver.hydro" <<'EOF'
module_version 1, 0, 0

import "std/alloc/seg.hydro" as seg
import "std/ds/vec.hydro" as vec
import "std/ds/outbuf.hydro" as ob
import "std/mem.hydro" as smem

region text

export function run_tests(): i64
	local pool: [16384]u8
	local al: seg.SegAlloc
	if not seg.seg_init(&al, &pool[0], 16384, 0 as *const seg.SegHooks) then
		return 10
	end

	// 1. Vec: push_u32, growth, get_u32, set_u32, pop_u32, truncate, overflow rejection
	local v: vec.Vec
	vec.init(&v, &al)
	local i: u32 = 0
	while i < 64 do
		if not vec.push_u32(&v, i * 3 + 7) then
			return 11
		end
		i = i + 1
	end
	if vec.len(&v) ~= 256 then
		return 12
	end
	local x0, ok0 = vec.get_u32(&v, 0)
	local x63, ok63 = vec.get_u32(&v, 63)
	if (not ok0) or (x0 ~= 7) or (not ok63) or (x63 ~= 196) then
		return 13
	end
	local _, bad_oob = vec.get_u32(&v, 64)
	if bad_oob then
		return 14
	end
	if not vec.set_u32(&v, 10, 9999) then
		return 15
	end
	local x10, ok10 = vec.get_u32(&v, 10)
	if (not ok10) or (x10 ~= 9999) then
		return 16
	end
	local popped, okp = vec.pop_u32(&v)
	if (not okp) or (popped ~= 196) or (vec.len(&v) ~= 252) then
		return 17
	end
	if not vec.truncate(&v, 16) then
		return 18
	end
	if vec.truncate(&v, 20) then
		return 19
	end
	if vec.ensure_capacity(&v, 0x7fffffffffffffff) then
		return 20
	end
	vec.reset(&v)
	if not vec.push_u64(&v, 0xdeadbeefcafebabe) then
		return 21
	end
	local p64, ok64 = vec.pop_u64(&v)
	if (not ok64) or (p64 ~= 0xdeadbeefcafebabe) then
		return 22
	end
	local _, empty_pop = vec.pop_u32(&v)
	if empty_pop then
		return 23
	end
	vec.destroy(&v)

	// 2. OutBuf: push_cstr, push_u64, push_i64 (INT64_MIN), push_hex_padded, exact match
	local o: ob.OutBuf
	ob.init(&o, &al)
	local s_hdr = "v="
	local s_sep = ","
	if (not ob.push_cstr(&o, &s_hdr[0])) or (not ob.push_u64(&o, 42)) then
		return 30
	end
	if (not ob.push_cstr(&o, &s_sep[0])) or (not ob.push_i64(&o, (-9223372036854775807 as i64) - 1)) then
		return 31
	end
	if (not ob.push_byte(&o, 44)) or (not ob.push_hex_padded(&o, 0x2a, 4)) then
		return 32
	end
	local expect = "v=42,-9223372036854775808,002a"
	if ob.len(&o) ~= 30 then
		return 33
	end
	if not smem.eq(ob.data(&o), &expect[0], 30) then
		return 34
	end
	if ob.ensure_capacity(&o, 0x7fffffffffffffff) then
		return 35
	end
	ob.destroy(&o)

	// 3. Exact 0-byte memory leak check on SegAlloc!
	if al.bytes_used ~= 0 then
		return 40
	end
	return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/runner.asm" <<EOF
import "std/host_exe.asm" as host
import "std/alloc/seg.hydro" as seg
import "std/mem.hydro" as smem
import "std/fmt.hydro" as sfmt
import "std/str.hydro" as sstr
import "std/ds/vec.hydro" as vec
import "std/ds/outbuf.hydro" as ob
import "$TMP/driver.asm" as drv

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke drv.run_tests
	end

emit seg.text
emit smem.text
emit sfmt.text
emit sstr.text
emit vec.text
emit ob.text
emit drv.text
emit drv.rodata

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runner.asm" -o "$TMP/runner_x64"
chmod +x "$TMP/runner_x64"
run_x64 "$TMP/runner_x64"
echo "PASS: sysv_x64 runtime verification passed"

"$SAPPHIRE" build --target aapcs64 "$TMP/runner.asm" -o "$TMP/runner_a64"
chmod +x "$TMP/runner_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$A64_QEMU" ]; then
	run_a64 "$TMP/runner_a64"
	echo "PASS: aapcs64 runtime verification passed"
else
	echo "PASS: aapcs64 binary assembled cleanly (no qemu-aarch64 on host)"
fi

echo "ALL std/ds/vec & std/ds/outbuf TESTS PASSED"
