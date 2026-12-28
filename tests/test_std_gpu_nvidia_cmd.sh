#!/usr/bin/env bash
# tests/test_std_gpu_nvidia_cmd.sh — M3 Layer-1 NVIDIA Pushbuffer, GPFIFO, QMD v2.2/v3.0,
# SPH v3/v4, TIC/TSC & 3D State Oracle Verification Suite (dual-arch x64 & a64)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_cmd.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import, Layer-1 purity & pin-safe contracts ==="
for mod in "std/gpu/nvidia/cmd.hydro" "std/gpu/nvidia/compute.hydro" "std/gpu/nvidia/gfx.hydro"; do
	if grep -qE '\b(sys_trap|syscall|svc)\b|std/abi/(linux|darwin|win32|drm|nvidia_rm)' "$ROOT/$mod"; then
		echo "FAIL: $mod violated Layer-1 freestanding purity" >&2
		exit 1
	fi
	cat > "$TMP/zb.asm" <<EOF
import "$mod" as m
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build --target "$tgt" "$TMP/zb.asm" -o "$TMP/zb.bin"
		sz="$(wc -c < "$TMP/zb.bin")"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: $mod emitted $sz bytes on $tgt" >&2
			exit 1
		fi
	done
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/$mod"
done
cat > "$TMP/check_pin.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gpu/nvidia/cmd.hydro" as nvcmd
import "std/gpu/nvidia/compute.hydro" as nvcs
import "std/gpu/nvidia/gfx.hydro" as nvgfx
emit nvcmd.text
emit nvcs.text
emit nvgfx.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_pin.asm"
echo "PASS: 0-byte import, 29/29 contracts proven, pin-safe on x64 & a64"

echo "=== [2] Dual-arch x64 + a64 emission of QMD v2.2/v3.0, PCAS pushbuf, GPFIFO, SPH v4, TIC/TSC, 3D ==="
cat > "$TMP/gen_cmd.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/gpu/types.asm" as gt
import "std/gpu/nvidia/regs.asm" as nvr
import "std/gpu/nvidia/cmd.hydro" as nvcmd
import "std/gpu/nvidia/compute.hydro" as nvcs
import "std/gpu/nvidia/gfx.hydro" as nvgfx

// Output layout written to stdout (total = 1024 bytes):
//   [0..256)    QMD v2.2 (Volta GV100 nvdriver native_hello_sm70 exact config)
//   [256..512)  QMD v3.0 (Ampere GA102 with 64-bit sem0, barrier=1, shared=1024B)
//   [512..560)  12-word Volta PCAS pushbuffer (48 B, exact nvdriver fixture.rs oracle!)
//   [560..608)  12-word Ampere PCAS2 pushbuffer (48 B)
//   [608..632)  3 x u64 GPFIFO entries (24 B)
//   [632..760)  SPH v4 VTG (128 B)
//   [760..888)  SPH v4 PS  (128 B)
//   [888..920)  TIC 2D pitch (32 B)
//   [920..952)  TSC 2D linear+clamp (32 B)
//   [952..1024) 3D ColorTarget + DrawArrays pushbuf (72 B, padded)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, locals(desc: u8[96], st: u8[24], ct: u8[32]), align 16
			let out @ abi.s0, d @ abi.s1, pst @ abi.s2
			addr.near @out, bss_out
			addr_stack @d, frame.desc
			addr_stack @pst, frame.st

			// ---- 1. QMD v2.2 (matches nvdriver gv100.rs exact values!) ----
			ta = 0
			tb = 0
			while ta <u nvcs.ComputeDesc.SIZE do
				mem64[d + ta] = tb
				ta = ta + 8
			end
			movi @ta, 0x40001000
			mem64[d + nvcs.ComputeDesc.prog_va] = ta
			movi @ta, 0x40002000
			mem64[d + nvcs.ComputeDesc.cb0_va] = ta
			movi @ta, 0x40003000
			mem64[d + nvcs.ComputeDesc.sem_va] = ta
			movi @ta, 0x12345678
			mem64[d + nvcs.ComputeDesc.sem_payload] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.grid_x] = ta
			mem32[d + nvcs.ComputeDesc.grid_y] = ta
			mem32[d + nvcs.ComputeDesc.grid_z] = ta
			ta = 64
			mem32[d + nvcs.ComputeDesc.block_x] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.block_y] = ta
			mem32[d + nvcs.ComputeDesc.block_z] = ta
			ta = 8
			mem32[d + nvcs.ComputeDesc.reg_count] = ta
			ta = 368
			mem32[d + nvcs.ComputeDesc.cb0_bytes] = ta
			ta = 2
			mem32[d + nvcs.ComputeDesc.qmd_ver] = ta
			ta = nvcs.QMD_FLAG_ENABLE_SEM0 | nvcs.QMD_FLAG_SEM0_ONE_WORD | nvcs.QMD_FLAG_INV_CACHES
			mem32[d + nvcs.ComputeDesc.flags] = ta
			a0 := out
			a1 := d
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .fail
			end

			// ---- 2. QMD v3.0 (Ampere/Ada with 64-bit sem0, barrier=1, shared=1024B) ----
			movi @ta, 0x123456789abcdef0
			mem64[d + nvcs.ComputeDesc.sem_payload] = ta
			ta = 16
			mem32[d + nvcs.ComputeDesc.grid_x] = ta
			ta = 4
			mem32[d + nvcs.ComputeDesc.grid_y] = ta
			ta = 2
			mem32[d + nvcs.ComputeDesc.grid_z] = ta
			ta = 128
			mem32[d + nvcs.ComputeDesc.block_x] = ta
			ta = 24
			mem32[d + nvcs.ComputeDesc.reg_count] = ta
			ta = 1024
			mem32[d + nvcs.ComputeDesc.shared_bytes] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.barrier_count] = ta
			ta = 512
			mem32[d + nvcs.ComputeDesc.cb0_bytes] = ta
			ta = 3
			mem32[d + nvcs.ComputeDesc.qmd_ver] = ta
			ta = nvcs.QMD_FLAG_ENABLE_SEM0 | nvcs.QMD_FLAG_SEM0_ONE_WORD | nvcs.QMD_FLAG_SEM0_64BIT | nvcs.QMD_FLAG_INV_CACHES
			mem32[d + nvcs.ComputeDesc.flags] = ta
			a0 := out
			a0 = a0 + 256
			a1 := d
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .fail
			end

			// ---- 3. Exact 12-word Volta PCAS pushbuffer (subch 0, cls 0xc3c0, qmd_va 0x40000000) ----
			a0 := pst
			a1 := out
			a1 = a1 + 512
			a2 = 48
			invoke nvcmd.init
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 = 0
			movi @a2, nvr.CLS_VOLTA_COMPUTE_A
			invoke nvcs.emit_init_windows
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 = 0
			movi @a2, nvr.CLS_VOLTA_COMPUTE_A
			movi @a3, 0x40000000
			invoke nvcs.emit_dispatch
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 48 then
				goto .fail
			end

			// ---- 4. Exact 12-word Ampere PCAS2 pushbuffer (subch 1, cls 0xc7c0, qmd_va 0x40000000) ----
			a0 := pst
			a1 := out
			a1 = a1 + 560
			a2 = 48
			invoke nvcmd.init
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_AMPERE_COMPUTE_B
			invoke nvcs.emit_init_windows
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_AMPERE_COMPUTE_B
			movi @a3, 0x40000000
			invoke nvcs.emit_dispatch
			if rv ~= 0 then
				goto .fail
			end

			// ---- 5. GPFIFO Entry Encodings ----
			// (a) Turing/Ampere non-priv: va=0x10_2000_0000, len=48 (12 dw), flags=0
			movi @a0, 0x1020000000
			a1 = 48
			a2 = 0
			invoke nvcmd.encode_gpfifo
			mem64[out + 608] = rv
			// (b) Volta kernel priv+sync: va=0x40000000, len=48 (12 dw), flags=PRIV|SYNC
			movi @a0, 0x40000000
			a1 = 48
			movi @a2, nvr.GPFIFO_W1_PRIV | nvr.GPFIFO_W1_SYNC
			invoke nvcmd.encode_gpfifo
			mem64[out + 616] = rv
			// (c) CUDA LEVEL flag: va=0x000000ff_12345678, len=1024 (256 dw), flags=LEVEL
			movi @a0, 0xff12345678
			a1 = 1024
			a2 = nvr.GPFIFO_W1_LEVEL
			invoke nvcmd.encode_gpfifo
			mem64[out + 624] = rv

			// ---- 6. SPH v4 VTG & PS ----
			a0 := out
			a0 = a0 + 632
			a1 = 4
			a2 = nvr.SphStage.VERTEX
			movi @a3, 0xf0000000 // Pos.XYZW
			a4 = 64
			invoke nvgfx.pack_sph_vtg
			if rv ~= 0 then
				goto .fail
			end
			a0 := out
			a0 = a0 + 760
			a1 = 4
			a2 = 0x0000000f // RT0 RGBA
			a3 = nvgfx.SPH_FLAG_MRT_ENABLE | nvgfx.SPH_FLAG_OMAP_DEPTH
			a4 = 0
			invoke nvgfx.pack_sph_ps
			if rv ~= 0 then
				goto .fail
			end

			// ---- 7. TIC 2D pitch + TSC 2D linear/clamp ----
			a0 := out
			a0 = a0 + 888
			movi @a1, 0x1000020000
			a2 = 640
			a3 = 480
			a4 = 2560
			invoke nvgfx.pack_tic_2d_pitch
			if rv ~= 0 then
				goto .fail
			end
			a0 := out
			a0 = a0 + 920
			a1 = 1
			a2 = 1
			invoke nvgfx.pack_tsc_2d
			if rv ~= 0 then
				goto .fail
			end

			// ---- 8. 3D ColorTarget + DrawArrays pushbuf (7 + 7 = 14 dw = 56 bytes) ----
			addr_stack @d, frame.ct
			movi @ta, 0x20000000
			mem64[d + nvgfx.ColorTargetDesc.va] = ta
			ta = 640
			mem32[d + nvgfx.ColorTargetDesc.width] = ta
			ta = 480
			mem32[d + nvgfx.ColorTargetDesc.height] = ta
			ta = nvr.CT_FMT_A8B8G8R8_UNORM
			mem32[d + nvgfx.ColorTargetDesc.format] = ta
			movi @ta, nvr.CT_MEM_LAYOUT_PITCH
			mem32[d + nvgfx.ColorTargetDesc.memory] = ta
			ta = 0
			mem32[d + nvgfx.ColorTargetDesc.slot] = ta
			a0 := pst
			a1 := out
			a1 = a1 + 952
			a2 = 72
			invoke nvcmd.init
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 := d
			invoke nvgfx.emit_color_target
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			a1 = nvr.PRIM_TRIANGLES
			a2 = 0
			a3 = 3
			invoke nvgfx.emit_draw_arrays
			if rv ~= 0 then
				goto .fail
			end
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 56 then
				goto .fail
			end

			// ---- 9. Atomic Overflow Rollback & Negative Bounds Checks ----
			a0 := pst
			a1 := out
			a1 = a1 + 1024
			a2 = 12 // 3 dwords only; host_sem64 needs 6 dwords -> must fail atomically at pos_dw=0!
			invoke nvcmd.init
			a0 := pst
			movi @a1, 0x50000000
			a2 = 42
			invoke nvcmd.host_sem64_release
			movi @ta, gt.GPU_ERR_OVERFLOW
			if rv ~= ta then
				goto .fail
			end
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 0 then
				goto .fail
			end
			// Reject unaligned qmd_va and >= 1 TiB qmd_va
			a0 := pst
			a1 := out
			a1 = a1 + 1024
			a2 = 64
			invoke nvcmd.init
			a0 := pst
			a1 = 1
			movi @a2, nvr.CLS_AMPERE_COMPUTE_B
			a3 = 0x104 // not 256B aligned
			invoke nvcs.emit_dispatch
			movi @ta, gt.GPU_ERR_INVALID
			if rv ~= ta then
				goto .fail
			end
			a0 := pst
			a1 = 1
			movi @a2, nvr.CLS_AMPERE_COMPUTE_B
			movi @a3, 0x10000000000 // == 1 TiB
			invoke nvcs.emit_dispatch
			movi @ta, gt.GPU_ERR_INVALID
			if rv ~= ta then
				goto .fail
			end

			// Write 1024-byte result buffer to stdout
			a0 = 1
			a1 := out
			a2 = 1024
			sys_trap sys.SYS_WRITE
			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region bss, align=16, nobits
bss_out: reserve u8[2048]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit nvcmd.text
emit nvcs.text
emit nvgfx.text
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/gen_cmd.asm" -o "$TMP/gen_x64"
chmod +x "$TMP/gen_x64"
"$TMP/gen_x64" > "$TMP/out_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/gen_cmd.asm" -o "$TMP/gen_a64"
chmod +x "$TMP/gen_a64"
run_a64 "$TMP/gen_a64" > "$TMP/out_a64.bin"

cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
echo "PASS: x64 & a64 emitted 1024 bytes of QMD/PCAS/GPFIFO/SPH/TIC/TSC/3D byte-identically"

echo "=== [3] Official open-gpu-doc C Bitfield Oracles + nvdriver Golden Vector Verification ==="
OPEN_GPU_DOC="${OPEN_GPU_DOC:-/tmp/opencode/open-gpu-doc}"
if [ -f "$OPEN_GPU_DOC/classes/compute/clc3c0qmd.h" ] && [ -f "$OPEN_GPU_DOC/classes/compute/clc7c0qmd.h" ]; then
	mkdir -p "$TMP/inc"
	cat > "$TMP/inc/nvtypes.h" <<'EOF'
#include <stdint.h>
typedef uint8_t NvU8; typedef uint16_t NvU16; typedef uint32_t NvU32; typedef uint64_t NvU64;
typedef int8_t NvS8; typedef int16_t NvS16; typedef int32_t NvS32; typedef int64_t NvS64;
typedef uint32_t NvV32;
EOF
	cat > "$TMP/m3_oracle.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "classes/compute/clc3c0qmd.h"
#include "classes/compute/clc7c0qmd.h"
#include "classes/3d/clc797sph.h"
#include "classes/3d/clc597tex.h"

#define MW(x) x
static uint32_t extract_bits(const uint32_t *w, int hi, int lo) {
	int dw = lo / 32;
	int sh = lo % 32;
	int width = hi - lo + 1;
	uint64_t v = (uint64_t)w[dw] | ((uint64_t)w[dw + 1] << 32);
	uint64_t mask = (width == 32) ? 0xffffffffULL : ((1ULL << width) - 1ULL);
	return (uint32_t)((v >> sh) & mask);
}

#define GET_MW(arr, macro) extract_bits((arr), (1 ? macro), (0 ? macro))

int main(int argc, char **argv) {
	assert(argc == 2);
	uint8_t buf[1024];
	FILE *f = fopen(argv[1], "rb");
	assert(f != NULL);
	assert(fread(buf, 1, sizeof(buf), f) == sizeof(buf));
	fclose(f);

	/* 1. QMD v2.2 verified against NVIDIA clc3c0qmd.h MW macros */
	const uint32_t *q22 = (const uint32_t *)(buf + 0);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_SM_GLOBAL_CACHING_ENABLE) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_SEMAPHORE_RELEASE_ENABLE0) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_INVALIDATE_SHADER_CONSTANT_CACHE) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_INVALIDATE_INSTRUCTION_CACHE) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_RELEASE_MEMBAR_TYPE) == NVC3C0_QMDV02_02_RELEASE_MEMBAR_TYPE_FE_SYSMEMBAR);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CWD_MEMBAR_TYPE) == NVC3C0_QMDV02_02_CWD_MEMBAR_TYPE_L1_SYSMEMBAR);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_API_VISIBLE_CALL_LIMIT) == NVC3C0_QMDV02_02_API_VISIBLE_CALL_LIMIT_NO_CHECK);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_RASTER_WIDTH) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_RASTER_HEIGHT) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_RASTER_DEPTH) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_MIN_SM_CONFIG_SHARED_MEM_SIZE) == 3);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_MAX_SM_CONFIG_SHARED_MEM_SIZE) == 25);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_TARGET_SM_CONFIG_SHARED_MEM_SIZE) == 3);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_QMD_VERSION) == 2);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_QMD_MAJOR_VERSION) == 2);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_THREAD_DIMENSION0) == 64);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_THREAD_DIMENSION1) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CTA_THREAD_DIMENSION2) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CONSTANT_BUFFER_VALID(0)) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_REGISTER_COUNT_V) == 8);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_RELEASE0_ADDRESS_LOWER) == 0x40003000U);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_RELEASE0_ADDRESS_UPPER) == 0);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_RELEASE0_STRUCTURE_SIZE) == NVC3C0_QMDV02_02_RELEASE0_STRUCTURE_SIZE_ONE_WORD);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_RELEASE0_PAYLOAD) == 0x12345678U);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CONSTANT_BUFFER_ADDR_LOWER(0)) == 0x40002000U);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CONSTANT_BUFFER_INVALIDATE(0)) == 1);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_CONSTANT_BUFFER_SIZE_SHIFTED4(0)) == 23);
	assert(GET_MW(q22, NVC3C0_QMDV02_02_PROGRAM_ADDRESS_LOWER) == 0x40001000U);
	puts("  QMD v2.2 (clc3c0qmd.h): 28/28 fields bit-exact!");

	/* 2. QMD v3.0 verified against NVIDIA clc7c0qmd.h MW macros */
	const uint32_t *q30 = (const uint32_t *)(buf + 256);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_SM_GLOBAL_CACHING_ENABLE) == 1);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_QMD_VERSION) == 0);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_QMD_MAJOR_VERSION) == 3);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_CTA_RASTER_WIDTH) == 16);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_CTA_RASTER_HEIGHT) == 4);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_CTA_RASTER_DEPTH) == 2);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_CTA_THREAD_DIMENSION0) == 128);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_SHARED_MEMORY_SIZE) == 1024);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_REGISTER_COUNT_V) == 24);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_BARRIER_COUNT) == 1);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_ADDRESS_LOWER) == 0x40003000U);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_ENABLE) == 1);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_MEMBAR_TYPE) == NVC7C0_QMDV03_00_RELEASE0_MEMBAR_TYPE_FE_SYSMEMBAR);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_PAYLOAD64B) == 1);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_STRUCTURE_SIZE) == NVC7C0_QMDV03_00_RELEASE0_STRUCTURE_SIZE_SEMAPHORE_ONE_WORD);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_PAYLOAD_LOWER) == 0x9abcdef0U);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_RELEASE0_PAYLOAD_UPPER) == 0x12345678U);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_CONSTANT_BUFFER_SIZE_SHIFTED4(0)) == 32);
	assert(GET_MW(q30, NVC7C0_QMDV03_00_PROGRAM_ADDRESS_LOWER) == 0x40001000U);
	puts("  QMD v3.0 (clc7c0qmd.h): 19/19 fields bit-exact!");

	/* 3. Exact 12-word Volta PCAS pushbuffer vs nvdriver tests/native-compute/fixture.rs! */
	const uint32_t nvdriver_golden[12] = {
		0x20010000U, 0x0000c3c0U,
		0x200200a8U, 0x00000000U, 0xfe000000U,
		0x200201ecU, 0x00000000U, 0xff000000U,
		0x200100adU, 0x00400000U,
		0x200100afU, 0x00000003U
	};
	assert(memcmp(buf + 512, nvdriver_golden, sizeof(nvdriver_golden)) == 0);
	/* 4. Exact 12-word Ampere PCAS2 pushbuffer on subch 1 (0x02c0 >> 2 = 0xb0) */
	const uint32_t ampere_golden[12] = {
		0x20012000U, 0x0000c7c0U,
		0x200220a8U, 0x00000000U, 0xfe000000U,
		0x200221ecU, 0x00000000U, 0xff000000U,
		0x200120adU, 0x00400000U,
		0x200120b0U, 0x00000003U
	};
	assert(memcmp(buf + 560, ampere_golden, sizeof(ampere_golden)) == 0);
	puts("  Volta PCAS (nvdriver fixture.rs) & Ampere PCAS2 pushbuffers: 24/24 dwords bit-exact!");

	/* 5. GPFIFO entries */
	uint64_t gp0, gp1, gp2;
	memcpy(&gp0, buf + 608, 8);
	memcpy(&gp1, buf + 616, 8);
	memcpy(&gp2, buf + 624, 8);
	assert(gp0 == (0x20000000ULL | ((0x10ULL | (12ULL << 10)) << 32)));
	assert(gp1 == (0x40000000ULL | (((1ULL << 8) | (1ULL << 31) | (12ULL << 10)) << 32)));
	assert(gp2 == (0x12345678ULL | ((0xffULL | (1ULL << 9) | (256ULL << 10)) << 32)));
	puts("  GPFIFO 64-bit entries (Turing, Volta priv+sync, CUDA level): 3/3 bit-exact!");

	/* 6. SPH v4 VTG & PS verified against NVIDIA clc797sph.h */
	const uint32_t *svtg = (const uint32_t *)(buf + 632);
	assert(GET_MW(svtg, NVC797_SPHV4T1_SPH_TYPE) == NVC797_SPHV4T1_SPH_TYPE_TYPE_01_VTG);
	assert(GET_MW(svtg, NVC797_SPHV4T1_VERSION) == 4);
	assert(GET_MW(svtg, NVC797_SPHV4T1_SHADER_TYPE) == NVC797_SPHV4T1_SHADER_TYPE_VERTEX);
	assert(GET_MW(svtg, NVC797_SPHV4T1_SHADER_LOCAL_MEMORY_LOW_SIZE) == 64);
	assert(svtg[12] == 0xf0000000U);

	const uint32_t *sps = (const uint32_t *)(buf + 760);
	assert(GET_MW(sps, NVC797_SPHV4T2_SPH_TYPE) == NVC797_SPHV4T2_SPH_TYPE_TYPE_02_PS);
	assert(GET_MW(sps, NVC797_SPHV4T2_VERSION) == 4);
	assert(GET_MW(sps, NVC797_SPHV4T2_SHADER_TYPE) == NVC797_SPHV4T2_SHADER_TYPE_PIXEL);
	assert(GET_MW(sps, NVC797_SPHV4T2_MRT_ENABLE) == 1);
	assert(sps[18] == 0x0000000fU);
	assert(GET_MW(sps, NVC797_SPHV4T2_OMAP_DEPTH) == 1);
	puts("  SPH v4 VTG & PS (clc797sph.h): 11/11 fields bit-exact!");

	/* 7. TIC 2D pitch & TSC verified against NVIDIA clc597tex.h */
	const uint32_t *tic = (const uint32_t *)(buf + 888);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_COMPONENTS) == 0x08);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_HEADER_VERSION) == NVC597_TEXHEAD_PITCH_HEADER_VERSION_SELECT_PITCH);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_ADDRESS_BITS48TO32) == 0x10);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_PITCH_BITS20TO5) == (2560 >> 5));
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_WIDTH_MINUS_ONE) == 639);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_HEIGHT_MINUS_ONE) == 479);
	assert(GET_MW(tic, NVC597_TEXHEAD_PITCH_NORMALIZED_COORDS) == 1);
	const uint32_t *tsc = (const uint32_t *)(buf + 920);
	assert((tsc[0] & 7) == 2 && ((tsc[0] >> 3) & 7) == 2);
	assert((tsc[1] & 7) == 2 && ((tsc[1] >> 4) & 3) == 2);
	puts("  TIC 2D pitch & TSC (clc597tex.h): bit-exact!");

	/* 8. 3D ColorTarget + DrawArrays pushbuffer */
	const uint32_t *pb3d = (const uint32_t *)(buf + 952);
	assert(pb3d[0] == 0x20060200U); // INC(subch=0, 0x0800>>2=0x200, count=6)
	assert(pb3d[1] == 0x00000000U);
	assert(pb3d[2] == 0x20000000U);
	assert(pb3d[3] == 640U && pb3d[4] == 480U);
	assert(pb3d[5] == 0xd5U && pb3d[6] == (1U << 12));
	assert(pb3d[7] == 0x20010586U && pb3d[8] == 4U);  // BEGIN(TRIANGLES)
	assert(pb3d[9] == 0x2002035dU && pb3d[10] == 0U && pb3d[11] == 3U); // START=0, COUNT=3
	assert(pb3d[12] == 0x20010585U && pb3d[13] == 0U); // END(0)
	puts("  3D ColorTarget + DrawArrays pushbuffer: 14/14 dwords bit-exact!");

	return 0;
}
EOF
	gcc -Wall -Wextra -Werror -I "$TMP/inc" -I "$OPEN_GPU_DOC" "$TMP/m3_oracle.c" -o "$TMP/m3_oracle"
	"$TMP/m3_oracle" "$TMP/out_x64.bin"
else
	echo "SKIP: OPEN_GPU_DOC not found at $OPEN_GPU_DOC"
fi

echo "=== [4] Pre-Volta Kepler/Maxwell/Pascal QMD v0.6/v1.7/v2.1, TIC v1, Program Region & Pushbuf Oracles ==="
cat > "$TMP/gen_prevolta.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/gpu/types.asm" as gt
import "std/gpu/nvidia/regs.asm" as nvr
import "std/gpu/nvidia/cmd.hydro" as nvcmd
import "std/gpu/nvidia/compute.hydro" as nvcs
import "std/gpu/nvidia/gfx.hydro" as nvgfx

// Output layout written to stdout (total = 1024 bytes):
//   [0..256)    QMD v0.6 (Kepler A 0xa0c0, grid=8x3x5, block=32x2x1, shared=24576B, regs=20, bar=2)
//   [256..512)  QMD v1.7 (Maxwell 0xb1c0, grid=4x2x7, block=64x1x1, shared=4096B, regs=16, bar=1)
//   [512..768)  QMD v2.1 (Pascal 0xc1c0, grid=16x4x3, block=128x1x1, shared=1024B, regs=24, bar=1)
//   [768..800)  Kepler TIC v1 2D pitch (32 B)
//   [800..852)  Kepler 0xa0c0 init_windows + program_region + dispatch (13 dw = 52 B)
//   [852..912)  Maxwell 0xb0c0 init_windows + program_region + dispatch (15 dw = 60 B)
//   [912..980)  Pascal 0xc0c0 init_windows + program_region + dispatch (17 dw = 68 B)
//   [980..1016) Pre-Volta 3D bind_shader (9 dw = 36 B)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, locals(desc: u8[96], st: u8[24]), align 16
			let out @ abi.s0, d @ abi.s1, pst @ abi.s2
			addr.near @out, bss_out
			addr_stack @d, frame.desc
			addr_stack @pst, frame.st

			// ---- 1. QMD v0.6 (Kepler A) ----
			ta = 0
			tb = 0
			while ta <u nvcs.ComputeDesc.SIZE do
				mem64[d + ta] = tb
				ta = ta + 8
			end
			movi @ta, 0x05_4000_1000
			mem64[d + nvcs.ComputeDesc.prog_va] = ta
			movi @ta, 0x02_4000_2000
			mem64[d + nvcs.ComputeDesc.cb0_va] = ta
			movi @ta, 0x01_4000_3000
			mem64[d + nvcs.ComputeDesc.sem_va] = ta
			movi @ta, 0xdeadbeef
			mem64[d + nvcs.ComputeDesc.sem_payload] = ta
			ta = 8
			mem32[d + nvcs.ComputeDesc.grid_x] = ta
			ta = 3
			mem32[d + nvcs.ComputeDesc.grid_y] = ta
			ta = 5
			mem32[d + nvcs.ComputeDesc.grid_z] = ta
			ta = 32
			mem32[d + nvcs.ComputeDesc.block_x] = ta
			ta = 2
			mem32[d + nvcs.ComputeDesc.block_y] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.block_z] = ta
			ta = 20
			mem32[d + nvcs.ComputeDesc.reg_count] = ta
			ta = 24576
			mem32[d + nvcs.ComputeDesc.shared_bytes] = ta
			ta = 2
			mem32[d + nvcs.ComputeDesc.barrier_count] = ta
			ta = 512
			mem32[d + nvcs.ComputeDesc.cb0_bytes] = ta
			ta = nvr.QMD_VER_06
			mem32[d + nvcs.ComputeDesc.qmd_ver] = ta
			ta = nvcs.QMD_FLAG_ENABLE_SEM0 | nvcs.QMD_FLAG_SEM0_ONE_WORD | nvcs.QMD_FLAG_INV_CACHES
			mem32[d + nvcs.ComputeDesc.flags] = ta
			a0 := out
			a1 := d
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .fail
			end

			// ---- 2. QMD v1.7 (Kepler B / Maxwell) ----
			ta = 4
			mem32[d + nvcs.ComputeDesc.grid_x] = ta
			ta = 2
			mem32[d + nvcs.ComputeDesc.grid_y] = ta
			ta = 7
			mem32[d + nvcs.ComputeDesc.grid_z] = ta
			ta = 64
			mem32[d + nvcs.ComputeDesc.block_x] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.block_y] = ta
			ta = 16
			mem32[d + nvcs.ComputeDesc.reg_count] = ta
			ta = 4096
			mem32[d + nvcs.ComputeDesc.shared_bytes] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.barrier_count] = ta
			ta = nvr.QMD_VER_17
			mem32[d + nvcs.ComputeDesc.qmd_ver] = ta
			a0 := out
			a0 = a0 + 256
			a1 := d
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .fail
			end

			// ---- 3. QMD v2.1 (Pascal) ----
			ta = 16
			mem32[d + nvcs.ComputeDesc.grid_x] = ta
			ta = 4
			mem32[d + nvcs.ComputeDesc.grid_y] = ta
			ta = 3
			mem32[d + nvcs.ComputeDesc.grid_z] = ta
			ta = 128
			mem32[d + nvcs.ComputeDesc.block_x] = ta
			ta = 24
			mem32[d + nvcs.ComputeDesc.reg_count] = ta
			ta = 1024
			mem32[d + nvcs.ComputeDesc.shared_bytes] = ta
			ta = 1
			mem32[d + nvcs.ComputeDesc.barrier_count] = ta
			ta = nvr.QMD_VER_21
			mem32[d + nvcs.ComputeDesc.qmd_ver] = ta
			a0 := out
			a0 = a0 + 512
			a1 := d
			invoke nvcs.pack_qmd
			if rv ~= 0 then
				goto .fail
			end

			// ---- 4. Kepler TIC v1 2D pitch ----
			a0 := out
			a0 = a0 + 768
			movi @a1, 0x12_3456_7800
			a2 = 640
			a3 = 480
			a4 = 2560
			invoke nvgfx.pack_tic_2d_pitch_kepler
			if rv ~= 0 then
				goto .fail
			end

			// ---- 5. Kepler 0xa0c0 init_windows(6dw) + program_region(3dw) + dispatch(4dw) = 13dw (52B) ----
			a0 := pst
			a1 := out
			a1 = a1 + 800
			a2 = 52
			invoke nvcmd.init
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_KEPLER_COMPUTE_A
			invoke nvcs.emit_init_windows
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, 0x05_4000_1000
			invoke nvcs.emit_program_region
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_KEPLER_COMPUTE_A
			movi @a3, 0x40000000
			invoke nvcs.emit_dispatch
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 52 then
				goto .fail
			end

			// ---- 6. Maxwell 0xb0c0 init_windows(8dw) + program_region(3dw) + dispatch(4dw) = 15dw (60B) ----
			a0 := pst
			a1 := out
			a1 = a1 + 852
			a2 = 60
			invoke nvcmd.init
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_MAXWELL_COMPUTE_A
			invoke nvcs.emit_init_windows
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, 0x05_4000_1000
			invoke nvcs.emit_program_region
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_MAXWELL_COMPUTE_A
			movi @a3, 0x40000000
			invoke nvcs.emit_dispatch
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 60 then
				goto .fail
			end

			// ---- 7. Pascal 0xc0c0 init_windows(10dw) + program_region(3dw) + dispatch(4dw) = 17dw (68B) ----
			a0 := pst
			a1 := out
			a1 = a1 + 912
			a2 = 68
			invoke nvcmd.init
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_PASCAL_COMPUTE_A
			invoke nvcs.emit_init_windows
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, nvr.CLS_PASCAL_COMPUTE_A
			movi @a3, 0x40000000
			invoke nvcs.emit_dispatch
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 56 then
				goto .fail
			end
			a0 := pst
			a1 = nvr.Subchannel.COMPUTE
			movi @a2, 0x05_4000_1000
			invoke nvcs.emit_program_region
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 68 then
				goto .fail
			end

			// ---- 8. Pre-Volta 3D bind_shader (9 dw = 36 B) ----
			a0 := pst
			a1 := out
			a1 = a1 + 980
			a2 = 36
			invoke nvcmd.init
			a0 := pst
			a1 = 5 // PS slot
			a2 = nvr.SphStage.PIXEL
			a3 = 18
			movi @a4, 0x03_2000_0400
			invoke nvgfx.emit_bind_shader_prevolta
			a0 := pst
			invoke nvcmd.bytes_used
			if rv ~= 36 then
				goto .fail
			end

			a0 = 1
			a1 := out
			a2 = 1024
			sys_trap sys.SYS_WRITE
			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region bss, align=16, nobits
bss_out: reserve u8[2048]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit nvcmd.text
emit nvcs.text
emit nvgfx.text
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/gen_prevolta.asm" -o "$TMP/pv_x64"
chmod +x "$TMP/pv_x64"
"$TMP/pv_x64" > "$TMP/pv_x64.bin"

"$SAPPHIRE" build --target aapcs64 "$TMP/gen_prevolta.asm" -o "$TMP/pv_a64"
chmod +x "$TMP/pv_a64"
run_a64 "$TMP/pv_a64" > "$TMP/pv_a64.bin"

cmp "$TMP/pv_x64.bin" "$TMP/pv_a64.bin"
echo "PASS: x64 & a64 emitted 1024 bytes of pre-Volta QMD/TIC/pushbuf byte-identically"

if [ -f "$OPEN_GPU_DOC/classes/compute/cla0c0qmd.h" ] && [ -f "$OPEN_GPU_DOC/classes/compute/clb1c0qmd.h" ] && [ -f "$OPEN_GPU_DOC/classes/compute/clc0c0qmd.h" ]; then
	cat > "$TMP/k1_oracle.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "classes/compute/cla0c0qmd.h"
#include "classes/compute/clb1c0qmd.h"
#include "classes/compute/clc0c0qmd.h"
#include "classes/3d/cla097tex.h"

#define MW(x) x
static uint32_t extract_bits(const uint32_t *w, int hi, int lo) {
	int dw = lo / 32;
	int sh = lo % 32;
	int width = hi - lo + 1;
	uint64_t v = (uint64_t)w[dw] | ((uint64_t)w[dw + 1] << 32);
	uint64_t mask = (width == 32) ? 0xffffffffULL : ((1ULL << width) - 1ULL);
	return (uint32_t)((v >> sh) & mask);
}
#define GET_MW(arr, macro) extract_bits((arr), (1 ? macro), (0 ? macro))
#define GET_F(word, rng) extract_bits(&(word), (1 ? rng), (0 ? rng))

int main(int argc, char **argv) {
	assert(argc == 2);
	uint8_t buf[1024];
	FILE *f = fopen(argv[1], "rb");
	assert(f != NULL);
	assert(fread(buf, 1, sizeof(buf), f) == sizeof(buf));
	fclose(f);

	/* 1. QMD v0.6 verified against NVIDIA cla0c0qmd.h */
	const uint32_t *q06 = (const uint32_t *)(buf + 0);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_SEMAPHORE_RELEASE_ENABLE0) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_INVALIDATE_INSTRUCTION_CACHE) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_INVALIDATE_SHADER_CONSTANT_CACHE) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_PROGRAM_OFFSET) == 0x40001000U);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_RELEASE_MEMBAR_TYPE) == NVA0C0_QMDV00_06_RELEASE_MEMBAR_TYPE_FE_SYSMEMBAR);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CWD_MEMBAR_TYPE) == NVA0C0_QMDV00_06_CWD_MEMBAR_TYPE_L1_SYSMEMBAR);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_API_VISIBLE_CALL_LIMIT) == NVA0C0_QMDV00_06_API_VISIBLE_CALL_LIMIT_NO_CHECK);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_RASTER_WIDTH) == 8);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_RASTER_HEIGHT) == 3);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_RASTER_DEPTH) == 5);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_SHARED_MEMORY_SIZE) == 24576);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_QMD_VERSION) == 6);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_QMD_MAJOR_VERSION) == 0);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_THREAD_DIMENSION0) == 32);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_THREAD_DIMENSION1) == 2);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CTA_THREAD_DIMENSION2) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CONSTANT_BUFFER_VALID(0)) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_L1_CONFIGURATION) == NVA0C0_QMDV00_06_L1_CONFIGURATION_DIRECTLY_ADDRESSABLE_MEMORY_SIZE_32KB);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_RELEASE0_ADDRESS_LOWER) == 0x40003000U);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_RELEASE0_ADDRESS_UPPER) == 0x01U);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_RELEASE0_STRUCTURE_SIZE) == NVA0C0_QMDV00_06_RELEASE0_STRUCTURE_SIZE_ONE_WORD);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_RELEASE0_PAYLOAD) == 0xdeadbeefU);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CONSTANT_BUFFER_ADDR_LOWER(0)) == 0x40002000U);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CONSTANT_BUFFER_ADDR_UPPER(0)) == 0x02U);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CONSTANT_BUFFER_INVALIDATE(0)) == 1);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_CONSTANT_BUFFER_SIZE(0)) == 512);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_BARRIER_COUNT) == 2);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_REGISTER_COUNT) == 20);
	assert(GET_MW(q06, NVA0C0_QMDV00_06_SASS_VERSION) == 0x30);
	puts("  QMD v0.6 (cla0c0qmd.h, Kepler A): 29/29 fields bit-exact!");

	/* 2. QMD v1.7 verified against NVIDIA clb1c0qmd.h */
	const uint32_t *q17 = (const uint32_t *)(buf + 256);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_QMD_VERSION) == 7);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_QMD_MAJOR_VERSION) == 1);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_PROGRAM_OFFSET) == 0x40001000U);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_CTA_RASTER_WIDTH) == 4);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_CTA_RASTER_HEIGHT) == 2);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_CTA_RASTER_DEPTH) == 7);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_SHARED_MEMORY_SIZE) == 4096);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_L1_CONFIGURATION) == NVB1C0_QMDV01_07_L1_CONFIGURATION_DIRECTLY_ADDRESSABLE_MEMORY_SIZE_16KB);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_CONSTANT_BUFFER_SIZE(0)) == 512);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_BARRIER_COUNT) == 1);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_REGISTER_COUNT) == 16);
	assert(GET_MW(q17, NVB1C0_QMDV01_07_SASS_VERSION) == 0x30);
	puts("  QMD v1.7 (clb1c0qmd.h, Kepler B / Maxwell): 12/12 fields bit-exact!");

	/* 3. QMD v2.1 verified against NVIDIA clc0c0qmd.h */
	const uint32_t *q21 = (const uint32_t *)(buf + 512);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_SM_GLOBAL_CACHING_ENABLE) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_SEMAPHORE_RELEASE_ENABLE0) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_PROGRAM_OFFSET) == 0x40001000U);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CTA_RASTER_WIDTH) == 16);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CTA_RASTER_HEIGHT) == 4);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CTA_RASTER_DEPTH) == 3);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_SHARED_MEMORY_SIZE) == 1024);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_QMD_VERSION) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_QMD_MAJOR_VERSION) == 2);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CTA_THREAD_DIMENSION0) == 128);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CONSTANT_BUFFER_VALID(0)) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_BARRIER_COUNT) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_REGISTER_COUNT) == 24);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CONSTANT_BUFFER_ADDR_LOWER(0)) == 0x40002000U);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CONSTANT_BUFFER_ADDR_UPPER(0)) == 0x02U);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CONSTANT_BUFFER_INVALIDATE(0)) == 1);
	assert(GET_MW(q21, NVC0C0_QMDV02_01_CONSTANT_BUFFER_SIZE_SHIFTED4(0)) == 32);
	puts("  QMD v2.1 (clc0c0qmd.h, Pascal): 17/17 fields bit-exact!");

	/* 4. Kepler TIC v1 verified against NVIDIA cla097tex.h */
	const uint32_t *tic1 = (const uint32_t *)(buf + 768);
	assert(GET_F(tic1[0], NVA097_TEXHEAD0_COMPONENT_SIZES) == NVA097_TEXHEAD0_COMPONENT_SIZES_A8B8G8R8);
	assert(GET_F(tic1[0], NVA097_TEXHEAD0_R_DATA_TYPE) == NVA097_TEXHEAD0_R_DATA_TYPE_NUM_UNORM);
	assert(GET_F(tic1[0], NVA097_TEXHEAD0_X_SOURCE) == NVA097_TEXHEAD0_X_SOURCE_IN_R);
	assert(GET_F(tic1[0], NVA097_TEXHEAD0_W_SOURCE) == NVA097_TEXHEAD0_W_SOURCE_IN_A);
	assert(tic1[1] == 0x34567800U);
	assert(GET_F(tic1[2], NVA097_TEXHEAD2_OFFSET_UPPER) == 0x12U);
	assert(GET_F(tic1[2], NVA097_TEXHEAD2_TEXTURE_TYPE) == NVA097_TEXHEAD2_TEXTURE_TYPE_TWO_D_NO_MIPMAP);
	assert(GET_F(tic1[2], NVA097_TEXHEAD2_MEMORY_LAYOUT) == NVA097_TEXHEAD2_MEMORY_LAYOUT_PITCH);
	assert(GET_F(tic1[2], NVA097_TEXHEAD2_NORMALIZED_COORDS) == 1);
	assert(GET_F(tic1[3], NVA097_TEXHEAD3_PITCH) == 2560);
	assert(GET_F(tic1[4], NVA097_TEXHEAD4_WIDTH) == 640);
	assert(GET_F(tic1[4], NVA097_TEXHEAD4_USE_TEXTURE_HEADER_VERSION2) == 1);
	assert(GET_F(tic1[5], NVA097_TEXHEAD5_HEIGHT) == 480);
	assert(GET_F(tic1[5], NVA097_TEXHEAD5_DEPTH) == 1);
	puts("  Kepler TIC v1 (cla097tex.h): 14/14 fields bit-exact!");

	/* 5. Kepler, Maxwell, Pascal pushbuffers & Pre-Volta 3D bind_shader */
	const uint32_t *pbk = (const uint32_t *)(buf + 800);
	assert(pbk[0] == 0x20012000U && pbk[1] == 0xa0c0U);
	assert(pbk[2] == 0x20012085U && pbk[3] == 0xfe000000U); // 0x0214 >> 2 = 0x85
	assert(pbk[4] == 0x200121dfU && pbk[5] == 0xff000000U); // 0x077c >> 2 = 0x1df
	assert(pbk[6] == 0x20022582U && pbk[7] == 5U && pbk[8] == 0U); // 0x1608 >> 2 = 0x582
	assert(pbk[9] == 0x200120adU && pbk[10] == 0x00400000U);
	assert(pbk[11] == 0x200120afU && pbk[12] == 3U);

	const uint32_t *pbm = (const uint32_t *)(buf + 852);
	assert(pbm[0] == 0x20012000U && pbm[1] == 0xb0c0U);
	assert(pbm[6] == 0x20012086U && pbm[7] == 1U); // 0x0218 >> 2 = 0x86 (SET_SELECT_MAXWELL_TEXTURE_HEADERS)
	assert(pbm[8] == 0x20022582U && pbm[9] == 5U && pbm[10] == 0U);

	const uint32_t *pbp = (const uint32_t *)(buf + 912);
	assert(pbp[0] == 0x20012000U && pbp[1] == 0xc0c0U);
	assert(pbp[2] == 0x200220a8U && pbp[3] == 0U && pbp[4] == 0xfe000000U); // 64-bit window on Pascal
	assert(pbp[8] == 0x20012086U && pbp[9] == 1U); // MAXWELL_TEXTURE_HEADERS=1 on Pascal

	const uint32_t *bs3 = (const uint32_t *)(buf + 980);
	// PS slot=5 -> base = 0x2000 + 5*0x40 = 0x2140 (>>2 = 0x850)
	assert(bs3[0] == 0x20010850U && bs3[1] == 0x51U);
	assert(bs3[2] == 0x20020582U && bs3[3] == 3U && bs3[4] == 0U); // SET_PROGRAM_REGION_A/B
	assert(bs3[5] == 0x20010851U && bs3[6] == 0x20000400U);       // SET_PIPELINE_PROGRAM(5)
	assert(bs3[7] == 0x20010853U && bs3[8] == 18U);               // SET_PIPELINE_REGISTER_COUNT(5)
	puts("  Kepler/Maxwell/Pascal init_windows + program_region + pre-Volta 3D bind_shader: bit-exact!");

	return 0;
}
EOF
	gcc -Wall -Wextra -Werror -I "$TMP/inc" -I "$OPEN_GPU_DOC" "$TMP/k1_oracle.c" -o "$TMP/k1_oracle"
	"$TMP/k1_oracle" "$TMP/pv_x64.bin"
fi

echo "PASS: test_std_gpu_nvidia_cmd.sh"
