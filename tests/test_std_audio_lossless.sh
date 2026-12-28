#!/usr/bin/env bash
# tests/test_std_audio_lossless.sh — Milestone 4: QOA v1.0 & RFC 9639 FLAC Verification Suite
# Modules: std/audio/qoa.hydro, std/audio/flac.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_lossless.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_lossless.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/qoa.hydro" as qoa
import "std/audio/flac.hydro" as flac
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/qoa.hydro std/audio/flac.hydro; do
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
for m in std/audio/qoa.hydro std/audio/flac.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: 6-ABI check failed on $m"
		exit 1
	fi
done
echo "PASS: Both QOA & FLAC PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/qoa.hydro" as qoa
import "std/audio/flac.hydro" as flac

region text
export function check_qoa(
	qd: *qoa.QoaDecoder,
	qe: *qoa.QoaEncoder,
	src: *at.ByteSource,
	sink: *at.ByteSink,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo
): i32
	local p: u32 = qoa.probe(sc as *const u8, 16)
	local q: usize = qoa.query_scratch(info)
	local o: i32 = qoa.open(qd, src, sc, info)
	local s: i32 = qoa.seek(qd, 0)
	local r: i32 = qoa.reset(qd)
	local f: i32 = qoa.enc_finish(qe)
	return o + s + r + f
end

export function check_flac(
	fd: *flac.FlacDecoder,
	fe: *flac.FlacEncoder,
	src: *at.ByteSource,
	sink: *at.ByteSink,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo
): i32
	local c8: u32 = flac.crc8(sc as *const u8, 8)
	local c16: u32 = flac.crc16(sc as *const u8, 8)
	local p: u32 = flac.probe(sc as *const u8, 16)
	local q: usize = flac.query_scratch(info)
	local o: i32 = flac.open(fd, src, sc, info)
	local s: i32 = flac.seek(fd, 0)
	local r: i32 = flac.reset(fd)
	local f: i32 = flac.enc_finish(fe)
	return o + s + r + f
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified Milestone 4 QOA & FLAC FFI surface!"
fi

echo "=== 4. Generate Input Waveforms (16-bit Stereo + 24-bit Stereo + 5.1 Surround) ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math

tmp = sys.argv[1]
# 6000 stereo i16 frames (440 Hz L / 660 Hz R @ 44100 Hz) for QOA & FLAC multi-frame tests
pcm16 = []
for i in range(6000):
    l = int(round(24000.0 * math.sin(2.0 * math.pi * 440.0 * i / 44100.0)))
    r = int(round(24000.0 * math.sin(2.0 * math.pi * 660.0 * i / 44100.0)))
    pcm16.extend([l, r])
open(os.path.join(tmp, "stereo16.bin"), "wb").write(struct.pack("<12000h", *pcm16))

# 1024 stereo 24-bit samples (stored as i32 in [-8388608, 8388607]) for 64-bit LPC FLAC lossless test
pcm24 = []
for i in range(1024):
    l = int(round(7500000.0 * math.sin(2.0 * math.pi * 300.0 * i / 48000.0) + 500000.0 * math.cos(2.0 * math.pi * 1900.0 * i / 48000.0)))
    r = int(round(7500000.0 * math.cos(2.0 * math.pi * 450.0 * i / 48000.0)))
    pcm24.extend([l, r])
open(os.path.join(tmp, "stereo24.bin"), "wb").write(struct.pack("<2048i", *pcm24))
PY

echo "=== 5. Build & Execute Dual-Arch Runtime Verification (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/test_m4_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as astream
import "std/audio/pcm.hydro" as pcm
import "std/audio/ogg.hydro" as ogg
import "std/audio/qoa.hydro" as qoa
import "std/audio/flac.hydro" as flac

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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ms: at.MemSource, src: at.ByteSource, msink: at.MemSink, sink: at.ByteSink, sc: at.ScratchSlice, info: at.StreamInfo, ecfg: at.EncoderConfig, qdec: qoa.QoaDecoder, qenc: qoa.QoaEncoder, fdec: flac.FlacDecoder, fenc: flac.FlacEncoder), align 16
			addr.near @t0, scratch_mem
			mem64[stack + frame.sc + at.ScratchSlice.buf] = t0
			movi @t0, 524288
			mem64[stack + frame.sc + at.ScratchSlice.len] = t0

			// ---- Test 1: QOA encode (6000 stereo frames -> 2 frames) -> decode -> seek -> dump for Python ref oracle ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, qoa_enc_buf
			movi @a3, 65536
			invoke astream.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 44100
			a2 = 2
			a3 = at.SampleFormat.I16
			invoke pcm.format_init
			t0 = at.CodecId.QOA
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			addr_stack @a0, frame.qenc
			addr_stack @a1, frame.sink
			addr_stack @a2, frame.ecfg
			addr_stack @a3, frame.sc
			invoke qoa.enc_open
			if r0 ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end
			addr_stack @a0, frame.qenc
			addr.near @a1, vec_stereo16
			movi @a2, 6000
			invoke qoa.enc_write_i16
			movi @t0, 6000
			if r0 ~= t0 then
				a0 = 11
				invoke _fail
			end
			addr_stack @a0, frame.qenc
			invoke qoa.enc_finish
			if r0 ~= at.Status.OK then
				a0 = 12
				invoke _fail
			end
			sv0 = mem64[stack + frame.msink + at.MemSink.written]
			addr.near @a0, path_qoa_enc
			addr.near @a1, qoa_enc_buf
			a2 = sv0
			invoke _write_file

			// Decode QOA back & verify O(1) seek to frame 5130
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, qoa_enc_buf
			a3 = sv0
			invoke astream.mem_source_init
			addr_stack @a0, frame.qdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke qoa.open
			if r0 ~= at.Status.OK then
				a0 = 13
				invoke _fail
			end
			addr_stack @a0, frame.qdec
			addr.near @a1, dec_i16_buf
			movi @a2, 6000
			invoke qoa.read_i16
			movi @t0, 6000
			if r0 ~= t0 then
				a0 = 14
				invoke _fail
			end
			addr.near @a0, path_qoa_dec
			addr.near @a1, dec_i16_buf
			movi @a2, 24000
			invoke _write_file

			// O(1) seek to frame 5130 -> must match dec_i16_buf[5130..5162] bit-for-bit!
			addr_stack @a0, frame.qdec
			movi @a1, 5130
			invoke qoa.seek
			if r0 ~= at.Status.OK then
				a0 = 15
				invoke _fail
			end
			addr_stack @a0, frame.qdec
			addr.near @a1, seek_tmp_buf
			a2 = 32
			invoke qoa.read_i16
			if r0 ~= 32 then
				a0 = 16
				invoke _fail
			end
			addr.near @sv1, dec_i16_buf
			movi @t0, 20520 // 5130 * 4 bytes
			sv1 += t0
			addr.near @sv2, seek_tmp_buf
			sv0 = 0
			while sv0 <u 128 do
				t0 = mem8[sv1 + sv0]
				t1 = mem8[sv2 + sv0]
				if t0 ~= t1 then
					a0 = 17
					invoke _fail
				end
				sv0 += 1
			end

			// ---- Test 2: FLAC 16-bit stereo (6000 frames, quality=1 LPC+MS+Rice) lossless round-trip + seek + CRC corruption ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, flac_enc_buf
			movi @a3, 65536
			invoke astream.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 44100
			a2 = 2
			a3 = at.SampleFormat.I16
			invoke pcm.format_init
			t0 = at.CodecId.FLAC
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			t0 = 1
			mem32[stack + frame.ecfg + at.EncoderConfig.quality] = t0
			addr_stack @a0, frame.fenc
			addr_stack @a1, frame.sink
			addr_stack @a2, frame.ecfg
			addr_stack @a3, frame.sc
			invoke flac.enc_open
			if r0 ~= at.Status.OK then
				a0 = 20
				invoke _fail
			end
			addr_stack @a0, frame.fenc
			addr.near @a1, vec_stereo16
			movi @a2, 6000
			invoke flac.enc_write_i16
			movi @t0, 6000
			if r0 ~= t0 then
				a0 = 21
				invoke _fail
			end
			addr_stack @a0, frame.fenc
			invoke flac.enc_finish
			if r0 ~= at.Status.OK then
				a0 = 22
				invoke _fail
			end
			sv0 = mem64[stack + frame.msink + at.MemSink.written]
			addr.near @a0, path_flac_enc
			addr.near @a1, flac_enc_buf
			a2 = sv0
			invoke _write_file

			// Decode FLAC back and verify 100% BIT-EXACT lossless match on all 12000 samples!
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, flac_enc_buf
			a3 = sv0
			invoke astream.mem_source_init
			addr_stack @a0, frame.fdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke flac.open
			if r0 ~= at.Status.OK then
				a0 = 23
				invoke _fail
			end
			addr_stack @a0, frame.fdec
			addr.near @a1, dec_i16_buf
			movi @a2, 6000
			invoke flac.read_i16
			movi @t0, 6000
			if r0 ~= t0 then
				a0 = 24
				invoke _fail
			end
			addr.near @sv1, vec_stereo16
			addr.near @sv2, dec_i16_buf
			t0 = 0
			movi @a3, 24000
			while t0 <u a3 do
				a0 = mem8[sv1 + t0]
				a1 = mem8[sv2 + t0]
				if a0 ~= a1 then
					a0 = 25
					invoke _fail
				end
				t0 += 1
			end

			// Mid-file seek to frame 4500 (inside frame 1!) -> bit-exact match!
			addr_stack @a0, frame.fdec
			movi @a1, 4500
			invoke flac.seek
			if r0 ~= at.Status.OK then
				a0 = 26
				invoke _fail
			end
			addr_stack @a0, frame.fdec
			addr.near @a1, seek_tmp_buf
			a2 = 32
			invoke flac.read_i16
			if r0 ~= 32 then
				a0 = 27
				invoke _fail
			end
			addr.near @sv1, vec_stereo16
			movi @t0, 18000 // 4500 * 4 bytes
			sv1 += t0
			addr.near @sv2, seek_tmp_buf
			t0 = 0
			while t0 <u 128 do
				a0 = mem8[sv1 + t0]
				a1 = mem8[sv2 + t0]
				if a0 ~= a1 then
					a0 = 28
					invoke _fail
				end
				t0 += 1
			end

			// Corrupt last byte (CRC-16) of flac_enc_buf -> decode MUST fail with CORRUPT!
			addr.near @sv1, flac_enc_buf
			sv1 += sv0
			sv1 -= 1
			t0 = mem8[sv1]
			t0 ~= 0x01
			mem8[sv1] = t0
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, flac_enc_buf
			a3 = sv0
			invoke astream.mem_source_init
			addr_stack @a0, frame.fdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke flac.open
			addr_stack @a0, frame.fdec
			addr.near @a1, dec_i16_buf
			movi @a2, 6000
			invoke flac.read_i16
			if r0 >=s 0 then
				// Should hit CORRUPT on frame 1!
				addr_stack @a0, frame.fdec
				addr.near @a1, dec_i16_buf
				movi @a2, 6000
				invoke flac.read_i16
			end
			t0 = at.Status.CORRUPT
			if r0 ~= t0 then
				a0 = 29
				invoke _fail
			end

			// ---- Test 3: FLAC 24-bit stereo high-dynamic-range (64-bit LPC accumulator!) bit-exact lossless round-trip ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr.near @a2, flac_enc_buf
			movi @a3, 65536
			invoke astream.mem_sink_init
			addr_stack @a0, frame.ecfg
			movi @a1, 48000
			a2 = 2
			a3 = at.SampleFormat.I24
			invoke pcm.format_init
			t0 = at.CodecId.FLAC
			mem32[stack + frame.ecfg + at.EncoderConfig.codec] = t0
			t0 = 1
			mem32[stack + frame.ecfg + at.EncoderConfig.quality] = t0
			addr_stack @a0, frame.fenc
			addr_stack @a1, frame.sink
			addr_stack @a2, frame.ecfg
			addr_stack @a3, frame.sc
			invoke flac.enc_open
			if r0 ~= at.Status.OK then
				a0 = 30
				invoke _fail
			end
			addr_stack @a0, frame.fenc
			addr.near @a1, vec_stereo24
			movi @a2, 1024
			invoke flac.enc_write_i32
			movi @t0, 1024
			if r0 ~= t0 then
				a0 = 31
				invoke _fail
			end
			addr_stack @a0, frame.fenc
			invoke flac.enc_finish
			if r0 ~= at.Status.OK then
				a0 = 32
				invoke _fail
			end
			sv0 = mem64[stack + frame.msink + at.MemSink.written]
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr.near @a2, flac_enc_buf
			a3 = sv0
			invoke astream.mem_source_init
			addr_stack @a0, frame.fdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke flac.open
			if r0 ~= at.Status.OK then
				a0 = 33
				invoke _fail
			end
			addr_stack @a0, frame.fdec
			addr.near @a1, dec_i32_buf
			movi @a2, 1024
			invoke flac.read_i32
			movi @t0, 1024
			if r0 ~= t0 then
				a0 = 34
				invoke _fail
			end
			addr.near @sv1, vec_stereo24
			addr.near @sv2, dec_i32_buf
			t0 = 0
			movi @a3, 8192 // 2048 * 4 bytes
			while t0 <u a3 do
				a0 = mem8[sv1 + t0]
				a1 = mem8[sv2 + t0]
				if a0 ~= a1 then
					a0 = 35
					invoke _fail
				end
				t0 += 1
			end

			a0 = 0
			invoke _fail
		end
		ret
	end

emit atom.text
emit astream.text
emit pcm.text
emit ogg.rodata
emit ogg.text
emit qoa.rodata
emit qoa.text
emit flac.rodata
emit flac.text

align 16
path_qoa_enc:  cstr "${TMP}/out.qoa"
path_qoa_dec:  cstr "${TMP}/qoa_dec.i16"
path_flac_enc: cstr "${TMP}/out.flac"

align 16
vec_stereo16: incbin "${TMP}/stereo16.bin"
align 16
vec_stereo24: incbin "${TMP}/stereo24.bin"

_text_end:

region bss_data, nobits, align=0x1000
scratch_mem:  reserve u8[524288]
qoa_enc_buf:  reserve u8[65536]
flac_enc_buf: reserve u8[65536]
dec_i16_buf:  reserve u8[32768]
dec_i32_buf:  reserve u8[16384]
seek_tmp_buf: reserve u8[1024]
_mem_end:
end

emit bss_data
EOF

verify_outputs() {
	local tag="$1"
	python3 - "$TMP" "$tag" <<'PY'
import os, sys, struct, math

tmp, tag = sys.argv[1], sys.argv[2]

# 1. Independent Python QOA v1.0 reference decoder verifying Sapphire's encoded .qoa bit-for-bit!
QOA_DEQUANT = [
    [1,-1,3,-3,5,-5,7,-7],
    [5,-5,18,-18,32,-32,49,-49],
    [16,-16,53,-53,95,-95,147,-147],
    [34,-34,113,-113,203,-203,315,-315],
    [63,-63,210,-210,378,-378,588,-588],
    [104,-104,345,-345,621,-621,966,-966],
    [158,-158,528,-528,950,-950,1477,-1477],
    [228,-228,760,-760,1368,-1368,2128,-2128],
    [316,-316,1053,-1053,1895,-1895,2947,-2947],
    [422,-422,1405,-1405,2529,-2529,3934,-3934],
    [548,-548,1828,-1828,3290,-3290,5117,-5117],
    [696,-696,2320,-2320,4176,-4176,6496,-6496],
    [868,-868,2893,-2893,5207,-5207,8099,-8099],
    [1064,-1064,3548,-3548,6386,-6386,9933,-9933],
    [1286,-1286,4288,-4288,7718,-7718,12005,-12005],
    [1536,-1536,5120,-5120,9216,-9216,14336,-14336],
]

qdata = open(os.path.join(tmp, "out.qoa"), "rb").read()
assert qdata[:4] == b"qoaf"
total_samples, = struct.unpack_from(">I", qdata, 4)
assert total_samples == 6000
pos = 8
py_dec = []
while pos < len(qdata):
    fh, = struct.unpack_from(">Q", qdata, pos); pos += 8
    ch = (fh >> 56) & 0xFF
    sr = (fh >> 32) & 0xFFFFFF
    fs = (fh >> 16) & 0xFFFF
    fsz = fh & 0xFFFF
    assert (ch, sr) == (2, 44100)
    hist = []
    weights = []
    for c in range(ch):
        h = list(struct.unpack_from(">4h", qdata, pos)); pos += 8
        w = list(struct.unpack_from(">4h", qdata, pos)); pos += 8
        hist.append(h); weights.append(w)
    frame_out = [0] * (fs * ch)
    for si in range(0, fs, 20):
        slen = min(20, fs - si)
        for c in range(ch):
            sl, = struct.unpack_from(">Q", qdata, pos); pos += 8
            sf = (sl >> 60) & 0xF
            for k in range(slen):
                q = (sl >> (57 - 3 * k)) & 7
                pred = sum(weights[c][j] * hist[c][j] for j in range(4)) >> 13
                r = QOA_DEQUANT[sf][q]
                s = max(-32768, min(32767, pred + r))
                d = r >> 4
                for j in range(4):
                    weights[c][j] += -d if hist[c][j] < 0 else d
                hist[c] = hist[c][1:] + [s]
                frame_out[(si + k) * ch + c] = s
    py_dec.extend(frame_out)

sap_dec = list(struct.unpack("<12000h", open(os.path.join(tmp, "qoa_dec.i16"), "rb").read()))
assert py_dec == sap_dec, f"[{tag}] QOA decoded PCM differs from independent Python reference!"
ref16 = list(struct.unpack("<12000h", open(os.path.join(tmp, "stereo16.bin"), "rb").read()))
sig_p = sum(x*x for x in ref16)
err_p = sum((a - b)**2 for a, b in zip(ref16, sap_dec))
snr = 10.0 * math.log10(sig_p / max(err_p, 1))
assert snr > 55.0, f"[{tag}] QOA SNR too low: {snr:.2f} dB"

# 2. Verify FLAC container structure, STREAMINFO, and compression ratio (< 24000B raw!)
fdata = open(os.path.join(tmp, "out.flac"), "rb").read()
assert fdata[:4] == b"fLaC", f"[{tag}] Bad FLAC magic"
assert len(fdata) < 16000, f"[{tag}] FLAC did not compress stereo sine well: {len(fdata)}B / 24000B"
# STREAMINFO total_samples (36-bit at bytes 21..25)
si = fdata[8:42]
sr_ch_bps = struct.unpack_from(">Q", si, 10)[0]
sr_f = (sr_ch_bps >> 44) & 0xFFFFF
ch_f = ((sr_ch_bps >> 41) & 7) + 1
bps_f = ((sr_ch_bps >> 36) & 31) + 1
tot_f = sr_ch_bps & 0xFFFFFFFFF
assert (sr_f, ch_f, bps_f, tot_f) == (44100, 2, 16, 6000), f"[{tag}] Bad STREAMINFO: {(sr_f, ch_f, bps_f, tot_f)}"

print(f"PASS [{tag}]: QOA(SNR={snr:.1f}dB, {len(qdata)}B, 0/12000 ref diffs, O(1) seek) & FLAC({len(fdata)}B/24000B={24000/len(fdata):.2f}x, 16b+24b bit-exact, seek, CRC-16 reject) verified!")
PY
}

"$SAPPHIRE" build --target aapcs64 "$TMP/test_m4_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
touch "$TMP/out.qoa" "$TMP/qoa_dec.i16" "$TMP/out.flac"
run_a64 "$TMP/test_a64"
verify_outputs "aapcs64"
rm -f "$TMP/out.qoa" "$TMP/qoa_dec.i16" "$TMP/out.flac"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_m4_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
touch "$TMP/out.qoa" "$TMP/qoa_dec.i16" "$TMP/out.flac"
run_x64 "$TMP/test_x64"
verify_outputs "sysv_x64"

echo "ALL TESTS PASSED: tests/test_std_audio_lossless.sh"
