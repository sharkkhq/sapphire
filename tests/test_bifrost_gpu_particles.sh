#!/usr/bin/env bash
# tests/test_bifrost_gpu_particles.sh — GPU Particle Update Compute Shader & Dispatch Helper Tests
# Proves:
#   1. Hydro check + 6-ABI pin-safe contract, lint & fmt proofs on std/bifrost/gpu_particles.asm
#   2. 0-byte import proof
#   3. 12-target portable compute shader lowering (shader_ir, amd_rdna2/3, spirv10, adreno_a7xx,
#      intel_gen12/xe2, nvidia_sm80, apple_msl, dxil, cpu_x64_avx2, cpu_a64_neon)
#   4. Dual-arch (sysv_x64 + aapcs64 via QEMU) live compute execution on Bifrost CPU backend
#      (shader_ir) comparing GPU particle_step_cs against CPU reference ergo_anim.particle_system_step:
#        - Negative validation & atomic short-capacity rejection
#        - Zero-count & dt==0 identity
#        - Multi-workgroup (>64) chained 3-step simulation in one Cmd (gravity, drag, +/- rotation wrap,
#          staged expirations, non-finite overflow retirement, pre-dead slots, birth-order compaction)
#        - Zero-drag parity step & clean destroy / double-destroy rejection
#   5. Live AMD GPU hardware execution (amd_rdna2) when /dev/kfd + /dev/dri/renderD* are accessible.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_bifrost_gpu_particles.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Hydro Check & 6-ABI Pin-Safe Contract Proofs ==="
"$HYDRO" check "$ROOT/std/bifrost/gpu_particles.hydro" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/gpu_particles.asm" >/dev/null
echo "PASS: 6-ABI contract/pin/lint/fmt proofs"

echo "=== 2. 0-Byte Import Proof ==="
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/bifrost/gpu_particles.asm" as gp
EOF
"$SAP" build -t sysv_x64 "$TMP/zero_import.asm" -o "$TMP/zero_import.bin"
ZERO_SZ=$(wc -c < "$TMP/zero_import.bin")
if [ "$ZERO_SZ" -ne 0 ]; then
	echo "FAIL: gpu_particles.asm emitted $ZERO_SZ bytes on import (expected 0)" >&2
	exit 1
fi
echo "PASS: 0-byte import"

echo "=== 3. Portable Compute Shader Lowering (12 Targets) ==="
for tgt in shader_ir amd_rdna2 amd_rdna3 spirv10 adreno_a7xx intel_gen12 intel_xe2 nvidia_sm80 apple_msl dxil cpu_x64_avx2 cpu_a64_neon; do
	cat > "$TMP/lower_$tgt.asm" <<EOF
import "std/bifrost/gpu_particles.asm" as gp
k: emit gp.particle_step_cs as $tgt
EOF
	"$SAP" build -t sysv_x64 "$TMP/lower_$tgt.asm" -o "$TMP/lower_$tgt.bin"
	SZ=$(wc -c < "$TMP/lower_$tgt.bin")
	if [ "$SZ" -le 0 ]; then
		echo "FAIL: $tgt lowered to 0 bytes" >&2
		exit 1
	fi
done
echo "PASS: 12-target lowering"

echo "=== 4. Building Shared Hydro Test Suite ==="
cat > "$TMP/test_runner.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as three
import "std/bifrost/ergo_anim.asm" as anim
import "std/bifrost/gpu_particles.asm" as gp

export struct TestArgs
	arena: u64
	kind:  u32
	_pad0: u32
	prog:  bt.Program
end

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

export function run_gpu_particle_tests(args: *const TestArgs): i32
	local dev: bt.Device = { ..0 }
	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = bt.POWER_ANY,
		flags     = 0,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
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

	local cfg: gp.GpuParticlesConfig = {
		dev           = &dev,
		step_pipe     = pipe,
		max_particles = 96,
		flags         = 0
	}
	if gp.init(&gps, &cfg) ~= bt.OK then return 14 end
	// Guard reinit: calling init on an already-initialized GpuParticles must fail without leaking.
	if gp.init(&gps, &cfg) ~= bt.ERR_INVALID then return 18 end

	// Backing storage in caller arena (offset 64 KiB+)
	local cpu_buf   = (args.arena + 0x10000) as *anim.Particle
	local gpu_buf   = (args.arena + 0x14000) as *anim.Particle
	local small_buf = (args.arena + 0x18000) as *anim.Particle

	local sys_cpu: anim.ParticleSystem = { ..0 }
	local sys_gpu: anim.ParticleSystem = { ..0 }
	local sys_small: anim.ParticleSystem = { ..0 }
	if anim.particle_system_init(&sys_cpu, cpu_buf, 128, 0x123456789ABCDEF0) ~= anim.OK then return 15 end
	if anim.particle_system_init(&sys_gpu, gpu_buf, 128, 0x123456789ABCDEF0) ~= anim.OK then return 16 end
	if anim.particle_system_init(&sys_small, small_buf, 4, 1) ~= anim.OK then return 17 end

	local grav: three.Vec3 = { x = 0.5, y = -9.81, z = -1.25 }
	anim.particle_system_set_forces(&sys_cpu, &grav, 0.35)
	anim.particle_system_set_forces(&sys_gpu, &grav, 0.35)

	// ---- B. Zero-count record & negative step descriptors ----
	if bf.begin(&dev, &cmd, &ib) ~= bt.OK then return 20 end
	local step_zero: gp.GpuParticleStepDesc = { gravity = grav, drag = 0.35, dt = 0.016, barrier = 0, _pad0 = 0 }
	if gp.record(&gps, &cmd, &step_zero) ~= bt.OK then return 21 end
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
	sys_gpu.count = 97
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
import "std/bifrost/gpu_particles.asm" as gp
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
			movi @t0, bt.BACKEND_CPU
			mem32[stack + frame.args + tr.TestArgs.kind] = t0:32
			movi @t0, bt.ProgramKind.SHADER_IR
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.kind] = t0:32
			movi @t0, 0
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.isa_id] = t0:32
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
	g_arena: reserve u8[262144], align=16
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
import "std/bifrost/gpu_particles.asm" as gp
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
			movi @t0, bt.BACKEND_AMD
			mem32[stack + frame.args + tr.TestArgs.kind] = t0:32
			movi @t0, bt.ProgramKind.NATIVE
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.kind] = t0:32
			movi @t0, 0
			mem32[stack + frame.args + tr.TestArgs.prog + bt.Program.isa_id] = t0:32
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

			addr_stack @a0, frame.args
			invoke tr.run_gpu_particle_tests
			a0 := r0
			invoke osproc.exit
		end
	end

align 16
k_particle_amd:
	emit gp.particle_step_cs as amd_rdna2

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
	g_arena: reserve u8[262144], align=16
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
