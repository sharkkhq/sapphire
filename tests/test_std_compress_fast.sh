#!/usr/bin/env bash
# tests/test_std_compress_fast.sh — Dual-Arch + Live /usr/bin/lz4 Oracle Verification Suite
# Modules: std/compress/lz4_frame.hydro, std/compress/snappy.hydro, std/compress/lzo.hydro, std/compress/lzfse.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_compress_fast.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_compress_fast.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/lz4_frame.hydro
	std/compress/snappy.hydro
	std/compress/lzo.hydro
	std/compress/lzfse.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snappy
import "std/compress/lzo.hydro" as lzo
import "std/compress/lzfse.hydro" as lzfse
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
	echo "  PASS $m"
done
echo "PASS: all 4 modules passed direct 4-ABI proof + lint + fmt with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across All 4 Modules ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/compress/lz4.hydro" as lz4
import "std/hash/xxhash.hydro" as xxh
import "std/hash/crc32c.hydro" as crc32c
import "std/enc/fse.hydro" as fse
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snappy
import "std/compress/lzo.hydro" as lzo
import "std/compress/lzfse.hydro" as lzfse

org 0x400000

emit xxh.rodata
emit crc32c.rodata
emit xxh.text
emit crc32c.text
emit lz4.text
emit fse.text
emit lz4f.text
emit snappy.text
emit lzo.text
emit lzfse.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing All 4 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snappy
import "std/compress/lzo.hydro" as lzo
import "std/compress/lzfse.hydro" as lzfse

region text
export function check_lz4_snappy(
	src: *const u8,
	dst: *u8,
	hc_p: *const lz4f.Lz4HcParams,
	fe_p: *const lz4f.Lz4FrameEncParams,
	fd_p: *const lz4f.Lz4FrameDecParams,
	sn_p: *const snappy.SnappyParams
): usize
	local s1: usize = lz4f.hc_scratch_size()
	local b1: usize = lz4f.frame_compress_bound(1024)
	local n1, ok1 = lz4f.hc_compress(hc_p)
	local n2, ok2 = lz4f.frame_compress(fe_p)
	local n3, ok3 = lz4f.frame_decompress(fd_p)

	local b2: usize = snappy.compress_bound(1024)
	local n4, ok4 = snappy.uncompressed_length(src, 64)
	local n5, ok5 = snappy.compress(sn_p)
	local n6, ok6 = snappy.decompress(src, 64, dst, 256)
	local n7, ok7 = snappy.frame_compress(sn_p)
	local n8, ok8 = snappy.frame_decompress(src, 64, dst, 256)

	if ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7 and ok8 then
		return s1 + b1 + n1 + n2 + n3 + b2 + n4 + n5 + n6 + n7 + n8
	end
	return 0
end

export function check_lzo_lzfse(
	src: *const u8,
	dst: *u8,
	lz_p: *const lzo.LzoParams,
	lf_p: *const lzfse.LzfseParams
): usize
	local s3: usize = lzo.scratch_size()
	local b3: usize = lzo.compress_bound(1024)
	local n9, ok9 = lzo.compress(lz_p)
	local n10, ok10 = lzo.decompress(src, 64, dst, 256)

	local b4: usize = lzfse.compress_bound(1024)
	local n11, ok11 = lzfse.lzvn_compress(lf_p)
	local n12, ok12 = lzfse.lzvn_decompress(src, 64, dst, 256)
	local n13, ok13 = lzfse.compress(lf_p)
	local n14, ok14 = lzfse.decompress(lf_p)

	if ok9 and ok10 and ok11 and ok12 and ok13 and ok14 then
		return s3 + b3 + n9 + n10 + b4 + n11 + n12 + n13 + n14
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for all 4 modules!"
fi

echo "=== 5. Build Dual-Arch Runtime Codec Harness ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/lz4.hydro" as lz4
import "std/hash/xxhash.hydro" as xxh
import "std/hash/crc32c.hydro" as crc32c
import "std/enc/fse.hydro" as fse
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/snappy.hydro" as snappy
import "std/compress/lzo.hydro" as lzo
import "std/compress/lzfse.hydro" as lzfse

BASE = 0x400000
org BASE

IN_CAP      = 262144
OUT_CAP     = 524288
SCRATCH_CAP = 262144
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit xxh.rodata
emit crc32c.rodata
emit xxh.text
emit crc32c.text
emit lz4.text
emit fse.text
emit lz4f.text
emit snappy.text
emit lzo.text
emit lzfse.text

// Mode selector: single ASCII char in argv[1][0]:
//   '1' = lz4_frame compress greedy (flags: content_size | content_checksum)
//   '9' = lz4_frame compress HC level 9 (flags: block_checksum | content_size | content_checksum)
//   'd' = lz4_frame decompress
//   'g' = lz4 raw greedy compress
//   'h' = lz4_hc raw compress level 9
//   'r' = lz4 raw decompress
//   's' = snappy raw compress
//   'S' = snappy raw decompress
//   'f' = snappy frame compress
//   'F' = snappy frame decompress
//   'l' = lzo compress
//   'L' = lzo decompress
//   'v' = lzvn compress
//   'V' = lzvn decompress
//   'e' = lzfse compress
//   'E' = lzfse decompress
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_mode @ abi.s0, s_in_len @ abi.s1, s_in @ abi.s2, s_out @ abi.s3, s_scr @ abi.s4

		// argc = [sp], argv[1] = [sp + 16]
		if_arch x86_64
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
		end
		if t0 <u 2 then
			a0 = 2
			sys_trap sys.SYS_EXIT_GROUP
		end
		s_mode = mem8[t1]

		// Allocate stack space for parameter structs
		frame save abi.lr, locals(params: u8[64], out_len: u64), align 16
			addr.near @s_in, bss_base
			s_out = s_in
			movi @t0, IN_CAP
			s_out += t0
			s_scr = s_out
			movi @t0, OUT_CAP
			s_scr += t0

			// Read all of stdin into s_in
			s_in_len = 0
			.read_loop:
			movi @a2, IN_CAP
			a2 -= s_in_len
			if a2 == 0 then
				goto .read_done
			end
			a0 = 0
			a1 = s_in
			a1 += s_in_len
			sys_trap sys.SYS_READ
			if r0 <=s 0 then
				goto .read_done
			end
			s_in_len += r0
			goto .read_loop

			.read_done:
			if s_mode == '1' then
				addr_stack @a0, frame.params
				mem64[a0 + lz4f.Lz4FrameEncParams.src] = s_in
				mem64[a0 + lz4f.Lz4FrameEncParams.src_len] = s_in_len
				mem64[a0 + lz4f.Lz4FrameEncParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lz4f.Lz4FrameEncParams.dst_cap] = t0
				mem64[a0 + lz4f.Lz4FrameEncParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[a0 + lz4f.Lz4FrameEncParams.scratch_len] = t0
				t0 = lz4f.LZ4F_ENC_CONTENT_CHECKSUM | lz4f.LZ4F_ENC_CONTENT_SIZE
				mem32[a0 + lz4f.Lz4FrameEncParams.flags] = t0:32
				t0 = 1
				mem32[a0 + lz4f.Lz4FrameEncParams.level] = t0:32
				invoke lz4f.frame_compress
			elseif s_mode == '9' then
				addr_stack @a0, frame.params
				mem64[a0 + lz4f.Lz4FrameEncParams.src] = s_in
				mem64[a0 + lz4f.Lz4FrameEncParams.src_len] = s_in_len
				mem64[a0 + lz4f.Lz4FrameEncParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lz4f.Lz4FrameEncParams.dst_cap] = t0
				mem64[a0 + lz4f.Lz4FrameEncParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[a0 + lz4f.Lz4FrameEncParams.scratch_len] = t0
				t0 = lz4f.LZ4F_ENC_BLOCK_CHECKSUM | lz4f.LZ4F_ENC_CONTENT_CHECKSUM | lz4f.LZ4F_ENC_CONTENT_SIZE
				mem32[a0 + lz4f.Lz4FrameEncParams.flags] = t0:32
				t0 = 9
				mem32[a0 + lz4f.Lz4FrameEncParams.level] = t0:32
				invoke lz4f.frame_compress
			elseif s_mode == 'd' then
				addr_stack @a0, frame.params
				mem64[a0 + lz4f.Lz4FrameDecParams.src] = s_in
				mem64[a0 + lz4f.Lz4FrameDecParams.src_len] = s_in_len
				mem64[a0 + lz4f.Lz4FrameDecParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lz4f.Lz4FrameDecParams.dst_cap] = t0
				addr_stack @t1, frame.out_len
				mem64[a0 + lz4f.Lz4FrameDecParams.out_len] = t1
				invoke lz4f.frame_decompress
			elseif s_mode == 'g' then
				addr_stack @a0, frame.params
				mem64[a0 + lz4.Lz4CompressConfig.src] = s_in
				mem64[a0 + lz4.Lz4CompressConfig.src_len] = s_in_len
				mem64[a0 + lz4.Lz4CompressConfig.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lz4.Lz4CompressConfig.dst_cap] = t0
				mem64[a0 + lz4.Lz4CompressConfig.scratch] = s_scr
				invoke lz4.compress_cfg
			elseif s_mode == 'h' then
				addr_stack @a0, frame.params
				mem64[a0 + lz4f.Lz4HcParams.src] = s_in
				mem64[a0 + lz4f.Lz4HcParams.src_len] = s_in_len
				mem64[a0 + lz4f.Lz4HcParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lz4f.Lz4HcParams.dst_cap] = t0
				mem64[a0 + lz4f.Lz4HcParams.scratch] = s_scr
				t0 = 9
				mem32[a0 + lz4f.Lz4HcParams.level] = t0:32
				t0 = 0
				mem32[a0 + lz4f.Lz4HcParams._pad] = t0:32
				invoke lz4f.hc_compress
			elseif s_mode == 'r' then
				a0 = s_in
				a1 = s_in_len
				a2 = s_out
				movi @a3, OUT_CAP
				invoke lz4.decompress
			elseif s_mode == 's' then
				addr_stack @a0, frame.params
				mem64[a0 + snappy.SnappyParams.src] = s_in
				mem64[a0 + snappy.SnappyParams.src_len] = s_in_len
				mem64[a0 + snappy.SnappyParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + snappy.SnappyParams.dst_cap] = t0
				mem64[a0 + snappy.SnappyParams.scratch] = s_scr
				invoke snappy.compress
			elseif s_mode == 'S' then
				a0 = s_in
				a1 = s_in_len
				a2 = s_out
				movi @a3, OUT_CAP
				invoke snappy.decompress
			elseif s_mode == 'f' then
				addr_stack @a0, frame.params
				mem64[a0 + snappy.SnappyParams.src] = s_in
				mem64[a0 + snappy.SnappyParams.src_len] = s_in_len
				mem64[a0 + snappy.SnappyParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + snappy.SnappyParams.dst_cap] = t0
				mem64[a0 + snappy.SnappyParams.scratch] = s_scr
				invoke snappy.frame_compress
			elseif s_mode == 'F' then
				a0 = s_in
				a1 = s_in_len
				a2 = s_out
				movi @a3, OUT_CAP
				invoke snappy.frame_decompress
			elseif s_mode == 'l' then
				addr_stack @a0, frame.params
				mem64[a0 + lzo.LzoParams.src] = s_in
				mem64[a0 + lzo.LzoParams.src_len] = s_in_len
				mem64[a0 + lzo.LzoParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lzo.LzoParams.dst_cap] = t0
				mem64[a0 + lzo.LzoParams.scratch] = s_scr
				invoke lzo.compress
			elseif s_mode == 'L' then
				a0 = s_in
				a1 = s_in_len
				a2 = s_out
				movi @a3, OUT_CAP
				invoke lzo.decompress
			elseif s_mode == 'v' then
				addr_stack @a0, frame.params
				mem64[a0 + lzfse.LzfseParams.src] = s_in
				mem64[a0 + lzfse.LzfseParams.src_len] = s_in_len
				mem64[a0 + lzfse.LzfseParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lzfse.LzfseParams.dst_cap] = t0
				mem64[a0 + lzfse.LzfseParams.scratch] = s_scr
				invoke lzfse.lzvn_compress
			elseif s_mode == 'V' then
				a0 = s_in
				a1 = s_in_len
				a2 = s_out
				movi @a3, OUT_CAP
				invoke lzfse.lzvn_decompress
			elseif s_mode == 'e' then
				addr_stack @a0, frame.params
				mem64[a0 + lzfse.LzfseParams.src] = s_in
				mem64[a0 + lzfse.LzfseParams.src_len] = s_in_len
				mem64[a0 + lzfse.LzfseParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lzfse.LzfseParams.dst_cap] = t0
				mem64[a0 + lzfse.LzfseParams.scratch] = s_scr
				invoke lzfse.compress
			elseif s_mode == 'E' then
				addr_stack @a0, frame.params
				mem64[a0 + lzfse.LzfseParams.src] = s_in
				mem64[a0 + lzfse.LzfseParams.src_len] = s_in_len
				mem64[a0 + lzfse.LzfseParams.dst] = s_out
				movi @t0, OUT_CAP
				mem64[a0 + lzfse.LzfseParams.dst_cap] = t0
				mem64[a0 + lzfse.LzfseParams.scratch] = s_scr
				invoke lzfse.decompress
			else
				a0 = 3
				sys_trap sys.SYS_EXIT_GROUP
			end

			if r1 == 0 then
				a0 = 1
				sys_trap sys.SYS_EXIT_GROUP
			end

			// Write r0 bytes from s_out to stdout
			s_in_len = r0
			s_in = s_out
			.write_loop:
			if s_in_len == 0 then
				a0 = 0
				sys_trap sys.SYS_EXIT_GROUP
			end
			a0 = 1
			a1 = s_in
			a2 = s_in_len
			sys_trap sys.SYS_WRITE
			if r0 <=s 0 then
				a0 = 4
				sys_trap sys.SYS_EXIT_GROUP
			end
			s_in += r0
			s_in_len -= r0
			goto .write_loop
		end
	end

align 16
file_end:
bss_base = (file_end + 4095) & ~4095
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: built dual-arch ELF64 harnesses (sysv_x64 + aapcs64)."

echo "=== 6. Generate Test Payloads ==="
: > "$TMP/empty.bin"
printf 'A' > "$TMP/tiny1.bin"
printf 'Hello, Sapphire compression!' > "$TMP/tiny28.bin"
python3 -c '
import sys, os
# RLE / overlapping match stress
with open(sys.argv[1] + "/rle.bin", "wb") as f:
    f.write(b"A" * 4096 + b"ABC" * 1000 + b"XYZ12345" * 500)
# Repetitive structured text (HC should beat greedy)
with open(sys.argv[1] + "/text.bin", "wb") as f:
    base = (
        b"The quick brown fox jumps over the lazy dog. "
        b"The quick brown cat jumps over the lazy dog! "
        b"The quick brown fox leaps over the lazy hound. "
        b"Sapphire bare-metal portable assembly proves contracts statically. "
        b"Sapphire bare-metal portable assembly checks 6-ABI frames cleanly. "
    )
    f.write(base * 180)
# 100 KiB mixed text + binary (multi-chunk for 64 KiB frames)
with open(sys.argv[1] + "/big100k.bin", "wb") as f:
    chunk = bytearray()
    for i in range(4096):
        chunk.append((i * 37 + (i >> 3)) & 0xFF)
    f.write(bytes(chunk) * 10 + (b"0123456789abcdef" * 1200) + bytes((i * 131 + 17) & 0xFF for i in range(42000)))
# Incompressible pseudo-random 20 KiB
with open(sys.argv[1] + "/rand20k.bin", "wb") as f:
    s = 0x123456789ABCDEF0
    out = bytearray()
    for _ in range(20480):
        s ^= (s << 13) & 0xFFFFFFFFFFFFFFFF
        s ^= (s >> 7)
        s ^= (s << 17) & 0xFFFFFFFFFFFFFFFF
        out.append(s & 0xFF)
    f.write(out)
' "$TMP"

run_suite_for_arch() {
	local arch="$1"
	local runner="$2"
	local bin="$3"
	echo "=== 7. Runtime Verification on $arch ==="

	# ---- 7A. Live /usr/bin/lz4 bidirectional interoperability + HC ratio ----
	if command -v lz4 >/dev/null 2>&1; then
		for f in empty.bin tiny1.bin tiny28.bin rle.bin text.bin big100k.bin rand20k.bin; do
			# /usr/bin/lz4 -> Sapphire lz4_frame.frame_decompress
			lz4 -1 -q -c "$TMP/$f" > "$TMP/sys_lz4_1.lz4"
			$runner "$bin" d < "$TMP/sys_lz4_1.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"

			lz4 -9 -q -c "$TMP/$f" > "$TMP/sys_lz4_9.lz4"
			$runner "$bin" d < "$TMP/sys_lz4_9.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"

			lz4 --content-size -BX -q -c "$TMP/$f" > "$TMP/sys_lz4_cs.lz4"
			$runner "$bin" d < "$TMP/sys_lz4_cs.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"

			# Dependent blocks (-BD)
			lz4 -BD -B4 -q -c "$TMP/$f" > "$TMP/sys_lz4_bd.lz4"
			$runner "$bin" d < "$TMP/sys_lz4_bd.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"

			# Sapphire greedy frame -> /usr/bin/lz4 -d
			$runner "$bin" 1 < "$TMP/$f" > "$TMP/sap_f1.lz4"
			lz4 -d -q -c "$TMP/sap_f1.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"
			# Also Sapphire -> Sapphire
			$runner "$bin" d < "$TMP/sap_f1.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"

			# Sapphire HC frame (level 9 + block/content checksums) -> /usr/bin/lz4 -d
			$runner "$bin" 9 < "$TMP/$f" > "$TMP/sap_f9.lz4"
			lz4 -d -q -c "$TMP/sap_f9.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"
			$runner "$bin" d < "$TMP/sap_f9.lz4" > "$TMP/out.bin"
			cmp "$TMP/$f" "$TMP/out.bin"
		done

		# Skippable frame prefix (magic 0x184D2A53, len 5, payload "SKIP!") + standard frame
		printf '\x53\x2a\x4d\x18\x05\x00\x00\x00SKIP!' > "$TMP/skip_test.lz4"
		lz4 -1 -q -c "$TMP/tiny28.bin" >> "$TMP/skip_test.lz4"
		$runner "$bin" d < "$TMP/skip_test.lz4" > "$TMP/out.bin"
		cmp "$TMP/tiny28.bin" "$TMP/out.bin"

		# Verify LZ4-HC achieves better ratio than greedy lz4.compress on text.bin
		$runner "$bin" g < "$TMP/text.bin" > "$TMP/raw_greedy.lz4"
		$runner "$bin" h < "$TMP/text.bin" > "$TMP/raw_hc.lz4"
		$runner "$bin" r < "$TMP/raw_hc.lz4" > "$TMP/out.bin"
		cmp "$TMP/text.bin" "$TMP/out.bin"
		sz_g=$(wc -c < "$TMP/raw_greedy.lz4")
		sz_h=$(wc -c < "$TMP/raw_hc.lz4")
		echo "  [$arch] LZ4 raw on text.bin: greedy=${sz_g}B, HC=${sz_h}B"
		if [ "$sz_h" -ge "$sz_g" ]; then
			echo "FAIL: LZ4-HC (${sz_h}B) did not beat greedy (${sz_g}B)"
			exit 1
		fi

		# Negative LZ4 frame tests (corrupt magic, corrupt content checksum)
		printf '\x00\x00\x00\x00\x40\x40\x00' > "$TMP/bad_lz4.bin"
		if $runner "$bin" d < "$TMP/bad_lz4.bin" > /dev/null 2>&1; then
			echo "FAIL: [$arch] lz4_frame accepted bad magic"
			exit 1
		fi
		python3 -c '
import sys
b = bytearray(open(sys.argv[1], "rb").read())
b[-1] ^= 0xFF
open(sys.argv[2], "wb").write(b)
' "$TMP/sap_f9.lz4" "$TMP/bad_lz4_crc.bin"
		if $runner "$bin" d < "$TMP/bad_lz4_crc.bin" > /dev/null 2>&1; then
			echo "FAIL: [$arch] lz4_frame accepted corrupted content checksum"
			exit 1
		fi
		echo "  [$arch] PASS: LZ4 Frame + LZ4-HC bidirectional /usr/bin/lz4 interop & negative tests."
	fi

	# ---- 7B. Snappy raw & framed round-trips + negative tests ----
	for f in empty.bin tiny1.bin tiny28.bin rle.bin text.bin big100k.bin rand20k.bin; do
		$runner "$bin" s < "$TMP/$f" > "$TMP/sn.raw"
		$runner "$bin" S < "$TMP/sn.raw" > "$TMP/out.bin"
		cmp "$TMP/$f" "$TMP/out.bin"

		$runner "$bin" f < "$TMP/$f" > "$TMP/sn.frm"
		$runner "$bin" F < "$TMP/sn.frm" > "$TMP/out.bin"
		cmp "$TMP/$f" "$TMP/out.bin"
	done
	# Corrupt CRC32C in Snappy frame
	$runner "$bin" f < "$TMP/tiny28.bin" > "$TMP/sn_good.frm"
	python3 -c '
import sys
b = bytearray(open(sys.argv[1], "rb").read())
b[14] ^= 0xFF
open(sys.argv[2], "wb").write(b)
' "$TMP/sn_good.frm" "$TMP/sn_bad_crc.frm"
	if $runner "$bin" F < "$TMP/sn_bad_crc.frm" > /dev/null 2>&1; then
		echo "FAIL: [$arch] snappy frame_decompress accepted corrupted CRC32C"
		exit 1
	fi
	# Truncated raw Snappy
	head -c 3 "$TMP/sn.raw" > "$TMP/sn_trunc.raw"
	if $runner "$bin" S < "$TMP/sn_trunc.raw" > /dev/null 2>&1; then
		echo "FAIL: [$arch] snappy decompress accepted truncated input"
		exit 1
	fi
	echo "  [$arch] PASS: Snappy raw & framed round-trips + corrupt CRC32C / truncation rejection."

	# ---- 7C. LZO1X round-trips + negative tests ----
	for f in empty.bin tiny1.bin tiny28.bin rle.bin text.bin big100k.bin rand20k.bin; do
		$runner "$bin" l < "$TMP/$f" > "$TMP/lzo.bin"
		$runner "$bin" L < "$TMP/lzo.bin" > "$TMP/out.bin"
		cmp "$TMP/$f" "$TMP/out.bin"
	done
	# Truncated LZO (missing EOF)
	head -c 5 "$TMP/lzo.bin" > "$TMP/lzo_trunc.bin"
	if $runner "$bin" L < "$TMP/lzo_trunc.bin" > /dev/null 2>&1; then
		echo "FAIL: [$arch] lzo decompress accepted truncated input"
		exit 1
	fi
	# Corrupt LZO offset > written
	printf '\x12A\x40\x10\x11\x00\x00' > "$TMP/lzo_badoff.bin"
	if $runner "$bin" L < "$TMP/lzo_badoff.bin" > /dev/null 2>&1; then
		echo "FAIL: [$arch] lzo decompress accepted out-of-bounds offset"
		exit 1
	fi
	echo "  [$arch] PASS: LZO1X round-trips + corrupt/truncated rejection."

	# ---- 7D. LZVN & LZFSE round-trips + negative tests ----
	for f in empty.bin tiny1.bin tiny28.bin rle.bin text.bin big100k.bin rand20k.bin; do
		$runner "$bin" v < "$TMP/$f" > "$TMP/lzvn.bin"
		$runner "$bin" V < "$TMP/lzvn.bin" > "$TMP/out.bin"
		cmp "$TMP/$f" "$TMP/out.bin"

		$runner "$bin" e < "$TMP/$f" > "$TMP/lzfse.bin"
		$runner "$bin" E < "$TMP/lzfse.bin" > "$TMP/out.bin"
		cmp "$TMP/$f" "$TMP/out.bin"
	done
	# Corrupt LZFSE magic
	printf 'bvx?1234' > "$TMP/lzfse_bad.bin"
	if $runner "$bin" E < "$TMP/lzfse_bad.bin" > /dev/null 2>&1; then
		echo "FAIL: [$arch] lzfse decompress accepted invalid block magic"
		exit 1
	fi
	# Missing LZVN EOS
	printf '\xf3ABC' > "$TMP/lzvn_noeos.bin"
	if $runner "$bin" V < "$TMP/lzvn_noeos.bin" > /dev/null 2>&1; then
		echo "FAIL: [$arch] lzvn_decompress accepted stream without EOS"
		exit 1
	fi
	# Undefined LZVN opcode 0x70
	printf '\x70\x06\x00\x00\x00\x00\x00\x00\x00' > "$TMP/lzvn_udef.bin"
	if $runner "$bin" V < "$TMP/lzvn_udef.bin" > /dev/null 2>&1; then
		echo "FAIL: [$arch] lzvn_decompress accepted undefined opcode 0x70"
		exit 1
	fi
	echo "  [$arch] PASS: LZVN & LZFSE round-trips + corrupt magic/EOS/opcode rejection."
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_suite_for_arch "x86_64" "run_x64" "$TMP/harness_x64"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_suite_for_arch "aarch64" "run_a64" "$TMP/harness_a64"
fi

echo "=== ALL FAST COMPRESSION TESTS PASSED (lz4_frame, snappy, lzo, lzfse) ==="
