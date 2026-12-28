#!/usr/bin/env bash
# Offline by default: 6-ABI contract check + dual-arch VRS packing/sizing & PM4 encoding verification.
# --run [--all-gpus]: live GFX10.3 Per-Primitive VRS, HTILE Attachment VRS, Combiner (MIN/MAX/OVERRIDE)
# correctness and 512x512 paired benchmarks (21 rounds) on RX 6700 XT & Radeon 610M.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

run=0
all=0
for arg in "$@"; do
	case "$arg" in
		--run) run=1 ;;
		--all-gpus) all=1 ;;
		*) echo "usage: $0 [--run [--all-gpus]]" >&2; exit 2 ;;
	esac
done
if ((all && !run)); then
	echo '--all-gpus requires --run' >&2
	exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sap=${SAPPHIRE:-./sapphire}
hyd=${HYDRO:-./hydro}

# 1. Offline 6-ABI contract + lint + fmt verification on std/gpu/amd/vrs.hydro
"$sap" check --contracts --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/gpu/amd/vrs.hydro >/dev/null
echo 'PASS: 6-ABI contracts + lint + fmt (std/gpu/amd/vrs.hydro)'

# 2. Offline dual-arch (sysv_x64 + aapcs64) 0-byte import, packing, sizing, PM4 encoding & atomic rollback
cat > "$tmp/offline_vrs.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import_start:
import "std/gpu/amd/vrs.hydro" as vrs
import_end:
assert import_end - import_start == 0

emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rc @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, buf @ abi.s1

		addr.near @st, stream_mem
		addr.near @buf, pkt_buf

		// ---- pack_vrs_cntl ----
		// vertex=OVERRIDE(1), prim=MIN(2), htile=MAX(3), sample=SATURATE(4)
		// = 1 | (2 << 3) | (3 << 6) | (4 << 9) = 1 | 16 | 192 | 2048 = 2257 (0x8d1)
		a0 = vrs.Combiner.OVERRIDE
		a1 = vrs.Combiner.MIN
		a2 = vrs.Combiner.MAX
		a3 = vrs.Combiner.SATURATE
		invoke vrs.pack_vrs_cntl
		movi @t0:32, 0x8d1
		if rc:32 ~= t0:32 then
			a0 = 1
			goto .fail
		end

		// ---- pack_vrs_override ----
		// OVERRIDE(1), 2x2 (1, 1) -> 0x51
		a0 = vrs.Combiner.OVERRIDE
		a1 = vrs.RATE_2
		a2 = vrs.RATE_2
		invoke vrs.pack_vrs_override
		if rc:32 ~= 0x51 then
			a0 = 2
			goto .fail
		end

		// ---- pack_vtx_vrs_rate ----
		// (RATE_2, RATE_2) -> (1 << 2) | (1 << 4) = 0x14
		a0 = vrs.RATE_2
		a1 = vrs.RATE_2
		invoke vrs.pack_vtx_vrs_rate
		if rc:32 ~= 0x14 then
			a0 = 3
			goto .fail
		end

		// ---- pack_htile_vrs ----
		// Base 0xffffffff, rate=(1, 1) -> clears [11:10] & [7:6] (0x0cc0), sets (1<<6)|(1<<10) = 0x0440
		// 0xffffffff & ~0x0cc0 = 0xfffff33f; | 0x0440 = 0xfffff77f
		movi @a0:32, 0xffffffff
		a1 = vrs.RATE_2
		a2 = vrs.RATE_2
		invoke vrs.pack_htile_vrs
		movi @t0:32, 0xfffff77f
		if rc:32 ~= t0:32 then
			a0 = 4
			goto .fail
		end

		// ---- htile_vrs_bytes ----
		a0 = 0
		a1 = 512
		invoke vrs.htile_vrs_bytes
		if rc ~= 0 then
			a0 = 5
			goto .fail
		end
		a0 = 512
		a1 = 512
		invoke vrs.htile_vrs_bytes
		movi @t0, 65536
		if rc ~= t0 then
			a0 = 6
			goto .fail
		end
		a0 = 2048
		a1 = 2048
		invoke vrs.htile_vrs_bytes
		movi @t0, 262144
		if rc ~= t0 then
			a0 = 7
			goto .fail
		end
		movi @a0:32, 16385
		a1 = 64
		invoke vrs.htile_vrs_bytes
		if rc ~= 0 then
			a0 = 8
			goto .fail
		end

		// ---- emit_vrs_cntl + emit_vrs_override + emit_vrs_per_prim_enable + emit_vrs_per_prim_disable ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1:32, 0x0c1
		invoke vrs.emit_vrs_cntl
		if rc ~= 1 then
			a0 = 10
			goto .fail
		end
		a0 := st
		a1 = vrs.Combiner.MAX
		a2 = vrs.RATE_2
		a3 = vrs.RATE_1
		invoke vrs.emit_vrs_override
		if rc ~= 1 then
			a0 = 11
			goto .fail
		end
		a0 := st
		a1 = 0
		a2 = 1
		invoke vrs.emit_vrs_per_prim_enable
		if rc ~= 1 then
			a0 = 12
			goto .fail
		end
		a0 := st
		invoke vrs.emit_vrs_per_prim_disable
		if rc ~= 1 then
			a0 = 13
			goto .fail
		end
		// 3 + 3 + 9 + 9 = 24 dwords
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 24 then
			a0 = 14
			goto .fail
		end
		// Check PA_CL_VRS_CNTL value = 0x0c1
		t0:32 = mem32[buf + 8]
		if t0:32 ~= 0x0c1 then
			a0 = 15
			goto .fail
		end
		// Check DB_VRS_OVERRIDE_CNTL value = 3 | (1 << 4) = 0x13
		t0:32 = mem32[buf + 20]
		if t0:32 ~= 0x13 then
			a0 = 16
			goto .fail
		end
		// Check PA_CL_VS_OUT_CNTL has USE_VTX_VRS_RATE (bit 28)
		t0:32 = mem32[buf + 32]
		movi @t1:32, vrs.VS_OUT_VRS_FLAGS
		if t0:32 ~= t1:32 then
			a0 = 17
			goto .fail
		end
		// Check SPI_SHADER_POS_FORMAT = POS0_POS1 (0x44)
		t0:32 = mem32[buf + 44]
		if t0:32 ~= vrs.POS_FORMAT_POS0_POS1 then
			a0 = 18
			goto .fail
		end
		// Check VGT_PRIMITIVEID_EN = 1
		t0:32 = mem32[buf + 56]
		if t0:32 ~= 1 then
			a0 = 19
			goto .fail
		end

		// ---- emit_htile_vrs_enable ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000010234560000
		a2 = 0
		movi @a3:32, ag3d.Z_32_FLOAT | (24 << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK
		invoke vrs.emit_htile_vrs_enable
		if rc ~= 1 then
			a0 = 20
			goto .fail
		end
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 15 then
			a0 = 21
			goto .fail
		end
		// Check DB_HTILE_SURFACE has VRS_HTILE_ENCODING = 2 << 19 (0x100000)
		t0:32 = mem32[buf + 32]
		movi @t1:32, 2 << ag3d.DB_HTILE_SURFACE_VRS_HTILE_ENCODING_SHIFT
		if t0:32 ~= t1:32 then
			a0 = 22
			goto .fail
		end
		// Check DB_Z_INFO has TILE_SURFACE_ENABLE (1 << 29)
		t0:32 = mem32[buf + 56]
		movi @t1:32, ag3d.DB_Z_INFO_TILE_SURFACE_ENABLE_MASK
		t0:32 &= t1:32
		if t0:32 == 0 then
			a0 = 23
			goto .fail
		end

		// ---- Atomic rollback & unaligned VA rejection ----
		a0 := st
		a1 := buf
		a2 = 10
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000000100010000
		a2 = 0
		a3 = 0
		invoke vrs.emit_htile_vrs_enable
		if rc ~= 0 then
			a0 = 30
			goto .fail
		end
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 0 then
			a0 = 31
			goto .fail
		end
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000000100010080
		a2 = 0
		a3 = 0
		invoke vrs.emit_htile_vrs_enable
		if rc ~= 0 then
			a0 = 32
			goto .fail
		end

		a0 = 0
		.fail:
		invoke proc.exit
	end

emit proc.text
emit pm4.text
emit vrs.text
align 4096
text_end:
stream_mem = text_end
pkt_buf = stream_mem + 64
bss_end = pkt_buf + 4096
ASM

"$sap" build -t sysv_x64 "$tmp/offline_vrs.asm" -o "$tmp/offline_x64"
"$sap" build -t aapcs64 "$tmp/offline_vrs.asm" -o "$tmp/offline_a64"
chmod +x "$tmp/offline_x64" "$tmp/offline_a64"
run_x64 "$tmp/offline_x64"
if ((A64_CAN_RUN)); then
	run_a64 "$tmp/offline_a64"
fi
echo 'PASS: dual-arch (sysv_x64 + aapcs64) 0-byte import, VRS packing/sizing, PM4 encoding & atomic rollback'

((run)) || exit 0

# 3. Live dual-GPU Per-Primitive VRS, HTILE Attachment VRS, Combiners & 512x512 paired benchmarks
cat > "$tmp/gpu_ffi.asm" <<'FFI'
module_version 1, 0, 0
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx

// hydro: function pm4_init(st: *apm4.AmdPm4Stream, buf: *u32, cap: u64): *apm4.AmdPm4Stream
contract pm4_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function pm4_len_bytes(st: *const apm4.AmdPm4Stream): u64
contract pm4_len_bytes
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function pm4_pad_align(st: *apm4.AmdPm4Stream, align_dw: u64): i64
contract pm4_pad_align
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function pm4_acquire_mem(st: *apm4.AmdPm4Stream, gcr: u32, sh: u32): i64
contract pm4_acquire_mem
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function pm4_set_context_reg1(st: *apm4.AmdPm4Stream, reg: u32, val: u32): i64
contract pm4_set_context_reg1
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function gfx_emit_draw(st: *apm4.AmdPm4Stream, desc: *const agfx.AmdGfxDrawDesc): i64
contract gfx_emit_draw
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function gfx_emit_draw_fast(st: *apm4.AmdPm4Stream, vs_u: u64, fs_u: u64, cnt: u32, idx: u64): i64
contract gfx_emit_draw_fast
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function gfx_end_pass(st: *apm4.AmdPm4Stream, ts_va: u64): i64
contract gfx_end_pass
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16
pm4_init:
	do
		tail_invoke apm4.init
	end
pm4_len_bytes:
	do
		tail_invoke apm4.len_bytes
	end
pm4_pad_align:
	do
		tail_invoke apm4.emit_pad_align
	end
pm4_acquire_mem:
	do
		tail_invoke apm4.emit_acquire_mem
	end
pm4_set_context_reg1:
	do
		tail_invoke apm4.emit_set_context_reg1
	end
gfx_emit_draw:
	do
		tail_invoke agfx.emit_draw
	end
gfx_emit_draw_fast:
	do
		tail_invoke agfx.emit_draw_fast
	end
gfx_end_pass:
	do
		tail_invoke agfx.emit_end_pass
	end
end
FFI

cat > "$tmp/live_probe.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/gpu/types.asm" as gt
import "std/gpu/backend/amd_drm.asm" as gpu
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/amd/vrs.hydro" as vrs
import "std/os/time.asm" as clock
import "gpu_ffi.asm" as ffi

const W: u32 = 512
const H: u32 = 512
const PIXELS: usize = 262144
const SURF_BYTES: u64 = 1048576
const BENCH_WARMUP: u32 = 5
const BENCH_ROUNDS: u32 = 21

const COMB_PASSTHRU: u32 = 0
const COMB_OVERRIDE: u32 = 1
const COMB_MIN: u32 = 2
const COMB_MAX: u32 = 3

// Classified shading rate codes returned by classify_box:
//   1 = exact 1x1, 2 = exact 2x1, 3 = exact 1x2, 4 = exact 2x2, 0 = mixed/unexpected
const CLASS_MIXED: u32 = 0
const CLASS_1X1: u32 = 1
const CLASS_2X1: u32 = 2
const CLASS_1X2: u32 = 3
const CLASS_2X2: u32 = 4

export struct Report
	device_id:        u32
	per_prim_left:    u32
	per_prim_right:   u32
	htile_top:        u32
	htile_bot:        u32
	comb_max_top:     u32
	comb_max_bot:     u32
	comb_min_top:     u32
	comb_min_bot:     u32
	ovr_max_top:      u32
	ovr_max_bot:      u32
	ovr_min_top:      u32
	ovr_min_bot:      u32
	reserved:         u32
	per_prim_pairs:   [42]u64
	htile_pairs:      [42]u64
end

region text

function write_vtx(dst: *u32, idx: usize, x: f32, y: f32, vrs_word: u32)
	local fp = dst as *f32
	local o = idx * 8
	fp[o + 0] = x
	fp[o + 1] = y
	fp[o + 2] = 0.5
	fp[o + 3] = 1.0
	// Screen coords in [0..512] passed through param0.xy
	fp[o + 4] = (x + 1.0) * 256.0
	fp[o + 5] = (y + 1.0) * 256.0
	// Raw u32 VRS rate word in param0.z (v14) for patched `exp pos1`
	dst[o + 6] = vrs_word
	fp[o + 7] = 1.0
end

function write_fs_tri(dst: *u32, vrs_word: u32)
	// Fullscreen triangle covering [-1, 1] x [-1, 1]
	write_vtx(dst, 0, -1.0, -1.0, vrs_word)
	write_vtx(dst, 1,  3.0, -1.0, vrs_word)
	write_vtx(dst, 2, -1.0,  3.0, vrs_word)
end

function write_two_tris(dst: *u32, left_vrs: u32, right_vrs: u32)
	// Triangle 0 (left):  (-1, -1), (0, 0), (-1, 1) -> interior x in [16..112], y in [160..352]
	write_vtx(dst, 0, -1.0, -1.0, left_vrs)
	write_vtx(dst, 1,  0.0,  0.0, left_vrs)
	write_vtx(dst, 2, -1.0,  1.0, left_vrs)
	// Triangle 1 (right): (1, -1), (1, 1), (0, 0) -> interior x in [400..496], y in [160..352]
	write_vtx(dst, 3,  1.0, -1.0, right_vrs)
	write_vtx(dst, 4,  1.0,  1.0, right_vrs)
	write_vtx(dst, 5,  0.0,  0.0, right_vrs)
end

function copy_code(dst: *u8, src: *const u8, n: usize)
	for i in 0 ..< n do
		dst[i] = src[i]
	end
end

// Patch RDNA2 pos_col_vs binary to add `exp pos1, v15, v14, v15, v15 done` (VRS rate in pos1.y)
// Finds `0xf80008cf, 0x0b0a0908` (exp pos0, v8..v11 done), clears DONE (bit 11 -> 0xf80000cf),
// and inserts `0xf80008df, 0x0f0f0e0f` (exp pos1, v15, v14, v15, v15 done) immediately after.
function patch_vs_pos1(dst: *u32, src: *const u32, n_bytes: usize): i32
	local n_dw = n_bytes >> 2
	if n_dw < 3 then return 0 end
	local pos: usize = 0
	local found: i32 = 0
	for i in 0 ..< n_dw - 1 do
		if src[i] == 0xf80008cf and src[i + 1] == 0x0b0a0908 then
			pos = i
			found = 1
			break
		end
	end
	if found == 0 then return 0 end
	for i in 0 ..< pos do
		dst[i] = src[i]
	end
	dst[pos + 0] = 0xf80000cf
	dst[pos + 1] = 0x0b0a0908
	dst[pos + 2] = 0xf80008df
	dst[pos + 3] = 0x0f0f0e0f
	for i in pos + 2 ..< n_dw do
		dst[i + 2] = src[i]
	end
	return 1
end

// Classify every 2x2 pixel quad in [x0, x1) x [y0, y1) (even coordinates).
// Also checks no pixel is still poisoned (0xdeadbeef).
function classify_box(px: *const u32, x0: u32, y0: u32, x1: u32, y1: u32): u32
	local total: u32 = 0
	local h_same: u32 = 0
	local v_same: u32 = 0
	local d_same: u32 = 0
	local y = y0
	while y < y1 do
		local r0 = (y as usize) * (W as usize)
		local r1 = ((y + 1) as usize) * (W as usize)
		local x = x0
		while x < x1 do
			local p00 = px[r0 + (x as usize)]
			local p10 = px[r0 + ((x + 1) as usize)]
			local p01 = px[r1 + (x as usize)]
			local p11 = px[r1 + ((x + 1) as usize)]
			if p00 == 0xdeadbeef or p10 == 0xdeadbeef or p01 == 0xdeadbeef or p11 == 0xdeadbeef then
				return CLASS_MIXED
			end
			if p00 == p10 then h_same = h_same + 1 end
			if p00 == p01 then v_same = v_same + 1 end
			if p00 == p11 then d_same = d_same + 1 end
			total = total + 1
			x = x + 2
		end
		y = y + 2
	end
	if total == 0 then return CLASS_MIXED end
	if h_same == 0 and v_same == 0 then return CLASS_1X1 end
	if h_same == total and v_same == 0 then return CLASS_2X1 end
	if h_same == 0 and v_same == total then return CLASS_1X2 end
	if h_same == total and v_same == total and d_same == total then return CLASS_2X2 end
	return CLASS_MIXED
end

function submit_gfx_wait(dev: *gpu.GpuDevice, ib: *gt.GpuSlab, st: *apm4.AmdPm4Stream, elapsed: *u64): i32
	if ffi.pm4_pad_align(st, 8) ~= 1 then return 101 end
	local cb: gt.GpuCmdBuf = { ib_gpu_va = ib.gpu_va, ib_cpu_va = ib.cpu_va, ib_cap_bytes = ib.size, cursor_bytes = ffi.pm4_len_bytes(st), ..0 }
	local fence: gt.GpuFence
	local t0 = clock.clock_monotonic_ns()
	if gpu.submit_queue(dev, &cb, gt.GPU_QUEUE_GFX, 0, &fence) ~= gt.GPU_OK then return 102 end
	if gpu.wait_fence(dev, &fence, 0xffffffffffffffff) ~= gt.GPU_OK then return 103 end
	local t1 = clock.clock_monotonic_ns()
	if elapsed ~= (0 as *u64) then
		if t1 > t0 then elapsed[0] = t1 - t0 else elapsed[0] = 1 end
	end
	return 0
end

function fill_htile_split(dst: *u32, top_word: u32, bot_word: u32)
	// 512x512 = 64x64 8x8 tiles = 4096 dwords (top 32 rows = 2048 dwords, bottom 32 rows = 2048 dwords)
	for i in 0 ..< 2048 do
		dst[i] = top_word
	end
	for i in 2048 ..< 4096 do
		dst[i] = bot_word
	end
end

function fill_htile_uniform(dst: *u32, word: u32)
	for i in 0 ..< 4096 do
		dst[i] = word
	end
end

export function run(path: u64, shaders: *const u64, rep: *Report): i32
	local dev: gpu.GpuDevice
	if gpu.dev_open_path(&dev, path) ~= gt.GPU_OK then return 10 end
	defer gpu.dev_close(&dev)
	rep.device_id = dev.info.device_id

	local mem_rw: u32 = gt.GPU_MEM_DEVICE_LOCAL | gt.GPU_MEM_HOST_VISIBLE
	local ib: gt.GpuSlab
	local sh_slab: gt.GpuSlab
	local vb_slab: gt.GpuSlab
	local color_lin: gt.GpuSlab
	local depth_buf: gt.GpuSlab
	local htile_split: gt.GpuSlab
	local htile_1x1: gt.GpuSlab
	local htile_2x2: gt.GpuSlab

	if gpu.slab_alloc(&dev, 65536, gt.GPU_MEM_HOST_VISIBLE, &ib) ~= gt.GPU_OK then return 11 end
	defer gpu.slab_free(&dev, &ib)
	if gpu.slab_alloc(&dev, 65536, mem_rw, &sh_slab) ~= gt.GPU_OK then return 12 end
	defer gpu.slab_free(&dev, &sh_slab)
	if gpu.slab_alloc(&dev, 65536, mem_rw, &vb_slab) ~= gt.GPU_OK then return 13 end
	defer gpu.slab_free(&dev, &vb_slab)
	if gpu.slab_alloc(&dev, SURF_BYTES, mem_rw, &color_lin) ~= gt.GPU_OK then return 14 end
	defer gpu.slab_free(&dev, &color_lin)
	if gpu.slab_alloc(&dev, SURF_BYTES, mem_rw, &depth_buf) ~= gt.GPU_OK then return 15 end
	defer gpu.slab_free(&dev, &depth_buf)
	local htile_sz = vrs.htile_vrs_bytes(W, H)
	if htile_sz == 0 then return 16 end
	if gpu.slab_alloc(&dev, htile_sz, mem_rw, &htile_split) ~= gt.GPU_OK then return 17 end
	defer gpu.slab_free(&dev, &htile_split)
	if gpu.slab_alloc(&dev, htile_sz, mem_rw, &htile_1x1) ~= gt.GPU_OK then return 18 end
	defer gpu.slab_free(&dev, &htile_1x1)
	if gpu.slab_alloc(&dev, htile_sz, mem_rw, &htile_2x2) ~= gt.GPU_OK then return 19 end
	defer gpu.slab_free(&dev, &htile_2x2)

	// Upload RDNA2 shaders:
	//   +0:     plain pos_col_vs
	//   +4096:  patched pos_col_vs with `exp pos1, v14, v14, v14, v14 done`
	//   +8192:  vrs_probe_fs (per-pixel varying RGB)
	//   +12288: vrs_bench_fs (heavy ALU fragment shader for VRS speedup benchmark)
	copy_code(sh_slab.cpu_va as *u8, shaders[0] as *const u8, shaders[1] as usize)
	if patch_vs_pos1((sh_slab.cpu_va + 4096) as *u32, shaders[0] as *const u32, shaders[1] as usize) ~= 1 then return 20 end
	copy_code((sh_slab.cpu_va + 8192) as *u8, shaders[2] as *const u8, shaders[3] as usize)
	copy_code((sh_slab.cpu_va + 12288) as *u8, shaders[4] as *const u8, shaders[5] as usize)

	local vs_plain_va = sh_slab.gpu_va
	local vs_pos1_va = sh_slab.gpu_va + 4096
	local fs_probe_va = sh_slab.gpu_va + 8192
	local fs_bench_va = sh_slab.gpu_va + 12288

	// Populate VBs in vb_slab:
	//   +0:     two triangles in 1 draw call (Tri0 left = 1x1, Tri1 right = 2x2)
	//   +256:   fullscreen triangle (vrs_word = 1x1)
	//   +512:   fullscreen triangle (vrs_word = 2x2)
	//   +768:   fullscreen triangle (vrs_word = 2x1)
	local rate_1x1 = vrs.pack_vtx_vrs_rate(vrs.RATE_1, vrs.RATE_1)
	local rate_2x1 = vrs.pack_vtx_vrs_rate(vrs.RATE_2, vrs.RATE_1)
	local rate_2x2 = vrs.pack_vtx_vrs_rate(vrs.RATE_2, vrs.RATE_2)
	write_two_tris(vb_slab.cpu_va as *u32, rate_1x1, rate_2x2)
	write_fs_tri((vb_slab.cpu_va + 256) as *u32, rate_1x1)
	write_fs_tri((vb_slab.cpu_va + 512) as *u32, rate_2x2)
	write_fs_tri((vb_slab.cpu_va + 768) as *u32, rate_2x1)

	local vb_two_tris = vb_slab.gpu_va
	local vb_fs_1x1 = vb_slab.gpu_va + 256
	local vb_fs_2x2 = vb_slab.gpu_va + 512
	local vb_fs_2x1 = vb_slab.gpu_va + 768

	// Populate HTILE buffers:
	//   htile_split: top half = 1x1, bottom half = 2x2
	//   htile_1x1:   all 1x1
	//   htile_2x2:   all 2x2
	local hw_1x1 = vrs.pack_htile_vrs(vrs.HTILE_VRS_BASE_Z1, vrs.RATE_1, vrs.RATE_1)
	local hw_2x2 = vrs.pack_htile_vrs(vrs.HTILE_VRS_BASE_Z1, vrs.RATE_2, vrs.RATE_2)
	fill_htile_split(htile_split.cpu_va as *u32, hw_1x1, hw_2x2)
	fill_htile_uniform(htile_1x1.cpu_va as *u32, hw_1x1)
	fill_htile_uniform(htile_2x2.cpu_va as *u32, hw_2x2)

	// Initialize depth_buf to 1.0f so depth test passes cleanly
	local depth_px = depth_buf.cpu_va as *u32
	for i in 0 ..< PIXELS do
		depth_px[i] = 0x3f800000
	end

	local z_info_base: u32 = ag3d.Z_32_FLOAT | (apm4r.ADDR_SW_64KB_Z_X << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK
	local st: apm4.AmdPm4Stream
	local lin_px = color_lin.cpu_va as *u32

	// =========================================================================
	// TEST 1: Per-Primitive VRS (2 triangles in 1 draw call: Left=1x1, Right=2x2)
	// =========================================================================
	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	local d1: agfx.AmdGfxDrawDesc = {
		color_gpu_va = color_lin.gpu_va,
		width = W, height = H,
		vs_gpu_va = vs_pos1_va, vs_vgprs = 32, vs_num_params = 1,
		fs_gpu_va = fs_probe_va, fs_vgprs = 32,
		vb_gpu_va = vb_two_tris, vb_stride = 32, vertex_count = 6,
		draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
		..0
	}
	if ffi.gfx_emit_draw(&st, &d1) ~= 1 then return 30 end
	if vrs.emit_vrs_per_prim_enable(&st, 0, 0) ~= 1 then return 31 end
	local cntl_vtx = vrs.pack_vrs_cntl(COMB_OVERRIDE, COMB_PASSTHRU, COMB_PASSTHRU, COMB_PASSTHRU)
	if vrs.emit_vrs_cntl(&st, cntl_vtx) ~= 1 then return 32 end
	if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 33 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 34 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 35 end
	local rc1 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc1 ~= 0 then return rc1 end
	rep.per_prim_left = classify_box(lin_px as *const u32, 16, 160, 112, 352)
	rep.per_prim_right = classify_box(lin_px as *const u32, 400, 160, 496, 352)

	// =========================================================================
	// TEST 2: Attachment / Image-Based VRS (HTILE split: Top=1x1, Bottom=2x2)
	// =========================================================================
	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	if ffi.pm4_acquire_mem(&st, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV, 0) ~= 1 then return 40 end
	local d2: agfx.AmdGfxDrawDesc = {
		color_gpu_va = color_lin.gpu_va,
		width = W, height = H,
		depth_gpu_va = depth_buf.gpu_va,
		vs_gpu_va = vs_plain_va, vs_vgprs = 32, vs_num_params = 1,
		fs_gpu_va = fs_probe_va, fs_vgprs = 32,
		vb_gpu_va = vb_fs_1x1, vb_stride = 32, vertex_count = 3,
		draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH | agfx.AMD_GFX_DRAW_DEPTH_NO_WRITE,
		..0
	}
	if ffi.gfx_emit_draw(&st, &d2) ~= 1 then return 41 end
	if vrs.emit_htile_vrs_enable(&st, htile_split.gpu_va, 0, z_info_base) ~= 1 then return 42 end
	local cntl_htile = vrs.pack_vrs_cntl(COMB_PASSTHRU, COMB_PASSTHRU, COMB_OVERRIDE, COMB_PASSTHRU)
	if vrs.emit_vrs_cntl(&st, cntl_htile) ~= 1 then return 43 end
	if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 44 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 45 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 46 end
	local rc2 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc2 ~= 0 then return rc2 end
	rep.htile_top = classify_box(lin_px as *const u32, 16, 16, 496, 240)
	rep.htile_bot = classify_box(lin_px as *const u32, 16, 272, 496, 496)

	// =========================================================================
	// TEST 3A: Combiner MAX (VS=2x1 + HTILE={Top:1x1, Bot:2x2} -> {Top:2x1, Bot:2x2})
	// =========================================================================
	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	local d3: agfx.AmdGfxDrawDesc = {
		color_gpu_va = color_lin.gpu_va,
		width = W, height = H,
		depth_gpu_va = depth_buf.gpu_va,
		vs_gpu_va = vs_pos1_va, vs_vgprs = 32, vs_num_params = 1,
		fs_gpu_va = fs_probe_va, fs_vgprs = 32,
		vb_gpu_va = vb_fs_2x1, vb_stride = 32, vertex_count = 3,
		draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH | agfx.AMD_GFX_DRAW_DEPTH_NO_WRITE,
		..0
	}
	if ffi.gfx_emit_draw(&st, &d3) ~= 1 then return 50 end
	if vrs.emit_vrs_per_prim_enable(&st, 0, 0) ~= 1 then return 51 end
	if vrs.emit_htile_vrs_enable(&st, htile_split.gpu_va, 0, z_info_base) ~= 1 then return 52 end
	local cntl_max = vrs.pack_vrs_cntl(COMB_OVERRIDE, COMB_PASSTHRU, COMB_MAX, COMB_PASSTHRU)
	if vrs.emit_vrs_cntl(&st, cntl_max) ~= 1 then return 53 end
	if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 54 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 55 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 56 end
	local rc3 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc3 ~= 0 then return rc3 end
	rep.comb_max_top = classify_box(lin_px as *const u32, 16, 16, 496, 240)
	rep.comb_max_bot = classify_box(lin_px as *const u32, 16, 272, 496, 496)

	// =========================================================================
	// TEST 3B: Combiner MIN (VS=2x1 + HTILE={Top:1x1, Bot:2x2} -> {Top:1x1, Bot:2x1})
	// =========================================================================
	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	if ffi.gfx_emit_draw(&st, &d3) ~= 1 then return 60 end
	if vrs.emit_vrs_per_prim_enable(&st, 0, 0) ~= 1 then return 61 end
	if vrs.emit_htile_vrs_enable(&st, htile_split.gpu_va, 0, z_info_base) ~= 1 then return 62 end
	local cntl_min = vrs.pack_vrs_cntl(COMB_OVERRIDE, COMB_PASSTHRU, COMB_MIN, COMB_PASSTHRU)
	if vrs.emit_vrs_cntl(&st, cntl_min) ~= 1 then return 63 end
	if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 64 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 65 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 66 end
	local rc4 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc4 ~= 0 then return rc4 end
	rep.comb_min_top = classify_box(lin_px as *const u32, 16, 16, 496, 240)
	rep.comb_min_bot = classify_box(lin_px as *const u32, 16, 272, 496, 496)

	// =========================================================================
	// TEST 3C: Draw-Level DB_VRS_OVERRIDE_CNTL MAX/MIN + HTILE={Top:1x1, Bot:2x2}
	// =========================================================================
	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	if ffi.gfx_emit_draw(&st, &d2) ~= 1 then return 70 end
	if vrs.emit_htile_vrs_enable(&st, htile_split.gpu_va, 0, z_info_base) ~= 1 then return 71 end
	if vrs.emit_vrs_cntl(&st, cntl_htile) ~= 1 then return 72 end
	if vrs.emit_vrs_override(&st, COMB_MAX, vrs.RATE_2, vrs.RATE_1) ~= 1 then return 73 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 74 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 75 end
	local rc5 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc5 ~= 0 then return rc5 end
	rep.ovr_max_top = classify_box(lin_px as *const u32, 16, 16, 496, 240)
	rep.ovr_max_bot = classify_box(lin_px as *const u32, 16, 272, 496, 496)

	for i in 0 ..< PIXELS do lin_px[i] = 0xdeadbeef end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	if ffi.gfx_emit_draw(&st, &d2) ~= 1 then return 80 end
	if vrs.emit_htile_vrs_enable(&st, htile_split.gpu_va, 0, z_info_base) ~= 1 then return 81 end
	if vrs.emit_vrs_cntl(&st, cntl_htile) ~= 1 then return 82 end
	if vrs.emit_vrs_override(&st, COMB_MIN, vrs.RATE_2, vrs.RATE_1) ~= 1 then return 83 end
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 84 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 85 end
	local rc6 = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc6 ~= 0 then return rc6 end
	rep.ovr_min_top = classify_box(lin_px as *const u32, 16, 16, 496, 240)
	rep.ovr_min_bot = classify_box(lin_px as *const u32, 16, 272, 496, 496)

	// =========================================================================
	// BENCHMARK 1: Per-Primitive VRS 2x2 vs 1x1 (512x512, 21 paired rounds)
	// =========================================================================
	for round in 0 ..< BENCH_WARMUP + BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((round + (slot as u32)) & 1) as usize
			ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
			local vb_cur = vb_fs_2x2
			if mode == 1 then vb_cur = vb_fs_1x1 end
			local bd: agfx.AmdGfxDrawDesc = {
				color_gpu_va = color_lin.gpu_va,
				width = W, height = H,
				vs_gpu_va = vs_pos1_va, vs_vgprs = 32, vs_num_params = 1,
				fs_gpu_va = fs_bench_va, fs_vgprs = 32,
				vb_gpu_va = vb_cur, vb_stride = 32, vertex_count = 3,
				draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
				..0
			}
			if ffi.gfx_emit_draw(&st, &bd) ~= 1 then return 90 end
			if vrs.emit_vrs_per_prim_enable(&st, 0, 0) ~= 1 then return 91 end
			if vrs.emit_vrs_cntl(&st, cntl_vtx) ~= 1 then return 92 end
			if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 93 end
			for k in 0 ..< 16 do
				if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 94 end
			end
			if ffi.gfx_end_pass(&st, 0) ~= 1 then return 95 end
			local elapsed: u64 = 0
			local rcb = submit_gfx_wait(&dev, &ib, &st, &elapsed)
			if rcb ~= 0 then return rcb end
			if round >= BENCH_WARMUP then
				rep.per_prim_pairs[((round - BENCH_WARMUP) as usize) * 2 + mode] = elapsed
			end
		end
	end

	// =========================================================================
	// BENCHMARK 2: HTILE Attachment VRS 2x2 vs 1x1 (512x512, 21 paired rounds)
	// =========================================================================
	for round in 0 ..< BENCH_WARMUP + BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((round + (slot as u32)) & 1) as usize
			ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
			local h_va = htile_2x2.gpu_va
			if mode == 1 then h_va = htile_1x1.gpu_va end
			local bd2: agfx.AmdGfxDrawDesc = {
				color_gpu_va = color_lin.gpu_va,
				width = W, height = H,
				depth_gpu_va = depth_buf.gpu_va,
				vs_gpu_va = vs_plain_va, vs_vgprs = 32, vs_num_params = 1,
				fs_gpu_va = fs_bench_va, fs_vgprs = 32,
				vb_gpu_va = vb_fs_1x1, vb_stride = 32, vertex_count = 3,
				draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH | agfx.AMD_GFX_DRAW_DEPTH_NO_WRITE,
				..0
			}
			if ffi.gfx_emit_draw(&st, &bd2) ~= 1 then return 96 end
			if vrs.emit_htile_vrs_enable(&st, h_va, 0, z_info_base) ~= 1 then return 97 end
			if vrs.emit_vrs_cntl(&st, cntl_htile) ~= 1 then return 98 end
			if vrs.emit_vrs_override(&st, COMB_PASSTHRU, 0, 0) ~= 1 then return 99 end
			for k in 0 ..< 16 do
				if ffi.gfx_emit_draw_fast(&st, 0, 0, 3, 0) ~= 1 then return 100 end
			end
			if ffi.gfx_end_pass(&st, 0) ~= 1 then return 104 end
			local elapsed: u64 = 0
			local rcb2 = submit_gfx_wait(&dev, &ib, &st, &elapsed)
			if rcb2 ~= 0 then return rcb2 end
			if round >= BENCH_WARMUP then
				rep.htile_pairs[((round - BENCH_WARMUP) as usize) * 2 + mode] = elapsed
			end
		end
	end

	return 0
end
end
HYDRO

"$hyd" compile -t portable --reproducible "$tmp/live_probe.hydro" -o "$tmp/live_probe.asm"

cat > "$tmp/live_host.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/proc.asm" as proc
import "std/os/io.asm" as io
import "std/os/time.asm" as clock
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu
import "std/gpu/backend/amd_drm.asm" as gpu
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/amd/vrs.hydro" as vrs
import "gpu_ffi.asm" as ffi
import "live_probe.asm" as probe

shader vertex pos_col_vs
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = in_pos.z
	v7 = in_pos.w
	v8 = in_col.x
	v9 = in_col.y
	v10 = in_col.z
	v11 = in_col.w
	end_shader
end

// Per-pixel varying fragment shader:
//   R = ((u32(x) & 63) << 2) / 255.0
//   G = ((u32(y) & 63) << 2) / 255.0
//   B = 0.5, A = 1.0
shader fragment vrs_probe_fs
	mrt 0, rgba
	v4 = bary(0)
	v5 = bary_last(1)
	v6 = f32_to_u32(v4)
	v7 = f32_to_u32(v5)
	v6 = v6 & 63
	v7 = v7 & 63
	v6 = v6 << 2
	v7 = v7 << 2
	v0 = u32_to_f32(v6)
	v1 = u32_to_f32(v7)
	v8 = 0.0039215689
	v0 = fmul(v0, v8)
	v1 = fmul(v1, v8)
	v2 = 0.5
	v3 = 1.0
	end_shader
end

// Heavy ALU fragment shader for VRS throughput benchmark (64 iterations x 4 FMAs = 256 FMAs/frag)
shader fragment vrs_bench_fs
	mrt 0, rgba
	v4 = bary(0)
	v5 = bary_last(1)
	v6 = 0.001953125
	v0 = fmul(v4, v6)
	v1 = fmul(v5, v6)
	v7 = 0.999871
	v8 = 0.00037
	v9 = 0.5
	v10 = 0
	v11 = 64
	while u32 v10 < v11 do
		v0 = fma(v0, v7, v8)
		v1 = fma(v1, v7, v0)
		v9 = fma(v9, v7, v1)
		v0 = fma(v9, v7, v8)
		v10 = v10 + 1
	end
	v2 = v9
	v3 = 1.0
	end_shader
end

emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	mov rdi, [rsp + 16]
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rc @ abi.ret0
		if a0 == 0 then
			a0 = 2
			invoke proc.exit
		end
		addr.near @a1, shaders_tbl
		addr.near @a2, report_mem
		invoke probe.run
		if rc == 0 then
			a0 = 1
			addr.near @a1, report_mem
			movi @a2, bss_end - report_mem
			invoke io.write_all
			if rc <s 0 then
				rc = 99
			else
				rc = 0
			end
		end
		a0 := rc
		invoke proc.exit
	end

emit mem.text
emit linux.text
emit proc.text
emit io.text
emit clock.text
emit amdgpu.text
emit gpu.core
emit gpu.gfx
emit apm4.text
emit agfx.text
emit vrs.text
emit ffi.text
emit probe.text

align 8
shaders_tbl:
qword vs_bin, vs_bin.SIZE, probe_fs_bin, probe_fs_bin.SIZE, bench_fs_bin, bench_fs_bin.SIZE

align 256
vs_bin:
emit pos_col_vs as amd_rdna2
align 256
probe_fs_bin:
emit vrs_probe_fs as amd_rdna2
align 256
bench_fs_bin:
emit vrs_bench_fs as amd_rdna2

align 4096
text_end:
report_mem = text_end
bss_end = report_mem + 56 + 42 * 8 + 42 * 8
ASM

"$sap" build -t sysv_x64 "$tmp/live_host.asm" -o "$tmp/live_host"
chmod +x "$tmp/live_host"

nodes=("${AMDGPU_RENDER_NODE:-/dev/dri/renderD128}")
if ((all)); then
	nodes=(/dev/dri/renderD128 /dev/dri/renderD129)
fi

klog_before=""
if command -v journalctl >/dev/null 2>&1; then
	klog_before=$(journalctl -k --no-pager 2>/dev/null | grep -iEc 'amdgpu.*(fault|VM_L2|reset|timeout)' || true)
fi

python3 - "$tmp/live_host" "${nodes[@]}" <<'PY'
import statistics
import struct
import subprocess
import sys

NAMES = {0: 'MIXED', 1: '1x1', 2: '2x1', 3: '1x2', 4: '2x2'}
expected_bytes = 56 + 42 * 8 + 42 * 8
failed = False

for node in sys.argv[2:]:
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode != 0 or len(p.stdout) != expected_bytes:
        print(f'{node}: FAIL exit={p.returncode}, stdout={len(p.stdout)}/{expected_bytes} bytes', file=sys.stderr)
        failed = True
        continue
    hdr = struct.unpack_from('<14I', p.stdout, 0)
    dev_id = hdr[0]
    (pp_l, pp_r, ht_t, ht_b, cmax_t, cmax_b, cmin_t, cmin_b, omax_t, omax_b, omin_t, omin_b) = hdr[1:13]
    pp_pairs = list(struct.iter_unpack('<QQ', p.stdout[56:56 + 21 * 16]))
    ht_pairs = list(struct.iter_unpack('<QQ', p.stdout[56 + 21 * 16:expected_bytes]))

    checks = [
        ('Per-Prim Left',  pp_l,   1),
        ('Per-Prim Right', pp_r,   4),
        ('HTILE Top',      ht_t,   1),
        ('HTILE Bottom',   ht_b,   4),
        ('Comb MAX Top',   cmax_t, 2),
        ('Comb MAX Bot',   cmax_b, 4),
        ('Comb MIN Top',   cmin_t, 1),
        ('Comb MIN Bot',   cmin_b, 2),
        ('Ovr MAX Top',    omax_t, 2),
        ('Ovr MAX Bot',    omax_b, 4),
        ('Ovr MIN Top',    omin_t, 1),
        ('Ovr MIN Bot',    omin_b, 2),
    ]
    bad = [(k, NAMES.get(g, str(g)), NAMES.get(e, str(e))) for k, g, e in checks if g != e]
    if bad:
        print(f'{node} (dev=0x{dev_id:04x}): FAIL mismatches: {bad}', file=sys.stderr)
        print(f'  all results: {[(k, NAMES.get(g, str(g))) for k, g, _ in checks]}', file=sys.stderr)
        failed = True
        continue

    pp_2x2 = statistics.median(a for a, _ in pp_pairs) / 1000.0
    pp_1x1 = statistics.median(b for _, b in pp_pairs) / 1000.0
    pp_ratio = statistics.median(b / a for a, b in pp_pairs)
    ht_2x2 = statistics.median(a for a, _ in ht_pairs) / 1000.0
    ht_1x1 = statistics.median(b for _, b in ht_pairs) / 1000.0
    ht_ratio = statistics.median(b / a for a, b in ht_pairs)
    print(f'{node} (dev=0x{dev_id:04x}): PASS Per-Prim(L=1x1,R=2x2) + HTILE(T=1x1,B=2x2) + '
          f'Combiners(MAX/MIN: VS+HTILE & Override+HTILE)')
    print(f'  Per-Prim VRS 512x512 (21 paired): 2x2={pp_2x2:.1f} us vs 1x1={pp_1x1:.1f} us (speedup {pp_ratio:.2f}x)')
    print(f'  HTILE    VRS 512x512 (21 paired): 2x2={ht_2x2:.1f} us vs 1x1={ht_1x1:.1f} us (speedup {ht_ratio:.2f}x)')

sys.exit(failed)
PY

if [[ -n "$klog_before" ]]; then
	klog_after=$(journalctl -k --no-pager 2>/dev/null | grep -iEc 'amdgpu.*(fault|VM_L2|reset|timeout)' || true)
	if ((klog_after > klog_before)); then
		echo "FAIL: kernel log reported new amdgpu faults ($klog_before -> $klog_after)" >&2
		exit 1
	fi
	echo "PASS: kernel log zero new amdgpu faults ($klog_after total)"
fi
