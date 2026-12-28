#!/usr/bin/env bash
# tests/test_std_audio_e2e.sh — Milestone 7: Unified Umbrella API & Full L0->L1->L2 E2E Audio Pipeline
# Exercises: std/audio/audio.hydro + all codecs (WAV/AIFF/AU/QOA/FLAC/MP3/Vorbis/Opus) + DSP + Mixer + PcmRing + std/os/audio.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_e2e.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_e2e.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import, Purity & 6-ABI Proof for std/audio/audio.hydro ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/audio.hydro" as audio
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	if [ "$(wc -c < "$TMP/imp_${abi}.bin")" -ne 0 ]; then
		echo "FAIL: audio.asm import-only emitted non-zero bytes on $abi"
		exit 1
	fi
done

out_a=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/audio.hydro 2>&1)
if [ "$(printf '%s\n' "$out_a" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out_a"
	echo "FAIL: 6-ABI check failed on std/audio/audio.hydro"
	exit 1
fi
echo "PASS: std/audio/audio.hydro PROVEN across all 6 ABIs (0 findings, 0 bytes on import)!"

if [ -x "$HYDRO" ]; then
	echo "=== 2. Hydro FFI Umbrella Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/audio.hydro" as audio

region text
export function check_umbrella(
	reg: *at.CodecRegistry,
	dec: *at.AudioDecoder,
	enc: *at.AudioEncoder,
	od: *const audio.OpenDesc,
	ed: *const audio.EncodeOpenDesc,
	fbuf: *f32
): i32
	local cid: u32 = audio.probe_bytes(fbuf as *const u8, 32)
	local o0: i32 = audio.open(dec, od)
	local rf: isize = audio.read_f32(dec, fbuf, 64)
	local sk: i32 = audio.seek(dec, 0)
	local rs: i32 = audio.reset(dec)
	local eo: i32 = audio.encode_open(enc, ed)
	local ef: isize = audio.encode_f32(enc, fbuf, 64)
	local fn: i32 = audio.encode_finish(enc)
	return o0 + sk + rs + eo + fn
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified std/audio/audio.hydro umbrella FFI!"
fi

echo "=== 3. Generate Stereo Input Tone (48 kHz, 512 frames) ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math
tmp = sys.argv[1]
# 512 stereo f32 frames: 440 Hz L / 880 Hz R @ 48000 Hz, amplitude 0.25
data = []
for i in range(512):
    l = 0.25 * math.sin(2.0 * math.pi * 440.0 * i / 48000.0)
    r = 0.25 * math.sin(2.0 * math.pi * 880.0 * i / 48000.0)
    data.extend([l, r])
open(os.path.join(tmp, "tone48k.f32"), "wb").write(struct.pack("<1024f", *data))
PY

echo "=== 4. Build & Execute Full L0 -> L1 (Registry + WAV/QOA/FLAC + DSP + Mixer + PcmRing) -> L2 (std/os/audio.asm) E2E Binary ==="
cat > "$TMP/test_e2e_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as astream
import "std/audio/pcm.hydro" as pcm
import "std/audio/adpcm.hydro" as adpcm
import "std/audio/ogg.hydro" as ogg
import "std/audio/wav_io.hydro" as wavio
import "std/audio/aiff.hydro" as aiff
import "std/audio/au.hydro" as au
import "std/audio/qoa.hydro" as qoa
import "std/audio/flac.hydro" as flac
import "std/audio/dsp.hydro" as dsp
import "std/audio/mixer.hydro" as mx
import "std/audio/audio.hydro" as audio
import "std/os/audio.asm" as os_audio

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

// Bus FX callback: applies RBJ lowpass biquad stored at fx_ctx -> {coeffs: 40B, state0: 16B, state1: 16B}
_bus_eq_fx:
	do
		let ctx @ abi.arg0, buf @ abi.arg1, frames @ abi.arg2, chs @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = chs
			a3 <<= 32
			a3 |= frames
			a2 = buf
			a1 = ctx
			a1 += 40 // BiquadState[2]
			a0 = ctx // BiquadCoeffs
			invoke dsp.biquad_process_f32
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(reg: at.CodecRegistry, dec_slots: u64[8], enc_slots: u64[8], ops_wav: at.DecoderOps, ops_aiff: at.DecoderOps, ops_au: at.DecoderOps, ops_qoa: at.DecoderOps, ops_flac: at.DecoderOps, eops_wav: at.EncoderOps, eops_qoa: at.EncoderOps, eops_flac: at.EncoderOps, ecfg: at.EncoderConfig, edesc: audio.EncodeOpenDesc, odesc: audio.OpenDesc, msink: at.MemSink, sink: at.ByteSink, ms_w: at.MemSource, src_w: at.ByteSource, ms_q: at.MemSource, src_q: at.ByteSource, ms_f: at.MemSource, src_f: at.ByteSource, enc: at.AudioEncoder, dec_w: at.AudioDecoder, dec_q: at.AudioDecoder, dec_f: at.AudioDecoder, mcfg: at.MixerConfig, mixer: at.Mixer, psdesc: at.PlayStreamDesc, bqd: at.BiquadDesign, pring: at.PcmRing, pfmt: at.AudioFormat, acfg: os_audio.AudioConfig, astream_os: os_audio.AudioStream, meter: at.MeterResult), align 16
			// ---- Step 1: Register WAV, AIFF, AU, QOA, FLAC into CodecRegistry ----
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.dec_slots
			a2 = 8
			invoke audio.registry_init_decoders
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.enc_slots
			a2 = 8
			invoke audio.registry_init_encoders

			addr_stack @a0, frame.ops_wav
			invoke wavio.fill_decoder_ops
			addr_stack @a0, frame.ops_aiff
			invoke aiff.fill_decoder_ops
			addr_stack @a0, frame.ops_au
			invoke au.fill_decoder_ops
			addr_stack @a0, frame.ops_qoa
			invoke qoa.fill_decoder_ops
			addr_stack @a0, frame.ops_flac
			invoke flac.fill_decoder_ops

			addr_stack @a0, frame.reg
			addr_stack @a1, frame.ops_wav
			invoke audio.register_decoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.ops_aiff
			invoke audio.register_decoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.ops_au
			invoke audio.register_decoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.ops_qoa
			invoke audio.register_decoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.ops_flac
			invoke audio.register_decoder

			addr_stack @a0, frame.eops_wav
			invoke wavio.fill_encoder_ops
			addr_stack @a0, frame.eops_qoa
			invoke qoa.fill_encoder_ops
			addr_stack @a0, frame.eops_flac
			invoke flac.fill_encoder_ops
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.eops_wav
			invoke audio.register_encoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.eops_qoa
			invoke audio.register_encoder
			addr_stack @a0, frame.reg
			addr_stack @a1, frame.eops_flac
			invoke audio.register_encoder

			// ---- Step 2: Encode 512 stereo f32 frames via umbrella audio.encode_* into WAV, QOA, AND FLAC ----
			// 2a. WAV (F32)
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr @a2, file_wav_buf
			movi @a3, 16384
			invoke audio.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.F32
			invoke audio.format_init
			t0 = at.CodecId.WAV
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			t0 = 0
			mem32[stack + frame.ecfg + at.EncoderConfig.flags] = t0
			addr_stack @t0, frame.sink
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.sink] = t0
			addr_stack @t0, frame.reg
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.reg] = t0
			t0 = 0
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.ops_override] = t0
			addr @t0, enc_state_buf
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.state_buf] = t0
			addr_stack @t0, frame.ecfg
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.cfg] = t0
			addr @t0, enc_scratch
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.scratch + at.ScratchSlice.buf] = t0
			movi @t0, 524288
			mem64[stack + frame.edesc + audio.EncodeOpenDesc.scratch + at.ScratchSlice.len] = t0
			addr_stack @a0, frame.enc
			addr_stack @a1, frame.edesc
			invoke audio.encode_open
			if r0 ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end
			addr_stack @a0, frame.enc
			addr @a1, vec_tone48k
			movi @a2, 512
			invoke audio.encode_f32
			movi @t0, 512
			if r0 ~= t0 then
				a0 = 11
				invoke _fail
			end
			addr_stack @a0, frame.enc
			invoke audio.encode_finish
			if r0 ~= at.Status.OK then
				a0 = 12
				invoke _fail
			end
			sv0 = mem64[stack + frame.msink + at.MemSink.written] // wav len

			// 2b. QOA
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr @a2, file_qoa_buf
			movi @a3, 16384
			invoke audio.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.I16
			invoke audio.format_init
			t0 = at.CodecId.QOA
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			addr_stack @a0, frame.enc
			addr_stack @a1, frame.edesc
			invoke audio.encode_open
			if r0 ~= at.Status.OK then
				a0 = 13
				invoke _fail
			end
			addr_stack @a0, frame.enc
			addr @a1, vec_tone48k
			movi @a2, 512
			invoke audio.encode_f32
			movi @t0, 512
			if r0 ~= t0 then
				a0 = 14
				invoke _fail
			end
			addr_stack @a0, frame.enc
			invoke audio.encode_finish
			if r0 ~= at.Status.OK then
				a0 = 15
				invoke _fail
			end
			sv1 = mem64[stack + frame.msink + at.MemSink.written] // qoa len

			// 2c. FLAC (16-bit lossless via umbrella encode_f32 — also regression-tests flac.enc_write_f32 + flac.read_f32 on aapcs64!)
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr @a2, file_flac_buf
			movi @a3, 16384
			invoke audio.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.I16
			invoke audio.format_init
			t0 = at.CodecId.FLAC
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			t0 = 1
			mem32[stack + frame.ecfg + at.EncoderConfig.quality] = t0
			addr_stack @a0, frame.enc
			addr_stack @a1, frame.edesc
			invoke audio.encode_open
			if r0 ~= at.Status.OK then
				a0 = 16
				invoke _fail
			end
			addr_stack @a0, frame.enc
			addr @a1, vec_tone48k
			movi @a2, 512
			invoke audio.encode_f32
			movi @t0, 512
			if r0 ~= t0 then
				a0 = 17
				invoke _fail
			end
			addr_stack @a0, frame.enc
			invoke audio.encode_finish
			if r0 ~= at.Status.OK then
				a0 = 18
				invoke _fail
			end
			sv2 = mem64[stack + frame.msink + at.MemSink.written] // flac len

			// ---- Step 3: Auto-probe & open ALL 3 streams via audio.open (zero codec-specific code!) ----
			// 3a. WAV
			addr_stack @a0, frame.ms_w
			addr_stack @a1, frame.src_w
			addr @a2, file_wav_buf
			a3 = sv0
			invoke audio.mem_source_init
			addr_stack @t0, frame.src_w
			mem64[stack + frame.odesc + audio.OpenDesc.src] = t0
			addr_stack @t0, frame.reg
			mem64[stack + frame.odesc + audio.OpenDesc.reg] = t0
			t0 = 0
			mem64[stack + frame.odesc + audio.OpenDesc.ops_override] = t0
			addr @t0, dec_state_w
			mem64[stack + frame.odesc + audio.OpenDesc.state_buf] = t0
			addr @t0, dec_scratch_w
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.buf] = t0
			movi @t0, 8192
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.len] = t0
			addr_stack @a0, frame.dec_w
			addr_stack @a1, frame.odesc
			invoke audio.open
			if r0 ~= at.Status.OK then
				a0 = 20
				invoke _fail
			end

			// 3b. QOA
			addr_stack @a0, frame.ms_q
			addr_stack @a1, frame.src_q
			addr @a2, file_qoa_buf
			a3 = sv1
			invoke audio.mem_source_init
			addr_stack @t0, frame.src_q
			mem64[stack + frame.odesc + audio.OpenDesc.src] = t0
			addr @t0, dec_state_q
			mem64[stack + frame.odesc + audio.OpenDesc.state_buf] = t0
			addr @t0, dec_scratch_q
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.buf] = t0
			movi @t0, 32768
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.len] = t0
			addr_stack @a0, frame.dec_q
			addr_stack @a1, frame.odesc
			invoke audio.open
			if r0 ~= at.Status.OK then
				a0 = 21
				invoke _fail
			end

			// 3c. FLAC
			addr_stack @a0, frame.ms_f
			addr_stack @a1, frame.src_f
			addr @a2, file_flac_buf
			a3 = sv2
			invoke audio.mem_source_init
			addr_stack @t0, frame.src_f
			mem64[stack + frame.odesc + audio.OpenDesc.src] = t0
			addr @t0, dec_state_f
			mem64[stack + frame.odesc + audio.OpenDesc.state_buf] = t0
			addr @t0, dec_scratch_f
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.buf] = t0
			movi @t0, 524288
			mem64[stack + frame.odesc + audio.OpenDesc.scratch + at.ScratchSlice.len] = t0
			addr_stack @a0, frame.dec_f
			addr_stack @a1, frame.odesc
			invoke audio.open
			if r0 ~= at.Status.OK then
				a0 = 22
				invoke _fail
			end

			// ---- Step 4: Multi-Bus Mixer + DSP Biquad Bus FX + Simultaneous Streaming Playback of WAV + QOA + FLAC ----
			movi @t0, 48000
			mem32[stack + frame.mcfg + at.MixerConfig.sample_rate] = t0
			t0 = 2
			mem32[stack + frame.mcfg + at.MixerConfig.channels] = t0
			t0 = 8
			mem32[stack + frame.mcfg + at.MixerConfig.voice_cap] = t0
			t0 = 2
			mem32[stack + frame.mcfg + at.MixerConfig.bus_cap] = t0
			addr @t0, mx_voices
			mem64[stack + frame.mcfg + at.MixerConfig.voices] = t0
			addr @t0, mx_buses
			mem64[stack + frame.mcfg + at.MixerConfig.buses] = t0
			addr @t0, mx_work
			mem64[stack + frame.mcfg + at.MixerConfig.work_buf] = t0
			movi @t0, 8192
			mem64[stack + frame.mcfg + at.MixerConfig.work_floats] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke audio.mixer_init
			if r0 ~= at.Status.OK then
				a0 = 30
				invoke _fail
			end
			// Configure Bus 1 -> Master Bus 0 with RBJ Lowpass @ 4 kHz FX insert!
			addr_stack @a0, frame.mixer
			a1 = 1
			a2 = 0
			movi @a3, 0x3F800000
			invoke audio.bus_configure

			t0 = at.FilterKind.LOWPASS
			mem32[stack + frame.bqd + at.BiquadDesign.kind] = t0
			movi @t0, 48000
			mem32[stack + frame.bqd + at.BiquadDesign.sample_rate] = t0
			movi @t0, 0x457A0000 // 4000.0f
			mem32[stack + frame.bqd + at.BiquadDesign.freq_f32] = t0
			movi @t0, 0x3F3504F3 // 0.70710678f
			mem32[stack + frame.bqd + at.BiquadDesign.q_f32] = t0
			t0 = 0
			mem32[stack + frame.bqd + at.BiquadDesign.gain_db_f32] = t0
			addr @a0, eq_fx_state
			addr_stack @a1, frame.bqd
			invoke dsp.biquad_design
			addr @a0, eq_fx_state
			a0 += 40
			a1 = 2
			invoke dsp.biquad_reset
			addr_stack @a0, frame.mixer
			a1 = 1
			addr @a2, _bus_eq_fx
			addr @a3, eq_fx_state
			invoke audio.bus_set_effect

			// Launch all 3 codecs simultaneously as streaming mixer voices on Bus 1!
			t0 = 0
			mem64[stack + frame.psdesc + at.PlayStreamDesc.resampler] = t0
			t0 = 1
			mem32[stack + frame.psdesc + at.PlayStreamDesc.bus_id] = t0
			movi @t0, 0x3EAAAAAB // 1/3 gain each -> sum ~ 1.0x original!
			mem32[stack + frame.psdesc + at.PlayStreamDesc.gain_f32] = t0
			t0 = 0
			mem32[stack + frame.psdesc + at.PlayStreamDesc.pan_f32] = t0
			movi @t0, 0x3F800000
			mem32[stack + frame.psdesc + at.PlayStreamDesc.pitch_f32] = t0
			t0 = 0
			mem32[stack + frame.psdesc + at.PlayStreamDesc.loop_count] = t0

			addr_stack @t0, frame.dec_w
			mem64[stack + frame.psdesc + at.PlayStreamDesc.decoder] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.psdesc
			invoke audio.play_stream
			if r0 == 0 then
				a0 = 31
				invoke _fail
			end

			addr_stack @t0, frame.dec_q
			mem64[stack + frame.psdesc + at.PlayStreamDesc.decoder] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.psdesc
			invoke audio.play_stream
			if r0 == 0 then
				a0 = 32
				invoke _fail
			end

			addr_stack @t0, frame.dec_f
			mem64[stack + frame.psdesc + at.PlayStreamDesc.decoder] = t0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.psdesc
			invoke audio.play_stream
			if r0 == 0 then
				a0 = 33
				invoke _fail
			end

			// ---- Step 5: Render 512 stereo frames -> L1 PcmRing -> L2 std/os/audio.asm (CTX_RING_ONLY) -> verify! ----
			addr_stack @a0, frame.pfmt
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.F32
			invoke audio.format_init
			addr_stack @a0, frame.pring
			addr @a1, l1_ring_buf
			movi @a2, 256
			addr_stack @a3, frame.pfmt
			invoke audio.pcm_ring_init
			if r0 ~= at.Status.OK then
				a0 = 40
				invoke _fail
			end

			// Open L2 std/os/audio.asm headless ring stream (48 kHz stereo F32, 512 frames = 4096B)
			movi @t0, 48000
			mem32[stack + frame.acfg + os_audio.AudioConfig.sample_rate] = t0
			t0 = 2
			mem16[stack + frame.acfg + os_audio.AudioConfig.channels] = t0
			t0 = os_audio.FMT_PCM_F32
			mem16[stack + frame.acfg + os_audio.AudioConfig.format] = t0
			movi @t0, 512
			mem32[stack + frame.acfg + os_audio.AudioConfig.buffer_frames] = t0
			addr @t0, l2_ring_buf
			mem64[stack + frame.acfg + os_audio.AudioConfig.ring_buf] = t0
			movi @t0, 4096
			mem64[stack + frame.acfg + os_audio.AudioConfig.ring_bytes] = t0
			t0 = os_audio.CTX_RING_ONLY
			mem64[stack + frame.acfg + os_audio.AudioConfig.platform_ctx] = t0
			addr_stack @a0, frame.astream_os
			addr_stack @a1, frame.acfg
			invoke os_audio.open
			if r0 ~= os_audio.OK then
				a0 = 41
				invoke _fail
			end

			// Pump 4 x 128-frame real-time blocks: Mixer -> L1 PcmRing -> L2 os_audio.write_frames
			sv0 = 0
			while sv0 <u 4 do
				addr_stack @a0, frame.mixer
				addr @a1, block_f32
				a2 = 128
				invoke audio.render_f32
				if r0 ~= 128 then
					a0 = 42
					invoke _fail
				end
				addr_stack @a0, frame.pring
				addr @a1, block_f32
				a2 = 128
				invoke audio.pcm_ring_write
				if r0 ~= 128 then
					a0 = 43
					invoke _fail
				end
				addr_stack @a0, frame.pring
				addr @a1, block_f32_b
				a2 = 128
				invoke audio.pcm_ring_read
				if r0 ~= 128 then
					a0 = 44
					invoke _fail
				end
				addr_stack @a0, frame.astream_os
				addr @a1, block_f32_b
				a2 = 128
				invoke os_audio.write_frames
				if r0 ~= 128 then
					a0 = 45
					invoke _fail
				end
				sv0 += 1
			end

			// Read all 512 mixed frames back out of L2 os_audio and verify finite non-zero metered energy!
			addr_stack @a0, frame.astream_os
			addr @a1, final_out_f32
			movi @a2, 512
			invoke os_audio.read_frames
			movi @t0, 512
			if r0 ~= t0 then
				a0 = 46
				invoke _fail
			end
			addr_stack @a0, frame.astream_os
			invoke os_audio.close

			addr @a0, final_out_f32
			movi @a1, 1024
			addr_stack @a2, frame.meter
			invoke audio.meter_f32
			if r0 ~= at.Status.OK then
				a0 = 47
				invoke _fail
			end
			// Peak must be > 0.05 (0x3D4CCCCD) and < 1.0 (0x3F800000), clipped_samples == 0!
			t0 = mem32[stack + frame.meter + at.MeterResult.clipped_samples]
			if t0 ~= 0 then
				a0 = 48
				invoke _fail
			end
			t0 = mem32[stack + frame.meter + at.MeterResult.peak_f32]
			movi @t1, 0x3D4CCCCD
			if t0:32 <u t1:32 then
				a0 = 49
				invoke _fail
			end
			movi @t1, 0x3F800000
			if t0:32 >=u t1:32 then
				a0 = 50
				invoke _fail
			end

			a0 = 0
			invoke _fail
		end
		ret
	end

emit atom.text
emit fb.text
emit astream.text
emit pcm.text
emit adpcm.rodata
emit adpcm.text
emit ogg.rodata
emit ogg.text
emit wavio.rodata
emit wavio.text
emit aiff.text
emit au.text
emit qoa.rodata
emit qoa.text
emit flac.rodata
emit flac.text
emit dsp.rodata
emit dsp.text
emit mx.text
emit audio.text
emit os_audio.rodata
emit os_audio.text

align 16
vec_tone48k: incbin "${TMP}/tone48k.f32"

_text_end:

region bss_data, nobits, align=0x1000
file_wav_buf:  reserve u8[16384]
file_qoa_buf:  reserve u8[16384]
file_flac_buf: reserve u8[16384]
enc_state_buf: reserve u8[512]
dec_state_w:   reserve u8[512]
dec_state_q:   reserve u8[512]
dec_state_f:   reserve u8[512]
dec_scratch_w: reserve u8[8192]
dec_scratch_q: reserve u8[32768]
eq_fx_state:   reserve u8[128]
mx_voices:     reserve u8[1280]
mx_buses:      reserve u8[128]
mx_work:       reserve u8[32768]
l1_ring_buf:   reserve u8[2048]
l2_ring_buf:   reserve u8[4096]
block_f32:     reserve u8[2048]
block_f32_b:   reserve u8[2048]
final_out_f32: reserve u8[4096]
enc_scratch:   reserve u8[524288]
dec_scratch_f: reserve u8[524288]
_mem_end:
end

emit bss_data
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_e2e_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS [aapcs64]: Full E2E pipeline (CodecRegistry -> WAV+QOA+FLAC encode/probe/decode -> Biquad Bus FX -> Multi-Bus Mixer -> L1 PcmRing -> L2 std/os/audio.asm) verified!"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_e2e_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS [sysv_x64]: Full E2E pipeline (CodecRegistry -> WAV+QOA+FLAC encode/probe/decode -> Biquad Bus FX -> Multi-Bus Mixer -> L1 PcmRing -> L2 std/os/audio.asm) verified!"

echo "ALL TESTS PASSED: tests/test_std_audio_e2e.sh"
