#!/usr/bin/env bash
# tests/test_bifrost_gpu_particles.sh — GPU Particle Update & GPU-Resident Render Tests
# Proves:
#   1. Hydro check + 6-ABI pin-safe contract, lint & fmt proofs on std/bifrost/gpu_particles.asm
#   2. 0-byte import proof
#   3. 12-target lowering for `particle_step_cs`, `particle_sort_cs`, `particle_compact_cs`,
#      `particle_pack_cs` and `particle_expand_billboards_cs` (shader_ir, amd_rdna2/3, spirv10,
#      adreno_a7xx, intel_gen12/xe2, nvidia_sm80, apple_msl, dxil, cpu_x64_avx2, cpu_a64_neon)
#   4. Dual-arch (sysv_x64 + aapcs64 via QEMU) live execution on Bifrost CPU backend (shader_ir):
#        - Simulation parity vs CPU reference `ergo_anim.particle_system_step`
#        - Capability gating: requires CAP_INLINE_COMPUTE | CAP_INDEXED only; direct indexed
#          draw works without any indirect-draw capability
#        - GPU-resident simulate -> deterministic no-atomic per-source billboard expansion
#          (degenerate indices for dead slots) -> direct indexed draw with ZERO host sync/readback,
#          compared pixel-by-pixel against CPU `particle_build_billboards` reference
#          (RH/LH handedness & culling, reversed-depth custom_view, raw uploaded rotation
#          wrapping, R32U pick IDs, stable pick_base + source slot across >64 workgroups,
#          all-expired & zero-count draws)
#   5. Live AMD: shared-memory sorting, stable compaction and device-written indexed draws.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_bifrost_gpu_particles.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Hydro Check & 6-ABI Pin-Safe Contract Proofs ==="
GP_ASM="$ROOT/std/bifrost/gpu_particles.asm"
"$HYDRO" check "$ROOT/std/bifrost/gpu_particles.hydro" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$GP_ASM" >/dev/null
echo "PASS: 6-ABI contract/pin/lint/fmt proofs"

echo "=== 2. 0-Byte Import Proof ==="
cat > "$TMP/zero_import.asm" <<EOF
import "$GP_ASM" as gp
EOF
"$SAP" build -t sysv_x64 "$TMP/zero_import.asm" -o "$TMP/zero_import.bin"
ZERO_SZ=$(wc -c < "$TMP/zero_import.bin")
if [ "$ZERO_SZ" -ne 0 ]; then
	echo "FAIL: gpu_particles.asm emitted $ZERO_SZ bytes on import (expected 0)" >&2
	exit 1
fi
echo "PASS: 0-byte import"

echo "=== 3. Portable Compute Shader Lowering (12 targets plus optional workgroup tiles) ==="
for tgt in shader_ir amd_rdna2 amd_rdna3 spirv10 adreno_a7xx intel_gen12 intel_xe2 nvidia_sm80 apple_msl dxil cpu_x64_avx2 cpu_a64_neon; do
	cat > "$TMP/lower_$tgt.asm" <<EOF
import "$GP_ASM" as gp
k_step: emit gp.particle_step_cs as $tgt
k_expand: emit gp.particle_expand_billboards_cs as $tgt
k_sort: emit gp.particle_sort_cs as $tgt
k_compact: emit gp.particle_compact_cs as $tgt
k_pack: emit gp.particle_pack_cs as $tgt
assert k_pack.SIZE > 0
EOF
	# CPU uses the global merge; the optional tile requires workgroup synchronization.
	if [[ $tgt != cpu_* ]]; then
		printf 'k_tile: emit gp.particle_tile_cs as %s\nassert k_tile.SIZE > 0\n' "$tgt" >> "$TMP/lower_$tgt.asm"
		printf 'k_scan: emit gp.particle_scan_tile_cs as %s\nassert k_scan.SIZE > 0\n' "$tgt" >> "$TMP/lower_$tgt.asm"
	fi
	"$SAP" build -t sysv_x64 "$TMP/lower_$tgt.asm" -o "$TMP/lower_$tgt.bin"
	SZ=$(wc -c < "$TMP/lower_$tgt.bin")
	if [ "$SZ" -le 0 ]; then
		echo "FAIL: $tgt lowered to 0 bytes" >&2
		exit 1
	fi
done
echo "PASS: 12-target lowering (particle_step_cs + particle_expand_billboards_cs + particle_sort_cs + particle_compact_cs + particle_pack_cs)"

echo "=== 4. Building Shared Hydro Test Suite ==="
cat > "$TMP/test_runner.hydro" <<EOF
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as three
import "std/bifrost/ergo_anim.asm" as anim
import "$GP_ASM" as gp

export struct TestArgs
	arena:        u64
	kind:         u32
	_pad0:        u32
	prog:         bt.Program
	expand_prog:  bt.Program
	sort_prog:    bt.Program
	pack_prog:    bt.Program
	tile_prog:    bt.Program
	compact_prog: bt.Program
	scan_prog:    bt.Program
	game_vs_prog: bt.Program
	game_fs_prog: bt.Program
end

struct GameUniforms
	mvp:            [16]f32
	model:          [16]f32
	base_color:     [4]f32
	emissive_rough: [4]f32
	cam_pos_metal:  [4]f32
	light_dir_int:  [4]f32
	light_col_amb:  [4]f32
	pt_pos_int:     [4]f32
	pt_col_pad:     [4]f32
	extra0:         u32
	fog_packed:     u32
	pick_base:      u32
	fog_inv_range:  f32
end
const assert(sizeof(GameUniforms) == 256)

union F32Bits
	f: f32
	u: u32
end

region text

function _f32_abs(x: f32): f32
	if x < 0.0 then return -x end
	return x
end

function _f32_from_bits(u: u32): f32
	local b: F32Bits = { u = u }
	return b.f
end

function _f32_to_bits(x: f32): u32
	local b: F32Bits = { f = x }
	return b.u
end

function _f32_is_finite(x: f32): bool
	return (_f32_to_bits(x) & 0x7F800000) ~= 0x7F800000
end

function _near(a: f32, b: f32, eps: f32): bool
	return _f32_abs(a - b) <= eps
end

function _caps_no_inline_compute(_dev: *const bt.Device, out: *bt.Caps): i32
	out.* = {
		flags = bt.CAP_INDEXED,
		..0
	}
	return bt.OK
end

function _caps_no_indexed(_dev: *const bt.Device, out: *bt.Caps): i32
	out.* = {
		flags = bt.CAP_INLINE_COMPUTE,
		..0
	}
	return bt.OK
end

function _caps_direct_indexed_only(_dev: *const bt.Device, out: *bt.Caps): i32
	out.* = {
		flags = bt.CAP_INLINE_COMPUTE | bt.CAP_INDEXED,
		..0
	}
	return bt.OK
end

function _new_buffer_oom(_dev: *bt.Device, _desc: *const bt.BufferDesc, _out_buf: *bt.Buffer): i32
	return bt.ERR_OOM
end

function _verify_parity(cpu_sys: *const anim.ParticleSystem, gpu_sys: *const anim.ParticleSystem, err_base: i32): i32
	if gpu_sys.count ~= cpu_sys.count then
		return err_base + 1
	end
	for i in 0 ..< cpu_sys.count do
		local c = &cpu_sys.particles[i as usize]
		local g = &gpu_sys.particles[i as usize]
		if g.id ~= c.id then return err_base + 2 end
		if not _near(g.pos.x, c.pos.x, 0.0005) then return err_base + 3 end
		if not _near(g.pos.y, c.pos.y, 0.0005) then return err_base + 4 end
		if not _near(g.pos.z, c.pos.z, 0.0005) then return err_base + 5 end
		if not _near(g.vel.x, c.vel.x, 0.0005) then return err_base + 6 end
		if not _near(g.vel.y, c.vel.y, 0.0005) then return err_base + 7 end
		if not _near(g.vel.z, c.vel.z, 0.0005) then return err_base + 8 end
		if not _near(g.age, c.age, 0.0002) then return err_base + 9 end
		if not _near(g.lifetime, c.lifetime, 0.0002) then return err_base + 10 end
		if not _near(g.rotation, c.rotation, 0.001) then return err_base + 11 end
		if not _near(g.spin, c.spin, 0.0002) then return err_base + 12 end
		if not _near(g.size_start, c.size_start, 0.0001) then return err_base + 13 end
		if not _near(g.size_end, c.size_end, 0.0001) then return err_base + 14 end
		if g.color_start ~= c.color_start then return err_base + 15 end
		if g.color_end ~= c.color_end then return err_base + 16 end
		if g.flags ~= c.flags then return err_base + 17 end
	end
	return 0
end

// Count direct launches and verify the exact PFP-synchronized indirect grid.
function _check_launches(cmd: *const bt.Cmd, start: u64, direct: u32, address: u64): bool
	local words = cmd.ib_cpu_va as *const u32
	local i = start >> 2
	local limit = cmd.cursor >> 2
	local synced = false
	local found = false
	local launches: u32 = 0
	local base: u64 = 0
	while i < limit do
		local header = words[i]
		local opcode = (header >> 8) & 255
		local size = (((header >> 16) & 16383) + 2) as u64
		if (header >> 30) ~= 3 or i + size > limit then return false end
		if opcode == 0x15 then launches = launches + 1 end
		if opcode == 0x42 then synced = true end
		if opcode == 0x11 and size == 4 and words[i + 1] == 1 then
			base = (words[i + 2] as u64) | ((words[i + 3] as u64) << 32)
		end
		if opcode == 0x16 then
			if found or not synced or size ~= 3 or base + (words[i + 1] as u64) ~= address then return false end
			found = true
		end
		i = i + size
	end
	return launches == direct and found == (address ~= 0)
end

export function run_gpu_particle_tests(args: *const TestArgs): i32
	if args.kind ~= bt.BACKEND_AMD then return _run_particles(args, bt.POWER_ANY) end
	local status = _run_particles(args, bt.POWER_LOW)
	if status ~= bt.OK then return status end
	return _run_particles(args, bt.POWER_HIGH)
end

function _run_particles(args: *const TestArgs, power: u32): i32
	local dev: bt.Device = { ..0 }
	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = power,
		flags     = 0,
		mem       = args.arena,
		mem_bytes = 524288,
		..0
	}
	if args.kind == bt.BACKEND_AMD then dd.flags = bt.DEV_FLAG_VALIDATE_PM4 end
	if bfa.open(&dev, &dd) ~= bt.OK then
		return 1
	end

	local cdesc: bt.ComputeDesc = {
		prog  = args.prog,
		flags = 0,
		_pad0 = 0
	}
	local pipe: bt.Handle = { ..0 }
	if bf.new_compute(&dev, &cdesc, &pipe) ~= bt.OK then
		bf.close(&dev)
		return 2
	end

	local ib_desc: bt.BufferDesc = {
		size  = 65536,
		mem   = bt.MEM_UPLOAD | bt.MEM_GPU,
		align = 256,
		..0
	}
	local ib: bt.Buffer = { ..0 }
	if bf.new_buffer(&dev, &ib_desc, &ib) ~= bt.OK then
		bf.free_pipeline(&dev, ((pipe.gen as u64) << 32) | (pipe.id as u64))
		bf.close(&dev)
		return 3
	end
	local cmd: bt.Cmd = { ..0 }

	// ---- A. Negative validation tests on init ----
	local gps: gp.GpuParticles = { ..0 }
	local bad_cfg: gp.GpuParticlesConfig = { dev = nil, step_pipe = pipe, max_particles = 16, flags = 0 }
	if gp.init(&gps, &bad_cfg) ~= bt.ERR_INVALID then return 10 end
	bad_cfg = { dev = &dev, step_pipe = { id = 0, gen = 0 }, max_particles = 16, flags = 0 }
	if gp.init(&gps, &bad_cfg) ~= bt.ERR_INVALID then return 11 end
	bad_cfg = { dev = &dev, step_pipe = pipe, max_particles = 0, flags = 0 }
	if gp.init(&gps, &bad_cfg) ~= bt.ERR_INVALID then return 12 end
	bad_cfg = { dev = &dev, step_pipe = pipe, max_particles = 16, flags = 1 }
	if gp.init(&gps, &bad_cfg) ~= bt.ERR_INVALID then return 13 end
	bad_cfg.flags = 0
	bad_cfg.max_particles = 0x04000001
	if gp.init(&gps, &bad_cfg) ~= bt.ERR_OVERFLOW then return 375 end

	local cfg: gp.GpuParticlesConfig = {
		dev           = &dev,
		step_pipe     = pipe,
		max_particles = 160,
		flags         = 0
	}
	if gp.init(&gps, &cfg) ~= bt.OK then return 14 end
	// Guard reinit: calling init on an already-initialized GpuParticles must fail without leaking.
	if gp.init(&gps, &cfg) ~= bt.ERR_INVALID then return 18 end

	// Backing storage in caller arena (offset 512 KiB+)
	local cpu_buf   = (args.arena + 0x80000) as *anim.Particle
	local gpu_buf   = (args.arena + 0x84000) as *anim.Particle
	local small_buf = (args.arena + 0x88000) as *anim.Particle

	local sys_cpu: anim.ParticleSystem = { ..0 }
	local sys_gpu: anim.ParticleSystem = { ..0 }
	local sys_small: anim.ParticleSystem = { ..0 }
	if anim.particle_system_init(&sys_cpu, cpu_buf, 128, 0x123456789ABCDEF0) ~= anim.OK then return 15 end
	if anim.particle_system_init(&sys_gpu, gpu_buf, 192, 0x123456789ABCDEF0) ~= anim.OK then return 16 end
	if anim.particle_system_init(&sys_small, small_buf, 4, 1) ~= anim.OK then return 17 end

	local grav: three.Vec3 = { x = 0.5, y = -9.81, z = -1.25 }
	anim.particle_system_set_forces(&sys_cpu, &grav, 0.35)
	anim.particle_system_set_forces(&sys_gpu, &grav, 0.35)

	// ---- B. Zero-count record & negative step descriptors ----
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 20 end
	local bind_only: bt.Dispatch = { pipeline = pipe, flags = bt.DISPATCH_BIND_ONLY, ..0 }
	local initial_cursor = cmd.cursor
	if args.kind == bt.BACKEND_CPU then
		if bf.dispatch(&cmd, &bind_only) ~= bt.ERR_UNSUPPORTED then return 446 end
	else
		bind_only.push_bytes = 4
		if bf.dispatch(&cmd, &bind_only) ~= bt.ERR_INVALID then return 447 end
		bind_only.push_bytes = 0
		if cmd.cursor ~= initial_cursor then return 449 end
		if bf.dispatch(&cmd, &bind_only) ~= bt.OK then return 448 end
		if cmd.cursor - initial_cursor ~= 72 then return 480 end
		local bound = cmd.cursor
		bind_only.pipeline.gen = bind_only.pipeline.gen + 1
		if bf.dispatch(&cmd, &bind_only) ~= bt.ERR_INVALID then return 486 end
		if cmd.cursor ~= bound or cmd.cur_pipe.gen ~= pipe.gen then return 487 end
		bind_only.pipeline = pipe
		bind_only.push_bytes = 33
		bind_only.push_ptr = (&bind_only) as u64
		if bf.dispatch(&cmd, &bind_only) ~= bt.ERR_INVALID then return 488 end
		if cmd.cursor ~= bound then return 489 end
	end
	local step_zero: gp.GpuParticleStepDesc = { gravity = grav, drag = 0.35, dt = 0.016, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &step_zero) ~= bt.OK then return 21 end
	local empty_cursor = cmd.cursor
	local empty_status = gp.record_indirect(&gps, &cmd, &step_zero)
	if args.kind == bt.BACKEND_CPU then
		if empty_status ~= bt.ERR_UNSUPPORTED then return 490 end
	elseif empty_status ~= bt.OK then return 491 end
	if cmd.cursor ~= empty_cursor then return 492 end
	if gp.live_count(&gps) ~= 0 then return 22 end

	local nan_f = _f32_from_bits(0x7FC00000)
	local inf_f = _f32_from_bits(0x7F800000)
	local bad_step: gp.GpuParticleStepDesc = { gravity = grav, drag = 0.35, dt = -0.1, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &bad_step) ~= bt.ERR_INVALID then return 23 end
	bad_step = { gravity = grav, drag = 0.35, dt = nan_f, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &bad_step) ~= bt.ERR_INVALID then return 24 end
	bad_step = { gravity = grav, drag = -1.0, dt = 0.1, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &bad_step) ~= bt.ERR_INVALID then return 25 end
	bad_step = { gravity = { x = inf_f, y = 0.0, z = 0.0 }, drag = 0.0, dt = 0.1, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &bad_step) ~= bt.ERR_INVALID then return 26 end
	if bf.finish(&cmd) ~= bt.OK then return 27 end

	// ---- C. Populate 80 particles (>1 workgroup of 64) + edge cases ----
	local em: anim.ParticleEmitter = {
		pos         = { x = 1.0, y = 2.0, z = -3.0 },
		pos_jitter  = { x = 0.5, y = 0.5, z = 0.5 },
		vel_min     = { x = -2.0, y = 1.0, z = -1.5 },
		vel_max     = { x = 2.0, y = 6.0, z = 1.5 },
		life_min    = 0.30,
		life_max    = 1.50,
		size_start  = 0.25,
		size_end    = 0.75,
		color_start = 0xFF3366FF,
		color_end   = 0x00FFAA22,
		rot_min     = -2.5,
		rot_max     = 2.5,
		spin_min    = -18.0,
		spin_max    = 18.0,
		emit_rate   = 0.0,
		emit_accum  = 0.0,
		flags       = 7,
		_pad0       = 0
	}
	local st_b, n_b = anim.particle_emit_burst(&sys_cpu, &em, 72)
	if st_b ~= anim.OK or n_b ~= 72 then return 30 end

	// Add 8 hand-crafted edge-case particles:
	// 1) Positive rotation wrap (> +pi)
	local p_poswrap: anim.Particle = {
		pos = { x = 0.0, y = 1.0, z = 0.0 }, age = 0.0,
		vel = { x = 1.0, y = 2.0, z = -1.0 }, lifetime = 2.0,
		size_start = 0.5, size_end = 0.5, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 2.9, spin = 12.0, id = 0, flags = 11
	}
	anim.particle_spawn(&sys_cpu, &p_poswrap)

	// 2) Negative rotation wrap (< -pi)
	local p_negwrap: anim.Particle = {
		pos = { x = -1.0, y = 0.5, z = 2.0 }, age = 0.0,
		vel = { x = -0.5, y = 3.0, z = 0.5 }, lifetime = 2.0,
		size_start = 0.4, size_end = 0.8, color_start = 0xFF00FF00, color_end = 0xFF0000FF,
		rotation = -2.9, spin = -14.0, id = 0, flags = 12
	}
	anim.particle_spawn(&sys_cpu, &p_negwrap)

	// 3) Expires on step 1 (age 0.0 + 0.25 >= 0.20)
	local p_exp1: anim.Particle = {
		pos = { x = 1.0, y = 1.0, z = 1.0 }, age = 0.0,
		vel = { x = 0.0, y = 1.0, z = 0.0 }, lifetime = 0.20,
		size_start = 0.2, size_end = 0.2, color_start = 0xFF112233, color_end = 0xFF445566,
		rotation = 0.0, spin = 1.0, id = 0, flags = 13
	}
	anim.particle_spawn(&sys_cpu, &p_exp1)

	// 4) Expires on step 2 (age 0.50 >= 0.45)
	local p_exp2: anim.Particle = {
		pos = { x = 2.0, y = 1.0, z = 1.0 }, age = 0.0,
		vel = { x = 0.0, y = 1.0, z = 0.0 }, lifetime = 0.45,
		size_start = 0.2, size_end = 0.2, color_start = 0xFF112233, color_end = 0xFF445566,
		rotation = 0.0, spin = 1.0, id = 0, flags = 14
	}
	anim.particle_spawn(&sys_cpu, &p_exp2)

	// 5) Expires on step 3 (age 0.75 >= 0.75, boundary exact equality!)
	local p_exp3: anim.Particle = {
		pos = { x = 3.0, y = 1.0, z = 1.0 }, age = 0.0,
		vel = { x = 0.0, y = 1.0, z = 0.0 }, lifetime = 0.75,
		size_start = 0.2, size_end = 0.2, color_start = 0xFF112233, color_end = 0xFF445566,
		rotation = 0.0, spin = 1.0, id = 0, flags = 15
	}
	anim.particle_spawn(&sys_cpu, &p_exp3)

	// 6) Non-finite overflow retirement (pos = 3.4e38, vel = 3.4e38 => nx = +Inf)
	local huge_f = _f32_from_bits(0x7F700000)
	local p_ovf: anim.Particle = {
		pos = { x = huge_f, y = 0.0, z = 0.0 }, age = 0.0,
		vel = { x = huge_f, y = 0.0, z = 0.0 }, lifetime = 5.0,
		size_start = 0.2, size_end = 0.2, color_start = 0xFF112233, color_end = 0xFF445566,
		rotation = 0.0, spin = 0.0, id = 0, flags = 16
	}
	anim.particle_spawn(&sys_cpu, &p_ovf)

	// 7) Long-lived survivor after overflow slot (proves birth order across retired gaps!)
	local p_tail1: anim.Particle = {
		pos = { x = 5.0, y = -2.0, z = 3.0 }, age = 0.1,
		vel = { x = -1.5, y = 4.0, z = 2.0 }, lifetime = 4.0,
		size_start = 0.3, size_end = 0.9, color_start = 0xFFAABBCC, color_end = 0xFFDDEEFF,
		rotation = 0.5, spin = -3.0, id = 0, flags = 17
	}
	anim.particle_spawn(&sys_cpu, &p_tail1)

	// 8) Another long-lived survivor at index 79 (second workgroup)
	local p_tail2: anim.Particle = {
		pos = { x = -4.0, y = 3.0, z = -2.0 }, age = 0.05,
		vel = { x = 2.5, y = -1.0, z = 0.5 }, lifetime = 4.0,
		size_start = 0.6, size_end = 0.1, color_start = 0xFF010203, color_end = 0xFF040506,
		rotation = -1.2, spin = 5.5, id = 0, flags = 18
	}
	anim.particle_spawn(&sys_cpu, &p_tail2)

	// 9) Large positive rotation (~1e5) -> must wrap into [-pi, pi] matching CPU
	local p_bigpos: anim.Particle = {
		pos = { x = 1.0, y = 2.0, z = 3.0 }, age = 0.0,
		vel = { x = 0.2, y = -0.3, z = 0.4 }, lifetime = 4.0,
		size_start = 0.5, size_end = 0.5, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 100000.0, spin = 25000.0, id = 0, flags = 19
	}
	anim.particle_spawn(&sys_cpu, &p_bigpos)

	// 10) Very large negative rotation (~-1e6) -> must wrap into [-pi, pi] matching CPU
	local p_bigneg: anim.Particle = {
		pos = { x = -2.0, y = 1.0, z = -3.0 }, age = 0.0,
		vel = { x = -0.4, y = 0.5, z = -0.2 }, lifetime = 4.0,
		size_start = 0.5, size_end = 0.5, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = -1000000.0, spin = -40000.0, id = 0, flags = 20
	}
	anim.particle_spawn(&sys_cpu, &p_bigneg)

	if sys_cpu.count ~= 82 then return 31 end

	// Mirror exact initial state to sys_gpu
	for i in 0 ..< sys_cpu.count do
		sys_gpu.particles[i as usize] = sys_cpu.particles[i as usize]
	end
	sys_gpu.count = sys_cpu.count
	sys_gpu.next_id = sys_cpu.next_id

	// Upload OOM test (if we temporarily exceed max_particles)
	sys_gpu.count = 161
	if gp.upload(&gps, &sys_gpu) ~= bt.ERR_OOM then return 32 end
	sys_gpu.count = 82

	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 33 end

	// ---- D. dt == 0 identity dispatch ----
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 40 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.0) ~= bt.OK then return 41 end
	if bf.finish(&cmd) ~= bt.OK then return 42 end
	local f0: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f0) ~= bt.OK then return 43 end
	if bf.wait(&dev, &f0, 5000000000) ~= bt.OK then return 44 end
	if gp.live_count(&gps) ~= 82 then return 45 end

	// Compute-queue direct step (both queues are valid targets).
	local step_zero_cs: gp.GpuParticleStepDesc = { gravity = grav, drag = 0.35, dt = 0.0, barrier = 0, _pad0 = 0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 46 end
	if gp.record(&gps, &cmd, &step_zero_cs) ~= bt.OK then return 47 end
	if bf.finish(&cmd) ~= bt.OK then return 48 end
	local f0c: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &f0c) ~= bt.OK then return 49 end
	if bf.wait(&dev, &f0c, 5000000000) ~= bt.OK then return 69 end
	if gp.live_count(&gps) ~= 82 then return 89 end

	// ---- E. Chained 3-step dispatch in ONE Cmd (distinct time steps, drag = 0.35) ----
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 50 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.125) ~= bt.OK then return 51 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.25) ~= bt.OK then return 52 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.375) ~= bt.OK then return 53 end
	if bf.finish(&cmd) ~= bt.OK then return 54 end
	local f1: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f1) ~= bt.OK then return 55 end
	if bf.wait(&dev, &f1, 5000000000) ~= bt.OK then return 56 end

	// Repeat the same sequence on the CPU
	if anim.particle_system_step(&sys_cpu, 0.125) ~= anim.OK then return 57 end
	if anim.particle_system_step(&sys_cpu, 0.25) ~= anim.OK then return 58 end
	if anim.particle_system_step(&sys_cpu, 0.375) ~= anim.OK then return 59 end

	// Check GPU atomic live_count BEFORE sync!
	local gpu_live = gp.live_count(&gps)
	if gpu_live ~= sys_cpu.count then return 60 end
	if gpu_live == 0 or gpu_live >= 82 then return 61 end

	// Atomic short-capacity rejection on sync (must NOT mutate sys_small or gps!)
	sys_small.count = 2
	if gp.sync(&gps, &sys_small) ~= bt.ERR_OOM then return 62 end
	if sys_small.count ~= 2 or gps.count ~= 82 then return 63 end

	// Sync & stably compact survivors into sys_gpu
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 64 end
	if gps.count ~= sys_cpu.count then return 65 end
	local par1 = _verify_parity(&sys_cpu, &sys_gpu, 70)
	if par1 ~= 0 then return par1 end

	// ---- F. Zero-drag step parity (exercises FLAG_DRAG == 0 path) ----
	local grav2: three.Vec3 = { x = -1.0, y = -4.5, z = 2.0 }
	anim.particle_system_set_forces(&sys_cpu, &grav2, 0.0)
	anim.particle_system_set_forces(&sys_gpu, &grav2, 0.0)

	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 90 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.125) ~= bt.OK then return 91 end
	if bf.finish(&cmd) ~= bt.OK then return 92 end
	local f2: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f2) ~= bt.OK then return 93 end
	if bf.wait(&dev, &f2, 5000000000) ~= bt.OK then return 94 end

	if anim.particle_system_step(&sys_cpu, 0.125) ~= anim.OK then return 95 end
	if gp.live_count(&gps) ~= sys_cpu.count then return 96 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 97 end
	local par2 = _verify_parity(&sys_cpu, &sys_gpu, 100)
	if par2 ~= 0 then return par2 end

	// ---- G. Regression: upload live_count agrees with sync on pre-dead slots ----
	sys_gpu.particles[0] = {
		pos = { x = 1.0, y = 0.0, z = 0.0 }, age = 0.1,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 101, flags = 1
	}
	// Pre-expired slot (age >= lifetime)
	sys_gpu.particles[1] = {
		pos = { x = 2.0, y = 0.0, z = 0.0 }, age = 2.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 102, flags = 2
	}
	// Invalid lifetime <= 0 slot
	sys_gpu.particles[2] = {
		pos = { x = 3.0, y = 0.0, z = 0.0 }, age = 0.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 0.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 103, flags = 3
	}
	// Live slot with id == 0 (must be kept, matching CPU!)
	sys_gpu.particles[3] = {
		pos = { x = 4.0, y = 0.0, z = 0.0 }, age = 0.2,
		vel = { x = 1.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 0, flags = 4
	}
	sys_gpu.count = 4
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 130 end
	if gp.live_count(&gps) ~= 2 then return 131 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 132 end
	if sys_gpu.count ~= 2 or gp.live_count(&gps) ~= 2 then return 133 end
	if sys_gpu.particles[0].id ~= 101 or sys_gpu.particles[1].id ~= 0 then return 134 end

	// ---- H. Regression: dt == 0 with non-finite fields & id == 0 matches CPU ----
	sys_cpu.particles[0] = {
		pos = { x = 1.0, y = 2.0, z = 3.0 }, age = 0.1,
		vel = { x = 0.5, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.25, spin = 1.0, id = 0, flags = 21
	}
	sys_cpu.particles[1] = {
		pos = { x = nan_f, y = 0.0, z = 0.0 }, age = 0.1,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 500, flags = 22
	}
	sys_cpu.particles[2] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.1,
		vel = { x = 0.0, y = inf_f, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 501, flags = 23
	}
	sys_cpu.particles[3] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.1,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = nan_f, spin = 0.0, id = 502, flags = 24
	}
	sys_cpu.particles[4] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 2.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 503, flags = 25
	}
	sys_cpu.count = 5
	for i in 0 ..< 5 do
		sys_gpu.particles[i as usize] = sys_cpu.particles[i as usize]
	end
	sys_gpu.count = 5

	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 140 end
	if gp.live_count(&gps) ~= 4 then return 141 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 142 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.0) ~= bt.OK then return 143 end
	if bf.finish(&cmd) ~= bt.OK then return 144 end
	local f3: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f3) ~= bt.OK then return 145 end
	if bf.wait(&dev, &f3, 5000000000) ~= bt.OK then return 146 end

	if anim.particle_system_step(&sys_cpu, 0.0) ~= anim.OK then return 147 end
	if sys_cpu.count ~= 4 then return 148 end
	if gp.live_count(&gps) ~= sys_cpu.count then return 149 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 150 end
	if sys_gpu.count ~= 4 then return 151 end
	if sys_gpu.particles[0].id ~= 0 or sys_gpu.particles[1].id ~= 500 or sys_gpu.particles[2].id ~= 501 or sys_gpu.particles[3].id ~= 502 then
		return 152
	end

	// Now step with dt > 0: non-finite slots retire, id == 0 survives and matches CPU!
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 153 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.1) ~= bt.OK then return 154 end
	if bf.finish(&cmd) ~= bt.OK then return 155 end
	local f4: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f4) ~= bt.OK then return 156 end
	if bf.wait(&dev, &f4, 5000000000) ~= bt.OK then return 157 end
	if anim.particle_system_step(&sys_cpu, 0.1) ~= anim.OK then return 158 end
	if sys_cpu.count ~= 1 then return 159 end
	if gp.live_count(&gps) ~= 1 then return 160 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 161 end
	local par3 = _verify_parity(&sys_cpu, &sys_gpu, 170)
	if par3 ~= 0 then return par3 end

	// ---- I. Regression: extreme rotations up to ~FLT_MAX stay finite in [-pi, pi] ----
	sys_gpu.particles[0] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 1.0e30, spin = 1.0e28, id = 600, flags = 30
	}
	sys_gpu.particles[1] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = -3.0e38, spin = -1.0e37, id = 601, flags = 31
	}
	sys_gpu.count = 2
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 190 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 191 end
	if gp.record_from_system(&gps, &cmd, &sys_gpu, 0.25) ~= bt.OK then return 192 end
	if bf.finish(&cmd) ~= bt.OK then return 193 end
	local f5: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f5) ~= bt.OK then return 194 end
	if bf.wait(&dev, &f5, 5000000000) ~= bt.OK then return 195 end
	if gp.live_count(&gps) ~= 2 then return 196 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK then return 197 end
	if sys_gpu.count ~= 2 then return 198 end
	for i in 0 ..< 2 do
		local r = sys_gpu.particles[i as usize].rotation
		if not _f32_is_finite(r) or r < -3.14159265 or r > 3.14159265 then
			return 199
		end
	end

	// ---- J. Destroy, double-destroy & reinit after destroy ----
	if gp.destroy(&gps) ~= bt.OK then return 120 end
	if gp.destroy(&gps) ~= bt.ERR_INVALID then return 121 end
	if gp.init(&gps, &cfg) ~= bt.OK then return 122 end

	// ---- K. GpuParticleRender validation, overflow, reinit & lifecycle ----
	local exp_desc: bt.ComputeDesc = {
		prog  = args.expand_prog,
		flags = 0,
		_pad0 = 0
	}
	local expand_pipe: bt.Handle = { ..0 }
	if bf.new_compute(&dev, &exp_desc, &expand_pipe) ~= bt.OK then return 200 end
	local compact_pipe: bt.Handle = { ..0 }
	if args.kind == bt.BACKEND_AMD then
		local compact_desc: bt.ComputeDesc = { prog = args.compact_prog, ..0 }
		if bf.new_compute(&dev, &compact_desc, &compact_pipe) ~= bt.OK then return 396 end
	end

	local gpr: gp.GpuParticleRender = { ..0 }
	local bad_rcfg: gp.GpuParticleRenderConfig = { dev = nil, expand_pipe = expand_pipe, max_particles = 16, flags = 0 }
	if gp.render_init(&gpr, &bad_rcfg) ~= bt.ERR_INVALID then return 201 end
	bad_rcfg = { dev = &dev, expand_pipe = { id = 0, gen = 0 }, max_particles = 16, flags = 0 }
	if gp.render_init(&gpr, &bad_rcfg) ~= bt.ERR_INVALID then return 202 end
	bad_rcfg = { dev = &dev, expand_pipe = expand_pipe, max_particles = 0, flags = 0 }
	if gp.render_init(&gpr, &bad_rcfg) ~= bt.ERR_INVALID then return 203 end
	bad_rcfg = { dev = &dev, expand_pipe = expand_pipe, max_particles = 16, flags = 1 }
	if gp.render_init(&gpr, &bad_rcfg) ~= bt.ERR_INVALID then return 204 end
	bad_rcfg = { dev = &dev, expand_pipe = expand_pipe, max_particles = 0x01555556, flags = 0 }
	if gp.render_init(&gpr, &bad_rcfg) ~= bt.ERR_OVERFLOW then return 205 end

	// Capability gating: direct indexed rendering requires only INLINE_COMPUTE | INDEXED.
	local mock_ops_no_ic: bt.DriverOps = { caps = (_caps_no_inline_compute) as u64, ..0 }
	local mock_dev_no_ic: bt.Device = { ops = (&mock_ops_no_ic) as u64, ..0 }
	local cap_rcfg: gp.GpuParticleRenderConfig = {
		dev           = &mock_dev_no_ic,
		expand_pipe   = expand_pipe,
		max_particles = 16,
		flags         = 0
	}
	if gp.render_init(&gpr, &cap_rcfg) ~= bt.ERR_UNSUPPORTED or gpr.dev ~= nil then return 205 end
	local mock_ops_no_idx: bt.DriverOps = { caps = (_caps_no_indexed) as u64, ..0 }
	local mock_dev_no_idx: bt.Device = { ops = (&mock_ops_no_idx) as u64, ..0 }
	cap_rcfg.dev = &mock_dev_no_idx
	if gp.render_init(&gpr, &cap_rcfg) ~= bt.ERR_UNSUPPORTED or gpr.dev ~= nil then return 205 end
	// A device lacking indirect-draw caps must pass the capability gate (fails later at allocation).
	local mock_ops_dir: bt.DriverOps = {
		caps       = (_caps_direct_indexed_only) as u64,
		new_buffer = (_new_buffer_oom) as u64,
		..0
	}
	local mock_dev_dir: bt.Device = { ops = (&mock_ops_dir) as u64, ..0 }
	cap_rcfg.dev = &mock_dev_dir
	if gp.render_init(&gpr, &cap_rcfg) ~= bt.ERR_OOM or gpr.dev ~= nil then return 205 end

	local rcfg: gp.GpuParticleRenderConfig = {
		dev           = &dev,
		expand_pipe   = expand_pipe,
		max_particles = 16,
		flags         = 0
	}
	if gp.render_init(&gpr, &rcfg) ~= bt.OK then return 206 end
	if gp.render_init(&gpr, &rcfg) ~= bt.ERR_INVALID then return 207 end

	// Negative record_expand / record_draw checks
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 208 end
	local bad_ex: gp.GpuParticleExpandDesc = { cam = nil, pick_base = 0, flags = 2, barrier = 0, ..0 }
	if gp.record_expand(&gps, &gpr, &cmd, &bad_ex) ~= bt.ERR_INVALID then return 209 end
	local bad_cam: three.Camera = {
		pos        = { x = nan_f, y = 0.0, z = 0.0 },
		target     = { x = 0.0, y = 0.0, z = 0.0 },
		up         = { x = 0.0, y = 1.0, z = 0.0 },
		handedness = three.CAM_RH,
		..0
	}
	bad_ex = { cam = &bad_cam, pick_base = 0, flags = 0, barrier = 0, ..0 }
	if gp.record_expand(&gps, &gpr, &cmd, &bad_ex) ~= bt.ERR_INVALID then return 210 end
	local bad_custom_cam: three.Camera = { custom_view = 1, ..0 }
	bad_ex = { cam = &bad_custom_cam, pick_base = 0, flags = 0, barrier = 0, ..0 }
	if gp.record_expand(&gps, &gpr, &cmd, &bad_ex) ~= bt.ERR_INVALID then return 210 end
	local bad_dr: gp.GpuParticleDrawDesc = { pipeline = { id = 0, gen = 0 }, tex_table_va = 0, binding_count = 0, _pad0 = 0 }
	if gp.record_draw(&gpr, &cmd, &bad_dr) ~= bt.ERR_INVALID then return 211 end
	if bf.finish(&cmd) ~= bt.OK then return 212 end

	// Capacity overflow: gps has 20 particles > gpr.max_particles (16) -> ERR_OVERFLOW
	for i in 0 ..< 20 do
		sys_gpu.particles[i as usize] = {
			pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.0,
			vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
			size_start = 1.0, size_end = 1.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
			rotation = 0.0, spin = 0.0, id = (i + 1) as u32, flags = 0
		}
	end
	sys_gpu.count = 20
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 213 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 214 end
	local ok_ex: gp.GpuParticleExpandDesc = { cam = nil, pick_base = 0, flags = 0, barrier = 0, ..0 }
	if gp.record_expand(&gps, &gpr, &cmd, &ok_ex) ~= bt.ERR_OVERFLOW then return 215 end
	if bf.finish(&cmd) ~= bt.OK then return 216 end

	if gp.render_destroy(&gpr) ~= bt.OK then return 217 end
	if gp.render_destroy(&gpr) ~= bt.ERR_INVALID then return 218 end
	if gp.render_init(&gpr, &rcfg) ~= bt.OK then return 219 end

	// ---- L. Zero-host-sync GPU-resident simulate + expand + direct indexed draw vs CPU reference ----
	local gd_gfx: bt.GfxDesc = {
		vs          = args.game_vs_prog,
		fs          = args.game_fs_prog,
		color_count = 2,
		depth_fmt   = bt.FMT_D32F,
		cull        = bt.CULL_BACK,
		front       = 0,
		depth_cmp   = 1,
		depth_write = bt.DEPTH_WRITE_ON,
		vb_stride   = three.VERTEX_STRIDE,
		..0
	}
	gd_gfx.color_fmt[0] = bt.FMT_BGRA8
	gd_gfx.color_fmt[1] = bt.FMT_R32U
	local gfx_pipe: bt.Handle = { ..0 }
	if bf.new_gfx(&dev, &gd_gfx, &gfx_pipe) ~= bt.OK then return 220 end

	local gd_rev: bt.GfxDesc = gd_gfx
	gd_rev.depth_cmp = 3
	local gfx_pipe_rev: bt.Handle = { ..0 }
	if bf.new_gfx(&dev, &gd_rev, &gfx_pipe_rev) ~= bt.OK then return 221 end

	local gd_lh: bt.GfxDesc = gd_gfx
	gd_lh.cull = bt.CULL_FRONT
	gd_lh.front = 0
	local gfx_pipe_lh: bt.Handle = { ..0 }
	if bf.new_gfx(&dev, &gd_lh, &gfx_pipe_lh) ~= bt.OK then return 221 end

	local td_col: bt.TextureDesc = {
		width = 64, height = 64, depth = 1, mip_levels = 1,
		format = bt.FMT_BGRA8, mem = bt.MEM_READBACK | bt.MEM_GPU,
		..0
	}
	local td_pick: bt.TextureDesc = {
		width = 64, height = 64, depth = 1, mip_levels = 1,
		format = bt.FMT_R32U, mem = bt.MEM_READBACK | bt.MEM_GPU,
		..0
	}
	local td_depth: bt.TextureDesc = {
		width = 64, height = 64, depth = 1, mip_levels = 1,
		format = bt.FMT_D32F, mem = bt.MEM_GPU,
		..0
	}
	local rt_gpu: bt.Texture = { ..0 }
	local rt_ref: bt.Texture = { ..0 }
	local pk_gpu: bt.Texture = { ..0 }
	local pk_ref: bt.Texture = { ..0 }
	local rt_depth: bt.Texture = { ..0 }
	if bf.new_texture(&dev, &td_col, &rt_gpu) ~= bt.OK then return 222 end
	if bf.new_texture(&dev, &td_col, &rt_ref) ~= bt.OK then return 223 end
	if bf.new_texture(&dev, &td_pick, &pk_gpu) ~= bt.OK then return 224 end
	if bf.new_texture(&dev, &td_pick, &pk_ref) ~= bt.OK then return 225 end
	if bf.new_texture(&dev, &td_depth, &rt_depth) ~= bt.OK then return 226 end

	local ref_vb_desc: bt.BufferDesc = { size = 16 * 192, mem = bt.MEM_UPLOAD | bt.MEM_GPU, align = 64, ..0 }
	local ref_ib_desc: bt.BufferDesc = { size = 16 * 24, mem = bt.MEM_UPLOAD | bt.MEM_GPU, align = 64, ..0 }
	local ref_vb: bt.Buffer = { ..0 }
	local ref_ib: bt.Buffer = { ..0 }
	if bf.new_buffer(&dev, &ref_vb_desc, &ref_vb) ~= bt.OK then return 227 end
	if bf.new_buffer(&dev, &ref_ib_desc, &ref_ib) ~= bt.OK then return 228 end

	// 7 particle slots: 4 surviving (distinct quadrants, colors, sizes, rotations, IDs),
	// 2 expiring during GPU step, 1 pre-dead slot.
	local zero_grav: three.Vec3 = { x = 0.0, y = -1.0, z = 0.0 }
	anim.particle_system_set_forces(&sys_cpu, &zero_grav, 0.0)
	anim.particle_system_set_forces(&sys_gpu, &zero_grav, 0.0)

	sys_cpu.particles[0] = {
		pos = { x = -1.6, y = 1.4, z = 0.0 }, age = 0.25,
		vel = { x = 0.2, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.4, size_end = 1.8, color_start = 0xFF2020FF, color_end = 0xFF40FF40,
		rotation = 0.35, spin = 0.5, id = 101, flags = 1
	}
	sys_cpu.particles[1] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.45,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 0.5, // expires on dt=0.25
		size_start = 2.0, size_end = 2.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 901, flags = 2
	}
	sys_cpu.particles[2] = {
		pos = { x = 1.6, y = 1.4, z = 0.0 }, age = 0.50,
		vel = { x = -0.2, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.6, size_end = 1.2, color_start = 0xFFFF3020, color_end = 0xFF30FFFF,
		rotation = -0.5, spin = -0.4, id = 102, flags = 3
	}
	sys_cpu.particles[3] = {
		pos = { x = 0.0, y = 0.0, z = 0.0 }, age = 0.0,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 0.0, // pre-dead slot
		size_start = 2.0, size_end = 2.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 902, flags = 4
	}
	sys_cpu.particles[4] = {
		pos = { x = -1.6, y = -1.4, z = 0.0 }, age = 0.75,
		vel = { x = 0.0, y = 0.4, z = 0.0 }, lifetime = 2.0,
		size_start = 1.2, size_end = 2.0, color_start = 0xFF20FF20, color_end = 0xFFFF20FF,
		rotation = 0.9, spin = 0.2, id = 103, flags = 5
	}
	sys_cpu.particles[5] = {
		pos = { x = 1.6, y = -1.4, z = 0.0 }, age = 0.10,
		vel = { x = 0.0, y = 0.2, z = 0.0 }, lifetime = 2.0,
		size_start = 1.5, size_end = 1.5, color_start = 0xFF10C0FF, color_end = 0xFFFFC010,
		rotation = -0.8, spin = 0.3, id = 104, flags = 6
	}
	sys_cpu.particles[6] = {
		pos = { x = 0.0, y = 0.5, z = 0.0 }, age = 0.90,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 1.0, // expires on dt=0.25
		size_start = 2.0, size_end = 2.0, color_start = 0xFFFFFFFF, color_end = 0xFFFFFFFF,
		rotation = 0.0, spin = 0.0, id = 903, flags = 7
	}
	sys_cpu.count = 7
	for i in 0 ..< 7 do
		sys_gpu.particles[i as usize] = sys_cpu.particles[i as usize]
	end
	sys_gpu.count = 7
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 229 end

	// RH Camera looking at origin from (0, 0, 6)
	local cam_rh: three.Camera = {
		pos        = { x = 0.0, y = 0.0, z = 6.0 },
		target     = { x = 0.0, y = 0.0, z = 0.0 },
		up         = { x = 0.0, y = 1.0, z = 0.0 },
		fov_deg    = 60.0,
		aspect     = 1.0,
		near_z     = 0.1,
		far_z      = 100.0,
		handedness = three.CAM_RH,
		..0
	}
	cam_rh:update()

	local gu: GameUniforms = { ..0 }
	for i in 0 ..< 16 do
		gu.mvp[i as usize] = cam_rh.vp.m[i as usize]
	end
	gu.model[0] = 1.0
	gu.model[5] = 1.0
	gu.model[10] = 1.0
	gu.model[15] = 1.0
	gu.base_color[0] = 1.0
	gu.base_color[1] = 1.0
	gu.base_color[2] = 1.0
	gu.base_color[3] = 1.0
	// Pure directional light from +Z (ambient = 0): requires billboard normal.z > 0 to be lit!
	gu.light_dir_int[0] = 0.0
	gu.light_dir_int[1] = 0.0
	gu.light_dir_int[2] = 1.0
	gu.light_dir_int[3] = 1.0
	gu.light_col_amb[0] = 1.0
	gu.light_col_amb[1] = 1.0
	gu.light_col_amb[2] = 1.0
	gu.light_col_amb[3] = 0.0
	gu.pick_base = 0

	// ONE command buffer: GPU step -> GPU expand -> GPU direct indexed draw (ZERO host sync/readback!)
	local pass_gpu: bt.Pass = {
		depth_tex   = rt_depth.handle,
		depth_load  = bt.LOAD_CLEAR,
		depth_store = bt.STORE_DISCARD,
		clear_depth = 1.0,
		color_count = 2,
		vp          = { x = 0, y = 0, w = 64, h = 64 },
		..0
	}
	pass_gpu.color[0] = { tex = rt_gpu.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0 }
	pass_gpu.color[1] = { tex = pk_gpu.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 0.0 }

	local step_l: gp.GpuParticleStepDesc = { gravity = zero_grav, drag = 0.0, dt = 0.25, barrier = 0, _pad0 = 0 }
	local ex_rh: gp.GpuParticleExpandDesc = { cam = &cam_rh, pick_base = 0, flags = gp.BILLBOARD_PICK_ID, barrier = 0, ..0 }
	local dr_rh: gp.GpuParticleDrawDesc = { pipeline = gfx_pipe, tex_table_va = 0, binding_count = 0, _pad0 = 0 }

	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 230 end
	if gp.record(&gps, &cmd, &step_l) ~= bt.OK then return 231 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rh) ~= bt.OK then return 232 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 233 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 234 end
	if gp.record_draw(&gpr, &cmd, &dr_rh) ~= bt.OK then return 235 end
	if bf.end_pass(&cmd) ~= bt.OK then return 236 end
	if bf.finish(&cmd) ~= bt.OK then return 237 end
	local f_ren1: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_ren1) ~= bt.OK then return 238 end
	if bf.wait(&dev, &f_ren1, 5000000000) ~= bt.OK then return 239 end

	// CPU Reference: step + build billboards + direct indexed draw into rt_ref/pk_ref
	if anim.particle_system_step(&sys_cpu, 0.25) ~= anim.OK then return 240 end
	if sys_cpu.count ~= 4 then return 241 end
	local ref_bdesc: anim.ParticleBillboardDesc = {
		cam         = &cam_rh,
		dst_verts   = ref_vb.cpu_va as *three.Vertex,
		dst_indices = ref_ib.cpu_va as *u32,
		vert_cap    = 64,
		index_cap   = 96,
		pick_base   = 0,
		flags       = anim.PARTICLE_BILLBOARD_PICK_ID
	}
	local st_bb, n_bb = anim.particle_build_billboards(&sys_cpu, &ref_bdesc)
	if st_bb ~= anim.OK or n_bb ~= 4 then return 242 end

	local pass_ref: bt.Pass = pass_gpu
	pass_ref.color[0].tex = rt_ref.handle
	pass_ref.color[1].tex = pk_ref.handle
	local dr_ref: bt.Draw = {
		pipeline  = gfx_pipe,
		vb_va     = ref_vb.gpu_va,
		ib_va     = ref_ib.gpu_va,
		idx_type  = bt.IDX_U32,
		count     = n_bb * 6,
		instances = 1,
		vb_stride = three.VERTEX_STRIDE,
		..0
	}
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 243 end
	if bf.begin_pass(&cmd, &pass_ref) ~= bt.OK then return 244 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 245 end
	if bf.draw(&cmd, &dr_ref) ~= bt.OK then return 246 end
	if bf.end_pass(&cmd) ~= bt.OK then return 247 end
	if bf.finish(&cmd) ~= bt.OK then return 248 end
	local f_ref1: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_ref1) ~= bt.OK then return 249 end
	if bf.wait(&dev, &f_ref1, 5000000000) ~= bt.OK then return 250 end

	// Compare GPU-resident RT vs CPU-reference RT (pick IDs + RGBA color + all 4 IDs present)
	local gpu_col = rt_gpu.cpu_va as *const u32
	local ref_col = rt_ref.cpu_va as *const u32
	local gpu_pk  = pk_gpu.cpu_va as *const u32
	local ref_pk  = pk_ref.cpu_va as *const u32
	local seen_mask: u32 = 0
	local lit_pixels: u32 = 0
	for p in 0 ..< 4096 do
		local gp_id = gpu_pk[p as usize]
		local rf_id = ref_pk[p as usize]
		if gp_id ~= rf_id then return 251 end
		if gp_id == 101 then seen_mask = seen_mask | 1
		elseif gp_id == 102 then seen_mask = seen_mask | 2
		elseif gp_id == 103 then seen_mask = seen_mask | 4
		elseif gp_id == 104 then seen_mask = seen_mask | 8
		elseif gp_id ~= 0 then return 252 end

		local gc = gpu_col[p as usize]
		local rc_px = ref_col[p as usize]
		if gp_id == 0 then
			if gc ~= rc_px then return 253 end
		else
			lit_pixels = lit_pixels + 1
			for shift in 0 ..< 4 do
				local s = (shift * 8) as u32
				local c_g = ((gc >> s) & 0xFF) as i32
				local c_r = ((rc_px >> s) & 0xFF) as i32
				local d = c_g - c_r
				if d < 0 then d = -d end
				if d > 3 then return 254 end
			end
		end
	end
	if seen_mask ~= 15 or lit_pixels < 100 then return 255 end

	// ---- M1. Left-handed camera (CAM_LH) with CULL_BACK (flipped winding + negated normal) ----
	local cam_lh: three.Camera = {
		pos        = { x = 0.0, y = 0.0, z = -6.0 },
		target     = { x = 0.0, y = 0.0, z = 0.0 },
		up         = { x = 0.0, y = 1.0, z = 0.0 },
		fov_deg    = 60.0,
		aspect     = 1.0,
		near_z     = 0.1,
		far_z      = 100.0,
		handedness = three.CAM_LH,
		..0
	}
	cam_lh:update()

	for i in 0 ..< 16 do
		gu.mvp[i as usize] = cam_lh.vp.m[i as usize]
	end
	// LH camera at z=-6 looks toward +Z, so camera-facing billboard normal points toward -Z!
	gu.light_dir_int[0] = 0.0
	gu.light_dir_int[1] = 0.0
	gu.light_dir_int[2] = -1.0
	gu.light_dir_int[3] = 1.0

	local ex_lh: gp.GpuParticleExpandDesc = { cam = &cam_lh, pick_base = 0, flags = gp.BILLBOARD_PICK_ID, barrier = 0, ..0 }
	local dr_lh: gp.GpuParticleDrawDesc = { pipeline = gfx_pipe_lh, tex_table_va = 0, binding_count = 0, _pad0 = 0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 260 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_lh) ~= bt.OK then return 261 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 262 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 263 end
	if gp.record_draw(&gpr, &cmd, &dr_lh) ~= bt.OK then return 264 end
	if bf.end_pass(&cmd) ~= bt.OK then return 265 end
	if bf.finish(&cmd) ~= bt.OK then return 266 end
	local f_lh: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_lh) ~= bt.OK then return 267 end
	if bf.wait(&dev, &f_lh, 5000000000) ~= bt.OK then return 268 end

	ref_bdesc.cam = &cam_lh
	local st_lh, n_lh = anim.particle_build_billboards(&sys_cpu, &ref_bdesc)
	if st_lh ~= anim.OK or n_lh ~= 4 then return 269 end
	local dr_ref_lh: bt.Draw = dr_ref
	dr_ref_lh.pipeline = gfx_pipe_lh
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 270 end
	if bf.begin_pass(&cmd, &pass_ref) ~= bt.OK then return 271 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 272 end
	if bf.draw(&cmd, &dr_ref_lh) ~= bt.OK then return 273 end
	if bf.end_pass(&cmd) ~= bt.OK then return 274 end
	if bf.finish(&cmd) ~= bt.OK then return 275 end
	local f_lh_ref: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_lh_ref) ~= bt.OK then return 276 end
	if bf.wait(&dev, &f_lh_ref, 5000000000) ~= bt.OK then return 277 end

	local lh_seen: u32 = 0
	local lh_lit: u32 = 0
	for p in 0 ..< 4096 do
		local gp_id = gpu_pk[p as usize]
		if gp_id ~= ref_pk[p as usize] then return 278 end
		if gp_id == 101 then lh_seen = lh_seen | 1
		elseif gp_id == 102 then lh_seen = lh_seen | 2
		elseif gp_id == 103 then lh_seen = lh_seen | 4
		elseif gp_id == 104 then lh_seen = lh_seen | 8 end
		if gp_id ~= 0 then
			lh_lit = lh_lit + 1
			local gc = gpu_col[p as usize]
			local rc_px = ref_col[p as usize]
			for shift in 0 ..< 4 do
				local s = (shift * 8) as u32
				local d = (((gc >> s) & 0xFF) as i32) - (((rc_px >> s) & 0xFF) as i32)
				if d < 0 then d = -d end
				if d > 3 then return 279 end
			end
		end
	end
	if lh_seen ~= 15 or lh_lit < 100 then return 280 end

	// ---- M2. Reversed-depth custom_view camera (normal must NOT flip) ----
	local cam_rev: three.Camera = {
		pos        = { x = 0.0, y = 0.0, z = 6.0 },
		target     = { x = 0.0, y = 0.0, z = 0.0 },
		up         = { x = 0.0, y = 1.0, z = 0.0 },
		fov_deg    = 60.0,
		aspect     = 1.0,
		near_z     = 0.1,
		far_z      = 100.0,
		handedness = three.CAM_RH,
		reverse_z  = 1,
		..0
	}
	cam_rev:update()
	cam_rev.custom_view = 1

	for i in 0 ..< 16 do
		gu.mvp[i as usize] = cam_rev.vp.m[i as usize]
	end
	gu.light_dir_int[0] = 0.0
	gu.light_dir_int[1] = 0.0
	gu.light_dir_int[2] = 1.0
	gu.light_dir_int[3] = 1.0

	local pass_rev: bt.Pass = pass_gpu
	pass_rev.clear_depth = 0.0
	local ex_rev: gp.GpuParticleExpandDesc = { cam = &cam_rev, pick_base = 0, flags = gp.BILLBOARD_PICK_ID, barrier = 0, ..0 }
	local dr_rev: gp.GpuParticleDrawDesc = { pipeline = gfx_pipe_rev, tex_table_va = 0, binding_count = 0, _pad0 = 0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 281 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rev) ~= bt.OK then return 282 end
	if bf.begin_pass(&cmd, &pass_rev) ~= bt.OK then return 283 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 284 end
	if gp.record_draw(&gpr, &cmd, &dr_rev) ~= bt.OK then return 285 end
	if bf.end_pass(&cmd) ~= bt.OK then return 286 end
	if bf.finish(&cmd) ~= bt.OK then return 287 end
	local f_rev: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_rev) ~= bt.OK then return 288 end
	if bf.wait(&dev, &f_rev, 5000000000) ~= bt.OK then return 289 end

	local rev_seen: u32 = 0
	local rev_lit: u32 = 0
	for p in 0 ..< 4096 do
		local gp_id = gpu_pk[p as usize]
		if gp_id == 101 then rev_seen = rev_seen | 1
		elseif gp_id == 102 then rev_seen = rev_seen | 2
		elseif gp_id == 103 then rev_seen = rev_seen | 4
		elseif gp_id == 104 then rev_seen = rev_seen | 8 end
		if gp_id ~= 0 then
			if (gpu_col[p as usize] & 0x00FFFFFF) == 0 then return 290 end
			rev_lit = rev_lit + 1
		end
	end
	if rev_seen ~= 15 or rev_lit < 100 then return 291 end

	// ---- M3. Raw uploaded rotations (no prior step) wrapped accurately for render ----
	for i in 0 ..< 16 do
		gu.mvp[i as usize] = cam_rh.vp.m[i as usize]
	end
	gu.light_dir_int[0] = 0.0
	gu.light_dir_int[1] = 0.0
	gu.light_dir_int[2] = 1.0
	gu.light_dir_int[3] = 1.0

	// 2 moderate-large raw rotations checked pixel-by-pixel against CPU particle_build_billboards
	sys_cpu.particles[0] = {
		pos = { x = -1.5, y = 0.0, z = 0.0 }, age = 0.2,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.5, size_end = 1.5, color_start = 0xFF30D0FF, color_end = 0xFF30D0FF,
		rotation = 1000.0, spin = 0.0, id = 201, flags = 0
	}
	sys_cpu.particles[1] = {
		pos = { x = 1.5, y = 0.0, z = 0.0 }, age = 0.2,
		vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = 2.0,
		size_start = 1.5, size_end = 1.5, color_start = 0xFFFF8030, color_end = 0xFFFF8030,
		rotation = -1000.0, spin = 0.0, id = 202, flags = 0
	}
	sys_cpu.count = 2
	sys_gpu.particles[0] = sys_cpu.particles[0]
	sys_gpu.particles[1] = sys_cpu.particles[1]
	sys_gpu.count = 2
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 340 end

	// Expand + draw directly after upload (no gp.record step!)
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 341 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rh) ~= bt.OK then return 342 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 343 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 344 end
	if gp.record_draw(&gpr, &cmd, &dr_rh) ~= bt.OK then return 345 end
	if bf.end_pass(&cmd) ~= bt.OK then return 346 end
	if bf.finish(&cmd) ~= bt.OK then return 347 end
	local f_rot1: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_rot1) ~= bt.OK then return 348 end
	if bf.wait(&dev, &f_rot1, 5000000000) ~= bt.OK then return 349 end

	ref_bdesc.cam = &cam_rh
	local st_rot, n_rot = anim.particle_build_billboards(&sys_cpu, &ref_bdesc)
	if st_rot ~= anim.OK or n_rot ~= 2 then return 350 end
	local dr_ref_rot: bt.Draw = dr_ref
	dr_ref_rot.count = n_rot * 6
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 351 end
	if bf.begin_pass(&cmd, &pass_ref) ~= bt.OK then return 352 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 353 end
	if bf.draw(&cmd, &dr_ref_rot) ~= bt.OK then return 354 end
	if bf.end_pass(&cmd) ~= bt.OK then return 355 end
	if bf.finish(&cmd) ~= bt.OK then return 356 end
	local f_rot2: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_rot2) ~= bt.OK then return 357 end
	if bf.wait(&dev, &f_rot2, 5000000000) ~= bt.OK then return 358 end

	local rot_seen: u32 = 0
	local rot_lit: u32 = 0
	for p in 0 ..< 4096 do
		local gp_id = gpu_pk[p as usize]
		if gp_id ~= ref_pk[p as usize] then return 359 end
		if gp_id == 201 then rot_seen = rot_seen | 1
		elseif gp_id == 202 then rot_seen = rot_seen | 2
		elseif gp_id ~= 0 then return 360 end
		if gp_id ~= 0 then
			rot_lit = rot_lit + 1
		end
	end
	if rot_seen ~= 3 or rot_lit < 100 then return 361 end

	// Extreme raw uploaded rotations (~1e20 and ~-3e38) without prior step must wrap cleanly and render.
	sys_gpu.particles[0].rotation = 1.0e20
	sys_gpu.particles[0].id = 203
	sys_gpu.particles[1].rotation = -3.0e38
	sys_gpu.particles[1].id = 204
	// Neither a negative endpoint nor an overflowing radius can emit a live quad.
	sys_gpu.particles[2] = sys_gpu.particles[0]
	sys_gpu.particles[2].id = 205
	sys_gpu.particles[2].age = 0.0
	sys_gpu.particles[2].size_end = -1.0
	sys_gpu.particles[3] = sys_gpu.particles[1]
	sys_gpu.particles[3].id = 206
	sys_gpu.particles[3].pos.x = 3.0e38
	sys_gpu.particles[3].size_start = 2.0e38
	sys_gpu.count = 4
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 362 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 363 end
	ex_rh.compact_pipe = compact_pipe
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rh) ~= bt.OK then return 364 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 365 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 366 end
	if gp.record_draw(&gpr, &cmd, &dr_rh) ~= bt.OK then return 367 end
	if bf.end_pass(&cmd) ~= bt.OK then return 368 end
	if bf.finish(&cmd) ~= bt.OK then return 369 end
	local f_rot3: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_rot3) ~= bt.OK then return 370 end
	if bf.wait(&dev, &f_rot3, 5000000000) ~= bt.OK then return 371 end

	local ext_seen: u32 = 0
	local ext_lit: u32 = 0
	for p in 0 ..< 4096 do
		local gp_id = gpu_pk[p as usize]
		if gp_id == 203 then ext_seen = ext_seen | 1
		elseif gp_id == 204 then ext_seen = ext_seen | 2
		elseif gp_id ~= 0 then return 372 end
		if gp_id ~= 0 then
			if (gpu_col[p as usize] & 0x00FFFFFF) == 0 then return 373 end
			ext_lit = ext_lit + 1
		end
	end
	if ext_seen ~= 3 or ext_lit < 100 then return 374 end

	// ---- N. All-expired on GPU -> expand -> draw renders 0 pixels (no stale geometry) ----
	for i in 0 ..< 16 do
		gu.mvp[i as usize] = cam_rh.vp.m[i as usize]
	end
	gu.light_dir_int[0] = 0.0
	gu.light_dir_int[1] = 0.0
	gu.light_dir_int[2] = 1.0
	gu.light_dir_int[3] = 1.0
	local step_kill: gp.GpuParticleStepDesc = { gravity = zero_grav, drag = 0.0, dt = 10.0, barrier = 0, _pad0 = 0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 292 end
	if gp.record(&gps, &cmd, &step_kill) ~= bt.OK then return 293 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rh) ~= bt.OK then return 294 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 295 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 296 end
	if gp.record_draw(&gpr, &cmd, &dr_rh) ~= bt.OK then return 297 end
	if bf.end_pass(&cmd) ~= bt.OK then return 298 end
	if bf.finish(&cmd) ~= bt.OK then return 299 end
	local f_kill: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_kill) ~= bt.OK then return 300 end
	if bf.wait(&dev, &f_kill, 5000000000) ~= bt.OK then return 301 end

	for p in 0 ..< 4096 do
		if gpu_pk[p as usize] ~= 0 then return 302 end
		if gpu_col[p as usize] ~= 0xFF000000 then return 303 end
	end

	// Zero-count upload -> expand -> draw renders 0 pixels
	sys_gpu.count = 0
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 304 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 305 end
	if gp.record_expand(&gps, &gpr, &cmd, &ex_rh) ~= bt.OK then return 306 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 307 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 308 end
	if gp.record_draw(&gpr, &cmd, &dr_rh) ~= bt.OK then return 309 end
	if bf.end_pass(&cmd) ~= bt.OK then return 310 end
	if bf.finish(&cmd) ~= bt.OK then return 311 end
	local f_zero: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_zero) ~= bt.OK then return 312 end
	if bf.wait(&dev, &f_zero, 5000000000) ~= bt.OK then return 313 end
	for p in 0 ..< 4096 do
		if gpu_pk[p as usize] ~= 0 then return 314 end
		if gpu_col[p as usize] ~= 0xFF000000 then return 315 end
	end

	// ---- O. Multi-workgroup (>64) GPU-resident simulate + expand + direct indexed draw with pick_base ----
	local gpr_big: gp.GpuParticleRender = { ..0 }
	local rcfg_big: gp.GpuParticleRenderConfig = {
		dev           = &dev,
		expand_pipe   = expand_pipe,
		max_particles = 160,
		flags         = 0
	}
	if gp.render_init(&gpr_big, &rcfg_big) ~= bt.OK then return 317 end

	// 80 slots across 2 workgroups (64 + 16): 70 survive, 10 expire on dt=0.1
	for i in 0 ..< 80 do
		local col_x = ((i % 10) as f32) * 0.45 - 2.025
		local row_y = ((i / 10) as f32) * 0.45 - 1.575
		local life: f32 = 2.0
		if (i % 8) == 7 then life = 0.05 end
		sys_gpu.particles[i as usize] = {
			pos = { x = col_x, y = row_y, z = 0.0 }, age = 0.0,
			vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = life,
			size_start = 0.32, size_end = 0.32, color_start = 0xFF40D0FF, color_end = 0xFF40D0FF,
			rotation = 0.1, spin = 0.0, id = (i + 1) as u32, flags = 0
		}
	end
	sys_gpu.count = 80
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 318 end

	local step_mw: gp.GpuParticleStepDesc = { gravity = { x = 0.0, y = 0.0, z = 0.0 }, drag = 0.0, dt = 0.1, barrier = 0, _pad0 = 0 }
	local ex_pb: gp.GpuParticleExpandDesc = { cam = &cam_rh, pick_base = 500, flags = 0, barrier = 0, ..0 }
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 319 end
	if gp.record(&gps, &cmd, &step_mw) ~= bt.OK then return 320 end
	if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.OK then return 321 end
	if bf.begin_pass(&cmd, &pass_gpu) ~= bt.OK then return 322 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 323 end
	if gp.record_draw(&gpr_big, &cmd, &dr_rh) ~= bt.OK then return 324 end
	if bf.end_pass(&cmd) ~= bt.OK then return 325 end
	if bf.finish(&cmd) ~= bt.OK then return 326 end
	local f_mw: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_mw) ~= bt.OK then return 327 end
	if bf.wait(&dev, &f_mw, 5000000000) ~= bt.OK then return 328 end

	local mw_lit: u32 = 0
	local mw_markers: u32 = 0
	for p in 0 ..< 4096 do
		local pk = gpu_pk[p as usize]
		if pk ~= 0 then
			if pk < 500 or pk >= 580 then return 329 end
			// Dead slots (gid % 8 == 7) must emit degenerate indices and never appear.
			if ((pk - 500) % 8) == 7 then return 333 end
			if pk == 500 then mw_markers = mw_markers | 1 end
			if pk == 508 then mw_markers = mw_markers | 2 end
			if pk == 578 then mw_markers = mw_markers | 4 end
			if (gpu_col[p as usize] & 0x00FFFFFF) == 0 then return 330 end
			mw_lit = mw_lit + 1
		end
	end
	if mw_lit < 400 or mw_markers ~= 7 then return 331 end

	// Re-run expand + draw into pk_ref and verify 100% deterministic pick output across runs.
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 334 end
	ex_pb.compact_pipe = compact_pipe
	ex_pb.barrier = bt.BARRIER_ALL
	if args.kind == bt.BACKEND_CPU then
		ex_pb.compact_pipe = expand_pipe
		if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.ERR_UNSUPPORTED then return 400 end
		ex_pb.compact_pipe = { ..0 }
	end
	if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.OK then return 335 end
	if args.kind == bt.BACKEND_AMD and gpr_big.indirect == 0 then return 403 end
	if bf.begin_pass(&cmd, &pass_ref) ~= bt.OK then return 336 end
	if bf.constants(&cmd, bt.STAGE_VERTEX, (&gu) as *const u8, 256) ~= bt.OK then return 337 end
	if gp.record_draw(&gpr_big, &cmd, &dr_rh) ~= bt.OK then return 338 end
	if bf.end_pass(&cmd) ~= bt.OK then return 339 end
	if bf.finish(&cmd) ~= bt.OK then return 339 end
	local f_mw2: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_mw2) ~= bt.OK then return 339 end
	if bf.wait(&dev, &f_mw2, 5000000000) ~= bt.OK then return 339 end
	for p in 0 ..< 4096 do
		if gpu_pk[p as usize] ~= ref_pk[p as usize] then return 339 end
	end
	// Odd length, repeated depths and holes: inspect all six words of each GPU quad.
	local sort_desc: bt.ComputeDesc = { prog = args.sort_prog, ..0 }
	local sort_pipe: bt.Handle = { ..0 }
	if bf.new_compute(&dev, &sort_desc, &sort_pipe) ~= bt.OK then return 380 end
	local read_desc: bt.BufferDesc = { size = 159 * 24 + 20, mem = bt.MEM_READBACK | bt.MEM_GPU, align = 64, ..0 }
	local readback: bt.Buffer
	if bf.new_buffer(&dev, &read_desc, &readback) ~= bt.OK then return 381 end
	sys_gpu.count = 159
	for i in 80 ..< 159 do
		sys_gpu.particles[i] = sys_gpu.particles[i - 80]
	end
	for i in 0 ..< 159 do
		// The unscaled diagonal depth would overflow for every live particle.
		local coord = (2.5 + (((158 - i) % 5) as f32) * 0.1) * 1.0e38
		sys_gpu.particles[i].pos.x = coord
		sys_gpu.particles[i].pos.z = coord
	end
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 382 end
	local tile_pipe: bt.Handle = { ..0 }
	if args.kind == bt.BACKEND_AMD then
		local tile_desc: bt.ComputeDesc = { prog = args.tile_prog, ..0 }
		if bf.new_compute(&dev, &tile_desc, &tile_pipe) ~= bt.OK then return 391 end
		ex_pb.tile_pipe = tile_pipe
		if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.ERR_INVALID then return 392 end
	end
	ex_pb.sort_pipe = sort_pipe
	if args.kind == bt.BACKEND_CPU then
		ex_pb.tile_pipe = sort_pipe
		if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.ERR_UNSUPPORTED then return 395 end
		ex_pb.tile_pipe = { ..0 }
	end
	local diagonal = cam_rh
	diagonal.pos.x = diagonal.pos.z
	ex_pb.cam = &diagonal
	ex_pb.barrier = bt.BARRIER_ALL
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 383 end
	if gp.record(&gps, &cmd, &step_mw) ~= bt.OK then return 384 end
	local baseline_bytes: u64 = 0
	if tile_pipe.gen ~= 0 then
		local baseline = ex_pb
		baseline.tile_pipe = { ..0 }
		local start = cmd.cursor
		if gp.record_expand(&gps, &gpr_big, &cmd, &baseline) ~= bt.OK then return 393 end
		baseline_bytes = cmd.cursor - start
	end
	local start_tile = cmd.cursor
	if gp.record_expand(&gps, &gpr_big, &cmd, &ex_pb) ~= bt.OK then return 385 end
	if tile_pipe.gen ~= 0 and cmd.cursor - start_tile >= baseline_bytes then return 394 end
	local copy_indices: bt.Copy = { src_va = gpr_big.index_buf.gpu_va, dst_va = readback.gpu_va, bytes = read_desc.size, kind = bt.COPY_BUF_TO_BUF, ..0 }
	if bf.copy(&cmd, &copy_indices) ~= bt.OK then return 386 end
	if bf.finish(&cmd) ~= bt.OK then return 387 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_mw) ~= bt.OK then return 388 end
	if bf.wait(&dev, &f_mw, 5000000000) ~= bt.OK then return 389 end
	local sorted = readback.cpu_va as *const u32
	if args.kind == bt.BACKEND_AMD then
		if sorted[159 * 6] ~= 140 * 6 or sorted[159 * 6 + 1] ~= 1 then return 401 end
		if sorted[956] ~= 0 or sorted[957] ~= 0 or sorted[958] ~= 0 then return 402 end
	end
	local cursor: usize = 0
	for depth in 0 ..< 6 do
		for i in 0 ..< 159 do
			local key = (158 - i) % 5
			if i % 8 == 7 then key = 5 end
			if key == depth then
				local base = (i as u32) * 4
				for k in 0 ..< 6 do
					local expected = base
					if key ~= 5 then
						if k == 1 then expected = base + 1 end
						if k == 2 or k == 4 then expected = base + 2 end
						if k == 5 then expected = base + 3 end
					end
					if sorted[cursor] ~= expected then return 390 end
					cursor = cursor + 1
				end
			end
		end
	end
	bf.free_buffer(&dev, &readback)

	if tile_pipe.gen ~= 0 then bf.free_pipeline(&dev, ((tile_pipe.gen as u64) << 32) | (tile_pipe.id as u64)) end
	bf.free_pipeline(&dev, ((sort_pipe.gen as u64) << 32) | (sort_pipe.id as u64))
	if gp.render_destroy(&gpr_big) ~= bt.OK then return 332 end

	// ---- P. GPU simulation compaction (gp.record_pack) across workgroups ----
	local pack_desc: bt.ComputeDesc = { prog = args.pack_prog, ..0 }
	local pack_pipe: bt.Handle = { ..0 }
	if bf.new_compute(&dev, &pack_desc, &pack_pipe) ~= bt.OK then return 410 end

	local pack_count: u32 = 135
	local expected_live: u32 = 0
	for i in 0 ..< pack_count do
		local dead = (i % 5) == 0 or (i % 8) == 7 or i == 64 or i == 134
		local life: f32 = 2.0
		if dead then
			life = 0.05
		else
			expected_live = expected_live + 1
		end
		sys_gpu.particles[i as usize] = {
			pos = { x = (i as f32) + 0.25, y = -0.5, z = 1.0 }, age = 0.0,
			vel = { x = 0.0, y = 0.0, z = 0.0 }, lifetime = life,
			size_start = 0.5, size_end = 0.5,
			color_start = 0xFF000000 | (i + 1), color_end = 0x80000000 | (i + 1),
			rotation = 0.0, spin = 0.0, id = i + 1, flags = i + 100
		}
	end
	sys_gpu.count = pack_count
	if expected_live <= 64 or expected_live >= pack_count then return 411 end
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 412 end

	local scratch_desc: bt.BufferDesc = {
		size  = gp.pack_bytes(gps.count),
		mem   = bt.MEM_GPU,
		align = 64,
		..0
	}
	local scratch: bt.Buffer = { ..0 }
	if bf.new_buffer(&dev, &scratch_desc, &scratch) ~= bt.OK then return 413 end

	local step_pack: gp.GpuParticleStepDesc = {
		gravity = { x = 0.0, y = 0.0, z = 0.0 },
		drag    = 0.0,
		dt      = 0.1,
		barrier = 0,
		_pad0   = 0
	}
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 414 end
	local before_pack = cmd.cursor
	local original_va = gps.particle_buf.gpu_va
	local original_handle = gps.particle_buf.handle
	local bad_scratch = scratch
	bad_scratch.size = gp.pack_bytes(gps.count) - 1
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_OOM then return 428 end
	bad_scratch = scratch
	bad_scratch.gpu_va = gps.particle_buf.gpu_va + 64
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_INVALID then return 429 end
	bad_scratch.gpu_va = gps.stats_buf.gpu_va
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_INVALID then return 442 end
	bad_scratch.gpu_va = cmd.ib_gpu_va
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_INVALID then return 443 end
	bad_scratch.gpu_va = scratch.gpu_va + 1
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_INVALID then return 444 end
	bad_scratch.gpu_va = 0xFFFFFFFFFFFFFFFC
	if gp.record_pack(&gps, &cmd, &pack_pipe, &bad_scratch) ~= bt.ERR_OVERFLOW then return 430 end
	if cmd.cursor ~= before_pack then return 431 end
	if args.kind == bt.BACKEND_CPU then
		if gp.record_indirect(&gps, &cmd, &step_pack) ~= bt.ERR_UNSUPPORTED then return 467 end
		if gp.record_pack_tiled(&gps, &cmd, &pack_pipe, &pack_pipe, &scratch) ~= bt.ERR_UNSUPPORTED then return 468 end
		if cmd.cursor ~= before_pack then return 469 end
	end
	if gp.record(&gps, &cmd, &step_pack) ~= bt.OK then return 415 end
	if gp.record_pack(&gps, &cmd, &pack_pipe, &scratch) ~= bt.OK then return 416 end
	if bf.finish(&cmd) ~= bt.OK then return 417 end
	local f_pack: bt.Fence = { ..0 }
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_pack) ~= bt.OK then return 418 end
	if bf.wait(&dev, &f_pack, 5000000000) ~= bt.OK then return 419 end

	// Inspect mapped buffer and live_count BEFORE sync: stable order + zero tail.
	if gp.live_count(&gps) ~= expected_live then return 420 end
	local grid = gps.stats_buf.cpu_va as *const u32
	if grid[4] ~= (expected_live + 63) / 64 or grid[5] ~= 1 or grid[6] ~= 1 then return 463 end
	local mapped = gps.particle_buf.cpu_va as *const anim.Particle
	local packed_idx: u32 = 0
	for orig in 0 ..< pack_count do
		if sys_gpu.particles[orig as usize].lifetime > step_pack.dt then
			local pt = &mapped[packed_idx as usize]
			if pt.id ~= orig + 1 then return 421 end
			if pt.flags ~= orig + 100 then return 422 end
			if not _near(pt.age, 0.1, 0.0002) then return 423 end
			if not _near(pt.pos.x, (orig as f32) + 0.25, 0.0005) then return 424 end
			if pt.color_start ~= (0xFF000000 | (orig + 1)) then return 425 end
			packed_idx = packed_idx + 1
		end
	end
	if packed_idx ~= expected_live then return 426 end
	local mapped_words = gps.particle_buf.cpu_va as *const u32
	local tail_start: u32 = expected_live * 16
	local total_words: u32 = pack_count * 16
	for w in tail_start ..< total_words do
		if mapped_words[w as usize] ~= 0 then return 427 end
	end

	// Pack raw slots first: stepping would normalize invalid ages and signed zero.
	sys_gpu.count = 6
	for i in 0 ..< sys_gpu.count do
		sys_gpu.particles[i as usize] = { id = i + 1, lifetime = 2.0, ..0 }
	end
	sys_gpu.particles[0].age = -1.0
	sys_gpu.particles[1].age = _f32_from_bits(0x80000000)
	sys_gpu.particles[2].age = nan_f
	sys_gpu.particles[3].lifetime = inf_f
	sys_gpu.particles[4].age = sys_gpu.particles[4].lifetime
	sys_gpu.particles[5].lifetime = 1.0
	if gp.upload(&gps, &sys_gpu) ~= bt.OK then return 432 end
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 433 end
	if gp.record_pack(&gps, &cmd, &pack_pipe, &scratch) ~= bt.OK then return 434 end
	if gps.particle_buf.gpu_va ~= original_va or gps.particle_buf.handle.id ~= original_handle.id or gps.particle_buf.handle.gen ~= original_handle.gen then return 435 end
	if bf.finish(&cmd) ~= bt.OK then return 436 end
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_pack) ~= bt.OK then return 437 end
	if bf.wait(&dev, &f_pack, 5000000000) ~= bt.OK then return 438 end
	if gp.live_count(&gps) ~= 2 or mapped[0].id ~= 2 or mapped[1].id ~= 6 then return 439 end
	if mapped_words[3] ~= 0x80000000 or mapped[2].lifetime ~= 0.0 then return 440 end
	if gp.sync(&gps, &sys_gpu) ~= bt.OK or gps.count ~= 2 or sys_gpu.count ~= 2 then return 441 end

	if sys_gpu.particles[0].id ~= 2 or sys_gpu.particles[1].id ~= 6 then return 445 end

	bf.free_buffer(&dev, &scratch)
	if args.kind == bt.BACKEND_AMD then
		local scan_desc: bt.ComputeDesc = { prog = args.scan_prog, ..0 }
		local scan_pipe: bt.Handle = { ..0 }
		if bf.new_compute(&dev, &scan_desc, &scan_pipe) ~= bt.OK then return 450 end
		// Cross the 64-tile boundary with one final live slot in a partial tile.
		local large: gp.GpuParticles = { ..0 }
		cfg.max_particles = 4097
		if gp.init(&large, &cfg) ~= bt.OK then return 451 end
		scratch_desc.size = gp.pack_bytes(cfg.max_particles)
		if bf.new_buffer(&dev, &scratch_desc, &scratch) ~= bt.OK then return 452 end
		local slots = large.particle_buf.cpu_va as *anim.Particle
		local source: anim.ParticleSystem = { particles = slots, capacity = cfg.max_particles, ..0 }
		local lengths: [6]u32
		lengths[0] = 1
		lengths[1] = 64
		lengths[2] = 65
		lengths[3] = 4097
		lengths[4] = 4096
		lengths[5] = 135
		for trial in 0 ..< 6 do
			source.count = lengths[trial]
			for i in 0 ..< source.count do
				slots[i] = { id = i + 1, ..0 }
				if trial ~= 0 and i % 2 == 0 then slots[i].lifetime = 2.0 end
			end
			if gp.upload(&large, &source) ~= bt.OK then return 453 end
			if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 454 end
			local global_bytes: u64 = 0
			if trial == 4 then
				local start = cmd.cursor
				if gp.record_pack(&large, &cmd, &pack_pipe, &scratch) ~= bt.OK then return 470 end
				global_bytes = cmd.cursor - start
				if not _check_launches(&cmd, start, 14, 0) then return 484 end
				if bf.finish(&cmd) ~= bt.OK then return 481 end
				if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 482 end
			end
			local tile_start = cmd.cursor
			if gp.record_pack_tiled(&large, &cmd, &scan_pipe, &pack_pipe, &scratch) ~= bt.OK then return 455 end
			if global_bytes ~= 0 and cmd.cursor - tile_start >= global_bytes then return 471 end
			local expected_launches: u32 = 3
			if source.count <= 64 then expected_launches = 2 end
			if not _check_launches(&cmd, tile_start, expected_launches, 0) then return 485 end
			local step_start = cmd.cursor
			if gp.record_indirect(&large, &cmd, &step_pack) ~= bt.OK then return 464 end
			if not _check_launches(&cmd, step_start, 0, large.stats_buf.gpu_va + 16) then return 466 end
			if bf.finish(&cmd) ~= bt.OK then return 456 end
			local queue: u32 = bt.QUEUE_GFX
			if trial == 0 or trial == 4 then queue = bt.QUEUE_COMPUTE end
			if bf.submit(&dev, queue, &cmd, &f_pack) ~= bt.OK then return 457 end
			if bf.wait(&dev, &f_pack, 5000000000) ~= bt.OK then return 458 end
			local survivors = (source.count + 1) / 2
			if trial == 0 then survivors = 0 end
			if gp.live_count(&large) ~= survivors then return 459 end
			local sizes = large.stats_buf.cpu_va as *const u32
			if sizes[4] ~= (survivors + 63) / 64 or sizes[5] ~= 1 or sizes[6] ~= 1 then return 465 end
			for i in 0 ..< survivors do
				if slots[i].id ~= i * 2 + 1 or not _near(slots[i].age, step_pack.dt, 0.00001) then return 460 end
			end
			for i in survivors ..< source.count do
				if slots[i].id ~= 0 or slots[i].lifetime ~= 0.0 then return 461 end
			end
		end
		// Re-upload resets the previous packed grid. Retiring the first slot
		// must not shrink the next step past a live slot after a hole.
		source.count = 135
		for i in 0 ..< source.count do slots[i] = { ..0 } end
		slots[0].lifetime = 0.05
		slots[134].lifetime = 1.0
		if gp.upload(&large, &source) ~= bt.OK then return 472 end
		if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 473 end
		if gp.record_indirect(&large, &cmd, &step_pack) ~= bt.OK then return 474 end
		if gp.record_indirect(&large, &cmd, &step_l) ~= bt.OK then return 475 end
		if bf.finish(&cmd) ~= bt.OK then return 476 end
		if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &f_pack) ~= bt.OK then return 477 end
		if bf.wait(&dev, &f_pack, 5000000000) ~= bt.OK then return 478 end
		if gp.live_count(&large) ~= 1 or not _near(slots[134].age, 0.35, 0.00001) then return 479 end
		// Replay without re-recording. Both steps must see the original slot range.
		if bf.submit(&dev, bt.QUEUE_COMPUTE, &cmd, &f_pack) ~= bt.OK then return 520 end
		if bf.wait(&dev, &f_pack, 5000000000) ~= bt.OK then return 521 end
		if gp.live_count(&large) ~= 1 or not _near(slots[134].age, 0.7, 0.00001) then return 522 end
		if gp.destroy(&large) ~= bt.OK then return 462 end
		bf.free_buffer(&dev, &scratch)
		bf.free_pipeline(&dev, ((scan_pipe.gen as u64) << 32) | (scan_pipe.id as u64))
	end
	bf.free_pipeline(&dev, ((pack_pipe.gen as u64) << 32) | (pack_pipe.id as u64))

	// Cleanup
	bf.free_buffer(&dev, &ref_ib)
	bf.free_buffer(&dev, &ref_vb)
	bf.free_texture(&dev, &rt_depth)
	bf.free_texture(&dev, &pk_ref)
	bf.free_texture(&dev, &pk_gpu)
	bf.free_texture(&dev, &rt_ref)
	bf.free_texture(&dev, &rt_gpu)
	bf.free_pipeline(&dev, ((gfx_pipe_lh.gen as u64) << 32) | (gfx_pipe_lh.id as u64))
	bf.free_pipeline(&dev, ((gfx_pipe_rev.gen as u64) << 32) | (gfx_pipe_rev.id as u64))
	bf.free_pipeline(&dev, ((gfx_pipe.gen as u64) << 32) | (gfx_pipe.id as u64))
	if gp.render_destroy(&gpr) ~= bt.OK then return 316 end
	if compact_pipe.gen ~= 0 then bf.free_pipeline(&dev, ((compact_pipe.gen as u64) << 32) | (compact_pipe.id as u64)) end
	bf.free_pipeline(&dev, ((expand_pipe.gen as u64) << 32) | (expand_pipe.id as u64))
	if gp.destroy(&gps) ~= bt.OK then return 123 end

	bf.free_buffer(&dev, &ib)
	bf.free_pipeline(&dev, ((pipe.gen as u64) << 32) | (pipe.id as u64))
	bf.close(&dev)
	return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/test_runner.hydro" -o "$TMP/test_runner.asm"

cat > "$TMP/harness_cpu.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.asm" as sh
import "$GP_ASM" as gp
import "$TMP/test_runner.asm" as tr

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame locals(args: tr.TestArgs), align 16
			addr_stack @a0, frame.args
			movi @a1, 0
			movi @a2, tr.TestArgs.SIZE
			invoke smem.set
			addr.near @t0, g_arena
			mem64[stack + frame.args + tr.TestArgs.arena] = t0
			addr_stack @a0, frame.args + tr.TestArgs.sort_prog
			addr.near @a1, sort_stage
			a2 = 2
			invoke bf.bind_programs
			movi @t0, bt.BACKEND_CPU
			mem32[stack + frame.args + tr.TestArgs.kind] = t0:32
			movi @t0, bt.ProgramKind.SHADER_IR
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_particle_ir
			mem64[stack + frame.args + tr.TestArgs.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_particle_ir_end - sh_particle_ir
			mem64[stack + frame.args + tr.TestArgs.prog + bt.Program.code_bytes] = t0
			movi @t0, 64
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_x] = t0:32
			movi @t0, 1
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_z] = t0:32
			movi @t0, 2
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.num_bufs] = t0:32

			movi @t0, bt.ProgramKind.SHADER_IR
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_expand_ir
			mem64[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.code_ptr] = t0
			movi @t0, sh_expand_ir_end - sh_expand_ir
			mem64[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.code_bytes] = t0
			movi @t0, 64
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_x] = t0:32
			movi @t0, 1
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_z] = t0:32
			movi @t0, 3
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.num_bufs] = t0:32

			movi @t0, bt.ProgramKind.SHADER_IR
			mem32[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_game_vs_ir
			mem64[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.code_ptr] = t0
			movi @t0, sh_game_vs_ir_end - sh_game_vs_ir
			mem64[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.code_bytes] = t0

			movi @t0, bt.ProgramKind.SHADER_IR
			mem32[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_game_fs_ir
			mem64[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.code_ptr] = t0
			movi @t0, sh_game_fs_ir_end - sh_game_fs_ir
			mem64[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.code_bytes] = t0

			addr_stack @a0, frame.args
			invoke tr.run_gpu_particle_tests
			a0 := r0
			invoke osproc.exit
		end
	end

align 16
sh_particle_ir:
	emit gp.particle_step_cs as shader_ir
sh_particle_ir_end:

align 16
sh_expand_ir:
	emit gp.particle_expand_billboards_cs as shader_ir
sh_expand_ir_end:

align 16
k_sort: emit gp.particle_sort_cs as shader_ir
align 16
k_pack: emit gp.particle_pack_cs as shader_ir
align 8
sort_stage:
	dword bt.ProgramKind.SHADER_IR, 0
	qword k_sort - \$, k_sort.SIZE
	fill 24, 0
	dword 64, 1, 1, 2
	dword bt.ProgramKind.SHADER_IR, 0
	qword k_pack - \$, k_pack.SIZE
	fill 24, 0
	dword 64, 1, 1, 4

align 16
sh_game_vs_ir:
	emit sh.game_vs as shader_ir
sh_game_vs_ir_end:

align 16
sh_game_fs_ir:
	emit sh.game_pick_fs as shader_ir
sh_game_fs_ir_end:

emit smem.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.anim
emit gp.text
emit tr.text

align 4096
text_end:
region bss, address=text_end
	g_arena: reserve u8[1048576], align=16
	align 4096
	bss_end:
end
EOF

echo "=== 5. Dual-Arch CPU Compute Parity (sysv_x64 + aapcs64) ==="
"$SAP" build -t sysv_x64 "$TMP/harness_cpu.asm" -o "$TMP/gpu_particles_cpu_x64"
chmod +x "$TMP/gpu_particles_cpu_x64"
run_x64 "$TMP/gpu_particles_cpu_x64"
echo "PASS: sysv_x64 CPU compute parity"

"$SAP" build -t aapcs64 "$TMP/harness_cpu.asm" -o "$TMP/gpu_particles_cpu_a64"
chmod +x "$TMP/gpu_particles_cpu_a64"
run_a64 "$TMP/gpu_particles_cpu_a64"
echo "PASS: aapcs64 CPU compute parity"

if [ "$(uname -m)" = "x86_64" ] && [ -r /dev/kfd ] && [ -w /dev/kfd ] && [ -r /dev/dri/renderD128 ]; then
	echo "=== 6. Live AMD GPU Hardware Parity (amd_rdna2) ==="
	cat > "$TMP/harness_amd.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.asm" as sh
import "$GP_ASM" as gp
import "$TMP/test_runner.asm" as tr

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame locals(args: tr.TestArgs), align 16
			addr_stack @a0, frame.args
			movi @a1, 0
			movi @a2, tr.TestArgs.SIZE
			invoke smem.set
			addr.near @t0, g_arena
			mem64[stack + frame.args + tr.TestArgs.arena] = t0
			addr_stack @a0, frame.args + tr.TestArgs.sort_prog
			addr.near @a1, sort_stage
			a2 = 5
			invoke bf.bind_programs
			movi @t0, bt.BACKEND_AMD
			mem32[stack + frame.args + tr.TestArgs.kind] = t0:32
			movi @t0, bt.ProgramKind.NATIVE
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.kind] = t0:32
			addr.near @t0, k_particle_amd
			mem64[stack + frame.args + tr.TestArgs.prog + bt.Program.code_ptr] = t0
			movi @t0, k_particle_amd.SIZE
			mem64[stack + frame.args + tr.TestArgs.prog + bt.Program.code_bytes] = t0
			movi @t0, k_particle_amd.INSTRLEN
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.instr_units] = t0:32
			movi @t0, k_particle_amd.FULLREGS
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_particle_amd.CONSTVEC4S
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.const_vec4s] = t0:32
			movi @t0, k_particle_amd.BUF_CBASE
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.buf_cbase] = t0:32
			movi @t0, k_particle_amd.USER_CBASE
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.user_cbase] = t0:32
			movi @t0, k_particle_amd.BRANCHSTACK
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.branchstack] = t0:32
			movi @t0, k_particle_amd.LOCAL_X
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_x] = t0:32
			movi @t0, k_particle_amd.LOCAL_Y
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_y] = t0:32
			movi @t0, k_particle_amd.LOCAL_Z
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.local_z] = t0:32
			movi @t0, k_particle_amd.NUM_BUFS
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.num_bufs] = t0:32

			movi @t0, bt.ProgramKind.NATIVE
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.kind] = t0:32
			addr.near @t0, k_expand_amd
			mem64[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.code_ptr] = t0
			movi @t0, k_expand_amd.SIZE
			mem64[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.code_bytes] = t0
			movi @t0, k_expand_amd.INSTRLEN
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.instr_units] = t0:32
			movi @t0, k_expand_amd.FULLREGS
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.full_regs] = t0:32
			movi @t0, k_expand_amd.CONSTVEC4S
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.const_vec4s] = t0:32
			movi @t0, k_expand_amd.BUF_CBASE
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.buf_cbase] = t0:32
			movi @t0, k_expand_amd.USER_CBASE
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.user_cbase] = t0:32
			movi @t0, k_expand_amd.BRANCHSTACK
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.branchstack] = t0:32
			movi @t0, k_expand_amd.LOCAL_X
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_x] = t0:32
			movi @t0, k_expand_amd.LOCAL_Y
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_y] = t0:32
			movi @t0, k_expand_amd.LOCAL_Z
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.local_z] = t0:32
			movi @t0, k_expand_amd.NUM_BUFS
			mem32[stack + frame.args + tr.TestArgs.expand_prog + bt.Program.num_bufs] = t0:32

			movi @t0, bt.ProgramKind.NATIVE
			mem32[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.kind] = t0:32
			addr.near @t0, k_game_vs_amd
			mem64[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.code_ptr] = t0
			movi @t0, k_game_vs_amd.SIZE
			mem64[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.code_bytes] = t0
			movi @t0, k_game_vs_amd.FULLREGS
			mem32[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.full_regs] = t0:32
			movi @t0, k_game_vs_amd.CONSTVEC4S
			mem32[stack + frame.args + tr.TestArgs.game_vs_prog + bt.Program.const_vec4s] = t0:32

			movi @t0, bt.ProgramKind.NATIVE
			mem32[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.kind] = t0:32
			addr.near @t0, k_game_fs_amd
			mem64[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.code_ptr] = t0
			movi @t0, k_game_fs_amd.SIZE
			mem64[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.code_bytes] = t0
			movi @t0, k_game_fs_amd.FULLREGS
			mem32[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.full_regs] = t0:32
			movi @t0, k_game_fs_amd.CONSTVEC4S
			mem32[stack + frame.args + tr.TestArgs.game_fs_prog + bt.Program.const_vec4s] = t0:32

			addr_stack @a0, frame.args
			invoke tr.run_gpu_particle_tests
			a0 := r0
			invoke osproc.exit
		end
	end

align 16
k_particle_amd:
	emit gp.particle_step_cs as amd_rdna2

align 16
k_expand_amd:
	emit gp.particle_expand_billboards_cs as amd_rdna2

align 16
k_compact_amd:
	emit gp.particle_compact_cs as amd_rdna2

align 16
k_pack: emit gp.particle_pack_cs as amd_rdna2
align 16
k_scan: emit gp.particle_scan_tile_cs as amd_rdna2
assert k_scan.CONSTVEC4S > 0
align 256
k_tile: emit gp.particle_tile_cs as amd_rdna2
assert k_tile.CONSTVEC4S > 0
align 16
k_sort: emit gp.particle_sort_cs as amd_rdna2
align 8
sort_stage:
	dword bt.ProgramKind.NATIVE, 0
	qword k_sort - \$, k_sort.SIZE
	dword k_sort.INSTRLEN, k_sort.FULLREGS, k_sort.CONSTVEC4S, k_sort.BUF_CBASE, k_sort.USER_CBASE, k_sort.BRANCHSTACK
	dword k_sort.LOCAL_X, k_sort.LOCAL_Y, k_sort.LOCAL_Z, k_sort.NUM_BUFS
	dword bt.ProgramKind.NATIVE, 0
	qword k_pack - \$, k_pack.SIZE
	dword k_pack.INSTRLEN, k_pack.FULLREGS, k_pack.CONSTVEC4S, k_pack.BUF_CBASE, k_pack.USER_CBASE, k_pack.BRANCHSTACK
	dword k_pack.LOCAL_X, k_pack.LOCAL_Y, k_pack.LOCAL_Z, k_pack.NUM_BUFS
	dword bt.ProgramKind.NATIVE, 0
	qword k_tile - \$, k_tile.SIZE
	dword k_tile.INSTRLEN, k_tile.FULLREGS, k_tile.CONSTVEC4S, k_tile.BUF_CBASE, k_tile.USER_CBASE, k_tile.BRANCHSTACK
	dword k_tile.LOCAL_X, k_tile.LOCAL_Y, k_tile.LOCAL_Z, k_tile.NUM_BUFS
	dword bt.ProgramKind.NATIVE, 0
	qword k_compact_amd - \$, k_compact_amd.SIZE
	dword k_compact_amd.INSTRLEN, k_compact_amd.FULLREGS, k_compact_amd.CONSTVEC4S, k_compact_amd.BUF_CBASE, k_compact_amd.USER_CBASE, k_compact_amd.BRANCHSTACK
	dword k_compact_amd.LOCAL_X, k_compact_amd.LOCAL_Y, k_compact_amd.LOCAL_Z, k_compact_amd.NUM_BUFS
	dword bt.ProgramKind.NATIVE, 0
	qword k_scan - \$, k_scan.SIZE
	dword k_scan.INSTRLEN, k_scan.FULLREGS, k_scan.CONSTVEC4S, k_scan.BUF_CBASE, k_scan.USER_CBASE, k_scan.BRANCHSTACK
	dword k_scan.LOCAL_X, k_scan.LOCAL_Y, k_scan.LOCAL_Z, k_scan.NUM_BUFS

align 16
k_game_vs_amd:
	emit sh.game_vs as amd_rdna2

align 16
k_game_fs_amd:
	emit sh.game_pick_fs as amd_rdna2

emit smem.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.anim
emit gp.text
emit tr.text

align 4096
text_end:
region bss, address=text_end
	g_arena: reserve u8[1048576], align=16
	align 4096
	bss_end:
end
EOF
	"$SAP" build -t sysv_x64 "$TMP/harness_amd.asm" -o "$TMP/gpu_particles_amd_x64"
	chmod +x "$TMP/gpu_particles_amd_x64"
	run_x64 "$TMP/gpu_particles_amd_x64"
	echo "PASS: live AMD GPU hardware compute parity (amd_rdna2)"
else
	echo "SKIP: live AMD GPU hardware parity (/dev/kfd or /dev/dri/renderD128 unavailable)"
fi

echo "ALL GPU PARTICLE TESTS PASSED!"
