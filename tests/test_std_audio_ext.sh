#!/usr/bin/env bash
# tests/test_std_audio_ext.sh — Dual-Arch Verification Suite for Issue #112
# Modules: std/audio/ogg.asm, std/audio/vorbis.asm, std/os/audio.asm
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_l1.asm" <<'EOF'
import "std/audio/ogg.asm" as ogg
import "std/audio/vorbis.asm" as vorbis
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

for m in std/audio/ogg.asm std/audio/vorbis.asm; do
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
out_ogg=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe std/audio/ogg.asm 2>&1)
if [ "$(printf '%s\n' "$out_ogg" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$out_ogg"
	echo "FAIL: direct check failed on std/audio/ogg.asm"
	exit 1
fi

out_vorbis=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts --lint --fmt --pin-safe std/audio/vorbis.asm 2>&1)
if [ "$(printf '%s\n' "$out_vorbis" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$out_vorbis"
	echo "FAIL: direct check failed on std/audio/vorbis.asm"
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

import "std/audio/ogg.asm" as ogg
import "std/enc/bitstream.asm" as bs
import "std/math_f64_bits.asm" as fb
import "std/audio/vorbis.asm" as vorbis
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
if [ "$(printf '%s\n' "$check_win" | grep -c '5 proven, 0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$check_win"
	echo "FAIL: win64 contract proof failed for std/os/audio.asm"
	exit 1
fi
echo "PASS: all contracts PROVEN with 0 violated, 0 unproven, 0 findings across all 5 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 3 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/ogg.asm" as ogg
import "std/audio/vorbis.asm" as vorbis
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
	pcm_buf: *const u8
): i64
	local ao: i64 = audio.open(ast, acfg)
	local aw: u32 = audio.writable_frames(ast)
	local awf: i64 = audio.write_frames(ast, pcm_buf, 16)
	local ap: i64 = audio.pause(ast, true)
	local ac: i64 = audio.close(ast)
	return ao + awf + ap + ac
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
PY
BAD_SETUP_LEN=$(wc -c < "$TMP/bad_setup.pkt")

cat > "$TMP/test_runtime.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/audio/ogg.asm" as ogg
import "std/enc/bitstream.asm" as bs
import "std/math_f64_bits.asm" as fb
import "std/audio/vorbis.asm" as vorbis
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

echo "PASS: all Ogg/Vorbis oracle & std/os/audio.asm dual-arch runtime tests PASSED!"
