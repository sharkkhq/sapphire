// std/audio/spatial.asm — Layer 1: Freestanding 3D Spatial Audio, VBAP, FOA Ambisonics & Binaural Renderer
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm, std/math/f64_bits.asm (0 bytes on import, zero OS imports, zero globals).
// Regions: rodata (align=16), text (align=16) (callers emitting spatial.text must emit spatial.rodata & fb.text).
// ABI:
//   All public routines take <= 4 GP arguments (abi.arg0..arg3).
//   Float arguments/fields are IEEE-754 f32 bit patterns in GP registers / structs.
//   Control-rate 3D math delegates to std/math/f64_bits.asm for bit-identical x86-64/AArch64 results.
//   Pin-safe: never touches abi.s5, r15, x28, or x18.
//   Zero artificial caps on speaker count, sample rate, or render block size.

module_version 1, 0, 0

import "types.asm" as at
import "std/math/f64_bits.asm" as fb

// ============================================================================
// Constants & Enums
// ============================================================================

enum SpeakerPreset
	MONO = 0
	STEREO = 1
	QUAD = 2
	SURROUND_5_1 = 3
	SURROUND_7_1 = 4
	ATMOS_5_1_2 = 5
	ATMOS_5_1_4 = 6
	ATMOS_7_1_4 = 7
end

enum SpeakerFlags
	NONE = 0
	LFE = 1
	HEIGHT = 2
end

enum SourceFlags
	NONE = 0
	SLEEPING = 1
end

// ---- IEEE-754 f64 Constants ----
_F64_ZERO      = 0x0000000000000000
_F64_DENORM    = 0x3AF357C299A88EA7 // ~1e-24
_F64_1E_9      = 0x3E112E0BE826D695
_F64_000065    = 0x3F454C985F06F694 // 0.00065 s (650 us Woodworth max ITD)
_F64_010       = 0x3FB999999999999A
_F64_025       = 0x3FD0000000000000
_F64_050       = 0x3FE0000000000000
_F64_07071     = 0x3FE6A09E667F3BCD // 1 / sqrt(2)
_F64_075       = 0x3FE8000000000000
_F64_080       = 0x3FE999999999999A
_F64_0999      = 0x3FEFF7CED916872B
_F64_ONE       = 0x3FF0000000000000
_F64_NEG_ONE   = 0xBFF0000000000000
_F64_1_10      = 0x3FF199999999999A // 1.10 (wake hysteresis)
_F64_1_20      = 0x3FF3333333333333 // 1.20 (sleep hysteresis)
_F64_PI_HALF   = 0x3FF921FB54442D18 // pi / 2
_F64_TWO       = 0x4000000000000000
_F64_PI        = 0x400921FB54442D18 // pi
_F64_FOUR      = 0x4010000000000000
_F64_TAU       = 0x401921FB54442D18 // 2 * pi
_F64_200       = 0x4069000000000000
_F64_343       = 0x4075700000000000 // speed of sound (m/s)
_F64_1800      = 0x409C200000000000 // head-shadow LPF (Hz)
_F64_4500      = 0x40B1940000000000 // rear-pinna LPF (Hz)
_F64_6000      = 0x40B7700000000000 // below-elevation LPF (Hz)
_F64_20000     = 0x40D3880000000000 // max cutoff (Hz)
_F64_NEG_TAU   = 0xC01921FB54442D18

// ---- IEEE-754 f32 Constants ----
_F32_ZERO      = 0x00000000
_F32_025       = 0x3E800000
_F32_035       = 0x3EB33333
_F32_050       = 0x3F000000
_F32_075       = 0x3F400000
_F32_085       = 0x3F59999A
_F32_ONE       = 0x3F800000
_F32_NEG_ONE   = 0xBF800000
_F32_100       = 0x42C80000
_F32_343       = 0x43AB8000
_F32_20000     = 0x469C4000
_F32_ABS_MASK  = 0x7FFFFFFF
_F32_MAX_BITS  = 0x7F7FFFFF
_F32_INF_BITS  = 0x7F800000

// ============================================================================
// Caller-Owned Structs (layout=c, Static Size & Offset Proofs)
// ============================================================================

struct SpeakerDesc, layout=c
	x:     u32
	y:     u32
	z:     u32
	flags: u32
end

assert SpeakerDesc.SIZE == 16
assert SpeakerDesc.ALIGN == 4
assert SpeakerDesc.x == 0
assert SpeakerDesc.y == 4
assert SpeakerDesc.z == 8
assert SpeakerDesc.flags == 12

struct SpeakerLayout, layout=c
	speakers: ptr
	count:    u32
	preset:   u32
end

assert SpeakerLayout.SIZE == 16
assert SpeakerLayout.ALIGN == 8
assert SpeakerLayout.speakers == 0
assert SpeakerLayout.count == 8
assert SpeakerLayout.preset == 12

struct Listener3D, layout=c
	pos_x:            u32
	pos_y:            u32
	pos_z:            u32
	vel_x:            u32
	vel_y:            u32
	vel_z:            u32
	fwd_x:            u32
	fwd_y:            u32
	fwd_z:            u32
	up_x:             u32
	up_y:             u32
	up_z:             u32
	right_x:          u32
	right_y:          u32
	right_z:          u32
	speed_of_sound:   u32
	doppler_factor:   u32
	air_absorb_scale: u32
end

assert Listener3D.SIZE == 72
assert Listener3D.ALIGN == 4
assert Listener3D.pos_x == 0
assert Listener3D.vel_x == 12
assert Listener3D.fwd_x == 24
assert Listener3D.up_x == 36
assert Listener3D.right_x == 48
assert Listener3D.speed_of_sound == 60
assert Listener3D.doppler_factor == 64
assert Listener3D.air_absorb_scale == 68

struct Source3D, layout=c
	pos_x:           u32
	pos_y:           u32
	pos_z:           u32
	vel_x:           u32
	vel_y:           u32
	vel_z:           u32
	dir_x:           u32
	dir_y:           u32
	dir_z:           u32
	ref_dist:        u32
	max_dist:        u32
	rolloff:         u32
	inner_cone_cos:  u32
	outer_cone_cos:  u32
	outer_cone_gain: u32
	spread:          u32
	occlusion:       u32
	obstruction:     u32
	exclusion:       u32
	air_absorption:  u32
	lfe_send:        u32
	wet_base:        u32
	sleep_radius:    u32
	flags:           u32
end

assert Source3D.SIZE == 96
assert Source3D.ALIGN == 4
assert Source3D.pos_x == 0
assert Source3D.vel_x == 12
assert Source3D.dir_x == 24
assert Source3D.ref_dist == 36
assert Source3D.inner_cone_cos == 48
assert Source3D.spread == 60
assert Source3D.occlusion == 64
assert Source3D.lfe_send == 80
assert Source3D.flags == 92

struct SpatialResult, layout=c
	dir_x:         u32
	dir_y:         u32
	dir_z:         u32
	distance:      u32
	dry_gain:      u32
	wet_gain:      u32
	lfe_gain:      u32
	doppler_pitch: u32
	lpf_cutoff_hz: u32
	azimuth_rad:   u32
	elevation_rad: u32
	audible:       u32
end

assert SpatialResult.SIZE == 48
assert SpatialResult.ALIGN == 4
assert SpatialResult.dir_x == 0
assert SpatialResult.distance == 12
assert SpatialResult.dry_gain == 16
assert SpatialResult.wet_gain == 20
assert SpatialResult.lfe_gain == 24
assert SpatialResult.doppler_pitch == 28
assert SpatialResult.lpf_cutoff_hz == 32
assert SpatialResult.azimuth_rad == 36
assert SpatialResult.elevation_rad == 40
assert SpatialResult.audible == 44

struct OnePoleLpf, layout=c
	alpha_f32:   u32
	z1_f32:      u32
	sample_rate: u32
	_pad:        u32
end

assert OnePoleLpf.SIZE == 16
assert OnePoleLpf.ALIGN == 4
assert OnePoleLpf.alpha_f32 == 0
assert OnePoleLpf.z1_f32 == 4
assert OnePoleLpf.sample_rate == 8

struct BinauralFoa, layout=c
	delay_buf:       ptr
	delay_cap:       u32
	itd_samples:     u32
	write_pos:       u32
	sample_rate:     u32
	shadow_alpha:    u32
	rear_alpha:      u32
	down_alpha:      u32
	z_shadow_l:      u32
	z_shadow_r:      u32
	z_rear:          u32
	z_down:          u32
	_pad:            u32
end

assert BinauralFoa.SIZE == 56
assert BinauralFoa.ALIGN == 8
assert BinauralFoa.delay_buf == 0
assert BinauralFoa.delay_cap == 8
assert BinauralFoa.itd_samples == 12
assert BinauralFoa.write_pos == 16
assert BinauralFoa.sample_rate == 20
assert BinauralFoa.shadow_alpha == 24
assert BinauralFoa.rear_alpha == 28
assert BinauralFoa.down_alpha == 32
assert BinauralFoa.z_shadow_l == 36
assert BinauralFoa.z_shadow_r == 40
assert BinauralFoa.z_rear == 44
assert BinauralFoa.z_down == 48

// ============================================================================
// Internal Contracts
// ============================================================================

contract _sanitize_f32_to_f64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

contract _one_pole_alpha
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 128
	stack_net 0
end

contract _ring_vbap_pass
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Public Contracts (15 functions, all <= 4 GP args, Hydro FFI)
// ============================================================================

// hydro: function listener_init(lst: *Listener3D): i32
contract listener_init
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function listener_set_basis(lst: *Listener3D, fwd_xyz: *const f32, up_xyz: *const f32): i32
contract listener_set_basis
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 288
	stack_net 0
end

// hydro: function source_init(src: *Source3D): i32
contract source_init
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function layout_init_preset(layout: *SpeakerLayout, speakers_buf: *SpeakerDesc, cap: u32, preset: u32): i32
contract layout_init_preset
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function compute(lst: *const Listener3D, src: *Source3D, model: u32, out: *SpatialResult): i32
contract compute
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function vbap_gains(layout: *const SpeakerLayout, dir_xyz: *const f32, spread_bits: u32, out_gains: *f32): i32
contract vbap_gains
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function foa_encode_gains(dir_xyz: *const f32, spread_bits: u32, out_wxyz: *f32): i32
contract foa_encode_gains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function foa_rotate_f32(buf_wxyz: *f32, frames: u32, mat3_xyz: *const f32): i32
contract foa_rotate_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function foa_decode_layout_f32(src_wxyz: *const f32, dst_out: *f32, frames: u32, layout: *const SpeakerLayout): i32
contract foa_decode_layout_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function lpf_init(lpf: *OnePoleLpf, sample_rate: u32, cutoff_hz_bits: u32): i32
contract lpf_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function lpf_set_cutoff(lpf: *OnePoleLpf, cutoff_hz_bits: u32): i32
contract lpf_set_cutoff
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// hydro: function lpf_process_f32(lpf: *OnePoleLpf, buf: *f32, samples: u32): i32
contract lpf_process_f32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function binaural_query_floats(sample_rate: u32): u32
contract binaural_query_floats
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function binaural_init(bin: *BinauralFoa, delay_buf: *f32, delay_floats: u32, sample_rate: u32): i32
contract binaural_init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 224
	stack_net 0
end

// hydro: function binaural_process_foa_f32(bin: *BinauralFoa, src_wxyz: *const f32, dst_stereo: *f32, frames: u32): i32
contract binaural_process_foa_f32
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Read-Only Speaker Layout Preset Tables
// ============================================================================
// Speaker coordinates are unit vectors in listener space (+X right, +Y up, +Z front).
// Hex values are exact IEEE-754 f32 bit patterns:
//   0.0 = 0x00000000,  1.0 = 0x3F800000, -1.0 = 0xBF800000
//   0.5 = 0x3F000000, -0.5 = 0xBF000000
//   cos(30)=0.8660254 = 0x3F5DB3D7, -cos(30) = 0xBF5DB3D7
//   sin(45)=0.7071068 = 0x3F3504F3, -sin(45) = 0xBF3504F3
//   sin(110)=0.9396926 = 0x3F708FB2, -sin(110) = 0xBF708FB2
//   cos(110)=-0.3420201 = 0xBEAF1D44
//   cos(45)*sin(30)=0.3535534 = 0x3EB504F3, -0.3535534 = 0xBEB504F3
//   cos(45)*cos(30)=0.6123725 = 0x3F1CC471
//   cos(45)*sin(45)=0.5000000 = 0x3F000000, -0.5000000 = 0xBF000000

region rodata, align=16

_preset_counts:
	dword 1, 2, 4, 6, 8, 8, 10, 12

	// Each speaker entry is 4 dwords: (x, y, z, flags)
_preset_mono:
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)

_preset_stereo:
	dword 0xBF800000, 0x00000000, 0x00000000, 0 // FL (-90 deg for full equal-power stereo)
	dword 0x3F800000, 0x00000000, 0x00000000, 0 // FR (+90 deg)

_preset_quad:
	dword 0xBF3504F3, 0x00000000, 0x3F3504F3, 0 // FL (-45 deg)
	dword 0x3F3504F3, 0x00000000, 0x3F3504F3, 0 // FR (+45 deg)
	dword 0xBF3504F3, 0x00000000, 0xBF3504F3, 0 // BL (-135 deg)
	dword 0x3F3504F3, 0x00000000, 0xBF3504F3, 0 // BR (+135 deg)

_preset_5_1:
	dword 0xBF000000, 0x00000000, 0x3F5DB3D7, 0 // FL (-30 deg)
	dword 0x3F000000, 0x00000000, 0x3F5DB3D7, 0 // FR (+30 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 1 // LFE
	dword 0xBF708FB2, 0x00000000, 0xBEAF1D44, 0 // BL (-110 deg)
	dword 0x3F708FB2, 0x00000000, 0xBEAF1D44, 0 // BR (+110 deg)

_preset_7_1:
	dword 0xBF000000, 0x00000000, 0x3F5DB3D7, 0 // FL (-30 deg)
	dword 0x3F000000, 0x00000000, 0x3F5DB3D7, 0 // FR (+30 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 1 // LFE
	dword 0xBF000000, 0x00000000, 0xBF5DB3D7, 0 // BL (-150 deg)
	dword 0x3F000000, 0x00000000, 0xBF5DB3D7, 0 // BR (+150 deg)
	dword 0xBF800000, 0x00000000, 0x00000000, 0 // SL (-90 deg)
	dword 0x3F800000, 0x00000000, 0x00000000, 0 // SR (+90 deg)

_preset_5_1_2:
	dword 0xBF000000, 0x00000000, 0x3F5DB3D7, 0 // FL (-30 deg)
	dword 0x3F000000, 0x00000000, 0x3F5DB3D7, 0 // FR (+30 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 1 // LFE
	dword 0xBF708FB2, 0x00000000, 0xBEAF1D44, 0 // BL (-110 deg)
	dword 0x3F708FB2, 0x00000000, 0xBEAF1D44, 0 // BR (+110 deg)
	dword 0xBEB504F3, 0x3F3504F3, 0x3F1CC471, 2 // TFL (-30 deg, +45 deg el)
	dword 0x3EB504F3, 0x3F3504F3, 0x3F1CC471, 2 // TFR (+30 deg, +45 deg el)

_preset_5_1_4:
	dword 0xBF000000, 0x00000000, 0x3F5DB3D7, 0 // FL (-30 deg)
	dword 0x3F000000, 0x00000000, 0x3F5DB3D7, 0 // FR (+30 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 1 // LFE
	dword 0xBF708FB2, 0x00000000, 0xBEAF1D44, 0 // BL (-110 deg)
	dword 0x3F708FB2, 0x00000000, 0xBEAF1D44, 0 // BR (+110 deg)
	dword 0xBF000000, 0x3F3504F3, 0x3F000000, 2 // TFL (-45 deg, +45 deg el)
	dword 0x3F000000, 0x3F3504F3, 0x3F000000, 2 // TFR (+45 deg, +45 deg el)
	dword 0xBF000000, 0x3F3504F3, 0xBF000000, 2 // TBL (-135 deg, +45 deg el)
	dword 0x3F000000, 0x3F3504F3, 0xBF000000, 2 // TBR (+135 deg, +45 deg el)

_preset_7_1_4:
	dword 0xBF000000, 0x00000000, 0x3F5DB3D7, 0 // FL (-30 deg)
	dword 0x3F000000, 0x00000000, 0x3F5DB3D7, 0 // FR (+30 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 0 // FC (0 deg)
	dword 0x00000000, 0x00000000, 0x3F800000, 1 // LFE
	dword 0xBF000000, 0x00000000, 0xBF5DB3D7, 0 // BL (-150 deg)
	dword 0x3F000000, 0x00000000, 0xBF5DB3D7, 0 // BR (+150 deg)
	dword 0xBF800000, 0x00000000, 0x00000000, 0 // SL (-90 deg)
	dword 0x3F800000, 0x00000000, 0x00000000, 0 // SR (+90 deg)
	dword 0xBF000000, 0x3F3504F3, 0x3F000000, 2 // TFL (-45 deg, +45 deg el)
	dword 0x3F000000, 0x3F3504F3, 0x3F000000, 2 // TFR (+45 deg, +45 deg el)
	dword 0xBF000000, 0x3F3504F3, 0xBF000000, 2 // TBL (-135 deg, +45 deg el)
	dword 0x3F000000, 0x3F3504F3, 0xBF000000, 2 // TBR (+135 deg, +45 deg el)

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// ---- Internal Helpers ----

// Convert f32 bits -> finite f64 bits (NaN/Inf -> 0.0)
align 16
_sanitize_f32_to_f64:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0:32 = a0:32
			t0 &= _F32_ABS_MASK
			movi @t1, _F32_INF_BITS
			if t0 >=u t1 then
				r0 = 0
			else
				invoke fb.from_f32
			end
		end
		ret
	end

// Compute 1-pole LPF alpha = 1 - exp(-2*pi*clamp(fc, 1, 0.49*sr)/sr) as f32 bits
// arg0 = fc (f64 bits), arg1 = sr (u32)
align 16
_one_pole_alpha:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_fc @ abi.s0, sv_sr @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_fc = a0
			a0:32 = a1:32
			invoke fb.from_u64
			sv_sr = r0
			// hi = sr * 0.49 -> use 0.49 via 0.5 - 0.01? 0.45 is even safer (0x3FDCCCCCCCCCCCCD)
			a0 = sv_sr
			movi @a1, 0x3FDCCCCCCCCCCCCD
			invoke fb.mul
			a2 = r0
			a0 = sv_fc
			movi @a1, _F64_ONE
			invoke fb.clamp
			a0 := r0
			movi @a1, _F64_NEG_TAU
			invoke fb.mul
			a0 := r0
			a1 = sv_sr
			invoke fb.div
			a0 := r0
			invoke fb.exp
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.sub
			a0 := r0
			invoke fb.to_f32
		end
		ret
	end

// Pairwise angular VBAP pass over one ring of speakers (either horizontal or height).
// arg0 = layout (*const SpeakerLayout)
// arg1 = want_height (0 = horizontal non-LFE, 1 = height non-LFE)
// arg2 = src_az (f64 bits in [-pi, +pi])
// arg3 = out_gains (*f32)
// Note: multiplies resulting pairwise gains into out_gains[i] = g_i (normalized so sum g_i^2 = 1 on this ring).
// Returns number of matching speakers found on this ring.
align 16
_ring_vbap_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_lay @ abi.s0, sv_out @ abi.s1, sv_idx @ abi.s2, sv_cnt @ abi.s3, sv_found @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(want_h: u64, src_az: u64, best_ccw_d: u64, best_cw_d: u64, best_ccw_i: u64, best_cw_i: u64, spk_az: u64, diff: u64, span: u64, t_val: u64), align 16
			sv_lay = a0
			mem64[stack + frame.want_h] = a1
			mem64[stack + frame.src_az] = a2
			sv_out = a3
			sv_cnt = mem32[sv_lay + SpeakerLayout.count]
			sv_found = 0
			movi @t0, _F64_TAU
			// Start best distances slightly above 2*pi (10.0 = 0x4024000000000000)
			movi @t0, 0x4024000000000000
			mem64[stack + frame.best_ccw_d] = t0
			mem64[stack + frame.best_cw_d] = t0
			t0 = -1
			mem64[stack + frame.best_ccw_i] = t0
			mem64[stack + frame.best_cw_i] = t0

			sv_idx = 0
			while sv_idx <u sv_cnt do
				t0 = sv_idx
				t0 <<= 4
				t1 = mem64[sv_lay + SpeakerLayout.speakers]
				t0 += t1
				t1 = mem32[t0 + SpeakerDesc.flags]
				a0 = t1
				a0 &= SpeakerFlags.LFE
				if a0 == 0 then
					a1 = t1
					a1 &= SpeakerFlags.HEIGHT
					a2 = mem64[stack + frame.want_h]
					a3 = 0
					if a2 == 0 then
						if a1 == 0 then
							a3 = 1
						end
					else
						if a1 ~= 0 then
							a3 = 1
						end
					end
					if a3 ~= 0 then
						sv_found += 1
						// spk_az = atan2(spk.x, spk.z)
						a0 = mem32[t0 + SpeakerDesc.x]
						invoke _sanitize_f32_to_f64
						mem64[stack + frame.spk_az] = r0
						t0 = sv_idx
						t0 <<= 4
						t1 = mem64[sv_lay + SpeakerLayout.speakers]
						t0 += t1
						a0 = mem32[t0 + SpeakerDesc.z]
						invoke _sanitize_f32_to_f64
						a1 = r0
						a0 = mem64[stack + frame.spk_az]
						invoke fb.atan2
						mem64[stack + frame.spk_az] = r0

						// ccw_d = wrap_0_2pi(spk_az - src_az)
						a0 := r0
						a1 = mem64[stack + frame.src_az]
						invoke fb.sub
						mem64[stack + frame.diff] = r0
						a0 := r0
						a1 = 0
						invoke fb.cmp_lt
						if r0 ~= 0 then
							a0 = mem64[stack + frame.diff]
							movi @a1, _F64_TAU
							invoke fb.add
							mem64[stack + frame.diff] = r0
						end
						// Check if diff < best_ccw_d
						a0 = mem64[stack + frame.diff]
						a1 = mem64[stack + frame.best_ccw_d]
						invoke fb.cmp_lt
						if r0 ~= 0 then
							t0 = mem64[stack + frame.diff]
							mem64[stack + frame.best_ccw_d] = t0
							mem64[stack + frame.best_ccw_i] = sv_idx
						end

						// cw_d = wrap_0_2pi(src_az - spk_az)
						a0 = mem64[stack + frame.src_az]
						a1 = mem64[stack + frame.spk_az]
						invoke fb.sub
						mem64[stack + frame.diff] = r0
						a0 := r0
						a1 = 0
						invoke fb.cmp_lt
						if r0 ~= 0 then
							a0 = mem64[stack + frame.diff]
							movi @a1, _F64_TAU
							invoke fb.add
							mem64[stack + frame.diff] = r0
						end
						a0 = mem64[stack + frame.diff]
						a1 = mem64[stack + frame.best_cw_d]
						invoke fb.cmp_lt
						if r0 ~= 0 then
							t0 = mem64[stack + frame.diff]
							mem64[stack + frame.best_cw_d] = t0
							mem64[stack + frame.best_cw_i] = sv_idx
						end
					end
				end
				sv_idx += 1
			end

			if sv_found == 1 then
				t0 = mem64[stack + frame.best_ccw_i]
				t0 <<= 2
				t0 += sv_out
				movi @t1, _F32_ONE
				mem32[t0] = t1:32
			elseif sv_found >=u 2 then
				t0 = mem64[stack + frame.best_ccw_i]
				t1 = mem64[stack + frame.best_cw_i]
				if t0 == t1 then
					// Exact alignment with speaker t0
					t0 <<= 2
					t0 += sv_out
					movi @t1, _F32_ONE
					mem32[t0] = t1:32
				else
					a0 = mem64[stack + frame.best_cw_d]
					a1 = mem64[stack + frame.best_ccw_d]
					invoke fb.add
					mem64[stack + frame.span] = r0
					a0 := r0
					movi @a1, _F64_1E_9
					invoke fb.cmp_lt
					if r0 ~= 0 then
						t0 = mem64[stack + frame.best_cw_i]
						t0 <<= 2
						t0 += sv_out
						movi @t1, _F32_ONE
						mem32[t0] = t1:32
					else
						// t = best_cw_d / span (0 at cw speaker -> cos(0)=1, 1 at ccw speaker -> sin(pi/2)=1)
						a0 = mem64[stack + frame.best_cw_d]
						a1 = mem64[stack + frame.span]
						invoke fb.div
						a0 := r0
						movi @a1, _F64_PI_HALF
						invoke fb.mul
						mem64[stack + frame.t_val] = r0

						// g_cw = cos(t * pi/2)
						a0 := r0
						invoke fb.cos
						a0 := r0
						invoke fb.to_f32
						t0 = mem64[stack + frame.best_cw_i]
						t0 <<= 2
						t0 += sv_out
						mem32[t0] = r0:32

						// g_ccw = sin(t * pi/2)
						a0 = mem64[stack + frame.t_val]
						invoke fb.sin
						a0 := r0
						invoke fb.to_f32
						t0 = mem64[stack + frame.best_ccw_i]
						t0 <<= 2
						t0 += sv_out
						mem32[t0] = r0:32
					end
				end
			end

			r0 := sv_found
		end
		ret
	end

// ============================================================================
// 1. Listener & Source Initializers
// ============================================================================

align 16
listener_init:
	do
		let lst @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if lst == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = 0
		mem32[lst + Listener3D.pos_x] = t0:32
		mem32[lst + Listener3D.pos_y] = t0:32
		mem32[lst + Listener3D.pos_z] = t0:32
		mem32[lst + Listener3D.vel_x] = t0:32
		mem32[lst + Listener3D.vel_y] = t0:32
		mem32[lst + Listener3D.vel_z] = t0:32
		mem32[lst + Listener3D.fwd_x] = t0:32
		mem32[lst + Listener3D.fwd_y] = t0:32
		movi @t1, _F32_NEG_ONE
		mem32[lst + Listener3D.fwd_z] = t1:32
		mem32[lst + Listener3D.up_x] = t0:32
		movi @t1, _F32_ONE
		mem32[lst + Listener3D.up_y] = t1:32
		mem32[lst + Listener3D.up_z] = t0:32
		mem32[lst + Listener3D.right_x] = t1:32
		mem32[lst + Listener3D.right_y] = t0:32
		mem32[lst + Listener3D.right_z] = t0:32
		movi @t1, _F32_343
		mem32[lst + Listener3D.speed_of_sound] = t1:32
		movi @t1, _F32_ONE
		mem32[lst + Listener3D.doppler_factor] = t1:32
		mem32[lst + Listener3D.air_absorb_scale] = t1:32
		r0 = at.Status.OK
		ret
	end

// listener_set_basis(lst, fwd_xyz, up_xyz) -> Status
// Builds orthonormal right-handed basis (right, up, fwd) with zero pitch/roll gimbal lock.
align 16
listener_set_basis:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_lst @ abi.s0, sv_fwd @ abi.s1, sv_up @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(fx: u64, fy: u64, fz: u64, ux: u64, uy: u64, uz: u64, rx: u64, ry: u64, rz: u64, len: u64, tmp: u64), align 16
			sv_lst = a0
			sv_fwd = a1
			sv_up = a2
			if sv_lst == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_fwd == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_up == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Load and normalize fwd
			a0 = mem32[sv_fwd + 0]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.fx] = r0
			a0 = mem32[sv_fwd + 4]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.fy] = r0
			a0 = mem32[sv_fwd + 8]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.fz] = r0

			a0 = mem64[stack + frame.fx]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.fy]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.fz]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			mem64[stack + frame.len] = r0

			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				// Degenerate fwd -> default (0, 0, -1)
				a0 = 0
				mem64[stack + frame.fx] = a0
				mem64[stack + frame.fy] = a0
				movi @a0, _F64_NEG_ONE
				mem64[stack + frame.fz] = a0
			else
				a0 = mem64[stack + frame.fx]
				a1 = mem64[stack + frame.len]
				invoke fb.div
				mem64[stack + frame.fx] = r0
				a0 = mem64[stack + frame.fy]
				a1 = mem64[stack + frame.len]
				invoke fb.div
				mem64[stack + frame.fy] = r0
				a0 = mem64[stack + frame.fz]
				a1 = mem64[stack + frame.len]
				invoke fb.div
				mem64[stack + frame.fz] = r0
			end

			// Load up
			a0 = mem32[sv_up + 0]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.ux] = r0
			a0 = mem32[sv_up + 4]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.uy] = r0
			a0 = mem32[sv_up + 8]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.uz] = r0

			// right = cross(fwd, up) = (fy*uz - fz*uy, fz*ux - fx*uz, fx*uy - fy*ux)
			a0 = mem64[stack + frame.fy]
			a1 = mem64[stack + frame.uz]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.fz]
			a1 = mem64[stack + frame.uy]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.rx] = r0

			a0 = mem64[stack + frame.fz]
			a1 = mem64[stack + frame.ux]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.fx]
			a1 = mem64[stack + frame.uz]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.ry] = r0

			a0 = mem64[stack + frame.fx]
			a1 = mem64[stack + frame.uy]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.fy]
			a1 = mem64[stack + frame.ux]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.rz] = r0

			// len(right)
			a0 = mem64[stack + frame.rx]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.ry]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.rz]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			mem64[stack + frame.len] = r0

			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				// fwd || up (collinear fallback): choose non-parallel reference axis
				a0 = mem64[stack + frame.fy]
				invoke fb.abs
				a0 := r0
				movi @a1, _F64_0999
				invoke fb.cmp_lt
				if r0 ~= 0 then
					// Use fallback up = (0, 1, 0) -> right = (-fz, 0, fx)
					a0 = mem64[stack + frame.fz]
					invoke fb.neg
					mem64[stack + frame.rx] = r0
					a0 = 0
					mem64[stack + frame.ry] = a0
					a0 = mem64[stack + frame.fx]
					mem64[stack + frame.rz] = a0
				else
					// fwd is nearly +/-Y -> use fallback up = (0, 0, 1) -> right = (fy, -fx, 0)
					a0 = mem64[stack + frame.fy]
					mem64[stack + frame.rx] = a0
					a0 = mem64[stack + frame.fx]
					invoke fb.neg
					mem64[stack + frame.ry] = r0
					a0 = 0
					mem64[stack + frame.rz] = a0
				end
				// Recompute len(right)
				a0 = mem64[stack + frame.rx]
				a1 = a0
				invoke fb.mul
				mem64[stack + frame.len] = r0
				a0 = mem64[stack + frame.ry]
				a1 = a0
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.len]
				invoke fb.add
				mem64[stack + frame.len] = r0
				a0 = mem64[stack + frame.rz]
				a1 = a0
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.len]
				invoke fb.add
				a0 := r0
				invoke fb.sqrt
				mem64[stack + frame.len] = r0
			end

			// Normalize right
			a0 = mem64[stack + frame.rx]
			a1 = mem64[stack + frame.len]
			invoke fb.div
			mem64[stack + frame.rx] = r0
			a0 = mem64[stack + frame.ry]
			a1 = mem64[stack + frame.len]
			invoke fb.div
			mem64[stack + frame.ry] = r0
			a0 = mem64[stack + frame.rz]
			a1 = mem64[stack + frame.len]
			invoke fb.div
			mem64[stack + frame.rz] = r0

			// Orthogonalize up = cross(right, fwd)
			a0 = mem64[stack + frame.ry]
			a1 = mem64[stack + frame.fz]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.rz]
			a1 = mem64[stack + frame.fy]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.ux] = r0

			a0 = mem64[stack + frame.rz]
			a1 = mem64[stack + frame.fx]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.rx]
			a1 = mem64[stack + frame.fz]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.uy] = r0

			a0 = mem64[stack + frame.rx]
			a1 = mem64[stack + frame.fy]
			invoke fb.mul
			mem64[stack + frame.tmp] = r0
			a0 = mem64[stack + frame.ry]
			a1 = mem64[stack + frame.fx]
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.tmp]
			invoke fb.sub
			mem64[stack + frame.uz] = r0

			// Store fwd, up, right as f32
			a0 = mem64[stack + frame.fx]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.fwd_x] = r0:32
			a0 = mem64[stack + frame.fy]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.fwd_y] = r0:32
			a0 = mem64[stack + frame.fz]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.fwd_z] = r0:32

			a0 = mem64[stack + frame.ux]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.up_x] = r0:32
			a0 = mem64[stack + frame.uy]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.up_y] = r0:32
			a0 = mem64[stack + frame.uz]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.up_z] = r0:32

			a0 = mem64[stack + frame.rx]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.right_x] = r0:32
			a0 = mem64[stack + frame.ry]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.right_y] = r0:32
			a0 = mem64[stack + frame.rz]
			invoke fb.to_f32
			mem32[sv_lst + Listener3D.right_z] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
source_init:
	do
		let src @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if src == 0 then
			r0 = at.Status.INVALID
			ret
		end
		t0 = 0
		mem32[src + Source3D.pos_x] = t0:32
		mem32[src + Source3D.pos_y] = t0:32
		mem32[src + Source3D.pos_z] = t0:32
		mem32[src + Source3D.vel_x] = t0:32
		mem32[src + Source3D.vel_y] = t0:32
		mem32[src + Source3D.vel_z] = t0:32
		mem32[src + Source3D.dir_x] = t0:32
		mem32[src + Source3D.dir_y] = t0:32
		movi @t1, _F32_NEG_ONE
		mem32[src + Source3D.dir_z] = t1:32
		movi @t1, _F32_ONE
		mem32[src + Source3D.ref_dist] = t1:32
		movi @t1, _F32_100
		mem32[src + Source3D.max_dist] = t1:32
		movi @t1, _F32_ONE
		mem32[src + Source3D.rolloff] = t1:32
		movi @t1, _F32_NEG_ONE
		mem32[src + Source3D.inner_cone_cos] = t1:32
		mem32[src + Source3D.outer_cone_cos] = t1:32
		movi @t1, _F32_ONE
		mem32[src + Source3D.outer_cone_gain] = t1:32
		mem32[src + Source3D.spread] = t0:32
		mem32[src + Source3D.occlusion] = t0:32
		mem32[src + Source3D.obstruction] = t0:32
		mem32[src + Source3D.exclusion] = t0:32
		mem32[src + Source3D.air_absorption] = t0:32
		mem32[src + Source3D.lfe_send] = t0:32
		movi @t1, _F32_025
		mem32[src + Source3D.wet_base] = t1:32
		mem32[src + Source3D.sleep_radius] = t0:32
		mem32[src + Source3D.flags] = t0:32
		r0 = at.Status.OK
		ret
	end

// ============================================================================
// 2. Speaker Layout Preset Initializer
// ============================================================================

align 16
layout_init_preset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_lay @ abi.s0, sv_buf @ abi.s1, sv_cnt @ abi.s2, sv_pre @ abi.s3
		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_lay = a0
			sv_buf = a1
			sv_cnt:32 = a2:32
			sv_pre:32 = a3:32

			if sv_lay == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_pre >u SpeakerPreset.ATMOS_7_1_4 then
				r0 = at.Status.INVALID
				goto .done
			end

			addr.near @t0, _preset_counts
			t1 = sv_pre
			t1 <<= 2
			t0 += t1
			a0 = mem32[t0]
			if sv_cnt <u a0 then
				r0 = at.Status.BUFFER
				goto .done
			end

			match sv_pre
				when SpeakerPreset.MONO then
					addr.near @t0, _preset_mono
				when SpeakerPreset.STEREO then
					addr.near @t0, _preset_stereo
				when SpeakerPreset.QUAD then
					addr.near @t0, _preset_quad
				when SpeakerPreset.SURROUND_5_1 then
					addr.near @t0, _preset_5_1
				when SpeakerPreset.SURROUND_7_1 then
					addr.near @t0, _preset_7_1
				when SpeakerPreset.ATMOS_5_1_2 then
					addr.near @t0, _preset_5_1_2
				when SpeakerPreset.ATMOS_5_1_4 then
					addr.near @t0, _preset_5_1_4
				when SpeakerPreset.ATMOS_7_1_4 then
					addr.near @t0, _preset_7_1_4
			end

			// Copy a0 SpeakerDesc entries (a0 * 4 dwords)
			a1 = a0
			a1 <<= 2
			a2 = sv_buf
			while a1 ~= 0 do
				t1 = mem32[t0]
				mem32[a2] = t1:32
				t0 += 4
				a2 += 4
				a1 -= 1
			end

			mem64[sv_lay + SpeakerLayout.speakers] = sv_buf
			mem32[sv_lay + SpeakerLayout.count] = a0:32
			mem32[sv_lay + SpeakerLayout.preset] = sv_pre:32
			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 3. Full 3D Spatial Evaluation (Basis, Attenuation, Cone, Doppler, Occlusion, Sleep)
// ============================================================================

align 16
compute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_lst @ abi.s0, sv_src @ abi.s1, sv_mdl @ abi.s2, sv_out @ abi.s3, sv_dist @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dx: u64, dy: u64, dz: u64, ndx: u64, ndy: u64, ndz: u64, lx: u64, ly: u64, lz: u64, ref_d: u64, max_d: u64, roll: u64, dist_g: u64, cone_g: u64, occ: u64, obs: u64, excl: u64, tmp: u64, dop: u64, fc: u64), align 16
			sv_lst = a0
			sv_src = a1
			sv_mdl:32 = a2:32
			sv_out = a3

			if sv_lst == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_src == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_out == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_mdl >u at.AttenuationModel.EXPONENTIAL then
				r0 = at.Status.INVALID
				goto .done
			end

			// 1. Relative vector d = src.pos - lst.pos
			a0 = mem32[sv_src + Source3D.pos_x]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dx] = r0
			a0 = mem32[sv_lst + Listener3D.pos_x]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dx]
			invoke fb.sub
			mem64[stack + frame.dx] = r0

			a0 = mem32[sv_src + Source3D.pos_y]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dy] = r0
			a0 = mem32[sv_lst + Listener3D.pos_y]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dy]
			invoke fb.sub
			mem64[stack + frame.dy] = r0

			a0 = mem32[sv_src + Source3D.pos_z]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dz] = r0
			a0 = mem32[sv_lst + Listener3D.pos_z]
			invoke _sanitize_f32_to_f64
			a1 = r0
			a0 = mem64[stack + frame.dz]
			invoke fb.sub
			mem64[stack + frame.dz] = r0

			// dist = sqrt(dx^2 + dy^2 + dz^2)
			a0 = mem64[stack + frame.dx]
			a1 = a0
			invoke fb.mul
			sv_dist = r0
			a0 = mem64[stack + frame.dy]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = sv_dist
			invoke fb.add
			sv_dist = r0
			a0 = mem64[stack + frame.dz]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = sv_dist
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			sv_dist = r0

			// 2. Unit world direction (ndx, ndy, ndz) & listener-space (lx, ly, lz)
			a0 = sv_dist
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				a0 = 0
				mem64[stack + frame.ndx] = a0
				mem64[stack + frame.ndy] = a0
				mem64[stack + frame.ndz] = a0
				mem64[stack + frame.lx] = a0
				mem64[stack + frame.ly] = a0
				movi @a0, _F64_ONE
				mem64[stack + frame.lz] = a0
			else
				a0 = mem64[stack + frame.dx]
				a1 = sv_dist
				invoke fb.div
				mem64[stack + frame.ndx] = r0
				a0 = mem64[stack + frame.dy]
				a1 = sv_dist
				invoke fb.div
				mem64[stack + frame.ndy] = r0
				a0 = mem64[stack + frame.dz]
				a1 = sv_dist
				invoke fb.div
				mem64[stack + frame.ndz] = r0

				// lx = dot(nd, lst.right)
				a0 = mem32[sv_lst + Listener3D.right_x]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndx]
				invoke fb.mul
				mem64[stack + frame.lx] = r0
				a0 = mem32[sv_lst + Listener3D.right_y]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndy]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.lx]
				invoke fb.add
				mem64[stack + frame.lx] = r0
				a0 = mem32[sv_lst + Listener3D.right_z]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndz]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.lx]
				invoke fb.add
				mem64[stack + frame.lx] = r0

				// ly = dot(nd, lst.up)
				a0 = mem32[sv_lst + Listener3D.up_x]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndx]
				invoke fb.mul
				mem64[stack + frame.ly] = r0
				a0 = mem32[sv_lst + Listener3D.up_y]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndy]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.ly]
				invoke fb.add
				mem64[stack + frame.ly] = r0
				a0 = mem32[sv_lst + Listener3D.up_z]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndz]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.ly]
				invoke fb.add
				mem64[stack + frame.ly] = r0

				// lz = dot(nd, lst.fwd)
				a0 = mem32[sv_lst + Listener3D.fwd_x]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndx]
				invoke fb.mul
				mem64[stack + frame.lz] = r0
				a0 = mem32[sv_lst + Listener3D.fwd_y]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndy]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.lz]
				invoke fb.add
				mem64[stack + frame.lz] = r0
				a0 = mem32[sv_lst + Listener3D.fwd_z]
				invoke _sanitize_f32_to_f64
				a0 := r0
				a1 = mem64[stack + frame.ndz]
				invoke fb.mul
				a0 := r0
				a1 = mem64[stack + frame.lz]
				invoke fb.add
				mem64[stack + frame.lz] = r0
			end

			// 3. Distance attenuation
			a0 = mem32[sv_src + Source3D.ref_dist]
			invoke _sanitize_f32_to_f64
			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.max
			mem64[stack + frame.ref_d] = r0

			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.add
			mem64[stack + frame.max_d] = r0
			a0 = mem32[sv_src + Source3D.max_dist]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = mem64[stack + frame.max_d]
			invoke fb.max
			mem64[stack + frame.max_d] = r0

			a0 = mem32[sv_src + Source3D.rolloff]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			invoke fb.max
			mem64[stack + frame.roll] = r0

			// clamp_d in tmp
			a0 = sv_dist
			a1 = mem64[stack + frame.ref_d]
			a2 = mem64[stack + frame.max_d]
			invoke fb.clamp
			mem64[stack + frame.tmp] = r0

			match sv_mdl
				when at.AttenuationModel.NONE then
					movi @a0, _F64_ONE
					mem64[stack + frame.dist_g] = a0
				when at.AttenuationModel.INVERSE then
					// ref / (ref + roll * (clamp_d - ref))
					a0 = mem64[stack + frame.tmp]
					a1 = mem64[stack + frame.ref_d]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.roll]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.ref_d]
					invoke fb.add
					a1 = r0
					a0 = mem64[stack + frame.ref_d]
					invoke fb.div
					mem64[stack + frame.dist_g] = r0
				when at.AttenuationModel.LINEAR then
					// 1 - roll * (clamp_d - ref) / (max_d - ref)
					a0 = mem64[stack + frame.tmp]
					a1 = mem64[stack + frame.ref_d]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.roll]
					invoke fb.mul
					mem64[stack + frame.dist_g] = r0
					a0 = mem64[stack + frame.max_d]
					a1 = mem64[stack + frame.ref_d]
					invoke fb.sub
					a1 = r0
					a0 = mem64[stack + frame.dist_g]
					invoke fb.div
					a1 = r0
					movi @a0, _F64_ONE
					invoke fb.sub
					mem64[stack + frame.dist_g] = r0
				when at.AttenuationModel.EXPONENTIAL then
					// (clamp_d / ref)^(-roll)
					a0 = mem64[stack + frame.tmp]
					a1 = mem64[stack + frame.ref_d]
					invoke fb.div
					mem64[stack + frame.dist_g] = r0
					a0 = mem64[stack + frame.roll]
					invoke fb.neg
					a1 = r0
					a0 = mem64[stack + frame.dist_g]
					invoke fb.pow
					mem64[stack + frame.dist_g] = r0
			end
			a0 = mem64[stack + frame.dist_g]
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.dist_g] = r0

			// 4. Directional source cone attenuation
			// cos_theta = dot(normalize(src.dir), -nd)
			movi @a0, _F64_ONE
			mem64[stack + frame.cone_g] = a0
			a0 = sv_dist
			movi @a1, _F64_1E_9
			invoke fb.cmp_ge
			if r0 ~= 0 then
				a0 = mem32[sv_src + Source3D.inner_cone_cos]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.occ] = r0 // reuse slot temporarily for inner_cos
				a0 = mem32[sv_src + Source3D.outer_cone_cos]
				invoke _sanitize_f32_to_f64
				mem64[stack + frame.obs] = r0 // outer_cos
				// Only evaluate if inner_cos > -0.999
				a0 = mem64[stack + frame.occ]
				movi @a1, 0xBFEFF7CED916872B // -0.999
				invoke fb.cmp_gt
				if r0 ~= 0 then
					// Normalize src.dir
					a0 = mem32[sv_src + Source3D.dir_x]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.excl] = r0
					a0 = mem32[sv_src + Source3D.dir_y]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.dop] = r0
					a0 = mem32[sv_src + Source3D.dir_z]
					invoke _sanitize_f32_to_f64
					mem64[stack + frame.fc] = r0

					a0 = mem64[stack + frame.excl]
					a1 = a0
					invoke fb.mul
					mem64[stack + frame.tmp] = r0
					a0 = mem64[stack + frame.dop]
					a1 = a0
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.tmp]
					invoke fb.add
					mem64[stack + frame.tmp] = r0
					a0 = mem64[stack + frame.fc]
					a1 = a0
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.tmp]
					invoke fb.add
					a0 := r0
					invoke fb.sqrt
					mem64[stack + frame.tmp] = r0

					a0 := r0
					movi @a1, _F64_1E_9
					invoke fb.cmp_ge
					if r0 ~= 0 then
						// dot(dir, -nd) / len(dir)
						a0 = mem64[stack + frame.excl]
						a1 = mem64[stack + frame.ndx]
						invoke fb.mul
						mem64[stack + frame.excl] = r0
						a0 = mem64[stack + frame.dop]
						a1 = mem64[stack + frame.ndy]
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.excl]
						invoke fb.add
						mem64[stack + frame.excl] = r0
						a0 = mem64[stack + frame.fc]
						a1 = mem64[stack + frame.ndz]
						invoke fb.mul
						a0 := r0
						a1 = mem64[stack + frame.excl]
						invoke fb.add
						a0 := r0
						invoke fb.neg
						a0 := r0
						a1 = mem64[stack + frame.tmp]
						invoke fb.div
						mem64[stack + frame.tmp] = r0 // cos_theta

						// outer_gain clamped [0, 1]
						a0 = mem32[sv_src + Source3D.outer_cone_gain]
						invoke _sanitize_f32_to_f64
						a0 := r0
						a1 = 0
						movi @a2, _F64_ONE
						invoke fb.clamp
						mem64[stack + frame.excl] = r0 // outer_gain

						a0 = mem64[stack + frame.tmp]
						a1 = mem64[stack + frame.occ] // inner_cos
						invoke fb.cmp_ge
						if r0 ~= 0 then
							movi @a0, _F64_ONE
							mem64[stack + frame.cone_g] = a0
						else
							a0 = mem64[stack + frame.tmp]
							a1 = mem64[stack + frame.obs] // outer_cos
							invoke fb.cmp_le
							if r0 ~= 0 then
								a0 = mem64[stack + frame.excl]
								mem64[stack + frame.cone_g] = a0
							else
								// Linear interpolate between outer_cos and inner_cos
								a0 = mem64[stack + frame.tmp]
								a1 = mem64[stack + frame.obs]
								invoke fb.sub
								mem64[stack + frame.tmp] = r0
								a0 = mem64[stack + frame.occ]
								a1 = mem64[stack + frame.obs]
								invoke fb.sub
								a1 = r0
								a0 = mem64[stack + frame.tmp]
								invoke fb.div
								a2 = r0
								a0 = mem64[stack + frame.excl]
								movi @a1, _F64_ONE
								invoke fb.lerp
								mem64[stack + frame.cone_g] = r0
							end
						end
					end
				end
			end

			// 5. Cosine-projected Doppler pitch = (c - df * v_l) / (c - df * v_s), clamped to [0.25, 4.0]
			// where v_l = dot(lst.vel, nd) (positive toward source), v_s = dot(src.vel, nd) (positive away from listener)
			// Note: when source approaches listener, v_s < 0 -> denom < c -> pitch > 1.0!
			// When listener approaches source, v_l > 0 ->Wait: listener moving toward source means higher pitch!
			// Classic formula: f' = f * (c + v_l_toward_src) / (c + v_s_away_from_lst) = (c + dot(lst.vel, nd)) / (c + dot(src.vel, nd)).
			// Check: nd points from lst -> src.
			//   - lst moves toward src => dot(lst.vel, nd) > 0 => numerator > c => pitch > 1.0 (correct!)
			//   - src moves toward lst => dot(src.vel, nd) < 0 => denom < c => pitch > 1.0 (correct!)
			//   - perpendicular motion => dot == 0 => pitch == 1.0 (Miles 7 cosine fix!)
			movi @a0, _F64_ONE
			mem64[stack + frame.dop] = a0
			a0 = mem32[sv_lst + Listener3D.doppler_factor]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			invoke fb.max
			mem64[stack + frame.tmp] = r0 // doppler_factor
			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_ge
			if r0 ~= 0 then
				a0 = sv_dist
				movi @a1, _F64_1E_9
				invoke fb.cmp_ge
				if r0 ~= 0 then
					// c = max(lst.speed_of_sound, 1.0)
					a0 = mem32[sv_lst + Listener3D.speed_of_sound]
					invoke _sanitize_f32_to_f64
					a0 := r0
					movi @a1, _F64_ONE
					invoke fb.max
					mem64[stack + frame.fc] = r0 // c

					// v_l = dot(lst.vel, nd)
					a0 = mem32[sv_lst + Listener3D.vel_x]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndx]
					invoke fb.mul
					mem64[stack + frame.occ] = r0
					a0 = mem32[sv_lst + Listener3D.vel_y]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndy]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.occ]
					invoke fb.add
					mem64[stack + frame.occ] = r0
					a0 = mem32[sv_lst + Listener3D.vel_z]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndz]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.occ]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tmp]
					invoke fb.mul
					mem64[stack + frame.occ] = r0 // df * v_l

					// v_s = dot(src.vel, nd)
					a0 = mem32[sv_src + Source3D.vel_x]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndx]
					invoke fb.mul
					mem64[stack + frame.obs] = r0
					a0 = mem32[sv_src + Source3D.vel_y]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndy]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.obs]
					invoke fb.add
					mem64[stack + frame.obs] = r0
					a0 = mem32[sv_src + Source3D.vel_z]
					invoke _sanitize_f32_to_f64
					a0 := r0
					a1 = mem64[stack + frame.ndz]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.obs]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.tmp]
					invoke fb.mul
					mem64[stack + frame.obs] = r0 // df * v_s

					// Clamp numerator and denominator to >= 0.1 * c to prevent supersonic div0 / sign flip
					a0 = mem64[stack + frame.fc]
					movi @a1, _F64_010
					invoke fb.mul
					mem64[stack + frame.excl] = r0 // min_c = 0.1 * c

					a0 = mem64[stack + frame.fc]
					a1 = mem64[stack + frame.occ]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.excl]
					invoke fb.max
					mem64[stack + frame.occ] = r0 // num

					a0 = mem64[stack + frame.fc]
					a1 = mem64[stack + frame.obs]
					invoke fb.add
					a0 := r0
					a1 = mem64[stack + frame.excl]
					invoke fb.max
					a1 = r0
					a0 = mem64[stack + frame.occ]
					invoke fb.div
					a0 := r0
					movi @a1, _F64_025
					movi @a2, _F64_FOUR
					invoke fb.clamp
					mem64[stack + frame.dop] = r0
				end
			end

			// 6. Occlusion / Obstruction / Exclusion -> dry_gain, wet_gain, lfe_gain, lpf_cutoff_hz
			a0 = mem32[sv_src + Source3D.occlusion]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.occ] = r0

			a0 = mem32[sv_src + Source3D.obstruction]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.obs] = r0

			a0 = mem32[sv_src + Source3D.exclusion]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.excl] = r0

			// dry_gain = dist_g * cone_g * (1 - occ) * (1 - obs)
			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.occ]
			invoke fb.sub
			mem64[stack + frame.tmp] = r0 // 1 - occ
			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.obs]
			invoke fb.sub
			a0 := r0
			a1 = mem64[stack + frame.tmp]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.cone_g]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.dist_g]
			invoke fb.mul
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.dry_gain] = r0:32

			// wet_gain = wet_base * dist_g * (1 - occ) * (1 - excl)
			a0 = mem32[sv_src + Source3D.wet_base]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			a1 = mem64[stack + frame.dist_g]
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.tmp] // 1 - occ
			invoke fb.mul
			mem64[stack + frame.fc] = r0
			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.excl]
			invoke fb.sub
			a0 := r0
			a1 = mem64[stack + frame.fc]
			invoke fb.mul
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.wet_gain] = r0:32

			// lfe_gain = lfe_send * dist_g * (1 - 0.5 * occ) (low bass transmits through walls better)
			a0 = mem64[stack + frame.occ]
			movi @a1, _F64_050
			invoke fb.mul
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.sub
			a0 := r0
			a1 = mem64[stack + frame.dist_g]
			invoke fb.mul
			mem64[stack + frame.fc] = r0
			a0 = mem32[sv_src + Source3D.lfe_send]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			a1 = mem64[stack + frame.fc]
			invoke fb.mul
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.lfe_gain] = r0:32

			// Combined LPF cutoff:
			//   muffle = clamp(occ + 0.75 * obs, 0, 1)
			//   fc_muffle = 20000 * (200 / 20000)^muffle = 20000 * exp(-4.605170185988091 * muffle)
			//   fc_air = fc_muffle * exp(-air_absorption * air_absorb_scale * dist)
			a0 = mem64[stack + frame.obs]
			movi @a1, _F64_075
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.occ]
			invoke fb.add
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			movi @a1, 0xC0126BB1BBB55516 // -ln(100) = -4.605170185988091
			invoke fb.mul
			mem64[stack + frame.fc] = r0

			// Subtract air_absorption * air_absorb_scale * dist
			a0 = mem32[sv_src + Source3D.air_absorption]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			invoke fb.max
			mem64[stack + frame.tmp] = r0
			a0 = mem32[sv_lst + Listener3D.air_absorb_scale]
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			invoke fb.max
			a0 := r0
			a1 = mem64[stack + frame.tmp]
			invoke fb.mul
			a0 := r0
			a1 = sv_dist
			invoke fb.mul
			a1 = r0
			a0 = mem64[stack + frame.fc]
			invoke fb.sub
			a0 := r0
			invoke fb.exp
			a0 := r0
			movi @a1, _F64_20000
			invoke fb.mul
			a0 := r0
			movi @a1, _F64_200
			movi @a2, _F64_20000
			invoke fb.clamp
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.lpf_cutoff_hz] = r0:32

			// 7. Sleep hysteresis (Miles 10.0.35 rule: sleep at 120% radius, wake at 110% radius)
			a0 = mem32[sv_src + Source3D.sleep_radius]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.tmp] = r0
			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				a0 = mem64[stack + frame.max_d]
				mem64[stack + frame.tmp] = a0
			end
			t0 = mem32[sv_src + Source3D.flags]
			t1 = t0
			t1 &= SourceFlags.SLEEPING
			if t1 ~= 0 then
				// Currently sleeping -> wake if dist <= 1.10 * radius
				a0 = mem64[stack + frame.tmp]
				movi @a1, _F64_1_10
				invoke fb.mul
				a1 = r0
				a0 = sv_dist
				invoke fb.cmp_le
				if r0 ~= 0 then
					t0 = mem32[sv_src + Source3D.flags]
					t0 &= ~SourceFlags.SLEEPING
					mem32[sv_src + Source3D.flags] = t0:32
					t1 = 1
				else
					t1 = 0
				end
			else
				// Currently active -> sleep if dist > 1.20 * radius
				a0 = mem64[stack + frame.tmp]
				movi @a1, _F64_1_20
				invoke fb.mul
				a1 = r0
				a0 = sv_dist
				invoke fb.cmp_gt
				if r0 ~= 0 then
					t0 = mem32[sv_src + Source3D.flags]
					t0 |= SourceFlags.SLEEPING
					mem32[sv_src + Source3D.flags] = t0:32
					t1 = 0
				else
					t1 = 1
				end
			end
			mem32[sv_out + SpatialResult.audible] = t1:32

			// 8. Write remaining result fields (dir, distance, doppler, azimuth, elevation)
			a0 = mem64[stack + frame.lx]
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.dir_x] = r0:32
			a0 = mem64[stack + frame.ly]
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.dir_y] = r0:32
			a0 = mem64[stack + frame.lz]
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.dir_z] = r0:32

			a0 = sv_dist
			invoke fb.to_f32
			t0 = r0
			t0 &= _F32_ABS_MASK
			movi @t1, _F32_INF_BITS
			if t0 >=u t1 then
				movi @r0, _F32_MAX_BITS
			end
			mem32[sv_out + SpatialResult.distance] = r0:32

			a0 = mem64[stack + frame.dop]
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.doppler_pitch] = r0:32

			// azimuth = atan2(lx, lz)
			a0 = mem64[stack + frame.lx]
			a1 = mem64[stack + frame.lz]
			invoke fb.atan2
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.azimuth_rad] = r0:32

			// elevation = asin(clamp(ly, -1, 1))
			a0 = mem64[stack + frame.ly]
			movi @a1, _F64_NEG_ONE
			movi @a2, _F64_ONE
			invoke fb.clamp
			a0 := r0
			invoke fb.asin
			a0 := r0
			invoke fb.to_f32
			mem32[sv_out + SpatialResult.elevation_rad] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 4. 2D/3D VBAP Multichannel Speaker Panning (Constant-Power, LFE-Safe, Spread)
// ============================================================================

align 16
vbap_gains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_lay @ abi.s0, sv_out @ abi.s1, sv_cnt @ abi.s2, sv_nact @ abi.s3, sv_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dir_p: u64, dx: u64, dy: u64, dz: u64, spread: u64, n_horiz: u64, n_height: u64, src_az: u64, w_horiz: u64, w_height: u64, g_omni2: u64, one_m_sp: u64), align 16
			sv_lay = a0
			mem64[stack + frame.dir_p] = a1
			sv_out = a3

			if sv_lay == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_out == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem64[sv_lay + SpeakerLayout.speakers]
			sv_cnt = mem32[sv_lay + SpeakerLayout.count]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_cnt == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			// Sanitize spread in [0, 1]
			a0:32 = a2:32
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			mem64[stack + frame.spread] = r0

			// Load and sanitize direction (dx, dy, dz) BEFORE zeroing out_gains (safe if dir_xyz == out_gains!)
			t0 = mem64[stack + frame.dir_p]
			a0 = mem32[t0 + 0]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dx] = r0
			t0 = mem64[stack + frame.dir_p]
			a0 = mem32[t0 + 4]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dy] = r0
			t0 = mem64[stack + frame.dir_p]
			a0 = mem32[t0 + 8]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dz] = r0

			// Zero out_gains and count non-LFE, horizontal, and height speakers
			sv_nact = 0
			t0 = 0
			mem64[stack + frame.n_horiz] = t0
			mem64[stack + frame.n_height] = t0
			sv_idx = 0
			while sv_idx <u sv_cnt do
				t0 = sv_idx
				t0 <<= 2
				t0 += sv_out
				t1 = 0
				mem32[t0] = t1:32

				t0 = sv_idx
				t0 <<= 4
				t1 = mem64[sv_lay + SpeakerLayout.speakers]
				t0 += t1
				t1 = mem32[t0 + SpeakerDesc.flags]
				a0 = t1
				a0 &= SpeakerFlags.LFE
				if a0 == 0 then
					sv_nact += 1
					a0 = t1
					a0 &= SpeakerFlags.HEIGHT
					if a0 == 0 then
						a1 = mem64[stack + frame.n_horiz]
						a1 += 1
						mem64[stack + frame.n_horiz] = a1
					else
						a1 = mem64[stack + frame.n_height]
						a1 += 1
						mem64[stack + frame.n_height] = a1
					end
				end
				sv_idx += 1
			end

			if sv_nact == 0 then
				r0 = at.Status.OK
				goto .done
			end

			// Normalize direction (dx, dy, dz)

			a0 = mem64[stack + frame.dx]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.src_az] = r0
			a0 = mem64[stack + frame.dy]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.src_az]
			invoke fb.add
			mem64[stack + frame.src_az] = r0
			a0 = mem64[stack + frame.dz]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.src_az]
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			mem64[stack + frame.w_horiz] = r0 // reuse as len

			a0 := r0
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				// Zero direction -> equal omnidirectional energy across all non-LFE speakers
				a0 = sv_nact
				invoke fb.from_u64
				a1 = r0
				movi @a0, _F64_ONE
				invoke fb.div
				a0 := r0
				invoke fb.sqrt
				a0 := r0
				invoke fb.to_f32
				a3 := r0
				sv_idx = 0
				while sv_idx <u sv_cnt do
					t0 = sv_idx
					t0 <<= 4
					t1 = mem64[sv_lay + SpeakerLayout.speakers]
					t0 += t1
					t1 = mem32[t0 + SpeakerDesc.flags]
					t1 &= SpeakerFlags.LFE
					if t1 == 0 then
						t0 = sv_idx
						t0 <<= 2
						t0 += sv_out
						mem32[t0] = a3:32
					end
					sv_idx += 1
				end
				r0 = at.Status.OK
				goto .done
			end

			// Normalize (dx, dy, dz)
			a0 = mem64[stack + frame.dx]
			a1 = mem64[stack + frame.w_horiz]
			invoke fb.div
			mem64[stack + frame.dx] = r0
			a0 = mem64[stack + frame.dy]
			a1 = mem64[stack + frame.w_horiz]
			invoke fb.div
			mem64[stack + frame.dy] = r0
			a0 = mem64[stack + frame.dz]
			a1 = mem64[stack + frame.w_horiz]
			invoke fb.div
			mem64[stack + frame.dz] = r0

			// Compute horizontal azimuth = atan2(dx, dz)
			a0 = mem64[stack + frame.dx]
			a1 = mem64[stack + frame.dz]
			invoke fb.atan2
			mem64[stack + frame.src_az] = r0

			// Layer weights:
			//   If both horizontal and height speakers exist:
			//     el_pos = clamp(dy, 0, 1)
			//     w_height = el_pos, w_horiz = sqrt(1 - el_pos^2)  (so w_horiz^2 + w_height^2 == 1)
			//   If only horizontal speakers exist:
			//     w_horiz = 1, w_height = 0; also blend off-plane |dy|^2 into spread (Miles 10.0.34 rule)
			//   If only height speakers exist:
			//     w_horiz = 0, w_height = 1
			a0 = mem64[stack + frame.n_horiz]
			a1 = mem64[stack + frame.n_height]
			if a0 ~= 0 then
				if a1 ~= 0 then
					a0 = mem64[stack + frame.dy]
					a1 = 0
					movi @a2, _F64_ONE
					invoke fb.clamp
					mem64[stack + frame.w_height] = r0
					a0 := r0
					a1 = r0
					invoke fb.mul
					a1 = r0
					movi @a0, _F64_ONE
					invoke fb.sub
					a0 := r0
					a1 = 0
					invoke fb.max
					a0 := r0
					invoke fb.sqrt
					mem64[stack + frame.w_horiz] = r0
				else
					movi @a0, _F64_ONE
					mem64[stack + frame.w_horiz] = a0
					a0 = 0
					mem64[stack + frame.w_height] = a0
					// Blend off-plane dy^2 into spread so overhead sounds never snap
					a0 = mem64[stack + frame.dy]
					a1 = a0
					invoke fb.mul
					mem64[stack + frame.g_omni2] = r0 // dy^2
					movi @a0, _F64_ONE
					a1 = mem64[stack + frame.spread]
					invoke fb.sub
					a0 := r0
					a1 = mem64[stack + frame.g_omni2]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.spread]
					invoke fb.add
					a0 := r0
					a1 = 0
					movi @a2, _F64_ONE
					invoke fb.clamp
					mem64[stack + frame.spread] = r0
				end
			else
				a0 = 0
				mem64[stack + frame.w_horiz] = a0
				movi @a0, _F64_ONE
				mem64[stack + frame.w_height] = a0
			end

			// Run horizontal ring VBAP
			a0 = mem64[stack + frame.n_horiz]
			if a0 ~= 0 then
				a0 = sv_lay
				a1 = 0
				a2 = mem64[stack + frame.src_az]
				a3 = sv_out
				invoke _ring_vbap_pass
			end

			// Run height ring VBAP
			a0 = mem64[stack + frame.n_height]
			if a0 ~= 0 then
				a0 = sv_lay
				a1 = 1
				a2 = mem64[stack + frame.src_az]
				a3 = sv_out
				invoke _ring_vbap_pass
			end

			// Apply layer weights (w_horiz / w_height) and power-preserving spread blend
			// g_final[i] = sqrt((1 - spread) * (w_layer * g_ring[i])^2 + spread * (1 / n_active))
			a0 = sv_nact
			invoke fb.from_u64
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.g_omni2] = r0 // 1 / n_active

			movi @a0, _F64_ONE
			a1 = mem64[stack + frame.spread]
			invoke fb.sub
			mem64[stack + frame.one_m_sp] = r0

			sv_idx = 0
			while sv_idx <u sv_cnt do
				t0 = sv_idx
				t0 <<= 4
				t1 = mem64[sv_lay + SpeakerLayout.speakers]
				t0 += t1
				t1 = mem32[t0 + SpeakerDesc.flags]
				a0 = t1
				a0 &= SpeakerFlags.LFE
				if a0 == 0 then
					a1 = t1
					a1 &= SpeakerFlags.HEIGHT
					if a1 == 0 then
						a2 = mem64[stack + frame.w_horiz]
					else
						a2 = mem64[stack + frame.w_height]
					end
					mem64[stack + frame.dx] = a2 // reuse dx as layer_w

					t0 = sv_idx
					t0 <<= 2
					t0 += sv_out
					a0 = mem32[t0]
					invoke fb.from_f32
					a0 := r0
					a1 = mem64[stack + frame.dx]
					invoke fb.mul
					a0 := r0
					a1 = a0
					invoke fb.mul // g_dir^2
					a0 := r0
					a1 = mem64[stack + frame.one_m_sp]
					invoke fb.mul
					mem64[stack + frame.dy] = r0

					a0 = mem64[stack + frame.spread]
					a1 = mem64[stack + frame.g_omni2]
					invoke fb.mul
					a0 := r0
					a1 = mem64[stack + frame.dy]
					invoke fb.add
					a0 := r0
					a1 = 0
					invoke fb.max
					a0 := r0
					invoke fb.sqrt
					a0 := r0
					invoke fb.to_f32
					t0 = sv_idx
					t0 <<= 2
					t0 += sv_out
					mem32[t0] = r0:32
				end
				sv_idx += 1
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 5. First-Order Ambisonics (AmbiX ACN/SN3D: ch0=W, ch1=Y, ch2=Z, ch3=X)
// ============================================================================

// foa_encode_gains(dir_xyz: *const f32, spread_bits: u32, out_wxyz: *f32) -> Status
// Listener-space (+X right, +Y up, +Z front) -> AmbiX ACN/SN3D:
//   W = 1.0, Y = (1-spread)*(-lx), Z = (1-spread)*(+ly), X = (1-spread)*(+lz)
align 16
foa_encode_gains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_dir @ abi.s0, sv_out @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(dx: u64, dy: u64, dz: u64, len: u64, dir_w: u64), align 16
			sv_dir = a0
			sv_out = a2
			if sv_dir == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_out == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0:32 = a1:32
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = 0
			movi @a2, _F64_ONE
			invoke fb.clamp
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.sub
			mem64[stack + frame.dir_w] = r0 // 1 - spread

			a0 = mem32[sv_dir + 0]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dx] = r0
			a0 = mem32[sv_dir + 4]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dy] = r0
			a0 = mem32[sv_dir + 8]
			invoke _sanitize_f32_to_f64
			mem64[stack + frame.dz] = r0

			a0 = mem64[stack + frame.dx]
			a1 = a0
			invoke fb.mul
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.dy]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			mem64[stack + frame.len] = r0
			a0 = mem64[stack + frame.dz]
			a1 = a0
			invoke fb.mul
			a0 := r0
			a1 = mem64[stack + frame.len]
			invoke fb.add
			a0 := r0
			invoke fb.sqrt
			mem64[stack + frame.len] = r0

			movi @a0, _F32_ONE
			mem32[sv_out + 0] = a0:32 // W = 1.0

			a0 = mem64[stack + frame.len]
			movi @a1, _F64_1E_9
			invoke fb.cmp_lt
			if r0 ~= 0 then
				a0 = 0
				mem32[sv_out + 4] = a0:32
				mem32[sv_out + 8] = a0:32
				mem32[sv_out + 12] = a0:32
			else
				// scale = dir_w / len
				a0 = mem64[stack + frame.dir_w]
				a1 = mem64[stack + frame.len]
				invoke fb.div
				mem64[stack + frame.dir_w] = r0

				// Y = -lx * scale
				a0 = mem64[stack + frame.dx]
				invoke fb.neg
				a0 := r0
				a1 = mem64[stack + frame.dir_w]
				invoke fb.mul
				a0 := r0
				invoke fb.to_f32
				mem32[sv_out + 4] = r0:32

				// Z = +ly * scale
				a0 = mem64[stack + frame.dy]
				a1 = mem64[stack + frame.dir_w]
				invoke fb.mul
				a0 := r0
				invoke fb.to_f32
				mem32[sv_out + 8] = r0:32

				// X = +lz * scale
				a0 = mem64[stack + frame.dz]
				a1 = mem64[stack + frame.dir_w]
				invoke fb.mul
				a0 := r0
				invoke fb.to_f32
				mem32[sv_out + 12] = r0:32
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// foa_rotate_f32(buf_wxyz: *f32, frames: u32, mat3_xyz: *const f32) -> Status
// Applies 3x3 row-major rotation matrix to the AmbiX dipole vector [X, Y, Z]^T in-place.
// Buffer holds interleaved ACN frames [W, Y, Z, X] (ch0=W, ch1=Y, ch2=Z, ch3=X).
align 16
foa_rotate_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_buf @ abi.s0, sv_rem @ abi.s1, sv_mat @ abi.s2
		frame save abi.s0, abi.s1, abi.s2, locals(m0: u32, m1: u32, m2: u32, m3: u32, m4: u32, m5: u32, m6: u32, m7: u32, m8: u32, in_y: u32, in_z: u32, in_x: u32), align 16
			sv_buf = a0
			sv_rem:32 = a1:32
			sv_mat = a2
			if sv_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_mat == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_rem == 0 then
				r0 = at.Status.OK
				goto .done
			end

			// Sanitize and cache all 9 matrix entries on stack
			a0 = 0
			addr_stack @a2, frame.m0
			movi @t1, _F32_INF_BITS
			while a0 <u 36 do
				t0 = mem32[sv_mat + a0]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[a2 + a0] = t0:32
				a0 += 4
			end

			while sv_rem ~= 0 do
				// Sanitize input dipole [Y, Z, X] (leaves W=[+0] untouched)
				movi @t1, _F32_INF_BITS
				t0 = mem32[sv_buf + 4]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[stack + frame.in_y] = t0:32

				t0 = mem32[sv_buf + 8]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[stack + frame.in_z] = t0:32

				t0 = mem32[sv_buf + 12]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[stack + frame.in_x] = t0:32

				if_arch aarch64
					ldr s0, [sp, frame.in_x] // X
					ldr s1, [sp, frame.in_y] // Y
					ldr s2, [sp, frame.in_z] // Z
					// X' = m0*X + m1*Y + m2*Z
					ldr s3, [sp, frame.m0]
					fmul s3, s3, s0
					ldr s4, [sp, frame.m1]
					fmul s4, s4, s1
					fadd s3, s3, s4
					ldr s4, [sp, frame.m2]
					fmul s4, s4, s2
					fadd s3, s3, s4
					// Y' = m3*X + m4*Y + m5*Z
					ldr s4, [sp, frame.m3]
					fmul s4, s4, s0
					ldr s5, [sp, frame.m4]
					fmul s5, s5, s1
					fadd s4, s4, s5
					ldr s5, [sp, frame.m5]
					fmul s5, s5, s2
					fadd s4, s4, s5
					// Z' = m6*X + m7*Y + m8*Z
					ldr s5, [sp, frame.m6]
					fmul s5, s5, s0
					ldr s6, [sp, frame.m7]
					fmul s6, s6, s1
					fadd s5, s5, s6
					ldr s6, [sp, frame.m8]
					fmul s6, s6, s2
					fadd s5, s5, s6
					str s4, [sp, frame.in_y] // Y'
					str s5, [sp, frame.in_z] // Z'
					str s3, [sp, frame.in_x] // X'
				elseif_arch x86_64
					movss xmm0, dword [rsp + frame.in_x] // X
					movss xmm1, dword [rsp + frame.in_y] // Y
					movss xmm2, dword [rsp + frame.in_z] // Z
					// X' = m0*X + m1*Y + m2*Z
					movss xmm3, dword [rsp + frame.m0]
					mulss xmm3, xmm0
					movss xmm4, dword [rsp + frame.m1]
					mulss xmm4, xmm1
					addss xmm3, xmm4
					movss xmm4, dword [rsp + frame.m2]
					mulss xmm4, xmm2
					addss xmm3, xmm4
					// Y' = m3*X + m4*Y + m5*Z
					movss xmm4, dword [rsp + frame.m3]
					mulss xmm4, xmm0
					movss xmm5, dword [rsp + frame.m4]
					mulss xmm5, xmm1
					addss xmm4, xmm5
					movss xmm5, dword [rsp + frame.m5]
					mulss xmm5, xmm2
					addss xmm4, xmm5
					// Store X', Y' early to keep within xmm0..xmm5 (Win64 XMM-safe!)
					movss dword [rsp + frame.in_x], xmm3
					movss dword [rsp + frame.in_y], xmm4
					// Z' = m6*X + m7*Y + m8*Z
					movss xmm3, dword [rsp + frame.m6]
					mulss xmm3, xmm0
					movss xmm4, dword [rsp + frame.m7]
					mulss xmm4, xmm1
					addss xmm3, xmm4
					movss xmm4, dword [rsp + frame.m8]
					mulss xmm4, xmm2
					addss xmm3, xmm4
					movss dword [rsp + frame.in_z], xmm3
				end

				// Guard outputs [Y', Z', X'] against overflow into NaN/Inf before committing
				t0 = mem32[stack + frame.in_y]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[sv_buf + 4] = t0:32

				t0 = mem32[stack + frame.in_z]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[sv_buf + 8] = t0:32

				t0 = mem32[stack + frame.in_x]
				a1 = t0
				a1 &= _F32_ABS_MASK
				if a1 >=u t1 then
					t0 = 0
				end
				mem32[sv_buf + 12] = t0:32

				sv_buf += 16
				sv_rem -= 1
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// foa_decode_layout_f32(src_wxyz: *const f32, dst_out: *f32, frames: u32, layout: *const SpeakerLayout) -> Status
// Max-rE First-Order Ambisonics decoder to any SpeakerLayout (skips LFE channels -> 0.0).
// For each non-LFE speaker i at listener-space (sx, sy, sz):
//   out[i] = scale_w * W + scale_d * (-sx * Y + sy * Z + sz * X)
//   where scale_w = 1 / sqrt(n_active) (uniform-power normalized across arbitrary N speakers)
//   and scale_d = scale_w * (1 / sqrt(3)) (~0.57735 max-rE first-order dipole weight).
align 16
foa_decode_layout_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_src @ abi.s0, sv_dst @ abi.s1, sv_rem @ abi.s2, sv_lay @ abi.s3, sv_cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scale_w: u32, scale_d: u32, fw: u32, fy: u32, fz: u32, fx: u32, sx: u32, sy: u32, sz: u32, n_act: u64, spk_ptr: u64), align 16
			sv_src = a0
			sv_dst = a1
			sv_rem:32 = a2:32
			sv_lay = a3

			if sv_src == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_dst == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_lay == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem64[sv_lay + SpeakerLayout.speakers]
			sv_cnt = mem32[sv_lay + SpeakerLayout.count]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_cnt == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_rem == 0 then
				r0 = at.Status.OK
				goto .done
			end
			mem64[stack + frame.spk_ptr] = t0

			// Count non-LFE speakers
			a0 = 0
			a1 = 0
			while a0 <u sv_cnt do
				t1 = a0
				t1 <<= 4
				t1 += t0
				a2 = mem32[t1 + SpeakerDesc.flags]
				a2 &= SpeakerFlags.LFE
				if a2 == 0 then
					a1 += 1
				end
				a0 += 1
			end
			mem64[stack + frame.n_act] = a1

			if a1 == 0 then
				// Zero entire dst buffer
				a0 = sv_rem
				a0 *= sv_cnt
				t0 = 0
				while a0 ~= 0 do
					mem32[sv_dst] = t0:32
					sv_dst += 4
					a0 -= 1
				end
				r0 = at.Status.OK
				goto .done
			end

			// scale_w = 1 / sqrt(n_act), scale_d = scale_w * 0.57735026919 (Max-rE for order 1)
			a0 = a1
			invoke fb.from_u64
			a0 := r0
			invoke fb.sqrt
			a1 = r0
			movi @a0, _F64_ONE
			invoke fb.div
			mem64[stack + frame.n_act] = r0 // reuse as scale_w f64
			a0 := r0
			invoke fb.to_f32
			mem32[stack + frame.scale_w] = r0:32

			a0 = mem64[stack + frame.n_act]
			movi @a1, 0x3FE279A74590331C // 1 / sqrt(3) = 0.5773502691896257
			invoke fb.mul
			a0 := r0
			invoke fb.to_f32
			mem32[stack + frame.scale_d] = r0:32

			while sv_rem ~= 0 do
				// Cache & sanitize [W, Y, Z, X] once per frame (safe for in-place dst_out == src_wxyz when count <= 4!)
				movi @a2, _F32_INF_BITS
				t0 = mem32[sv_src + 0]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a2 then
					t0 = 0
				end
				mem32[stack + frame.fw] = t0:32

				t0 = mem32[sv_src + 4]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a2 then
					t0 = 0
				end
				mem32[stack + frame.fy] = t0:32

				t0 = mem32[sv_src + 8]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a2 then
					t0 = 0
				end
				mem32[stack + frame.fz] = t0:32

				t0 = mem32[sv_src + 12]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a2 then
					t0 = 0
				end
				mem32[stack + frame.fx] = t0:32

				a0 = 0
				a1 = mem64[stack + frame.spk_ptr]
				while a0 <u sv_cnt do
					t0 = mem32[a1 + SpeakerDesc.flags]
					t0 &= SpeakerFlags.LFE
					if t0 ~= 0 then
						t1 = 0
						mem32[sv_dst] = t1:32
					else
						// Sanitize SpeakerDesc.(x, y, z) against hostile custom layout NaN/Inf coords
						t0 = mem32[a1 + SpeakerDesc.x]
						t1 = t0
						t1 &= _F32_ABS_MASK
						if t1 >=u a2 then
							t0 = 0
						end
						mem32[stack + frame.sx] = t0:32

						t0 = mem32[a1 + SpeakerDesc.y]
						t1 = t0
						t1 &= _F32_ABS_MASK
						if t1 >=u a2 then
							t0 = 0
						end
						mem32[stack + frame.sy] = t0:32

						t0 = mem32[a1 + SpeakerDesc.z]
						t1 = t0
						t1 &= _F32_ABS_MASK
						if t1 >=u a2 then
							t0 = 0
						end
						mem32[stack + frame.sz] = t0:32

						if_arch aarch64
							ldr s0, [sp, frame.fw]
							ldr s1, [sp, frame.scale_w]
							fmul s0, s0, s1 // W * scale_w

							// dipole = -sx*Y + sy*Z + sz*X
							ldr s2, [sp, frame.sx]  // sx
							ldr s3, [sp, frame.fy]  // Y
							fmul s2, s2, s3
							fneg s2, s2
							ldr s3, [sp, frame.sy]  // sy
							ldr s4, [sp, frame.fz]  // Z
							fmul s3, s3, s4
							fadd s2, s2, s3
							ldr s3, [sp, frame.sz]  // sz
							ldr s4, [sp, frame.fx]  // X
							fmul s3, s3, s4
							fadd s2, s2, s3

							ldr s1, [sp, frame.scale_d]
							fmul s2, s2, s1
							fadd s0, s0, s2
							fmov @t0:32, s0
						elseif_arch x86_64
							movss xmm0, dword [rsp + frame.fw]
							mulss xmm0, dword [rsp + frame.scale_w]

							movss xmm1, dword [rsp + frame.sx] // sx
							mulss xmm1, dword [rsp + frame.fy] // sx * Y
							xorps xmm2, xmm2
							subss xmm2, xmm1                   // -sx * Y
							movss xmm3, dword [rsp + frame.sy] // sy
							mulss xmm3, dword [rsp + frame.fz] // sy * Z
							addss xmm2, xmm3
							movss xmm3, dword [rsp + frame.sz] // sz
							mulss xmm3, dword [rsp + frame.fx] // sz * X
							addss xmm2, xmm3

							mulss xmm2, dword [rsp + frame.scale_d]
							addss xmm0, xmm2
							movd @t0:32, xmm0
						end
						// Guard output sample against overflow into NaN/Inf (e.g. W=FLT_MAX, X=FLT_MAX on MONO)
						t1 = t0
						t1 &= _F32_ABS_MASK
						if t1 >=u a2 then
							t0 = 0
						end
						mem32[sv_dst] = t0:32
					end
					sv_dst += 4
					a1 += SpeakerDesc.SIZE
					a0 += 1
				end
				sv_src += 16
				sv_rem -= 1
			end

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// ============================================================================
// 6. Per-Voice 1-Pole LPF (Occlusion / Obstruction / Air Absorption)
// ============================================================================

align 16
lpf_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let sv_lpf @ abi.s0, sv_sr @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_lpf = a0
			sv_sr:32 = a1:32
			if sv_lpf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_sr == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			mem32[sv_lpf + OnePoleLpf.sample_rate] = sv_sr:32
			t0 = 0
			mem32[sv_lpf + OnePoleLpf.z1_f32] = t0:32
			mem32[sv_lpf + OnePoleLpf._pad] = t0:32

			a0:32 = a2:32
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = sv_sr
			invoke _one_pole_alpha
			mem32[sv_lpf + OnePoleLpf.alpha_f32] = r0:32
			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
lpf_set_cutoff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let sv_lpf @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_lpf = a0
			if sv_lpf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0 = mem32[sv_lpf + OnePoleLpf.sample_rate]
			if a0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			a0:32 = a1:32
			invoke _sanitize_f32_to_f64
			a0 := r0
			a1 = mem32[sv_lpf + OnePoleLpf.sample_rate]
			invoke _one_pole_alpha
			mem32[sv_lpf + OnePoleLpf.alpha_f32] = r0:32
			r0 = at.Status.OK
			.done:
		end
		ret
	end

align 16
lpf_process_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			r0 = at.Status.INVALID
			ret
		end
		a2:32 = a2:32
		if a2 == 0 then
			r0 = at.Status.OK
			ret
		end
		// Guard loaded z1 against pre-existing non-finite state (never write r0 while a0 is live on aapcs64!)
		let inf_c @ abi.arg3
		movi @inf_c, _F32_INF_BITS
		t1 = mem32[a0 + OnePoleLpf.z1_f32]
		t0 = t1
		t0 &= _F32_ABS_MASK
		if t0 >=u inf_c then
			t1 = 0
		end
		if_arch aarch64
			fmov s1, @t1:32 // z1
		elseif_arch x86_64
			movd xmm1, @t1:32 // z1
		end
		// Sanitize & clamp alpha to [0.0, 1.0] (negative / NaN / Inf -> 0.0, > 1.0 -> 1.0)
		// and precompute om_alpha = 1.0 - alpha for overflow-proof convex IIR updates
		t0 = mem32[a0 + OnePoleLpf.alpha_f32]
		movi @t1, _F32_ONE
		if t0 >=u inf_c then
			t0 = 0
		elseif t0 >u t1 then
			t0 = t1
		end
		if_arch aarch64
			fmov s0, @t0:32 // alpha
			fmov s3, @t1:32 // 1.0
			fsub s3, s3, s0 // om_alpha = 1.0 - alpha
		elseif_arch x86_64
			movd xmm0, @t0:32 // alpha
			movd xmm3, @t1:32 // 1.0
			subss xmm3, xmm0  // om_alpha = 1.0 - alpha
		end
		while a2 ~= 0 do
			// Sanitize non-finite input sample (NaN/Inf -> 0.0) so IIR state never latches NaN
			t0 = mem32[a1]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 >=u inf_c then
				t0 = 0
			end
			if_arch aarch64
				fmov s2, @t0:32
				fmul s2, s2, s0 // alpha * x
				fmul s1, s1, s3 // (1 - alpha) * z1
				fadd s1, s1, s2 // z1 = (1 - alpha) * z1 + alpha * x
				str s1, [@a1]
			elseif_arch x86_64
				movd xmm2, @t0:32
				mulss xmm2, xmm0 // alpha * x
				mulss xmm1, xmm3 // (1 - alpha) * z1
				addss xmm1, xmm2 // z1 = (1 - alpha) * z1 + alpha * x
				movss dword [@a1], xmm1
			end
			a1 += 4
			a2 -= 1
		end
		// Denormal & non-finite flush on z1 (< 2^-80 or >= Inf -> 0.0)
		if_arch aarch64
			fmov @t1:32, s1
		elseif_arch x86_64
			movd @t1:32, xmm1
		end
		t0 = t1
		t0 &= _F32_ABS_MASK
		movi @a2, 0x17800000
		if t0 <u a2 then
			t1 = 0
		elseif t0 >=u inf_c then
			t1 = 0
		end
		mem32[a0 + OnePoleLpf.z1_f32] = t1:32
		r0 = at.Status.OK
		ret
	end

// ============================================================================
// 7. Freestanding FOA -> Binaural Headphone Renderer (Woodworth ITD + Head-Shadow ILD + Pinna)
// ============================================================================

// binaural_query_floats(sample_rate: u32) -> required caller f32 buffer length (2 rings)
align 16
binaural_query_floats:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0:32 = a0:32
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			invoke fb.from_u64
			a0 := r0
			movi @a1, _F64_000065
			invoke fb.mul
			a0 := r0
			invoke fb.round
			a0 := r0
			invoke fb.to_u64
			// cap_per_ear = itd + 4; total floats = 2 * cap_per_ear
			r0 += 4
			r0 <<= 1
			.done:
		end
		ret
	end

// binaural_init(bin: *BinauralFoa, delay_buf: *f32, delay_floats: u32, sample_rate: u32) -> Status
align 16
binaural_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_bin @ abi.s0, sv_buf @ abi.s1, sv_floats @ abi.s2, sv_sr @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			sv_bin = a0
			sv_buf = a1
			sv_floats:32 = a2:32
			sv_sr:32 = a3:32

			if sv_bin == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_buf == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_sr == 0 then
				r0 = at.Status.INVALID
				goto .done
			end

			a0 = sv_sr
			invoke binaural_query_floats
			if sv_floats <u r0 then
				r0 = at.Status.BUFFER
				goto .done
			end

			// cap_per_ear = delay_floats / 2, itd = (needed / 2) - 4
			t0 = r0
			t0 >>= 1
			t0 -= 4
			a1 = sv_floats
			a1 >>= 1
			mem64[sv_bin + BinauralFoa.delay_buf] = sv_buf
			mem32[sv_bin + BinauralFoa.delay_cap] = a1:32
			mem32[sv_bin + BinauralFoa.itd_samples] = t0:32
			t0 = 0
			mem32[sv_bin + BinauralFoa.write_pos] = t0:32
			mem32[sv_bin + BinauralFoa.sample_rate] = sv_sr:32
			mem32[sv_bin + BinauralFoa.z_shadow_l] = t0:32
			mem32[sv_bin + BinauralFoa.z_shadow_r] = t0:32
			mem32[sv_bin + BinauralFoa.z_rear] = t0:32
			mem32[sv_bin + BinauralFoa.z_down] = t0:32
			mem32[sv_bin + BinauralFoa._pad] = t0:32

			// Zero delay buffer
			a0 = sv_floats
			a1 = sv_buf
			while a0 ~= 0 do
				mem32[a1] = t0:32
				a1 += 4
				a0 -= 1
			end

			// Precompute head-shadow (1800 Hz), rear-pinna (4500 Hz), below-elevation (6000 Hz) alphas
			movi @a0, _F64_1800
			a1 = sv_sr
			invoke _one_pole_alpha
			mem32[sv_bin + BinauralFoa.shadow_alpha] = r0:32

			movi @a0, _F64_4500
			a1 = sv_sr
			invoke _one_pole_alpha
			mem32[sv_bin + BinauralFoa.rear_alpha] = r0:32

			movi @a0, _F64_6000
			a1 = sv_sr
			invoke _one_pole_alpha
			mem32[sv_bin + BinauralFoa.down_alpha] = r0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

// binaural_process_foa_f32(bin: *BinauralFoa, src_wxyz: *const f32, dst_stereo: *f32, frames: u32) -> Status
// Converts interleaved 4-ch AmbiX FOA [W, Y, Z, X] -> interleaved 2-ch Binaural Stereo [L, R].
// Block-size independent: supports frames = 1..N with seamless ITD & filter state continuity.
align 16
binaural_process_foa_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv_bin @ abi.s0, sv_src @ abi.s1, sv_dst @ abi.s2, sv_rem @ abi.s3, sv_wpos @ abi.s4
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dcap: u64, itd: u64, ring_l: u64, ring_r: u64, fw: u32, fy: u32, fz: u32, fx: u32, s_l: u32, s_r: u32, s_f: u32, s_b: u32, s_up: u32, s_dn: u32, z_sl: u32, z_sr: u32, z_re: u32, z_dn: u32, a_sh: u32, a_re: u32, a_dn: u32, om_sh: u32, om_re: u32, om_dn: u32, c_half: u32, c_ild: u32, c_rear_g: u32, c_out_g: u32, c_common_g: u32), align 16
			sv_bin = a0
			sv_src = a1
			sv_dst = a2
			sv_rem:32 = a3:32

			if sv_bin == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_src == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_dst == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			t0 = mem64[sv_bin + BinauralFoa.delay_buf]
			t1 = mem32[sv_bin + BinauralFoa.delay_cap]
			if t0 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if t1 == 0 then
				r0 = at.Status.INVALID
				goto .done
			end
			if sv_rem == 0 then
				r0 = at.Status.OK
				goto .done
			end

			mem64[stack + frame.dcap] = t1
			mem64[stack + frame.ring_l] = t0
			a0 = t1
			a0 <<= 2
			a0 += t0
			mem64[stack + frame.ring_r] = a0

			a0 = mem32[sv_bin + BinauralFoa.itd_samples]
			if a0 >=u t1 then
				a0 = t1
				a0 -= 1
			end
			mem64[stack + frame.itd] = a0
			sv_wpos = mem32[sv_bin + BinauralFoa.write_pos]
			if sv_wpos >=u t1 then
				sv_wpos = 0
			end

			// Cache & sanitize filter states and alphas on stack
			movi @a1, _F32_INF_BITS
			movi @a2, _F32_ONE

			t0 = mem32[sv_bin + BinauralFoa.z_shadow_l]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 >=u a1 then
				t0 = 0
			end
			mem32[stack + frame.z_sl] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.z_shadow_r]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 >=u a1 then
				t0 = 0
			end
			mem32[stack + frame.z_sr] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.z_rear]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 >=u a1 then
				t0 = 0
			end
			mem32[stack + frame.z_re] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.z_down]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 >=u a1 then
				t0 = 0
			end
			mem32[stack + frame.z_dn] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.shadow_alpha]
			if t0 >=u a1 then
				t0 = 0
			elseif t0 >u a2 then
				t0 = a2
			end
			mem32[stack + frame.a_sh] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.rear_alpha]
			if t0 >=u a1 then
				t0 = 0
			elseif t0 >u a2 then
				t0 = a2
			end
			mem32[stack + frame.a_re] = t0:32

			t0 = mem32[sv_bin + BinauralFoa.down_alpha]
			if t0 >=u a1 then
				t0 = 0
			elseif t0 >u a2 then
				t0 = a2
			end
			mem32[stack + frame.a_dn] = t0:32

			// Precompute (1.0 - alpha) for overflow-proof convex 1-pole IIR updates
			if_arch aarch64
				fmov s0, @a2:32 // 1.0
				ldr s1, [sp, frame.a_sh]
				fsub s1, s0, s1
				str s1, [sp, frame.om_sh]
				ldr s1, [sp, frame.a_re]
				fsub s1, s0, s1
				str s1, [sp, frame.om_re]
				ldr s1, [sp, frame.a_dn]
				fsub s1, s0, s1
				str s1, [sp, frame.om_dn]
			elseif_arch x86_64
				movd xmm0, @a2:32 // 1.0
				movss xmm1, xmm0
				subss xmm1, dword [rsp + frame.a_sh]
				movss dword [rsp + frame.om_sh], xmm1
				movss xmm1, xmm0
				subss xmm1, dword [rsp + frame.a_re]
				movss dword [rsp + frame.om_re], xmm1
				movss xmm1, xmm0
				subss xmm1, dword [rsp + frame.a_dn]
				movss dword [rsp + frame.om_dn], xmm1
			end

			movi @t0, _F32_050
			mem32[stack + frame.c_half] = t0:32
			movi @t0, _F32_035 // contralateral ILD (~-9 dB + head-shadow LPF)
			mem32[stack + frame.c_ild] = t0:32
			movi @t0, _F32_075 // rear pinna attenuation (~-2.5 dB)
			mem32[stack + frame.c_rear_g] = t0:32
			movi @t0, _F32_050 // normalize 6 virtual taps cleanly within headroom
			mem32[stack + frame.c_out_g] = t0:32
			// Keep the W-derived center/vertical common below the Woodworth ITD
			// contralateral peak so hard-left/right impulses keep ear peak at t=0 / t=ITD.
			movi @t0, 0x3E000000 // 0.125f
			mem32[stack + frame.c_common_g] = t0:32

			while sv_rem ~= 0 do
				// Compute rpos = (wpos + dcap - itd) % dcap
				a0 = sv_wpos
				a1 = mem64[stack + frame.itd]
				if a0 >=u a1 then
					a0 -= a1
				else
					t0 = mem64[stack + frame.dcap]
					a0 += t0
					a0 -= a1
				end

				// Sanitize frame inputs [W, Y, Z, X] against NaN/Inf so delay rings & IIR states never latch NaN
				movi @a1, _F32_INF_BITS
				t0 = mem32[sv_src + 0]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a1 then
					t0 = 0
				end
				mem32[stack + frame.fw] = t0:32

				t0 = mem32[sv_src + 4]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a1 then
					t0 = 0
				end
				mem32[stack + frame.fy] = t0:32

				t0 = mem32[sv_src + 8]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a1 then
					t0 = 0
				end
				mem32[stack + frame.fz] = t0:32

				t0 = mem32[sv_src + 12]
				t1 = t0
				t1 &= _F32_ABS_MASK
				if t1 >=u a1 then
					t0 = 0
				end
				mem32[stack + frame.fx] = t0:32

				// Decompose FOA [W, Y, Z, X] into octahedral virtual taps (pre-scale by 0.5 to prevent +-FLT_MAX overflow):
				//   w2 = 0.5*W, y2 = 0.5*Y, z2 = 0.5*Z, x2 = 0.5*X
				//   s_l  = w2 + y2, s_r  = w2 - y2
				//   s_f  = w2 + x2, s_b  = w2 - x2
				//   s_up = w2 + z2, s_dn = w2 - z2
				a2 = mem64[stack + frame.ring_l]
				a3 = mem64[stack + frame.ring_r]
				if_arch aarch64
					ldr s4, [sp, frame.c_half]
					ldr s0, [sp, frame.fw] // W
					fmul s0, s0, s4        // w2 = 0.5 * W
					ldr s1, [sp, frame.fy] // Y
					fmul s1, s1, s4        // y2 = 0.5 * Y
					ldr s2, [sp, frame.fz] // Z
					fmul s2, s2, s4        // z2 = 0.5 * Z
					ldr s3, [sp, frame.fx] // X
					fmul s3, s3, s4        // x2 = 0.5 * X

					fadd s5, s0, s1 // s_l = w2 + y2
					str s5, [sp, frame.s_l]
					str s5, [@a2, @sv_wpos, lsl #2]

					fsub s5, s0, s1 // s_r = w2 - y2
					str s5, [sp, frame.s_r]
					str s5, [@a3, @sv_wpos, lsl #2]

					fadd s5, s0, s3 // s_f = w2 + x2
					str s5, [sp, frame.s_f]

					fsub s5, s0, s3 // s_b_in = w2 - x2
					// rear pinna LPF: z_re = (1 - a_re) * z_re + a_re * s_b_in
					ldr s6, [sp, frame.z_re]
					ldr s7, [sp, frame.om_re]
					fmul s6, s6, s7
					ldr s7, [sp, frame.a_re]
					fmul s5, s5, s7
					fadd s6, s6, s5
					str s6, [sp, frame.z_re]
					ldr s7, [sp, frame.c_rear_g]
					fmul s6, s6, s7
					str s6, [sp, frame.s_b]

					fadd s5, s0, s2 // s_up = w2 + z2
					str s5, [sp, frame.s_up]

					fsub s5, s0, s2 // s_dn_in = w2 - z2
					// below-elevation LPF: z_dn = (1 - a_dn) * z_dn + a_dn * s_dn_in
					ldr s6, [sp, frame.z_dn]
					ldr s7, [sp, frame.om_dn]
					fmul s6, s6, s7
					ldr s7, [sp, frame.a_dn]
					fmul s5, s5, s7
					fadd s6, s6, s5
					str s6, [sp, frame.z_dn]
					str s6, [sp, frame.s_dn]

					// Contralateral ITD delayed & head-shadowed feeds:
					//   l_to_r = LPF(ring_l[rpos]) * c_ild
					//   r_to_l = LPF(ring_r[rpos]) * c_ild
					ldr s5, [@a2, @a0, lsl #2]
					ldr s6, [sp, frame.z_sl]
					ldr s1, [sp, frame.om_sh]
					ldr s7, [sp, frame.a_sh]
					fmul s6, s6, s1
					fmul s5, s5, s7
					fadd s6, s6, s5
					str s6, [sp, frame.z_sl] // filtered l_to_r

					ldr s5, [@a3, @a0, lsl #2]
					ldr s0, [sp, frame.z_sr]
					fmul s0, s0, s1
					fmul s5, s5, s7
					fadd s0, s0, s5
					str s0, [sp, frame.z_sr] // filtered r_to_l

					// Common binaural center = c_common_g * ((0.5*s_f + 0.5*s_b) + 0.5*(0.5*s_up + 0.5*s_dn))
					ldr s1, [sp, frame.s_f]
					fmul s1, s1, s4
					ldr s2, [sp, frame.s_b]
					fmul s2, s2, s4
					fadd s1, s1, s2
					ldr s2, [sp, frame.s_up]
					fmul s2, s2, s4
					ldr s3, [sp, frame.s_dn]
					fmul s3, s3, s4
					fadd s2, s2, s3
					fmul s2, s2, s4
					fadd s1, s1, s2 // common
					ldr s2, [sp, frame.c_common_g]
					fmul s1, s1, s2 // conservative center/vertical common blend

					ldr s7, [sp, frame.c_ild]
					ldr s5, [sp, frame.c_out_g]
					// L_out = c_out_g * s_l + c_out_g * (r_to_l * c_ild + common)
					ldr s2, [sp, frame.s_l]
					fmul s2, s2, s5
					fmul s3, s0, s7
					fadd s3, s3, s1
					fmul s3, s3, s5
					fadd s2, s2, s3
					fmov @t0:32, s2

					// R_out = c_out_g * s_r + c_out_g * (l_to_r * c_ild + common)
					ldr s2, [sp, frame.s_r]
					fmul s2, s2, s5
					fmul s3, s6, s7
					fadd s3, s3, s1
					fmul s3, s3, s5
					fadd s2, s2, s3
					fmov @t1:32, s2
				elseif_arch x86_64
					// Win64 XMM-safe: strictly xmm0..xmm5 only!
					movss xmm4, dword [rsp + frame.c_half]
					movss xmm0, dword [rsp + frame.fw] // W
					mulss xmm0, xmm4                   // w2 = 0.5 * W

					// s_l = w2 + y2, s_r = w2 - y2
					movss xmm1, dword [rsp + frame.fy] // Y
					mulss xmm1, xmm4                   // y2 = 0.5 * Y
					movss xmm2, xmm0
					addss xmm2, xmm1
					movss dword [rsp + frame.s_l], xmm2
					movss dword [@a2 + @sv_wpos * 4], xmm2

					movss xmm2, xmm0
					subss xmm2, xmm1
					movss dword [rsp + frame.s_r], xmm2
					movss dword [@a3 + @sv_wpos * 4], xmm2

					// s_f = w2 + x2, s_b = LPF(w2 - x2) * c_rear_g
					movss xmm1, dword [rsp + frame.fx] // X
					mulss xmm1, xmm4                   // x2 = 0.5 * X
					movss xmm2, xmm0
					addss xmm2, xmm1
					movss dword [rsp + frame.s_f], xmm2

					movss xmm2, xmm0
					subss xmm2, xmm1
					mulss xmm2, dword [rsp + frame.a_re]
					movss xmm3, dword [rsp + frame.z_re]
					mulss xmm3, dword [rsp + frame.om_re]
					addss xmm3, xmm2
					movss dword [rsp + frame.z_re], xmm3
					mulss xmm3, dword [rsp + frame.c_rear_g]
					movss dword [rsp + frame.s_b], xmm3

					// s_up = w2 + z2, s_dn = LPF(w2 - z2)
					movss xmm1, dword [rsp + frame.fz] // Z
					mulss xmm1, xmm4                   // z2 = 0.5 * Z
					movss xmm2, xmm0
					addss xmm2, xmm1
					movss dword [rsp + frame.s_up], xmm2

					movss xmm2, xmm0
					subss xmm2, xmm1
					mulss xmm2, dword [rsp + frame.a_dn]
					movss xmm3, dword [rsp + frame.z_dn]
					mulss xmm3, dword [rsp + frame.om_dn]
					addss xmm3, xmm2
					movss dword [rsp + frame.z_dn], xmm3
					movss dword [rsp + frame.s_dn], xmm3

					// Contralateral ITD delayed & head-shadowed feeds
					movss xmm5, dword [rsp + frame.a_sh]
					movss xmm1, dword [rsp + frame.om_sh]
					movss xmm2, dword [@a2 + @a0 * 4]
					mulss xmm2, xmm5
					movss xmm3, dword [rsp + frame.z_sl]
					mulss xmm3, xmm1
					addss xmm3, xmm2
					movss dword [rsp + frame.z_sl], xmm3 // l_to_r

					movss xmm2, dword [@a3 + @a0 * 4]
					mulss xmm2, xmm5
					movss xmm0, dword [rsp + frame.z_sr]
					mulss xmm0, xmm1
					addss xmm0, xmm2
					movss dword [rsp + frame.z_sr], xmm0 // r_to_l

					// common = c_common_g * ((0.5*s_f + 0.5*s_b) + 0.5*(0.5*s_up + 0.5*s_dn))
					movss xmm1, dword [rsp + frame.s_f]
					mulss xmm1, xmm4
					movss xmm2, dword [rsp + frame.s_b]
					mulss xmm2, xmm4
					addss xmm1, xmm2
					movss xmm2, dword [rsp + frame.s_up]
					mulss xmm2, xmm4
					movss xmm5, dword [rsp + frame.s_dn]
					mulss xmm5, xmm4
					addss xmm2, xmm5
					mulss xmm2, xmm4
					addss xmm1, xmm2
					mulss xmm1, dword [rsp + frame.c_common_g]

					movss xmm5, dword [rsp + frame.c_ild]
					movss xmm4, dword [rsp + frame.c_out_g]
					// L_out = c_out_g * s_l + c_out_g * (r_to_l * c_ild + common)
					mulss xmm0, xmm5
					addss xmm0, xmm1
					mulss xmm0, xmm4
					movss xmm2, dword [rsp + frame.s_l]
					mulss xmm2, xmm4
					addss xmm0, xmm2
					movd @t0:32, xmm0

					// R_out = c_out_g * s_r + c_out_g * (l_to_r * c_ild + common)
					mulss xmm3, xmm5
					addss xmm3, xmm1
					mulss xmm3, xmm4
					movss xmm2, dword [rsp + frame.s_r]
					mulss xmm2, xmm4
					addss xmm3, xmm2
					movd @t1:32, xmm3
				end

				// Guard stereo L/R outputs against non-finite bits before storing
				a2 = t0
				a2 &= _F32_ABS_MASK
				if a2 >=u a1 then
					t0 = 0
				end
				mem32[sv_dst + 0] = t0:32

				a2 = t1
				a2 &= _F32_ABS_MASK
				if a2 >=u a1 then
					t1 = 0
				end
				mem32[sv_dst + 4] = t1:32

				sv_wpos += 1
				t0 = mem64[stack + frame.dcap]
				if sv_wpos >=u t0 then
					sv_wpos = 0
				end
				sv_src += 16
				sv_dst += 8
				sv_rem -= 1
			end

			// Denormal & non-finite flush and commit states back to BinauralFoa
			movi @a1, 0x17800000
			movi @a2, _F32_INF_BITS
			mem32[sv_bin + BinauralFoa.write_pos] = sv_wpos:32

			t0 = mem32[stack + frame.z_sl]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 <u a1 then
				t0 = 0
			elseif t1 >=u a2 then
				t0 = 0
			end
			mem32[sv_bin + BinauralFoa.z_shadow_l] = t0:32

			t0 = mem32[stack + frame.z_sr]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 <u a1 then
				t0 = 0
			elseif t1 >=u a2 then
				t0 = 0
			end
			mem32[sv_bin + BinauralFoa.z_shadow_r] = t0:32

			t0 = mem32[stack + frame.z_re]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 <u a1 then
				t0 = 0
			elseif t1 >=u a2 then
				t0 = 0
			end
			mem32[sv_bin + BinauralFoa.z_rear] = t0:32

			t0 = mem32[stack + frame.z_dn]
			t1 = t0
			t1 &= _F32_ABS_MASK
			if t1 <u a1 then
				t0 = 0
			elseif t1 >=u a2 then
				t0 = 0
			end
			mem32[sv_bin + BinauralFoa.z_down] = t0:32

			r0 = at.Status.OK
			.done:
		end
		ret
	end

end
