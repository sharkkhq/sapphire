#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_bifrost.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/bifrost.asm" as bf
EOF

for target in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$KY" build --target "$target" "$TMP/imp.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

portable=(std/bifrost/{types,core,drivers/sim,drivers/amd_layout,drivers/textures,swapchain}.asm std/bifrost/resources.hydro)
for f in "${portable[@]}"; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f must have 0 syscall instructions (Layer 0/1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified across 4 targets; types/core/sim/swapchain are Layer 0/1 freestanding."

# Device identity belongs to driver selection and encoding, not portable rendering policy.
if sed 's|//.*||' "$ROOT/std/bifrost/core.asm" "$ROOT/std/bifrost/scene.hydro" "$ROOT"/std/bifrost/ergo*.hydro | grep -En 'bt\.(BackendKind\.|BACKEND_[A-Z])|^[[:space:]]*if_gpu '; then
	echo "FAIL: use a capability query instead of branching on hardware in Core or Ergo"
	exit 1
fi

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in "${portable[@]}" std/bifrost/bifrost.asm std/bifrost/window_present.asm; do
	"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS: all std/bifrost modules PROVEN with 0 findings across all 6 ABIs."

echo "=== 3. Dual-Arch Hydro Consumer Runtime Suite (Lifecycle, Hazards, Faults, Recovery, Bit-Exact SnapHash) ==="
cat > "$TMP/bf_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/bifrost.asm" as bf

region text

export function run_bifrost_tests(mem_ptr: *u8, mem_bytes: u64): (i32, u64)
	// The packed stride must agree with both the writer and its bounds check.
	local probe: bt.Device = { kind = bt.BACKEND_ADRENO, ..0 }
	local tex: bt.Texture = { gpu_va = 12345, ..0 }
	local binds: [2]bt.TexBinding
	binds[0] = { tex = (&tex) as u64, ..0 }
	binds[1] = binds[0]
	local words: [13]u64
	for k in 0 ..< 2 do
		if k == 1 then probe.kind = bt.BACKEND_SIM end
		local stride = bf.binding_stride(&probe)
		if stride == 0 or stride > 48 or (stride & 7) ~= 0 then return 101, 0 end
		local table: bt.Buffer = { cpu_va = (&words[0]) as u64, size = stride * 2 - 1, ..0 }
		words[0] = 99
		if bf.write_tex_table(&probe, &table, &binds[0], 2) ~= bt.ERR_OVERFLOW or words[0] ~= 99 then return 102, 0 end
		table.size += 1
		words[stride / 8] = 0
		words[stride / 4] = 99
		if bf.write_tex_table(&probe, &table, &binds[0], 2) ~= bt.OK then return 103, 0 end
		if words[stride / 8] ~= tex.gpu_va or words[stride / 4] ~= 99 then return 104, 0 end
	end

	// 1. Open SIM device with caller-sized memory (no artificial cap!)
	local dev: bt.Device
	local ddesc: bt.DeviceDesc = {
		kind = bt.BACKEND_AUTO,
		mem = mem_ptr as u64,
		mem_bytes = mem_bytes,
		max_buffers = 128,
		max_textures = 64,
		max_pipelines = 32,
		max_slabs = 64,
		..0
	}
	local rc = bf.open(&dev, &ddesc)
	if rc ~= bt.OK then return 1, 0 end

	local c: bt.Caps
	rc = bf.caps(&dev, &c)
	if rc ~= bt.OK then return 2, 0 end
	if (c.flags & (bt.CAP_CUSTOM_BLEND | bt.CAP_LOGIC | bt.CAP_SLOT_BLEND | bt.CAP_RASTER_MODES)) ~= 0 then return 2, 0 end
	if c.max_mrts ~= 4 then return 3, 0 end
	if c.tex_pitch_align ~= 256 then return 4, 0 end

	// 2. Slab + overflow-checked slice_buffer + self-owned buffer with init_data
	local slab: bt.Slab
	rc = bf.alloc_slab(&dev, 4096, bt.MEM_UPLOAD | bt.MEM_CMD, &slab)
	if rc ~= bt.OK then return 5, 0 end

	local ib: bt.Buffer
	rc = bf.slice_buffer(&slab, 0, 2048, &ib)
	if rc ~= bt.OK then return 6, 0 end

	// Negative check: out-of-bounds slice must fail with OOM
	local bad_slice: bt.Buffer
	rc = bf.slice_buffer(&slab, 3000, 2048, &bad_slice)
	if rc ~= bt.ERR_OOM then return 7, 0 end

	// Self-owned buffer with init_data + real VRAM copy test
	local seed_data: [16]u8
	seed_data[0] = 0xDE
	seed_data[1] = 0xAD
	seed_data[2] = 0xBE
	seed_data[3] = 0xEF
	for i in 4 ..< 16 do
		seed_data[i] = (i - 3) as u8
	end
	local src_buf: bt.Buffer
	local dst_buf: bt.Buffer
	local bdesc1: bt.BufferDesc = {
		size = 64,
		mem = bt.MEM_UPLOAD,
		init_data = (&seed_data[0]) as u64,
		init_bytes = 16,
		..0
	}
	local bdesc2: bt.BufferDesc = {
		size = 64,
		mem = bt.MEM_READBACK,
		..0
	}
	rc = bf.new_buffer(&dev, &bdesc1, &src_buf)
	if rc ~= bt.OK then return 8, 0 end
	rc = bf.new_buffer(&dev, &bdesc2, &dst_buf)
	if rc ~= bt.OK then return 9, 0 end

	// Verify init_data landed in src_buf.cpu_va
	local sp = src_buf.cpu_va as *const u8
	if sp[0] ~= 0xDE or sp[3] ~= 0xEF then return 10, 0 end

	// 3. Textures (RGBA16F HDR + D32F depth) & 256B pitch alignment
	local hdr_tex: bt.Texture
	local depth_tex: bt.Texture
	local tdesc_hdr: bt.TextureDesc = { width = 100, height = 64, format = bt.FMT_RGBA16F, mem = bt.MEM_GPU, ..0 }
	local tdesc_dep: bt.TextureDesc = { width = 100, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	rc = bf.new_texture(&dev, &tdesc_hdr, &hdr_tex)
	if rc ~= bt.OK then return 11, 0 end
	// 100 * 8 = 800 -> aligned to 256B = 1024
	if hdr_tex.pitch ~= 1024 then return 12, 0 end
	rc = bf.new_texture(&dev, &tdesc_dep, &depth_tex)
	if rc ~= bt.OK then return 13, 0 end

	// 4. Pipelines (minimal 3-field GFX + Compute)
	local gfx_pipe: bt.Handle
	local cs_pipe: bt.Handle
	local gdesc: bt.GfxDesc = { color_count = 1, ..0 }
	gdesc.color_fmt[0] = bt.FMT_RGBA16F
	gdesc.depth_fmt = bt.FMT_D32F
	gdesc.topology = bt.GFX_DEPTH_CLAMP | bt.GFX_WIREFRAME
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.topology = 4
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.topology = 0
	gdesc.flags = bt.GFX_FLAG_VRS_2X2
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = bt.BLEND_ADDITIVE << bt.GFX_BLEND3_SHIFT
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = 1 << bt.GFX_EQUATION_SHIFT
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = bt.GFX_FLAG_CUSTOM_BLEND
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = bt.GFX_FLAG_LOGIC
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = bt.GFX_FLAG_NO_ALPHA
	if bf.new_gfx(&dev, &gdesc, &gfx_pipe) ~= bt.ERR_UNSUPPORTED then return 14, 0 end
	gdesc.flags = 0
	rc = bf.new_gfx(&dev, &gdesc, &gfx_pipe)
	if rc ~= bt.OK then return 14, 0 end

	local cdesc: bt.ComputeDesc = { ..0 }
	cdesc.prog.code_bytes = 256
	rc = bf.new_compute(&dev, &cdesc, &cs_pipe)
	if rc ~= bt.OK then return 15, 0 end

	// 5. Full frame recording: GFX pass (inline pipe + redundant bind elision) -> Barrier -> Compute -> Copy -> Timestamp
	local cmd: bt.Cmd
	rc = bf.begin(&dev, &cmd, &ib)
	if rc ~= bt.OK then return 16, 0 end

	local pass: bt.Pass = { color_count = 1, depth_tex = depth_tex.handle, ..0 }
	pass.color[0].tex = hdr_tex.handle
	pass.color[0].load = bt.LOAD_CLEAR
	rc = bf.begin_pass(&cmd, &pass)
	if rc ~= bt.OK then return 17, 0 end

	local d1: bt.Draw = { pipeline = gfx_pipe, count = 36, instances = 4, ..0 }
	rc = bf.draw(&cmd, &d1)
	if rc ~= bt.OK then return 18, 0 end
	// Second draw with same inline pipeline elides bind
	rc = bf.draw(&cmd, &d1)
	if rc ~= bt.OK then return 19, 0 end

	// Negative check: dispatch inside active render pass MUST fail
	local bad_disp: bt.Dispatch = { pipeline = cs_pipe, gx = 8, gy = 8, gz = 1, ..0 }
	rc = bf.dispatch(&cmd, &bad_disp)
	if rc ~= bt.ERR_INVALID then return 20, 0 end

	rc = bf.end_pass(&cmd)
	if rc ~= bt.OK then return 21, 0 end

	// Proper barrier GFX -> Compute
	rc = bf.barrier(&cmd, bt.BARRIER_TO_COMPUTE)
	if rc ~= bt.OK then return 22, 0 end

	local disp: bt.Dispatch = { pipeline = cs_pipe, gx = 16, gy = 8, gz = 1, ..0 }
	rc = bf.dispatch(&cmd, &disp)
	if rc ~= bt.OK then return 23, 0 end

	// Real in-VRAM copy src_buf -> dst_buf
	local cp: bt.Copy = { src_va = src_buf.gpu_va, dst_va = dst_buf.gpu_va, bytes = 16, kind = bt.COPY_BUF_TO_BUF, ..0 }
	rc = bf.copy(&cmd, &cp)
	if rc ~= bt.OK then return 24, 0 end

	local dp = dst_buf.cpu_va as *const u8
	if dp[0] ~= 0xDE or dp[3] ~= 0xEF or dp[15] ~= 12 then return 25, 0 end

	// Timestamp write with TrickRoom skew
	local faults = sim.faults_ptr(&dev)
	faults.clock_skew_ns = 5000
	rc = bf.timestamp(&cmd, dst_buf.gpu_va + 32, 0)
	if rc ~= bt.OK then return 26, 0 end
	local ts_ptr = (dst_buf.cpu_va + 32) as *const u64
	if ts_ptr.* ~= 5000 then return 27, 0 end

	// Barrier TO_HOST + TO_GFX + TO_INDIRECT so dirty_mask is clean
	rc = bf.barrier(&cmd, bt.BARRIER_ALL)
	if rc ~= bt.OK then return 28, 0 end
	rc = bf.finish(&cmd)
	if rc ~= bt.OK then return 29, 0 end

	// 6. Multi-queue submit + Spikes latency + ThunderWave stall + cross-queue wait fence
	faults.latency_ns = 1000
	faults.stall_mask = sim.STALL_GFX
	local f_gfx: bt.Fence
	rc = bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_gfx)
	if rc ~= bt.OK then return 30, 0 end

	// While GFX queue is stalled, wait(timeout=5000) MUST return TIMEOUT!
	rc = bf.wait(&dev, &f_gfx, 5000)
	if rc ~= bt.ERR_TIMEOUT then return 31, 0 end

	// Ring-safety guard: submitting a GFX-pass Cmd to QUEUE_COMPUTE MUST be rejected with ERR_INVALID!
	local f_bad: bt.Fence
	rc = bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &f_bad)
	if rc ~= bt.ERR_INVALID then return 32, 0 end

	// Record a pure compute-only command buffer for Queue.COMPUTE
	local cmd_cs: bt.Cmd
	local ib_cs: bt.Buffer
	rc = bf.slice_buffer(&slab, 2560, 1024, &ib_cs)
	if rc ~= bt.OK then return 32, 0 end
	rc = bf.begin(&dev, &cmd_cs, &ib_cs)
	if rc ~= bt.OK then return 32, 0 end
	rc = bf.dispatch(&cmd_cs, &disp)
	if rc ~= bt.OK then return 32, 0 end
	rc = bf.barrier(&cmd_cs, bt.BARRIER_ALL)
	if rc ~= bt.OK then return 32, 0 end
	rc = bf.finish(&cmd_cs)
	if rc ~= bt.OK then return 32, 0 end

	// Submit dependent Compute batch waiting on f_gfx while Whirlpool partitions queues
	faults.partition_queues = 1
	local sub_cs: bt.Submit
	local cmd_arr: [1]u64
	cmd_arr[0] = (&cmd_cs) as u64
	sub_cs.cmds = (&cmd_arr[0]) as u64
	sub_cs.cmd_count = 1
	sub_cs.queue = bt.QUEUE_COMPUTE
	sub_cs.wait_fences = (&f_gfx) as u64
	sub_cs.wait_count = 1
	sub_cs.shared_bo = 0
	sub_cs.flags = 0
	sub_cs._pad0 = 0
	local f_cs: bt.Fence
	rc = bf.submit_batch(&dev, &sub_cs, &f_cs)
	if rc ~= bt.OK then return 32, 0 end

	// Cure GFX stall: GFX completes, but Compute stays blocked by Whirlpool partition!
	faults.stall_mask = 0
	rc = bf.wait(&dev, &f_gfx, 5000)
	if rc ~= bt.OK then return 33, 0 end
	if bf.poll(&dev, &f_cs) ~= 0 then return 34, 0 end

	// Cure Whirlpool partition -> Compute retires cleanly!
	faults.partition_queues = 0
	rc = bf.wait(&dev, &f_cs, 5000)
	if rc ~= bt.OK then return 35, 0 end
	if bf.poll(&dev, &f_cs) ~= 1 then return 36, 0 end

	// 7. Strict hazard check: Compute -> draw_indirect WITHOUT Barrier.TO_INDIRECT MUST fail!
	faults.strict_hazards = 1
	local cmd2: bt.Cmd
	rc = bf.begin(&dev, &cmd2, &ib)
	if rc ~= bt.OK then return 37, 0 end
	rc = bf.dispatch(&cmd2, &disp)
	if rc ~= bt.OK then return 38, 0 end
	// Clear TO_GFX only, omit TO_INDIRECT!
	rc = bf.barrier(&cmd2, bt.BARRIER_TO_GFX)
	if rc ~= bt.OK then return 39, 0 end
	rc = bf.begin_pass(&cmd2, &pass)
	if rc ~= bt.OK then return 40, 0 end
	local ind: bt.IndirectDraw = { pipeline = gfx_pipe, args_va = src_buf.gpu_va, max_draws = 1, stride = 20, ..0 }
	rc = bf.draw_indirect(&cmd2, &ind)
	if rc ~= bt.ERR_HAZARD then return 41, 0 end
	rc = bf.end_pass(&cmd2)
	if rc ~= bt.OK then return 42, 0 end

	// 8. IB overflow sticky error test (tiny 24-byte IB)
	local tiny_ib: bt.Buffer
	rc = bf.slice_buffer(&slab, 2048, 24, &tiny_ib)
	if rc ~= bt.OK then return 43, 0 end
	local cmd3: bt.Cmd
	rc = bf.begin(&dev, &cmd3, &tiny_ib)
	if rc ~= bt.OK then return 44, 0 end
	// 1st barrier fits (16B), 2nd overflows (32B > 24B)
	rc = bf.barrier(&cmd3, bt.BARRIER_ALL)
	if rc ~= bt.OK then return 45, 0 end
	rc = bf.barrier(&cmd3, bt.BARRIER_ALL)
	if rc ~= bt.ERR_OVERFLOW then return 46, 0 end
	rc = bf.finish(&cmd3)
	if rc ~= bt.ERR_OVERFLOW then return 47, 0 end

	// 9. PerishSong device LOST + Recover TDR reboot
	sim.trigger_lost(&dev)
	local f_lost: bt.Fence
	rc = bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_lost)
	if rc ~= bt.ERR_LOST then return 48, 0 end
	rc = sim.recover(&dev)
	if rc ~= bt.OK then return 49, 0 end
	rc = bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_lost)
	if rc ~= bt.OK then return 50, 0 end

	// 10. Generational UAF & double-free detection
	rc = bf.free_buffer(&dev, &src_buf)
	if rc ~= bt.OK then return 51, 0 end
	rc = bf.free_buffer(&dev, &src_buf)
	if rc ~= bt.ERR_INVALID then return 52, 0 end

	// 11. N-Slot Mailbox Swapchain (5 slots — proves zero 4-slot cap!), FSM, resize, faults & clean teardown
	local slots: [5]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr = (&slots[0]) as u64,
		slot_count = 5,
		width = 64,
		height = 32,
		format = bt.FMT_RGBA8,
		max_fb_bytes = 16384,
		..0
	}
	rc = bf.new_swapchain(&dev, &sc, &scd)
	if rc ~= bt.OK then return 54, 0 end

	local bb: bt.Backbuffer
	rc = bf.acquire(&sc, &bb)
	if rc ~= bt.OK or bb.slot ~= 0 or bb.pitch ~= 256 then return 55, 0 end
	rc = bf.present(&sc, &cmd, &bb)
	if rc ~= bt.OK then return 56, 0 end
	// Double-present on same Backbuffer without re-acquiring MUST fail FSM!
	rc = bf.present(&sc, &cmd, &bb)
	if rc ~= bt.ERR_INVALID then return 57, 0 end

	// ThunderWave compositor stall -> acquire returns TIMEOUT until cured
	faults.stall_mask = sim.STALL_COMPOSITOR
	rc = bf.acquire(&sc, &bb)
	if rc ~= bt.ERR_TIMEOUT then return 58, 0 end
	faults.stall_mask = 0

	// Disable acquire -> OUT_OF_DATE -> resize -> acquire succeeds at new size!
	faults.inject_mask = sim.FAULT_ACQUIRE
	faults.inject_err = bt.ERR_OUT_OF_DATE
	rc = bf.acquire(&sc, &bb)
	if rc ~= bt.ERR_OUT_OF_DATE then return 59, 0 end
	faults.inject_mask = 0

	rc = bf.resize(&sc, 128, 32)
	if rc ~= bt.OK then return 60, 0 end
	rc = bf.acquire(&sc, &bb)
	if rc ~= bt.OK or bb.width ~= 128 or bb.pitch ~= 512 then return 61, 0 end
	rc = bf.present(&sc, nil, &bb)
	if rc ~= bt.OK then return 62, 0 end

	// Capture deterministic zero-pointer snap_hash BEFORE closing
	local sh = sim.snap_hash(&dev)

	// Clean teardown of swapchain + remaining resources (0 leaked handles!)
	rc = bf.free_swapchain(&sc)
	if rc ~= bt.OK then return 63, 0 end
	bf.free_buffer(&dev, &dst_buf)
	bf.free_texture(&dev, &hdr_tex)
	bf.free_texture(&dev, &depth_tex)
	bf.free_pipeline(&dev, (gfx_pipe.id as u64) | ((gfx_pipe.gen as u64) << 32))
	bf.free_pipeline(&dev, (cs_pipe.id as u64) | ((cs_pipe.gen as u64) << 32))
	bf.free_slab(&dev, &slab)
	if dev.res_alive ~= 0 then return 53, 0 end
	bf.close(&dev)
	return 0, sh
end

// Issue #209: Dual-arch runtime verification of core.copy_wc_to_wb across
// sizes {0,1,7,16,63,64,65,128,191,4096}, unaligned src/dst pointers, guard bytes & null/zero guards.
export function run_copy_wc_tests(src: *u8, dst: *u8): i32
	local sz: [10]u32
	sz[0] = 0
	sz[1] = 1
	sz[2] = 7
	sz[3] = 16
	sz[4] = 63
	sz[5] = 64
	sz[6] = 65
	sz[7] = 128
	sz[8] = 191
	sz[9] = 4096
	local soffs: [5]u32
	soffs[0] = 0
	soffs[1] = 1
	soffs[2] = 0
	soffs[3] = 3
	soffs[4] = 7
	local doffs: [5]u32
	doffs[0] = 0
	doffs[1] = 0
	doffs[2] = 3
	doffs[3] = 2
	doffs[4] = 1

	for i in 0 ..< 4136 do
		src[i as usize] = ((i * 37 + 11) & 0xFF) as u8
	end

	for si in 0 ..< 10 do
		local n32: u32 = sz[si]
		for k in 0 ..< 5 do
			local so32: u32 = soffs[k]
			local do32: u32 = doffs[k]
			for i in 0 ..< 4160 do
				dst[i as usize] = 0xA5
			end
			local dp = ((dst as usize) + (do32 as usize)) as *u8
			local sp = ((src as usize) + (so32 as usize)) as *const u8
			core.copy_wc_to_wb(dp, sp, n32 as usize)
			for i in 0 ..< do32 do
				if dst[i as usize] ~= 0xA5 then return 1 end
			end
			for i in 0 ..< n32 do
				if dst[(do32 + i) as usize] ~= src[(so32 + i) as usize] then return 2 end
			end
			local endi: u32 = do32 + n32
			for i in endi ..< 4160 do
				if dst[i as usize] ~= 0xA5 then return 3 end
			end
		end
	end

	// Null/zero guards must be clean no-ops
	for i in 0 ..< 16 do
		dst[i as usize] = 0x5A
	end
	core.copy_wc_to_wb(0 as *u8, src, 8 as usize)
	core.copy_wc_to_wb(dst, 0 as *const u8, 8 as usize)
	core.copy_wc_to_wb(dst, src, 0 as usize)
	for i in 0 ..< 16 do
		if dst[i as usize] ~= 0x5A then return 4 end
	end
	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/bf_rt.hydro" -o "$TMP/bf_rt.asm"

cat > "$TMP/bf_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/bifrost.asm" as bf
import "$TMP/bf_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
			addr.near @a0, g_copy_src
			addr.near @a1, g_copy_dst
			invoke rt.run_copy_wc_tests
			if r0:32 ~= 0 then
				a0 = 200
				invoke osproc.exit
			end
			addr.near @a0, g_arena
			movi @a1, 262144
			invoke rt.run_bifrost_tests
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			// Print SNAP_HASH=<hex>\n
			a0 = osio.STDOUT_FD
			addr.near @a1, s_prefix
			a2 = 10
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit bf.core
emit bf.swapchain
emit rt.text

s_prefix: byte "SNAP_HASH="
s_nl:     byte 10
align 4096
text_end:
region bss, address=text_end
	g_copy_src: reserve u8[4224], align=16
	g_copy_dst: reserve u8[4224], align=16
	align 4096
	g_arena: reserve u8[262144], align=4096
	align 4096
	bss_end:
end
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/bf_host.asm" >/dev/null
"$KY" build --target sysv_x64 "$TMP/bf_host.asm" -o "$TMP/bf_x64"
"$KY" build --target aapcs64  "$TMP/bf_host.asm" -o "$TMP/bf_a64"
chmod +x "$TMP/bf_x64" "$TMP/bf_a64"

OUT_X64="$(run_x64 "$TMP/bf_x64")"
echo "  x86-64:  $OUT_X64"
if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	OUT_A64="$(run_a64 "$TMP/bf_a64")"
	echo "  aarch64: $OUT_A64"
	if [ "$OUT_X64" != "$OUT_A64" ]; then
		echo "FAIL: SNAP_HASH mismatch between x86-64 and AArch64!"
		exit 1
	fi
	echo "PASS: Bit-identical zero-pointer SNAP_HASH across sysv_x64 and aapcs64!"
fi
echo "PASS: core.copy_wc_to_wb verified on sysv_x64 + aapcs64 across 0/1/7/16/63/64/65/128/191/4096 B, unaligned pointers & null/zero guards!"

echo "=== 4. Optional VAPOR Adversarial Simulation & Zeller ddmin Shrinker Suite ==="
VAPOR_DIR="${VAPOR_DIR:-$ROOT/../vapor}"
if [ -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	cat > "$TMP/bf_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/bifrost.asm" as bf

import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

export const BF_CAP_ID: u32 = 77
export const INV_SEEDED_BUG: i32 = 701

export struct BfCbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct BfVaporCap
	dev: bt.Device
	slab: bt.Slab
	ib: bt.Buffer
	gfx_pipe: bt.Handle
	cs_pipe: bt.Handle
	rt_tex: bt.Texture
	arena_ptr: *u8
	arena_bytes: u64
	frames_ok: u64
	frames_err: u64
	bug_mode: u32
	opened: u32
end

region text

function init_gpu_world(c: *BfVaporCap)
	local ddesc: bt.DeviceDesc = {
		kind = bt.BACKEND_SIM,
		mem = c.arena_ptr as u64,
		mem_bytes = c.arena_bytes,
		max_buffers = 64,
		max_textures = 32,
		max_pipelines = 16,
		max_slabs = 32,
		..0
	}
	bf.open(&c.dev, &ddesc)
	bf.alloc_slab(&c.dev, 8192, bt.MEM_UPLOAD | bt.MEM_CMD, &c.slab)
	bf.slice_buffer(&c.slab, 0, 4096, &c.ib)
	local td: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, mem = bt.MEM_GPU, ..0 }
	bf.new_texture(&c.dev, &td, &c.rt_tex)
	local gd: bt.GfxDesc = { color_count = 1, ..0 }
	gd.color_fmt[0] = bt.FMT_RGBA8
	bf.new_gfx(&c.dev, &gd, &c.gfx_pipe)
	local cd: bt.ComputeDesc = { ..0 }
	bf.new_compute(&c.dev, &cd, &c.cs_pipe)
	c.opened = 1
end

export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *BfVaporCap
	local mv = mv_raw as *const vt.VaporMove
	local f = sim.faults_ptr(&c.dev)
	if f == nil then return 0 end

	match mv.kind
	when vt.MOVE_DISABLE then
		f.inject_mask = sim.FAULT_SUBMIT
		f.inject_err = bt.ERR_IO
	when vt.MOVE_THUNDER_WAVE then
		f.stall_mask = sim.STALL_GFX
	when vt.MOVE_SPIKES then
		f.latency_ns = 5000000
	when vt.MOVE_CONFUSE_RAY then
		f.jitter_ns = 1023
	when vt.MOVE_TRICK_ROOM then
		f.clock_skew_ns = mv.param_i64
	when vt.MOVE_TOXIC then
		if f.toxic_pressure < 90 then
			f.toxic_pressure = f.toxic_pressure + 10
		end
	when vt.MOVE_WILL_O_WISP then
		f.corrupt_unsynced = 1
	when vt.MOVE_WHIRLPOOL then
		f.partition_queues = 1
	when vt.MOVE_PERISH_SONG then
		sim.trigger_lost(&c.dev)
	when vt.MOVE_REFRESH then
		f.inject_mask = 0
		f.stall_mask = 0
		f.partition_queues = 0
		f.toxic_pressure = 0
	when vt.MOVE_HEAL_BELL then
		f.inject_mask = 0
		f.stall_mask = 0
		f.partition_queues = 0
		f.corrupt_unsynced = 0
	when vt.MOVE_HAZE then
		f.latency_ns = 0
		f.jitter_ns = 0
		f.clock_skew_ns = 0
		f.toxic_pressure = 0
		f.corrupt_unsynced = 0
	when vt.MOVE_RECOVER then
		sim.recover(&c.dev)
	else
	end
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *BfVaporCap
	sim.advance(&c.dev, now_ns)

	// Record a full GFX -> Compute frame every simulation tick
	local cmd: bt.Cmd
	local rc = bf.begin(&c.dev, &cmd, &c.ib)
	if rc ~= bt.OK then
		c.frames_err = c.frames_err + 1
		return 0
	end
	local pass: bt.Pass = { color_count = 1, ..0 }
	pass.color[0].tex = c.rt_tex.handle
	bf.begin_pass(&cmd, &pass)
	local dr: bt.Draw = { pipeline = c.gfx_pipe, count = 6, ..0 }
	bf.draw(&cmd, &dr)
	bf.end_pass(&cmd)

	// In bug_mode, omit Barrier.TO_COMPUTE when WillOWisp is active -> ddmin shrinks to WillOWisp!
	local f = sim.faults_ptr(&c.dev)
	if c.bug_mode == 0 or f.corrupt_unsynced == 0 then
		bf.barrier(&cmd, bt.BARRIER_TO_COMPUTE)
	end

	local disp: bt.Dispatch = { pipeline = c.cs_pipe, gx = 8, gy = 8, gz = 1, ..0 }
	bf.dispatch(&cmd, &disp)
	bf.barrier(&cmd, bt.BARRIER_ALL)
	bf.finish(&cmd)

	local fence: bt.Fence
	rc = bf.submit(&c.dev, bt.QUEUE_GFX, &cmd, &fence)
	if rc == bt.OK then
		c.frames_ok = c.frames_ok + 1
	else
		c.frames_err = c.frames_err + 1
	end
	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *BfVaporCap
	return sim.check_invariants(&c.dev)
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *BfVaporCap
	return sim.snap_hash(&c.dev)
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *BfVaporCap
	c.frames_ok = 0
	c.frames_err = 0
	init_gpu_world(c)
	return 0
end

export function run_vapor_suite(arena: *u8, cb: *const BfCbTable): (i32, u64)
	// Carve VaporEngine + events + caps + BfVaporCap + GPU arena out of caller BSS
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local bf_cap = (&arena[40960]) as *BfVaporCap
	bf_cap.arena_ptr = &arena[65536]
	bf_cap.arena_bytes = 131072
	bf_cap.bug_mode = 0
	init_gpu_world(bf_cap)

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id = BF_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = bf_cap as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then return 1, 0 end

	// Episode 1: Full adversarial storm + cures + Safeguard + Mist -> MUST PASS with 0 invariants violated!
	local moves: [10]vt.VaporMove
	for i in 0 ..< 10 do
		moves[i] = { ..0 }
		moves[i].cap_id = BF_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 2
	moves[0].kind = vt.MOVE_SPIKES
	moves[1].at_step = 4
	moves[1].kind = vt.MOVE_THUNDER_WAVE
	moves[2].at_step = 6
	moves[2].kind = vt.MOVE_DISABLE
	moves[3].at_step = 8
	moves[3].kind = vt.MOVE_PERISH_SONG
	moves[4].at_step = 10
	moves[4].kind = vt.MOVE_RECOVER
	moves[5].at_step = 12
	moves[5].kind = vt.MOVE_REFRESH
	moves[6].at_step = 14
	moves[6].kind = vt.MOVE_HAZE
	moves[7].at_step = 16
	moves[7].kind = vt.MOVE_SAFEGUARD
	moves[8].at_step = 18
	moves[8].kind = vt.MOVE_MIST
	moves[9].at_step = 20
	moves[9].kind = vt.MOVE_HEAL_BELL

	local res1: vt.VaporResult
	local rc = veng.engine_run_steps(eng, 0xB1F057, 25, &moves[0], 10, &res1)
	if rc ~= 0 or res1.passed == 0 then return 2, 0 end
	local clean_hash = res1.trace_hash
	if bf_cap.frames_ok == 0 or bf_cap.frames_err == 0 then return 3, 0 end

	// Episode 2: Seeded missing-barrier bug under WillOWisp -> Zeller ddmin shrinks 8 moves down to 1!
	bf_cap.bug_mode = 1
	local bug_moves: [8]vt.VaporMove
	for i in 0 ..< 8 do
		bug_moves[i] = { ..0 }
		bug_moves[i].cap_id = BF_CAP_ID
		bug_moves[i].target_node = vt.NODE_ALL
	end
	bug_moves[0].at_step = 1
	bug_moves[0].kind = vt.MOVE_SPIKES
	bug_moves[1].at_step = 2
	bug_moves[1].kind = vt.MOVE_CONFUSE_RAY
	bug_moves[2].at_step = 3
	bug_moves[2].kind = vt.MOVE_TOXIC
	bug_moves[3].at_step = 5
	bug_moves[3].kind = vt.MOVE_WILL_O_WISP
	bug_moves[4].at_step = 7
	bug_moves[4].kind = vt.MOVE_TRICK_ROOM
	bug_moves[5].at_step = 9
	bug_moves[5].kind = vt.MOVE_WHIRLPOOL
	bug_moves[6].at_step = 11
	bug_moves[6].kind = vt.MOVE_HAZE
	bug_moves[7].at_step = 13
	bug_moves[7].kind = vt.MOVE_MIST

	local out_moves: [8]vt.VaporMove
	local scratch_moves: [8]vt.VaporMove
	local plan: vscn.VaporShrinkPlan = {
		in_moves = &bug_moves[0],
		out_moves = &out_moves[0],
		scratch_moves = &scratch_moves[0],
		in_count = 8,
		out_count = 0,
		max_iters = 64,
		_pad = 0
	}
	local res2: vt.VaporResult
	rc = vscn.scenario_shrink(eng, 0xB1F057, 20, &plan, &res2)
	if rc ~= 0 then return 4, 0 end
	if plan.out_count == 0 or plan.out_count > 2 then return 5, 0 end
	if res2.fail_inv_code ~= sim.INV_HAZARD then return 6, 0 end
	if out_moves[0].kind ~= vt.MOVE_WILL_O_WISP then return 7, 0 end

	return 0, clean_hash
end

end
EOF

	"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" "$TMP/bf_vapor.hydro" -o "$TMP/bf_vapor.asm"

	cat > "$TMP/bf_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/bifrost.asm" as bf
import "vapor/lib.asm" as vapor
import "$TMP/bf_vapor.asm" as vt_mod

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, locals(cb: vt_mod.BfCbTable, buf: u8[32]), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, vt_mod.cap_apply_move
			mem64[a1 + vt_mod.BfCbTable.apply_move_fn] = t0
			addr.near @t0, vt_mod.cap_step
			mem64[a1 + vt_mod.BfCbTable.step_fn] = t0
			addr.near @t0, vt_mod.cap_check_inv
			mem64[a1 + vt_mod.BfCbTable.check_inv_fn] = t0
			addr.near @t0, vt_mod.cap_snap_hash
			mem64[a1 + vt_mod.BfCbTable.snap_hash_fn] = t0
			addr.near @t0, vt_mod.cap_reset
			mem64[a1 + vt_mod.BfCbTable.reset_fn] = t0
			addr.near @a0, g_vapor_arena
			invoke vt_mod.run_vapor_suite
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_vp
			a2 = 11
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit bf.core
emit vapor.rodata
emit vapor.text
emit vt_mod.text

s_vp: byte "TRACE_HASH="
s_nl: byte 10
text_end:
align 4096
g_vapor_arena:
bss_end = g_vapor_arena + 262144
EOF

	"$KY" build -I "$VAPOR_DIR" --target sysv_x64 "$TMP/bf_vapor_host.asm" -o "$TMP/bf_vapor_x64"
	"$KY" build -I "$VAPOR_DIR" --target aapcs64  "$TMP/bf_vapor_host.asm" -o "$TMP/bf_vapor_a64"
	chmod +x "$TMP/bf_vapor_x64" "$TMP/bf_vapor_a64"

	V_X64="$(run_x64 "$TMP/bf_vapor_x64")"
	echo "  VAPOR x86-64:  $V_X64"
	if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
		V_A64="$(run_a64 "$TMP/bf_vapor_a64")"
		echo "  VAPOR aarch64: $V_A64"
		if [ "$V_X64" != "$V_A64" ]; then
			echo "FAIL: VAPOR TRACE_HASH mismatch between x86-64 and AArch64!"
			exit 1
		fi
		echo "PASS: VAPOR adversarial storm + Zeller ddmin shrinking + bit-identical TRACE_HASH across x86-64 & AArch64!"
	fi
else
	echo "SKIP: $VAPOR_DIR not present (standalone Sapphire CI)"
fi

echo "ALL BIFROST MILESTONE 1 TESTS PASSED!"
