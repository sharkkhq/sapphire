#!/usr/bin/env bash
# tests/test_std_audio_dsp_mixer.sh — Milestone 3: Resampler, DSP, Zero-Cap Mixer & SIMD Suite
# Modules: std/audio/resample.hydro, std/audio/dsp.hydro, std/audio/mixer.hydro, std/audio/simd.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_dsp_mixer.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_dsp_mixer.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/resample.hydro" as rs
import "std/audio/dsp.hydro" as dsp
import "std/audio/mixer.hydro" as mx
import "std/audio/simd.hydro" as asimd
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/resample.hydro std/audio/dsp.hydro std/audio/mixer.hydro std/audio/simd.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains syscall/svc/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
		echo "FAIL: Layer 1 module $m has OS/ABI import"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs; Layer 1 purity & pin-safety verified."

echo "=== 2. Direct 6-ABI --check-unemitted --std-pin --pin-safe --lint --fmt Proofs ==="
for m in std/audio/resample.hydro std/audio/dsp.hydro std/audio/mixer.hydro std/audio/simd.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: 6-ABI check failed on $m"
		exit 1
	fi
done
echo "PASS: All 4 Milestone 3 modules PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/resample.hydro" as rs
import "std/audio/dsp.hydro" as dsp
import "std/audio/mixer.hydro" as mx
import "std/audio/simd.hydro" as asimd

region text
export function check_rs_simd(
	r: *at.Resampler,
	io: *at.ResampleIO,
	fbuf: *f32,
	ibuf: *i16,
	pk: *u32,
	sq: *u64
): i32
	local hf: usize = rs.query_history_floats(2, 2, 16)
	local e0: i32 = rs.init(r, 44100, 48000, 2)
	local e1: i32 = rs.configure(r, fbuf, hf, 2)
	local e2: i32 = rs.set_ratio(r, 48000, 48000)
	local e3: i32 = rs.set_ratio_f32(r, 0x3F800000)
	local e4: i32 = rs.process_f32(r, io)
	rs.reset(r)
	local lat: u32 = rs.latency_frames(r)
	asimd.mix_add_f32(fbuf, fbuf, 16, 0x3F000000)
	asimd.mix_stereo_pan_f32(fbuf, fbuf, 8, 0x3F0000003F000000)
	asimd.mix_ramp_f32(fbuf, fbuf, 16, 0x3C23D70A3F000000)
	asimd.mix_chan_gains_f32(fbuf, fbuf, fbuf, 0x0000000600000010)
	asimd.i16_to_f32(fbuf, ibuf, 16)
	asimd.f32_to_i16(ibuf, fbuf, 16)
	local dot: u32 = asimd.fir_dot_f32(fbuf, fbuf, 16)
	asimd.peak_sumsq_f32(fbuf, 16, pk, sq)
	return e0 + e1 + e2 + e3 + e4
end

export function check_dsp(
	bc: *at.BiquadCoeffs,
	bs: *at.BiquadState,
	bd: *const at.BiquadDesign,
	cmp: *at.Compressor,
	osc: *at.Oscillator,
	fbuf: *f32
): i32
	local e0: i32 = dsp.biquad_design(bc, bd)
	dsp.biquad_reset(bs, 2)
	local e1: i32 = dsp.biquad_process_f32(bc, bs, fbuf, 0x0000000200000010)
	local e2: i32 = dsp.comp_init(cmp, 48000)
	local e3: i32 = dsp.comp_process_f32(cmp, fbuf, 16, 2)
	local e4: i32 = dsp.osc_init(osc, 48000, 0, 0x43DC0000)
	local e5: i32 = dsp.osc_generate_f32(osc, fbuf, 16)
	return e0 + e1 + e2 + e3 + e4 + e5
end

export function check_spatial(
	sp: *const at.SpatialParams,
	so: *at.SpatialOut
): i32
	return dsp.spatial_compute(sp, 1, so)
end

export function check_mixer(
	m: *at.Mixer,
	cfg: *const at.MixerConfig,
	pdesc: *const at.PlayPcmDesc,
	fbuf: *f32,
	ibuf: *i16
): i32
	local e0: i32 = mx.init(m, cfg)
	local e1: i32 = mx.bus_configure(m, 1, 0, 0x3F800000)
	local h: u64 = mx.play_pcm(m, pdesc)
	local e2: i32 = mx.voice_set_gain(m, h, 0x3F000000, 16)
	local e3: i32 = mx.voice_set_pan(m, h, 0, 0)
	local e5: i32 = mx.voice_set_channel_gains(m, h, fbuf, 0)
	local e6: i32 = mx.voice_set_priority(m, h, 5)
	local e7: i32 = mx.voice_set_start_delay(m, h, 8)
	local qh: u64 = mx.find_quietest_voice(m)
	local r0: isize = mx.render_f32(m, fbuf, 32)
	local r1: isize = mx.render_i16(m, ibuf, 32)
	local e4: i32 = mx.voice_stop(m, h, 8)
	return e0 + e1 + e2 + e3 + e4 + e5 + e6 + e7
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified Milestone 3 Resampler, DSP, Mixer & SIMD FFI surface!"
fi

echo "=== 4. Generate Input Waveforms & Build Dual-Arch Runtime Verification ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math

tmp = sys.argv[1]
# 512 frames mono 44100 Hz 1 kHz sine for resampler SNR test (44100 -> 48000)
sine_441 = [math.sin(2.0 * math.pi * 1000.0 * i / 44100.0) for i in range(512)]
open(os.path.join(tmp, "sine441.f32"), "wb").write(struct.pack("<512f", *sine_441))

# 512 frames mono 48000 Hz sum of 500 Hz + 16000 Hz for biquad lowpass @ 2 kHz FFT verification
twotone = [0.5 * math.sin(2.0 * math.pi * 500.0 * i / 48000.0) + 0.5 * math.sin(2.0 * math.pi * 16000.0 * i / 48000.0) for i in range(512)]
open(os.path.join(tmp, "twotone.f32"), "wb").write(struct.pack("<512f", *twotone))
PY

cat > "$TMP/test_m3_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/pcm.hydro" as pcm
import "std/audio/resample.hydro" as rs
import "std/audio/dsp.hydro" as dsp
import "std/audio/mixer.hydro" as mx
import "std/audio/simd.hydro" as asimd

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

_write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let s_d @ abi.s0, s_l @ abi.s1, s_fd @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_d = a1
			s_l = a2
			a1 = a0
			a0 = sys.AT_FDCWD
			movi @a2, sys.O_WRCREAT
			movi @a3, 0x1A4
			sys_trap sys.SYS_OPENAT
			if r0 <s 0 then
				goto .wf_end
			end
			s_fd = r0
			a0 = s_fd
			a1 = s_d
			a2 = s_l
			sys_trap sys.SYS_WRITE
			a0 = s_fd
			sys_trap sys.SYS_CLOSE
		.wf_end:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rs_st: at.Resampler, rio: at.ResampleIO, bq_c: at.BiquadCoeffs, bq_s: at.BiquadState, bq_d: at.BiquadDesign, cmp: at.Compressor, rv: at.Reverb, osc: at.Oscillator, env: at.Adsr, mcfg: at.MixerConfig, mixer: at.Mixer, pdesc: at.PlayPcmDesc, pk: u32, _p0: u32, sq: u64), align 16
			// ---- Test 1: Resampler HIGH (16-tap Blackman-sinc) 44100 -> 48000 Hz ----
			addr_stack @a0, frame.rs_st
			movi @a1, 44100
			movi @a2, 48000
			a3 = 1
			invoke rs.init
			if r0 ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end
			addr_stack @a0, frame.rs_st
			addr.near @a1, rs_hist_buf
			a2 = 64
			movi @a3, (16 << 32) | at.ResampleQuality.HIGH
			invoke rs.configure
			if r0 ~= at.Status.OK then
				a0 = 11
				invoke _fail
			end
			addr.near @t0, vec_sine441
			mem64[stack + frame.rio + at.ResampleIO.src] = t0
			addr.near @t0, out_rs_buf
			mem64[stack + frame.rio + at.ResampleIO.dst] = t0
			movi @t0, 512
			mem32[stack + frame.rio + at.ResampleIO.src_frames] = t0
			movi @t0, 600
			mem32[stack + frame.rio + at.ResampleIO.dst_cap] = t0
			addr_stack @a0, frame.rs_st
			addr_stack @a1, frame.rio
			invoke rs.process_f32
			if r0 ~= at.Status.OK then
				a0 = 12
				invoke _fail
			end
			sv0 = mem32[stack + frame.rio + at.ResampleIO.dst_written]
			if sv0 <u 500 then
				a0 = 13
				invoke _fail
			end
			addr.near @a0, path_rs_out
			addr.near @a1, out_rs_buf
			a2 = sv0
			a2 <<= 2
			invoke _write_file

			// ---- Test 2: RBJ Biquad Lowpass @ 2000 Hz on (500 Hz + 16 kHz) ----
			t0 = at.FilterKind.LOWPASS
			mem32[stack + frame.bq_d + at.BiquadDesign.kind] = t0
			movi @t0, 48000
			mem32[stack + frame.bq_d + at.BiquadDesign.sample_rate] = t0
			movi @t0, 0x44FA0000 // 2000.0f
			mem32[stack + frame.bq_d + at.BiquadDesign.freq_f32] = t0
			movi @t0, 0x3F3504F3 // 0.70710678f (Butterworth Q)
			mem32[stack + frame.bq_d + at.BiquadDesign.q_f32] = t0
			t0 = 0
			mem32[stack + frame.bq_d + at.BiquadDesign.gain_db_f32] = t0
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_d
			invoke dsp.biquad_design
			if r0 ~= at.Status.OK then
				a0 = 20
				invoke _fail
			end
			addr_stack @a0, frame.bq_s
			a1 = 1
			invoke dsp.biquad_reset
			// Copy twotone into out_bq_buf
			addr.near @sv1, vec_twotone
			addr.near @sv2, out_bq_buf
			sv0 = 0
			while sv0 <u 512 do
				t0 = mem32[sv1 + sv0 * 4]
				mem32[sv2 + sv0 * 4] = t0
				sv0 += 1
			end
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_s
			addr.near @a2, out_bq_buf
			movi @a3, (1 << 32) | 512
			invoke dsp.biquad_process_f32
			if r0 ~= at.Status.OK then
				a0 = 21
				invoke _fail
			end
			addr.near @a0, path_bq_out
			addr.near @a1, out_bq_buf
			movi @a2, 2048
			invoke _write_file

			// ---- Test 3: Freeverb stereo reverb impulse + Compressor + Oscillator + ADSR ----
			movi @a0, 48000
			invoke dsp.reverb_query_bytes
			if r0 == 0 then
				a0 = 25
				invoke _fail
			end
			addr_stack @a0, frame.rv
			addr.near @a1, reverb_mem
			movi @a2, 262144
			movi @a3, 48000
			invoke dsp.reverb_init
			if r0 ~= at.Status.OK then
				a0 = 26
				invoke _fail
			end
			// Impulse at frame 0 (L=1.0, R=1.0), process 256 stereo frames
			addr.near @sv1, out_rs_buf
			sv0 = 0
			t0 = 0
			while sv0 <u 512 do
				mem32[sv1 + sv0 * 4] = t0
				sv0 += 1
			end
			movi @t0, 0x3F800000
			mem32[sv1 + 0] = t0
			mem32[sv1 + 4] = t0
			addr_stack @a0, frame.rv
			a1 = sv1
			a2 = 256
			invoke dsp.reverb_process_stereo_f32
			if r0 ~= at.Status.OK then
				a0 = 27
				invoke _fail
			end
			// Oscillator (440 Hz sine) + ADSR
			addr_stack @a0, frame.osc
			movi @a1, 48000
			a2 = at.WaveKind.SINE
			movi @a3, 0x43DC0000
			invoke dsp.osc_init
			addr_stack @a0, frame.osc
			addr.near @a1, out_rs_buf
			a2 = 128
			invoke dsp.osc_generate_f32
			if r0 ~= at.Status.OK then
				a0 = 28
				invoke _fail
			end
			addr_stack @a0, frame.env
			movi @a1, 48000
			movi @a2, (0x41200000 << 32) | 0x41200000 // atk=10ms, dec=10ms
			movi @a3, (0x41200000 << 32) | 0x3F000000 // sus=0.5, rel=10ms
			invoke dsp.adsr_init
			addr_stack @a0, frame.env
			invoke dsp.adsr_trigger
			addr_stack @a0, frame.env
			addr.near @a1, out_rs_buf
			a2 = 128
			a3 = 1
			invoke dsp.adsr_process_f32
			if r0 ~= at.Status.OK then
				a0 = 29
				invoke _fail
			end

			// ---- Test 4: Zero-Cap Multi-Voice (256-voice stress!) & Multi-Bus DAG Mixer ----
			movi @t0, 48000
			mem32[stack + frame.mcfg + at.MixerConfig.sample_rate] = t0
			t0 = 2
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0
			t0 = 256
			mem32[stack + frame.mcfg + at.MixerConfig.voice_cap] = t0
			t0 = 4
			mem32[stack + frame.mcfg + at.MixerConfig.bus_cap] = t0
			addr.near @t0, mixer_voices
			mem64[stack + frame.mcfg + at.MixerConfig.voices] = t0
			addr.near @t0, mixer_buses
			mem64[stack + frame.mcfg + at.MixerConfig.buses] = t0
			addr.near @t0, mixer_work
			mem64[stack + frame.mcfg + at.MixerConfig.work_buf] = t0
			movi @t0, 16384
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 30
				invoke _fail
			end
			// Configure bus 1 -> parent 0, bus 2 -> parent 1 (3-level DAG!), reject cyclic bus 1 -> parent 2
			addr_stack @a0, frame.mixer
			a1 = 1
			a2 = 2
			movi @a3, 0x3F800000
			invoke mx.bus_configure
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 31
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 1
			a2 = 0
			movi @a3, 0x3F800000
			invoke mx.bus_configure
			addr_stack @a0, frame.mixer
			a1 = 2
			a2 = 1
			movi @a3, 0x3F800000
			invoke mx.bus_configure
			// Turn off limiter to verify exact additive sum across 256 voices!
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags

			// Fill 64 mono f32 samples = +1.0f in pcm_dc_buf
			addr.near @sv1, pcm_dc_buf
			sv0 = 0
			movi @t0, 0x3F800000
			while sv0 <u 64 do
				mem32[sv1 + sv0 * 4] = t0
				sv0 += 1
			end
			// Spawn ALL 256 voices on bus 2, each with gain = 1/512 (0x3B000000), pan=0 LINEAR (0.5 each? Wait: LINEAR pan=0 -> L=0.5, R=0.5 or 1.0? Use 1/256 and check finite exact!)
			mem64[stack + frame.pdesc + at.PlayPcmDesc.data] = sv1
			t0 = 64
			mem64[stack + frame.pdesc + at.PlayPcmDesc.frames] = t0
			movi @t0, 48000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.sample_rate] = t0
			t0 = 1
			mem32[stack + frame.pdesc + at.PlayPcmDesc.channels] = t0
			t0 = at.SampleFormat.F32
			mem32[stack + frame.pdesc + at.PlayPcmDesc.format] = t0
			t0 = 2
			mem32[stack + frame.pdesc + at.PlayPcmDesc.bus_id] = t0
			movi @t0, 0x3B800000 // 1/256 = 0.00390625f
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pan_f32] = t0
			movi @t0, 0x3F800000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pitch_f32] = t0
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.loop_count] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_start] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_end] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.resampler] = t0

			sv0 = 0
			while sv0 <u 256 do
				addr_stack @a0, frame.mixer
				addr_stack @a1, frame.pdesc
				invoke mx.play_pcm
				if r0 == 0 then
					a0 = 32
					invoke _fail
				end
				sv2 = r0
				sv0 += 1
			end
			// 257th voice must return 0 (all 256 active)
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 ~= 0 then
				a0 = 33
				invoke _fail
			end
			// Active count == 256
			addr_stack @a0, frame.mixer
			invoke mx.active_voice_count
			if r0 ~= 256 then
				a0 = 34
				invoke _fail
			end
			// Render 32 stereo frames (64 floats) -> dump to file
			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 32
			invoke mx.render_f32
			if r0 ~= 32 then
				a0 = 35
				invoke _fail
			end
			addr.near @a0, path_mx_out
			addr.near @a1, out_mx_buf
			a2 = 256
			invoke _write_file

			// Render remaining 32 frames via render_i16 (all 256 voices finish cleanly!)
			addr_stack @a0, frame.mixer
			addr.near @a1, out_i16_buf
			a2 = 32
			invoke mx.render_i16
			if r0 ~= 32 then
				a0 = 36
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			invoke mx.active_voice_count
			if r0 ~= 0 then
				a0 = 37
				invoke _fail
			end
			// Stale handle sv2 must return 0 on voice_is_active
			addr_stack @a0, frame.mixer
			a1 = sv2
			invoke mx.voice_is_active
			if r0 ~= 0 then
				a0 = 38
				invoke _fail
			end

			// ---- Test 5: SIMD vs Scalar parity (unaligned count=19, NaN/+Inf in f32_to_i16 & peak_sumsq) ----
			addr.near @sv1, vec_twotone
			addr.near @sv2, simd_a
			addr.near @sv3, simd_b
			sv0 = 0
			while sv0 <u 19 do
				t0 = mem32[sv1 + sv0 * 4]
				mem32[sv2 + sv0 * 4] = t0
				mem32[sv3 + sv0 * 4] = t0
				sv0 += 1
			end
			// mix_add_f32 parity (gain = 0.5)
			a0 = sv2
			a1 = sv1
			a2 = 19
			movi @a3, 0x3F000000
			invoke asimd.mix_add_f32
			a0 = sv3
			a1 = sv1
			a2 = 19
			movi @a3, 0x3F000000
			invoke pcm.mix_add_f32
			sv0 = 0
			while sv0 <u 19 do
				t0 = mem32[sv2 + sv0 * 4]
				t1 = mem32[sv3 + sv0 * 4]
				if t0:32 ~= t1:32 then
					a0 = 40
					invoke _fail
				end
				sv0 += 1
			end
			// f32_to_i16 parity including NaN/+Inf/-Inf/+2.0/-2.0
			movi @t0, 0x7FC00000
			mem32[sv2 + 0] = t0
			movi @t0, 0x7F800000
			mem32[sv2 + 4] = t0
			movi @t0, 0xFF800000
			mem32[sv2 + 8] = t0
			addr.near @a0, out_i16_buf
			a1 = sv2
			a2 = 19
			invoke asimd.f32_to_i16
			addr.near @a0, out_i16_ref
			a1 = sv2
			a2 = 19
			a3 = at.SampleFormat.I16
			invoke pcm.from_f32
			addr.near @sv1, out_i16_buf
			addr.near @sv3, out_i16_ref
			sv0 = 0
			while sv0 <u 19 do
				t0 = smem16[sv1 + sv0 * 2]
				t1 = smem16[sv3 + sv0 * 2]
				if t0 ~= t1 then
					a0 = 41
					invoke _fail
				end
				sv0 += 1
			end
			// peak_sumsq_f32 ignoring NaN at index 0 -> peak must be 0.5f on [NaN, 0.5f, -0.25f]
			movi @t0, 0x7FC00000
			mem32[sv2 + 0] = t0
			movi @t0, 0x3F000000
			mem32[sv2 + 4] = t0
			movi @t0, 0xBE800000
			mem32[sv2 + 8] = t0
			a0 = sv2
			a1 = 3
			addr_stack @a2, frame.pk
			addr_stack @a3, frame.sq
			invoke asimd.peak_sumsq_f32
			t0 = mem32[stack + frame.pk]
			movi @t1, 0x3F000000
			if t0:32 ~= t1:32 then
				a0 = 42
				invoke _fail
			end

			// ---- Test 6: dsp.spatial_compute ----
			invoke _test_spatial_compute

			// ---- Test 7: Multichannel Mixer (5.1, 7.1.4, 2D mono, priority, start_delay) ----
			invoke _test_multich_mixer

			// ---- Test 8: simd.mix_chan_gains_f32 (SSE2/NEON + AVX2 when supported) ----
			invoke _test_simd_chan_gains

			// ---- Test 9: NaN / +-Inf injection & finite recovery across all 5 DSP processors ----
			invoke _test_nan_recovery

			a0 = 0
			invoke _fail
		end
		ret
	end

_test_spatial_compute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0
		let sv_out @ abi.s0
		frame save abi.lr, abi.s0, locals(sp: at.SpatialParams, so: at.SpatialOut), align 16
			// Negative / invalid input checks
			a0 = 0
			a1 = at.AttenuationModel.INVERSE
			addr_stack @a2, frame.so
			invoke dsp.spatial_compute
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 50
				invoke _fail
			end
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			a2 = 0
			invoke dsp.spatial_compute
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 51
				invoke _fail
			end
			addr_stack @a0, frame.sp
			a1 = 4
			addr_stack @a2, frame.so
			invoke dsp.spatial_compute
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 52
				invoke _fail
			end

			// Common listener at (0,0,0), fwd = (0,0,-1) => right = (+1,0,0)
			// ref_dist = 2.0, max_dist = 10.0, rolloff = 1.0
			t0 = 0
			mem32[stack + frame.sp + at.SpatialParams.src_y] = t0
			mem32[stack + frame.sp + at.SpatialParams.src_z] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_x] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_y] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_z] = t0
			mem32[stack + frame.sp + at.SpatialParams.fwd_x] = t0
			mem32[stack + frame.sp + at.SpatialParams.fwd_y] = t0
			movi @t0, 0xBF800000 // -1.0f
			mem32[stack + frame.sp + at.SpatialParams.fwd_z] = t0
			movi @t0, 0x40000000 // 2.0f
			mem32[stack + frame.sp + at.SpatialParams.ref_dist] = t0
			movi @t0, 0x41200000 // 10.0f
			mem32[stack + frame.sp + at.SpatialParams.max_dist] = t0
			movi @t0, 0x3F800000 // 1.0f
			mem32[stack + frame.sp + at.SpatialParams.rolloff] = t0

			addr.near @sv_out, spatial_out_buf

			// Case 0..3: src = (+4, 0, 0) across NONE, INVERSE, LINEAR, EXPONENTIAL
			movi @t0, 0x40800000 // +4.0f
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0

			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.NONE
			a2 = sv_out
			invoke dsp.spatial_compute
			if r0 ~= at.Status.OK then
				a0 = 53
				invoke _fail
			end
			sv_out += 16

			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			a2 = sv_out
			invoke dsp.spatial_compute
			if r0 ~= at.Status.OK then
				a0 = 54
				invoke _fail
			end
			sv_out += 16

			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.LINEAR
			a2 = sv_out
			invoke dsp.spatial_compute
			if r0 ~= at.Status.OK then
				a0 = 55
				invoke _fail
			end
			sv_out += 16

			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.EXPONENTIAL
			a2 = sv_out
			invoke dsp.spatial_compute
			if r0 ~= at.Status.OK then
				a0 = 56
				invoke _fail
			end
			sv_out += 16

			// Case 4: src = (-4, 0, 0) -> left (pan = -1.0)
			movi @t0, 0xC0800000 // -4.0f
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			a2 = sv_out
			invoke dsp.spatial_compute
			sv_out += 16

			// Case 5: src = (0, 0, -4) -> straight ahead (pan = 0.0)
			t0 = 0
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			movi @t0, 0xC0800000 // -4.0f
			mem32[stack + frame.sp + at.SpatialParams.src_z] = t0
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			a2 = sv_out
			invoke dsp.spatial_compute
			sv_out += 16

			// Case 6: src = (0.5, 0, 0) -> dist < ref_dist clamped to ref_dist (gain = 1.0)
			movi @t0, 0x3F000000 // 0.5f
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			t0 = 0
			mem32[stack + frame.sp + at.SpatialParams.src_z] = t0
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			a2 = sv_out
			invoke dsp.spatial_compute
			sv_out += 16

			// Case 7: src = (20.0, 0, 0) -> dist > max_dist clamped to max_dist (LINEAR gain = 0.0)
			movi @t0, 0x41A00000 // 20.0f
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.LINEAR
			a2 = sv_out
			invoke dsp.spatial_compute

			// Write 8 * 16 = 128 bytes
			addr.near @a0, path_spatial_out
			addr.near @a1, spatial_out_buf
			a2 = 128
			invoke _write_file
		end
		ret
	end

_test_multich_mixer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(mcfg: at.MixerConfig, mixer: at.Mixer, pdesc: at.PlayPcmDesc), align 16
			// ---- 7a: 6ch (5.1) 2D mono voice (chan_gains == 0 -> FL/FR only, ch 2..5 == 0.0) ----
			movi @t0, 48000
			mem32[stack + frame.mcfg + at.MixerConfig.sample_rate] = t0
			t0 = 6
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0
			t0 = 8
			mem32[stack + frame.mcfg + at.MixerConfig.voice_cap] = t0
			t0 = 4
			mem32[stack + frame.mcfg + at.MixerConfig.bus_cap] = t0
			addr.near @t0, mixer_voices
			mem64[stack + frame.mcfg + at.MixerConfig.voices] = t0
			addr.near @t0, mixer_buses
			mem64[stack + frame.mcfg + at.MixerConfig.buses] = t0
			addr.near @t0, mixer_work
			mem64[stack + frame.mcfg + at.MixerConfig.work_buf] = t0
			movi @t0, 16384
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 60
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags
			addr_stack @a0, frame.mixer
			a1 = 1
			a2 = 0
			movi @a3, 0x3F800000
			invoke mx.bus_configure

			addr.near @t0, pcm_dc_buf
			mem64[stack + frame.pdesc + at.PlayPcmDesc.data] = t0
			t0 = 64
			mem64[stack + frame.pdesc + at.PlayPcmDesc.frames] = t0
			movi @t0, 48000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.sample_rate] = t0
			t0 = 1
			mem32[stack + frame.pdesc + at.PlayPcmDesc.channels] = t0
			t0 = at.SampleFormat.F32
			mem32[stack + frame.pdesc + at.PlayPcmDesc.format] = t0
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.bus_id] = t0
			movi @t0, 0x3F800000 // 1.0f
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pan_f32] = t0
			movi @t0, 0x3F800000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.pitch_f32] = t0
			t0 = 0
			mem32[stack + frame.pdesc + at.PlayPcmDesc.loop_count] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_start] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.loop_end] = t0
			mem64[stack + frame.pdesc + at.PlayPcmDesc.resampler] = t0

			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 == 0 then
				a0 = 61
				invoke _fail
			end
			sv0 = r0
			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 8
			invoke mx.render_f32
			if r0 ~= 8 then
				a0 = 62
				invoke _fail
			end
			addr.near @a0, path_mx_51_2d
			addr.near @a1, out_mx_buf
			a2 = 192 // 8 * 6 * 4
			invoke _write_file

			// ---- 7b: 6ch (5.1) spatial voice + aux send + gain ramp + NaN sanitization ----
			// Reject unknown non-zero flags
			addr_stack @a0, frame.mixer
			a1 = sv0
			addr.near @a2, ch_gains_6
			a3 = 1
			invoke mx.voice_set_channel_gains
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 63
				invoke _fail
			end
			// Set gains: [0.1, 0.2, 0.3, NaN, 0.5, 0.6]
			addr.near @sv1, ch_gains_6
			movi @t0, 0x3DCCCCCD // 0.1f
			mem32[sv1 + 0] = t0
			movi @t0, 0x3E4CCCCD // 0.2f
			mem32[sv1 + 4] = t0
			movi @t0, 0x3E99999A // 0.3f
			mem32[sv1 + 8] = t0
			movi @t0, 0x7FC00000 // NaN -> must sanitize to 0.0f
			mem32[sv1 + 12] = t0
			movi @t0, 0x3F000000 // 0.5f
			mem32[sv1 + 16] = t0
			movi @t0, 0x3F19999A // 0.6f
			mem32[sv1 + 20] = t0

			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = sv1
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 64
				invoke _fail
			end
			// Set initial gain = 0.5, ramp to 1.0 over 4 frames, aux bus 1 send = 0.5
			addr_stack @a0, frame.mixer
			a1 = sv0
			movi @a2, 0x3F000000 // 0.5f
			a3 = 0
			invoke mx.voice_set_gain
			addr_stack @a0, frame.mixer
			a1 = sv0
			movi @a2, 0x3F800000 // 1.0f
			a3 = 4
			invoke mx.voice_set_gain
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 1
			movi @a3, 0x3F000000 // 0.5f aux send
			invoke mx.voice_set_aux

			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 8
			invoke mx.render_f32
			if r0 ~= 8 then
				a0 = 65
				invoke _fail
			end
			addr.near @a0, path_mx_51_sp
			addr.near @a1, out_mx_buf
			a2 = 192
			invoke _write_file

			// ---- 7c: 12ch (7.1.4) spatial voice ----
			t0 = 12
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 66
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags
			addr.near @sv1, ch_gains_12
			movi @t0, 0x3D4CCCCD // 0.05
			mem32[sv1 + 0] = t0
			movi @t0, 0x3DCCCCCD // 0.10
			mem32[sv1 + 4] = t0
			movi @t0, 0x3E19999A // 0.15
			mem32[sv1 + 8] = t0
			movi @t0, 0x3E4CCCCD // 0.20
			mem32[sv1 + 12] = t0
			movi @t0, 0x3E800000 // 0.25
			mem32[sv1 + 16] = t0
			movi @t0, 0x3E99999A // 0.30
			mem32[sv1 + 20] = t0
			movi @t0, 0x3EB33333 // 0.35
			mem32[sv1 + 24] = t0
			movi @t0, 0x3ECCCCCD // 0.40
			mem32[sv1 + 28] = t0
			movi @t0, 0x3EE66666 // 0.45
			mem32[sv1 + 32] = t0
			movi @t0, 0x3F000000 // 0.50
			mem32[sv1 + 36] = t0
			movi @t0, 0x3F0CCCCD // 0.55
			mem32[sv1 + 40] = t0
			movi @t0, 0x3F19999A // 0.60
			mem32[sv1 + 44] = t0

			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv0 = r0
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = sv1
			a3 = 0
			invoke mx.voice_set_channel_gains
			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 4
			invoke mx.render_f32
			if r0 ~= 4 then
				a0 = 67
				invoke _fail
			end
			addr.near @a0, path_mx_714_sp
			addr.near @a1, out_mx_buf
			a2 = 192 // 4 * 12 * 4
			invoke _write_file

			// ---- 7d: voice_set_priority + find_quietest_voice ----
			// Reuse mixer (stop sv0 first)
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 0
			invoke mx.voice_stop

			// v0: gain=0.1, priority=10
			movi @t0, 0x3DCCCCCD
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv0 = r0
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 10
			invoke mx.voice_set_priority
			if r0 ~= at.Status.OK then
				a0 = 68
				invoke _fail
			end

			// v1: gain=0.9, priority=2
			movi @t0, 0x3F666666
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv1 = r0
			addr_stack @a0, frame.mixer
			a1 = sv1
			a2 = 2
			invoke mx.voice_set_priority

			// v2: gain=0.5, priority=2
			movi @t0, 0x3F000000
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv2 = r0
			addr_stack @a0, frame.mixer
			a1 = sv2
			a2 = 2
			invoke mx.voice_set_priority

			// Must pick v2 (prio 2, gain 0.5 < 0.9)
			addr_stack @a0, frame.mixer
			invoke mx.find_quietest_voice
			if r0 ~= sv2 then
				a0 = 69
				invoke _fail
			end
			// Stop v2 -> must pick v1 (prio 2 < prio 10 despite gain 0.9 > 0.1)
			addr_stack @a0, frame.mixer
			a1 = sv2
			a2 = 0
			invoke mx.voice_stop
			addr_stack @a0, frame.mixer
			invoke mx.find_quietest_voice
			if r0 ~= sv1 then
				a0 = 70
				invoke _fail
			end
			// Stop v1 -> must pick v0
			addr_stack @a0, frame.mixer
			a1 = sv1
			a2 = 0
			invoke mx.voice_stop
			addr_stack @a0, frame.mixer
			invoke mx.find_quietest_voice
			if r0 ~= sv0 then
				a0 = 71
				invoke _fail
			end

			// ---- 7e: voice_set_start_delay (max_blk=16, delay=20 -> >blk then <blk) ----
			t0 = 1
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0
			t0 = 2
			mem32[stack + frame.mcfg + at.MixerConfig.bus_cap] = t0
			t0 = 48 // (2+1)*1 * 16 = 48 -> max_blk = 16
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 72
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags
			movi @t0, 0x3F800000 // 1.0f
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv0 = r0
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 20
			invoke mx.voice_set_start_delay
			if r0 ~= at.Status.OK then
				a0 = 73
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 32
			invoke mx.render_f32
			if r0 ~= 32 then
				a0 = 74
				invoke _fail
			end
			addr.near @a0, path_mx_delay
			addr.near @a1, out_mx_buf
			a2 = 128 // 32 * 4
			invoke _write_file

			// ---- 7f: Block-size invariance for start_delay=20 + 24-frame gain ramp (max_blk=16 vs max_blk=32) ----
			// Also test invalid handle / flags and clearing chan_gains with 0
			addr_stack @a0, frame.mixer
			movi @a1, 0xDEADBEEF
			a2 = 0
			a3 = 0
			invoke mx.voice_set_channel_gains
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 75
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			movi @a1, 0xDEADBEEF
			a2 = 5
			invoke mx.voice_set_priority
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 75
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			movi @a1, 0xDEADBEEF
			a2 = 5
			invoke mx.voice_set_start_delay
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 75
				invoke _fail
			end

			// Render with max_blk = 16 into out_mx_buf
			t0 = 48 // (2+1)*1 * 16
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags
			movi @t0, 0x3F000000 // start gain = 0.5f
			mem32[stack + frame.pdesc + at.PlayPcmDesc.gain_f32] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv0 = r0
			// Reject non-zero flags on voice_set_channel_gains, then clear with 0
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 0
			a3 = 1
			invoke mx.voice_set_channel_gains
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 76
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 0
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 76
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 20
			invoke mx.voice_set_start_delay
			addr_stack @a0, frame.mixer
			a1 = sv0
			movi @a2, 0x3F800000 // target = 1.0f
			a3 = 24
			invoke mx.voice_set_gain
			addr_stack @a0, frame.mixer
			addr.near @a1, out_mx_buf
			a2 = 32
			invoke mx.render_f32
			if r0 ~= 32 then
				a0 = 77
				invoke _fail
			end

			// Render identical scenario with max_blk = 32 into out_i16_buf
			t0 = 96 // (2+1)*1 * 32
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			sv0 = r0
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = 20
			invoke mx.voice_set_start_delay
			addr_stack @a0, frame.mixer
			a1 = sv0
			movi @a2, 0x3F800000
			a3 = 24
			invoke mx.voice_set_gain
			addr_stack @a0, frame.mixer
			addr.near @a1, out_i16_buf
			a2 = 32
			invoke mx.render_f32
			if r0 ~= 32 then
				a0 = 78
				invoke _fail
			end
			// Verify frame 0..31 bit-for-bit identical between max_blk=16 and max_blk=32
			// and frame 20 == 0.5f (0x3F000000), frame 0..19 == 0.0f
			sv1 = 0
			while sv1 <u 128 do
				addr.near @a0, out_mx_buf
				addr.near @a1, out_i16_buf
				t0 = mem32[a0 + sv1]
				t1 = mem32[a1 + sv1]
				if t0:32 ~= t1:32 then
					a0 = 79
					invoke _fail
				end
				sv1 += 4
			end
			addr.near @a0, out_mx_buf
			t0 = mem32[a0 + 80] // frame 20
			movi @t1, 0x3F000000 // exact 0.5f (ramp did NOT advance during silent prefix!)
			if t0:32 ~= t1:32 then
				a0 = 79
				invoke _fail
			end
		end
		ret
	end

_test_simd_chan_gains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv_ch @ abi.s0, sv_f @ abi.s1, sv_c @ abi.s2, sv_i @ abi.s3, sv_avx2 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// Guard checks: null pointers & zero frames/channels must return cleanly
			a0 = 0
			addr.near @a1, vec_twotone
			addr.near @a2, ch_gains_12
			movi @a3, (6 << 32) | 4
			invoke asimd.mix_chan_gains_f32
			addr.near @a0, simd_a
			a1 = 0
			addr.near @a2, ch_gains_12
			movi @a3, (6 << 32) | 4
			invoke asimd.mix_chan_gains_f32
			addr.near @a0, simd_a
			addr.near @a1, vec_twotone
			a2 = 0
			movi @a3, (6 << 32) | 4
			invoke asimd.mix_chan_gains_f32
			addr.near @a0, simd_a
			addr.near @a1, vec_twotone
			addr.near @a2, ch_gains_12
			movi @a3, (6 << 32) | 0
			invoke asimd.mix_chan_gains_f32
			addr.near @a0, simd_a
			addr.near @a1, vec_twotone
			addr.near @a2, ch_gains_12
			a3 = 4
			invoke asimd.mix_chan_gains_f32

			// Detect AVX2 + FMA3 on x86_64
			sv_avx2 = 0
			if_arch x86_64
				push rbx
				mov eax, 1
				xor ecx, ecx
				cpuid
				and ecx, 0x18001000
				cmp ecx, 0x18001000
				jne .no_avx2
				xor ecx, ecx
				xgetbv
				and eax, 6
				cmp eax, 6
				jne .no_avx2
				mov eax, 7
				xor ecx, ecx
				cpuid
				test ebx, 0x20
				jz .no_avx2
				mov @sv_avx2, 1
				.no_avx2:
				pop rbx
			elseif_arch aarch64
				mov @sv_avx2, 0
			end

			// Fill 12 exact dyadic gains in ch_gains_12 so FMA & mul+add are bit-identical
			addr.near @a0, ch_gains_12
			movi @t0, 0x3F000000 // 0.5
			mem32[a0 + 0] = t0
			movi @t0, 0x3E800000 // 0.25
			mem32[a0 + 4] = t0
			movi @t0, 0xBF000000 // -0.5
			mem32[a0 + 8] = t0
			movi @t0, 0x3E000000 // 0.125
			mem32[a0 + 12] = t0
			movi @t0, 0x3F400000 // 0.75
			mem32[a0 + 16] = t0
			movi @t0, 0x3F800000 // 1.0
			mem32[a0 + 20] = t0
			movi @t0, 0xBE800000 // -0.25
			mem32[a0 + 24] = t0
			movi @t0, 0x3EC00000 // 0.375
			mem32[a0 + 28] = t0
			movi @t0, 0x3D800000 // 0.0625
			mem32[a0 + 32] = t0
			movi @t0, 0xBF400000 // -0.75
			mem32[a0 + 36] = t0
			movi @t0, 0x3F200000 // 0.625
			mem32[a0 + 40] = t0
			movi @t0, 0xBE000000 // -0.125
			mem32[a0 + 44] = t0

			// Fill 33 exact dyadic gains in ch_gains_12 (repeating 12-entry pattern -> covers AVX2 16/8/4/1 tails!)
			sv_c = 12
			while sv_c <u 33 do
				a2 = sv_c
				a2 -= 12
				a2 <<= 2
				a3 = sv_c
				a3 <<= 2
				addr.near @a0, ch_gains_12
				t0 = mem32[a0 + a2]
				mem32[a0 + a3] = t0:32
				sv_c += 1
			end

			// Test channel counts: 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 13, 16, 17, 33 with 5 frames each
			sv_i = 0
			while sv_i <u 14 do
				addr.near @t0, test_ch_counts
				t1 = sv_i
				t1 <<= 2
				sv_ch = mem32[t0 + t1]

				// Initialize simd_a (SIMD), simd_b (scalar ref), simd_c (AVX2) with 0.25f
				t0 = 5
				t1 = sv_ch
				t1 *= t0
				t1 <<= 2
				sv_c = 0
				movi @t0, 0x3E800000 // 0.25f
				while sv_c <u t1 do
					addr.near @a0, simd_a
					mem32[a0 + sv_c] = t0
					addr.near @a0, simd_b
					mem32[a0 + sv_c] = t0
					addr.near @a0, simd_c
					mem32[a0 + sv_c] = t0
					sv_c += 4
				end

				// 1. Run baseline SIMD (SSE2 / NEON)
				addr.near @a0, simd_a
				addr.near @a1, pcm_dc_buf // +1.0f frames
				addr.near @a2, ch_gains_12
				a3 = sv_ch
				a3 <<= 32
				t0 = 5
				a3 |= t0
				invoke asimd.mix_chan_gains_f32

				// 2. Run AVX2+FMA3 when supported on x86_64
				if sv_avx2 ~= 0 then
					addr.near @a0, simd_c
					addr.near @a1, pcm_dc_buf
					addr.near @a2, ch_gains_12
					a3 = sv_ch
					a3 <<= 32
					t0 = 5
					a3 |= t0
					invoke _call_mix_chan_gains_avx2
				end

				// 3. Run scalar reference into simd_b
				sv_f = 0
				while sv_f <u 5 do
					addr.near @a1, pcm_dc_buf
					t1 = sv_f
					t1 <<= 2
					t0 = mem32[a1 + t1]
					sv_c = 0
					while sv_c <u sv_ch do
						addr.near @a2, ch_gains_12
						a3 = sv_c
						a3 <<= 2
						t1 = mem32[a2 + a3]
						a3 = sv_f
						a3 *= sv_ch
						a3 += sv_c
						a3 <<= 2
						addr.near @a1, simd_b
						r0 = mem32[a1 + a3]
						if_arch aarch64
							fmov s0, @t0:32
							fmov s1, @t1:32
							fmov s2, @r0:32
							fmul s0, s0, s1
							fadd s2, s2, s0
							fmov @r0:32, s2
						elseif_arch x86_64
							movd xmm0, @t0:32
							movd xmm1, @t1:32
							movd xmm2, @r0:32
							mulss xmm0, xmm1
							addss xmm2, xmm0
							movd @r0:32, xmm2
						end
						mem32[a1 + a3] = r0:32
						sv_c += 1
					end
					sv_f += 1
				end

				// 4. Compare bit-for-bit
				t0 = 5
				t1 = sv_ch
				t1 *= t0
				t1 <<= 2
				sv_c = 0
				while sv_c <u t1 do
					addr.near @a0, simd_a
					addr.near @a1, simd_b
					t0 = mem32[a0 + sv_c]
					r0 = mem32[a1 + sv_c]
					if t0:32 ~= r0:32 then
						a0 = 80
						invoke _fail
					end
					if sv_avx2 ~= 0 then
						addr.near @a2, simd_c
						t0 = mem32[a2 + sv_c]
						if t0:32 ~= r0:32 then
							a0 = 81
							invoke _fail
						end
					end
					sv_c += 4
				end

				sv_i += 1
			end
		end
		ret
	end

_fill_mixed_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		a2 = 0
		while a1 ~= 0 do
			addr.near @t0, mixed_f32
			t1 = a2
			t1 <<= 2
			t0 = mem32[t0 + t1]
			mem32[a0] = t0:32
			a0 += 4
			a2 += 1
			a2 &= 7
			a1 -= 1
		end
		ret
	end

_fill_const_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
		movi @t0, 0x3F000000
		while a1 ~= 0 do
			mem32[a0] = t0:32
			a0 += 4
			a1 -= 1
		end
		ret
	end

_fill_alt_fltmax_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		movi @t0, 0x7F7FFFFF
		movi @t1, 0xFF7FFFFF
		a2 = a1
		while a2 >=u 2 do
			mem32[a0] = t0:32
			mem32[a0 + 4] = t1:32
			a0 += 8
			a2 -= 2
		end
		if a2 ~= 0 then
			mem32[a0] = t0:32
		end
		ret
	end

_fill_alt_fltmax_stereo_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		movi @t0, 0x7F7FFFFF
		movi @t1, 0xFF7FFFFF
		a2 = a1
		while a2 >=u 2 do
			mem32[a0] = t0:32
			mem32[a0 + 4] = t0:32
			mem32[a0 + 8] = t1:32
			mem32[a0 + 12] = t1:32
			a0 += 16
			a2 -= 2
		end
		if a2 ~= 0 then
			mem32[a0] = t0:32
			mem32[a0 + 4] = t0:32
		end
		ret
	end

_all_finite_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a2 = 1
		while a1 ~= 0 do
			t0 = mem32[a0]
			t0 &= 0x7FFFFFFF
			movi @t1, 0x7F800000
			if t0 >=u t1 then
				a2 = 0
				a1 = 0
			else
				a0 += 4
				a1 -= 1
			end
		end
		r0 = a2
		ret
	end

_has_nonzero_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		a2 = 0
		while a1 ~= 0 do
			t0 = mem32[a0]
			t0 &= 0x7FFFFFFF
			if t0 ~= 0 then
				a2 = 1
				a1 = 0
			else
				a0 += 4
				a1 -= 1
			end
		end
		r0 = a2
		ret
	end

_all_finite_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a2 = 1
		while a1 ~= 0 do
			t0 = mem64[a0]
			movi @t1, 0x7FFFFFFFFFFFFFFF
			t0 &= t1
			movi @t1, 0x7FF0000000000000
			if t0 >=u t1 then
				a2 = 0
				a1 = 0
			else
				a0 += 8
				a1 -= 1
			end
		end
		r0 = a2
		ret
	end

_check_finite_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_code @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_code = a2
			invoke _all_finite_f32
			if r0 == 0 then
				a0 = sv_code
				invoke _fail
			end
		end
		ret
	end

_check_nonzero_finite_f32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_p @ abi.s0, sv_n @ abi.s1, sv_code @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			sv_p = a0
			sv_n = a1
			sv_code = a2
			invoke _all_finite_f32
			if r0 == 0 then
				a0 = sv_code
				invoke _fail
			end
			a0 = sv_p
			a1 = sv_n
			invoke _has_nonzero_f32
			if r0 == 0 then
				a0 = sv_code
				invoke _fail
			end
		end
		ret
	end

_check_finite_f64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sv_code @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv_code = a2
			invoke _all_finite_f64
			if r0 == 0 then
				a0 = sv_code
				invoke _fail
			end
		end
		ret
	end

_check_finite_bits32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = a0
			t0 &= 0x7FFFFFFF
			movi @t1, 0x7F800000
			if t0 >=u t1 then
				a0 = a1
				invoke _fail
			end
		end
		ret
	end

_check_finite_bits64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = a0
			movi @t1, 0x7FFFFFFFFFFFFFFF
			t0 &= t1
			movi @t1, 0x7FF0000000000000
			if t0 >=u t1 then
				a0 = a1
				invoke _fail
			end
		end
		ret
	end

_test_nan_recovery:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(bq_c: at.BiquadCoeffs, bq_s: at.BiquadState, bq_d: at.BiquadDesign, cmp: at.Compressor, dl: at.DelayLine, rv: at.Reverb, sp: at.SpatialParams, so: at.SpatialOut, rv_bytes: u64), align 16
			// ---- 9a: biquad_process_f32 ----
			t0 = at.FilterKind.LOWPASS
			mem32[stack + frame.bq_d + at.BiquadDesign.kind] = t0
			movi @t0, 48000
			mem32[stack + frame.bq_d + at.BiquadDesign.sample_rate] = t0
			movi @t0, 0x44FA0000
			mem32[stack + frame.bq_d + at.BiquadDesign.freq_f32] = t0
			movi @t0, 0x3F3504F3
			mem32[stack + frame.bq_d + at.BiquadDesign.q_f32] = t0
			t0 = 0
			mem32[stack + frame.bq_d + at.BiquadDesign.gain_db_f32] = t0
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_d
			invoke dsp.biquad_design
			if r0 ~= at.Status.OK then
				a0 = 90
				invoke _fail
			end
			movi @t0, 0x7FF8000000000000 // NaN state
			mem64[stack + frame.bq_s + at.BiquadState.z1] = t0
			movi @t0, 0x7FF0000000000000 // +Inf state
			mem64[stack + frame.bq_s + at.BiquadState.z2] = t0
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_mixed_f32
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_s
			addr.near @a2, out_bq_buf
			movi @a3, (1 << 32) | 8
			invoke dsp.biquad_process_f32
			if r0 ~= at.Status.OK then
				a0 = 91
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 92
			invoke _check_finite_f32
			addr_stack @a0, frame.bq_s
			a1 = 2
			a2 = 93
			invoke _check_finite_f64
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_const_f32
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_s
			addr.near @a2, out_bq_buf
			movi @a3, (1 << 32) | 8
			invoke dsp.biquad_process_f32
			if r0 ~= at.Status.OK then
				a0 = 94
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 95
			invoke _check_nonzero_finite_f32
			addr_stack @a0, frame.bq_s
			a1 = 2
			a2 = 96
			invoke _check_finite_f64

			// ---- 9b: comp_process_f32 ----
			addr_stack @a0, frame.cmp
			movi @a1, 48000
			invoke dsp.comp_init
			if r0 ~= at.Status.OK then
				a0 = 97
				invoke _fail
			end
			movi @t0, 0x7FC00000 // NaN env state
			mem32[stack + frame.cmp + at.Compressor.env_f32] = t0
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_mixed_f32
			addr_stack @a0, frame.cmp
			addr.near @a1, out_bq_buf
			a2 = 8
			a3 = 1
			invoke dsp.comp_process_f32
			if r0 ~= at.Status.OK then
				a0 = 98
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 99
			invoke _check_finite_f32
			a0 = mem32[stack + frame.cmp + at.Compressor.env_f32]
			a1 = 100
			invoke _check_finite_bits32
			a0 = mem32[stack + frame.cmp + at.Compressor.gain_red_f32]
			a1 = 101
			invoke _check_finite_bits32
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_const_f32
			addr_stack @a0, frame.cmp
			addr.near @a1, out_bq_buf
			a2 = 8
			a3 = 1
			invoke dsp.comp_process_f32
			if r0 ~= at.Status.OK then
				a0 = 102
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 103
			invoke _check_nonzero_finite_f32
			a0 = mem32[stack + frame.cmp + at.Compressor.env_f32]
			a1 = 104
			invoke _check_finite_bits32

			// ---- 9c: delay_process_f32 ----
			addr_stack @a0, frame.dl
			addr.near @a1, out_rs_buf
			movi @a2, 64
			invoke dsp.delay_init
			if r0 ~= at.Status.OK then
				a0 = 105
				invoke _fail
			end
			addr_stack @a0, frame.dl
			movi @a1, (0x3E99999A << 32) | 0x41000000 // delay=8.0f, feedback=0.3f
			movi @a2, (0x3F000000 << 32) | 0x3E4CCCCD // damp=0.2f, wet=0.5f
			invoke dsp.delay_set_params
			if r0 ~= at.Status.OK then
				a0 = 106
				invoke _fail
			end
			// Pre-corrupt entire ring and lp state with NaN
			addr.near @sv0, out_rs_buf
			sv1 = 0
			movi @t0, 0x7FC00000
			while sv1 <u 64 do
				mem32[sv0 + sv1 * 4] = t0:32
				sv1 += 1
			end
			movi @t0, 0x7FC00000
			mem32[stack + frame.dl + at.DelayLine.lp_state_f32] = t0
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_mixed_f32
			addr_stack @a0, frame.dl
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.delay_process_f32
			if r0 ~= at.Status.OK then
				a0 = 107
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 108
			invoke _check_finite_f32
			a0 = mem32[stack + frame.dl + at.DelayLine.lp_state_f32]
			a1 = 109
			invoke _check_finite_bits32
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_const_f32
			addr_stack @a0, frame.dl
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.delay_process_f32
			if r0 ~= at.Status.OK then
				a0 = 110
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 8
			a2 = 111
			invoke _check_nonzero_finite_f32
			a0 = mem32[stack + frame.dl + at.DelayLine.lp_state_f32]
			a1 = 112
			invoke _check_finite_bits32

			// ---- 9d: reverb_process_stereo_f32 ----
			movi @a0, 48000
			invoke dsp.reverb_query_bytes
			mem64[stack + frame.rv_bytes] = r0
			addr_stack @a0, frame.rv
			addr.near @a1, reverb_mem
			movi @a2, 262144
			movi @a3, 48000
			invoke dsp.reverb_init
			if r0 ~= at.Status.OK then
				a0 = 113
				invoke _fail
			end
			// Pre-corrupt 16 comb fstore f64 fields with NaN
			addr.near @sv0, reverb_mem
			sv1 = 0
			movi @t0, 0x7FF8000000000000
			while sv1 <u 16 do
				sv2 = sv1
				sv2 <<= 4
				t1 = sv1
				t1 <<= 3
				sv2 += t1
				sv2 += sv0
				mem64[sv2 + 16] = t0
				sv1 += 1
			end
			// Pre-corrupt whole f32 pool with NaN
			addr.near @sv0, reverb_mem
			sv1 = 512
			sv2 = mem64[stack + frame.rv_bytes]
			movi @t0, 0x7FC00000
			while sv1 <u sv2 do
				t1 = sv0
				t1 += sv1
				mem32[t1] = t0:32
				sv1 += 4
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_mixed_f32
			addr_stack @a0, frame.rv
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.reverb_process_stereo_f32
			if r0 ~= at.Status.OK then
				a0 = 114
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 115
			invoke _check_finite_f32
			// Comb fstore state must recover finite
			addr.near @sv0, reverb_mem
			sv1 = 0
			while sv1 <u 16 do
				sv2 = sv1
				sv2 <<= 4
				t1 = sv1
				t1 <<= 3
				sv2 += t1
				sv2 += sv0
				a0 = mem64[sv2 + 16]
				a1 = 116
				invoke _check_finite_bits64
				sv1 += 1
			end
			// Follow-up finite stereo block
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_const_f32
			addr_stack @a0, frame.rv
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.reverb_process_stereo_f32
			if r0 ~= at.Status.OK then
				a0 = 117
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 118
			invoke _check_nonzero_finite_f32

			// ---- 9e: spatial_compute ----
			movi @t0, 0x7FC00000 // NaN
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			movi @t0, 0x7F800000 // +Inf
			mem32[stack + frame.sp + at.SpatialParams.src_y] = t0
			movi @t0, 0xFF800000 // -Inf
			mem32[stack + frame.sp + at.SpatialParams.src_z] = t0
			movi @t0, 0x7FC00000
			mem32[stack + frame.sp + at.SpatialParams.lst_x] = t0
			movi @t0, 0x7F800000
			mem32[stack + frame.sp + at.SpatialParams.lst_y] = t0
			movi @t0, 0xFF800000
			mem32[stack + frame.sp + at.SpatialParams.lst_z] = t0
			movi @t0, 0x7FC00000
			mem32[stack + frame.sp + at.SpatialParams.fwd_x] = t0
			movi @t0, 0x7F800000
			mem32[stack + frame.sp + at.SpatialParams.fwd_y] = t0
			movi @t0, 0xFF800000
			mem32[stack + frame.sp + at.SpatialParams.fwd_z] = t0
			movi @t0, 0x7FC00000
			mem32[stack + frame.sp + at.SpatialParams.ref_dist] = t0
			movi @t0, 0x7F800000
			mem32[stack + frame.sp + at.SpatialParams.max_dist] = t0
			movi @t0, 0xFF800000
			mem32[stack + frame.sp + at.SpatialParams.rolloff] = t0
			sv0 = 0
			while sv0 <u 4 do
				addr_stack @a0, frame.sp
				a1 = sv0
				addr_stack @a2, frame.so
				invoke dsp.spatial_compute
				if r0 ~= at.Status.OK then
					a0 = 119
					invoke _fail
				end
				addr_stack @a0, frame.so
				a1 = 4
				a2 = 120
				invoke _check_finite_f32
				sv0 += 1
			end
			// Follow-up valid finite params -> finite & non-zero gain
			t0 = 0
			mem32[stack + frame.sp + at.SpatialParams.src_y] = t0
			mem32[stack + frame.sp + at.SpatialParams.src_z] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_x] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_y] = t0
			mem32[stack + frame.sp + at.SpatialParams.lst_z] = t0
			mem32[stack + frame.sp + at.SpatialParams.fwd_x] = t0
			mem32[stack + frame.sp + at.SpatialParams.fwd_y] = t0
			movi @t0, 0xBF800000 // -1.0f
			mem32[stack + frame.sp + at.SpatialParams.fwd_z] = t0
			movi @t0, 0x40000000 // 2.0f
			mem32[stack + frame.sp + at.SpatialParams.ref_dist] = t0
			movi @t0, 0x41200000 // 10.0f
			mem32[stack + frame.sp + at.SpatialParams.max_dist] = t0
			movi @t0, 0x3F800000 // 1.0f
			mem32[stack + frame.sp + at.SpatialParams.rolloff] = t0
			movi @t0, 0x40800000 // +4.0f
			mem32[stack + frame.sp + at.SpatialParams.src_x] = t0
			addr_stack @a0, frame.sp
			a1 = at.AttenuationModel.INVERSE
			addr_stack @a2, frame.so
			invoke dsp.spatial_compute
			if r0 ~= at.Status.OK then
				a0 = 121
				invoke _fail
			end
			addr_stack @a0, frame.so
			a1 = 4
			a2 = 122
			invoke _check_finite_f32
			t0 = mem32[stack + frame.so + at.SpatialOut.gain_f32]
			t0 &= 0x7FFFFFFF
			if t0 == 0 then
				a0 = 123
				invoke _fail
			end

			// ---- 9f: comp_set_curve / comp_set_timing validation & clamping ----
			// +Inf knee rejected
			addr_stack @a0, frame.cmp
			movi @a1, (0x40800000 << 32) | 0xC1400000
			movi @a2, 0x7F800000
			invoke dsp.comp_set_curve
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 130
				invoke _fail
			end
			// NaN thresh rejected
			addr_stack @a0, frame.cmp
			movi @a1, (0x40800000 << 32) | 0x7FC00000
			a2 = 0
			invoke dsp.comp_set_curve
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 131
				invoke _fail
			end
			// NaN ratio rejected
			addr_stack @a0, frame.cmp
			movi @a1, (0x7FC00000 << 32) | 0xC1400000
			a2 = 0
			invoke dsp.comp_set_curve
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 132
				invoke _fail
			end
			// NaN makeup rejected
			addr_stack @a0, frame.cmp
			movi @a1, (0x40800000 << 32) | 0xC1400000
			movi @a2, (0x7FC00000 << 32) | 0
			invoke dsp.comp_set_curve
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 133
				invoke _fail
			end
			// makeup_db = +60 dB baseline
			addr_stack @a0, frame.cmp
			movi @a1, (0x40800000 << 32) | 0xC1400000
			movi @a2, (0x42700000 << 32) | 0
			invoke dsp.comp_set_curve
			if r0 ~= at.Status.OK then
				a0 = 134
				invoke _fail
			end
			sv1 = mem32[stack + frame.cmp + at.Compressor.makeup_gain_f32]
			// makeup_db = 1000.0f clamps cleanly to +60 dB and stays finite
			addr_stack @a0, frame.cmp
			movi @a1, (0x40800000 << 32) | 0xC1400000
			movi @a2, (0x447A0000 << 32) | 0
			invoke dsp.comp_set_curve
			if r0 ~= at.Status.OK then
				a0 = 135
				invoke _fail
			end
			sv2 = mem32[stack + frame.cmp + at.Compressor.makeup_gain_f32]
			a0 = sv2
			a1 = 136
			invoke _check_finite_bits32
			if sv2:32 ~= sv1:32 then
				a0 = 137
				invoke _fail
			end
			// comp_set_timing rejects NaN attack_ms / release_ms / gate_db
			addr_stack @a0, frame.cmp
			movi @a1, (0x42C80000 << 32) | 0x7FC00000
			a2 = 0
			invoke dsp.comp_set_timing
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 138
				invoke _fail
			end
			addr_stack @a0, frame.cmp
			movi @a1, (0x7FC00000 << 32) | 0x41200000
			a2 = 0
			invoke dsp.comp_set_timing
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 139
				invoke _fail
			end
			addr_stack @a0, frame.cmp
			movi @a1, (0x42C80000 << 32) | 0x41200000
			movi @a2, 0x7FC00000
			invoke dsp.comp_set_timing
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 140
				invoke _fail
			end

			// ---- 9g: f64 -> f32 narrowing overflow saturation & finite recovery ----
			// 9g-a: Biquad HIGH_SHELF +24 dB amplifies alternating +-FLT_MAX beyond f32 range
			t0 = at.FilterKind.HIGH_SHELF
			mem32[stack + frame.bq_d + at.BiquadDesign.kind] = t0
			movi @t0, 48000
			mem32[stack + frame.bq_d + at.BiquadDesign.sample_rate] = t0
			movi @t0, 0x447A0000 // 1000 Hz
			mem32[stack + frame.bq_d + at.BiquadDesign.freq_f32] = t0
			movi @t0, 0x3F3504F3 // 0.70710678f
			mem32[stack + frame.bq_d + at.BiquadDesign.q_f32] = t0
			movi @t0, 0x41C00000 // +24 dB
			mem32[stack + frame.bq_d + at.BiquadDesign.gain_db_f32] = t0
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_d
			invoke dsp.biquad_design
			if r0 ~= at.Status.OK then
				a0 = 141
				invoke _fail
			end
			addr_stack @a0, frame.bq_s
			a1 = 1
			invoke dsp.biquad_reset
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_alt_fltmax_f32
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_s
			addr.near @a2, out_bq_buf
			movi @a3, (1 << 32) | 16
			invoke dsp.biquad_process_f32
			if r0 ~= at.Status.OK then
				a0 = 142
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 143
			invoke _check_finite_f32
			addr_stack @a0, frame.bq_s
			a1 = 2
			a2 = 144
			invoke _check_finite_f64
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_const_f32
			addr_stack @a0, frame.bq_c
			addr_stack @a1, frame.bq_s
			addr.near @a2, out_bq_buf
			movi @a3, (1 << 32) | 16
			invoke dsp.biquad_process_f32
			if r0 ~= at.Status.OK then
				a0 = 145
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 146
			invoke _check_nonzero_finite_f32
			addr_stack @a0, frame.bq_s
			a1 = 2
			a2 = 147
			invoke _check_finite_f64

			// 9g-b: Compressor ratio=1, +60 dB makeup -> +-FLT_MAX * 1000 overflows f32
			addr_stack @a0, frame.cmp
			movi @a1, (0x3F800000 << 32) | 0xC1400000
			movi @a2, (0x42700000 << 32) | 0
			invoke dsp.comp_set_curve
			if r0 ~= at.Status.OK then
				a0 = 148
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_alt_fltmax_f32
			addr_stack @a0, frame.cmp
			addr.near @a1, out_bq_buf
			a2 = 16
			a3 = 1
			invoke dsp.comp_process_f32
			if r0 ~= at.Status.OK then
				a0 = 149
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 150
			invoke _check_finite_f32
			a0 = mem32[stack + frame.cmp + at.Compressor.env_f32]
			a1 = 151
			invoke _check_finite_bits32
			a0 = mem32[stack + frame.cmp + at.Compressor.gain_red_f32]
			a1 = 152
			invoke _check_finite_bits32
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_const_f32
			addr_stack @a0, frame.cmp
			addr.near @a1, out_bq_buf
			a2 = 16
			a3 = 1
			invoke dsp.comp_process_f32
			if r0 ~= at.Status.OK then
				a0 = 153
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 154
			invoke _check_nonzero_finite_f32
			a0 = mem32[stack + frame.cmp + at.Compressor.env_f32]
			a1 = 155
			invoke _check_finite_bits32

			// 9g-c: Delay line ring write x + lp*feedback overflows f32 on +-FLT_MAX
			addr_stack @a0, frame.dl
			addr.near @a1, out_rs_buf
			movi @a2, 64
			invoke dsp.delay_init
			if r0 ~= at.Status.OK then
				a0 = 156
				invoke _fail
			end
			addr_stack @a0, frame.dl
			movi @a1, (0x3E99999A << 32) | 0x41000000 // delay=8, feedback=0.3
			movi @a2, (0x3F000000 << 32) | 0x3E4CCCCD // damp=0.2, wet=0.5
			invoke dsp.delay_set_params
			if r0 ~= at.Status.OK then
				a0 = 157
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_alt_fltmax_f32
			addr_stack @a0, frame.dl
			addr.near @a1, out_bq_buf
			a2 = 16
			invoke dsp.delay_process_f32
			if r0 ~= at.Status.OK then
				a0 = 158
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 159
			invoke _check_finite_f32
			addr.near @a0, out_rs_buf
			a1 = 64
			a2 = 160
			invoke _check_finite_f32
			a0 = mem32[stack + frame.dl + at.DelayLine.lp_state_f32]
			a1 = 161
			invoke _check_finite_bits32
			// Follow-up finite block
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_const_f32
			addr_stack @a0, frame.dl
			addr.near @a1, out_bq_buf
			a2 = 16
			invoke dsp.delay_process_f32
			if r0 ~= at.Status.OK then
				a0 = 162
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 163
			invoke _check_nonzero_finite_f32
			addr.near @a0, out_rs_buf
			a1 = 64
			a2 = 164
			invoke _check_finite_f32
			a0 = mem32[stack + frame.dl + at.DelayLine.lp_state_f32]
			a1 = 165
			invoke _check_finite_bits32

			// 9g-d: Reverb pool saturated with FLT_MAX + alternating stereo FLT_MAX input
			movi @a0, 48000
			invoke dsp.reverb_query_bytes
			mem64[stack + frame.rv_bytes] = r0
			addr_stack @a0, frame.rv
			addr.near @a1, reverb_mem
			movi @a2, 262144
			movi @a3, 48000
			invoke dsp.reverb_init
			if r0 ~= at.Status.OK then
				a0 = 166
				invoke _fail
			end
			// Prefill f32 pool [512 .. rv_bytes) with +FLT_MAX
			addr.near @sv0, reverb_mem
			sv1 = 512
			sv2 = mem64[stack + frame.rv_bytes]
			movi @t0, 0x7F7FFFFF
			while sv1 <u sv2 do
				t1 = sv0
				t1 += sv1
				mem32[t1] = t0:32
				sv1 += 4
			end
			// 8 stereo frames alternating +-FLT_MAX per frame on both channels
			addr.near @a0, out_bq_buf
			a1 = 8
			invoke _fill_alt_fltmax_stereo_f32
			addr_stack @a0, frame.rv
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.reverb_process_stereo_f32
			if r0 ~= at.Status.OK then
				a0 = 167
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 168
			invoke _check_finite_f32
			addr.near @a0, reverb_mem
			a0 += 512
			a1 = mem64[stack + frame.rv_bytes]
			a1 -= 512
			a1 >>= 2
			a2 = 169
			invoke _check_finite_f32
			addr.near @sv0, reverb_mem
			sv1 = 0
			while sv1 <u 16 do
				sv2 = sv1
				sv2 <<= 4
				t1 = sv1
				t1 <<= 3
				sv2 += t1
				sv2 += sv0
				a0 = mem64[sv2 + 16]
				a1 = 170
				invoke _check_finite_bits64
				sv1 += 1
			end
			// Follow-up finite stereo block
			addr.near @a0, out_bq_buf
			a1 = 16
			invoke _fill_const_f32
			addr_stack @a0, frame.rv
			addr.near @a1, out_bq_buf
			a2 = 8
			invoke dsp.reverb_process_stereo_f32
			if r0 ~= at.Status.OK then
				a0 = 171
				invoke _fail
			end
			addr.near @a0, out_bq_buf
			a1 = 16
			a2 = 172
			invoke _check_nonzero_finite_f32
			addr.near @a0, reverb_mem
			a0 += 512
			a1 = mem64[stack + frame.rv_bytes]
			a1 -= 512
			a1 >>= 2
			a2 = 173
			invoke _check_finite_f32
		end
		ret
	end

_call_mix_chan_gains_avx2:
	if_arch x86_64
		jmp asimd.mix_chan_gains_f32_avx2
	elseif_arch aarch64
		ret
	end

emit fb.text
emit pcm.text
emit rs.text
emit dsp.rodata
emit dsp.text
emit mx.text
emit asimd.text
if_arch x86_64
	emit asimd.text_avx2
end

align 16
path_rs_out:      cstr "${TMP}/rs_out.f32"
path_bq_out:      cstr "${TMP}/bq_out.f32"
path_mx_out:      cstr "${TMP}/mx_out.f32"
path_spatial_out: cstr "${TMP}/spatial_out.bin"
path_mx_51_2d:    cstr "${TMP}/mx_51_2d.f32"
path_mx_51_sp:    cstr "${TMP}/mx_51_sp.f32"
path_mx_714_sp:   cstr "${TMP}/mx_714_sp.f32"
path_mx_delay:    cstr "${TMP}/mx_delay.f32"

align 16
test_ch_counts: dword 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 13, 16, 17, 33

align 16
mixed_f32: dword 0x7FC00000, 0x7F800000, 0xFF800000, 0x3F000000, 0xBE800000, 0x3E800000, 0x3DCCCCCD, 0xBDCCCCCD

align 16
vec_sine441: incbin "${TMP}/sine441.f32"
align 16
vec_twotone: incbin "${TMP}/twotone.f32"

_text_end:

region bss_data, nobits, align=0x1000
rs_hist_buf:  reserve u8[1024]
out_rs_buf:   reserve u8[4096]
out_bq_buf:   reserve u8[4096]
out_mx_buf:   reserve u8[1024]
out_i16_buf:  reserve u8[1024]
out_i16_ref:  reserve u8[1024]
pcm_dc_buf:   reserve u8[1024]
simd_a:          reserve u8[1024]
simd_b:          reserve u8[1024]
simd_c:          reserve u8[1024]
ch_gains_6:      reserve u8[64]
ch_gains_12:     reserve u8[160]
spatial_out_buf: reserve u8[256]
mixer_voices: reserve u8[40960]  // 256 * 160B
mixer_buses:  reserve u8[256]    // 4 * 64B
mixer_work:   reserve u8[65536]  // 16384 f32s
reverb_mem:   reserve u8[262144]
_mem_end:
end

emit bss_data
EOF

verify_outputs() {
	local tag="$1"
	python3 - "$TMP" "$tag" <<'PY'
import os, sys, struct, math, cmath

tmp, tag = sys.argv[1], sys.argv[2]

def read_f32(name):
    b = open(os.path.join(tmp, name), "rb").read()
    assert len(b) % 4 == 0, f"[{tag}] {name} length not multiple of 4: {len(b)}"
    return list(struct.unpack(f"<{len(b)//4}f", b))

# 1. Resampler 44100->48000 Hz 1 kHz sine SNR check (skip transient edges)
y = read_f32("rs_out.f32")
seg = y[48:-48]
n_seg = len(seg)
# Best-fit 1 kHz sine (2x2 normal equations, phase-independent SNR)
s_vec = [math.sin(2.0 * math.pi * 1000.0 * i / 48000.0) for i in range(n_seg)]
c_vec = [math.cos(2.0 * math.pi * 1000.0 * i / 48000.0) for i in range(n_seg)]
a00 = sum(s * s for s in s_vec)
a01 = sum(s * c for s, c in zip(s_vec, c_vec))
a11 = sum(c * c for c in c_vec)
b0 = sum(s * v for s, v in zip(s_vec, seg))
b1 = sum(c * v for c, v in zip(c_vec, seg))
det = a00 * a11 - a01 * a01
k0 = (a11 * b0 - a01 * b1) / det
k1 = (a00 * b1 - a01 * b0) / det
fit = [k0 * s + k1 * c for s, c in zip(s_vec, c_vec)]
fit_pow = sum(v * v for v in fit)
err_pow = sum((a - b) ** 2 for a, b in zip(seg, fit))
snr = 10.0 * math.log10(fit_pow / max(err_pow, 1e-30))
assert snr > 60.0, f"[{tag}] Resampler HIGH SNR too low: {snr:.2f} dB"

# 2. Biquad LP @ 2 kHz on (500 Hz + 16 kHz): 500 Hz passed (> -1 dB), 16 kHz attenuated (> 30 dB)
yb = read_f32("bq_out.f32")[128:] # steady state
p500 = abs(sum(v * cmath.exp(-2j * math.pi * 500.0 * i / 48000.0) for i, v in enumerate(yb))) / len(yb)
p16k = abs(sum(v * cmath.exp(-2j * math.pi * 16000.0 * i / 48000.0) for i, v in enumerate(yb))) / len(yb)
rej_db = 20.0 * math.log10(p500 / max(p16k, 1e-12))
assert p500 > 0.20, f"[{tag}] Biquad LP attenuated passband 500 Hz: {p500}"
assert rej_db > 30.0, f"[{tag}] Biquad LP stopband rejection too low: {rej_db:.2f} dB"

# 3. 256-voice DAG mixer sum: 256 * (1/256) * equal-power center (~0.70710678) = ~0.70710678 on L & R
ym = read_f32("mx_out.f32")
assert all(math.isfinite(v) for v in ym), f"[{tag}] Mixer output has non-finite values"
assert abs(ym[0] - math.sqrt(0.5)) < 1e-3, f"[{tag}] 256-voice mixer L mismatch: {ym[0]}"
assert abs(ym[1] - math.sqrt(0.5)) < 1e-3, f"[{tag}] 256-voice mixer R mismatch: {ym[1]}"

# 4. dsp.spatial_compute verification (8 cases * 4 u32/f32 = 128 bytes)
sb = open(os.path.join(tmp, "spatial_out.bin"), "rb").read()
assert len(sb) == 128, f"[{tag}] spatial_out.bin wrong length: {len(sb)}"
sp_cases = [struct.unpack_from("<3fI", sb, i * 16) for i in range(8)]
assert abs(sp_cases[0][0] - 1.0) < 1e-5 and abs(sp_cases[0][1] - 1.0) < 1e-5 and abs(sp_cases[0][2] - 1.0) < 1e-5, f"[{tag}] spatial NONE: {sp_cases[0]}"
assert abs(sp_cases[1][0] - 0.5) < 1e-5 and abs(sp_cases[1][1] - 1.0) < 1e-5, f"[{tag}] spatial INVERSE: {sp_cases[1]}"
assert abs(sp_cases[2][0] - 0.75) < 1e-5 and abs(sp_cases[2][1] - 1.0) < 1e-5, f"[{tag}] spatial LINEAR: {sp_cases[2]}"
assert abs(sp_cases[3][0] - 0.5) < 1e-5 and abs(sp_cases[3][1] - 1.0) < 1e-5, f"[{tag}] spatial EXPONENTIAL: {sp_cases[3]}"
assert abs(sp_cases[4][0] - 0.5) < 1e-5 and abs(sp_cases[4][1] - (-1.0)) < 1e-5, f"[{tag}] spatial left: {sp_cases[4]}"
assert abs(sp_cases[5][0] - 0.5) < 1e-5 and abs(sp_cases[5][1] - 0.0) < 1e-5, f"[{tag}] spatial ahead: {sp_cases[5]}"
assert abs(sp_cases[6][0] - 1.0) < 1e-5, f"[{tag}] spatial min clamp: {sp_cases[6]}"
assert abs(sp_cases[7][0] - 0.0) < 1e-5, f"[{tag}] spatial max clamp: {sp_cases[7]}"

# 5. 6ch (5.1) 2D mono voice: FL & FR == ~0.7071, FC/LFE/BL/BR == EXACTLY 0.0
m51_2d = read_f32("mx_51_2d.f32")
assert len(m51_2d) == 48 and all(math.isfinite(v) for v in m51_2d), f"[{tag}] 5.1 2D mono invalid"
for f in range(8):
    row = m51_2d[f*6:(f+1)*6]
    assert abs(row[0] - math.sqrt(0.5)) < 1e-3, f"[{tag}] 5.1 2D FL mismatch: {row}"
    assert abs(row[1] - math.sqrt(0.5)) < 1e-3, f"[{tag}] 5.1 2D FR mismatch: {row}"
    for c in range(2, 6):
        assert row[c] == 0.0, f"[{tag}] 5.1 2D mono leaked into ch {c}: {row[c]}"

# 6. 6ch (5.1) spatial voice + aux (0.5 -> total 1.5x) + 4-frame ramp 0.5->1.0 + NaN ch3 sanitization
m51_sp = read_f32("mx_51_sp.f32")
assert len(m51_sp) == 48 and all(math.isfinite(v) for v in m51_sp), f"[{tag}] 5.1 spatial non-finite (NaN leaked!)"
gains6 = [0.1, 0.2, 0.3, 0.0, 0.5, 0.6]
for f in range(8):
    g_frame = 0.5 + 0.125 * min(f, 4)
    for c in range(6):
        val = m51_sp[f*6 + c]
        expected = 1.5 * g_frame * gains6[c]
        if c == 3:
            assert val == 0.0, f"[{tag}] 5.1 spatial NaN ch3 not zero: {val}"
        else:
            assert abs(val - expected) < 1e-5, f"[{tag}] 5.1 spatial f={f} c={c}: got {val}, want {expected}"

# 7. 12ch (7.1.4) spatial voice
m714 = read_f32("mx_714_sp.f32")
assert len(m714) == 48 and all(math.isfinite(v) for v in m714), f"[{tag}] 7.1.4 spatial invalid"
for f in range(4):
    for c in range(12):
        val = m714[f*12 + c]
        expected = 0.05 * (c + 1)
        assert abs(val - expected) < 1e-5, f"[{tag}] 7.1.4 spatial f={f} c={c}: got {val}, want {expected}"

# 8. voice_set_start_delay (delay=20 across max_blk=16)
mdel = read_f32("mx_delay.f32")
assert len(mdel) == 32, f"[{tag}] mx_delay wrong len: {len(mdel)}"
for f in range(20):
    assert mdel[f] == 0.0, f"[{tag}] start_delay frame {f} not silent: {mdel[f]}"
for f in range(20, 32):
    assert mdel[f] == 1.0, f"[{tag}] start_delay frame {f} not 1.0: {mdel[f]}"

print(f"PASS [{tag}]: SRC HIGH SNR={snr:.1f}dB, Biquad LP rejection={rej_db:.1f}dB, Freeverb+Osc+ADSR, Spatial, 256-voice+5.1+7.1.4+Priority+Delay Mixer, SIMD==Scalar parity verified!")
PY
}

"$SAPPHIRE" build --target aapcs64 "$TMP/test_m3_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
touch "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32" "$TMP/spatial_out.bin" "$TMP/mx_51_2d.f32" "$TMP/mx_51_sp.f32" "$TMP/mx_714_sp.f32" "$TMP/mx_delay.f32"
run_a64 "$TMP/test_a64"
verify_outputs "aapcs64"
rm -f "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32" "$TMP/spatial_out.bin" "$TMP/mx_51_2d.f32" "$TMP/mx_51_sp.f32" "$TMP/mx_714_sp.f32" "$TMP/mx_delay.f32"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_m3_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
touch "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32" "$TMP/spatial_out.bin" "$TMP/mx_51_2d.f32" "$TMP/mx_51_sp.f32" "$TMP/mx_714_sp.f32" "$TMP/mx_delay.f32"
run_x64 "$TMP/test_x64"
verify_outputs "sysv_x64"

echo "ALL TESTS PASSED: tests/test_std_audio_dsp_mixer.sh"
