#!/usr/bin/env bash
# Offline by default: 6-ABI contract check + dual-arch HTILE/DCC sizing & PM4 encoding verification.
# --run [--all-gpus]: live GFX10.3 HTILE + DCC correctness (poisoned surfaces!) and 512x512 paired benchmarks.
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

# 1. Offline 6-ABI contract + lint + fmt verification on std/gpu/amd/compress.hydro
"$sap" check --contracts --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/gpu/amd/compress.hydro >/dev/null
echo 'PASS: 6-ABI contracts + lint + fmt (std/gpu/amd/compress.hydro)'

# 2. Offline dual-arch (sysv_x64 + aapcs64) sizing, 0-byte import, PM4 encoding & bounds verification
cat > "$tmp/offline_compress.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import_start:
import "std/gpu/amd/compress.hydro" as cmp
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

		// ---- Sizing helpers ----
		// htile_bytes(0, 64) == 0, htile_bytes(512, 512) == 65536, htile_bytes(2048, 2048) == 262144
		a0 = 0
		a1 = 64
		invoke cmp.htile_bytes
		if rc ~= 0 then
			a0 = 1
			goto .fail
		end
		a0 = 512
		a1 = 512
		invoke cmp.htile_bytes
		movi @t0, 65536
		if rc ~= t0 then
			a0 = 2
			goto .fail
		end
		a0 = 2048
		a1 = 2048
		invoke cmp.htile_bytes
		movi @t0, 262144
		if rc ~= t0 then
			a0 = 3
			goto .fail
		end
		movi @a0:32, 16385
		a1 = 64
		invoke cmp.htile_bytes
		if rc ~= 0 then
			a0 = 4
			goto .fail
		end

		// tiled_color_bytes(512, 512, 4) == 1048576, invalid bpp=3 -> 0
		a0 = 512
		a1 = 512
		a2 = 4
		invoke cmp.tiled_color_bytes
		movi @t0, 1048576
		if rc ~= t0 then
			a0 = 5
			goto .fail
		end
		a0 = 512
		a1 = 512
		a2 = 3
		invoke cmp.tiled_color_bytes
		if rc ~= 0 then
			a0 = 6
			goto .fail
		end

		// dcc_bytes(512, 512, 4) == 65536, dcc_bytes(4096, 4096, 4) == 262144
		a0 = 512
		a1 = 512
		a2 = 4
		invoke cmp.dcc_bytes
		movi @t0, 65536
		if rc ~= t0 then
			a0 = 7
			goto .fail
		end
		a0 = 4096
		a1 = 4096
		a2 = 4
		invoke cmp.dcc_bytes
		movi @t0, 262144
		if rc ~= t0 then
			a0 = 8
			goto .fail
		end

		// ---- emit_htile_enable ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000010234560000
		movi @a2:32, ag3d.Z_32_FLOAT | (24 << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK
		invoke cmp.emit_htile_enable
		if rc ~= 1 then
			a0 = 10
			goto .fail
		end
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 15 then
			a0 = 11
			goto .fail
		end
		// Check DB_HTILE_DATA_BASE val = 0x02345600 & DB_HTILE_DATA_BASE_HI val = 0x01
		t0:32 = mem32[buf + 8]
		movi @t1:32, 0x02345600
		if t0:32 ~= t1:32 then
			a0 = 12
			goto .fail
		end
		t0:32 = mem32[buf + 20]
		if t0:32 ~= 1 then
			a0 = 13
			goto .fail
		end
		// Check DB_Z_INFO has TILE_SURFACE_ENABLE (1 << 29) set
		t0:32 = mem32[buf + 56]
		movi @t1:32, ag3d.DB_Z_INFO_TILE_SURFACE_ENABLE_MASK
		t0:32 &= t1:32
		if t0:32 == 0 then
			a0 = 14
			goto .fail
		end

		// ---- emit_htile_fast_clear ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000000100010000
		movi @a2, 65536
		movi @a3:32, cmp.HTILE_FAST_CLEAR_Z1
		invoke cmp.emit_htile_fast_clear
		if rc ~= 1 then
			a0 = 20
			goto .fail
		end
		// 7 (DMA_DATA) + 3 (DB_DEPTH_CLEAR) + 2 (EVENT_WRITE) + 8 (ACQUIRE_MEM) = 20 dwords
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 20 then
			a0 = 21
			goto .fail
		end
		t0:32 = mem32[buf + 8]
		movi @t1:32, cmp.HTILE_FAST_CLEAR_Z1
		if t0:32 ~= t1:32 then
			a0 = 22
			goto .fail
		end
		t0:32 = mem32[buf + 36]
		movi @t1:32, cmp.F32_ONE
		if t0:32 ~= t1:32 then
			a0 = 23
			goto .fail
		end

		// ---- emit_dcc_fast_clear ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000000100020000
		movi @a2, 65536
		a3 = cmp.DCC_CLEAR_1111
		invoke cmp.emit_dcc_fast_clear
		if rc ~= 1 then
			a0 = 30
			goto .fail
		end
		// 7 + 2 + 8 = 17 dwords
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 17 then
			a0 = 31
			goto .fail
		end
		t0:32 = mem32[buf + 8]
		movi @t1:32, 0xc0c0c0c0
		if t0:32 ~= t1:32 then
			a0 = 32
			goto .fail
		end

		// ---- emit_dcc_enable + emit_dcc_color_info + emit_dcc_decompress ----
		a0 := st
		a1 := buf
		a2 = 128
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000020345670000
		movi @a2:32, 0x11223344
		movi @a3:32, 0x55667788
		invoke cmp.emit_dcc_enable
		if rc ~= 1 then
			a0 = 40
			goto .fail
		end
		a0 := st
		movi @a1:32, cmp.CB_INFO_RGBA8_BASE
		invoke cmp.emit_dcc_color_info
		if rc ~= 1 then
			a0 = 41
			goto .fail
		end
		a0 := st
		invoke cmp.emit_dcc_decompress
		if rc ~= 1 then
			a0 = 42
			goto .fail
		end
		// 21 + 3 + 31 = 55 dwords
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 55 then
			a0 = 43
			goto .fail
		end

		// ---- Atomic rollback on capacity overflow ----
		a0 := st
		a1 := buf
		a2 = 10
		invoke pm4.init
		a0 := st
		movi @a1, 0x0000000100010000
		movi @a2, 65536
		movi @a3:32, cmp.HTILE_FAST_CLEAR_Z1
		invoke cmp.emit_htile_fast_clear
		if rc ~= 0 then
			a0 = 50
			goto .fail
		end
		t0 = mem64[st + pm4.AmdPm4Stream.dwords]
		if t0 ~= 0 then
			a0 = 51
			goto .fail
		end

		a0 = 0
		.fail:
		invoke proc.exit
	end

emit proc.text
emit pm4.text
emit cmp.text
align 4096
text_end:
stream_mem = text_end
pkt_buf = stream_mem + 64
bss_end = pkt_buf + 4096
ASM

"$sap" build -t sysv_x64 "$tmp/offline_compress.asm" -o "$tmp/offline_x64"
"$sap" build -t aapcs64 "$tmp/offline_compress.asm" -o "$tmp/offline_a64"
chmod +x "$tmp/offline_x64" "$tmp/offline_a64"
run_x64 "$tmp/offline_x64"
if ((A64_CAN_RUN)); then
	run_a64 "$tmp/offline_a64"
fi
echo 'PASS: dual-arch (sysv_x64 + aapcs64) 0-byte import, HTILE/DCC sizing, PM4 encoding & atomic rollback'

((run)) || exit 0

# 3. Live dual-GPU HTILE + DCC correctness & 512x512 paired benchmark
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

// hydro: function pm4_dma_fill32(st: *apm4.AmdPm4Stream, dst: u64, bytes: u64, val: u32, sh: u32): i64
contract pm4_dma_fill32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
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

// hydro: function pm4_event_write(st: *apm4.AmdPm4Stream, ev: u32, idx: u32, sh: u32): i64
contract pm4_event_write
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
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

// hydro: function gfx_bind_vs_vb(st: *apm4.AmdPm4Stream, vb_va: u64, stride: u32): i64
contract gfx_bind_vs_vb
	inputs    abi.arg0, abi.arg1, abi.arg2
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
pm4_dma_fill32:
	do
		tail_invoke apm4.emit_dma_fill32
	end
pm4_acquire_mem:
	do
		tail_invoke apm4.emit_acquire_mem
	end
pm4_event_write:
	do
		tail_invoke apm4.emit_event_write
	end
gfx_emit_draw:
	do
		tail_invoke agfx.emit_draw
	end
gfx_emit_draw_fast:
	do
		tail_invoke agfx.emit_draw_fast
	end
gfx_bind_vs_vb:
	do
		tail_invoke agfx.emit_bind_vs_vb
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
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/amd/compress.hydro" as cmp
import "std/os/time.asm" as clock
import "gpu_ffi.asm" as ffi

const W: u32 = 512
const H: u32 = 512
const PIXELS: usize = 262144
const SURF_BYTES: u64 = 1048576
const BENCH_WARMUP: u32 = 5
const BENCH_ROUNDS: u32 = 31

export struct Report
	device_id:       u32
	htile_cword:     u32
	htile_pass:      u32
	dcc_pass:        u32
	htile_pairs:     [62]u64
	dcc_pairs:       [62]u64
end

region text

function write_quad(dst: *f32, x0: f32, x1: f32, z: f32, r: f32, g: f32, b: f32, a: f32)
	for n in 0 ..< 6 do
		local i = (n as usize) * 8
		local x = x0
		if n == 1 or n == 2 or n == 4 then x = x1 end
		local y: f32 = -1.0
		if n == 2 or n >= 4 then y = 1.0 end
		dst[i + 0] = x
		dst[i + 1] = y
		dst[i + 2] = z
		dst[i + 3] = 1.0
		dst[i + 4] = r
		dst[i + 5] = g
		dst[i + 6] = b
		dst[i + 7] = a
	end
end

function write_blit_quad(dst: *f32)
	for n in 0 ..< 6 do
		local i = (n as usize) * 8
		local x: f32 = -1.0
		local u: f32 = 0.0
		if n == 1 or n == 2 or n == 4 then
			x = 1.0
			u = 1.0
		end
		local y: f32 = -1.0
		local v: f32 = 0.0
		if n == 2 or n >= 4 then
			y = 1.0
			v = 1.0
		end
		dst[i + 0] = x
		dst[i + 1] = y
		dst[i + 2] = 0.5
		dst[i + 3] = 1.0
		dst[i + 4] = u
		dst[i + 5] = v
		dst[i + 6] = 0.0
		dst[i + 7] = 1.0
	end
end

function write_fs_tri(dst: *f32)
	// Fullscreen triangle covering [-1, 1] x [-1, 1]
	dst[0] = -1.0; dst[1] = -1.0; dst[2] = 0.5; dst[3] = 1.0
	dst[4] = 0.0;  dst[5] = 0.0;  dst[6] = 0.0; dst[7] = 1.0
	dst[8] = 3.0;  dst[9] = -1.0; dst[10] = 0.5; dst[11] = 1.0
	dst[12] = 2.0; dst[13] = 0.0; dst[14] = 0.0; dst[15] = 1.0
	dst[16] = -1.0; dst[17] = 3.0; dst[18] = 0.5; dst[19] = 1.0
	dst[20] = 0.0; dst[21] = 2.0; dst[22] = 0.0; dst[23] = 1.0
end

function write_tiled_tex_desc(slot: *u32, va: u64, w: u32, h: u32, sw_mode: u32)
	local wm1 = w - 1
	local hm1 = h - 1
	slot[0] = (va >> 8) as u32
	slot[1] = (((va >> 40) & 0xff) as u32) | (56 << 20) | ((wm1 & 3) << 30)
	slot[2] = (wm1 >> 2) | (hm1 << 14) | 0x80000000
	slot[3] = 0x90000fac | ((sw_mode & 0x1f) << 20)
	slot[4] = 0
	slot[5] = 4 << 20
	slot[6] = 0
	slot[7] = 0
	// Sampler (nearest, clamp to edge)
	slot[8] = (2 << 0) | (2 << 3) | (2 << 6)
	slot[9] = 0
	slot[10] = 0
	slot[11] = 0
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

function copy_code(dst: *u8, src: *const u8, n: usize)
	for i in 0 ..< n do
		dst[i] = src[i]
	end
end

function check_half_pixels(pixels: *const u32, left_exp: u32, right_exp: u32): i32
	for y in 0 ..< H do
		local row = (y as usize) * (W as usize)
		for x in 0 ..< W do
			local got = pixels[row + (x as usize)]
			if x < W / 2 then
				if got ~= left_exp then return 1 end
			else
				if got ~= right_exp then return 2 end
			end
		end
	end
	return 0
end

export function run(path: u64, shaders: *const u64, rep: *Report): i32
	local dev: gpu.GpuDevice
	if gpu.dev_open_path(&dev, path) ~= gt.GPU_OK then return 10 end
	defer gpu.dev_close(&dev)
	rep.device_id = dev.info.device_id
	rep.htile_cword = 0
	rep.htile_pass = 0
	rep.dcc_pass = 0

	local mem_rw: u32 = gt.GPU_MEM_DEVICE_LOCAL | gt.GPU_MEM_HOST_VISIBLE
	local ib: gt.GpuSlab
	local sh_slab: gt.GpuSlab
	local vb_slab: gt.GpuSlab
	local color_lin: gt.GpuSlab
	local color_tiled: gt.GpuSlab
	local depth_buf: gt.GpuSlab
	local htile_buf: gt.GpuSlab
	local dcc_buf: gt.GpuSlab

	if gpu.slab_alloc(&dev, 65536, gt.GPU_MEM_HOST_VISIBLE, &ib) ~= gt.GPU_OK then return 11 end
	defer gpu.slab_free(&dev, &ib)
	if gpu.slab_alloc(&dev, 65536, mem_rw, &sh_slab) ~= gt.GPU_OK then return 12 end
	defer gpu.slab_free(&dev, &sh_slab)
	if gpu.slab_alloc(&dev, 65536, mem_rw, &vb_slab) ~= gt.GPU_OK then return 13 end
	defer gpu.slab_free(&dev, &vb_slab)
	if gpu.slab_alloc(&dev, SURF_BYTES, mem_rw, &color_lin) ~= gt.GPU_OK then return 14 end
	defer gpu.slab_free(&dev, &color_lin)
	local tiled_sz = cmp.tiled_color_bytes(W, H, 4)
	if tiled_sz ~= SURF_BYTES then return 15 end
	if gpu.slab_alloc(&dev, tiled_sz, mem_rw, &color_tiled) ~= gt.GPU_OK then return 16 end
	defer gpu.slab_free(&dev, &color_tiled)
	if gpu.slab_alloc(&dev, SURF_BYTES, mem_rw, &depth_buf) ~= gt.GPU_OK then return 17 end
	defer gpu.slab_free(&dev, &depth_buf)
	local htile_sz = cmp.htile_bytes(W, H)
	if htile_sz == 0 then return 18 end
	if gpu.slab_alloc(&dev, htile_sz, mem_rw, &htile_buf) ~= gt.GPU_OK then return 19 end
	defer gpu.slab_free(&dev, &htile_buf)
	local dcc_sz = cmp.dcc_bytes(W, H, 4)
	if dcc_sz == 0 then return 20 end
	if gpu.slab_alloc(&dev, dcc_sz, mem_rw, &dcc_buf) ~= gt.GPU_OK then return 21 end
	defer gpu.slab_free(&dev, &dcc_buf)

	// Upload RDNA2 shaders into sh_slab at 4 KiB offsets:
	//   +0: pos_col_vs, +4096: vcol_fs, +8192: blit_tex_fs
	copy_code(sh_slab.cpu_va as *u8, shaders[0] as *const u8, shaders[1] as usize)
	copy_code((sh_slab.cpu_va + 4096) as *u8, shaders[2] as *const u8, shaders[3] as usize)
	copy_code((sh_slab.cpu_va + 8192) as *u8, shaders[4] as *const u8, shaders[5] as usize)
	local vs_va = sh_slab.gpu_va
	local fs_vcol_va = sh_slab.gpu_va + 4096
	local fs_blit_va = sh_slab.gpu_va + 8192
	local vs_vgprs = shaders[6] as u32
	local fs_vcol_vgprs = shaders[7] as u32
	local fs_blit_vgprs = shaders[8] as u32

	// Populate VBs in vb_slab:
	//   +0:     far RED quad (z=0.75, full screen)
	//   +256:   near GREEN quad (z=0.25, left half x in [-1, 0])
	//   +512:   behind BLUE quad (z=0.90, full screen)
	//   +768:   left RED quad (z=0.50, left half x in [-1, 0])
	//   +1024:  fullscreen triangle (3 verts, for CB_DCC_DECOMPRESS)
	//   +1280:  fullscreen blit quad (UV 0..1)
	//   +1536:  near GREEN full-screen occluder (z=0.25, for HTILE bench)
	//   +4096:  T# + S# slot (48B) for SW_64KB_S tiled color readback
	write_quad(vb_slab.cpu_va as *f32, -1.0, 1.0, 0.75, 1.0, 0.0, 0.0, 1.0)
	write_quad((vb_slab.cpu_va + 256) as *f32, -1.0, 0.0, 0.25, 0.0, 1.0, 0.0, 1.0)
	write_quad((vb_slab.cpu_va + 512) as *f32, -1.0, 1.0, 0.90, 0.0, 0.0, 1.0, 1.0)
	write_quad((vb_slab.cpu_va + 768) as *f32, -1.0, 0.0, 0.50, 1.0, 0.0, 0.0, 1.0)
	write_fs_tri((vb_slab.cpu_va + 1024) as *f32)
	write_blit_quad((vb_slab.cpu_va + 1280) as *f32)
	write_quad((vb_slab.cpu_va + 1536) as *f32, -1.0, 1.0, 0.25, 0.0, 1.0, 0.0, 1.0)
	write_tiled_tex_desc((vb_slab.cpu_va + 4096) as *u32, color_tiled.gpu_va, W, H, cmp.SW_64KB_S)

	local vb_red_far = vb_slab.gpu_va
	local vb_green_near = vb_slab.gpu_va + 256
	local vb_blue_behind = vb_slab.gpu_va + 512
	local vb_red_left = vb_slab.gpu_va + 768
	local vb_fs_tri = vb_slab.gpu_va + 1024
	local vb_blit = vb_slab.gpu_va + 1280
	local vb_occ_full = vb_slab.gpu_va + 1536
	local tex_table_va = vb_slab.gpu_va + 4096

	local z_info_base: u32 = ag3d.Z_32_FLOAT | (apm4r.ADDR_SW_64KB_Z_X << ag3d.DB_Z_INFO_SW_MODE_SHIFT) | ag3d.DB_Z_INFO_ZRANGE_PRECISION_MASK | ag3d.DB_Z_INFO_ALLOW_EXPCLEAR_MASK
	local st: apm4.AmdPm4Stream
	local lin_px = color_lin.cpu_va as *u32
	local tiled_px = color_tiled.cpu_va as *u32
	local depth_px = depth_buf.cpu_va as *u32

	// =========================================================================
	// TEST 1: HTILE Fast Clear + HiZ Depth Test (Z32F poisoned with 0.0f!)
	// =========================================================================
	local htile_ok: i32 = 0
	local chosen_cword: u32 = cmp.HTILE_FAST_CLEAR_Z1
	for attempt in 0 ..< 2 do
		local cword: u32 = cmp.HTILE_FAST_CLEAR_Z1
		if attempt == 1 then cword = cmp.HTILE_CLEAR_Z1 end
		// Poison Z32F with 0.0f and color with 0xdeadbeef!
		for i in 0 ..< PIXELS do
			depth_px[i] = 0
			lin_px[i] = 0xdeadbeef
		end
		ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
		local desc: agfx.AmdGfxDrawDesc = {
			color_gpu_va = color_lin.gpu_va,
			width = W, height = H,
			depth_gpu_va = depth_buf.gpu_va,
			vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
			fs_gpu_va = fs_vcol_va, fs_vgprs = fs_vcol_vgprs,
			vb_gpu_va = vb_red_far, vb_stride = 32, vertex_count = 6,
			draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
			..0
		}
		if ffi.gfx_emit_draw(&st, &desc) ~= 1 then return 31 end
		if cmp.emit_htile_fast_clear(&st, htile_buf.gpu_va, htile_sz, cword) ~= 1 then return 30 end
		if cmp.emit_htile_enable(&st, htile_buf.gpu_va, z_info_base) ~= 1 then return 32 end
		// Draw 1: far RED (z=0.75) -> passes against HTILE 1.0f
		if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 33 end
		// Draw 2: near GREEN left-half (z=0.25) -> passes against 0.75
		if ffi.gfx_bind_vs_vb(&st, vb_green_near, 32) ~= 1 then return 34 end
		if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 35 end
		// Draw 3: behind BLUE full-screen (z=0.90) -> rejected by 0.25 / 0.75
		if ffi.gfx_bind_vs_vb(&st, vb_blue_behind, 32) ~= 1 then return 36 end
		if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 37 end
		if ffi.gfx_end_pass(&st, 0) ~= 1 then return 38 end
		local rc = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
		if rc ~= 0 then return rc end
		if check_half_pixels(lin_px as *const u32, 0xff00ff00, 0xff0000ff) == 0 then
			htile_ok = 1
			chosen_cword = cword
			break
		end
	end
	if htile_ok == 0 then return 40 end
	rep.htile_cword = chosen_cword
	rep.htile_pass = 1

	// =========================================================================
	// BENCHMARK 1: HTILE Fast-Clear + HiZ vs Uncompressed Z32F Clear (31 paired)
	// =========================================================================
	for round in 0 ..< BENCH_WARMUP + BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((round + (slot as u32)) & 1) as usize
			ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
			local bdesc: agfx.AmdGfxDrawDesc = {
				color_gpu_va = color_lin.gpu_va,
				width = W, height = H,
				depth_gpu_va = depth_buf.gpu_va,
				vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
				fs_gpu_va = fs_vcol_va, fs_vgprs = fs_vcol_vgprs,
				vb_gpu_va = vb_occ_full, vb_stride = 32, vertex_count = 6,
				draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
				..0
			}
			if ffi.gfx_emit_draw(&st, &bdesc) ~= 1 then return 48 end
			if mode == 0 then
				// HTILE fast-clear + HiZ reject of 8 overdraw quads
				if cmp.emit_htile_fast_clear(&st, htile_buf.gpu_va, htile_sz, chosen_cword) ~= 1 then return 45 end
				if cmp.emit_htile_enable(&st, htile_buf.gpu_va, z_info_base) ~= 1 then return 49 end
			else
				// Uncompressed full 1 MiB Z32F clear via CP-DMA + flush
				if ffi.pm4_dma_fill32(&st, depth_buf.gpu_va, SURF_BYTES, cmp.F32_ONE, 0) ~= 1 then return 46 end
				if ffi.pm4_acquire_mem(&st, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV, 0) ~= 1 then return 47 end
			end
			// Near occluder (z=0.25)
			if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 50 end
			// 8 occluded behind-quads (z=0.90)
			if ffi.gfx_bind_vs_vb(&st, vb_blue_behind, 32) ~= 1 then return 51 end
			for k in 0 ..< 8 do
				if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 52 end
			end
			if ffi.gfx_end_pass(&st, 0) ~= 1 then return 53 end
			local elapsed: u64 = 0
			local rc = submit_gfx_wait(&dev, &ib, &st, &elapsed)
			if rc ~= 0 then return rc end
			if round >= BENCH_WARMUP then
				rep.htile_pairs[((round - BENCH_WARMUP) as usize) * 2 + mode] = elapsed
			end
		end
	end

	// =========================================================================
	// TEST 2: DCC Fast Clear + Compressed Render + CB_DCC_DECOMPRESS + SW_64KB_S Readback
	// =========================================================================
	// Poison tiled color surface with 0xdeadbeef and linear readback with 0x11223344!
	for i in 0 ..< PIXELS do
		tiled_px[i] = 0xdeadbeef
		lin_px[i] = 0x11223344
	end
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	// 1. DCC fast-clear metadata to 0xc0 = (1, 1, 1, 1) = WHITE!
	if cmp.emit_dcc_fast_clear(&st, dcc_buf.gpu_va, dcc_sz, cmp.DCC_CLEAR_1111) ~= 1 then return 60 end
	// 2. Setup state targeting SW_64KB_S tiled color surface (no depth)
	local ddesc: agfx.AmdGfxDrawDesc = {
		color_gpu_va = color_tiled.gpu_va,
		width = W, height = H,
		vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
		fs_gpu_va = fs_vcol_va, fs_vgprs = fs_vcol_vgprs,
		vb_gpu_va = vb_red_left, vb_stride = 32, vertex_count = 6,
		draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
		..0
	}
	if ffi.gfx_emit_draw(&st, &ddesc) ~= 1 then return 61 end
	if cmp.emit_dcc_enable(&st, dcc_buf.gpu_va, 0xffffffff, 0) ~= 1 then return 62 end
	if cmp.emit_dcc_color_info(&st, cmp.CB_INFO_RGBA8_BASE) ~= 1 then return 63 end
	// 3. Draw RED quad into LEFT half only (right half stays DCC fast-cleared WHITE!)
	if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 64 end
	// 4. Flush PS + CB metadata & run hardware CB_DCC_DECOMPRESS fullscreen triangle
	if ffi.pm4_event_write(&st, ag10r.PS_PARTIAL_FLUSH, apm4r.EVENT_INDEX_PARTIAL_FLUSH, 0) ~= 1 then return 65 end
	if ffi.pm4_event_write(&st, ag10r.FLUSH_AND_INV_CB_META, apm4r.EVENT_INDEX_OTHER, 0) ~= 1 then return 65 end
	if ffi.pm4_event_write(&st, ag10r.CACHE_FLUSH_AND_INV_EVENT, apm4r.EVENT_INDEX_OTHER, 0) ~= 1 then return 65 end
	if ffi.gfx_bind_vs_vb(&st, vb_fs_tri, 32) ~= 1 then return 66 end
	if cmp.emit_dcc_decompress(&st) ~= 1 then return 67 end
	if ffi.gfx_end_pass(&st, 0) ~= 1 then return 67 end
	local rc_dcc = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc_dcc ~= 0 then return rc_dcc end
	// 5. Blit decompressed SW_64KB_S tiled color surface into linear readback buffer via T#
	ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
	local blit_desc: agfx.AmdGfxDrawDesc = {
		color_gpu_va = color_lin.gpu_va,
		width = W, height = H,
		vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
		fs_gpu_va = fs_blit_va, fs_vgprs = fs_blit_vgprs,
		vb_gpu_va = vb_blit, vb_stride = 32, vertex_count = 6,
		fs_tex_table_gpu_va = tex_table_va,
		..0
	}
	if ffi.gfx_emit_draw(&st, &blit_desc) ~= 1 then return 68 end
	local rc = submit_gfx_wait(&dev, &ib, &st, 0 as *u64)
	if rc ~= 0 then return rc end
	// Verify bit-exact RED left half (0xff0000ff) and DCC-fast-clear WHITE right half (0xffffffff)!
	local chk = check_half_pixels(lin_px as *const u32, 0xff0000ff, 0xffffffff)
	if chk ~= 0 then return 70 + chk end
	rep.dcc_pass = 1

	// =========================================================================
	// BENCHMARK 2: DCC Fast-Clear + Compressed Render vs Uncompressed Linear (31 paired)
	// =========================================================================
	for round in 0 ..< BENCH_WARMUP + BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((round + (slot as u32)) & 1) as usize
			ffi.pm4_init(&st, ib.cpu_va as *u32, 16384)
			if mode == 0 then
				// DCC fast-clear + 8 compressed fullscreen draws
				if cmp.emit_dcc_fast_clear(&st, dcc_buf.gpu_va, dcc_sz, cmp.DCC_CLEAR_1111) ~= 1 then return 75 end
				local bdesc: agfx.AmdGfxDrawDesc = {
					color_gpu_va = color_tiled.gpu_va,
					width = W, height = H,
					vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
					fs_gpu_va = fs_vcol_va, fs_vgprs = fs_vcol_vgprs,
					vb_gpu_va = vb_red_far, vb_stride = 32, vertex_count = 6,
					draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
					..0
				}
				if ffi.gfx_emit_draw(&st, &bdesc) ~= 1 then return 76 end
				if cmp.emit_dcc_enable(&st, dcc_buf.gpu_va, 0xffffffff, 0) ~= 1 then return 77 end
				if cmp.emit_dcc_color_info(&st, cmp.CB_INFO_RGBA8_BASE) ~= 1 then return 78 end
			else
				// Uncompressed full 1 MiB linear clear + 8 uncompressed fullscreen draws
				if ffi.pm4_dma_fill32(&st, color_lin.gpu_va, SURF_BYTES, 0xffffffff, 0) ~= 1 then return 79 end
				if ffi.pm4_acquire_mem(&st, apm4r.GCR_GLV_INV | apm4r.GCR_GL1_INV | apm4r.GCR_GL2_WB | apm4r.GCR_GL2_INV, 0) ~= 1 then return 80 end
				local bdesc: agfx.AmdGfxDrawDesc = {
					color_gpu_va = color_lin.gpu_va,
					width = W, height = H,
					vs_gpu_va = vs_va, vs_vgprs = vs_vgprs, vs_num_params = 1,
					fs_gpu_va = fs_vcol_va, fs_vgprs = fs_vcol_vgprs,
					vb_gpu_va = vb_red_far, vb_stride = 32, vertex_count = 6,
					draw_flags = agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH,
					..0
				}
				if ffi.gfx_emit_draw(&st, &bdesc) ~= 1 then return 81 end
			end
			for k in 0 ..< 8 do
				if ffi.gfx_emit_draw_fast(&st, 0, 0, 6, 0) ~= 1 then return 82 end
			end
			if ffi.gfx_end_pass(&st, 0) ~= 1 then return 83 end
			local elapsed: u64 = 0
			local rc2 = submit_gfx_wait(&dev, &ib, &st, &elapsed)
			if rc2 ~= 0 then return rc2 end
			if round >= BENCH_WARMUP then
				rep.dcc_pairs[((round - BENCH_WARMUP) as usize) * 2 + mode] = elapsed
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
import "std/gpu/amd/compress.hydro" as cmp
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

shader fragment vcol_fs
	mrt 0, rgba
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

shader fragment blit_tex_fs
	texture tex0 @ 0
	mrt 0, rgba
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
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
emit cmp.text
emit ffi.text
emit probe.text

align 8
shaders_tbl:
qword vs_bin, vs_bin.SIZE, vcol_bin, vcol_bin.SIZE, blit_bin, blit_bin.SIZE, 32, 32, 32

align 256
vs_bin:
emit pos_col_vs as amd_rdna2
align 256
vcol_bin:
emit vcol_fs as amd_rdna2
align 256
blit_bin:
emit blit_tex_fs as amd_rdna2

align 4096
text_end:
report_mem = text_end
bss_end = report_mem + 16 + 62 * 8 + 62 * 8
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

failed = False
expected_bytes = 16 + 62 * 8 + 62 * 8
for node in sys.argv[2:]:
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode != 0 or len(p.stdout) != expected_bytes:
        print(f'{node}: FAIL exit={p.returncode}, stdout={len(p.stdout)}/{expected_bytes} bytes', file=sys.stderr)
        failed = True
        continue
    dev_id, htile_cword, htile_pass, dcc_pass = struct.unpack_from('<IIII', p.stdout, 0)
    htile_pairs = list(struct.iter_unpack('<QQ', p.stdout[16:16 + 31 * 16]))
    dcc_pairs = list(struct.iter_unpack('<QQ', p.stdout[16 + 31 * 16:expected_bytes]))
    if htile_pass != 1 or dcc_pass != 1:
        print(f'{node}: FAIL htile_pass={htile_pass} dcc_pass={dcc_pass}', file=sys.stderr)
        failed = True
        continue
    h_fast = statistics.median(a for a, _ in htile_pairs) / 1000.0
    h_raw = statistics.median(b for _, b in htile_pairs) / 1000.0
    h_ratio = statistics.median(b / a for a, b in htile_pairs)
    d_fast = statistics.median(a for a, _ in dcc_pairs) / 1000.0
    d_raw = statistics.median(b for _, b in dcc_pairs) / 1000.0
    d_ratio = statistics.median(b / a for a, b in dcc_pairs)
    print(f'{node} (dev=0x{dev_id:04x}): PASS HTILE(cword=0x{htile_cword:08x}, poisoned-Z32F=0.0f) + '
          f'DCC(clear=0xc0, poisoned-SW_64KB_S=0xdeadbeef, CB_DCC_DECOMPRESS)')
    print(f'  HTILE 512x512 (31 paired): htile={h_fast:.1f} us vs raw_z32f={h_raw:.1f} us (speedup {h_ratio:.2f}x)')
    print(f'  DCC   512x512 (31 paired): dcc={d_fast:.1f} us vs linear={d_raw:.1f} us (speedup {d_ratio:.2f}x)')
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
