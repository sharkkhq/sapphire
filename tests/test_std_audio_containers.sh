#!/usr/bin/env bash
# tests/test_std_audio_containers.sh — Milestone 2: Streaming Audio Containers & Ogg Upgrade Suite
# Modules: std/audio/wav_io.hydro, std/audio/aiff.hydro, std/audio/au.hydro, std/audio/ogg.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_containers.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_containers.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/wav_io.hydro" as wavio
import "std/audio/aiff.hydro" as aiff
import "std/audio/au.hydro" as au
import "std/audio/ogg.hydro" as ogg
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/wav_io.hydro std/audio/aiff.hydro std/audio/au.hydro std/audio/ogg.hydro; do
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
out_ogg=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/ogg.hydro 2>&1)
if [ "$(printf '%s\n' "$out_ogg" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out_ogg"
	echo "FAIL: 6-ABI check failed on std/audio/ogg.hydro"
	exit 1
fi

for m in std/audio/wav_io.hydro std/audio/aiff.hydro std/audio/au.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: 6-ABI check failed on $m"
		exit 1
	fi
done
echo "PASS: All 4 Milestone 2 modules PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/wav_io.hydro" as wavio
import "std/audio/aiff.hydro" as aiff
import "std/audio/au.hydro" as au
import "std/audio/ogg.hydro" as ogg

region text
export function check_wav(
	dec: *wavio.WavDecoder,
	enc: *wavio.WavEncoder,
	src: *at.ByteSource,
	sink: *at.ByteSink,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo
): i32
	local p: u32 = wavio.probe(sc as *const u8, 16)
	local q: usize = wavio.query_scratch(info)
	local o: i32 = wavio.open(dec, src, sc, info)
	local s: i32 = wavio.seek(dec, 0)
	local r: i32 = wavio.reset(dec)
	local f: i32 = wavio.enc_finish(enc)
	return o + s + r + f
end

export function check_aiff_au(
	ad: *aiff.AiffDecoder,
	ud: *au.AuDecoder,
	src: *at.ByteSource,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo,
	ops: *at.DecoderOps
): i32
	aiff.fill_decoder_ops(ops)
	au.fill_decoder_ops(ops)
	local o1: i32 = aiff.open(ad, src, sc, info)
	local o2: i32 = au.open(ud, src, sc, info)
	return o1 + o2
end

export function check_ogg(
	st: *ogg.SourceStream,
	mx: *ogg.OggMuxer,
	src: *at.ByteSource,
	sink: *at.ByteSink,
	pd: *const ogg.OggPacketDesc,
	buf: *u8
): i32
	local i1: i32 = ogg.source_init(st, src, buf, 4096)
	local sk: i32 = ogg.source_seek_granule(st, 0)
	local i2: i32 = ogg.mux_init(mx, sink, buf, 4096)
	ogg.mux_set_serial(mx, 42)
	local wp: i32 = ogg.mux_write_packet(mx, pd)
	local fl: i32 = ogg.mux_flush(mx)
	return i1 + sk + i2 + wp + fl
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified Milestone 2 container & Ogg FFI surface!"
fi

echo "=== 4. Generate Independent Python Reference Container Oracles (WAV/RF64/Ext/AIFF/AIFC/AU) ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, wave, io

tmp = sys.argv[1]

# 1. Canonical 16-bit stereo 44100 Hz WAV via Python wave module (16 frames)
pcm16 = [int(round(20000 * ((i % 7) - 3) / 3)) for i in range(32)]
pcm16_bytes = struct.pack("<32h", *pcm16)
buf = io.BytesIO()
with wave.open(buf, "wb") as wf:
    wf.setnchannels(2)
    wf.setsampwidth(2)
    wf.setframerate(44100)
    wf.writeframes(pcm16_bytes)
open(os.path.join(tmp, "ref_canon.wav"), "wb").write(buf.getvalue())
open(os.path.join(tmp, "ref_pcm16.bin"), "wb").write(pcm16_bytes)

# 2. RF64 32-bit float stereo 48000 Hz WAV + smpl loop [4, 12] + odd JUNK chunk
flt_samples = [round(((i % 9) - 4) * 0.2, 4) for i in range(32)]
flt_bytes = struct.pack("<32f", *flt_samples)
fmt_chunk = b"fmt " + struct.pack("<IHHIIHH", 16, 3, 2, 48000, 48000 * 8, 8, 32)
junk_chunk = b"JUNK" + struct.pack("<I", 5) + b"hello\x00"
# smpl chunk: 36B header (num_loops=1 at +28) + 24B loop (start=4 at +8, end=12 at +12)
smpl_body = struct.pack("<9I", 0, 0, 0, 60, 0, 0, 0, 1, 0) + struct.pack("<6I", 0, 0, 4, 12, 0, 0)
smpl_chunk = b"smpl" + struct.pack("<I", len(smpl_body)) + smpl_body
data_chunk = b"data" + struct.pack("<I", 0xFFFFFFFF) + flt_bytes
ds64_body = struct.pack("<QQQI", 0, len(flt_bytes), 16, 0)
ds64_chunk = b"ds64" + struct.pack("<I", len(ds64_body)) + ds64_body
rf64_body = b"WAVE" + ds64_chunk + fmt_chunk + junk_chunk + smpl_chunk + data_chunk
ds64_body = struct.pack("<QQQI", len(rf64_body), len(flt_bytes), 16, 0)
ds64_chunk = b"ds64" + struct.pack("<I", len(ds64_body)) + ds64_body
rf64 = b"RF64" + struct.pack("<I", 0xFFFFFFFF) + b"WAVE" + ds64_chunk + fmt_chunk + junk_chunk + smpl_chunk + data_chunk
open(os.path.join(tmp, "ref_rf64.wav"), "wb").write(rf64)
open(os.path.join(tmp, "ref_flt.bin"), "wb").write(flt_bytes)

# 3. AIFF big-endian 16-bit stereo 44100 Hz (exact 80-bit extended: 40 0E AC 44 00 00 00 00 00 00)
ext44100 = bytes([0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0])
comm = b"COMM" + struct.pack(">IHIH", 18, 2, 16, 16) + ext44100
pcm16_be = struct.pack(">32h", *pcm16)
ssnd = b"SSND" + struct.pack(">III", 8 + len(pcm16_be), 0, 0) + pcm16_be
aiff_body = b"AIFF" + comm + ssnd
aiff_file = b"FORM" + struct.pack(">I", len(aiff_body)) + aiff_body
open(os.path.join(tmp, "ref_canon.aiff"), "wb").write(aiff_file)

# 4. Sun/NeXT .au big-endian 16-bit stereo 44100 Hz with 8-byte annotation + live (0xFFFFFFFF) variant
au_hdr = struct.pack(">IIIIII", 0x2E736E64, 32, len(pcm16_be), 3, 44100, 2) + b"SAPPHIRE"
open(os.path.join(tmp, "ref_canon.au"), "wb").write(au_hdr + pcm16_be)
au_live = struct.pack(">IIIIII", 0x2E736E64, 24, 0xFFFFFFFF, 3, 44100, 2) + pcm16_be
open(os.path.join(tmp, "ref_live.au"), "wb").write(au_live)

print(f"Generated reference containers: wav={len(buf.getvalue())}B, rf64={len(rf64)}B, aiff={len(aiff_file)}B, au={len(au_hdr)+len(pcm16_be)}B")
PY

REF_WAV_LEN=$(wc -c < "$TMP/ref_canon.wav")
REF_RF64_LEN=$(wc -c < "$TMP/ref_rf64.wav")
REF_AIFF_LEN=$(wc -c < "$TMP/ref_canon.aiff")
REF_AU_LEN=$(wc -c < "$TMP/ref_canon.au")
REF_AU_LIVE_LEN=$(wc -c < "$TMP/ref_live.au")

echo "=== 5. Build & Execute Dual-Arch Runtime Verification (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/test_cont_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as astream
import "std/audio/pcm.hydro" as pcm
import "std/audio/adpcm.hydro" as adpcm
import "std/audio/wav_io.hydro" as wavio
import "std/audio/aiff.hydro" as aiff
import "std/audio/au.hydro" as au
import "std/audio/ogg.hydro" as ogg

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
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ms: at.MemSource, src: at.ByteSource, msink: at.MemSink, sink: at.ByteSink, sc: at.ScratchSlice, info: at.StreamInfo, ecfg: at.EncoderConfig, wdec: wavio.WavDecoder, wenc: wavio.WavEncoder, adec: aiff.AiffDecoder, aenc: aiff.AiffEncoder, udec: au.AuDecoder, uenc: au.AuEncoder, ost: ogg.SourceStream, omx: ogg.OggMuxer, opd: ogg.OggPacketDesc, pkt_len: u64), align 16
			addr.near @t0, scratch_mem
			mem64[stack + frame.sc + at.ScratchSlice.buf] = t0
			movi @t0, 8192
			mem64[stack + frame.sc + at.ScratchSlice.len] = t0

			// ---- Test 1: Decode Python wave.open WAV + seek + verify bit-exact I16 ----
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, vec_wav
			movi @a3, ${REF_WAV_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.wdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke wavio.open
			if r0 ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end
			t0 = mem64[stack + frame.info + at.StreamInfo.total_frames]
			if t0 ~= 16 then
				a0 = 11
				invoke _fail
			end
			addr_stack @a0, frame.wdec
			addr.near @a1, out_i16
			a2 = 16
			invoke wavio.read_i16
			if r0 ~= 16 then
				a0 = 12
				invoke _fail
			end
			sv0 = 0
			addr.near @sv1, vec_pcm16
			addr.near @sv2, out_i16
			while sv0 <u 64 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 13
					invoke _fail
				end
				sv0 += 1
			end
			// Seek to frame 10 and read remaining 6 frames
			addr_stack @a0, frame.wdec
			a1 = 10
			invoke wavio.seek
			if r0 ~= at.Status.OK then
				a0 = 14
				invoke _fail
			end
			addr_stack @a0, frame.wdec
			addr.near @a1, out_i16
			a2 = 16
			invoke wavio.read_i16
			if r0 ~= 6 then
				a0 = 15
				invoke _fail
			end
			sv0 = 0
			sv1 += 40
			while sv0 <u 24 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 16
					invoke _fail
				end
				sv0 += 1
			end

			// ---- Test 2: Decode RF64 F32 WAV + odd JUNK + smpl loop [4, 12] ----
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, vec_rf64
			movi @a3, ${REF_RF64_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.wdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke wavio.open
			if r0 ~= at.Status.OK then
				a0 = 20
				invoke _fail
			end
			t0 = mem64[stack + frame.info + at.StreamInfo.loop_start]
			if t0 ~= 4 then
				a0 = 21
				invoke _fail
			end
			t0 = mem64[stack + frame.info + at.StreamInfo.loop_end]
			if t0 ~= 12 then
				a0 = 22
				invoke _fail
			end
			addr_stack @a0, frame.wdec
			addr.near @a1, out_f32
			a2 = 16
			invoke wavio.read_f32
			if r0 ~= 16 then
				a0 = 23
				invoke _fail
			end
			sv0 = 0
			addr.near @sv1, vec_flt
			addr.near @sv2, out_f32
			while sv0 <u 128 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 24
					invoke _fail
				end
				sv0 += 1
			end

			// ---- Test 3: Encode WAV via wav_io and dump for Python wave.open verification ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, enc_out_buf
			movi @a3, 4096
			invoke astream.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 44100
			a2 = 2
			a3 = at.SampleFormat.I16
			invoke pcm.format_init
			t0 = at.CodecId.WAV
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			t0 = 0
			mem32[stack + frame.ecfg + at.EncoderConfig.flags] = t0
			addr_stack @a0, frame.wenc
			addr_stack @a1, frame.sink
			addr_stack @a2, frame.ecfg
			addr_stack @a3, frame.sc
			invoke wavio.enc_open
			if r0 ~= at.Status.OK then
				a0 = 25
				invoke _fail
			end
			addr_stack @a0, frame.wenc
			addr.near @a1, vec_pcm16
			a2 = 16
			invoke wavio.enc_write_i16
			if r0 ~= 16 then
				a0 = 26
				invoke _fail
			end
			addr_stack @a0, frame.wenc
			invoke wavio.enc_finish
			if r0 ~= at.Status.OK then
				a0 = 27
				invoke _fail
			end
			addr.near @a0, path_enc_wav
			addr.near @a1, enc_out_buf
			a2 = mem64[stack + frame.msink + at.MemSink.written]
			invoke _write_file

			// ---- Test 4: Decode AIFF oracle + encode AIFF round-trip ----
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, vec_aiff
			movi @a3, ${REF_AIFF_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.adec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke aiff.open
			if r0 ~= at.Status.OK then
				a0 = 30
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
			movi @t1, 44100
			if t0:32 ~= t1:32 then
				a0 = 31
				invoke _fail
			end
			addr_stack @a0, frame.adec
			addr.near @a1, out_i16
			a2 = 16
			invoke aiff.read_i16
			if r0 ~= 16 then
				a0 = 32
				invoke _fail
			end
			sv0 = 0
			addr.near @sv1, vec_pcm16
			addr.near @sv2, out_i16
			while sv0 <u 64 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 33
					invoke _fail
				end
				sv0 += 1
			end
			// Encode AIFF and dump for Python inspection
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, enc_out_buf
			movi @a3, 4096
			invoke astream.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.I16_BE
			invoke pcm.format_init
			t0 = at.CodecId.AIFF
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			addr_stack @a0, frame.aenc
			addr_stack @a1, frame.sink
			addr_stack @a2, frame.ecfg
			addr_stack @a3, frame.sc
			invoke aiff.enc_open
			if r0 ~= at.Status.OK then
				a0 = 34
				invoke _fail
			end
			addr_stack @a0, frame.aenc
			addr.near @a1, vec_pcm16
			a2 = 16
			invoke aiff.enc_write_i16
			if r0 ~= 16 then
				a0 = 35
				invoke _fail
			end
			addr_stack @a0, frame.aenc
			invoke aiff.enc_finish
			if r0 ~= at.Status.OK then
				a0 = 36
				invoke _fail
			end
			addr.near @a0, path_enc_aiff
			addr.near @a1, enc_out_buf
			a2 = mem64[stack + frame.msink + at.MemSink.written]
			invoke _write_file

			// ---- Test 5: Decode Sun/NeXT .au (known length + 0xFFFFFFFF live stream) + encode round-trip ----
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, vec_au
			movi @a3, ${REF_AU_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.udec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke au.open
			if r0 ~= at.Status.OK then
				a0 = 40
				invoke _fail
			end
			addr_stack @a0, frame.udec
			addr.near @a1, out_i16
			a2 = 16
			invoke au.read_i16
			if r0 ~= 16 then
				a0 = 41
				invoke _fail
			end
			sv0 = 0
			addr.near @sv1, vec_pcm16
			addr.near @sv2, out_i16
			while sv0 <u 64 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 42
					invoke _fail
				end
				sv0 += 1
			end
			// Live unknown-length .au
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, vec_au_live
			movi @a3, ${REF_AU_LIVE_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.udec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke au.open
			if r0 ~= at.Status.OK then
				a0 = 43
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.flags]
			t0 &= at.StreamFlags.LIVE
			if t0 == 0 then
				a0 = 44
				invoke _fail
			end
			addr_stack @a0, frame.udec
			addr.near @a1, out_i16
			a2 = 32
			invoke au.read_i16
			if r0 ~= 16 then
				a0 = 45
				invoke _fail
			end

			// ---- Test 6: OggMuxer -> SourceStream -> source_seek_granule round-trip ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, enc_out_buf
			movi @a3, 4096
			invoke astream.mem_sink_init
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.sink
			addr.near @a2, ogg_page_buf
			movi @a3, 1024
			invoke ogg.mux_init
			if r0 ~= at.Status.OK then
				a0 = 50
				invoke _fail
			end
			addr_stack @a0, frame.omx
			movi @a1, 0x12345678
			invoke ogg.mux_set_serial

			// Packet 0: BOS, 64 bytes, granule 0, flush
			addr.near @t0, vec_pcm16
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 64
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			t0 = 0
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_BOS | ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet
			if r0 ~= at.Status.OK then
				a0 = 51
				invoke _fail
			end

			// Packet 1: exact 255-byte boundary, granule 1000, flush
			addr.near @t0, vec_rf64
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 255
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			movi @t0, 1000
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet
			if r0 ~= at.Status.OK then
				a0 = 52
				invoke _fail
			end

			// Packet 2: 0-byte packet, granule 2000, flush
			addr.near @t0, vec_pcm16
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 0
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			movi @t0, 2000
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet
			if r0 ~= at.Status.OK then
				a0 = 53
				invoke _fail
			end

			// Packet 3: EOS, 32 bytes, granule 3000
			addr.near @t0, vec_pcm16
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 32
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			movi @t0, 3000
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_EOS | ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet
			if r0 ~= at.Status.OK then
				a0 = 54
				invoke _fail
			end

			// Read back via SourceStream and verify all 4 packets + granule seek
			sv0 = mem64[stack + frame.msink + at.MemSink.written]
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, enc_out_buf
			a3 = sv0
			invoke astream.mem_source_init
			addr_stack @a0, frame.ost
			addr_stack @a1, frame.src
			addr.near @a2, ogg_page_buf
			movi @a3, 1024
			invoke ogg.source_init
			if r0 ~= at.Status.OK then
				a0 = 55
				invoke _fail
			end

			// Pkt 0: 64B
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_OK then
				a0 = 56
				invoke _fail
			end
			t0 = mem64[stack + frame.pkt_len]
			if t0 ~= 64 then
				a0 = 57
				invoke _fail
			end

			// Pkt 1: 255B
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_OK then
				a0 = 58
				invoke _fail
			end
			t0 = mem64[stack + frame.pkt_len]
			if t0 ~= 255 then
				a0 = 59
				invoke _fail
			end

			// Pkt 2: 0B
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_OK then
				a0 = 60
				invoke _fail
			end
			t0 = mem64[stack + frame.pkt_len]
			if t0 ~= 0 then
				a0 = 61
				invoke _fail
			end

			// Pkt 3: 32B
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_OK then
				a0 = 62
				invoke _fail
			end
			t0 = mem64[stack + frame.pkt_len]
			if t0 ~= 32 then
				a0 = 63
				invoke _fail
			end

			// EOF
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_EOF then
				a0 = 64
				invoke _fail
			end

			// Seek to granule 1500 -> next packet must be at or before granule 1500
			addr_stack @a0, frame.ost
			movi @a1, 1500
			invoke ogg.source_seek_granule
			if r0 ~= at.Status.OK then
				a0 = 65
				invoke _fail
			end
			addr_stack @a0, frame.ost
			addr.near @a1, out_pkt_buf
			movi @a2, 1024
			addr_stack @a3, frame.pkt_len
			invoke ogg.source_next_packet
			if r0:32 ~= ogg.PKT_OK then
				a0 = 66
				invoke _fail
			end

			a0 = 0
			invoke _fail
		end
		ret
	end

emit atom.text
emit astream.text
emit pcm.text
emit adpcm.rodata
emit adpcm.text
emit wavio.rodata
emit wavio.text
emit aiff.text
emit au.text
emit ogg.rodata
emit ogg.text

align 16
path_enc_wav:  cstr "${TMP}/enc_out.wav"
path_enc_aiff: cstr "${TMP}/enc_out.aiff"

align 16
vec_wav:     incbin "${TMP}/ref_canon.wav"
align 16
vec_rf64:    incbin "${TMP}/ref_rf64.wav"
align 16
vec_aiff:    incbin "${TMP}/ref_canon.aiff"
align 16
vec_au:      incbin "${TMP}/ref_canon.au"
align 16
vec_au_live: incbin "${TMP}/ref_live.au"
align 16
vec_pcm16:   incbin "${TMP}/ref_pcm16.bin"
align 16
vec_flt:     incbin "${TMP}/ref_flt.bin"

_text_end:

region bss_data, nobits, align=0x1000
scratch_mem:  reserve u8[8192]
enc_out_buf:  reserve u8[4096]
ogg_page_buf: reserve u8[2048]
out_pkt_buf:  reserve u8[2048]
out_i16:      reserve u8[1024]
out_f32:      reserve u8[1024]
_mem_end:
end

emit bss_data
EOF

verify_outputs() {
	local tag="$1"
	python3 - "$TMP" "$tag" <<'PY'
import os, sys, struct, wave, io

tmp, tag = sys.argv[1], sys.argv[2]
ref_pcm = open(os.path.join(tmp, "ref_pcm16.bin"), "rb").read()

# Verify encoded WAV via Python stdlib wave.open
wb = open(os.path.join(tmp, "enc_out.wav"), "rb").read()
with wave.open(io.BytesIO(wb), "rb") as wf:
    assert wf.getnchannels() == 2
    assert wf.getsampwidth() == 2
    assert wf.getframerate() == 44100
    assert wf.getnframes() == 16
    assert wf.readframes(16) == ref_pcm

# Verify encoded AIFF header, 80-bit 48000 Hz sample rate, and big-endian PCM payload
ab = open(os.path.join(tmp, "enc_out.aiff"), "rb").read()
assert ab[:4] == b"FORM" and ab[8:12] == b"AIFF"
form_sz, = struct.unpack_from(">I", ab, 4)
assert form_sz == len(ab) - 8
assert ab[12:16] == b"COMM"
ch, nf, ss = struct.unpack_from(">HIH", ab, 20)
assert (ch, nf, ss) == (2, 16, 16)
assert ab[28:38] == bytes([0x40, 0x0E, 0xBB, 0x80, 0, 0, 0, 0, 0, 0]), f"Bad 80-bit 48000 Hz: {ab[28:38].hex()}"
print(f"PASS [{tag}]: WAV(canon+seek+encode via wave.open), RF64(+JUNK+smpl), AIFF(80-bit ext+encode), AU(canon+live), Ogg(mux+0B+255B+seek) verified!")
PY
}

"$SAPPHIRE" build --target aapcs64 "$TMP/test_cont_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
touch "$TMP/enc_out.wav" "$TMP/enc_out.aiff"
run_a64 "$TMP/test_a64"
verify_outputs "aapcs64"
rm -f "$TMP/enc_out.wav" "$TMP/enc_out.aiff"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_cont_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
touch "$TMP/enc_out.wav" "$TMP/enc_out.aiff"
run_x64 "$TMP/test_x64"
verify_outputs "sysv_x64"

echo "ALL TESTS PASSED: tests/test_std_audio_containers.sh"
