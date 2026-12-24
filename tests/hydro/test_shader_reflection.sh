#!/usr/bin/env bash
# tests/hydro/test_shader_reflection.sh — compile-time shader resource reflection:
# named texture/buffer slots + uniform ranges emitted as zero-byte Sapphire constants.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
FIX="$ROOT/tests/hydro/fixtures/shader_reflect.hydro"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/hydro_reflect.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
if [ "$HOST_ARCH" != "aarch64" ]; then
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		A64_RUNNER=("$QEMU_A64")
	fi
fi
X64_RUNNER=()
if [ "$HOST_ARCH" != "x86_64" ]; then
	QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
	if [ -n "$QEMU_X64" ]; then
		X64_RUNNER=("$QEMU_X64")
	fi
fi

run_a64() { if [ "${#A64_RUNNER[@]}" -gt 0 ]; then "${A64_RUNNER[@]}" "$@"; else "$@"; fi; }
run_x64() { if [ "${#X64_RUNNER[@]}" -gt 0 ]; then "${X64_RUNNER[@]}" "$@"; else "$@"; fi; }

echo "=== 1. Private Dual-ABI Hydro Builds & Byte-Identical Reflection Emission ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile --reproducible "$FIX" -o "$TMP/ref_a64.asm"
run_x64 "$HYDRO_X64" compile --reproducible "$FIX" -o "$TMP/ref_x64.asm"
cmp "$TMP/ref_a64.asm" "$TMP/ref_x64.asm"
echo "  PASS: aapcs64 and sysv_x64 private compilers emitted byte-identical reflection .asm"

echo "=== 2. Emitted Zero-Byte Sapphire Constants ==="
for line in \
	"s10_reflect_fs_u_BASE = 0" \
	"s10_reflect_fs_u_WORDS = 21" \
	"s10_reflect_fs_u_END = 21" \
	"s10_reflect_fs_albedo_SLOT = 0" \
	"s10_reflect_fs_normal_SLOT = 2" \
	"s10_reflect_cs_base_BASE = 3" \
	"s10_reflect_cs_base_WORDS = 1" \
	"s10_reflect_cs_base_END = 4" \
	"s10_reflect_cs_tail_BASE = 8" \
	"s10_reflect_cs_tail_WORDS = 6" \
	"s10_reflect_cs_tail_END = 14" \
	"s10_reflect_cs_src_SLOT = 0" \
	"s10_reflect_cs_dst_SLOT = 2"; do
	grep -qx "$line" "$TMP/ref_a64.asm" || {
		echo "FAIL: missing reflection constant '$line'" >&2
		exit 1
	}
done
echo "  PASS: texture/buffer SLOT constants plus uniform BASE/WORDS/END ranges emitted"

echo "=== 3. Sapphire Consumes Constants With Zero Bytes Emitted ==="
cat > "$TMP/wrap.asm" << 'WRAP'
org 0x400000
import "ref_x64.asm" as m
assert $ == 0x400000
assert m.s10_reflect_fs_u_BASE == 0
assert m.s10_reflect_fs_u_WORDS == 21
assert m.s10_reflect_fs_u_END == 21
assert m.s10_reflect_fs_albedo_SLOT == 0
assert m.s10_reflect_fs_normal_SLOT == 2
assert m.s10_reflect_cs_base_BASE == 3
assert m.s10_reflect_cs_base_WORDS == 1
assert m.s10_reflect_cs_base_END == 4
assert m.s10_reflect_cs_tail_BASE == 8
assert m.s10_reflect_cs_tail_WORDS == 6
assert m.s10_reflect_cs_tail_END == 14
assert m.s10_reflect_cs_src_SLOT == 0
assert m.s10_reflect_cs_dst_SLOT == 2
WRAP
"$KY" build --target sysv_x64 --gpu amd_rdna2 -I "$TMP" "$TMP/wrap.asm" -o "$TMP/wrap.bin"
test "$(wc -c < "$TMP/wrap.bin")" -eq 0
echo "  PASS: reflection constants are usable in Sapphire asserts and emit 0 bytes"

echo "=== 4. Live Host Execution of Hydro Reflection Accessors ==="
cat > "$TMP/drv.asm" << 'DRV'
import "std/host_exe.asm" as host
import "ref_x64.asm" as m
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=m.verify_reflection)
emit m.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
DRV
"$KY" build --target sysv_x64 --gpu amd_rdna2 -I "$TMP" "$TMP/drv.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
run_x64 "$TMP/run_x64"
"$KY" build --target aapcs64 --gpu amd_rdna2 -I "$TMP" "$TMP/drv.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_a64"
run_a64 "$TMP/run_a64"
echo "  PASS: Hydro host accessors resolved to emitted constants on sysv_x64 and aapcs64"

echo "=== 5. Negative: Unknown Resource Field Rejected ==="
cat > "$TMP/bad.hydro" << 'BAD'
shader compute s, local=(1, 1, 1)
	buffer dst: [u32] @ 0
	local g: u32 = global_id.x
	dst[g] = 1
end
region text
export function bad(): u64
	return s.nope_SLOT
end
end
BAD
set +e
out="$(run_x64 "$HYDRO_X64" check "$TMP/bad.hydro" 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 0 ] || [[ $out != *"unknown struct field"* ]]; then
	echo "FAIL: unknown reflection field was not rejected (rc=$rc, out=$out)" >&2
	exit 1
fi
echo "  PASS: unknown resource reflection field rejected"

for expr in 'reflect_fs.u_BASE = 3' 'local p = &reflect_fs.u_BASE'; do
	cat "$FIX" > "$TMP/bad.hydro"
	printf '\nfunction invalid()\n\t%s\nend\n' "$expr" >> "$TMP/bad.hydro"
	if run_x64 "$HYDRO_X64" check "$TMP/bad.hydro"; then exit 1; fi
done
{ echo 'const EARLY = reflect_fs.normal_SLOT'; cat "$FIX"; } > "$TMP/early.hydro"
if run_x64 "$HYDRO_X64" check "$TMP/early.hydro"; then exit 1; fi

cat > "$TMP/imported.hydro" <<'SRC'
import "tests/hydro/fixtures/shader_reflect.hydro" as material
const assert(material.reflect_fs.normal_SLOT == 2)
function reflected(): u32
	return material.reflect_cs.tail_END
end
SRC
run_x64 "$HYDRO_X64" compile "$TMP/imported.hydro" -o "$TMP/imported.asm"

echo "=== ALL SHADER REFLECTION TESTS PASSED ==="
