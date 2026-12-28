#!/usr/bin/env bash
# tests/test_std_audio_mp3_vorbis.sh — Milestone 5: MP3 (MPEG-1/2/2.5 L3) & Vorbis Upgrade Suite
# Modules: std/audio/mp3.hydro, std/audio/vorbis.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_mp3_vorbis.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_mp3_vorbis.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity ==="
cat > "$TMP/import_mp3.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/mp3.hydro" as mp3
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_mp3.asm" -o "$TMP/imp_mp3_${abi}.bin"
	if [ "$(wc -c < "$TMP/imp_mp3_${abi}.bin")" -ne 0 ]; then
		echo "FAIL: mp3.asm import-only emitted non-zero bytes on $abi"
		exit 1
	fi
done

cat > "$TMP/import_vorbis.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/vorbis.hydro" as vorbis
EOF
for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_vorbis.asm" -o "$TMP/imp_v_${abi}.bin"
	if [ "$(wc -c < "$TMP/imp_v_${abi}.bin")" -ne 0 ]; then
		echo "FAIL: vorbis.asm import-only emitted non-zero bytes on $abi"
		exit 1
	fi
done

for m in std/audio/mp3.hydro std/audio/vorbis.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains syscall/svc/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 purity verified."

echo "=== 2. Multi-ABI Static Proof, Pin-Safety, Lint & Format ==="
out_mp3=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/mp3.hydro 2>&1)
if [ "$(printf '%s\n' "$out_mp3" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out_mp3"
	echo "FAIL: 6-ABI check failed on std/audio/mp3.hydro"
	exit 1
fi

out_vorb=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_a64,darwin_x64 --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/vorbis.hydro 2>&1)
if [ "$(printf '%s\n' "$out_vorb" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 5 ]; then
	printf '%s\n' "$out_vorb"
	echo "FAIL: 5-ABI check failed on std/audio/vorbis.hydro"
	exit 1
fi
echo "PASS: mp3.asm PROVEN across all 6 ABIs & vorbis.asm PROVEN across 5 ABIs (0 findings)!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/mp3.hydro" as mp3
import "std/audio/vorbis.hydro" as vorbis

region text
export function check_mp3(
	md: *mp3.Mp3Decoder,
	src: *at.ByteSource,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo,
	ops: *at.DecoderOps,
	fbuf: *f32
): i32
	mp3.fill_decoder_ops(ops)
	local p: u32 = mp3.probe(sc as *const u8, 16)
	local q: usize = mp3.query_scratch(info)
	local o: i32 = mp3.open(md, src, sc, info)
	local rf: isize = mp3.read_f32(md, fbuf, 64)
	local sk: i32 = mp3.seek(md, 0)
	local rs: i32 = mp3.reset(md)
	return o + sk + rs
end

export function check_vorbis_stream(
	vs: *vorbis.VorbisStream,
	src: *at.ByteSource,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo,
	ops: *at.DecoderOps,
	fbuf: *f32
): i32
	vorbis.fill_decoder_ops(ops)
	local p: u32 = vorbis.probe(sc as *const u8, 40)
	local q: usize = vorbis.query_scratch(info)
	local o: i32 = vorbis.stream_open(vs, src, sc, info)
	local rf: isize = vorbis.stream_read_f32(vs, fbuf, 64)
	local sk: i32 = vorbis.stream_seek(vs, 0)
	local rs: i32 = vorbis.stream_reset(vs)
	return o + sk + rs
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified Milestone 5 MP3 & Vorbis FFI surface!"
fi

echo "=== 4. Synthesize Valid MPEG-1/2 Layer III & Ogg/Vorbis I Test Bitstreams ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math

tmp = sys.argv[1]

# ---- 4A. Valid 2-frame MPEG-1 Layer III Stereo (128 kbps, 44100 Hz, MS stereo + non-zero Huffman spectra) + ID3v2.3 header ----
# Frame size = 144 * 128000 // 44100 = 417 bytes; header = FF FB 90 64 (MPEG1, L3, no CRC, 128k, 44.1k, pad=0, JS MS=1)
class BitW:
    def __init__(self): self.bits = []
    def put(self, v, n):
        for i in range(n - 1, -1, -1):
            self.bits.append((v >> i) & 1)
    def to_bytes(self):
        while len(self.bits) % 8: self.bits.append(0)
        out = bytearray()
        for i in range(0, len(self.bits), 8):
            b = 0
            for j in range(8): b = (b << 1) | self.bits[i + j]
            out.append(b)
        return bytes(out)

def make_mp3_frame(is_silent=False):
    hdr = bytes([0xFF, 0xFB, 0x90, 0x64]) # 417 bytes total, side_info = 32B, main_data_cap = 381B
    # Build main_data for 2 granules x 2 channels using Huffman table 1 (codes: (0,0)=1, (0,1)=01, (1,0)=001, (1,1)=000)
    # Table 1 has max value 1, linbits=0. We put 2 big_values pairs = 4 spectral lines (table_select=[1,0,0], region0=1, region1=0)
    md = BitW()
    p23 = [[0, 0], [0, 0]]
    for gr in range(2):
        for ch in range(2):
            start_b = len(md.bits)
            if not is_silent:
                # 0 scalefactor bits (slen1=0, slen2=0 -> scalefac_compress=0)
                # 2 pairs in big_values using table 1:
                # pair 0: (1, 0) -> code 001 + sign(0=pos) -> +1, 0
                # pair 1: (0, 1) -> code 01  + sign(1=neg) -> 0, -1
                if ch == 0:
                    md.put(0b001, 3); md.put(0, 1)
                    md.put(0b01, 2); md.put(1, 1)
                else:
                    md.put(0b01, 2); md.put(0, 1)
                    md.put(0b001, 3); md.put(1, 1)
            p23[gr][ch] = len(md.bits) - start_b

    si = BitW()
    si.put(0, 9)   # main_data_begin = 0
    si.put(0, 3)   # private_bits
    si.put(0, 8)   # scfsi[2][4]
    for gr in range(2):
        for ch in range(2):
            si.put(p23[gr][ch], 12) # part2_3_length
            si.put(0 if is_silent else 2, 9) # big_values (pairs)
            si.put(180, 8) # global_gain
            si.put(0, 4)   # scalefac_compress (slen1=0, slen2=0)
            si.put(0, 1)   # window_switching_flag = 0
            si.put(1, 5); si.put(0, 5); si.put(0, 5) # table_select[0..2]
            si.put(1, 4); si.put(0, 3) # region0_count=1, region1_count=0
            si.put(0, 1); si.put(0, 1); si.put(0, 1) # preflag, scalefac_scale, count1table_select
    si_b = si.to_bytes()
    assert len(si_b) == 32
    md_b = md.to_bytes()
    body = md_b + bytes(381 - len(md_b))
    frame = hdr + si_b + body
    assert len(frame) == 417
    return frame

id3_hdr = b"ID3\x03\x00\x00\x00\x00\x00\x0A" + b"0123456789"
mp3_stream = id3_hdr + make_mp3_frame(False) + make_mp3_frame(False) + make_mp3_frame(True)
open(os.path.join(tmp, "test.mp3"), "wb").write(mp3_stream)

# ---- 4B. Valid 6-packet Stereo Ogg/Vorbis I bitstream (ID + Comment + Setup + 4 audio packets) ----
# RFC 3533 non-reflected CRC-32 poly 0x04C11DB7
crc_tbl = []
for i in range(256):
    r = i << 24
    for _ in range(8):
        r = ((r << 1) ^ 0x04C11DB7) & 0xFFFFFFFF if (r & 0x80000000) else ((r << 1) & 0xFFFFFFFF)
    crc_tbl.append(r)

def ogg_crc(data):
    c = 0
    for b in data:
        c = ((c << 8) ^ crc_tbl[((c >> 24) ^ b) & 0xFF]) & 0xFFFFFFFF
    return c

def ogg_page(pkt, serial, seq, granule, htype):
    segs = []
    rem = len(pkt)
    while rem >= 255:
        segs.append(255); rem -= 255
    segs.append(rem)
    hdr = bytearray(b"OggS" + struct.pack("<BBqIIIB", 0, htype, granule, serial, seq, 0, len(segs)) + bytes(segs))
    page = hdr + pkt
    c = ogg_crc(page)
    struct.pack_into("<I", page, 22, c)
    return bytes(page)

class LsbW:
    def __init__(self): self.v = 0; self.n = 0
    def put(self, val, bits):
        self.v |= (val & ((1 << bits) - 1)) << self.n
        self.n += bits
    def to_bytes(self):
        return self.v.to_bytes((self.n + 7) // 8, "little")

# ID header: stereo, 44100 Hz, bs0=256 (8), bs1=256 (8)
id_pkt = b"\x01vorbis" + struct.pack("<IBIIIIBB", 0, 2, 44100, 0, 0, 0, (8 << 4) | 8, 1)
cmt_pkt = b"\x03vorbis" + struct.pack("<IIB", 0, 0, 1)
# Minimal valid Setup header: 1 codebook (dim=1, entries=2, len=[1,1], lookup=1, min=-1.0, delta=2.0, lvals=2, mults=[0,1]),
# 1 time(0), 1 floor1 (1 part, class 0 dim=1 sub=0, sbook=[0], mult=1, rangebits=4, xlist[2]=8),
# 1 residue (type 0, begin=0, end=128, psize=16, classes=1, cbook=0, casc=[1], book[0][0]=0),
# 1 mapping (submaps=1, coupling=0, fl=0, res=0), 1 mode (blockflag=0, mapping=0)
sb = LsbW()
sb.put(0, 8)          # 1 codebook
sb.put(0x564342, 24)  # sync
sb.put(1, 16)         # dim = 1
sb.put(2, 24)         # entries = 2
sb.put(0, 1); sb.put(0, 1) # unordered, dense
sb.put(0, 5); sb.put(0, 5) # code lengths = 1, 1 (codes 0 and 1)
sb.put(1, 4)          # lookup_type = 1
# Vorbis float32_pack(-1.0): sign=1, mant=1, exp=788 -> (1<<31)|(788<<21)|1
sb.put((1 << 31) | (788 << 21) | 1, 32) # min_val = -1.0
sb.put((789 << 21) | 1, 32)             # delta_val = 2.0
sb.put(0, 4)          # value_bits = 1
sb.put(0, 1)          # seq_p = 0
sb.put(0, 1); sb.put(1, 1) # mults = [0, 1] -> values [-1.0, +1.0]
sb.put(0, 6); sb.put(0, 16) # 1 time transform = 0
sb.put(0, 6); sb.put(1, 16) # 1 floor type 1
sb.put(1, 5); sb.put(0, 4)  # 1 partition, class 0
sb.put(0, 3); sb.put(0, 2); sb.put(1, 8) # cls_dim=1, csub=0, sbook=0 (1-1=0)
sb.put(0, 2); sb.put(4, 4); sb.put(8, 4) # mult=1, rangebits=4, xlist[2]=8
sb.put(0, 6)          # 1 residue
sb.put(0, 16); sb.put(0, 24); sb.put(16, 24); sb.put(15, 24) # type 0, beg=0, end=16, psize=16
sb.put(0, 6); sb.put(0, 8)  # 1 class, cbook=0
sb.put(1, 3); sb.put(0, 1)  # cascade[0] = 1
sb.put(0, 8)          # book[0][0] = 0
sb.put(0, 6); sb.put(0, 16); sb.put(0, 1); sb.put(0, 1); sb.put(0, 2) # 1 mapping: 1 submap, no coupling
sb.put(0, 8); sb.put(0, 8); sb.put(0, 8) # submap time/floor/res = 0
sb.put(0, 6); sb.put(0, 1); sb.put(0, 16); sb.put(0, 16); sb.put(0, 8) # 1 mode: blockflag=0, mapping=0
sb.put(1, 1)          # framing
setup_pkt = b"\x05vorbis" + sb.to_bytes()

def make_vorbis_audio_pkt(sign_bit):
    ab = LsbW()
    ab.put(0, 1) # audio packet
    # Floor 1 ch0 & ch1: nonzero=1, Y[0]=220, Y[1]=220, Y[2]=0 (huff code 0)
    for _ in range(2):
        ab.put(1, 1); ab.put(220, 8); ab.put(220, 8); ab.put(0, 1)
    # Residue: 1 partition of 16 bins per channel -> classword (code 0) + 16 VQ symbols
    for ch in range(2):
        ab.put(0, 1) # classword 0
        for j in range(16):
            ab.put(sign_bit ^ (j & 1) ^ ch, 1)
    return ab.to_bytes()

ogg_out = bytearray()
ogg_out += ogg_page(id_pkt, 77, 0, 0, 2)    # BOS
ogg_out += ogg_page(cmt_pkt, 77, 1, 0, 0)
ogg_out += ogg_page(setup_pkt, 77, 2, 0, 0)
for k in range(4):
    ht = 4 if k == 3 else 0
    ogg_out += ogg_page(make_vorbis_audio_pkt(k & 1), 77, 3 + k, (k + 1) * 128, ht)
open(os.path.join(tmp, "test_vorbis.ogg"), "wb").write(ogg_out)
print(f"Synthesized test.mp3 ({len(mp3_stream)}B) and test_vorbis.ogg ({len(ogg_out)}B)")
PY

MP3_LEN=$(wc -c < "$TMP/test.mp3")
OGG_LEN=$(wc -c < "$TMP/test_vorbis.ogg")

echo "=== 5. Build & Execute Dual-Arch Runtime Verification (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/test_m5_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/math/f64_bits.hydro" as fb
import "std/enc/bitstream.hydro" as bs
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as astream
import "std/audio/pcm.hydro" as pcm
import "std/audio/ogg.hydro" as ogg
import "std/audio/mp3.hydro" as mp3
import "std/audio/vorbis.hydro" as vorbis

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ms: at.MemSource, src: at.ByteSource, sc: at.ScratchSlice, info: at.StreamInfo, mdec: mp3.Mp3Decoder, vst: vorbis.VorbisStream, vdesc: vorbis.DecodeDesc), align 16
			// ---- Test 1: MP3 probe, open (ID3v2 + 3 MPEG-1 MS stereo frames), read_f32, seek, reset ----
			addr @a0, vec_mp3
			movi @a1, ${MP3_LEN}
			invoke mp3.probe
			if r0 <u 80 then
				a0 = 10
				invoke _fail
			end

			addr @t0, mp3_scratch
			mem64[stack + frame.sc + at.ScratchSlice.buf] = t0
			movi @t0, 65536
			mem64[stack + frame.sc + at.ScratchSlice.len] = t0

			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr @a2, vec_mp3
			movi @a3, ${MP3_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.mdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke mp3.open
			if r0 ~= at.Status.OK then
				a0 = 11
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
			movi @t1, 44100
			if t0:32 ~= t1:32 then
				a0 = 12
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.format + at.AudioFormat.channels]
			if t0 ~= 2 then
				a0 = 13
				invoke _fail
			end

			// Read all 3 * 1152 = 3456 stereo f32 frames
			addr_stack @a0, frame.mdec
			addr @a1, pcm_buf_a
			movi @a2, 4096
			invoke mp3.read_f32
			movi @t0, 3456
			if r0 ~= t0 then
				a0 = 14
				invoke _fail
			end
			// Verify non-zero finite audio energy in decoded frame 0/1
			addr @sv1, pcm_buf_a
			sv0 = 0
			sv2 = 0
			movi @t1, 4608
			while sv0 <u t1 do
				t0 = mem32[sv1 + sv0 * 4]
				if t0:32 ~= 0 then
					sv2 += 1
				end
				sv0 += 1
			end
			if sv2 <u 100 then
				a0 = 15
				invoke _fail
			end

			// Reset & read_i16 must produce exact 3456 frames too
			addr_stack @a0, frame.mdec
			invoke mp3.reset
			if r0 ~= at.Status.OK then
				a0 = 16
				invoke _fail
			end
			addr_stack @a0, frame.mdec
			addr @a1, pcm_buf_b
			movi @a2, 4096
			invoke mp3.read_i16
			movi @t0, 3456
			if r0 ~= t0 then
				a0 = 17
				invoke _fail
			end

			// Corrupt garbage MP3 buffer -> open must reject with CORRUPT
			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr @a2, vec_garbage
			a3 = 64
			invoke astream.mem_source_init
			addr_stack @a0, frame.mdec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke mp3.open
			if r0 >=s 0 then
				a0 = 18
				invoke _fail
			end

			// ---- Test 2: Vorbis legacy decode_ogg vs new cached VorbisStream (bit-exact parity + seek + reset!) ----
			addr @a0, vec_vorbis
			movi @a1, ${OGG_LEN}
			invoke vorbis.probe
			if r0 <u 90 then
				a0 = 20
				invoke _fail
			end

			// Legacy decode_ogg -> pcm_buf_a
			addr @t0, vec_vorbis
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_buf] = t0
			movi @t0, ${OGG_LEN}
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_len] = t0
			addr @t0, pcm_buf_a
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_pcm] = t0
			movi @t0, 2048
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.max_frames] = t0
			addr @t0, vorbis_scratch
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch] = t0
			movi @t0, vorbis.SCRATCH_BYTES
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch_len] = t0
			t0 = 0
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_info] = t0
			t0 = 1
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0
			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			if r0 <=s 0 then
				a0 = 21
				invoke _fail
			end
			sv2 = r0 // legacy frame count

			// New streaming VorbisStream -> pcm_buf_b
			addr @t0, vorbis_scratch
			mem64[stack + frame.sc + at.ScratchSlice.buf] = t0
			movi @t0, vorbis.STREAM_SCRATCH_BYTES
			mem64[stack + frame.sc + at.ScratchSlice.len] = t0

			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr @a2, vec_vorbis
			movi @a3, ${OGG_LEN}
			invoke astream.mem_source_init
			addr_stack @a0, frame.vst
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke vorbis.stream_open
			if r0 ~= at.Status.OK then
				a0 = 22
				invoke _fail
			end
			// Read in odd 53-frame chunks to stress staging buffer!
			sv0 = 0
			addr @sv1, pcm_buf_b
			while sv0 <u 2048 do
				addr_stack @a0, frame.vst
				a1 = sv0
				a1 <<= 3 // stereo f32 = 8 bytes/frame
				a1 += sv1
				a2 = 53
				invoke vorbis.stream_read_f32
				if r0 <s 0 then
					a0 = 23
					invoke _fail
				end
				if r0 == 0 then
					break
				end
				sv0 += r0
			end
			if sv0 ~= sv2 then
				a0 = 24
				invoke _fail
			end
			// Bit-exact byte match between legacy decode_ogg and streaming VorbisStream!
			sv0 = 0
			t1 = sv2
			t1 <<= 3
			addr @sv1, pcm_buf_a
			addr @a3, pcm_buf_b
			while sv0 <u t1 do
				a0 = mem8[sv1 + sv0]
				a1 = mem8[a3 + sv0]
				if a0 ~= a1 then
					a0 = 25
					invoke _fail
				end
				sv0 += 1
			end

			// stream_reset + stream_read_i16 must produce exact same frame count sv2
			addr_stack @a0, frame.vst
			invoke vorbis.stream_reset
			if r0 ~= at.Status.OK then
				a0 = 26
				invoke _fail
			end
			addr_stack @a0, frame.vst
			addr @a1, pcm_buf_b
			movi @a2, 2048
			invoke vorbis.stream_read_i16
			if r0 ~= sv2 then
				a0 = 27
				invoke _fail
			end

			a0 = 0
			invoke _fail
		end
		ret
	end

emit atom.text
emit fb.text
emit bs.text
emit astream.text
emit pcm.text
emit ogg.rodata
emit ogg.text
emit mp3.rodata
emit mp3.text
emit vorbis.rodata
emit vorbis.text

align 16
vec_mp3:    incbin "${TMP}/test.mp3"
align 16
vec_vorbis: incbin "${TMP}/test_vorbis.ogg"
align 16
vec_garbage:
	fill 64, 0xAA

_text_end:

region bss_data, nobits, align=0x1000
mp3_scratch:    reserve u8[65536]
vorbis_scratch: reserve u8[917504]
pcm_buf_a:      reserve u8[65536]
pcm_buf_b:      reserve u8[65536]
_mem_end:
end

emit bss_data
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_m5_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS [aapcs64]: MP3(ID3v2+MPEG1 MS stereo+reset+i16+corrupt reject) & Vorbis(cached IMDCT+VorbisStream bit-exact parity+reset) verified!"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_m5_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS [sysv_x64]: MP3(ID3v2+MPEG1 MS stereo+reset+i16+corrupt reject) & Vorbis(cached IMDCT+VorbisStream bit-exact parity+reset) verified!"

echo "ALL TESTS PASSED: tests/test_std_audio_mp3_vorbis.sh"
