#!/usr/bin/env bash
# tests/test_vapor_audio_spatial.sh — Milestone H3:
#   1. VAPOR Adversarial Fault Storm + Zeller ddmin Shrinker over the live 3D spatial
#      audio pipeline (std/audio/spatial.hydro + mixer.asm + simd.asm), dual-arch x86-64/AArch64.
#   2. Defogger binary-level provenance (--defogger sidecar) + Kscript IIR filter-state
#      assertions over emitted machine code under ptrace.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_vapor_audio_spatial.XXXXXX 2>/dev/null || mktemp -d /tmp/test_vapor_audio_spatial.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

fail() {
	echo "FAIL: $*" >&2
	exit 1
}

echo "=== 1. VAPOR Adversarial Spatial Audio Storm + Zeller ddmin Shrinker (Dual-Arch sysv_x64 & aapcs64) ==="
VAPOR_DIR="${VAPOR_DIR:-$ROOT/../vapor}"
if [ -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	cat > "$TMP/audio_spatial_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa
import "std/audio/mixer.hydro" as mx
import "std/audio/simd.hydro" as asimd

import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

export const AUDIO_CAP_ID: u32 = 88

export const MOVE_NAN_INF_BURST:   u32 = 201
export const MOVE_TELEPORT_GIMBAL: u32 = 202
export const MOVE_BLOCK_RESIZE:    u32 = 203
export const MOVE_ALIAS_INPLACE:   u32 = 204
export const MOVE_VOICE_CHURN:     u32 = 205

export const INV_LPF_NONFINITE:   i32 = 901
export const INV_BIN_NONFINITE:   i32 = 902
export const INV_SPATIAL_BAD:     i32 = 903
export const INV_VBAP_BAD:        i32 = 907
export const INV_OUTPUT_NONFINITE:i32 = 914

export struct AudioCbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct AudioSummary
	clean_hash: u64
	ddmin_hash: u64
	steps_ok: u64
	ddmin_count: u32
	ddmin_kind: u32
	ddmin_fail: i32
	_pad: u32
end

export struct AudioSpatialCap
	rng: vt.VaporRng
	listener: spa.Listener3D
	source: spa.Source3D
	result: spa.SpatialResult
	layout_714: spa.SpeakerLayout
	layout_quad: spa.SpeakerLayout
	speakers_714: [12]spa.SpeakerDesc
	speakers_quad: [4]spa.SpeakerDesc
	lpf: spa.OnePoleLpf
	bin: spa.BinauralFoa
	delay_buf: [128]f32
	lpf_buf: [8]u32
	dir_vec: [4]u32
	gains714: [12]u32
	gains_quad: [4]u32
	alias_gains: [12]u32
	alias_quad: [16]u32
	chan_gains_bed: [12]u32
	chan_gains_foa: [4]u32
	foa_buf: [128]u32
	stereo_buf: [64]u32
	bed_out: [384]u32
	foa_out: [128]u32
	pcm_buf: [4096]u32
	simd_peak: u32
	simd_pad: u32
	simd_sumsq: u64
	mcfg_bed: at.MixerConfig
	mcfg_foa: at.MixerConfig
	mixer_bed: at.Mixer
	mixer_foa: at.Mixer
	voices_bed: [1280]u8
	buses_bed: [128]u8
	voices_foa: [1280]u8
	buses_foa: [128]u8
	work_bed: [1536]u32
	work_foa: [512]u32
	pdesc: at.PlayPcmDesc
	fwd_tmp: [4]u32
	up_tmp: [4]u32
	nan_burst: u32
	teleport: u32
	block_resize: u32
	alias_mode: u32
	voice_churn: u32
	bug_mode: u32
	bug_latched: u32
	ticks: u32
	last_chunk: u32
	alias_ready: u32
	_pad0: u32
	bed_h0: u64
	bed_h1: u64
	foa_h0: u64
	steps_ok: u64
	checks_failed: u64
end

region text

function finite32(bits: u32): bool
	return (bits & 0x7F800000) ~= 0x7F800000
end

function finite64(bits: u64): bool
	return (bits & 0x7FF0000000000000) ~= 0x7FF0000000000000
end

function unit32(bits: u32): bool
	if not finite32(bits) then
		return false
	end
	local v = fb.from_f32(bits)
	if fb.cmp_lt(v, 0) then
		return false
	end
	if fb.cmp_gt(v, 0x3FF0000000000000) then
		return false
	end
	return true
end

function chord_valid(c: *AudioSpatialCap, use_alias: bool): i32
	local sum: u64 = 0
	local i: u32 = 0
	while i < 12 do
		local g: u32 = 0
		if use_alias then
			g = c.alias_gains[i]
		else
			g = c.gains714[i]
		end
		if not finite32(g) then
			return 1
		end
		if i == 3 and g ~= 0 then
			return 2
		end
		local gd = fb.from_f32(g)
		sum = fb.add(sum, fb.mul(gd, gd))
		i += 1
	end
	if fb.cmp_lt(sum, 0x3FEFF7CED916872B) then
		return 3
	end
	if fb.cmp_gt(sum, 0x3FF004189374BC6A) then
		return 4
	end
	return 0
end

function rebuild_audio_world(c: *AudioSpatialCap, seed: u64): i32
	vt.rng_derive(&c.rng, seed, vt.DOMAIN_MOVE, AUDIO_CAP_ID as u64)

	c.nan_burst = 0
	c.teleport = 0
	c.block_resize = 0
	c.alias_mode = 0
	c.voice_churn = 0
	c.bug_latched = 0
	c.ticks = 0
	c.last_chunk = 16
	c.alias_ready = 0
	c.bed_h0 = 0
	c.bed_h1 = 0
	c.foa_h0 = 0
	c.steps_ok = 0
	c.checks_failed = 0
	c.simd_peak = 0
	c.simd_sumsq = 0

	for zi in 0 ..< 8 do
		c.lpf_buf[zi] = 0
	end
	for zd in 0 ..< 4 do
		c.dir_vec[zd] = 0
		c.gains_quad[zd] = 0
		c.chan_gains_foa[zd] = 0
		c.fwd_tmp[zd] = 0
		c.up_tmp[zd] = 0
	end
	for zg in 0 ..< 12 do
		c.gains714[zg] = 0
		c.alias_gains[zg] = 0
		c.chan_gains_bed[zg] = 0
	end
	for zq in 0 ..< 16 do
		c.alias_quad[zq] = 0
	end
	for zf in 0 ..< 128 do
		c.foa_buf[zf] = 0
		c.foa_out[zf] = 0
	end
	for zs in 0 ..< 64 do
		c.stereo_buf[zs] = 0
	end
	for zb in 0 ..< 384 do
		c.bed_out[zb] = 0
	end

	// Deterministic finite PCM bed for both mixers
	for pi in 0 ..< 4096 do
		local pr = vt.rng_range(&c.rng, 6)
		if pr == 0 then
			c.pcm_buf[pi] = 0x3E800000 // +0.25
		elseif pr == 1 then
			c.pcm_buf[pi] = 0xBE800000 // -0.25
		elseif pr == 2 then
			c.pcm_buf[pi] = 0x3E000000 // +0.125
		elseif pr == 3 then
			c.pcm_buf[pi] = 0xBE000000 // -0.125
		elseif pr == 4 then
			c.pcm_buf[pi] = 0x3F000000 // +0.5
		else
			c.pcm_buf[pi] = 0xBF000000 // -0.5
		end
	end

	if spa.listener_init(&c.listener) ~= 0 then return 1 end
	if spa.source_init(&c.source) ~= 0 then return 2 end

	c.listener.doppler_factor = 0x3F800000
	c.listener.speed_of_sound = 0x43AB8000
	c.listener.air_absorb_scale = 0x3F800000

	c.source.pos_x = 0x40800000
	c.source.pos_y = 0x3F800000
	c.source.pos_z = 0xBF800000
	c.source.ref_dist = 0x40000000
	c.source.max_dist = 0x42480000
	c.source.rolloff = 0x3F800000
	c.source.inner_cone_cos = 0xBF800000
	c.source.outer_cone_cos = 0xBF800000
	c.source.outer_cone_gain = 0x3F800000
	c.source.spread = 0x3F000000
	c.source.occlusion = 0x00000000
	c.source.obstruction = 0x00000000
	c.source.exclusion = 0x00000000
	c.source.air_absorption = 0x3D4CCCCD
	c.source.lfe_send = 0x3F000000
	c.source.wet_base = 0x3F000000
	c.source.sleep_radius = 0x447A0000
	c.source.flags = 0

	if spa.layout_init_preset(&c.layout_714, &c.speakers_714[0], 12, 7) ~= 0 then
		return 3
	end
	if spa.layout_init_preset(&c.layout_quad, &c.speakers_quad[0], 4, 2) ~= 0 then
		return 4
	end
	if spa.lpf_init(&c.lpf, 48000, 0x447A0000) ~= 0 then return 5 end

	local qfloats = spa.binaural_query_floats(48000)
	if spa.binaural_init(&c.bin, &c.delay_buf[0], qfloats, 48000) ~= 0 then
		return 6
	end

	c.mcfg_bed.sample_rate = 48000
	c.mcfg_bed.channels = 12
	c.mcfg_bed.voice_cap = 8
	c.mcfg_bed.bus_cap = 2
	c.mcfg_bed.voices = (&c.voices_bed[0]) as u64
	c.mcfg_bed.buses = (&c.buses_bed[0]) as u64
	c.mcfg_bed.work_buf = (&c.work_bed[0]) as u64
	c.mcfg_bed.work_floats = 1536
	if mx.init(&c.mixer_bed, &c.mcfg_bed) ~= 0 then return 7 end
	if mx.bus_configure(&c.mixer_bed, 1, 0, 0x3F800000) ~= 0 then return 8 end
	if mx.set_master_flags(&c.mixer_bed, 0, 0) ~= 0 then return 9 end

	c.mcfg_foa.sample_rate = 48000
	c.mcfg_foa.channels = 4
	c.mcfg_foa.voice_cap = 8
	c.mcfg_foa.bus_cap = 2
	c.mcfg_foa.voices = (&c.voices_foa[0]) as u64
	c.mcfg_foa.buses = (&c.buses_foa[0]) as u64
	c.mcfg_foa.work_buf = (&c.work_foa[0]) as u64
	c.mcfg_foa.work_floats = 512
	if mx.init(&c.mixer_foa, &c.mcfg_foa) ~= 0 then return 10 end
	if mx.bus_configure(&c.mixer_foa, 1, 0, 0x3F800000) ~= 0 then return 11 end
	if mx.set_master_flags(&c.mixer_foa, 0, 0) ~= 0 then return 12 end

	c.pdesc.data = (&c.pcm_buf[0]) as u64
	c.pdesc.frames = 4096
	c.pdesc.sample_rate = 48000
	c.pdesc.channels = 1
	c.pdesc.format = 5 // at.SampleFormat.F32
	c.pdesc.bus_id = 0
	c.pdesc.gain_f32 = 0x3F000000
	c.pdesc.pan_f32 = 0
	c.pdesc.pitch_f32 = 0x3F800000
	c.pdesc.loop_count = 0
	c.pdesc.loop_start = 0
	c.pdesc.loop_end = 0
	c.pdesc.resampler = 0

	return 0
end

export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AudioSpatialCap
	local mv = mv_raw as *const vt.VaporMove
	if mv.kind == MOVE_NAN_INF_BURST then
		c.nan_burst = 1
		if c.bug_mode ~= 0 then
			c.bug_latched = 1
		end
	elseif mv.kind == MOVE_TELEPORT_GIMBAL then
		c.teleport = 1
	elseif mv.kind == MOVE_BLOCK_RESIZE then
		c.block_resize = 1
	elseif mv.kind == MOVE_ALIAS_INPLACE then
		c.alias_mode = 1
	elseif mv.kind == MOVE_VOICE_CHURN then
		c.voice_churn = 1
	end
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AudioSpatialCap
	local tick = c.ticks

	// ---- Geometry / gimbal teleport / source motion ----
	if c.teleport ~= 0 then
		if (tick & 1) == 0 then
			c.fwd_tmp[0] = 0
			c.fwd_tmp[1] = 0x3F800000
			c.fwd_tmp[2] = 0
			c.up_tmp[0] = 0
			c.up_tmp[1] = 0
			c.up_tmp[2] = 0x3F800000
		else
			c.fwd_tmp[0] = 0
			c.fwd_tmp[1] = 0x3F800000
			c.fwd_tmp[2] = 0
			c.up_tmp[0] = 0
			c.up_tmp[1] = 0x3F800000
			c.up_tmp[2] = 0
		end
		if spa.listener_set_basis(&c.listener, (&c.fwd_tmp[0]) as *const f32, (&c.up_tmp[0]) as *const f32) ~= 0 then
			return 20
		end
		if (tick & 1) == 0 then
			c.source.pos_x = 0
			c.source.pos_y = 0
			c.source.pos_z = 0
		else
			c.source.pos_x = 0x5368D4A5 // +1e12f
			c.source.pos_y = 0
			c.source.pos_z = 0xD368D4A5 // -1e12f
		end
		if (tick & 2) == 0 then
			c.source.vel_x = 0xC3C80000 // -400.0f
		else
			c.source.vel_x = 0x457A0000 // +4000.0f
		end
		c.source.vel_y = 0
		c.source.vel_z = 0
	else
		local rr = vt.rng_range(&c.rng, 4) as u32
		c.source.pos_x = 0x40800000 | (rr << 19)
		c.source.pos_y = 0x3F800000
		c.source.pos_z = 0xBF800000
		if (tick & 1) == 0 then
			c.source.vel_x = 0xC2C80000
		else
			c.source.vel_x = 0x42C80000
		end
		c.source.vel_y = 0
		c.source.vel_z = 0
	end

	if c.nan_burst ~= 0 then
		local sel = tick % 4
		if sel == 0 then
			c.source.pos_x = 0x7FC00000 // NaN
			c.source.vel_y = 0x7F800000 // +Inf
			c.source.dir_z = 0xFF800000 // -Inf
		elseif sel == 1 then
			c.source.pos_y = 0x7FC00000
			c.source.pos_z = 0x7F800000
			c.listener.pos_x = 0xFF800000
		elseif sel == 2 then
			c.listener.vel_x = 0x7FC00000
			c.source.occlusion = 0x7F800000
			c.source.lfe_send = 0xFF800000
		else
			c.source.ref_dist = 0x7FC00000
			c.source.max_dist = 0x7F800000
			c.listener.speed_of_sound = 0x7FC00000
		end
	end

	local model = tick % 4
	if spa.compute(&c.listener, &c.source, model, &c.result) ~= 0 then
		return 21
	end

	c.dir_vec[0] = c.result.dir_x
	c.dir_vec[1] = c.result.dir_y
	c.dir_vec[2] = c.result.dir_z
	c.dir_vec[3] = 0
	local spread_bits: u32 = c.source.spread

	if c.nan_burst ~= 0 then
		local ssel = tick % 3
		if ssel == 0 then
			c.dir_vec[0] = 0x7FC00000
			c.dir_vec[1] = 0x7F800000
			c.dir_vec[2] = 0xFF800000
			spread_bits = 0x7FC00000
		elseif ssel == 1 then
			c.dir_vec[0] = 0x7F800000
			c.dir_vec[1] = 0x00000000
			c.dir_vec[2] = 0x7FC00000
			spread_bits = 0x7F800000
		else
			c.dir_vec[0] = 0xFF800000
			c.dir_vec[1] = 0x7FC00000
			c.dir_vec[2] = 0x3F800000
			spread_bits = 0xFF800000
		end
	end

	if spa.vbap_gains(&c.layout_714, (&c.dir_vec[0]) as *const f32, spread_bits, (&c.gains714[0]) as *f32) ~= 0 then
		return 22
	end
	if spa.foa_encode_gains((&c.dir_vec[0]) as *const f32, spread_bits, (&c.gains_quad[0]) as *f32) ~= 0 then
		return 23
	end

	// ---- Aliased in-place VBAP + QUAD FOA decode ----
	if c.alias_mode ~= 0 then
		for ai0 in 0 ..< 12 do
			c.alias_gains[ai0] = 0
		end
		c.alias_gains[0] = c.dir_vec[0]
		c.alias_gains[1] = c.dir_vec[1]
		c.alias_gains[2] = c.dir_vec[2]
		if spa.vbap_gains(&c.layout_714, (&c.alias_gains[0]) as *const f32, spread_bits, (&c.alias_gains[0]) as *f32) ~= 0 then
			return 24
		end
		c.alias_quad[0] = 0x3F800000
		c.alias_quad[1] = 0x3F000000
		c.alias_quad[2] = 0x00000000
		c.alias_quad[3] = 0xBF000000
		c.alias_quad[4] = 0x3F400000
		c.alias_quad[5] = 0xBE800000
		c.alias_quad[6] = 0x3E800000
		c.alias_quad[7] = 0x3F000000
		if c.nan_burst ~= 0 then
			c.alias_quad[0] = 0x7FC00000
			c.alias_quad[1] = 0x7F800000
			c.alias_quad[2] = 0xFF800000
			c.alias_quad[3] = 0x7FC00000
		end
		if spa.foa_decode_layout_f32((&c.alias_quad[0]) as *const f32, (&c.alias_quad[0]) as *f32, 2, &c.layout_quad) ~= 0 then
			return 25
		end
		c.alias_ready = 1
	end

	// ---- Chunk size rotation ----
	local chunk: u32 = 16
	if c.block_resize ~= 0 then
		local ci = tick % 5
		if ci == 0 then
			chunk = 1
		elseif ci == 1 then
			chunk = 3
		elseif ci == 2 then
			chunk = 7
		elseif ci == 3 then
			chunk = 16
		else
			chunk = 32
		end
	end
	c.last_chunk = chunk

	// ---- Voice churn ----
	if c.voice_churn ~= 0 then
		local cact = tick % 5
		if cact == 0 then
			if c.bed_h1 ~= 0 then
				if mx.voice_is_active(&c.mixer_bed, c.bed_h1) ~= 0 then
					mx.voice_stop(&c.mixer_bed, c.bed_h1, 0)
				end
				c.bed_h1 = 0
			end
			local qh = mx.find_quietest_voice(&c.mixer_bed)
			if qh ~= 0 then
				mx.voice_set_priority(&c.mixer_bed, qh, (tick & 15) + 1)
			end
		elseif cact == 1 then
			if c.bed_h1 ~= 0 then
				mx.voice_stop(&c.mixer_bed, c.bed_h1, 8)
				c.bed_h1 = 0
			end
		elseif cact == 2 then
			local qh2 = mx.find_quietest_voice(&c.mixer_bed)
			if qh2 ~= 0 then
				mx.voice_set_priority(&c.mixer_bed, qh2, 1)
				mx.voice_stop(&c.mixer_bed, qh2, 0)
				if qh2 == c.bed_h0 then
					c.bed_h0 = 0
				end
				if qh2 == c.bed_h1 then
					c.bed_h1 = 0
				end
			end
		elseif cact == 3 then
			if c.bed_h0 ~= 0 then
				mx.voice_set_gain(&c.mixer_bed, c.bed_h0, 0x3E800000, 4)
				mx.voice_set_priority(&c.mixer_bed, c.bed_h0, 4)
			end
		else
			if c.bed_h1 ~= 0 then
				mx.voice_stop(&c.mixer_bed, c.bed_h1, 4)
				c.bed_h1 = 0
			end
		end
	end

	// ---- Keep live voices on the 12ch bed and 4ch FOA mixers ----
	if c.bed_h0 == 0 or mx.voice_is_active(&c.mixer_bed, c.bed_h0) == 0 then
		c.pdesc.bus_id = 0
		c.pdesc.gain_f32 = 0x3F000000
		c.pdesc.pitch_f32 = 0x3F800000
		c.bed_h0 = mx.play_pcm(&c.mixer_bed, &c.pdesc)
	end
	if c.bed_h1 == 0 or mx.voice_is_active(&c.mixer_bed, c.bed_h1) == 0 then
		c.pdesc.bus_id = 1
		c.pdesc.gain_f32 = 0x3E800000
		c.pdesc.pitch_f32 = 0x3F800000
		c.bed_h1 = mx.play_pcm(&c.mixer_bed, &c.pdesc)
	end
	if c.foa_h0 == 0 or mx.voice_is_active(&c.mixer_foa, c.foa_h0) == 0 then
		c.pdesc.bus_id = 0
		c.pdesc.gain_f32 = 0x3F000000
		c.pdesc.pitch_f32 = 0x3F800000
		c.foa_h0 = mx.play_pcm(&c.mixer_foa, &c.pdesc)
	end

	if c.block_resize ~= 0 then
		local dly = tick % 7
		if c.bed_h0 ~= 0 then
			mx.voice_set_start_delay(&c.mixer_bed, c.bed_h0, dly)
		end
		if c.bed_h1 ~= 0 then
			mx.voice_set_start_delay(&c.mixer_bed, c.bed_h1, dly + 1)
		end
		if c.foa_h0 ~= 0 then
			mx.voice_set_start_delay(&c.mixer_foa, c.foa_h0, dly)
		end
	end

	// ---- Channel gain routing (+ NaN/Inf chan_gains injection on burst) ----
	for gi in 0 ..< 12 do
		c.chan_gains_bed[gi] = c.gains714[gi]
	end
	for gj in 0 ..< 4 do
		c.chan_gains_foa[gj] = c.gains_quad[gj]
	end
	if c.nan_burst ~= 0 then
		c.chan_gains_bed[0] = 0x7FC00000
		c.chan_gains_bed[1] = 0x7F800000
		c.chan_gains_bed[2] = 0xFF800000
		c.chan_gains_foa[0] = 0x7FC00000
		c.chan_gains_foa[1] = 0x7F800000
		c.chan_gains_foa[2] = 0xFF800000
		if mx.set_master_gain(&c.mixer_bed, 0x7FC00000) == 0 then
			return 26
		end
		if mx.set_master_gain(&c.mixer_foa, 0x7F800000) == 0 then
			return 27
		end
		if mx.voice_set_pitch(&c.mixer_bed, c.bed_h0, 0xFF800000) == 0 then
			return 28
		end
	end
	if c.bed_h0 ~= 0 then
		mx.voice_set_channel_gains(&c.mixer_bed, c.bed_h0, (&c.chan_gains_bed[0]) as *const f32, 0)
	end
	if c.bed_h1 ~= 0 then
		mx.voice_set_channel_gains(&c.mixer_bed, c.bed_h1, (&c.chan_gains_bed[0]) as *const f32, 0)
	end
	if c.foa_h0 ~= 0 then
		mx.voice_set_channel_gains(&c.mixer_foa, c.foa_h0, (&c.chan_gains_foa[0]) as *const f32, 0)
	end

	// ---- Render 12ch bed mixer + 4ch FOA mixer ----
	local lr: isize = mx.render_f32(&c.mixer_bed, (&c.bed_out[0]) as *f32, chunk)
	if lr ~= (chunk as isize) then
		return 29
	end
	local fr: isize = mx.render_f32(&c.mixer_foa, (&c.foa_out[0]) as *f32, chunk)
	if fr ~= (chunk as isize) then
		return 30
	end

	// ---- FOA bus -> binaural renderer with NaN/Inf frame injection ----
	local nf = chunk * 4
	local fi: u32 = 0
	while fi < nf do
		c.foa_buf[fi] = c.foa_out[fi]
		fi += 1
	end
	if c.nan_burst ~= 0 then
		c.foa_buf[0] = 0x7FC00000
		c.foa_buf[1] = 0x7F800000
		c.foa_buf[2] = 0xFF800000
		c.foa_buf[3] = 0x7FC00000
	end
	if spa.binaural_process_foa_f32(&c.bin, (&c.foa_buf[0]) as *const f32, (&c.stereo_buf[0]) as *f32, chunk) ~= 0 then
		return 31
	end

	// ---- LPF with NaN/+Inf/-Inf + finite recovery samples ----
	c.lpf_buf[0] = 0x3F000000
	c.lpf_buf[1] = 0xBE800000
	c.lpf_buf[2] = 0x3F400000
	local rr2 = vt.rng_range(&c.rng, 4) as u32
	c.lpf_buf[3] = 0x3F800000 | (rr2 << 18)
	c.lpf_buf[4] = 0x3F800000
	c.lpf_buf[5] = 0x3F800000
	if c.nan_burst ~= 0 then
		c.lpf_buf[0] = 0x7FC00000
		c.lpf_buf[1] = 0x7F800000
		c.lpf_buf[2] = 0xFF800000
	end
	local cutoff: u32 = c.result.lpf_cutoff_hz
	if c.nan_burst ~= 0 then
		if (tick & 1) == 0 then
			cutoff = 0x7FC00000
		else
			cutoff = 0x7F800000
		end
	end
	if spa.lpf_set_cutoff(&c.lpf, cutoff) ~= 0 then
		return 32
	end
	if spa.lpf_process_f32(&c.lpf, (&c.lpf_buf[0]) as *f32, 6) ~= 0 then
		return 33
	end

	// ---- SIMD tail: peak / sum-of-squares over final stereo output ----
	asimd.peak_sumsq_f32((&c.stereo_buf[0]) as *const f32, (chunk * 2) as usize, &c.simd_peak, &c.simd_sumsq)

	// Synthetic unguarded NaN state latch fault injection for ddmin proof
	if c.bug_mode ~= 0 and c.bug_latched ~= 0 then
		c.lpf.z1_f32 = 0x7FC00000
	end

	c.ticks += 1
	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AudioSpatialCap

	if not finite32(c.lpf.z1_f32) then
		c.checks_failed += 1
		return INV_LPF_NONFINITE
	end

	if not finite32(c.bin.z_shadow_l) or not finite32(c.bin.z_shadow_r) or not finite32(c.bin.z_rear) or not finite32(c.bin.z_down) then
		c.checks_failed += 1
		return INV_BIN_NONFINITE
	end

	if not finite32(c.result.dir_x) or not finite32(c.result.dir_y) or not finite32(c.result.dir_z) or not finite32(c.result.distance) or not finite32(c.result.dry_gain) or not finite32(c.result.wet_gain) or not finite32(c.result.lfe_gain) or not finite32(c.result.doppler_pitch) or not finite32(c.result.lpf_cutoff_hz) or not finite32(c.result.azimuth_rad) or not finite32(c.result.elevation_rad) then
		c.checks_failed += 1
		return INV_SPATIAL_BAD
	end

	if not unit32(c.result.dry_gain) or not unit32(c.result.wet_gain) or not unit32(c.result.lfe_gain) then
		c.checks_failed += 1
		return INV_SPATIAL_BAD
	end

	local dop = fb.from_f32(c.result.doppler_pitch)
	if fb.cmp_lt(dop, 0x3FD0000000000000) or fb.cmp_gt(dop, 0x4010000000000000) then
		c.checks_failed += 1
		return INV_SPATIAL_BAD
	end
	local cut = fb.from_f32(c.result.lpf_cutoff_hz)
	if fb.cmp_lt(cut, 0x4069000000000000) or fb.cmp_gt(cut, 0x40D3880000000000) then
		c.checks_failed += 1
		return INV_SPATIAL_BAD
	end

	if chord_valid(c, false) ~= 0 then
		c.checks_failed += 1
		return INV_VBAP_BAD
	end
	if c.alias_ready ~= 0 then
		if chord_valid(c, true) ~= 0 then
			c.checks_failed += 1
			return INV_VBAP_BAD
		end
		local aq: u32 = 0
		while aq < 8 do
			if not finite32(c.alias_quad[aq]) then
				c.checks_failed += 1
				return INV_OUTPUT_NONFINITE
			end
			aq += 1
		end
	end

	local li: u32 = 0
	while li < 8 do
		if not finite32(c.lpf_buf[li]) then
			c.checks_failed += 1
			return INV_OUTPUT_NONFINITE
		end
		li += 1
	end

	local chunk = c.last_chunk
	if chunk == 0 or chunk > 32 then
		c.checks_failed += 1
		return INV_OUTPUT_NONFINITE
	end

	local bi: u32 = 0
	while bi < chunk * 12 do
		if not finite32(c.bed_out[bi]) then
			c.checks_failed += 1
			return INV_OUTPUT_NONFINITE
		end
		bi += 1
	end
	local fi2: u32 = 0
	while fi2 < chunk * 4 do
		if not finite32(c.foa_out[fi2]) then
			c.checks_failed += 1
			return INV_OUTPUT_NONFINITE
		end
		fi2 += 1
	end
	local si: u32 = 0
	while si < chunk * 2 do
		if not finite32(c.stereo_buf[si]) then
			c.checks_failed += 1
			return INV_OUTPUT_NONFINITE
		end
		si += 1
	end

	if not finite32(c.simd_peak) then
		c.checks_failed += 1
		return INV_OUTPUT_NONFINITE
	end
	if not finite64(c.simd_sumsq) then
		c.checks_failed += 1
		return INV_OUTPUT_NONFINITE
	end

	c.steps_ok += 1
	return 0
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AudioSpatialCap
	local h: u64 = 0x415544494F534E50
	h = vt.hash_mix_u64(h, c.ticks as u64)
	h = vt.hash_mix_u64(h, (c.lpf.z1_f32 as u64) | ((c.lpf.alpha_f32 as u64) << 32))
	h = vt.hash_mix_u64(h, (c.bin.z_shadow_l as u64) | ((c.bin.z_shadow_r as u64) << 32))
	h = vt.hash_mix_u64(h, (c.bin.z_rear as u64) | ((c.bin.z_down as u64) << 32))
	h = vt.hash_mix_u64(h, (c.bin.write_pos as u64) | ((c.last_chunk as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.dry_gain as u64) | ((c.result.wet_gain as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.lfe_gain as u64) | ((c.result.doppler_pitch as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.lpf_cutoff_hz as u64) | ((c.result.distance as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.dir_x as u64) | ((c.result.dir_y as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.dir_z as u64) | ((c.result.azimuth_rad as u64) << 32))
	h = vt.hash_mix_u64(h, (c.result.elevation_rad as u64) | ((c.result.audible as u64) << 32))
	for i in 0 ..< 12 do
		h = vt.hash_mix_u64(h, c.gains714[i] as u64)
	end
	for j in 0 ..< 4 do
		h = vt.hash_mix_u64(h, c.gains_quad[j] as u64)
	end
	local chunk = c.last_chunk
	local s_i: u32 = 0
	while s_i < chunk * 2 do
		h = vt.hash_mix_u64(h, c.stereo_buf[s_i] as u64)
		s_i += 1
	end
	local b_i: u32 = 0
	while b_i < chunk * 12 do
		h = vt.hash_mix_u64(h, c.bed_out[b_i] as u64)
		b_i += 1
	end
	local f_i: u32 = 0
	while f_i < chunk * 4 do
		h = vt.hash_mix_u64(h, c.foa_out[f_i] as u64)
		f_i += 1
	end
	h = vt.hash_mix_u64(h, c.mixer_bed.total_rendered)
	h = vt.hash_mix_u64(h, c.mixer_foa.total_rendered)
	h = vt.hash_mix_u64(h, c.bed_h0)
	h = vt.hash_mix_u64(h, c.bed_h1)
	h = vt.hash_mix_u64(h, c.foa_h0)
	return h
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local eng = eng_raw as *const veng.VaporEngine
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *AudioSpatialCap
	return rebuild_audio_world(c, eng.seed)
end

export function run_audio_vapor(arena: *u8, cb: *const AudioCbTable, out: *AudioSummary): i32
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local ac = (&arena[40960]) as *AudioSpatialCap
	ac.bug_mode = 0

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id = AUDIO_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = ac as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then return 1 end

	// Episode 1: 3 seeds × 32 ticks clean adversarial storm
	local moves: [15]vt.VaporMove
	for mi in 0 ..< 15 do
		moves[mi] = { ..0 }
		moves[mi].cap_id = AUDIO_CAP_ID
		moves[mi].target_node = vt.NODE_ALL
		moves[mi].at_step = (mi as u32) * 2 + 1
		moves[mi].order_idx = mi as u32
		local mk = mi % 5
		if mk == 0 then
			moves[mi].kind = MOVE_NAN_INF_BURST
		elseif mk == 1 then
			moves[mi].kind = MOVE_TELEPORT_GIMBAL
		elseif mk == 2 then
			moves[mi].kind = MOVE_BLOCK_RESIZE
		elseif mk == 3 then
			moves[mi].kind = MOVE_ALIAS_INPLACE
		else
			moves[mi].kind = MOVE_VOICE_CHURN
		end
	end

	local combined: u64 = 0x5641504F52415544 // "VAPORAUD"
	local total_ok: u64 = 0
	for si in 0 ..< 3 do
		local seed: u64 = 0x51A7E000 + ((si as u64) * 0x9E3779B9)
		local res: vt.VaporResult
		local rc = veng.engine_run_steps(eng, seed, 32, &moves[0], 15, &res)
		if rc ~= 0 then return 10 end
		if res.passed == 0 or res.fail_kind ~= vt.FAIL_NONE then return 11 end
		if res.steps_run ~= 32 then return 12 end
		if ac.ticks ~= 32 or ac.steps_ok ~= 32 then return 13 end
		if ac.nan_burst == 0 or ac.teleport == 0 or ac.block_resize == 0 or ac.alias_mode == 0 or ac.voice_churn == 0 then
			return 14
		end
		if ac.alias_ready == 0 then return 15 end
		combined = vt.hash_mix_u64(combined, res.trace_hash)
		combined = vt.hash_mix_u64(combined, ((res.moves_applied as u64) << 32) | (res.steps_run as u64))
		total_ok += ac.steps_ok
	end

	// Episode 2: bug_mode=1 synthetic unguarded NaN latch -> fail + Zeller ddmin to 1 move
	ac.bug_mode = 1
	local bug_moves: [10]vt.VaporMove
	for bi in 0 ..< 10 do
		bug_moves[bi] = { ..0 }
		bug_moves[bi].cap_id = AUDIO_CAP_ID
		bug_moves[bi].target_node = vt.NODE_ALL
		bug_moves[bi].at_step = (bi as u32) + 1
		bug_moves[bi].order_idx = bi as u32
	end
	bug_moves[0].kind = MOVE_VOICE_CHURN
	bug_moves[1].kind = MOVE_ALIAS_INPLACE
	bug_moves[2].kind = MOVE_TELEPORT_GIMBAL
	bug_moves[3].kind = MOVE_BLOCK_RESIZE
	bug_moves[4].kind = MOVE_NAN_INF_BURST
	bug_moves[5].kind = MOVE_VOICE_CHURN
	bug_moves[6].kind = MOVE_ALIAS_INPLACE
	bug_moves[7].kind = MOVE_TELEPORT_GIMBAL
	bug_moves[8].kind = MOVE_BLOCK_RESIZE
	bug_moves[9].kind = MOVE_VOICE_CHURN

	local bug_seed: u64 = 0xB006A001
	local res_fail: vt.VaporResult
	local rc2 = veng.engine_run_steps(eng, bug_seed, 12, &bug_moves[0], 10, &res_fail)
	if rc2 ~= 0 then return 20 end
	if res_fail.passed ~= 0 then return 21 end
	if res_fail.fail_kind ~= vt.FAIL_INVARIANT then return 22 end
	if res_fail.fail_cap_id ~= AUDIO_CAP_ID then return 23 end
	if res_fail.fail_inv_code ~= INV_LPF_NONFINITE then return 24 end

	local out_moves: [10]vt.VaporMove
	local scratch_moves: [10]vt.VaporMove
	local plan: vscn.VaporShrinkPlan = {
		in_moves = &bug_moves[0],
		out_moves = &out_moves[0],
		scratch_moves = &scratch_moves[0],
		in_count = 10,
		out_count = 0,
		max_iters = 64,
		_pad = 0
	}
	local res_shr: vt.VaporResult
	local rc3 = vscn.scenario_shrink(eng, bug_seed, 12, &plan, &res_shr)
	if rc3 ~= 0 then return 25 end
	if plan.out_count ~= 1 then return 26 end
	if out_moves[0].kind ~= MOVE_NAN_INF_BURST then return 27 end
	if out_moves[0].at_step ~= 5 then return 28 end
	if res_shr.fail_kind ~= vt.FAIL_INVARIANT then return 29 end
	if res_shr.fail_inv_code ~= INV_LPF_NONFINITE then return 30 end

	out.clean_hash = combined
	out.ddmin_hash = res_shr.trace_hash
	out.steps_ok = total_ok
	out.ddmin_count = plan.out_count
	out.ddmin_kind = out_moves[0].kind
	out.ddmin_fail = res_shr.fail_inv_code
	out._pad = 0
	return 0
end

end
EOF

	"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" "$TMP/audio_spatial_vapor.hydro" -o "$TMP/audio_spatial_vapor.asm"

	cat > "$TMP/audio_spatial_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa
import "std/audio/mixer.hydro" as mx
import "std/audio/pcm.hydro" as pcm
import "std/audio/simd.hydro" as asimd
import "vapor/lib.asm" as vapor
import "$TMP/audio_spatial_vapor.asm" as vmod

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, t0 @ abi.t0
		frame save abi.lr, abi.s0, locals(cb: vmod.AudioCbTable, sum: vmod.AudioSummary, buf: u8[32]), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, vmod.cap_apply_move
			mem64[a1 + vmod.AudioCbTable.apply_move_fn] = t0
			addr.near @t0, vmod.cap_step
			mem64[a1 + vmod.AudioCbTable.step_fn] = t0
			addr.near @t0, vmod.cap_check_inv
			mem64[a1 + vmod.AudioCbTable.check_inv_fn] = t0
			addr.near @t0, vmod.cap_snap_hash
			mem64[a1 + vmod.AudioCbTable.snap_hash_fn] = t0
			addr.near @t0, vmod.cap_reset
			mem64[a1 + vmod.AudioCbTable.reset_fn] = t0

			addr.near @a0, g_vapor_arena
			addr_stack @a2, frame.sum
			invoke vmod.run_audio_vapor
			code := r0
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end

			a0 = osio.STDOUT_FD
			addr.near @a1, s_h
			a2 = 17
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[stack + frame.sum + vmod.AudioSummary.clean_hash]
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_ok
			a2 = 10
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[stack + frame.sum + vmod.AudioSummary.steps_ok]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dc
			a2 = 11
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem32[stack + frame.sum + vmod.AudioSummary.ddmin_count]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dk
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem32[stack + frame.sum + vmod.AudioSummary.ddmin_kind]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_df
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem32[stack + frame.sum + vmod.AudioSummary.ddmin_fail]
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dh
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 = mem64[stack + frame.sum + vmod.AudioSummary.ddmin_hash]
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
emit fb.text
emit spa.rodata
emit spa.text
emit mx.text
emit pcm.text
emit asimd.text
emit vapor.rodata
emit vapor.text
emit vmod.text

s_h:  byte "AUDIO_VAPOR_HASH="
s_ok: byte " STEPS_OK="
s_dc: byte " DDMIN_CNT="
s_dk: byte " DDMIN_KIND="
s_df: byte " DDMIN_FAIL="
s_dh: byte " DDMIN_HASH="
s_nl: byte 10
text_end:
align 4096
g_vapor_arena:
bss_end = g_vapor_arena + 262144
EOF

	"$KY" build -I "$VAPOR_DIR" --target sysv_x64 "$TMP/audio_spatial_vapor_host.asm" -o "$TMP/audio_vapor_x64"
	"$KY" build -I "$VAPOR_DIR" --target aapcs64  "$TMP/audio_spatial_vapor_host.asm" -o "$TMP/audio_vapor_a64"
	chmod +x "$TMP/audio_vapor_x64" "$TMP/audio_vapor_a64"

	V_X64_1="$(run_x64 "$TMP/audio_vapor_x64")"
	V_X64_2="$(run_x64 "$TMP/audio_vapor_x64")"
	echo "  VAPOR x86-64 run1: $V_X64_1"
	echo "  VAPOR x86-64 run2: $V_X64_2"
	if [ "$V_X64_1" != "$V_X64_2" ]; then
		fail "VAPOR audio x86-64 trace hash not deterministic across two runs"
	fi
	if ! grep -Fq "DDMIN_CNT=1" <<< "$V_X64_1" || ! grep -Fq "DDMIN_KIND=201" <<< "$V_X64_1" || ! grep -Fq "DDMIN_FAIL=901" <<< "$V_X64_1" || ! grep -Fq "STEPS_OK=96" <<< "$V_X64_1"; then
		fail "VAPOR audio x86-64 ddmin/step proof mismatch: $V_X64_1"
	fi
	if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
		V_A64_1="$(run_a64 "$TMP/audio_vapor_a64")"
		V_A64_2="$(run_a64 "$TMP/audio_vapor_a64")"
		echo "  VAPOR aarch64 run1: $V_A64_1"
		echo "  VAPOR aarch64 run2: $V_A64_2"
		if [ "$V_A64_1" != "$V_A64_2" ]; then
			fail "VAPOR audio AArch64 trace hash not deterministic across two runs"
		fi
		if [ "$V_X64_1" != "$V_A64_1" ]; then
			fail "VAPOR audio trace hashes mismatch between sysv_x64 and aapcs64"
		fi
		echo "PASS: VAPOR Audio Spatial adversarial storm (3 seeds x 32 ticks) + Zeller ddmin (10 -> 1 MOVE_NAN_INF_BURST) bit-identical across sysv_x64 & aapcs64!"
	else
		echo "PASS: VAPOR Audio Spatial adversarial storm + Zeller ddmin proven on sysv_x64 (QEMU aarch64 not present)."
	fi
else
	echo "SKIP: $VAPOR_DIR/vapor/lib.asm not present (standalone Sapphire CI); running Part 2."
fi

echo "=== 2. Defogger Binary-Level Provenance & Kscript IIR Filter-State Assertions (ptrace, sysv_x64 ELF64) ==="
if [ -x "$DEFOGGER" ]; then
	cat > "$TMP/audio_kscript.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa
import "std/math/f64_bits.hydro" as fb

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			// 1) LPF: [NaN, +Inf, -Inf, 1.0, 1.0, 1.0] then finite [1.0, 1.0]
			addr.near @a0, g_lpf
			a1 = 48000
			movi @a2, 0x447A0000
			invoke spa.lpf_init
			if r0 ~= at.Status.OK then
				a0 = 11
				invoke osproc.exit
			end
			addr.near @t0, g_lpf_buf
			movi @t1, 0x7FC00000
			mem32[t0 + 0] = t1:32
			movi @t1, 0x7F800000
			mem32[t0 + 4] = t1:32
			movi @t1, 0xFF800000
			mem32[t0 + 8] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + 12] = t1:32
			mem32[t0 + 16] = t1:32
			mem32[t0 + 20] = t1:32
			addr.near @a0, g_lpf
			addr.near @a1, g_lpf_buf
			a2 = 6
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 12
				invoke osproc.exit
			end
			addr.near @t0, g_lpf_buf
			movi @t1, 0x3F800000
			mem32[t0 + 0] = t1:32
			mem32[t0 + 4] = t1:32
			addr.near @a0, g_lpf
			addr.near @a1, g_lpf_buf
			a2 = 2
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 13
				invoke osproc.exit
			end

			// 2) Binaural FOA: NaN/+Inf/-Inf/NaN frame then finite hard-left impulse
			a0 = 48000
			invoke spa.binaural_query_floats
			if r0 ~= 70 then
				a0 = 14
				invoke osproc.exit
			end
			addr.near @a0, g_bin
			addr.near @a1, g_delay_buf
			a2 = 70
			a3 = 48000
			invoke spa.binaural_init
			if r0 ~= at.Status.OK then
				a0 = 15
				invoke osproc.exit
			end
			addr.near @t0, g_foa_buf
			movi @t1, 0x7FC00000
			mem32[t0 + 0] = t1:32
			movi @t1, 0x7F800000
			mem32[t0 + 4] = t1:32
			movi @t1, 0xFF800000
			mem32[t0 + 8] = t1:32
			movi @t1, 0x7FC00000
			mem32[t0 + 12] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + 16] = t1:32 // W = 1
			mem32[t0 + 20] = t1:32 // Y = 1 (hard left)
			t1 = 0
			mem32[t0 + 24] = t1:32 // Z = 0
			mem32[t0 + 28] = t1:32 // X = 0
			mem32[t0 + 32] = t1:32
			mem32[t0 + 36] = t1:32
			mem32[t0 + 40] = t1:32
			mem32[t0 + 44] = t1:32
			mem32[t0 + 48] = t1:32
			mem32[t0 + 52] = t1:32
			mem32[t0 + 56] = t1:32
			mem32[t0 + 60] = t1:32
			addr.near @a0, g_bin
			addr.near @a1, g_foa_buf
			addr.near @a2, g_out
			a3 = 4
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 16
				invoke osproc.exit
			end

			// Known pointer registers at audit_checkpoint (sysv: rdi, rsi, rdx, rcx)
			addr.near @a0, g_lpf
			addr.near @a1, g_bin
			addr.near @a2, g_out
			addr.near @a3, g_lpf_buf
			invoke audit_checkpoint
		end
		ret
	end

audit_checkpoint:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 0
		invoke osproc.exit
		ret
	end

emit osproc.text
emit fb.text
emit spa.rodata
emit spa.text

text_end:
region bss_data, nobits, align=0x1000
g_lpf:      reserve spa.OnePoleLpf
g_bin:      reserve spa.BinauralFoa
g_delay_buf: reserve u8[512]
g_lpf_buf:  reserve u8[64]
g_foa_buf:  reserve u8[128]
g_out:      reserve u8[128]
bss_end:
end
emit bss_data
EOF

	"$KY" build --target sysv_x64 --defogger "$TMP/audio_kscript.defogger" --map "$TMP/audio_kscript.map" "$TMP/audio_kscript.asm" -o "$TMP/audio_kscript"
	chmod +x "$TMP/audio_kscript"

	AUDIT_ADDR="$(awk '$2 == "audio_kscript.audit_checkpoint" { print $1; exit } $2 == "audit_checkpoint" { print $1; exit }' "$TMP/audio_kscript.map")"
	if [ -z "$AUDIT_ADDR" ]; then
		fail "audit_checkpoint symbol missing from $TMP/audio_kscript.map"
	fi

	cat > "$TMP/check_iir.ks" <<EOF
# Kscript live binary-level IIR filter-state assertions (spatial.asm under ptrace)
: finite32 ( x -- bool ) { 0x7F800000 & 0x7F800000 != }

# Breakpoint at audit_checkpoint (resolved from --map: $AUDIT_ADDR)
break $AUDIT_ADDR
continue

# LPF: z1_f32 strictly finite and strictly non-zero after NaN/Inf + finite recovery
assert { sym("g_lpf") 4 + mem32 finite32 } "g_lpf.z1_f32 strictly finite"
assert { sym("g_lpf") 4 + mem32 0 != } "g_lpf.z1_f32 strictly non-zero"

# BinauralFoa committed IIR states: z_shadow_l=36, z_shadow_r=40, z_rear=44, z_down=48
assert { sym("g_bin") 36 + mem32 finite32 } "g_bin.z_shadow_l strictly finite"
assert { sym("g_bin") 40 + mem32 finite32 } "g_bin.z_shadow_r strictly finite"
assert { sym("g_bin") 44 + mem32 finite32 } "g_bin.z_rear strictly finite"
assert { sym("g_bin") 48 + mem32 finite32 } "g_bin.z_down strictly finite"

# LPF processed output samples (second call [1.0, 1.0]) strictly finite
assert { sym("g_lpf_buf") 0 + mem32 finite32 } "g_lpf_buf[0] strictly finite"
assert { sym("g_lpf_buf") 4 + mem32 finite32 } "g_lpf_buf[1] strictly finite"

# Final stereo output (4 frames x 2ch = 8 floats) strictly finite, hard-left recovered non-zero
assert { sym("g_out") 0 + mem32 finite32 } "g_out[0] strictly finite"
assert { sym("g_out") 4 + mem32 finite32 } "g_out[1] strictly finite"
assert { sym("g_out") 8 + mem32 finite32 } "g_out[2] strictly finite"
assert { sym("g_out") 12 + mem32 finite32 } "g_out[3] strictly finite"
assert { sym("g_out") 16 + mem32 finite32 } "g_out[4] strictly finite"
assert { sym("g_out") 20 + mem32 finite32 } "g_out[5] strictly finite"
assert { sym("g_out") 24 + mem32 finite32 } "g_out[6] strictly finite"
assert { sym("g_out") 28 + mem32 finite32 } "g_out[7] strictly finite"
assert { sym("g_out") 8 + mem32 0 != } "hard-left impulse L channel recovered finite non-zero"
EOF

	# Defogger selects Kscript by ".ks" suffix; the requested .kscript entry point sources it.
	cat > "$TMP/check_iir.kscript" <<EOF
# Entry script: executes the Kscript IIR-state assertions
source $TMP/check_iir.ks
EOF

	set +e
	OUT_KS="$("$DEFOGGER" -g "$TMP/audio_kscript.defogger" -m "$TMP/audio_kscript.map" -x "$TMP/check_iir.kscript" -- "$TMP/audio_kscript" 2>&1)"
	RC_KS=$?
	set -e
	echo "$OUT_KS" | sed 's/^/  /'
	if [ "$RC_KS" -ne 0 ]; then
		fail "Defogger Kscript exited with code $RC_KS"
	fi
	if ! grep -Fq "kscript ok (assertions passed: 17)" <<< "$OUT_KS"; then
		fail "Defogger Kscript assertion summary mismatch"
	fi
	if grep -Fq "ASSERT FAIL" <<< "$OUT_KS" || grep -Fq "INCONCLUSIVE" <<< "$OUT_KS"; then
		fail "Defogger reported an assertion failure/inconclusive"
	fi

	# Direct standalone run must also exit cleanly with code 0
	if ! "$TMP/audio_kscript"; then
		fail "audio_kscript exited non-zero"
	fi

	# Verify binary-level provenance from the --defogger sidecar maps emitted machine code to spatial.asm
	set +e
	OUT_PROV="$("$DEFOGGER" -g "$TMP/audio_kscript.defogger" -m "$TMP/audio_kscript.map" \
		-e "run $TMP/audio_kscript" \
		-e "break lpf_process_f32" \
		-e "c" \
		-e "where" \
		-e "kill" 2>&1)"
	RC_PROV=$?
	set -e
	if [ "$RC_PROV" -ne 0 ]; then
		fail "Defogger provenance check exited with code $RC_PROV"
	fi
	if ! grep -Eq "spatial\.(hydro|asm):" <<< "$OUT_PROV"; then
		echo "$OUT_PROV" >&2
		fail "Defogger sidecar provenance did not resolve lpf_process_f32 to spatial.asm"
	fi
	echo "PASS: Defogger Kscript IIR-state assertions (17/17) + --defogger sidecar binary provenance verified under ptrace!"
else
	echo "SKIP: $DEFOGGER not present/executable."
fi

echo "ALL MILESTONE H3 AUDIO SPATIAL VAPOR + DEFOGGER TESTS PASSED!"
