#!/usr/bin/env bash
# tests/test_std_audio_ext.sh — Dual-Arch Verification Suite for Issue #112
# Modules: std/audio/ogg.hydro, std/audio/vorbis.hydro, std/os/audio.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_l1.asm" <<'EOF'
import "std/audio/ogg.hydro" as ogg
import "std/audio/vorbis.hydro" as vorbis
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_l1.asm" -o "$TMP/imp_l1_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_l1_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: Layer 1 import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

cat > "$TMP/import_os.asm" <<'EOF'
import "std/os/audio.asm" as audio
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_os.asm" -o "$TMP/imp_os_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_os_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/os/audio.asm import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/ogg.hydro std/audio/vorbis.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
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
if grep -vE '^[[:space:]]*//' std/os/audio.asm | grep -q 'abi\.s5'; then
	echo "FAIL: std/os/audio.asm touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on all targets; Layer 1 purity & pin-safety verified."

echo "=== 2. Direct Per-Module --contracts --lint --fmt --pin-safe Checks ==="
out_ogg=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe std/audio/ogg.hydro 2>&1)
if [ "$(printf '%s\n' "$out_ogg" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$out_ogg"
	echo "FAIL: direct check failed on std/audio/ogg.hydro"
	exit 1
fi

out_vorbis=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts --lint --fmt --pin-safe std/audio/vorbis.hydro 2>&1)
if [ "$(printf '%s\n' "$out_vorbis" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$out_vorbis"
	echo "FAIL: direct check failed on std/audio/vorbis.hydro"
	exit 1
fi

out_audio=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe std/os/audio.asm 2>&1)
if [ "$(printf '%s\n' "$out_audio" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 5 ]; then
	printf '%s\n' "$out_audio"
	echo "FAIL: direct check failed on std/os/audio.asm"
	exit 1
fi
echo "PASS: all 3 modules passed direct checks with 0 findings across all targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All Targets ==="
cat > "$TMP/check_unix.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/audio/ogg.hydro" as ogg
import "std/enc/bitstream.hydro" as bs
import "std/math/f64_bits.hydro" as fb
import "std/audio/vorbis.hydro" as vorbis
import "std/os/audio.asm" as audio

org 0x400000

emit ogg.rodata
emit ogg.text
emit bs.text
emit fb.text
emit vorbis.rodata
emit vorbis.text
if_abi linux
	emit audio.rodata
end
emit audio.text
EOF

check_unix=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/check_unix.asm" 2>&1)
printf '%s\n' "$check_unix" | grep -E '^# (target:|check summary:)'
if [ "$(printf '%s\n' "$check_unix" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$check_unix"
	echo "FAIL: combined unix pin-safe contract proof failed"
	exit 1
fi

cat > "$TMP/check_win64.asm" <<'EOF'
import "std/os/audio.asm" as audio
org 0x400000
emit audio.text
emit audio.iat
emit audio.idt
emit audio.rdata
EOF

check_win=$("$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/check_win64.asm" 2>&1)
printf '%s\n' "$check_win" | grep -E '^# (target:|check summary:)'
if [ "$(printf '%s\n' "$check_win" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$check_win"
	echo "FAIL: win64 contract proof failed for std/os/audio.asm"
	exit 1
fi
echo "PASS: all contracts PROVEN with 0 violated, 0 unproven, 0 findings across all 5 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 3 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/ogg.hydro" as ogg
import "std/audio/vorbis.hydro" as vorbis
import "std/os/audio.asm" as audio

region text
export function check_ogg_ffi(
	page_buf: *const u8,
	pinfo: *ogg.PageInfo,
	ost: *ogg.StreamState,
	pkt_buf: *u8,
	out_len: *usize
): i32
	local c: u32 = ogg.crc32(page_buf, 32)
	local vp: bool = ogg.verify_page(page_buf, 32)
	local pp: bool = ogg.parse_page(page_buf, 32, pinfo)
	ogg.stream_init(ost, page_buf, 32)
	local np: i32 = ogg.next_packet(ost, pkt_buf, 256, out_len)
	return np
end

export function check_vorbis_ffi(
	vdec: *vorbis.VorbisDecoder,
	vinfo: *vorbis.VorbisInfo,
	vdesc: *const vorbis.DecodeDesc,
	pkt_buf: *u8,
	pcm_f32: *f32,
	pcm_i16: *i16
): isize
	local vi: i64 = vorbis.init(vdec, pkt_buf, 786432)
	local vh: i64 = vorbis.parse_header(vdec, pkt_buf, 30)
	local vg: bool = vorbis.get_info(vdec, vinfo)
	local df: isize = vorbis.decode_packet_f32(vdec, pkt_buf, 32, pcm_f32, 1024)
	local di: isize = vorbis.decode_packet_i16(vdec, pkt_buf, 32, pcm_i16, 1024)
	local dogg: isize = vorbis.decode_ogg(vdesc)
	return df + di + dogg
end

export function check_os_audio_ffi(
	ast: *audio.AudioStream,
	acfg: *const audio.AudioConfig,
	pcm_buf: *const u8,
	out_buf: *u8
): i64
	local ao: i64 = audio.open(ast, acfg)
	local aw: u32 = audio.writable_frames(ast)
	local aa: u32 = audio.available_frames(ast)
	local ad: u32 = audio.delay_frames(ast)
	local sr: u32 = audio.sample_rate(ast)
	local ch: u32 = audio.channels(ast)
	local awf: i64 = audio.write_frames(ast, pcm_buf, 16)
	local arf: i64 = audio.read_frames(ast, out_buf, 16)
	local ap: i64 = audio.pause(ast, true)
	local ac: i64 = audio.close(ast)
	return ao + awf + arf + ap + ac
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing ogg.asm, vorbis.asm, and audio.asm returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Real Ogg/Vorbis Oracle & std/os/audio.asm Dual-Arch Runtime Verification ==="
if ! command -v ffmpeg >/dev/null 2>&1; then
	echo "FAIL: ffmpeg is required for real Ogg/Vorbis oracle verification"
	exit 1
fi

# Generate real 440 Hz sine-wave Ogg/Vorbis files (mono & stereo) + ffmpeg reference PCM
ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=440:sample_rate=44100:duration=0.1" -ac 1 -c:a libvorbis -q:a 3 "$TMP/mono.ogg"
ffmpeg -y -loglevel error -i "$TMP/mono.ogg" -f f32le "$TMP/mono_ref.f32"
ffmpeg -y -loglevel error -i "$TMP/mono.ogg" -f s16le "$TMP/mono_ref.i16"

ffmpeg -y -loglevel error -f lavfi -i "sine=frequency=440:sample_rate=44100:duration=0.1" -ac 2 -c:a libvorbis -q:a 3 "$TMP/stereo.ogg"
ffmpeg -y -loglevel error -i "$TMP/stereo.ogg" -f f32le "$TMP/stereo_ref.f32"
ffmpeg -y -loglevel error -i "$TMP/stereo.ogg" -f s16le "$TMP/stereo_ref.i16"

MONO_OGG_LEN=$(wc -c < "$TMP/mono.ogg")
STEREO_OGG_LEN=$(wc -c < "$TMP/stereo.ogg")

# Craft minimal valid ID + Comment + malformed Setup (Floor 1 mbook = 255 >= num_codebooks=1)
python3 - "$TMP" <<'PY'
import sys, os, struct

tmp = sys.argv[1]
# Packet 0: ID header (30 bytes, version=0, ch=1, rate=44100, bs0=256(8), bs1=2048(11), framing=1)
id_pkt = b"\x01vorbis" + struct.pack("<IBIIIIBB", 0, 1, 44100, 0, 0, 0, (11 << 4) | 8, 1)
assert len(id_pkt) == 30
open(os.path.join(tmp, "bad_id.pkt"), "wb").write(id_pkt)

# Packet 1: Comment header (vendor_len=0, list_len=0, framing=1)
cmt_pkt = b"\x03vorbis" + struct.pack("<IIB", 0, 0, 1)
assert len(cmt_pkt) == 16
open(os.path.join(tmp, "bad_cmt.pkt"), "wb").write(cmt_pkt)

# Packet 2: Setup header with 1 codebook, 1 time(0), 1 floor1 with csub=1, mbook=255 (out of range!)
bits = 0
nbits = 0
def wb(val, n):
    global bits, nbits
    bits |= (val & ((1 << n) - 1)) << nbits
    nbits += n

wb(0, 8)         # num_codebooks - 1 => 1 codebook
wb(0x564342, 24) # codebook sync
wb(1, 16)        # dim = 1
wb(1, 24)        # entries = 1
wb(0, 1)         # ordered = 0
wb(0, 1)         # sparse = 0
wb(0, 5)         # len - 1 = 0 => len = 1
wb(0, 4)         # lookup_type = 0
wb(0, 6)         # time_count - 1 => 1
wb(0, 16)        # time[0] = 0
wb(0, 6)         # floor_count - 1 => 1
wb(1, 16)        # floor_type = 1
wb(1, 5)         # partitions = 1
wb(0, 4)         # part_class[0] = 0
wb(0, 3)         # cls_dim - 1 => 1
wb(1, 2)         # cls_sub = 1 (so mbook is read!)
wb(255, 8)       # cls_mbook = 255 (>= num_codebooks=1 -> MUST reject with ERR_HEADER!)
wb(0, 8)         # sbook[0]
wb(0, 8)         # sbook[1]
wb(0, 2)         # mult - 1
wb(4, 4)         # rangebits
wb(1, 4)         # xlist[2]
wb(1, 1)         # framing

body = bits.to_bytes((nbits + 7) // 8, "little")
setup_pkt = b"\x05vorbis" + body
open(os.path.join(tmp, "bad_setup.pkt"), "wb").write(setup_pkt)

# Generate 48 kHz stereo 440 Hz / 660 Hz i16 sine-wave PCM (2048 frames = 16 * 128 = 8192 bytes)
import math
pcm48 = bytearray()
for i in range(2048):
    l = int(round(28000.0 * math.sin(2.0 * math.pi * 440.0 * i / 48000.0)))
    r = int(round(28000.0 * math.sin(2.0 * math.pi * 660.0 * i / 48000.0)))
    pcm48 += struct.pack("<hh", l, r)
assert len(pcm48) == 8192
open(os.path.join(tmp, "sine48k_stereo.i16"), "wb").write(pcm48)
PY
BAD_SETUP_LEN=$(wc -c < "$TMP/bad_setup.pkt")

cat > "$TMP/test_runtime.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/audio/ogg.hydro" as ogg
import "std/enc/bitstream.hydro" as bs
import "std/math/f64_bits.hydro" as fb
import "std/audio/vorbis.hydro" as vorbis
import "std/os/audio.asm" as audio

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

// Write file: _write_file(path_z, data_ptr, data_len) -> i64
_write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let s_data @ abi.s0, s_len @ abi.s1, s_fd @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_data = a1
			s_len = a2
			a1 = a0
			a0 = sys.AT_FDCWD
			movi @a2, sys.O_WRCREAT
			movi @a3, 0x1A4
			sys_trap sys.SYS_OPENAT
			if r0 <s 0 then
				goto .wf_ret
			end
			s_fd = r0
			a0 = s_fd
			a1 = s_data
			a2 = s_len
			sys_trap sys.SYS_WRITE
			a0 = s_fd
			sys_trap sys.SYS_CLOSE
			r0 = 0
		.wf_ret:
		end
		ret
	end

// Custom AudioProcs callbacks for testing callback dispatch
_mock_open:
	do
		let ctx @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = mem64[ctx]
		t0 += 1
		mem64[ctx] = t0
		r0 = audio.OK
		ret
	end

_mock_write:
	do
		let ctx @ abi.arg0, frames @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		t0 = mem64[ctx + 8]
		t0 += frames
		mem64[ctx + 8] = t0
		r0 := frames
		ret
	end

_mock_pause:
	do
		let ctx @ abi.arg0, paused @ abi.arg1, r0 @ abi.ret0
		mem64[ctx + 16] = paused
		r0 = audio.OK
		ret
	end

_mock_close:
	do
		let ctx @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = mem64[ctx + 24]
		t0 += 1
		mem64[ctx + 24] = t0
		r0 = audio.OK
		ret
	end

// AudioProcs.write sink callback: copies drained stereo i16 frames (4B/frame) into ctx[0] at offset ctx[8]*4
_mock_write_sink:
	do
		let ctx @ abi.arg0, pcm @ abi.arg1, frames @ abi.arg2, byte_tmp @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dst @ abi.s0, s_cnt @ abi.s1, s_ctx @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ctx = ctx
			s_dst = mem64[s_ctx + 0]
			t0 = mem64[s_ctx + 8]
			t1 = t0
			t1 <<= 2
			s_dst += t1
			s_cnt = frames
			s_cnt <<= 2
			t1 = 0
			while t1 <u s_cnt do
				byte_tmp = mem8[pcm + t1]
				mem8[s_dst + t1] = byte_tmp
				t1 += 1
			end
			t0 += frames
			mem64[s_ctx + 8] = t0
			r0 := frames
		end
		ret
	end

// Controlled AudioProcs.write callback:
//   ctx[0] = sink ptr, ctx[8] = drained frames, ctx[16] = hw_free budget, ctx[24] = force_err (one-shot)
_mock_write_ctrl:
	do
		let ctx @ abi.arg0, pcm @ abi.arg1, frames @ abi.arg2, byte_tmp @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_dst @ abi.s0, s_cnt @ abi.s1, s_ctx @ abi.s2, s_take @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_ctx = ctx
			t0 = mem64[s_ctx + 24]
			if t0 ~= 0 then
				t0 = 0
				mem64[s_ctx + 24] = t0
				r0 = audio.ERR_IO
				goto .mwc_done
			end
			t0 = mem64[s_ctx + 16]
			if t0 == 0 then
				r0 = 0
				goto .mwc_done
			end
			s_take = frames
			if s_take >u t0 then
				s_take = t0
			end
			t0 -= s_take
			mem64[s_ctx + 16] = t0

			s_dst = mem64[s_ctx + 0]
			t0 = mem64[s_ctx + 8]
			t1 = t0
			t1 <<= 2
			s_dst += t1
			s_cnt = s_take
			s_cnt <<= 2
			t1 = 0
			while t1 <u s_cnt do
				byte_tmp = mem8[pcm + t1]
				mem8[s_dst + t1] = byte_tmp
				t1 += 1
			end
			t0 += s_take
			mem64[s_ctx + 8] = t0
			r0 = s_take
			.mwc_done:
		end
		ret
	end

// Capped AudioProcs.write + AudioProcs.delay callbacks for #206 verification:
//   ctx[0] = zero_poll_count, ctx[8] = total_consumed, ctx[16] = mock_delay, ctx[24] = call_count
_mock_write_cap:
	do
		let ctx @ abi.arg0, frames @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[ctx + 24]
		t0 += 1
		mem64[ctx + 24] = t0
		if frames == 0 then
			t0 = mem64[ctx + 0]
			t0 += 1
			mem64[ctx + 0] = t0
			r0 = 0
			ret
		end
		t0 := frames
		if t0 >u 16 then
			t0 = 16
		end
		t1 = mem64[ctx + 8]
		t1 += t0
		mem64[ctx + 8] = t1
		r0 := t0
		ret
	end

_mock_delay:
	do
		let ctx @ abi.arg0, r0 @ abi.ret0
		r0 = mem64[ctx + 16]
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_buf @ abi.s0, s_tmp @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, locals(pinfo: ogg.PageInfo, ost: ogg.StreamState, pkt_len: u64, vdec: vorbis.VorbisDecoder, vinfo: vorbis.VorbisInfo, vdesc: vorbis.DecodeDesc, acfg: audio.AudioConfig, ast: audio.AudioStream, aprocs: audio.AudioProcs, mctx: u64[4]), align 16
			// ---- Test A: Ogg page verification & negative corruption test ----
			addr.near @a0, mono_ogg_data
			movi @a1, ${MONO_OGG_LEN}
			invoke ogg.verify_page
			if r0 ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			addr.near @a0, mono_ogg_data
			movi @a1, ${MONO_OGG_LEN}
			addr_stack @a2, frame.pinfo
			invoke ogg.parse_page
			if r0 ~= 1 then
				a0 = 11
				invoke _exit_code
			end
			t0 = mem8[stack + frame.pinfo + ogg.PageInfo.header_type]
			t0 &= ogg.FLAG_BOS
			if t0 == 0 then
				a0 = 12
				invoke _exit_code
			end

			// Corrupt 1 byte in a copy of page 0 -> verify_page must return 0
			addr.near @s_buf, scratch_buf
			addr.near @a1, mono_ogg_data
			a2 = 0
			while a2 <u 64 do
				t0 = mem8[a1 + a2]
				mem8[s_buf + a2] = t0
				a2 += 1
			end
			t0 = mem8[s_buf + 30]
			t0 ~= 0xFF
			mem8[s_buf + 30] = t0
			a0 = s_buf
			a1 = 64
			invoke ogg.verify_page
			if r0 ~= 0 then
				a0 = 13
				invoke _exit_code
			end

			// Negative: ogg.parse_page on truncated < 27B buffer -> 0 (false)
			addr.near @a0, mono_ogg_data
			a1 = 16
			addr_stack @a2, frame.pinfo
			invoke ogg.parse_page
			if r0 ~= 0 then
				a0 = 14
				invoke _exit_code
			end

			// Negative: ogg.next_packet with tiny out_cap (8 bytes < 30B ID packet) -> PKT_ERR (-1)
			addr_stack @a0, frame.ost
			addr.near @a1, mono_ogg_data
			movi @a2, ${MONO_OGG_LEN}
			invoke ogg.stream_init
			addr_stack @a0, frame.ost
			addr.near @a1, scratch_buf
			a2 = 8
			addr_stack @a3, frame.pkt_len
			invoke ogg.next_packet
			t0 = ogg.PKT_ERR
			if r0:32 ~= t0:32 then
				a0 = 15
				invoke _exit_code
			end

			// Negative: vorbis.init with scratch_len < SCRATCH_BYTES -> ERR_BUFFER
			addr_stack @a0, frame.vdec
			addr.near @a1, scratch_buf
			a2 = 1024
			invoke vorbis.init
			t0 = vorbis.ERR_BUFFER
			if r0 ~= t0 then
				a0 = 16
				invoke _exit_code
			end

			// Negative: crafted setup header with Floor 1 mbook = 255 >= num_codebooks -> ERR_HEADER
			addr_stack @a0, frame.vdec
			addr.near @a1, scratch_buf
			movi @a2, vorbis.SCRATCH_BYTES
			invoke vorbis.init
			if r0 ~= vorbis.OK then
				a0 = 17
				invoke _exit_code
			end
			addr_stack @a0, frame.vdec
			addr.near @a1, bad_id_pkt
			a2 = 30
			invoke vorbis.parse_header
			if r0 ~= vorbis.OK then
				a0 = 18
				invoke _exit_code
			end
			addr_stack @a0, frame.vdec
			addr.near @a1, bad_cmt_pkt
			a2 = 16
			invoke vorbis.parse_header
			if r0 ~= vorbis.OK then
				a0 = 19
				invoke _exit_code
			end
			addr_stack @a0, frame.vdec
			addr.near @a1, bad_setup_pkt
			movi @a2, ${BAD_SETUP_LEN}
			invoke vorbis.parse_header
			t0 = vorbis.ERR_HEADER
			if r0 ~= t0 then
				a0 = 60
				invoke _exit_code
			end

			// Negative: vorbis.decode_ogg with out_pcm == 0 and max_frames > 0 -> ERR_INVALID
			addr.near @t0, mono_ogg_data
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_buf] = t0
			movi @t0, ${MONO_OGG_LEN}
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_len] = t0
			t0 = 0
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_pcm] = t0
			movi @t0, 8192
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.max_frames] = t0
			addr.near @t0, scratch_buf
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch] = t0
			movi @t0, vorbis.SCRATCH_BYTES
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch_len] = t0
			t0 = 0
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_info] = t0
			t0 = 1
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0
			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			t0 = vorbis.ERR_INVALID
			if r0 ~= t0 then
				a0 = 61
				invoke _exit_code
			end

			// ---- Test B: Decode mono.ogg to f32 ----
			addr.near @t0, mono_ogg_data
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_buf] = t0
			movi @t0, ${MONO_OGG_LEN}
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_len] = t0
			addr.near @t0, pcm_out_buf
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_pcm] = t0
			movi @t0, 8192
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.max_frames] = t0
			addr.near @t0, scratch_buf
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch] = t0
			movi @t0, vorbis.SCRATCH_BYTES
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.scratch_len] = t0
			addr_stack @t0, frame.vinfo
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.out_info] = t0
			t0 = 1
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0

			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			if r0 <=s 0 then
				a0 = 20
				invoke _exit_code
			end
			s_tmp = r0 // frames decoded

			// Validate VorbisInfo
			t0 = mem32[stack + frame.vinfo + vorbis.VorbisInfo.sample_rate]
			movi @t1, 44100
			if t0:32 ~= t1:32 then
				a0 = 21
				invoke _exit_code
			end
			t0 = mem16[stack + frame.vinfo + vorbis.VorbisInfo.channels]
			if t0 ~= 1 then
				a0 = 22
				invoke _exit_code
			end

			// Write mono_out.f32
			addr.near @a0, path_mono_f32
			addr.near @a1, pcm_out_buf
			a2 = s_tmp
			a2 <<= 2
			invoke _write_file

			// ---- Test C: Decode mono.ogg to i16 ----
			t0 = 0
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0
			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			if r0 ~= s_tmp then
				a0 = 23
				invoke _exit_code
			end
			addr.near @a0, path_mono_i16
			addr.near @a1, pcm_out_buf
			a2 = s_tmp
			a2 <<= 1
			invoke _write_file

			// ---- Test D: Decode stereo.ogg to f32 ----
			addr.near @t0, stereo_ogg_data
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_buf] = t0
			movi @t0, ${STEREO_OGG_LEN}
			mem64[stack + frame.vdesc + vorbis.DecodeDesc.ogg_len] = t0
			t0 = 1
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0
			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			if r0 <=s 0 then
				a0 = 30
				invoke _exit_code
			end
			s_tmp = r0
			t0 = mem16[stack + frame.vinfo + vorbis.VorbisInfo.channels]
			if t0 ~= 2 then
				a0 = 31
				invoke _exit_code
			end
			addr.near @a0, path_stereo_f32
			addr.near @a1, pcm_out_buf
			a2 = s_tmp
			a2 <<= 3 // 2 ch * 4 bytes
			invoke _write_file

			// ---- Test E: Decode stereo.ogg to i16 ----
			t0 = 0
			mem32[stack + frame.vdesc + vorbis.DecodeDesc.out_is_f32] = t0
			addr_stack @a0, frame.vdesc
			invoke vorbis.decode_ogg
			if r0 ~= s_tmp then
				a0 = 32
				invoke _exit_code
			end
			addr.near @a0, path_stereo_i16
			addr.near @a1, pcm_out_buf
			a2 = s_tmp
			a2 <<= 2 // 2 ch * 2 bytes
			invoke _write_file

			// ---- Test F: std/os/audio.asm SPSC ring-buffer & AudioProcs runtime ----
			// 1. Reject invalid config (sample_rate == 0)
			t0 = 0
			mem32[stack + frame.acfg + audio.AudioConfig.sample_rate] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			t0 = audio.ERR_INVALID
			if r0 ~= t0 then
				a0 = 40
				invoke _exit_code
			end

			// 2. Open valid ring-only stream (44100 Hz, 2ch, i16, 64 frames -> 256 bytes)
			movi @t0, 44100
			mem32[stack + frame.acfg + audio.AudioConfig.sample_rate] = t0
			t0 = 2
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 64
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr.near @t0, audio_ring_buf
			mem64[stack + frame.acfg + audio.AudioConfig.ring_buf] = t0
			t0 = 256
			mem64[stack + frame.acfg + audio.AudioConfig.ring_bytes] = t0
			t0 = audio.CTX_RING_ONLY
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 41
				invoke _exit_code
			end

			// writable_frames == 64
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 64 then
				a0 = 42
				invoke _exit_code
			end

			// write_frames(40) -> returns 40, writable_frames == 24
			addr_stack @a0, frame.ast
			addr.near @a1, pcm_out_buf
			a2 = 40
			invoke audio.write_frames
			if r0 ~= 40 then
				a0 = 43
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 24 then
				a0 = 44
				invoke _exit_code
			end

			// write_frames(50) -> clamped to remaining 24, writable_frames == 0
			addr_stack @a0, frame.ast
			addr.near @a1, pcm_out_buf
			a2 = 50
			invoke audio.write_frames
			if r0 ~= 24 then
				a0 = 45
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 0 then
				a0 = 46
				invoke _exit_code
			end

			// pause(true) & pause(false)
			addr_stack @a0, frame.ast
			a1 = 1
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 47
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			a1 = 0
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 48
				invoke _exit_code
			end

			// close twice (idempotent!) & writable_frames == 0
			addr_stack @a0, frame.ast
			invoke audio.close
			if r0 ~= audio.OK then
				a0 = 49
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close
			if r0 ~= audio.OK then
				a0 = 50
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 0 then
				a0 = 51
				invoke _exit_code
			end

			// 3. Test AudioProcs callback dispatch
			t0 = 0
			mem64[stack + frame.mctx] = t0
			mem64[stack + frame.mctx + 8] = t0
			mem64[stack + frame.mctx + 16] = t0
			mem64[stack + frame.mctx + 24] = t0
			addr.near @t0, _mock_open
			mem64[stack + frame.aprocs + audio.AudioProcs.open] = t0
			addr.near @t0, _mock_write
			mem64[stack + frame.aprocs + audio.AudioProcs.write] = t0
			addr.near @t0, _mock_pause
			mem64[stack + frame.aprocs + audio.AudioProcs.pause] = t0
			addr.near @t0, _mock_close
			mem64[stack + frame.aprocs + audio.AudioProcs.close] = t0
			addr_stack @t0, frame.mctx
			mem64[stack + frame.aprocs + audio.AudioProcs.user_ctx] = t0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.delay] = t0
			addr_stack @t0, frame.aprocs
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 52
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, pcm_out_buf
			a2 = 16
			invoke audio.write_frames
			if r0 ~= 16 then
				a0 = 53
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			a1 = 1
			invoke audio.pause
			// Test narrow bool masking: pause(stream, 0x100000000) must be treated as false (0)!
			addr_stack @a0, frame.ast
			a1 = 1
			a1 <<= 32
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 58
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 16]
			if t0 ~= 0 then
				a0 = 59
				invoke _exit_code
			end
			// Pause again with true (1) so final mctx[16] check verifies paused == 1
			addr_stack @a0, frame.ast
			a1 = 1
			invoke audio.pause
			addr_stack @a0, frame.ast
			invoke audio.close

			t0 = mem64[stack + frame.mctx]
			if t0 ~= 1 then
				a0 = 54
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 16 then
				a0 = 55
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 16]
			if t0 ~= 1 then
				a0 = 56
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 24]
			if t0 ~= 1 then
				a0 = 57
				invoke _exit_code
			end

			// ---- Test G: Continuous 48 kHz stereo PCM streaming (> 10 * cap_frames = 16 * 128 = 2048 frames) via read_frames SPSC drain ----
			movi @t0, 48000
			mem32[stack + frame.acfg + audio.AudioConfig.sample_rate] = t0
			t0 = 2
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 128
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr.near @t0, audio_ring_buf
			mem64[stack + frame.acfg + audio.AudioConfig.ring_buf] = t0
			t0 = 512
			mem64[stack + frame.acfg + audio.AudioConfig.ring_bytes] = t0
			t0 = audio.CTX_RING_ONLY
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 70
				invoke _exit_code
			end

			// Verify sample_rate, channels, available_frames, writable_frames, delay_frames accessors
			addr_stack @a0, frame.ast
			invoke audio.sample_rate
			movi @t0, 48000
			if r0:32 ~= t0:32 then
				a0 = 71
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 2 then
				a0 = 72
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 73
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.delay_frames
			if r0 ~= 0 then
				a0 = 74
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 128 then
				a0 = 75
				invoke _exit_code
			end

			// Stream 2048 frames (16 * cap_frames) in unaligned 37-frame writes / 29-frame reads
			s_buf = 0 // frames written
			s_tmp = 0 // frames read
			.stream_spsc_loop:
			movi @t0, 2048
			if s_tmp >=u t0 then
				goto .stream_spsc_verify
			end
			if s_buf <u t0 then
				a2 = t0
				a2 -= s_buf
				if a2 >u 37 then
					a2 = 37
				end
				addr_stack @a0, frame.ast
				addr.near @a1, sine48k_pcm
				t1 = s_buf
				t1 <<= 2
				a1 += t1
				invoke audio.write_frames
				if r0 <=s 0 then
					a0 = 76
					invoke _exit_code
				end
				s_buf += r0

				// Verify available_frames + writable_frames == 128 and delay_frames == available_frames
				addr_stack @a0, frame.ast
				invoke audio.available_frames
				mem64[stack + frame.pkt_len] = r0
				addr_stack @a0, frame.ast
				invoke audio.delay_frames
				t0 = mem64[stack + frame.pkt_len]
				if r0 ~= t0 then
					a0 = 77
					invoke _exit_code
				end
				addr_stack @a0, frame.ast
				invoke audio.writable_frames
				t0 = mem64[stack + frame.pkt_len]
				r0 += t0
				if r0 ~= 128 then
					a0 = 78
					invoke _exit_code
				end
			end

			// Consumer pull via read_frames (29 frames at a time)
			addr_stack @a0, frame.ast
			addr.near @a1, audio_sink_buf
			t1 = s_tmp
			t1 <<= 2
			a1 += t1
			a2 = 29
			invoke audio.read_frames
			if r0 <=s 0 then
				a0 = 79
				invoke _exit_code
			end
			s_tmp += r0
			goto .stream_spsc_loop

			.stream_spsc_verify:
			// Verify all 8192 bytes match sine48k_pcm sample-for-sample
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			a2 = 0
			movi @a3, 8192
			while a2 <u a3 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 80
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 81
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 128 then
				a0 = 82
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// Closed stream accessors must return 0
			addr_stack @a0, frame.ast
			invoke audio.sample_rate
			if r0 ~= 0 then
				a0 = 83
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 0 then
				a0 = 84
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.delay_frames
			if r0 ~= 0 then
				a0 = 85
				invoke _exit_code
			end

			// ---- Test H: Continuous 48 kHz stereo PCM streaming (16 * cap_frames = 2048 frames) via AudioProcs callback drain ----
			// Clear audio_sink_buf
			addr.near @a0, audio_sink_buf
			a1 = 0
			movi @a2, 8192
			while a1 <u a2 do
				t0 = 0
				mem64[a0 + a1] = t0
				a1 += 8
			end

			addr.near @t0, audio_sink_buf
			mem64[stack + frame.mctx + 0] = t0
			t0 = 0
			mem64[stack + frame.mctx + 8] = t0
			mem64[stack + frame.aprocs + audio.AudioProcs.open] = t0
			addr.near @t0, _mock_write_sink
			mem64[stack + frame.aprocs + audio.AudioProcs.write] = t0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.pause] = t0
			mem64[stack + frame.aprocs + audio.AudioProcs.close] = t0
			addr_stack @t0, frame.mctx
			mem64[stack + frame.aprocs + audio.AudioProcs.user_ctx] = t0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.delay] = t0
			addr_stack @t0, frame.aprocs
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 86
				invoke _exit_code
			end

			s_buf = 0
			movi @s_tmp, 2048
			while s_buf <u s_tmp do
				a2 = s_tmp
				a2 -= s_buf
				if a2 >u 53 then
					a2 = 53
				end
				addr_stack @a0, frame.ast
				addr.near @a1, sine48k_pcm
				t1 = s_buf
				t1 <<= 2
				a1 += t1
				invoke audio.write_frames
				if r0 <=s 0 then
					a0 = 87
					invoke _exit_code
				end
				s_buf += r0
			end

			// Verify AudioProcs drained all 2048 frames with zero stall & exact sample integrity
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= s_tmp then
				a0 = 88
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 89
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 128 then
				a0 = 90
				invoke _exit_code
			end
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			a2 = 0
			movi @a3, 8192
			while a2 <u a3 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 91
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// ---- Test I: Backpressure deadlock regression (hw_free=0 -> fill 128 -> hw_free=256 -> write 64) ----
			addr.near @t0, audio_sink_buf
			mem64[stack + frame.mctx + 0] = t0
			t0 = 0
			mem64[stack + frame.mctx + 8] = t0  // drained = 0
			mem64[stack + frame.mctx + 16] = t0 // hw_free = 0 (backpressure!)
			mem64[stack + frame.mctx + 24] = t0 // force_err = 0
			addr.near @t0, _mock_write_ctrl
			mem64[stack + frame.aprocs + audio.AudioProcs.write] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 92
				invoke _exit_code
			end

			// Fill all 128 frames while downstream returns 0
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 128
			invoke audio.write_frames
			if r0 ~= 128 then
				a0 = 93
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 128 then
				a0 = 94
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 0 then
				a0 = 95
				invoke _exit_code
			end

			// Open downstream (hw_free = 256) and call write_frames(64) -> must drain & return 64 (NO deadlock!)
			t0 = 256
			mem64[stack + frame.mctx + 16] = t0
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a1 += 512
			a2 = 64
			invoke audio.write_frames
			if r0 ~= 64 then
				a0 = 96
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 192 then
				a0 = 97
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 98
				invoke _exit_code
			end

			// ---- Test J: pause(true) -> fill 128 frames -> pause(false) flushes queued frames (NO deadlock!) ----
			t0 = 512
			mem64[stack + frame.mctx + 16] = t0
			addr_stack @a0, frame.ast
			a1 = 1
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 99
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 128
			invoke audio.write_frames
			if r0 ~= 128 then
				a0 = 100
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 128 then
				a0 = 101
				invoke _exit_code
			end
			// Unpause must flush all 128 queued frames immediately
			addr_stack @a0, frame.ast
			a1 = 0
			invoke audio.pause
			if r0 ~= audio.OK then
				a0 = 102
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 320 then
				a0 = 103
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 128 then
				a0 = 104
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 32
			invoke audio.write_frames
			if r0 ~= 32 then
				a0 = 105
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 352 then
				a0 = 106
				invoke _exit_code
			end

			// ---- Test K: ERR_IO rollback & retry delivers exact 32 frames (ZERO duplication!) ----
			t0 = 1
			mem64[stack + frame.mctx + 24] = t0 // force_err = 1 (one-shot)
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 32
			invoke audio.write_frames
			t0 = audio.ERR_IO
			if r0 ~= t0 then
				a0 = 107
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 108
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 128 then
				a0 = 109
				invoke _exit_code
			end
			// Retry write_frames(32): must deliver exactly 32 frames (drained: 352 -> 384)
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 32
			invoke audio.write_frames
			if r0 ~= 32 then
				a0 = 110
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 384 then
				a0 = 111
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 112
				invoke _exit_code
			end
			// Verify retried 32 frames at audio_sink_buf + 352*4 match sine48k_pcm[0..128]
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			movi @t0, 1408 // 352 * 4
			a1 += t0
			a2 = 0
			while a2 <u 128 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 113
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// ---- Test L (#206): empty-ring zero-frame poll, partial-write loop, AudioProcs.delay & odd wrap bulk copy ----
			t0 = 0
			mem64[stack + frame.mctx + 0] = t0  // zero_poll_count = 0
			mem64[stack + frame.mctx + 8] = t0  // total_consumed = 0
			movi @t0, 333
			mem64[stack + frame.mctx + 16] = t0 // mock_delay = 333
			t0 = 0
			mem64[stack + frame.mctx + 24] = t0 // call_count = 0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.open] = t0
			addr.near @t0, _mock_write_cap
			mem64[stack + frame.aprocs + audio.AudioProcs.write] = t0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.pause] = t0
			mem64[stack + frame.aprocs + audio.AudioProcs.close] = t0
			addr_stack @t0, frame.mctx
			mem64[stack + frame.aprocs + audio.AudioProcs.user_ctx] = t0
			addr.near @t0, _mock_delay
			mem64[stack + frame.aprocs + audio.AudioProcs.delay] = t0
			addr_stack @t0, frame.aprocs
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 114
				invoke _exit_code
			end

			// L1: write_frames(st, 0, 0) on empty ring must invoke AudioProcs.write(ctx, 0, 0)
			addr_stack @a0, frame.ast
			a1 = 0
			a2 = 0
			invoke audio.write_frames
			if r0 ~= 0 then
				a0 = 115
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 0]
			if t0 ~= 1 then
				a0 = 116
				invoke _exit_code
			end

			// L2: Partial AudioProcs.write (capped at 16 frames/call) must loop to drain all 96 frames in ONE write_frames call
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 96
			invoke audio.write_frames
			if r0 ~= 96 then
				a0 = 117
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 96 then
				a0 = 118
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 0 then
				a0 = 119
				invoke _exit_code
			end

			// L3: delay_frames() reports AudioProcs.delay (333) when ring is empty, and 333+40=373 when paused with 40 queued
			addr_stack @a0, frame.ast
			invoke audio.delay_frames
			if r0 ~= 333 then
				a0 = 120
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			a1 = 1
			invoke audio.pause
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 40
			invoke audio.write_frames
			if r0 ~= 40 then
				a0 = 121
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.delay_frames
			if r0 ~= 373 then
				a0 = 122
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// L4: Odd byte-boundary wrap-around bulk copy (mono i16 = 2B/frame, 35-frame ring = 70B)
			movi @t0, 48000
			mem32[stack + frame.acfg + audio.AudioConfig.sample_rate] = t0
			t0 = 1
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 35
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr.near @t0, audio_ring_buf
			mem64[stack + frame.acfg + audio.AudioConfig.ring_buf] = t0
			t0 = 70
			mem64[stack + frame.acfg + audio.AudioConfig.ring_bytes] = t0
			t0 = audio.CTX_RING_ONLY
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 123
				invoke _exit_code
			end
			// Push 29 frames, pop 23, push 27 (wraps at 70B!), pop 33 -> total 56 frames = 112B exact match!
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 29
			invoke audio.write_frames
			if r0 ~= 29 then
				a0 = 124
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, audio_sink_buf
			a2 = 23
			invoke audio.read_frames
			if r0 ~= 23 then
				a0 = 125
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a1 += 58
			a2 = 27
			invoke audio.write_frames
			if r0 ~= 27 then
				a0 = 126
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, audio_sink_buf
			a1 += 46
			a2 = 33
			invoke audio.read_frames
			if r0 ~= 33 then
				a0 = 127
				invoke _exit_code
			end
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			a2 = 0
			while a2 <u 112 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 128
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// ---- Test M: Multichannel (5.1 / 7.1.4 / cap=32) ring-only + AudioProcs + bounds ----
			movi @t0, 48000
			mem32[stack + frame.acfg + audio.AudioConfig.sample_rate] = t0
			t0 = 0
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 16
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr.near @t0, audio_ring_buf
			mem64[stack + frame.acfg + audio.AudioConfig.ring_buf] = t0
			movi @t0, 1024
			mem64[stack + frame.acfg + audio.AudioConfig.ring_bytes] = t0
			t0 = audio.CTX_RING_ONLY
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0

			// channels == 0 -> ERR_INVALID
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			t0 = audio.ERR_INVALID
			if r0 ~= t0 then
				a0 = 130
				invoke _exit_code
			end
			// channels == 33 -> ERR_INVALID
			t0 = 33
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			t0 = audio.ERR_INVALID
			if r0 ~= t0 then
				a0 = 131
				invoke _exit_code
			end
			// channels == 32 boundary accepted in ring-only
			t0 = 32
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = 4
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 132
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 32 then
				a0 = 133
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// 6ch (5.1) i16 ring-only: write/read exact bytes
			t0 = 6
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 16
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 134
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 6 then
				a0 = 135
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 16 then
				a0 = 136
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 10
			invoke audio.write_frames
			if r0 ~= 10 then
				a0 = 137
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 10 then
				a0 = 138
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, audio_sink_buf
			a2 = 10
			invoke audio.read_frames
			if r0 ~= 10 then
				a0 = 139
				invoke _exit_code
			end
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			a2 = 0
			movi @a3, 120
			while a2 <u a3 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 140
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// 12ch (7.1.4) f32 ring-only: write/read exact bytes
			t0 = 12
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_F32
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 16
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 141
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 12 then
				a0 = 142
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.writable_frames
			if r0 ~= 16 then
				a0 = 143
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 8
			invoke audio.write_frames
			if r0 ~= 8 then
				a0 = 144
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.available_frames
			if r0 ~= 8 then
				a0 = 145
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, audio_sink_buf
			a2 = 8
			invoke audio.read_frames
			if r0 ~= 8 then
				a0 = 146
				invoke _exit_code
			end
			addr.near @a0, sine48k_pcm
			addr.near @a1, audio_sink_buf
			a2 = 0
			movi @a3, 384
			while a2 <u a3 do
				t0 = mem8[a0 + a2]
				t1 = mem8[a1 + a2]
				if t0 ~= t1 then
					a0 = 147
					invoke _exit_code
				end
				a2 += 1
			end
			addr_stack @a0, frame.ast
			invoke audio.close

			// 6ch (5.1) i16 via custom AudioProcs
			t0 = 0
			mem64[stack + frame.mctx + 0] = t0
			mem64[stack + frame.mctx + 8] = t0
			mem64[stack + frame.mctx + 16] = t0
			mem64[stack + frame.mctx + 24] = t0
			addr.near @t0, _mock_open
			mem64[stack + frame.aprocs + audio.AudioProcs.open] = t0
			addr.near @t0, _mock_write
			mem64[stack + frame.aprocs + audio.AudioProcs.write] = t0
			addr.near @t0, _mock_pause
			mem64[stack + frame.aprocs + audio.AudioProcs.pause] = t0
			addr.near @t0, _mock_close
			mem64[stack + frame.aprocs + audio.AudioProcs.close] = t0
			addr_stack @t0, frame.mctx
			mem64[stack + frame.aprocs + audio.AudioProcs.user_ctx] = t0
			t0 = 0
			mem64[stack + frame.aprocs + audio.AudioProcs.delay] = t0
			addr_stack @t0, frame.aprocs
			mem64[stack + frame.acfg + audio.AudioConfig.platform_ctx] = t0
			t0 = 6
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_I16
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 32
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 148
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 6 then
				a0 = 149
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 20
			invoke audio.write_frames
			if r0 ~= 20 then
				a0 = 150
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 20 then
				a0 = 151
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close
			t0 = mem64[stack + frame.mctx + 24]
			if t0 ~= 1 then
				a0 = 152
				invoke _exit_code
			end

			// 12ch (7.1.4) f32 via custom AudioProcs
			t0 = 0
			mem64[stack + frame.mctx + 0] = t0
			mem64[stack + frame.mctx + 8] = t0
			mem64[stack + frame.mctx + 16] = t0
			mem64[stack + frame.mctx + 24] = t0
			t0 = 12
			mem16[stack + frame.acfg + audio.AudioConfig.channels] = t0
			t0 = audio.FMT_PCM_F32
			mem16[stack + frame.acfg + audio.AudioConfig.format] = t0
			t0 = 16
			mem32[stack + frame.acfg + audio.AudioConfig.buffer_frames] = t0
			addr_stack @a0, frame.ast
			addr_stack @a1, frame.acfg
			invoke audio.open
			if r0 ~= audio.OK then
				a0 = 153
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.channels
			if r0 ~= 12 then
				a0 = 154
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			addr.near @a1, sine48k_pcm
			a2 = 8
			invoke audio.write_frames
			if r0 ~= 8 then
				a0 = 155
				invoke _exit_code
			end
			t0 = mem64[stack + frame.mctx + 8]
			if t0 ~= 8 then
				a0 = 156
				invoke _exit_code
			end
			addr_stack @a0, frame.ast
			invoke audio.close
			t0 = mem64[stack + frame.mctx + 24]
			if t0 ~= 1 then
				a0 = 157
				invoke _exit_code
			end

			a0 = 0
			invoke _exit_code
		end
		ret
	end

emit ogg.rodata
emit ogg.text
emit bs.text
emit fb.text
emit vorbis.rodata
emit vorbis.text
emit audio.rodata
emit audio.text

align 16
path_mono_f32:   cstr "${TMP}/out_mono.f32"
path_mono_i16:   cstr "${TMP}/out_mono.i16"
path_stereo_f32: cstr "${TMP}/out_stereo.f32"
path_stereo_i16: cstr "${TMP}/out_stereo.i16"

align 16
mono_ogg_data:
	incbin "${TMP}/mono.ogg"
align 16
stereo_ogg_data:
	incbin "${TMP}/stereo.ogg"
align 16
bad_id_pkt:
	incbin "${TMP}/bad_id.pkt"
align 16
bad_cmt_pkt:
	incbin "${TMP}/bad_cmt.pkt"
align 16
bad_setup_pkt:
	incbin "${TMP}/bad_setup.pkt"
align 16
sine48k_pcm:
	incbin "${TMP}/sine48k_stereo.i16"

_text_end:

region bss_data, nobits, align=0x1000
scratch_buf:
	reserve u8[vorbis.SCRATCH_BYTES]
align 16
pcm_out_buf:
	reserve u8[131072]
align 16
audio_ring_buf:
	reserve u8[1024]
align 16
audio_sink_buf:
	reserve u8[8192]
_mem_end:
end

emit bss_data
EOF

verify_pcm() {
	local arch_tag="$1"
	python3 - "$TMP" "$arch_tag" <<'PY'
import sys, os, struct, math

tmp, tag = sys.argv[1], sys.argv[2]

for name, ch in [("mono", 1), ("stereo", 2)]:
    # Compare f32
    ref_b = open(os.path.join(tmp, f"{name}_ref.f32"), "rb").read()
    out_b = open(os.path.join(tmp, f"out_{name}.f32"), "rb").read()
    ref = struct.unpack(f"<{len(ref_b)//4}f", ref_b)
    out = struct.unpack(f"<{len(out_b)//4}f", out_b)
    # Note: ffmpeg trims initial/final padding using granule_pos; allow small frame count diff if any, compare exact overlap
    n = min(len(ref), len(out))
    assert n >= 4000 * ch, f"{tag} {name} f32 too short: {n}"
    rms = math.sqrt(sum((out[i] - ref[i]) ** 2 for i in range(n)) / n)
    max_e = max(abs(out[i] - ref[i]) for i in range(n))
    num = sum(out[i] * ref[i] for i in range(n))
    den = math.sqrt(sum(x * x for x in out[:n]) * sum(x * x for x in ref[:n]))
    corr = num / den if den > 0 else 0.0
    print(f"  [{tag}] {name} f32: frames={len(out)//ch} (ref={len(ref)//ch}), RMS={rms:.3e}, max={max_e:.3e}, corr={corr:.8f}")
    assert rms < 1e-4, f"{tag} {name} f32 RMS too high: {rms}"
    assert corr > 0.9999, f"{tag} {name} f32 corr too low: {corr}"

    # Compare i16
    ref16_b = open(os.path.join(tmp, f"{name}_ref.i16"), "rb").read()
    out16_b = open(os.path.join(tmp, f"out_{name}.i16"), "rb").read()
    ref16 = struct.unpack(f"<{len(ref16_b)//2}h", ref16_b)
    out16 = struct.unpack(f"<{len(out16_b)//2}h", out16_b)
    n16 = min(len(ref16), len(out16))
    rms16 = math.sqrt(sum((out16[i] - ref16[i]) ** 2 for i in range(n16)) / n16)
    print(f"  [{tag}] {name} i16: frames={len(out16)//ch} (ref={len(ref16)//ch}), RMS={rms16:.3f} LSB")
    assert rms16 < 2.0, f"{tag} {name} i16 RMS too high: {rms16}"
PY
}

# Build & run sysv_x64
"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
touch "$TMP/out_mono.f32" "$TMP/out_mono.i16" "$TMP/out_stereo.f32" "$TMP/out_stereo.i16"
run_x64 "$TMP/test_x64"
verify_pcm "sysv_x64"
rm -f "$TMP"/out_*.f32 "$TMP"/out_*.i16

# Build & run aapcs64
"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
touch "$TMP/out_mono.f32" "$TMP/out_mono.i16" "$TMP/out_stereo.f32" "$TMP/out_stereo.i16"
run_a64 "$TMP/test_a64"
verify_pcm "aapcs64"

echo "=== 6. Dual-Arch PulseAudio v16 AF_UNIX Backend Verification (#207) ==="
cat <<'EOF' > "$TMP/test_pulse.asm"
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/os/audio.asm" as audio

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke _main
		a0 := r0
		sys_trap lsys.SYS_EXIT_GROUP
	end

_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0
		frame save abi.lr, abi.s0, locals(cfg: audio.AudioConfig, st: audio.AudioStream, ts: lsys.Timespec), align 16
			// Fill 160 stereo F32 frames (1280 bytes) with deterministic byte pattern
			addr.near @a0, _pcm_buf
			s_i = 0
			while s_i <u 1280 do
				t0 = s_i
				t0 &= 255
				t1 = 0xA5
				t0 ^= t1
				mem8[a0 + s_i] = t0:32
				s_i += 1
			end

			movi @t0, 48000
			mem32[stack + frame.cfg + audio.AudioConfig.sample_rate] = t0:32
			t0 = 2
			mem16[stack + frame.cfg + audio.AudioConfig.channels] = t0:32
			t0 = audio.FMT_PCM_F32
			mem16[stack + frame.cfg + audio.AudioConfig.format] = t0:32
			t0 = 128
			mem32[stack + frame.cfg + audio.AudioConfig.buffer_frames] = t0:32
			addr.near @t0, _ring_buf
			mem64[stack + frame.cfg + audio.AudioConfig.ring_buf] = t0
			movi @t0, 1024
			mem64[stack + frame.cfg + audio.AudioConfig.ring_bytes] = t0
			t0 = 0
			mem64[stack + frame.cfg + audio.AudioConfig.platform_ctx] = t0

			addr_stack @a0, frame.st
			addr_stack @a1, frame.cfg
			invoke audio.open
			if r0 ~= audio.OK then
				r0 = 10
				goto .done
			end

			// Initial delay == 0
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 0 then
				r0 = 11
				goto .done
			end

			// Write 64 frames -> credit drops 1024->512, delay == 64
			addr_stack @a0, frame.st
			addr.near @a1, _pcm_buf
			a2 = 64
			invoke audio.write_frames
			if r0 ~= 64 then
				r0 = 12
				goto .done
			end
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 64 then
				r0 = 13
				goto .done
			end

			// Write 64 more frames -> credit drops 512->0, delay == 128
			addr_stack @a0, frame.st
			addr.near @a1, _pcm_buf
			movi @t0, 512
			a1 += t0
			a2 = 64
			invoke audio.write_frames
			if r0 ~= 64 then
				r0 = 14
				goto .done
			end
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 128 then
				r0 = 15
				goto .done
			end

			// Write 32 more frames -> credit is 0, stays queued in ring!
			addr_stack @a0, frame.st
			addr.near @a1, _pcm_buf
			movi @t0, 1024
			a1 += t0
			a2 = 32
			invoke audio.write_frames
			if r0 ~= 32 then
				r0 = 16
				goto .done
			end
			addr_stack @a0, frame.st
			invoke audio.available_frames
			if r0 ~= 32 then
				r0 = 17
				goto .done
			end
			// delay_frames == 32 (ring) + 128 (server) == 160
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 160 then
				r0 = 18
				goto .done
			end

			// Pause (cork=1) then unpause (cork=0); server replies to cork=0 with PA_COMMAND_REQUEST (+512B)
			addr_stack @a0, frame.st
			a1 = 1
			invoke audio.pause
			if r0 ~= audio.OK then
				r0 = 21
				goto .done
			end
			addr_stack @a0, frame.st
			a1 = 0
			invoke audio.pause
			if r0 ~= audio.OK then
				r0 = 22
				goto .done
			end

			// Poll write_frames(st, 0, 0) until PA_COMMAND_REQUEST (+512B) arrives and flushes the 32 queued frames
			s_i = 0
			while s_i <u 50 do
				addr_stack @a0, frame.st
				a1 = 0
				a2 = 0
				invoke audio.write_frames
				if r0 <s 0 then
					r0 = 19
					goto .done
				end
				addr_stack @a0, frame.st
				invoke audio.available_frames
				if r0 == 0 then
					break
				end
				t0 = 0
				mem64[stack + frame.ts + lsys.Timespec.tv_sec] = t0
				movi @t0, 10000000 // 10ms
				mem64[stack + frame.ts + lsys.Timespec.tv_nsec] = t0
				addr_stack @a0, frame.ts
				a1 = 0
				sys_trap lsys.SYS_NANOSLEEP
				s_i += 1
			end
			addr_stack @a0, frame.st
			invoke audio.available_frames
			if r0 ~= 0 then
				r0 = 20
				goto .done
			end
			// After +512B credit and -256B sent, credit == 256 -> delay == (1024 - 256)/8 == 96 frames!
			addr_stack @a0, frame.st
			invoke audio.delay_frames
			if r0 ~= 96 then
				r0 = 24
				goto .done
			end

			// Close (delete stream)
			addr_stack @a0, frame.st
			invoke audio.close
			if r0 ~= audio.OK then
				r0 = 23
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

emit audio.rodata
emit audio.text

_text_end:
region bss_pa, nobits, align=0x1000
_ring_buf:
	reserve u8[1024]
_pcm_buf:
	reserve u8[1280]
_mem_end:
end
emit bss_pa
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_pulse.asm" -o "$TMP/test_pulse_x64"
chmod +x "$TMP/test_pulse_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/test_pulse.asm" -o "$TMP/test_pulse_a64"
chmod +x "$TMP/test_pulse_a64"

run_pulse_mock() {
	local arch_tag="$1"
	local runner="$2"
	local bin="$3"
	local sock="$TMP/mock_pulse_${arch_tag}.sock"
	rm -f "$sock"
	python3 - "$sock" "$runner" "$bin" <<'PY'
import os, socket, struct, subprocess, sys, threading

sock_path, runner, bin_path = sys.argv[1], sys.argv[2], sys.argv[3]
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
srv.listen(1)
srv.settimeout(5.0)

def desc(length, channel=0xFFFFFFFF):
    return struct.pack(">IIIII", length, channel, 0, 0, 0)
def tag_u32(v): return b"L" + struct.pack(">I", v)

errors = []
state = {"auth": False, "client": False, "create": False, "corks": [], "deleted": False, "pcm": bytearray()}

def recv_exact(conn, n):
    buf = bytearray()
    while len(buf) < n:
        c = conn.recv(n - len(buf))
        if not c:
            raise EOFError()
        buf.extend(c)
    return bytes(buf)

def serve():
    try:
        conn, _ = srv.accept()
        conn.settimeout(5.0)
        granted_extra = False
        while True:
            try:
                hdr = recv_exact(conn, 20)
            except EOFError:
                break
            plen, chan, _, _, _ = struct.unpack(">IIIII", hdr)
            body = recv_exact(conn, plen)
            if chan == 0xFFFFFFFF:
                cmd, tag = struct.unpack(">xIxI", body[:10])
                if cmd == 8: # AUTH
                    ver = struct.unpack(">xI", body[10:15])[0]
                    assert ver == 16, f"bad ver {ver}"
                    assert body[15:16] == b"x", "missing cookie tag"
                    cklen = struct.unpack(">I", body[16:20])[0]
                    assert cklen == 256, f"bad cookie len {cklen}"
                    state["auth"] = True
                    rep = tag_u32(2) + tag_u32(tag) + tag_u32(16)
                    conn.sendall(desc(len(rep)) + rep)
                elif cmd == 9: # SET_CLIENT_NAME
                    state["client"] = True
                    rep = tag_u32(2) + tag_u32(tag) + tag_u32(42)
                    conn.sendall(desc(len(rep)) + rep)
                elif cmd == 3: # CREATE_PLAYBACK_STREAM
                    assert body[10:11] == b"a"
                    fmt, ch, rate = struct.unpack(">BBI", body[11:17])
                    assert (fmt, ch, rate) == (5, 2, 48000), f"bad spec {(fmt, ch, rate)}"
                    state["create"] = True
                    # channel=7, stream_idx=99, req_bytes=1024, maxlength=4096, tlength=1024
                    rep = tag_u32(2) + tag_u32(tag) + tag_u32(7) + tag_u32(99) + tag_u32(1024) + tag_u32(4096) + tag_u32(1024)
                    conn.sendall(desc(len(rep)) + rep)
                elif cmd == 41: # CORK_PLAYBACK_STREAM
                    c_chan = struct.unpack(">xI", body[10:15])[0]
                    assert c_chan == 7, f"bad cork chan {c_chan}"
                    is_cork = (body[15:16] == b"1")
                    state["corks"].append(is_cork)
                    if not is_cork and not granted_extra:
                        granted_extra = True
                        # Send PA_COMMAND_REQUEST (+512 bytes) to unblock queued 32 frames!
                        req = tag_u32(61) + tag_u32(0) + tag_u32(7) + tag_u32(512)
                        conn.sendall(desc(len(req)) + req)
                elif cmd == 4: # DELETE_PLAYBACK_STREAM
                    d_chan = struct.unpack(">xI", body[10:15])[0]
                    assert d_chan == 7, f"bad del chan {d_chan}"
                    state["deleted"] = True
            else:
                assert chan == 7, f"bad data chan {chan}"
                state["pcm"].extend(body)
        conn.close()
    except Exception as e:
        errors.append(repr(e))
    finally:
        srv.close()

t = threading.Thread(target=serve, daemon=True)
t.start()
env = os.environ.copy()
env["PULSE_SERVER"] = f"unix:{sock_path}"
cmd = [bin_path] if runner == "native" else [runner, bin_path]
res = subprocess.run(cmd, env=env, timeout=10)
t.join(timeout=5.0)
assert res.returncode == 0, f"client exit code {res.returncode} (errors={errors})"
assert not errors, f"server errors: {errors}"
assert state["auth"] and state["client"] and state["create"] and state["deleted"], f"incomplete handshake: {state}"
assert state["corks"] == [True, False], f"bad corks: {state['corks']}"
expected_pcm = bytes((i & 255) ^ 0xA5 for i in range(1280))
assert bytes(state["pcm"]) == expected_pcm, f"pcm mismatch: got {len(state['pcm'])}B"
print(f"PASS: PulseAudio v16 AF_UNIX mock server E2E verified ({len(state['pcm'])}B PCM + credit + cork + delete)!")
PY
}

if [ "$(uname -m)" = "x86_64" ]; then
	run_pulse_mock "sysv_x64" "native" "$TMP/test_pulse_x64"
	run_pulse_mock "aapcs64" "qemu-aarch64" "$TMP/test_pulse_a64"
else
	run_pulse_mock "sysv_x64" "qemu-x86_64" "$TMP/test_pulse_x64"
	run_pulse_mock "aapcs64" "native" "$TMP/test_pulse_a64"
fi

echo "=== 6b. Dual-Arch PulseAudio Multichannel Channel Map Wire Verification ==="
cat <<'EOF' > "$TMP/test_pulse_multichannel.asm"
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/os/audio.asm" as audio

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke _main
		a0 := r0
		sys_trap lsys.SYS_EXIT_GROUP
	end

_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0
		frame save abi.lr, abi.s0, locals(cfg: audio.AudioConfig, st: audio.AudioStream), align 16
			movi @t0, 48000
			mem32[stack + frame.cfg + audio.AudioConfig.sample_rate] = t0
			t0 = audio.FMT_PCM_F32
			mem16[stack + frame.cfg + audio.AudioConfig.format] = t0
			t0 = 4
			mem32[stack + frame.cfg + audio.AudioConfig.buffer_frames] = t0
			addr.near @t0, _ring_buf
			mem64[stack + frame.cfg + audio.AudioConfig.ring_buf] = t0
			movi @t0, 4096
			mem64[stack + frame.cfg + audio.AudioConfig.ring_bytes] = t0
			t0 = 0
			mem64[stack + frame.cfg + audio.AudioConfig.platform_ctx] = t0
			s_i = 0
			.loop:
			if s_i >=u 7 then
				goto .ok
			end
			addr.near @t1, _ch_counts
			t1 += s_i
			t0 = mem8[t1]
			mem16[stack + frame.cfg + audio.AudioConfig.channels] = t0
			addr_stack @a0, frame.st
			addr_stack @a1, frame.cfg
			invoke audio.open
			if r0 ~= audio.OK then
				r0 = 40
				goto .done
			end
			addr_stack @a0, frame.st
			invoke audio.channels
			addr.near @t1, _ch_counts
			t1 += s_i
			t0 = mem8[t1]
			if r0 ~= t0 then
				r0 = 41
				goto .done
			end
			addr_stack @a0, frame.st
			invoke audio.close
			if r0 ~= audio.OK then
				r0 = 42
				goto .done
			end
			s_i += 1
			goto .loop
			.ok:
			r0 = 0
			.done:
		end
		ret
	end

emit audio.rodata
emit audio.text

align 16
_ch_counts: byte 4, 6, 8, 10, 12, 3, 32

_text_end:
region bss_pa_mc, nobits, align=0x1000
_ring_buf:
	reserve u8[4096]
_mem_end:
end
emit bss_pa_mc
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_pulse_multichannel.asm" -o "$TMP/test_pulse_mc_x64"
chmod +x "$TMP/test_pulse_mc_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/test_pulse_multichannel.asm" -o "$TMP/test_pulse_mc_a64"
chmod +x "$TMP/test_pulse_mc_a64"

run_pulse_mc_mock() {
	local arch_tag="$1"
	local runner="$2"
	local bin="$3"
	local sock="$TMP/mock_pulse_mc_${arch_tag}.sock"
	rm -f "$sock"
	python3 - "$sock" "$runner" "$bin" <<'PY'
import os, socket, struct, subprocess, sys, threading

sock_path, runner, bin_path = sys.argv[1], sys.argv[2], sys.argv[3]
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock_path)
srv.listen(8)
srv.settimeout(5.0)

channels_seq = [4, 6, 8, 10, 12, 3, 32]
maps = {
    4: [1, 2, 5, 6],
    6: [1, 2, 3, 7, 5, 6],
    8: [1, 2, 3, 7, 5, 6, 10, 11],
    10: [1, 2, 3, 7, 5, 6, 45, 46, 48, 49],
    12: [1, 2, 3, 7, 5, 6, 10, 11, 45, 46, 48, 49],
    3: [12, 13, 14],
    32: [12 + i for i in range(32)],
}

def desc(length, channel=0xFFFFFFFF):
    return struct.pack(">IIIII", length, channel, 0, 0, 0)
def tag_u32(v):
    return b"L" + struct.pack(">I", v)

errors = []
seen = []

def recv_exact(conn, n):
    buf = bytearray()
    while len(buf) < n:
        c = conn.recv(n - len(buf))
        if not c:
            raise EOFError()
        buf.extend(c)
    return bytes(buf)

def handle_conn(conn, expected_ch):
    deleted = False
    conn.settimeout(5.0)
    while True:
        try:
            hdr = recv_exact(conn, 20)
        except EOFError:
            break
        plen, chan, _, _, _ = struct.unpack(">IIIII", hdr)
        body = recv_exact(conn, plen)
        if chan == 0xFFFFFFFF:
            cmd, tag = struct.unpack(">xIxI", body[:10])
            if cmd == 8:  # AUTH
                rep = tag_u32(2) + tag_u32(tag) + tag_u32(16)
                conn.sendall(desc(len(rep)) + rep)
            elif cmd == 9:  # SET_CLIENT_NAME
                rep = tag_u32(2) + tag_u32(tag) + tag_u32(42)
                conn.sendall(desc(len(rep)) + rep)
            elif cmd == 3:  # CREATE_PLAYBACK_STREAM
                assert body[10:11] == b"a", f"bad sample_spec tag for {expected_ch}ch"
                fmt, ch, rate = struct.unpack(">BBI", body[11:17])
                assert (fmt, ch, rate) == (5, expected_ch, 48000), f"bad spec {(fmt, ch, rate)} expected {expected_ch}ch"
                assert body[17:18] == b"m", f"bad channel_map tag for {expected_ch}ch"
                assert body[18:19] == bytes([expected_ch]), f"bad channel_map count for {expected_ch}ch"
                got = list(body[19:19 + expected_ch])
                assert got == maps[expected_ch], f"{expected_ch}ch channel_map mismatch: got {got}, expected {maps[expected_ch]}"
                exp_len = 100 + 5 * expected_ch
                assert len(body) == exp_len, f"{expected_ch}ch payload len {len(body)} != {exp_len}"
                cv = 51 + expected_ch
                assert body[cv:cv + 2] == b"v" + bytes([expected_ch]), f"{expected_ch}ch bad cvolume header"
                assert body[cv + 2:cv + 2 + 4 * expected_ch] == b"\x00\x01\x00\x00" * expected_ch, f"{expected_ch}ch bad cvolume"
                flags = cv + 2 + 4 * expected_ch
                assert body[flags:flags + 9] == b"000000001", f"{expected_ch}ch bad boolean block"
                assert body[-5:] == b"00000", f"{expected_ch}ch bad trailing booleans"
                seen.append((ch, got))
                rep = tag_u32(2) + tag_u32(tag) + tag_u32(7) + tag_u32(99) + tag_u32(1024) + tag_u32(4096) + tag_u32(1024)
                conn.sendall(desc(len(rep)) + rep)
            elif cmd == 4:  # DELETE_PLAYBACK_STREAM
                d_chan = struct.unpack(">xI", body[10:15])[0]
                assert d_chan == 7, f"bad delete channel {d_chan}"
                deleted = True
        else:
            raise AssertionError(f"unexpected data frame on channel {chan}")
    conn.close()
    return deleted

def serve():
    try:
        for expected in channels_seq:
            conn, _ = srv.accept()
            assert handle_conn(conn, expected), f"missing delete for {expected}ch"
    except Exception as e:
        errors.append(repr(e))
    finally:
        srv.close()

t = threading.Thread(target=serve, daemon=True)
t.start()
env = os.environ.copy()
env["PULSE_SERVER"] = f"unix:{sock_path}"
cmd = [bin_path] if runner == "native" else [runner, bin_path]
res = subprocess.run(cmd, env=env, timeout=15)
t.join(timeout=5.0)
assert res.returncode == 0, f"client exit code {res.returncode} (errors={errors})"
assert not errors, f"server errors: {errors}"
assert [c for c, _ in seen] == channels_seq, f"created counts {[c for c, _ in seen]} != {channels_seq}"
print(f"PASS: PulseAudio multichannel channel map wire bytes verified for {len(seen)} stream counts ({[c for c, _ in seen]})!")
PY
}

if [ "$(uname -m)" = "x86_64" ]; then
	run_pulse_mc_mock "sysv_x64" "native" "$TMP/test_pulse_mc_x64"
	run_pulse_mc_mock "aapcs64" "qemu-aarch64" "$TMP/test_pulse_mc_a64"
else
	run_pulse_mc_mock "sysv_x64" "qemu-x86_64" "$TMP/test_pulse_mc_x64"
	run_pulse_mc_mock "aapcs64" "native" "$TMP/test_pulse_mc_a64"
fi

echo "=== 7. Bifrost + Vorbis / math_f64_bits Coexistence Verification (#205) ==="
for order in bfa_first vorbis_first; do
	if [ "$order" = "bfa_first" ]; then
		IMPORTS='import "std/bifrost/auto.asm" as bfa
import "std/audio/vorbis.hydro" as vorbis
import "std/audio/ogg.hydro" as ogg
import "std/enc/bitstream.hydro" as bs
import "std/math/f64_bits.hydro" as fb'
	else
		IMPORTS='import "std/audio/vorbis.hydro" as vorbis
import "std/audio/ogg.hydro" as ogg
import "std/enc/bitstream.hydro" as bs
import "std/math/f64_bits.hydro" as fb
import "std/bifrost/auto.asm" as bfa'
	fi
	cat <<EOF > "$TMP/test_coexist_${order}.asm"
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/mem.hydro" as mem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
${IMPORTS}

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke _main
		a0 := r0
		sys_trap lsys.SYS_EXIT_GROUP
	end

_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			movi @a0, fb.ZERO
			invoke fb.cos
			movi @a1, fb.ONE
			if r0 == a1 then
				r0 = 0
			else
				r0 = 1
			end
		end
		ret
	end

emit mem.text
emit osio.text
emit osproc.text
emit bfa.core
emit bs.text
emit ogg.rodata
emit ogg.text
emit vorbis.rodata
emit vorbis.text

_text_end:
align 4096
_mem_end:
EOF
	"$SAPPHIRE" build --target sysv_x64 "$TMP/test_coexist_${order}.asm" -o "$TMP/test_coexist_${order}_x64"
	chmod +x "$TMP/test_coexist_${order}_x64"
	run_x64 "$TMP/test_coexist_${order}_x64"
	"$SAPPHIRE" build --target aapcs64 "$TMP/test_coexist_${order}.asm" -o "$TMP/test_coexist_${order}_a64"
	chmod +x "$TMP/test_coexist_${order}_a64"
	run_a64 "$TMP/test_coexist_${order}_a64"
	echo "PASS: std/bifrost/auto + std/audio/vorbis coexistence ($order) verified on sysv_x64 & aapcs64!"
done

echo "PASS: all Ogg/Vorbis oracle, std/os/audio.asm (#206/#207) & bifrost coexistence (#205) dual-arch runtime tests PASSED!"
