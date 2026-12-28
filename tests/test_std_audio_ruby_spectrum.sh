#!/usr/bin/env bash
# tests/test_std_audio_ruby_spectrum.sh — Issue #177 Verification Suite
# Modules: std/abi/ruby_audio.asm, std/os/audio.asm (Ruby AUD1 backend), std/audio/spectrum.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_ruby_spectrum.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_ruby_spectrum.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/abi/ruby_audio.asm" as raud
import "std/os/audio.asm" as audio
import "std/audio/spectrum.hydro" as spec
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/abi/ruby_audio.asm std/audio/spectrum.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains syscall/svc/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' std/audio/spectrum.hydro | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
	echo "FAIL: Layer 1 module std/audio/spectrum.hydro has OS/ABI import"
	exit 1
fi
echo "PASS: 0-byte import across all 6 ABIs; Layer 0/1 purity & pin-safety verified."

echo "=== 2. Direct 6-ABI --check-unemitted --std-pin --pin-safe --lint --fmt Proofs ==="
for m in std/abi/ruby_audio.asm std/os/audio.asm std/audio/spectrum.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: 6-ABI check failed on $m"
		exit 1
	fi
done
echo "PASS: All 3 modules PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/spectrum.hydro" as spec
import "std/os/audio.asm" as audio

region text
export function check_spectrum(
	cfg: *spec.SpectrumConfig,
	bands: *spec.SpectrumBand,
	samples: *const f32
): i32
	local r0: i32 = spec.config_default(cfg, bands, 16, 48000)
	local hz: u32 = spec.band_center_hz(4, 16, 0x42200000, 0x467A0000)
	local r1: i32 = spec.analyze_bands(samples, 1024, 2, cfg)
	return r0 + r1
end

export function check_audio(st: *audio.AudioStream, cfg: *const audio.AudioConfig, pcm: *const u8): i64
	local r0: i64 = audio.open(st, cfg)
	local w0: i64 = audio.write_frames(st, pcm, 64)
	local d0: u32 = audio.delay_frames(st)
	local p0: i64 = audio.pause(st, true)
	local c0: i64 = audio.close(st)
	return r0 + w0 + p0 + c0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified spectrum & audio FFI surface!"
fi

echo "=== 4. Generate Test Signals (Silence, 440 Hz Stereo, 4000 Hz Mono) ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math

tmp = sys.argv[1]
sr = 48000
n = 1024

# Silence (1024 mono f32)
open(os.path.join(tmp, "sig_silence.f32"), "wb").write(struct.pack(f"<{n}f", *([0.0] * n)))

# 440 Hz full-scale sine wave (1024 stereo interleaved f32)
s440 = []
for i in range(n):
    v = math.sin(2.0 * math.pi * 440.0 * i / sr)
    s440.append(v)
    s440.append(v)
open(os.path.join(tmp, "sig_440_st.f32"), "wb").write(struct.pack(f"<{2*n}f", *s440))

# 4000 Hz full-scale sine wave (1024 mono f32)
s4000 = [math.sin(2.0 * math.pi * 4000.0 * i / sr) for i in range(n)]
open(os.path.join(tmp, "sig_4000_mo.f32"), "wb").write(struct.pack(f"<{n}f", *s4000))
PY

echo "=== 5. Build & Execute Dual-Arch Runtime Verification (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/abi/ruby_audio.asm" as raud
import "std/os/audio.asm" as audio
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/spectrum.hydro" as spec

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

// Callback: _on_kick(stream_id: u32, user_ctx: u64) -> i64
_on_kick:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		addr.near @t0, kick_count
		t1 = mem64[t0]
		t1 += 1
		mem64[t0] = t1
		addr.near @t0, kick_last_sid
		mem64[t0] = a0
		addr.near @t0, kick_last_ctx
		mem64[t0] = a1
		r0 = 0
		ret
	end

// Callback: _on_close(stream_id: u32, user_ctx: u64) -> i64
_on_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		addr.near @t0, close_count
		t1 = mem64[t0]
		t1 += 1
		mem64[t0] = t1
		addr.near @t0, close_last_sid
		mem64[t0] = a0
		addr.near @t0, close_last_ctx
		mem64[t0] = a1
		r0 = 0
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: audio.AudioStream, cfg: audio.AudioConfig, rctx: audio.RubyAudioCtx, scfg: spec.SpectrumConfig), align 16
			// ================================================================
			// PART A: Ruby OS AUD1 Backend Tests
			// ================================================================
			addr.near @sv0, ruby_ring_vmo

			// Initialize RubyAudioCtx
			movi @t0, audio.RUBY_AUDIO_CTX_MAGIC
			mem64[stack + frame.rctx + audio.RubyAudioCtx.magic] = t0
			mem64[stack + frame.rctx + audio.RubyAudioCtx.ring_va] = sv0
			t0 = 7
			mem32[stack + frame.rctx + audio.RubyAudioCtx.stream_id] = t0:32
			t0 = 0
			mem32[stack + frame.rctx + audio.RubyAudioCtx._pad0] = t0:32
			addr.near @t0, _on_kick
			mem64[stack + frame.rctx + audio.RubyAudioCtx.kick_fn] = t0
			addr.near @t0, _on_close
			mem64[stack + frame.rctx + audio.RubyAudioCtx.close_fn] = t0
			movi @t0, 0xCAFEBABE12345678
			mem64[stack + frame.rctx + audio.RubyAudioCtx.user_ctx] = t0

			// Initialize AudioConfig (48 kHz, stereo, S16_LE, ring_buf=0 to prove Ruby ring VMO is used)
			movi @t0, raud.AUD_SAMPLE_RATE
			mem32[stack + frame.cfg + audio.AudioConfig.sample_rate] = t0:32
			t0 = raud.AUD_CHANNELS
			mem16[stack + frame.cfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.cfg + audio.AudioConfig.format] = t0
			t0 = 0
			mem32[stack + frame.cfg + audio.AudioConfig.buffer_frames] = t0:32
			mem32[stack + frame.cfg + audio.AudioConfig._pad] = t0:32
			mem64[stack + frame.cfg + audio.AudioConfig.ring_buf] = t0
			mem64[stack + frame.cfg + audio.AudioConfig.ring_bytes] = t0
			addr_stack @t0, frame.rctx
			mem64[stack + frame.cfg + audio.AudioConfig.platform_ctx] = t0

			// A1. Reject bad AudRingHeader.magic
			movi @t0, 0xDEADBEEF
			mem32[sv0 + raud.AudRingHeader.magic] = t0:32
			movi @t0, raud.AUD_RING_CAP_FRAMES
			mem32[sv0 + raud.AudRingHeader.cap_frames] = t0:32
			addr_stack @a0, frame.st
			addr_stack @a1, frame.cfg
			invoke audio.open
			t0 = audio.ERR_INVALID
			if r0 ~= t0 then
				a0 = 10
				invoke _fail
			end

			// A2. Reject bad AudRingHeader.cap_frames
			movi @t0, raud.AUD_RING_MAGIC
			mem32[sv0 + raud.AudRingHeader.magic] = t0:32
			movi @t0, 1024
			mem32[sv0 + raud.AudRingHeader.cap_frames] = t0:32
			addr_stack @a0, frame.st
			addr_stack @a1, frame.cfg
			invoke audio.open
			t0 = audio.ERR_INVALID
			if r0 ~= t0 then
				a0 = 11
				invoke _fail
			end

			// A3. Valid AudRingHeader opens cleanly
			movi @t0, raud.AUD_RING_CAP_FRAMES
			mem32[sv0 + raud.AudRingHeader.cap_frames] = t0:32
			t0 = raud.AUD_PROTO_VERSION
			mem32[sv0 + raud.AudRingHeader.version] = t0:32
			movi @t0, raud.AUD_SAMPLE_RATE
			mem32[sv0 + raud.AudRingHeader.sample_rate] = t0:32
			t0 = raud.AUD_CHANNELS
			mem32[sv0 + raud.AudRingHeader.channels] = t0:32
			// Start near wraparound boundary: write_idx = read_idx = 16300
			movi @t0, 16300
			mem32[sv0 + raud.AudRingHeader.write_idx] = t0:32
			mem32[sv0 + raud.AudRingHeader.read_idx] = t0:32

			addr_stack @a0, frame.st
			addr_stack @a1, frame.cfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 12
				invoke _fail
			end

			// Check sample_rate, channels, delay_frames, writable_frames
			addr_stack @a0, frame.st
			invoke audio.sample_rate
			movi @t0, 48000
			if r0 ~= t0 then
				a0 = 13
				invoke _fail
			end
			addr_stack @a0, frame.st
			invoke audio.channels
			if r0 ~= 2 then
				a0 = 14
				invoke _fail
			end
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 0 then
				a0 = 15
				invoke _fail
			end
			addr_stack @a0, frame.st
			invoke audio.writable_frames
			movi @t0, raud.AUD_RING_CAP_FRAMES
			if r0 ~= t0 then
				a0 = 16
				invoke _fail
			end

			// A4. Prepare 128 distinct stereo S16_LE frames & write across wraparound (16300 + 128 = 16428 -> wraps at 16368!)
			addr.near @sv1, pcm_test_frames
			sv2 = 0
			while sv2 <u 128 do
				// Frame pattern: 0xA0000000 | (sv2 << 16) | (sv2 + 1)
				t0 = sv2
				t0 <<= 16
				t1 = sv2
				t1 += 1
				t0 |= t1
				movi @t1, 0xA0000000
				t0 |= t1
				a0 = sv2
				a0 <<= 2
				mem32[sv1 + a0] = t0:32
				sv2 += 1
			end

			addr_stack @a0, frame.st
			a1 = sv1
			a2 = 128
			invoke audio.write_frames
			if r0 ~= 128 then
				a0 = 17
				invoke _fail
			end

			// Verify AudRingHeader.write_idx == 16428 and delay_frames == 128
			t0 = mem32[sv0 + raud.AudRingHeader.write_idx]
			movi @t1, 16428
			if t0 ~= t1 then
				a0 = 18
				invoke _fail
			end
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 128 then
				a0 = 19
				invoke _fail
			end

			// Verify kick_fn fired once with stream_id=7, user_ctx=0xCAFEBABE12345678
			addr.near @t0, kick_count
			t1 = mem64[t0]
			if t1 ~= 1 then
				a0 = 20
				invoke _fail
			end
			addr.near @t0, kick_last_sid
			t1 = mem64[t0]
			if t1 ~= 7 then
				a0 = 21
				invoke _fail
			end
			addr.near @t0, kick_last_ctx
			t1 = mem64[t0]
			movi @t0, 0xCAFEBABE12345678
			if t1 ~= t0 then
				a0 = 22
				invoke _fail
			end

			// Verify exact ring wraparound contents:
			// First 68 frames at slots 16300..16367, remaining 60 frames at slots 0..59
			sv3 = sv0
			sv3 += raud.AUD_RING_HEADER_BYTES
			sv2 = 0
			while sv2 <u 68 do
				a0 = 16300
				a0 += sv2
				a0 <<= 2
				t0 = mem32[sv3 + a0]
				a1 = sv2
				a1 <<= 2
				t1 = mem32[sv1 + a1]
				if t0 ~= t1 then
					a0 = 23
					invoke _fail
				end
				sv2 += 1
			end
			sv2 = 0
			while sv2 <u 60 do
				a0 = sv2
				a0 <<= 2
				t0 = mem32[sv3 + a0]
				a1 = sv2
				a1 += 68
				a1 <<= 2
				t1 = mem32[sv1 + a1]
				if t0 ~= t1 then
					a0 = 24
					invoke _fail
				end
				sv2 += 1
			end

			// A5. Pause blocks write_frames; resume re-kicks DMA since delay_frames > 0
			addr_stack @a0, frame.st
			a1 = 1
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 25
				invoke _fail
			end
			addr_stack @a0, frame.st
			a1 = sv1
			a2 = 16
			invoke audio.write_frames
			if r0 ~= 0 then
				a0 = 26
				invoke _fail
			end
			addr_stack @a0, frame.st
			a1 = 0
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 27
				invoke _fail
			end
			addr.near @t0, kick_count
			t1 = mem64[t0]
			if t1 ~= 2 then
				a0 = 28
				invoke _fail
			end

			// Simulate audio.exe consuming 64 frames -> delay_frames == 64
			movi @t0, 16364
			mem32[sv0 + raud.AudRingHeader.read_idx] = t0:32
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 64 then
				a0 = 29
				invoke _fail
			end

			// A6. Close fires close_fn once with stream_id=7, user_ctx=0xCAFEBABE12345678 (idempotent!)
			addr_stack @a0, frame.st
			invoke audio.close
			if r0 ~= audio.OK then
				a0 = 30
				invoke _fail
			end
			addr_stack @a0, frame.st
			invoke audio.close
			if r0 ~= audio.OK then
				a0 = 31
				invoke _fail
			end
			addr.near @t0, close_count
			t1 = mem64[t0]
			if t1 ~= 1 then
				a0 = 32
				invoke _fail
			end
			addr.near @t0, close_last_sid
			t1 = mem64[t0]
			if t1 ~= 7 then
				a0 = 33
				invoke _fail
			end
			addr.near @t0, close_last_ctx
			t1 = mem64[t0]
			movi @t0, 0xCAFEBABE12345678
			if t1 ~= t0 then
				a0 = 34
				invoke _fail
			end

			// ================================================================
			// PART B: std/audio/spectrum.hydro Tests
			// ================================================================
			// B1. Silence (16 bands @ 48 kHz)
			addr_stack @a0, frame.scfg
			addr.near @a1, bands_silence
			a2 = 16
			movi @a3, 48000
			invoke spec.config_default
			if r0 ~= at.Status.OK then
				a0 = 40
				invoke _fail
			end
			addr.near @a0, sig_silence
			a1 = 1024
			a2 = 1
			addr_stack @a3, frame.scfg
			invoke spec.analyze_bands
			if r0 ~= at.Status.OK then
				a0 = 41
				invoke _fail
			end

			// B2. 440 Hz stereo sine wave (16 bands @ 48 kHz, with prev_levels tracking)
			addr_stack @a0, frame.scfg
			addr.near @a1, bands_440
			a2 = 16
			movi @a3, 48000
			invoke spec.config_default
			addr.near @t0, prev_levels_buf
			mem64[stack + frame.scfg + spec.SpectrumConfig.prev_levels] = t0
			t0 = 0
			mem32[stack + frame.scfg + spec.SpectrumConfig.smoothing_f32] = t0:32
			addr.near @a0, sig_440_st
			a1 = 1024
			a2 = 2
			addr_stack @a3, frame.scfg
			invoke spec.analyze_bands
			if r0 ~= at.Status.OK then
				a0 = 42
				invoke _fail
			end

			// B3. Temporal smoothing: run silence with smoothing=0.5 using prev_levels from 440 Hz!
			addr.near @t0, bands_smooth
			mem64[stack + frame.scfg + spec.SpectrumConfig.out_bands] = t0
			movi @t0, 0x3F000000 // 0.5f
			mem32[stack + frame.scfg + spec.SpectrumConfig.smoothing_f32] = t0:32
			addr.near @a0, sig_silence
			a1 = 1024
			a2 = 1
			addr_stack @a3, frame.scfg
			invoke spec.analyze_bands
			if r0 ~= at.Status.OK then
				a0 = 43
				invoke _fail
			end

			// B4. 4000 Hz mono sine wave (25-band 1/3-octave RTA: 62.5 Hz .. 16000 Hz @ 48 kHz -> proves arbitrary N-band support!)
			addr_stack @a0, frame.scfg
			addr.near @a1, bands_4000
			a2 = 25
			movi @a3, 48000
			invoke spec.config_default
			if r0 ~= at.Status.OK then
				a0 = 44
				invoke _fail
			end
			movi @t0, 0x427A0000 // 62.5f
			mem32[stack + frame.scfg + spec.SpectrumConfig.min_hz_f32] = t0:32
			addr.near @a0, sig_4000_mo
			a1 = 1024
			a2 = 1
			addr_stack @a3, frame.scfg
			invoke spec.analyze_bands
			if r0 ~= at.Status.OK then
				a0 = 45
				invoke _fail
			end

			// Write binary spectrum outputs for Python oracle + cross-arch bit-identity check
			addr.near @a0, path_silence
			addr.near @a1, bands_silence
			a2 = 16 * spec.SpectrumBand.SIZE
			invoke _write_file

			addr.near @a0, path_440
			addr.near @a1, bands_440
			a2 = 16 * spec.SpectrumBand.SIZE
			invoke _write_file

			addr.near @a0, path_smooth
			addr.near @a1, bands_smooth
			a2 = 16 * spec.SpectrumBand.SIZE
			invoke _write_file

			addr.near @a0, path_4000
			addr.near @a1, bands_4000
			a2 = 25 * spec.SpectrumBand.SIZE
			invoke _write_file

			a0 = 0
			invoke _fail
		end
		ret
	end

emit audio.rodata
emit audio.text
emit fb.text
emit spec.text

align 16
path_silence: cstr "${TMP}/out_silence.bin"
path_440:     cstr "${TMP}/out_440.bin"
path_smooth:  cstr "${TMP}/out_smooth.bin"
path_4000:    cstr "${TMP}/out_4000.bin"

align 16
sig_silence: incbin "${TMP}/sig_silence.f32"
align 16
sig_440_st:  incbin "${TMP}/sig_440_st.f32"
align 16
sig_4000_mo: incbin "${TMP}/sig_4000_mo.f32"

_text_end:

region bss_data, nobits, align=0x1000
ruby_ring_vmo:   reserve u8[raud.AUD_RING_VMO_BYTES]
pcm_test_frames: reserve u8[512]
kick_count:      reserve u8[8]
kick_last_sid:   reserve u8[8]
kick_last_ctx:   reserve u8[8]
close_count:     reserve u8[8]
close_last_sid:  reserve u8[8]
close_last_ctx:  reserve u8[8]
bands_silence:   reserve u8[16 * spec.SpectrumBand.SIZE]
bands_440:       reserve u8[16 * spec.SpectrumBand.SIZE]
bands_smooth:    reserve u8[16 * spec.SpectrumBand.SIZE]
bands_4000:      reserve u8[25 * spec.SpectrumBand.SIZE]
prev_levels_buf: reserve u8[16 * 4]
_mem_end:
end

emit bss_data
EOF

run_and_capture() {
	local arch="$1"
	local runner="$2"
	"$SAPPHIRE" build --target "$arch" "$TMP/test_rt.asm" -o "$TMP/test_${arch}"
	chmod +x "$TMP/test_${arch}"
	rm -f "$TMP/out_silence.bin" "$TMP/out_440.bin" "$TMP/out_smooth.bin" "$TMP/out_4000.bin"
	touch "$TMP/out_silence.bin" "$TMP/out_440.bin" "$TMP/out_smooth.bin" "$TMP/out_4000.bin"
	"$runner" "$TMP/test_${arch}"
	cp "$TMP/out_silence.bin" "$TMP/out_silence_${arch}.bin"
	cp "$TMP/out_440.bin" "$TMP/out_440_${arch}.bin"
	cp "$TMP/out_smooth.bin" "$TMP/out_smooth_${arch}.bin"
	cp "$TMP/out_4000.bin" "$TMP/out_4000_${arch}.bin"
}

run_and_capture "sysv_x64" run_x64
run_and_capture "aapcs64" run_a64

python3 - "$TMP" <<'PY'
import os, sys, struct

tmp = sys.argv[1]

def read_bands(path, n):
    data = open(path, "rb").read()
    assert len(data) == n * 16, f"unexpected size {len(data)} for {path}"
    return [struct.unpack_from("<fffI", data, i * 16) for i in range(n)]

# 1. Exact cross-arch bit-identity (x86-64 == AArch64 byte-for-byte!)
for name in ("out_silence", "out_440", "out_smooth", "out_4000"):
    b_x64 = open(os.path.join(tmp, f"{name}_sysv_x64.bin"), "rb").read()
    b_a64 = open(os.path.join(tmp, f"{name}_aapcs64.bin"), "rb").read()
    assert b_x64 == b_a64, f"FAIL: {name} differs between sysv_x64 and aapcs64!"

# 2. Silence -> all 16 bands == 0
sil = read_bands(os.path.join(tmp, "out_silence_sysv_x64.bin"), 16)
for i, (hz, mag, db, pct) in enumerate(sil):
    assert pct == 0 and mag == 0.0 and abs(db - (-60.0)) < 1e-4, f"silence band {i} non-zero: {(hz, mag, db, pct)}"

# 3. 440 Hz stereo sine wave -> peak band near 440 Hz with level_pct >= 80
b440 = read_bands(os.path.join(tmp, "out_440_sysv_x64.bin"), 16)
peak_i = max(range(16), key=lambda i: b440[i][1])
peak_hz, peak_mag, peak_db, peak_pct = b440[peak_i]
closest_440 = min(range(16), key=lambda i: abs(b440[i][0] - 440.0))
assert peak_i == closest_440, f"440 Hz peak at band {peak_i} ({peak_hz:.1f} Hz), expected band {closest_440} ({b440[closest_440][0]:.1f} Hz)"
assert peak_pct >= 80, f"440 Hz peak level_pct={peak_pct} < 80 (mag={peak_mag:.4f}, db={peak_db:.2f})"
assert b440[0][3] < 20 and b440[15][3] < 20, f"440 Hz off-band leakage too high: low={b440[0][3]}, high={b440[15][3]}"

# 4. Temporal smoothing (alpha=0.5 on silence after 440 Hz) -> peak mag halved
bsm = read_bands(os.path.join(tmp, "out_smooth_sysv_x64.bin"), 16)
assert abs(bsm[peak_i][1] - 0.5 * peak_mag) < 1e-5, f"smoothing mismatch: {bsm[peak_i][1]} vs {0.5 * peak_mag}"

# 5. 4000 Hz mono sine wave (25-band 1/3-octave RTA) -> peak band at 4000 Hz with level_pct >= 80
b4000 = read_bands(os.path.join(tmp, "out_4000_sysv_x64.bin"), 25)
peak4k_i = max(range(25), key=lambda i: b4000[i][1])
closest_4k = min(range(25), key=lambda i: abs(b4000[i][0] - 4000.0))
assert peak4k_i == closest_4k, f"4000 Hz peak at band {peak4k_i} ({b4000[peak4k_i][0]:.1f} Hz), expected {closest_4k} ({b4000[closest_4k][0]:.1f} Hz)"
assert b4000[peak4k_i][3] >= 80, f"4000 Hz peak level_pct={b4000[peak4k_i][3]} < 80"
assert b4000[0][3] < 20 and b4000[8][3] < 20, f"4000 Hz low-band leakage too high"

print(f"PASS [sysv_x64 == aapcs64 bit-identical]:")
print(f"  Ruby AUD1: bad-magic/bad-cap rejected, 16368-frame ring wraparound, delay_frames, pause/resume, kick_fn & close_fn verified!")
print(f"  Spectrum: silence=0%, 440Hz peak band #{peak_i} ({peak_hz:.1f}Hz)={peak_pct}% ({peak_db:.1f}dBFS), 4000Hz (25-band) peak #{peak4k_i} ({b4000[peak4k_i][0]:.1f}Hz)={b4000[peak4k_i][3]}%, smoothing verified!")
PY

echo "ALL TESTS PASSED: tests/test_std_audio_ruby_spectrum.sh"
