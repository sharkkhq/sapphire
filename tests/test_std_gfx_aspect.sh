#!/usr/bin/env bash
# tests/test_std_gfx_aspect.sh — 6-ABI contract + Hydro FFI + dual-arch runtime tests for
# std/bifrost/ui2d_ops.hydro region aspect (AspectViewport, aspect_viewport_compute,
# aspect_unmap_point, aspect_rgba_to_bgra).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_gfx_aspect.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Contract, Lint, Format & Pin-Safety Verification ==="

OUT_CHK=$("$SAPPHIRE" check -t sysv_x64,darwin_x64,aapcs64,win64_a64,darwin_a64,win64_x64 --pin-safe --contracts --lint --fmt --check-unemitted std/bifrost/ui2d_ops.hydro 2>&1)
if [ "$(printf '%s\n' "$OUT_CHK" | grep -cE '[0-9]+ proven, 0 violated, 0 unproven, 0 findings' || true)" -ne 6 ]; then
	printf '%s\n' "$OUT_CHK"
	echo "FAIL: std/bifrost/ui2d_ops.hydro did not pass the contract proof, 0 violated, 0 unproven, 0 findings across all 6 ABIs"
	exit 1
fi
echo "PASS: std/bifrost/ui2d_ops.hydro -> PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings across all 6 ABIs."

echo "=== 2. Hydro FFI Typecheck ==="

if [ -x "$HYDRO" ]; then
	cat > "$TMP/test_aspect_ffi.hydro" <<'EOF'
import "std/bifrost/ui2d_ops.hydro" as blit

region text
	export function exercise(src: *const u8, dst: *u8, vp: *blit.AspectViewport): i32
		blit.aspect_viewport_compute(vp)
		local sx, sy = blit.aspect_unmap_point(vp, 960, 540)
		blit.aspect_rgba_to_bgra(src, dst, vp, 0xFF000000)
		return sx + sy
	end
end
EOF
	"$HYDRO" check "$TMP/test_aspect_ffi.hydro" >/dev/null
	echo "PASS: ./hydro check -> ok (AspectViewport, aspect_viewport_compute, aspect_unmap_point, aspect_rgba_to_bgra)."
else
	echo "SKIP: $HYDRO not built"
fi

echo "=== 3. Build & Run Dual-Arch Runtime Tests (sysv_x64 + aapcs64) ==="

cat > "$TMP/test_aspect.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/bifrost/ui2d_ops.hydro" as blit

org 0x400000

emit elf_exe.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=mem_end)

emit blit.text

// fail(arg0=code) -> exit(code)
fail:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let vp @ abi.s0, src @ abi.s1, dst @ abi.s2, idx @ abi.s3, exp @ abi.s4

		addr.near @vp, g_vp
		addr.near @src, g_src
		addr.near @dst, g_dst

		// ---- Test 1: aspect_viewport_compute 1:1 (640x480 -> 640x480) ----
		t0 = 640
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 480
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute
		t0:32 = mem32[vp + blit.AspectViewport.vp_x]
		if t0 ~= 0 then
			a0 = 1
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_y]
		if t0 ~= 0 then
			a0 = 2
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_w]
		if t0 ~= 640 then
			a0 = 3
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_h]
		if t0 ~= 480 then
			a0 = 4
			invoke fail
		end

		// Unmap 1:1 center
		a0 := vp
		a1 = 320
		a2 = 240
		invoke blit.aspect_unmap_point
		if r0 ~= 320 then
			a0 = 5
			invoke fail
		end
		if r1 ~= 240 then
			a0 = 6
			invoke fail
		end

		// ---- Test 2: aspect_viewport_compute 4:3 -> 1920x1080 (pillarbox) ----
		t0 = 640
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		t0 = 480
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		t0 = 1920
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 1080
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute
		t0:32 = mem32[vp + blit.AspectViewport.vp_x]
		if t0 ~= 240 then
			a0 = 10
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_y]
		if t0 ~= 0 then
			a0 = 11
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_w]
		if t0 ~= 1440 then
			a0 = 12
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_h]
		if t0 ~= 1080 then
			a0 = 13
			invoke fail
		end

		// Unmap 1920x1080: left pillarbox, top-left, center, bottom-right, right pillarbox
		a0 := vp
		a1 = 10
		a2 = 540
		invoke blit.aspect_unmap_point
		if r0 ~= 0 then
			a0 = 14
			invoke fail
		end
		if r1 ~= 240 then
			a0 = 15
			invoke fail
		end

		a0 := vp
		a1 = 960
		a2 = 540
		invoke blit.aspect_unmap_point
		if r0 ~= 320 then
			a0 = 16
			invoke fail
		end
		if r1 ~= 240 then
			a0 = 17
			invoke fail
		end

		a0 := vp
		a1 = 1679
		a2 = 1079
		invoke blit.aspect_unmap_point
		if r0 ~= 639 then
			a0 = 18
			invoke fail
		end
		if r1 ~= 479 then
			a0 = 19
			invoke fail
		end

		a0 := vp
		a1 = 1900
		a2 = 1079
		invoke blit.aspect_unmap_point
		if r0 ~= 639 then
			a0 = 20
			invoke fail
		end
		if r1 ~= 479 then
			a0 = 21
			invoke fail
		end

		// ---- Test 3: 16:9 -> 3440x1440 ultrawide (pillarbox) ----
		t0 = 1280
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		t0 = 720
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		t0 = 3440
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 1440
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute
		t0:32 = mem32[vp + blit.AspectViewport.vp_x]
		if t0 ~= 440 then
			a0 = 22
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_y]
		if t0 ~= 0 then
			a0 = 23
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_w]
		if t0 ~= 2560 then
			a0 = 24
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_h]
		if t0 ~= 1440 then
			a0 = 25
			invoke fail
		end

		// ---- Test 4: 16:9 -> 800x600 (letterbox) ----
		t0 = 1280
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		t0 = 720
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		t0 = 800
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 600
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute
		t0:32 = mem32[vp + blit.AspectViewport.vp_x]
		if t0 ~= 0 then
			a0 = 26
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_y]
		if t0 ~= 75 then
			a0 = 27
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_w]
		if t0 ~= 800 then
			a0 = 28
			invoke fail
		end
		t0:32 = mem32[vp + blit.AspectViewport.vp_h]
		if t0 ~= 450 then
			a0 = 29
			invoke fail
		end

		// Unmap letterbox top & bottom bars
		a0 := vp
		a1 = 400
		a2 = 10
		invoke blit.aspect_unmap_point
		if r0 ~= 640 then
			a0 = 30
			invoke fail
		end
		if r1 ~= 0 then
			a0 = 31
			invoke fail
		end
		a0 := vp
		a1 = 400
		a2 = 590
		invoke blit.aspect_unmap_point
		if r0 ~= 640 then
			a0 = 32
			invoke fail
		end
		if r1 ~= 719 then
			a0 = 33
			invoke fail
		end

		// ---- Test 5: Zero-dim viewport & null guard ----
		t0 = 0
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute
		t0:32 = mem32[vp + blit.AspectViewport.vp_w]
		if t0 ~= 0 then
			a0 = 34
			invoke fail
		end
		a0 = 0
		a1 = 100
		a2 = 100
		invoke blit.aspect_unmap_point
		if r0 ~= 0 then
			a0 = 35
			invoke fail
		end
		if r1 ~= 0 then
			a0 = 36
			invoke fail
		end

		// ---- Test 6: aspect_rgba_to_bgra 1:1 fast path (4x2) ----
		// Source RGBA bytes: pixel i has R=0x10+i, G=0x40+i, B=0x80+i, A=0xFF -> LE u32 = 0xFF(80+i)(40+i)(10+i)
		// Expected BGRA u32 = 0xFF(10+i)(40+i)(80+i)
		idx = 0
		while idx <u 8 do
			t0 := idx
			t0 <<= 2
			t1 := idx
			t1 += 0x10
			mem8[src + t0] = t1
			t1 := idx
			t1 += 0x40
			t0 += 1
			mem8[src + t0] = t1
			t1 := idx
			t1 += 0x80
			t0 += 1
			mem8[src + t0] = t1
			t1 = 0xFF
			t0 += 1
			mem8[src + t0] = t1
			idx += 1
		end

		t0 = 4
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 2
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute

		a0 := src
		a1 := dst
		a2 := vp
		movi @a3, 0xFF112233
		invoke blit.aspect_rgba_to_bgra

		idx = 0
		while idx <u 8 do
			t0 := idx
			t0 <<= 2
			t1:32 = mem32[dst + t0]
			// Build expected 0xFF000000 | ((0x10+idx)<<16) | ((0x40+idx)<<8) | (0x80+idx)
			movi @exp, 0xFF104080
			t0 := idx
			t0 <<= 16
			exp += t0
			t0 := idx
			t0 <<= 8
			exp += t0
			exp += idx
			if t1 ~= exp then
				a0 = 40
				invoke fail
			end
			idx += 1
		end

		// ---- Test 7: aspect_rgba_to_bgra pillarbox 2x upscale (4x2 -> 16x4 ultrawide, vp=(4,0,8,4)) ----
		t0 = 4
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		t0 = 2
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		t0 = 16
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 4
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute

		a0 := src
		a1 := dst
		a2 := vp
		movi @a3, 0xFF010203
		invoke blit.aspect_rgba_to_bgra

		// Check left pillarbox (x=0, y=0) and right pillarbox (x=15, y=3)
		movi @exp, 0xFF010203
		t0:32 = mem32[dst + 0]
		if t0 ~= exp then
			a0 = 50
			invoke fail
		end
		// (x=3, y=0) -> byte offset 12
		t0:32 = mem32[dst + 12]
		if t0 ~= exp then
			a0 = 51
			invoke fail
		end
		// (x=12, y=0) -> byte offset 48
		t0:32 = mem32[dst + 48]
		if t0 ~= exp then
			a0 = 52
			invoke fail
		end
		// (x=15, y=3) -> pixel 3*16+15 = 63 -> byte offset 252
		t0:32 = mem32[dst + 252]
		if t0 ~= exp then
			a0 = 53
			invoke fail
		end
		// Check top-left viewport pixel (x=4, y=0 -> src(0,0) -> 0xFF104080)
		movi @exp, 0xFF104080
		t0:32 = mem32[dst + 16]
		if t0 ~= exp then
			a0 = 54
			invoke fail
		end
		// Check bottom-right viewport pixel (x=11, y=3 -> src(3,1) = idx 7 -> 0xFF174787)
		movi @exp, 0xFF174787
		// pixel 3*16+11 = 59 -> byte offset 236
		t0:32 = mem32[dst + 236]
		if t0 ~= exp then
			a0 = 55
			invoke fail
		end

		// ---- Test 8: aspect_rgba_to_bgra letterbox 2x upscale (4x2 -> 8x8, vp=(0,2,8,4)) ----
		t0 = 4
		mem32[vp + blit.AspectViewport.src_w] = t0:32
		t0 = 2
		mem32[vp + blit.AspectViewport.src_h] = t0:32
		t0 = 8
		mem32[vp + blit.AspectViewport.dst_w] = t0:32
		t0 = 8
		mem32[vp + blit.AspectViewport.dst_h] = t0:32
		a0 := vp
		invoke blit.aspect_viewport_compute

		a0 := src
		a1 := dst
		a2 := vp
		movi @a3, 0xFF0A0B0C
		invoke blit.aspect_rgba_to_bgra

		// Top letterbox row (x=0, y=0) and (x=7, y=1)
		movi @exp, 0xFF0A0B0C
		t0:32 = mem32[dst + 0]
		if t0 ~= exp then
			a0 = 60
			invoke fail
		end
		// pixel 1*8+7 = 15 -> byte 60
		t0:32 = mem32[dst + 60]
		if t0 ~= exp then
			a0 = 61
			invoke fail
		end
		// Viewport top-left (x=0, y=2 -> pixel 16 -> byte 64 -> src(0,0) = 0xFF104080)
		movi @exp, 0xFF104080
		t0:32 = mem32[dst + 64]
		if t0 ~= exp then
			a0 = 62
			invoke fail
		end
		// Viewport bottom-right (x=7, y=5 -> pixel 47 -> byte 188 -> src(3,1) = 0xFF174787)
		movi @exp, 0xFF174787
		t0:32 = mem32[dst + 188]
		if t0 ~= exp then
			a0 = 63
			invoke fail
		end
		// Bottom letterbox row (x=0, y=6 -> pixel 48 -> byte 192) and (x=7, y=7 -> pixel 63 -> byte 252)
		movi @exp, 0xFF0A0B0C
		t0:32 = mem32[dst + 192]
		if t0 ~= exp then
			a0 = 64
			invoke fail
		end
		t0:32 = mem32[dst + 252]
		if t0 ~= exp then
			a0 = 65
			invoke fail
		end

		// All tests passed -> exit(0)
		a0 = 0
		invoke fail
	end

align 0x1000
text_end:
align 8
g_vp:  fill blit.AspectViewport.SIZE, 0
align 8
g_src: fill 64, 0
align 8
g_dst: fill 1024, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_aspect.asm" -o "$TMP/test_aspect_x64"
chmod +x "$TMP/test_aspect_x64"
"$TMP/test_aspect_x64"
echo "PASS [sysv_x64]: aspect_viewport_compute, aspect_unmap_point, 1:1 copy, 1920x1080/ultrawide pillarbox & letterbox verified!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_aspect.asm" -o "$TMP/test_aspect_a64"
chmod +x "$TMP/test_aspect_a64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	qemu-aarch64 "$TMP/test_aspect_a64"
	echo "PASS [aapcs64]: qemu-aarch64 runtime execution verified!"
else
	echo "FAIL: qemu-aarch64 not found"
	exit 1
fi

echo "=== ALL STD/GFX ASPECT BLIT TESTS PASSED ON sysv_x64 AND aapcs64 ==="
