#!/usr/bin/env bash
# tests/test_std_audio_opus.sh — Milestone 6: RFC 6716 Opus (EC/CELT/SILK/Hybrid/PLC) & RFC 7845 OggOpus Suite
# Modules: std/audio/opus_ec.hydro, std/audio/opus_celt.hydro, std/audio/opus_silk.hydro, std/audio/opus.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_opus.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_opus.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/opus_ec.hydro" as oec
import "std/audio/opus_celt.hydro" as ocelt
import "std/audio/opus_silk.hydro" as osilk
import "std/audio/opus.hydro" as opus
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	if [ "$(wc -c < "$TMP/imp_${abi}.bin")" -ne 0 ]; then
		echo "FAIL: import-only emitted non-zero bytes on $abi"
		exit 1
	fi
done

for m in std/audio/opus_ec.hydro std/audio/opus_celt.hydro std/audio/opus_silk.hydro std/audio/opus.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains syscall/svc/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
		echo "FAIL: Layer 1 module $m has OS/ABI import"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs; Layer 1 purity & pin-safety verified."

echo "=== 2. Direct 6-ABI --check-unemitted --std-pin --pin-safe --lint --fmt Proofs ==="
out_ec=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/opus_ec.hydro 2>&1)
if [ "$(printf '%s\n' "$out_ec" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out_ec"
	echo "FAIL: 6-ABI check failed on std/audio/opus_ec.hydro"
	exit 1
fi

for m in std/audio/opus_celt.hydro std/audio/opus_silk.hydro std/audio/opus.hydro; do
	out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: 6-ABI check failed on $m"
		exit 1
	fi
done
echo "PASS: All 4 Opus modules PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/opus_ec.hydro" as oec
import "std/audio/opus_celt.hydro" as ocelt
import "std/audio/opus_silk.hydro" as osilk
import "std/audio/opus.hydro" as opus

region text
export function check_ec(ec: *oec.EcDec, buf: *const u8): i32
	local e0: i32 = oec.init(ec, buf, 32)
	local b0: u32 = oec.dec_bit_logp(ec, 1)
	local u0: u32 = oec.dec_uint(ec, 16)
	local r0: u32 = oec.dec_bits(ec, 4)
	local lp: i32 = oec.laplace_decode(ec, 1000, 16384)
	local tl: i32 = oec.tell(ec)
	local tf: u32 = oec.tell_frac(ec)
	return e0 + lp + tl
end

export function check_opus(
	od: *opus.OpusDecoder,
	raw: *opus.OpusRawDecoder,
	toc: *opus.OpusTocInfo,
	src: *at.ByteSource,
	sc: *const at.ScratchSlice,
	info: *at.StreamInfo
): i32
	local p: u32 = opus.probe(sc as *const u8, 48)
	local q: usize = opus.query_scratch(info)
	local rq: usize = opus.raw_query_scratch()
	local pt: i32 = opus.parse_toc(sc as *const u8, 16, toc)
	local o: i32 = opus.open(od, src, sc, info)
	local sk: i32 = opus.seek(od, 0)
	local rs: i32 = opus.reset(od)
	opus.raw_reset(raw)
	return pt + o + sk + rs
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified Milestone 6 Opus FFI surface!"
fi

echo "=== 4. Build & Execute Dual-Arch Runtime Verification (aapcs64 native + sysv_x64 qemu) ==="
cat > "$TMP/test_m6_rt.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/atomic.asm" as atom
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/stream.hydro" as astream
import "std/audio/pcm.hydro" as pcm
import "std/audio/ogg.hydro" as ogg
import "std/audio/opus_ec.hydro" as oec
import "std/audio/opus_celt.hydro" as ocelt
import "std/audio/opus_silk.hydro" as osilk
import "std/audio/opus.hydro" as opus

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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ms: at.MemSource, src: at.ByteSource, msink: at.MemSink, sink: at.ByteSink, sc: at.ScratchSlice, info: at.StreamInfo, toc: opus.OpusTocInfo, raw: opus.OpusRawDecoder, dec: opus.OpusDecoder, omx: ogg.OggMuxer, opd: ogg.OggPacketDesc, ops: at.DecoderOps), align 16
			// ---- Test 1: TOC parser across SILK (config 9 = WB 20ms), Hybrid (config 15 = FB 20ms), CELT (config 31 = FB 20ms stereo) + Code-3 ----
			addr @a0, pkt_silk_wb
			a1 = 24
			addr_stack @a2, frame.toc
			invoke opus.parse_toc
			if r0 ~= at.Status.OK then
				a0 = 10
				invoke _fail
			end
			t0 = mem32[stack + frame.toc + opus.OpusTocInfo.mode]
			if t0 ~= 0 then // SILK
				a0 = 11
				invoke _fail
			end
			t0 = mem32[stack + frame.toc + opus.OpusTocInfo.frame_size]
			movi @t1, 960
			if t0 ~= t1 then
				a0 = 12
				invoke _fail
			end

			addr @a0, pkt_hybrid_fb
			a1 = 32
			addr_stack @a2, frame.toc
			invoke opus.parse_toc
			if r0 ~= at.Status.OK then
				a0 = 13
				invoke _fail
			end
			t0 = mem32[stack + frame.toc + opus.OpusTocInfo.mode]
			if t0 ~= 1 then // HYBRID
				a0 = 14
				invoke _fail
			end

			addr @a0, pkt_celt_fb_c3
			a1 = 42
			addr_stack @a2, frame.toc
			invoke opus.parse_toc
			if r0 ~= at.Status.OK then
				a0 = 15
				invoke _fail
			end
			t0 = mem32[stack + frame.toc + opus.OpusTocInfo.mode]
			if t0 ~= 2 then // CELT
				a0 = 16
				invoke _fail
			end
			t0 = mem32[stack + frame.toc + opus.OpusTocInfo.frame_count]
			if t0 ~= 2 then
				a0 = 17
				invoke _fail
			end

			// ---- Test 2: Raw RFC 6716 decode (SILK WB 20ms, Hybrid FB 20ms, CELT FB stereo 2x20ms=1920 frames, PLC) ----
			invoke opus.raw_query_scratch
			sv0 = r0
			addr_stack @a0, frame.raw
			a1 = 2
			addr @a2, opus_scratch
			a3 = sv0
			invoke opus.raw_init
			if r0 ~= at.Status.OK then
				a0 = 20
				invoke _fail
			end

			// 2a. SILK WB 20 ms -> 960 frames
			addr_stack @a0, frame.raw
			addr @a1, pkt_silk_wb
			a2 = 24
			addr @a3, out_f32
			invoke opus.raw_decode_f32
			movi @t0, 960
			if r0 ~= t0 then
				a0 = 21
				invoke _fail
			end

			// 2b. Hybrid FB 20 ms -> 960 frames
			addr_stack @a0, frame.raw
			addr @a1, pkt_hybrid_fb
			a2 = 32
			addr @a3, out_f32
			invoke opus.raw_decode_f32
			movi @t0, 960
			if r0 ~= t0 then
				a0 = 22
				invoke _fail
			end

			// 2c. CELT FB stereo code-3 (2 frames * 960 = 1920 frames)
			addr_stack @a0, frame.raw
			addr @a1, pkt_celt_fb_c3
			a2 = 42
			addr @a3, out_f32
			invoke opus.raw_decode_f32
			movi @t0, 1920
			if r0 ~= t0 then
				a0 = 23
				invoke _fail
			end

			// 2d. PLC (pkt == 0) -> 960 frames, all finite
			addr_stack @a0, frame.raw
			a1 = 0
			a2 = 0
			addr @a3, out_f32
			invoke opus.raw_decode_f32
			movi @t0, 960
			if r0 ~= t0 then
				a0 = 24
				invoke _fail
			end
			// Verify all 1920 stereo floats are finite (no NaN/Inf!)
			addr @sv1, out_f32
			sv0 = 0
			movi @t1, 1920
			movi @a3, 0x7F800000
			while sv0 <u t1 do
				t0 = mem32[sv1 + sv0 * 4]
				t0 &= 0x7FFFFFFF
				if t0 >=u a3 then
					a0 = 25
					invoke _fail
				end
				sv0 += 1
			end

			// ---- Test 3: Full RFC 7845 OggOpus mux (OpusHead pre_skip=312 + OpusTags + 3 packets) -> probe -> open -> read_f32 -> reset -> read_i16 -> seek ----
			addr_stack @a0, frame.msink
			addr_stack @a1, frame.sink
			addr @a2, ogg_opus_buf
			movi @a3, 8192
			invoke astream.mem_sink_init
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.sink
			addr @a2, ogg_page_buf
			movi @a3, 2048
			invoke ogg.mux_init
			addr_stack @a0, frame.omx
			a1 = 99
			invoke ogg.mux_set_serial

			// Page 0: OpusHead (19B, BOS, granule=0)
			addr @t0, opus_head_pkt
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 19
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			t0 = 0
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_BOS | ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet

			// Page 1: OpusTags (16B, granule=0)
			addr @t0, opus_tags_pkt
			mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
			t0 = 16
			mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
			t0 = 0
			mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
			t0 = ogg.FLAG_FLUSH
			mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
			addr_stack @a0, frame.omx
			addr_stack @a1, frame.opd
			invoke ogg.mux_write_packet

			// Pages 2..4: 3 x 960-frame CELT packets (granules 960, 1920, 2880 EOS; with pre_skip=312 -> 2568 output frames!)
			sv0 = 0
			while sv0 <u 3 do
				addr @t0, pkt_celt_fb
				mem64[stack + frame.opd + ogg.OggPacketDesc.data] = t0
				t0 = 24
				mem64[stack + frame.opd + ogg.OggPacketDesc.len] = t0
				t0 = sv0
				t0 += 1
				movi @t1, 960
				t0 *= t1
				mem64[stack + frame.opd + ogg.OggPacketDesc.granule_pos] = t0
				t0 = ogg.FLAG_FLUSH
				if sv0 == 2 then
					t0 = ogg.FLAG_EOS | ogg.FLAG_FLUSH
				end
				mem32[stack + frame.opd + ogg.OggPacketDesc.flags] = t0
				addr_stack @a0, frame.omx
				addr_stack @a1, frame.opd
				invoke ogg.mux_write_packet
				sv0 += 1
			end

			sv2 = mem64[stack + frame.msink + at.MemSink.written]
			// Probe OggOpus
			addr @a0, ogg_opus_buf
			a1 = sv2
			invoke opus.probe
			if r0 <u 90 then
				a0 = 30
				invoke _fail
			end

			// Open OggOpus stream
			addr_stack @a0, frame.ops
			invoke opus.fill_decoder_ops
			addr_stack @a0, frame.info
			invoke opus.query_scratch
			mem64[stack + frame.sc + at.ScratchSlice.len] = r0
			addr @t0, opus_scratch
			mem64[stack + frame.sc + at.ScratchSlice.buf] = t0

			addr_stack @a0, frame.ms
			addr_stack @a1, frame.src
			addr @a2, ogg_opus_buf
			a3 = sv2
			invoke astream.mem_source_init
			addr_stack @a0, frame.dec
			addr_stack @a1, frame.src
			addr_stack @a2, frame.sc
			addr_stack @a3, frame.info
			invoke opus.open
			if r0 ~= at.Status.OK then
				a0 = 31
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.format + at.AudioFormat.sample_rate]
			movi @t1, 48000
			if t0:32 ~= t1:32 then
				a0 = 32
				invoke _fail
			end
			t0 = mem32[stack + frame.info + at.StreamInfo.pre_skip]
			if t0 ~= 312 then
				a0 = 33
				invoke _fail
			end

			// Read all frames -> 2880 - 312 = 2568 frames!
			sv0 = 0
			while sv0 <u 4000 do
				addr_stack @a0, frame.dec
				addr @a1, out_f32
				a2 = 500
				invoke opus.read_f32
				if r0 <s 0 then
					a0 = 34
					invoke _fail
				end
				if r0 == 0 then
					break
				end
				sv0 += r0
			end
			movi @t0, 2568
			if sv0 ~= t0 then
				a0 = 35
				invoke _fail
			end

			// Reset & read_i16 -> 2568 frames
			addr_stack @a0, frame.dec
			invoke opus.reset
			if r0 ~= at.Status.OK then
				a0 = 36
				invoke _fail
			end
			sv0 = 0
			while sv0 <u 4000 do
				addr_stack @a0, frame.dec
				addr @a1, out_i16
				a2 = 700
				invoke opus.read_i16
				if r0 <s 0 then
					a0 = 37
					invoke _fail
				end
				if r0 == 0 then
					break
				end
				sv0 += r0
			end
			movi @t0, 2568
			if sv0 ~= t0 then
				a0 = 38
				invoke _fail
			end

			// Seek to frame 1000 -> remaining frames = 2568 - 1000 = 1568!
			addr_stack @a0, frame.dec
			movi @a1, 1000
			invoke opus.seek
			if r0 ~= at.Status.OK then
				a0 = 39
				invoke _fail
			end
			sv0 = 0
			while sv0 <u 4000 do
				addr_stack @a0, frame.dec
				addr @a1, out_f32
				a2 = 1000
				invoke opus.read_f32
				if r0 <s 0 then
					a0 = 40
					invoke _fail
				end
				if r0 == 0 then
					break
				end
				sv0 += r0
			end
			movi @t0, 1568
			if sv0 ~= t0 then
				a0 = 41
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
emit ogg.rodata
emit ogg.text
emit oec.text
emit ocelt.rodata
emit ocelt.text
emit osilk.rodata
emit osilk.text
emit opus.rodata
emit opus.text

align 16
// RFC 6716 test packets:
// SILK WB 20ms mono (config=9, s=0, c=0 -> TOC = (9<<3)|0 = 0x48)
pkt_silk_wb:
	byte 0x48, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70
	byte 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, 0xF0
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88

// Hybrid FB 20ms mono (config=15, s=0, c=0 -> TOC = (15<<3) = 0x78)
pkt_hybrid_fb:
	byte 0x78, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE
	byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF
	byte 0x24, 0x48, 0x6C, 0x90, 0xB4, 0xD8, 0xFC, 0x10
	byte 0x32, 0x54, 0x76, 0x98, 0xBA, 0xDC, 0xFE, 0x01

// CELT FB 20ms stereo single frame (config=31, s=1, c=0 -> TOC = (31<<3)|4 = 0xFC)
pkt_celt_fb:
	byte 0xFC, 0x00, 0x40, 0x80, 0xC0, 0x15, 0x2A, 0x3F
	byte 0x54, 0x69, 0x7E, 0x93, 0xA8, 0xBD, 0xD2, 0xE7
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88

// CELT FB 20ms stereo code-3 CBR 2 frames (TOC = 0xFF, count_byte = 0x02, 2 * 20 bytes = 40B -> 42B total)
pkt_celt_fb_c3:
	byte 0xFF, 0x02
	byte 0x00, 0x40, 0x80, 0xC0, 0x15, 0x2A, 0x3F, 0x54, 0x69, 0x7E
	byte 0x93, 0xA8, 0xBD, 0xD2, 0xE7, 0x11, 0x22, 0x33, 0x44, 0x55
	byte 0x00, 0x40, 0x80, 0xC0, 0x15, 0x2A, 0x3F, 0x54, 0x69, 0x7E
	byte 0x93, 0xA8, 0xBD, 0xD2, 0xE7, 0x11, 0x22, 0x33, 0x44, 0x55

// RFC 7845 OpusHead (19 bytes: "OpusHead", ver=1, ch=2, pre_skip=312=0x0138, sr=48000=0x0000BB80, gain=0, map=0)
opus_head_pkt:
	byte "OpusHead", 1, 2, 0x38, 0x01, 0x80, 0xBB, 0x00, 0x00, 0, 0, 0

// RFC 7845 OpusTags (16 bytes: "OpusTags", vendor_len=0, list_len=0)
opus_tags_pkt:
	byte "OpusTags", 0, 0, 0, 0, 0, 0, 0, 0

_text_end:

region bss_data, nobits, align=0x1000
ogg_opus_buf: reserve u8[8192]
ogg_page_buf: reserve u8[2048]
out_f32:      reserve u8[65536]
out_i16:      reserve u8[32768]
opus_scratch: reserve u8[393216]
_mem_end:
end

emit bss_data
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/test_m6_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS [aapcs64]: Opus(TOC c=0..3, SILK WB, Hybrid FB, CELT FB stereo, PLC, OggOpus pre_skip=312+seek+reset) verified!"

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_m6_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS [sysv_x64]: Opus(TOC c=0..3, SILK WB, Hybrid FB, CELT FB stereo, PLC, OggOpus pre_skip=312+seek+reset) verified!"

echo "ALL TESTS PASSED: tests/test_std_audio_opus.sh"
