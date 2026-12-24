#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_bf_safemode_live.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
	echo "SKIP: no /dev/dri/renderD* nodes present"
	exit 0
fi

cat > "$TMP/safemode_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/os/time.asm" as ostime
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as three
import "std/gpu/amd/pm4_verify.asm" as pm4v

export struct SafeShaders
	xor_cs: bt.Program
	std_vs: bt.Program
	std_fs: bt.Program
end

export struct SafeReport
	igpu_ok:          u64
	igpu_rejects:     u64
	dgpu_ok:          u64
	dgpu_rejects:     u64
	dgpu_1k_val_ns:   u64
	dgpu_1k_noval_ns: u64
	err_code:         i32
	_pad0:            u32
end

region text

// Test 1: Isolated non-display GPU (POWER_LOW -> Radeon 610M) with DEV_FLAG_VALIDATE_PM4
function test_igpu_safemode(sh: *const SafeShaders, arena: *u8, out: *SafeReport): i32
	local adps: [8]bt.Adapter
	local nadp: u32 = 0
	bfa.adapters(&adps[0], 8, bt.POWER_LOW, &nadp)
	if nadp < 3 or adps[0].kind ~= bt.BACKEND_AMD then
		return 0
	end

	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind      = bt.BACKEND_AUTO,
		power     = bt.POWER_LOW,
		flags     = bt.DEV_FLAG_VALIDATE_PM4,
		mem       = arena as u64,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&dev, &dd) ~= bt.OK then return 10 end

	local pipe: bt.Handle
	local cdesc: bt.ComputeDesc = { prog = sh.xor_cs, ..0 }
	if bf.new_compute(&dev, &cdesc, &pipe) ~= bt.OK then bf.close(&dev); return 11 end

	local slab: bt.Slab
	local temp_slab: bt.Slab
	if bf.alloc_slab(&dev, 262144, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then bf.close(&dev); return 12 end
	if bf.alloc_slab(&dev, 65536, bt.MEM_UPLOAD | bt.MEM_READBACK, &temp_slab) ~= bt.OK then bf.free_slab(&dev, &slab); bf.close(&dev); return 13 end

	local ib: bt.Buffer
	local fb: bt.Buffer
	bf.slice_buffer(&slab, 0, 65536, &ib)
	bf.slice_buffer(&slab, 65536, 65536, &fb)

	local unif: [4]u32
	unif[0] = 64
	local disp: bt.Dispatch = { pipeline = pipe, gx = 8, gy = 8, gz = 1, push_ptr = (&unif[0]) as u64, push_bytes = 4, ..0 }
	disp.buf_va[0] = fb.gpu_va

	// A. Valid compute submit under DEV_FLAG_VALIDATE_PM4 -> MUST PASS & produce bit-exact pixel!
	local cmd: bt.Cmd
	local fence: bt.Fence
	bf.begin(&dev, &cmd, &ib)
	bf.dispatch(&cmd, &disp)
	bf.finish(&cmd)
	if bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 14 end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 15 end
	local fb32 = fb.cpu_va as *const u32
	local exp = (17 as u32) | ((23 as u32) << 8) | (((17 ^ 23) as u32) << 16) | 0xff000000
	if fb32[23 * 64 + 17] ~= exp then return 16 end
	out.igpu_ok = 1

	// B. Adversarial 1: Corrupt ib[0] to 0x3f800000 (float 1.0f!) -> MUST reject in userspace with HAZARD + PM4_ERR_BAD_HEADER (-6)!
	local ib32 = ib.cpu_va as *u32
	local saved_dw0 = ib32[0]
	ib32[0] = 0x3f800000
	local rc = bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &fence)
	if rc ~= bt.ERR_HAZARD then return 17 end
	if ((dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_HEADER then return 18 end
	ib32[0] = saved_dw0
	out.igpu_rejects = out.igpu_rejects + 1

	// C. Adversarial 2: Inject PKT3_PFP_SYNC_ME (0xc0004200, 0) into compute IB -> MUST reject with HAZARD + PM4_ERR_RING_VIOL (-9)!
	ib32[0] = 0xc0004200
	ib32[1] = 0
	cmd.cursor = 8
	rc = bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &fence)
	if rc ~= bt.ERR_HAZARD then return 19 end
	if ((dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_RING_VIOL then return 20 end
	out.igpu_rejects = out.igpu_rejects + 1

	// Replay one validated stream across rings. The dependency must complete
	// before the next submission rewrites the shared packet storage.
	local grid = temp_slab.cpu_va as *u32
	grid[0] = 8
	grid[1] = 8
	grid[2] = 1
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 50 end
	if bf.dispatch(&cmd, &disp) ~= bt.OK then return 51 end
	local sync_start = cmd.cursor
	if bf.barrier(&cmd, bt.BARRIER_ALL) ~= bt.OK then return 52 end
	// One partial flush, one cache acquire, one graphics front-end sync.
	if cmd.cursor - sync_start ~= (2 + 8 + 2) * 4 then return 68 end
	if bf.dispatch_indirect(&cmd, temp_slab.gpu_va, 0) ~= bt.OK then return 53 end
	if bf.finish(&cmd) ~= bt.OK then return 54 end
	local stream = (&cmd) as u64
	local batch: bt.Submit = { cmds = (&stream) as u64, ..0 }
	local previous: bt.Fence
	local recorded_flags = cmd.flags
	if bf.submit_batch(&dev, &batch, &fence) ~= bt.ERR_INVALID then return 59 end
	batch.cmd_count = 1
	batch.queue = 2
	if bf.submit_batch(&dev, &batch, &fence) ~= bt.ERR_INVALID then return 60 end
	if bf.submit(&dev, batch.queue, &cmd, &fence) ~= bt.ERR_INVALID then return 61 end
	batch.wait_count = 1
	batch.queue = bt.QUEUE_COMPUTE
	if bf.submit_batch(&dev, &batch, &fence) ~= bt.ERR_INVALID or cmd.flags ~= recorded_flags then return 58 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &previous) ~= bt.OK then return 55 end
	for replay in 0 ..< 3 do
		batch.queue = bt.QUEUE_COMPUTE
		if replay == 2 then batch.queue = bt.QUEUE_GFX end
		batch.wait_fences = (&previous) as u64
		if bf.submit_batch(&dev, &batch, &fence) ~= bt.OK then return 56 end
		previous = fence
	end
	if bf.wait(&dev, &previous, 5000000000) ~= bt.OK then return 57 end
	if cmd.flags ~= recorded_flags then return 62 end

	// A missing padding packet must not let replay overwrite the next command.
	if bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &fence) ~= bt.OK then return 63 end
	if bf.wait(&dev, &fence, 5000000000) ~= bt.OK then return 64 end
	local word: u64 = 0
	local limit = cmd.cursor >> 2
	while word < limit and ib32[word] ~= 0xc0021602 do
		if ib32[word] == 0xffff1000 then
			word = word + 1
		else
			word = word + (((ib32[word] >> 16) & 16383) as u64) + 2
		end
	end
	if word + 7 > limit then return 65 end
	ib32[word + 4] = 0xffff1000
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.ERR_INVALID then return 66 end
	if ib32[word + 4] ~= 0xffff1000 then return 67 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.ERR_INVALID then return 69 end

	// D. Adversarial 3: GPU UAF — record dispatch using temp_slab, free temp_slab, then submit -> MUST reject with PM4_ERR_MMU_BOUNDS (-12) + exact bad_va!
	local uaf_va = temp_slab.gpu_va
	disp.buf_va[0] = uaf_va
	bf.begin(&dev, &cmd, &ib)
	bf.dispatch(&cmd, &disp)
	bf.finish(&cmd)
	bf.free_slab(&dev, &temp_slab)
	rc = bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &fence)
	if rc ~= bt.ERR_HAZARD then return 21 end
	if ((dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_MMU_BOUNDS then return 22 end
	if dev.aux1 ~= uaf_va then return 23 end
	out.igpu_rejects = out.igpu_rejects + 1

	bf.free_slab(&dev, &slab)
	bf.close(&dev)
	return 0
end

// Test 2: Discrete RX 6700 XT (POWER_HIGH) with DEV_FLAG_VALIDATE_PM4 on 1,000-draw 720p D32F PBR + live fault rejection
function test_dgpu_safemode(sh: *const SafeShaders, arena: *u8, out: *SafeReport): i32
	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind      = bt.BACKEND_AUTO,
		power     = bt.POWER_HIGH,
		flags     = bt.DEV_FLAG_VALIDATE_PM4,
		mem       = arena as u64,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&dev, &dd) ~= bt.OK then return 30 end

	local std_pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		vs          = sh.std_vs,
		fs          = sh.std_fs,
		color_count = 1,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_BACK,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(&dev, &gdesc, &std_pipe) ~= bt.OK then bf.close(&dev); return 31 end

	local rt_col: bt.Texture
	local rt_dep: bt.Texture
	local td_col: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	local td_dep: bt.TextureDesc = { width = 1280, height = 720, format = bt.FMT_D32F,  mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(&dev, &td_col, &rt_col) ~= bt.OK then return 32 end
	if bf.new_texture(&dev, &td_dep, &rt_dep) ~= bt.OK then return 33 end

	local renderer: three.Renderer
	local rcfg: three.RendererConfig = {
		standard_pipe  = std_pipe,
		basic_pipe     = std_pipe,
		depth_tex      = rt_dep.handle,
		ib_bytes       = 131072,
		ubo_bytes      = 524288,
		geo_slab_bytes = 131072,
		clear_bgra     = 0xFF0E121B,
		flags          = 0
	}
	if renderer:init(&dev, nil, &rcfg) ~= bt.OK then return 34 end

	local geo_box: three.Geometry
	three.box_geometry(&renderer, 0.35, 0.35, 0.35, &geo_box)
	local mat_pbr: three.Material
	three.material_standard(0x3399FF, 0.25, 0.80, &mat_pbr)

	local nodes_p  = (&arena[131072]) as *three.SceneNode
	local lights_p = (&arena[1048576]) as *three.Light
	local scene: three.Scene
	scene:init(nodes_p, 1024, lights_p, 8)
	scene:add_directional_light(-0.6, -1.0, -0.7, 0xFFF5E8, 2.5)
	for r in 0 ..< 25 do
		for c in 0 ..< 40 do
			local mh = scene:add_mesh(&geo_box, &mat_pbr)
			scene:set_position(mh, ((c as f32) - 19.5) * 0.55, ((r as f32) - 12.0) * 0.55, -4.0)
		end
	end
	local cam: three.Camera
	cam:perspective(55.0, 1.7777778, 0.1, 100.0)
	cam:set_position(0.0, 0.0, 14.0)
	cam:look_at(0.0, 0.0, -4.0)

	// A. Render 1,000-draw 720p D32F PBR scene WITH live DEV_FLAG_VALIDATE_PM4 ON!
	local ctex_h = (rt_col.handle.id as u64) | ((rt_col.handle.gen as u64) << 32)
	local fence: bt.Fence
	local t0 = ostime.clock_monotonic_ns()
	local rc = renderer:render_to_target(&scene, &cam, ctex_h, &fence)
	local t1 = ostime.clock_monotonic_ns()
	if rc ~= bt.OK then return 35 end
	if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 36 end
	out.dgpu_1k_val_ns = t1 - t0

	// Verify lit pixels rendered!
	local vp = rt_col.cpu_va as *const u32
	local row360 = (360 as usize) * ((rt_col.pitch >> 2) as usize)
	local lit: u32 = 0
	for px in 0 ..< 1280 do
		if vp[row360 + (px as usize)] ~= 0xFF0E121B then lit = lit + 1 end
	end
	if lit == 0 then return 37 end
	out.dgpu_ok = 1

	// Measure same 1,000-draw render with validation flag temporarily cleared for overhead comparison
	dev.flags = 0
	local t2 = ostime.clock_monotonic_ns()
	rc = renderer:render_to_target(&scene, &cam, ctex_h, &fence)
	local t3 = ostime.clock_monotonic_ns()
	if rc ~= bt.OK then return 38 end
	bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF)
	out.dgpu_1k_noval_ns = t3 - t2
	dev.flags = bt.DEV_FLAG_VALIDATE_PM4

	// B. Adversarial 1 on RX 6700 XT: Privileged GRBM_GFX_INDEX (0x30800) UCONFIG write -> MUST reject with PM4_ERR_BAD_REG (-10)!
	local bad_cmd: bt.Cmd
	bf.begin(&dev, &bad_cmd, &renderer.ib_buf)
	local ib32 = renderer.ib_buf.cpu_va as *u32
	// PKT3_SET_UCONFIG_REG (0x79), count=1, reg=(0x30800 - 0x30000)>>2 = 0x200
	ib32[0] = 0xc0017900
	ib32[1] = 0x00000200
	ib32[2] = 0xe0000000
	bad_cmd.cursor = 12
	bad_cmd.state  = 3 // FINISHED
	rc = bf.submit(&dev, bt.QUEUE_GFX, &bad_cmd, &fence)
	if rc ~= bt.ERR_HAZARD then return 39 end
	if ((dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_REG then return 40 end
	out.dgpu_rejects = out.dgpu_rejects + 1

	// C. Adversarial 2: Atomic submit_batch rejection — IB #0 is valid NOP, IB #1 is 0x3f800000 garbage -> whole batch rejected before IB #0!
	local ok_ib: bt.Buffer
	local bad_ib: bt.Buffer
	bf.slice_buffer(&renderer.ib_slab, 0, 4096, &ok_ib)
	bf.slice_buffer(&renderer.ib_slab, 4096, 4096, &bad_ib)
	local ok_cmd: bt.Cmd
	bf.begin(&dev, &ok_cmd, &ok_ib)
	local ok32 = ok_ib.cpu_va as *u32
	ok32[0] = 0xffff1000 // valid 1-dword PKT3_NOP pad
	ok_cmd.cursor = 4
	bf.finish(&ok_cmd)
	bf.begin(&dev, &bad_cmd, &bad_ib)
	local bad32 = bad_ib.cpu_va as *u32
	bad32[0] = 0x3f800000
	bad_cmd.cursor = 4
	bad_cmd.state = 3
	local cmd_ptrs: [2]u64
	cmd_ptrs[0] = (&ok_cmd) as u64
	cmd_ptrs[1] = (&bad_cmd) as u64
	local sub: bt.Submit = { queue = bt.QUEUE_GFX, cmds = (&cmd_ptrs[0]) as u64, cmd_count = 2, ..0 }
	rc = bf.submit_batch(&dev, &sub, &fence)
	if rc ~= bt.ERR_HAZARD then return 41 end
	if ((dev.aux0 & 0xffffffff) as i32) ~= pm4v.PM4_ERR_BAD_HEADER then return 42 end
	out.dgpu_rejects = out.dgpu_rejects + 1

	renderer:destroy()
	bf.free_texture(&dev, &rt_col)
	bf.free_texture(&dev, &rt_dep)
	bf.close(&dev)
	return 0
end

export function run_safemode_live(sh: *const SafeShaders, arena: *u8, out: *SafeReport): i32
	out.* = { ..0 }
	// Gate 1: non-display GPU (Radeon 610M) FIRST!
	local rc = test_igpu_safemode(sh, arena, out)
	if rc ~= 0 then out.err_code = rc; return rc end
	// Gate 2: discrete GPU (RX 6700 XT) SECOND!
	rc = test_dgpu_safemode(sh, arena, out)
	if rc ~= 0 then out.err_code = rc; return rc end
	return 0
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/safemode_rt.hydro" -o "$TMP/safemode_rt.asm"

cat > "$TMP/safemode_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as three
import "std/bifrost/shaders.asm" as sh
import "$TMP/safemode_rt.asm" as sr

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

shader compute xor_rgba, local=(8, 8, 1)
	buffer fb @ 0
	uniform width @ 0
	let gx @ v0, gy @ v1, w @ v2, off @ v3, x @ v4, g8 @ v5, b16 @ v6, px @ v7
	gx  = global_id.x
	gy  = global_id.y
	w   = width
	off = gy * w
	off = off + gx
	off = off << 2
	x   = gx ^ gy
	g8  = gy << 8
	px  = gx | g8
	b16 = x << 16
	px  = px | b16
	px  = px | 0xff000000
	store32 fb[off], px
	end_shader
end

print_kv:
	do
		let lbl @ abi.arg0, lsz @ abi.arg1, val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let v_s @ abi.s0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			v_s := val
			a2 := lsz
			a1 := lbl
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := v_s
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, locals(ssh: sr.SafeShaders, rep: sr.SafeReport), align 16
			addr_stack @a0, frame.ssh
			movi @a1, sr.SafeShaders.SIZE
			invoke core._zero

			addr.near @t0, k_xor
			mem64[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.code_ptr] = t0
			movi @t0, k_xor.SIZE
			mem64[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.code_bytes] = t0
			movi @t0, k_xor.INSTRLEN
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.instr_units] = t0:32
			movi @t0, k_xor.FULLREGS
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.full_regs] = t0:32
			movi @t0, k_xor.CONSTVEC4S
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.const_vec4s] = t0:32
			movi @t0, k_xor.BUF_CBASE
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.buf_cbase] = t0:32
			movi @t0, k_xor.USER_CBASE
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.user_cbase] = t0:32
			movi @t0, k_xor.BRANCHSTACK
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.branchstack] = t0:32
			movi @t0, k_xor.LOCAL_X
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.local_x] = t0:32
			movi @t0, k_xor.LOCAL_Y
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.local_y] = t0:32
			movi @t0, k_xor.LOCAL_Z
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.local_z] = t0:32
			movi @t0, k_xor.NUM_BUFS
			mem32[stack + frame.ssh + sr.SafeShaders.xor_cs + bt.Program.num_bufs] = t0:32

			addr.near @t0, k_vs
			mem64[stack + frame.ssh + sr.SafeShaders.std_vs + bt.Program.code_ptr] = t0
			movi @t0, k_vs.SIZE
			mem64[stack + frame.ssh + sr.SafeShaders.std_vs + bt.Program.code_bytes] = t0
			movi @t0, k_vs.FULLREGS
			mem32[stack + frame.ssh + sr.SafeShaders.std_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_vs.CONSTVEC4S
			mem32[stack + frame.ssh + sr.SafeShaders.std_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_fs
			mem64[stack + frame.ssh + sr.SafeShaders.std_fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs.SIZE
			mem64[stack + frame.ssh + sr.SafeShaders.std_fs + bt.Program.code_bytes] = t0
			movi @t0, k_fs.FULLREGS
			mem32[stack + frame.ssh + sr.SafeShaders.std_fs + bt.Program.full_regs] = t0:32

			addr_stack @a0, frame.ssh
			addr.near @a1, g_safe_arena
			addr_stack @a2, frame.rep
			invoke sr.run_safemode_live
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			addr.near @a0, s_iok
			a1 = 8
			a2 = mem64[stack + frame.rep + sr.SafeReport.igpu_ok]
			invoke print_kv
			addr.near @a0, s_irej
			a1 = 13
			a2 = mem64[stack + frame.rep + sr.SafeReport.igpu_rejects]
			invoke print_kv
			addr.near @a0, s_dok
			a1 = 8
			a2 = mem64[stack + frame.rep + sr.SafeReport.dgpu_ok]
			invoke print_kv
			addr.near @a0, s_drej
			a1 = 13
			a2 = mem64[stack + frame.rep + sr.SafeReport.dgpu_rejects]
			invoke print_kv
			addr.near @a0, s_vns
			a1 = 15
			a2 = mem64[stack + frame.rep + sr.SafeReport.dgpu_1k_val_ns]
			invoke print_kv
			addr.near @a0, s_nvns
			a1 = 17
			a2 = mem64[stack + frame.rep + sr.SafeReport.dgpu_1k_noval_ns]
			invoke print_kv

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit smem.text
emit osproc.text
emit osio.text
emit ostime.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit three.text
emit sr.text

align 256
k_xor: emit xor_rgba as amd_rdna2
align 256
k_vs:  emit sh.standard_vs as amd_rdna2
align 256
k_fs:  emit sh.standard_fs as amd_rdna2

s_iok:  byte "igpu_ok="
s_irej: byte "igpu_rejects="
s_dok:  byte "dgpu_ok="
s_drej: byte "dgpu_rejects="
s_vns:  byte "dgpu_1k_val_ns="
s_nvns: byte "dgpu_1k_noval_ns="
s_nl:   byte 10

text_end:
align 4096
g_safe_arena:
bss_end = g_safe_arena + 2097152
EOF

"$KY" build --target sysv_x64 "$TMP/safemode_host.asm" -o "$TMP/safemode_live"
chmod +x "$TMP/safemode_live"

T_BEFORE="$(date '+%Y-%m-%d %H:%M:%S')"
"$TMP/safemode_live" > "$TMP/out.txt"
cat "$TMP/out.txt"

# Verify 0 kernel amdgpu faults/timeouts/resets occurred during adversarial live safe-mode execution!
if command -v journalctl >/dev/null 2>&1; then
	KM="$(journalctl -k --since "$T_BEFORE" --no-pager 2>/dev/null | grep -iE "amdgpu.*(error|fault|timeout|reset|illegal)" || true)"
	if [ -n "$KM" ]; then
		echo "FAIL: kernel amdgpu error detected during safe-mode test!"
		echo "$KM"
		exit 1
	fi
	echo "PASS: 0 kernel amdgpu faults/timeouts/resets during live safe-mode & adversarial rejection tests!"
fi
echo "ALL BIFROST LIVE SAFE-MODE TESTS PASSED!"
