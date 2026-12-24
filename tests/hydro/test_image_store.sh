#!/usr/bin/env bash
# tests/hydro/test_image_store.sh — Hydro compute image_store statement lowering:
#   image_store(tex, x: u32, y: u32, value: u32/f32 scalar or u32x4/f32x4)
# emits Sapphire `image_store <slot>, <x>, <y>, <base>` or `image_store4` for 4-lane values.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
HOST_ARCH="$(uname -m)"
TMP="$(mktemp -d /tmp/opencode/hydro_image_store.XXXXXX)"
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

echo "=== 1. Build Private Dual-ABI Hydro ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"
if [ "$HOST_ARCH" = "aarch64" ]; then
	HYDRO_HOST="$HYDRO_A64"
else
	HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Positive Lowering: Scalar + 4-Lane Value, Static + Expression Args ==="
cat > "$TMP/pos.hydro" <<'POS'
export shader compute img_cs, local=(8, 8, 1), max_vregs=64
	texture color_tex: texture2d @ 3
	local x: u32 = global_id.x
	local y: u32 = global_id.y
	local uval: u32 = 0x11223344
	local fval: f32 = 1.5
	local vec: f32x4 = f32x4(1.0, 0.0, 0.0, 1.0)
	image_store(color_tex, x, y, uval)
	image_store(color_tex, x, y, fval)
	image_store(color_tex, x, y, vec)
	image_store(color_tex, x + 1, y * 2, f32x4(1.0, 2.0, 3.0, 4.0))
	image_store(color_tex, y, x, 7)
end

shader compute tight, local=(1, 1, 1), max_vregs=3
	texture dest: texture2d @ 0
	local x = global_id.x
	local y = global_id.y
	local value: u32 = 7
	image_store(dest, x, y, value)
end

export shader compute wide_slot, local=(1, 1, 1), max_vregs=32
	texture out16: texture2d @ 15
	image_store(out16, global_id.x, global_id.y, 0xff00ff00)
end

export shader compute positions, local=(4, 4, 4)
	texture result: texture2d @ 1
	image_store(result, global_id.x, global_id.y, global_id.z)
end
POS

run_a64 "$HYDRO_A64" compile --reproducible "$TMP/pos.hydro" -o "$TMP/pos_a64.asm"
run_x64 "$HYDRO_X64" compile --reproducible "$TMP/pos.hydro" -o "$TMP/pos_x64.asm"
cmp "$TMP/pos_a64.asm" "$TMP/pos_x64.asm"
echo "  PASS: aapcs64 and sysv_x64 compilers emitted byte-identical image_store .asm"

grep -qx $'\timage_store 3, v0, v1, v2' "$TMP/pos_x64.asm" || {
	echo "FAIL: missing scalar u32 image_store with static args" >&2
	cat "$TMP/pos_x64.asm" >&2
	exit 1
}
grep -qx $'\timage_store 3, v0, v1, v3' "$TMP/pos_x64.asm" || {
	echo "FAIL: missing scalar f32 image_store with static args" >&2
	exit 1
}
grep -qx $'\timage_store4 3, v0, v1, v4' "$TMP/pos_x64.asm" || {
	echo "FAIL: missing 4-lane image_store4 with static args" >&2
	exit 1
}
grep -q 'image_store 15, ' "$TMP/pos_x64.asm" || {
	echo "FAIL: missing decimal slot 15 image_store" >&2
	exit 1
}
grep -q 'image_store4 3, ' "$TMP/pos_x64.asm" || {
	echo "FAIL: missing expression-arg image_store4" >&2
	exit 1
}
echo "  PASS: emits decimal-slot image_store / image_store4 with u32/f32 scalars and 4-lane vectors"

cat > "$TMP/emit.asm" <<'ASM'
import "pos_x64.asm" as shaders
emit shaders.img_cs as gpu.target
emit shaders.wide_slot as gpu.target
emit shaders.positions as gpu.target
ASM
for target in shader_ir amd_rdna2 amd_rdna3; do
	"$KY" build -t sysv_x64 --gpu "$target" "$TMP/emit.asm" -o "$TMP/$target"
done
for target in dxil spirv10 apple_msl adreno_a7xx intel_gen9 intel_gen12 intel_xe intel_xe2 nvidia_sm30 nvidia_sm35 nvidia_sm50 nvidia_sm80 cpu_x64_sse2 cpu_x64_avx2 cpu_a64_neon; do
	if "$KY" build -t sysv_x64 --gpu "$target" "$TMP/emit.asm" -o "$TMP/rejected" 2>"$TMP/error"; then
		echo "FAIL: $target accepted an unsupported store" >&2
		exit 1
	fi
	grep -q 'shader lowering failed' "$TMP/error"
done
if command -v llvm-mc >/dev/null; then
	for gen in 2 3; do
		cpu=gfx1030
		if [[ $gen == 3 ]]; then cpu=gfx1100; fi
		od -An -v -tx1 "$TMP/amd_rdna$gen" | sed -E 's/ ([0-9a-f]+)/ 0x\1/g' | llvm-mc -triple=amdgcn -mcpu="$cpu" -disassemble >"$TMP/isa" 2>"$TMP/errors"
		if [[ -s $TMP/errors ]]; then cat "$TMP/errors" >&2; exit 1; fi
		[[ $(grep -c 'image_store .*dmask:0xf dim:SQ_RSRC_IMG_2D' "$TMP/isa") == 2 ]]
		[[ $(grep -c 'image_store .*dmask:0x1 dim:SQ_RSRC_IMG_2D' "$TMP/isa") == 5 ]]
		grep -Eq 's_load_.*s\[56:63\], s\[6:7\], 0x2d0' "$TMP/isa"
		grep -q 's_waitcnt_vscnt' "$TMP/isa"
		if [[ $gen == 3 ]]; then
			grep -q 'v_bfe_u32 v2, v0, 20, 10' "$TMP/isa"
			grep -q 'v_bfe_u32 v1, v0, 10, 10' "$TMP/isa"
			grep -q 'v_and_b32_e32 v0, 0x3ff, v0' "$TMP/isa"
		fi
	done
fi

sed 's/image_store4 3,/image_store4 color_tex,/g' "$TMP/pos_x64.asm" > "$TMP/named.asm"
sed 's/pos_x64.asm/named.asm/' "$TMP/emit.asm" > "$TMP/emit_named.asm"
"$KY" build -t sysv_x64 --gpu shader_ir "$TMP/emit_named.asm" -o "$TMP/named_ir"
cmp "$TMP/shader_ir" "$TMP/named_ir"

for invalid in 'image_store 16, v0, v1, v2' 'image_store4 0, v0, v1, v125' 'image_store 0, v0, v1' 'image_store 0, v0, v1, v2, v3'; do
	if printf 'shader compute invalid_cs, local=(1,1,1)\n%s\nend_shader\nend\nemit invalid_cs as shader_ir\n' "$invalid" | "$KY" build -t sysv_x64 - -o "$TMP/bad" 2>"$TMP/error"; then
		echo "FAIL: accepted $invalid" >&2
		exit 1
	fi
done

echo "=== 3. Negative Diagnostics ==="
expect_err() {
	local desc="$1" needle="$2" src="$3"
	printf '%s\n' "$src" > "$TMP/neg.hydro"
	set +e
	local out
	out="$("$HYDRO_HOST" check "$TMP/neg.hydro" 2>&1)"
	local rc=$?
	set -e
	if [ "$rc" -eq 0 ]; then
		echo "FAIL: $desc unexpectedly succeeded" >&2
		exit 1
	fi
	if [[ $out != *"$needle"* ]]; then
		echo "FAIL: $desc missing diagnostic '$needle': $out" >&2
		exit 1
	fi
	echo "  PASS: $desc ($needle)"
}

expect_err "image_store in fragment stage" "invalid for this shader stage" \
'shader fragment f
	texture t: texture2d @ 0
	mrt 0, rgba
	output c: f32x4 @ mrt0
	local p: u32 = 0
	image_store(t, p, p, 1)
	c = f32x4(1.0)
end'

expect_err "image_store in vertex stage" "invalid for this shader stage" \
'shader vertex v
	texture t: texture2d @ 0
	output clip: f32x4 @ clip_pos
	local p: u32 = 0
	image_store(t, p, p, 1)
	clip = f32x4(1.0)
end'

expect_err "image_store non-texture uniform arg0" "image_store() first argument must be a declared texture binding" \
'shader compute c, local=(1,1,1)
	uniform u: u32 @ 0
	local p: u32 = global_id.x
	image_store(u, p, p, 1)
end'

expect_err "image_store buffer arg0" "image_store() first argument must be a declared texture binding" \
'shader compute c, local=(1,1,1)
	buffer dst: [u32] @ 0
	local p: u32 = global_id.x
	image_store(dst, p, p, 1)
end'

expect_err "image_store wrong argc" "wrong number of arguments" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	local p: u32 = global_id.x
	image_store(t, p, p)
end'

expect_err "image_store i32 x rejected" "type mismatch" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	local p: i32 = 0
	image_store(t, p, 0 as u32, 1)
end'

expect_err "image_store f32 y rejected" "type mismatch" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	local y: f32 = 0.0
	image_store(t, 0 as u32, y, 1)
end'

expect_err "image_store f32x2 value rejected" "type mismatch" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	local v: f32x2 = f32x2(1.0, 2.0)
	image_store(t, 0 as u32, 0 as u32, v)
end'

expect_err "image_store i32 value rejected" "type mismatch" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	local v: i32 = 5
	image_store(t, 0 as u32, 0 as u32, v)
end'

expect_err "image_store bool value rejected" "type mismatch" \
'shader compute c, local=(1,1,1)
	texture t: texture2d @ 0
	image_store(t, 0 as u32, 0 as u32, true)
end'

echo "=== ALL IMAGE_STORE TESTS PASSED ==="
