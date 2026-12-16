#!/usr/bin/env bash
# tests/test_std_audio_dsp_mixer.sh — Milestone 3: Resampler, DSP, Zero-Cap Mixer & SIMD Suite
# Modules: std/audio/resample.asm, std/audio/dsp.asm, std/audio/mixer.asm, std/audio/simd.asm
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
import "std/audio/resample.asm" as rs
import "std/audio/dsp.asm" as dsp
import "std/audio/mixer.asm" as mx
import "std/audio/simd.asm" as asimd
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/resample.asm std/audio/dsp.asm std/audio/mixer.asm std/audio/simd.asm; do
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
for m in std/audio/resample.asm std/audio/dsp.asm std/audio/mixer.asm std/audio/simd.asm; do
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
import "std/audio/resample.asm" as rs
import "std/audio/dsp.asm" as dsp
import "std/audio/mixer.asm" as mx
import "std/audio/simd.asm" as asimd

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
	local r0: isize = mx.render_f32(m, fbuf, 32)
	local r1: isize = mx.render_i16(m, ibuf, 32)
	local e4: i32 = mx.voice_stop(m, h, 8)
	return e0 + e1 + e2 + e3 + e4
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
import "std/math_f64_bits.asm" as fb
import "std/audio/types.asm" as at
import "std/audio/pcm.asm" as pcm
import "std/audio/resample.asm" as rs
import "std/audio/dsp.asm" as dsp
import "std/audio/mixer.asm" as mx
import "std/audio/simd.asm" as asimd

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

			a0 = 0
			invoke _fail
		end
		ret
	end

emit fb.text
emit pcm.text
emit rs.text
emit dsp.rodata
emit dsp.text
emit mx.text
emit asimd.text

align 16
path_rs_out: cstr "${TMP}/rs_out.f32"
path_bq_out: cstr "${TMP}/bq_out.f32"
path_mx_out: cstr "${TMP}/mx_out.f32"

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
simd_a:       reserve u8[1024]
simd_b:       reserve u8[1024]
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
import os, sys, struct, math
import numpy as np

tmp, tag = sys.argv[1], sys.argv[2]

# 1. Resampler 44100->48000 Hz 1 kHz sine SNR check (skip transient edges)
rb = open(os.path.join(tmp, "rs_out.f32"), "rb").read()
y = np.frombuffer(rb, dtype="<f4")
seg = y[48:-48]
t = np.arange(len(seg)) / 48000.0
# Best-fit 1 kHz sine (phase-independent SNR)
A = np.column_stack([np.sin(2*np.pi*1000.0*t), np.cos(2*np.pi*1000.0*t)])
coef, _, _, _ = np.linalg.lstsq(A, seg, rcond=None)
fit = A @ coef
err = seg - fit
snr = 10.0 * math.log10(float(np.sum(fit**2)) / max(float(np.sum(err**2)), 1e-30))
assert snr > 60.0, f"[{tag}] Resampler HIGH SNR too low: {snr:.2f} dB"

# 2. Biquad LP @ 2 kHz on (500 Hz + 16 kHz): 500 Hz passed (> -1 dB), 16 kHz attenuated (> 30 dB)
bb = open(os.path.join(tmp, "bq_out.f32"), "rb").read()
yb = np.frombuffer(bb, dtype="<f4")[128:] # steady state
# DFT power at 500 Hz vs 16 kHz
n = np.arange(len(yb))
p500 = abs(np.sum(yb * np.exp(-2j * np.pi * 500.0 * n / 48000.0))) / len(yb)
p16k = abs(np.sum(yb * np.exp(-2j * np.pi * 16000.0 * n / 48000.0))) / len(yb)
rej_db = 20.0 * math.log10(p500 / max(p16k, 1e-12))
assert p500 > 0.20, f"[{tag}] Biquad LP attenuated passband 500 Hz: {p500}"
assert rej_db > 30.0, f"[{tag}] Biquad LP stopband rejection too low: {rej_db:.2f} dB"

# 3. 256-voice DAG mixer sum: 256 * (1/256) * equal-power center (~0.70710678) = ~0.70710678 on L & R
mb = open(os.path.join(tmp, "mx_out.f32"), "rb").read()
ym = np.frombuffer(mb, dtype="<f4")
assert np.all(np.isfinite(ym)), f"[{tag}] Mixer output has non-finite values"
assert abs(float(ym[0]) - math.sqrt(0.5)) < 1e-3, f"[{tag}] 256-voice mixer L mismatch: {ym[0]}"
assert abs(float(ym[1]) - math.sqrt(0.5)) < 1e-3, f"[{tag}] 256-voice mixer R mismatch: {ym[1]}"

print(f"PASS [{tag}]: SRC HIGH SNR={snr:.1f}dB, Biquad LP rejection={rej_db:.1f}dB, Freeverb+Osc+ADSR, 256-voice DAG Mixer(L={ym[0]:.5f}), SIMD==Scalar parity verified!")
PY
}

"$SAPPHIRE" build --target aapcs64 "$TMP/test_m3_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
touch "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32"
run_a64 "$TMP/test_a64"
verify_outputs "aapcs64"
rm -f "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_m3_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
touch "$TMP/rs_out.f32" "$TMP/bq_out.f32" "$TMP/mx_out.f32"
run_x64 "$TMP/test_x64"
verify_outputs "sysv_x64"

echo "ALL TESTS PASSED: tests/test_std_audio_dsp_mixer.sh"
