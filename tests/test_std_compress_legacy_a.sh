#!/usr/bin/env bash
# tests/test_std_compress_legacy_a.sh — Dual-Arch Verification Suite for Classic/Legacy Compression Modules
# Modules:
#   std/compress/legacy/rle.hydro
#   std/compress/legacy/lzss.hydro
#   std/compress/legacy/lzw.hydro
#   std/compress/legacy/lz78.hydro
#   std/compress/legacy/shannon_fano.hydro
#   std/compress/legacy/adaptive_huffman.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_compress_legacy_a.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_compress_legacy_a.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/legacy/rle.hydro
	std/compress/legacy/lzss.hydro
	std/compress/legacy/lzw.hydro
	std/compress/legacy/lz78.hydro
	std/compress/legacy/shannon_fano.hydro
	std/compress/legacy/adaptive_huffman.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/legacy/rle.hydro" as rle
import "std/compress/legacy/lzss.hydro" as lzss
import "std/compress/legacy/lzw.hydro" as lzw
import "std/compress/legacy/lz78.hydro" as lz78
import "std/compress/legacy/shannon_fano.hydro" as sf
import "std/compress/legacy/adaptive_huffman.hydro" as adaphuff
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
	if grep -vE '^[[:space:]]*//' "$m" | grep -E '\bimport\b' | grep -qv 'std/enc/bitstream\.asm'; then
		echo "FAIL: $m has unexpected non-L1 imports"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI Proof (--no-simd --check-unemitted --std-pin --pin-safe --lint --fmt) ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct 4-ABI check failed on $m"
		exit 1
	fi
	echo "  OK: $m ($(printf '%s\n' "$out" | grep -m1 '# check summary:'))"
done
echo "PASS: all 6 modules passed 4-ABI check with 0 violated, 0 unproven, 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Importing All 6 Modules ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/legacy/rle.hydro" as rle
import "std/compress/legacy/lzss.hydro" as lzss
import "std/compress/legacy/lzw.hydro" as lzw
import "std/compress/legacy/lz78.hydro" as lz78
import "std/compress/legacy/shannon_fano.hydro" as sf
import "std/compress/legacy/adaptive_huffman.hydro" as adaphuff

region text
export function check_ffi_a(
	src: *const u8,
	dst: *u8,
	tga_p: *const rle.TgaRleParams,
	lzss_p: *const lzss.LzssParams
): usize
	local n1: usize, ok1: bool = rle.packbits_compress(src, 64, dst, 256)
	local n2: usize, ok2: bool = rle.packbits_decompress(src, 64, dst, 256)
	local n3: usize, ok3: bool = rle.pcx_compress(src, 64, dst, 256)
	local n4: usize, ok4: bool = rle.pcx_decompress(src, 64, dst, 256)
	local n5: usize, ok5: bool = rle.tga_compress(src, 64, dst, 256)
	local n6: usize, ok6: bool = rle.tga_decompress(src, 64, dst, 256)
	local n7: usize, ok7: bool = rle.tga_compress_bpp(tga_p)
	local n8: usize, ok8: bool = rle.tga_decompress_bpp(tga_p)

	local n9: usize, ok9: bool = lzss.compress(lzss_p)
	local n10: usize, ok10: bool = lzss.decompress(src, 64, dst, 256)
	local n11: usize, ok11: bool = lzss.gba_lz10_compress(lzss_p)
	local n12: usize, ok12: bool = lzss.gba_lz10_decompress(src, 64, dst, 256)
	local n13: usize, ok13: bool = lzss.gba_lz11_compress(lzss_p)
	local n14: usize, ok14: bool = lzss.gba_lz11_decompress(src, 64, dst, 256)

	return n1 + n2 + n3 + n4 + n5 + n6 + n7 + n8 + n9 + n10 + n11 + n12 + n13 + n14
end

export function check_ffi_b(
	src: *const u8,
	dst: *u8,
	lzw_p: *const lzw.LzwParams,
	lz78_p: *const lz78.Lz78Params,
	ah_p: *const adaphuff.AdapHuffParams
): usize
	local s_lzw: usize = lzw.scratch_size()
	local n15: usize, ok15: bool = lzw.compress(lzw_p)
	local n16: usize, ok16: bool = lzw.decompress(lzw_p)

	local s_lz78: usize = lz78.scratch_size()
	local n17: usize, ok17: bool = lz78.compress(lz78_p)
	local n18: usize, ok18: bool = lz78.decompress(lz78_p)

	local n19: usize, ok19: bool = sf.compress(src, 64, dst, 256)
	local n20: usize, ok20: bool = sf.decompress(src, 64, dst, 256)

	local s_ah: usize = adaphuff.scratch_size()
	local n21: usize, ok21: bool = adaphuff.compress(ah_p)
	local n22: usize, ok22: bool = adaphuff.decompress(ah_p)

	return n15 + n16 + n17 + n18 + n19 + n20 + n21 + n22 + s_lzw + s_lz78 + s_ah
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	printf '%s\n' "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for all 6 modules!"
fi

echo "=== 4. Build Dual-Arch Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/bitstream.hydro" as bs
import "std/compress/legacy/rle.hydro" as rle
import "std/compress/legacy/lzss.hydro" as lzss
import "std/compress/legacy/lzw.hydro" as lzw
import "std/compress/legacy/lz78.hydro" as lz78
import "std/compress/legacy/shannon_fano.hydro" as sf
import "std/compress/legacy/adaptive_huffman.hydro" as adaphuff

BASE = 0x400000
org BASE

IN_CAP      = 131072
OUT_CAP     = 131072
SCRATCH_CAP = 1048576
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit bs.text
emit rle.text
emit lzss.text
emit lzw.text
emit lz78.text
emit sf.text
emit adaphuff.text

// CLI: harness <mode_char> [param_byte] [cap_override_digit]
// Modes:
//   'a' = rle.packbits_compress       'A' = rle.packbits_decompress
//   'b' = rle.pcx_compress            'B' = rle.pcx_decompress
//   'c' = rle.tga_compress            'C' = rle.tga_decompress
//   'd' = rle.tga_compress_bpp        'D' = rle.tga_decompress_bpp   (param = bpp '0'..'5')
//   'e' = lzss.compress               'E' = lzss.decompress
//   'f' = lzss.gba_lz10_compress      'F' = lzss.gba_lz10_decompress
//   'g' = lzss.gba_lz11_compress      'G' = lzss.gba_lz11_decompress
//   'h' = lzw.compress UNIX           'H' = lzw.decompress UNIX      (param = '0'->16, '9'->9)
//   'i' = lzw.compress GIF            'I' = lzw.decompress GIF       (param = '8'->8, '2'->2)
//   'j' = lzw.compress TIFF           'J' = lzw.decompress TIFF
//   'k' = lzw.compress PDF            'K' = lzw.decompress PDF       (param = '0' or '1')
//   'l' = lz78.compress               'L' = lz78.decompress
//   'm' = sf.compress                 'M' = sf.decompress
//   'n' = ah.compress                 'N' = ah.decompress
// If argv[3] == 'S', override dst_cap = 4 (for overflow rejection tests).

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_mode @ abi.s0, s_inlen @ abi.s1, s_in @ abi.s2, s_out @ abi.s3, s_scr @ abi.s4

		// Linux initial stack: [sp]=argc, [sp+16]=argv[1], [sp+24]=argv[2], [sp+32]=argv[3]
		if_arch x86
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
			mov @a2, [rsp + 24]
			mov @a3, [rsp + 32]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
			ldr @a2, [sp, #24]
			ldr @a3, [sp, #32]
		end
		if t0 <u 2 then
			a0 = 1
			sys_trap sys.SYS_EXIT
		end
		s_mode = mem8[t1]

		frame locals(param_val: u64, dcap: u64, tga_p: rle.TgaRleParams, lzss_p: lzss.LzssParams, lzw_p: lzw.LzwParams, lz78_p: lz78.Lz78Params, ah_p: adaphuff.AdapHuffParams), align 16
			// Parse optional param in argv[2][0] - '0'
			if t0 >=u 3 then
				a1 = mem8[a2]
				a1 -= 48
			else
				a1 = 0
			end
			mem64[stack + frame.param_val] = a1

			// Parse optional small dst_cap override in argv[3][0] == 'S'
			movi @a1, OUT_CAP
			if t0 >=u 4 then
				t1 = mem8[a3]
				if t1 == 83 then
					a1 = 4
				end
			end
			mem64[stack + frame.dcap] = a1

			addr.near @s_in, bss_base
			movi @t0, IN_CAP
			s_out := s_in
			s_out += t0
			movi @t0, OUT_CAP
			s_scr := s_out
			s_scr += t0

			// Read all of stdin into s_in
			s_inlen = 0
		.rd_loop:
			movi @t0, IN_CAP
			t0 -= s_inlen
			if t0 == 0 then
				goto .rd_done
			end
			a0 = 0
			a1 := s_in
			a1 += s_inlen
			a2 := t0
			sys_trap sys.SYS_READ
			if r0 <=s 0 then
				goto .rd_done
			end
			s_inlen += r0
			goto .rd_loop

		.rd_done:
			// Dispatch by s_mode
			if s_mode == 97 then // 'a' packbits_compress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.packbits_compress
				goto .finish
			elseif s_mode == 65 then // 'A' packbits_decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.packbits_decompress
				goto .finish
			elseif s_mode == 98 then // 'b' pcx_compress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.pcx_compress
				goto .finish
			elseif s_mode == 66 then // 'B' pcx_decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.pcx_decompress
				goto .finish
			elseif s_mode == 99 then // 'c' tga_compress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.tga_compress
				goto .finish
			elseif s_mode == 67 then // 'C' tga_decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke rle.tga_decompress
				goto .finish
			elseif s_mode == 100 then // 'd' tga_compress_bpp
				mem64[stack + frame.tga_p + rle.TgaRleParams.src] = s_in
				mem64[stack + frame.tga_p + rle.TgaRleParams.src_len] = s_inlen
				mem64[stack + frame.tga_p + rle.TgaRleParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.tga_p + rle.TgaRleParams.dst_cap] = t0
				t0 = mem64[stack + frame.param_val]
				mem32[stack + frame.tga_p + rle.TgaRleParams.bpp] = t0
				addr_stack @a0, frame.tga_p
				invoke rle.tga_compress_bpp
				goto .finish
			elseif s_mode == 68 then // 'D' tga_decompress_bpp
				mem64[stack + frame.tga_p + rle.TgaRleParams.src] = s_in
				mem64[stack + frame.tga_p + rle.TgaRleParams.src_len] = s_inlen
				mem64[stack + frame.tga_p + rle.TgaRleParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.tga_p + rle.TgaRleParams.dst_cap] = t0
				t0 = mem64[stack + frame.param_val]
				mem32[stack + frame.tga_p + rle.TgaRleParams.bpp] = t0
				addr_stack @a0, frame.tga_p
				invoke rle.tga_decompress_bpp
				goto .finish
			elseif s_mode == 101 then // 'e' lzss.compress
				mem64[stack + frame.lzss_p + lzss.LzssParams.src] = s_in
				mem64[stack + frame.lzss_p + lzss.LzssParams.src_len] = s_inlen
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst_cap] = t0
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch_len] = t0
				addr_stack @a0, frame.lzss_p
				invoke lzss.compress
				goto .finish
			elseif s_mode == 69 then // 'E' lzss.decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke lzss.decompress
				goto .finish
			elseif s_mode == 102 then // 'f' gba_lz10_compress
				mem64[stack + frame.lzss_p + lzss.LzssParams.src] = s_in
				mem64[stack + frame.lzss_p + lzss.LzssParams.src_len] = s_inlen
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst_cap] = t0
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch_len] = t0
				addr_stack @a0, frame.lzss_p
				invoke lzss.gba_lz10_compress
				goto .finish
			elseif s_mode == 70 then // 'F' gba_lz10_decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke lzss.gba_lz10_decompress
				goto .finish
			elseif s_mode == 103 then // 'g' gba_lz11_compress
				mem64[stack + frame.lzss_p + lzss.LzssParams.src] = s_in
				mem64[stack + frame.lzss_p + lzss.LzssParams.src_len] = s_inlen
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.lzss_p + lzss.LzssParams.dst_cap] = t0
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.lzss_p + lzss.LzssParams.scratch_len] = t0
				addr_stack @a0, frame.lzss_p
				invoke lzss.gba_lz11_compress
				goto .finish
			elseif s_mode == 71 then // 'G' gba_lz11_decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke lzss.gba_lz11_decompress
				goto .finish
			elseif s_mode == 104 then // 'h' lzw.compress UNIX
				t1 = lzw.Variant.UNIX
				goto .do_lzw_c
			elseif s_mode == 72 then // 'H' lzw.decompress UNIX
				t1 = lzw.Variant.UNIX
				goto .do_lzw_d
			elseif s_mode == 105 then // 'i' lzw.compress GIF
				t1 = lzw.Variant.GIF
				goto .do_lzw_c
			elseif s_mode == 73 then // 'I' lzw.decompress GIF
				t1 = lzw.Variant.GIF
				goto .do_lzw_d
			elseif s_mode == 106 then // 'j' lzw.compress TIFF
				t1 = lzw.Variant.TIFF
				goto .do_lzw_c
			elseif s_mode == 74 then // 'J' lzw.decompress TIFF
				t1 = lzw.Variant.TIFF
				goto .do_lzw_d
			elseif s_mode == 107 then // 'k' lzw.compress PDF
				t1 = lzw.Variant.PDF
				goto .do_lzw_c
			elseif s_mode == 75 then // 'K' lzw.decompress PDF
				t1 = lzw.Variant.PDF
				goto .do_lzw_d
			elseif s_mode == 108 then // 'l' lz78.compress
				mem64[stack + frame.lz78_p + lz78.Lz78Params.src] = s_in
				mem64[stack + frame.lz78_p + lz78.Lz78Params.src_len] = s_inlen
				mem64[stack + frame.lz78_p + lz78.Lz78Params.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.lz78_p + lz78.Lz78Params.dst_cap] = t0
				mem64[stack + frame.lz78_p + lz78.Lz78Params.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.lz78_p + lz78.Lz78Params.scratch_len] = t0
				addr_stack @a0, frame.lz78_p
				invoke lz78.compress
				goto .finish
			elseif s_mode == 76 then // 'L' lz78.decompress
				mem64[stack + frame.lz78_p + lz78.Lz78Params.src] = s_in
				mem64[stack + frame.lz78_p + lz78.Lz78Params.src_len] = s_inlen
				mem64[stack + frame.lz78_p + lz78.Lz78Params.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.lz78_p + lz78.Lz78Params.dst_cap] = t0
				mem64[stack + frame.lz78_p + lz78.Lz78Params.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.lz78_p + lz78.Lz78Params.scratch_len] = t0
				addr_stack @a0, frame.lz78_p
				invoke lz78.decompress
				goto .finish
			elseif s_mode == 109 then // 'm' sf.compress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke sf.compress
				goto .finish
			elseif s_mode == 77 then // 'M' sf.decompress
				a0 := s_in
				a1 := s_inlen
				a2 := s_out
				a3 = mem64[stack + frame.dcap]
				invoke sf.decompress
				goto .finish
			elseif s_mode == 110 then // 'n' adaphuff.compress
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.src] = s_in
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.src_len] = s_inlen
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.dst_cap] = t0
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.scratch_len] = t0
				addr_stack @a0, frame.ah_p
				invoke adaphuff.compress
				goto .finish
			elseif s_mode == 78 then // 'N' adaphuff.decompress
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.src] = s_in
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.src_len] = s_inlen
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.dst] = s_out
				t0 = mem64[stack + frame.dcap]
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.dst_cap] = t0
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.scratch] = s_scr
				movi @t0, SCRATCH_CAP
				mem64[stack + frame.ah_p + adaphuff.AdapHuffParams.scratch_len] = t0
				addr_stack @a0, frame.ah_p
				invoke adaphuff.decompress
				goto .finish
			end
			a0 = 3
			sys_trap sys.SYS_EXIT

		.do_lzw_c:
			mem64[stack + frame.lzw_p + lzw.LzwParams.src] = s_in
			mem64[stack + frame.lzw_p + lzw.LzwParams.src_len] = s_inlen
			mem64[stack + frame.lzw_p + lzw.LzwParams.dst] = s_out
			t0 = mem64[stack + frame.dcap]
			mem64[stack + frame.lzw_p + lzw.LzwParams.dst_cap] = t0
			mem64[stack + frame.lzw_p + lzw.LzwParams.scratch] = s_scr
			movi @t0, SCRATCH_CAP
			mem64[stack + frame.lzw_p + lzw.LzwParams.scratch_len] = t0
			mem32[stack + frame.lzw_p + lzw.LzwParams.variant] = t1
			t0 = mem64[stack + frame.param_val]
			mem32[stack + frame.lzw_p + lzw.LzwParams.param] = t0
			addr_stack @a0, frame.lzw_p
			invoke lzw.compress
			goto .finish

		.do_lzw_d:
			mem64[stack + frame.lzw_p + lzw.LzwParams.src] = s_in
			mem64[stack + frame.lzw_p + lzw.LzwParams.src_len] = s_inlen
			mem64[stack + frame.lzw_p + lzw.LzwParams.dst] = s_out
			t0 = mem64[stack + frame.dcap]
			mem64[stack + frame.lzw_p + lzw.LzwParams.dst_cap] = t0
			mem64[stack + frame.lzw_p + lzw.LzwParams.scratch] = s_scr
			movi @t0, SCRATCH_CAP
			mem64[stack + frame.lzw_p + lzw.LzwParams.scratch_len] = t0
			mem32[stack + frame.lzw_p + lzw.LzwParams.variant] = t1
			t0 = mem64[stack + frame.param_val]
			mem32[stack + frame.lzw_p + lzw.LzwParams.param] = t0
			addr_stack @a0, frame.lzw_p
			invoke lzw.decompress
			goto .finish

		.finish:
			// r0 = out_len, r1 = ok
			t1 := r1
			t0 := r0
			if t1 == 0 then
				a0 = 2
				sys_trap sys.SYS_EXIT
			end
			// Write t0 bytes from s_out to stdout
			s_inlen := t0
			s_mode = 0
		.wr_loop:
			if s_mode >=u s_inlen then
				a0 = 0
				sys_trap sys.SYS_EXIT
			end
			a0 = 1
			a1 := s_out
			a1 += s_mode
			a2 := s_inlen
			a2 -= s_mode
			sys_trap sys.SYS_WRITE
			if r0 <=s 0 then
				a0 = 4
				sys_trap sys.SYS_EXIT
			end
			s_mode += r0
			goto .wr_loop
		end
	end

file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: built both harness_x64 and harness_a64!"

echo "=== 5. Run Dual-Arch Runtime Verification Suite (All 6 Modules) ==="
run_suite_for_bin() {
	local arch="$1"
	local runner="$2"
	local bin="$3"
	echo "--- Testing $arch ($bin) ---"
	python3 - "$runner" "$bin" <<'PYEOF'
import subprocess, sys, struct

runner = sys.argv[1]
bin_path = sys.argv[2]

def run(mode, data, param=None, small_cap=False):
    cmd = ([runner] if runner else []) + [bin_path, mode]
    if param is not None or small_cap:
        cmd.append(param if param is not None else "0")
    if small_cap:
        cmd.append("S")
    p = subprocess.run(cmd, input=data, capture_output=True)
    return p.returncode, p.stdout

def must_ok(mode, data, param=None):
    rc, out = run(mode, data, param)
    assert rc == 0, f"mode={mode} param={param} failed with rc={rc}"
    return out

def must_fail(mode, data, param=None, small_cap=False):
    rc, out = run(mode, data, param, small_cap=small_cap)
    assert rc == 2, f"mode={mode} param={param} small_cap={small_cap} expected rc=2, got rc={rc} len={len(out)}"

english = (
    b"To be, or not to be, that is the question: Whether 'tis nobler in the mind to suffer "
    b"The slings and arrows of outrageous fortune, Or to take arms against a sea of troubles, "
    b"And by opposing end them. To die, to sleep; No more; and by a sleep to say we end "
    b"The heart-ache and the thousand natural shocks That flesh is heir to! "
) * 6  # ~1900 bytes of real English prose

# =====================================================================
# 1. rle.asm: PackBits, PCX RLE, TGA RLE (1..4 bpp)
# =====================================================================
# Official Wikipedia PackBits vector:
pb_plain = bytes.fromhex("AA AA AA 80 00 2A AA AA AA AA 80 00 2A 22 AA AA AA AA AA AA AA AA AA AA")
pb_wiki  = bytes.fromhex("FE AA 02 80 00 2A FD AA 03 80 00 2A 22 F7 AA")
pb_enc = must_ok("a", pb_plain)
assert pb_enc == pb_wiki, f"PackBits Wiki mismatch:\n  got: {pb_enc.hex()}\n  exp: {pb_wiki.hex()}"
assert must_ok("A", pb_wiki) == pb_plain
# PackBits 0x80 NOP handling:
assert must_ok("A", bytes.fromhex("80 80 FE 41 80 00 42 80")) == b"AAAB"
assert must_ok("A", bytes.fromhex("80 80 80")) == b""
# Edge cases & rejections:
for sample in [b"", b"X", b"Z" * 300, bytes(range(256)), english]:
    enc = must_ok("a", sample)
    assert must_ok("A", enc) == sample
must_fail("A", b"\x02AB")       # truncated literal
must_fail("A", b"\xFE")         # truncated replicate
must_fail("A", pb_wiki, small_cap=True)

# PCX RLE:
for sample in [b"", b"A", b"\xC0", b"\xFF" * 150, bytes(range(256)), b"A" * 200 + b"\xC5\xD0\xFF" + english]:
    enc = must_ok("b", sample)
    assert must_ok("B", enc) == sample
assert len(must_ok("b", b"\xC5" * 150)) < 20
must_fail("B", b"\xC5")         # truncated run value
must_fail("B", b"\xFF\x41", small_cap=True)

# TGA RLE (1-byte + 1/2/3/4 bpp):
for sample in [b"", b"Q", b"R" * 300, bytes(range(256)), english]:
    enc = must_ok("c", sample)
    assert must_ok("C", enc) == sample
for bpp in [1, 2, 3, 4]:
    pix_a = bytes([0x11, 0x22, 0x33, 0x44][:bpp])
    pix_b = bytes([0xAA, 0xBB, 0xCC, 0xDD][:bpp])
    pix_c = bytes([0x01, 0x02, 0x03, 0x04][:bpp])
    img = pix_a * 50 + pix_b + pix_c + pix_a + pix_b * 140 + pix_c * 3
    enc = must_ok("d", img, str(bpp))
    assert len(enc) < len(img) // 2, f"TGA bpp={bpp} did not compress: {len(enc)} vs {len(img)}"
    assert must_ok("D", enc, str(bpp)) == img
must_fail("d", b"ABCD", "0")     # invalid bpp=0
must_fail("d", b"ABCD", "5")     # invalid bpp=5
must_fail("d", b"ABCD", "3")     # len=4 not multiple of bpp=3
must_fail("D", b"\x85\x11\x22", "4")  # truncated 4bpp RLE pixel
must_fail("D", b"\x02\x11\x22", "2")  # truncated 2bpp raw packet

# =====================================================================
# 2. lzss.asm: Classic LZSS + GBA LZ10 + NDS LZ11
# =====================================================================
for sample in [b"", b"A", b"A" * 200, b"ABCD" * 80, bytes(range(256)), english]:
    enc = must_ok("e", sample)
    assert must_ok("E", enc) == sample
assert len(must_ok("e", english)) < len(english) * 0.65
must_fail("E", b"\x00\x00\x00")           # OOB back-reference at op=0
must_fail("E", b"\x00\x01")               # truncated match
must_fail("E", must_ok("e", english), small_cap=True)

# GBA LZ10:
for sample in [b"", b"A", b"B" * 300, b"GBA_BIOS_LZ10!" * 50, english]:
    enc = must_ok("f", sample)
    assert enc[0] == 0x10 and (enc[1] | (enc[2] << 8) | (enc[3] << 16)) == len(sample)
    assert must_ok("F", enc) == sample
assert len(must_ok("f", english)) < len(english) * 0.65
must_fail("F", b"\x11\x01\x00\x00\x00A")  # wrong magic
must_fail("F", b"\x10\x05\x00\x00\x00A")  # truncated
must_fail("F", b"\x10\x05\x00\x00\x80\x00\x00")  # OOB disp at op=0
must_fail("F", must_ok("f", english), small_cap=True)

# NDS/3DS LZ11 (including 600-byte RLE overlap -> 4-byte extended match!):
for sample in [b"", b"A", b"C" * 600, b"NDS_LZ11_EXT!" * 60, english]:
    enc = must_ok("g", sample)
    assert enc[0] == 0x11 and (enc[1] | (enc[2] << 8) | (enc[3] << 16)) == len(sample)
    assert must_ok("G", enc) == sample
enc_600 = must_ok("g", b"C" * 600)
assert len(enc_600) <= 16, f"LZ11 600x'C' should compress to <=16B, got {len(enc_600)}B"
assert len(must_ok("g", english)) < len(english) * 0.65
must_fail("G", b"\x10\x01\x00\x00\x00A")  # wrong magic
must_fail("G", b"\x11\x0A\x00\x00\x80\x10\x00")  # truncated 4-byte match
must_fail("G", must_ok("g", english), small_cap=True)

# =====================================================================
# 3. lzw.asm: UNIX .Z, GIF, TIFF, PDF (early_change 0 & 1)
# =====================================================================
# UNIX .Z (default 16-bit + 9-bit forced clear-code & 8-code group alignment!):
for p_ch in ["0", "9"]:
    for sample in [b"", b"X", b"A" * 500, english, bytes(range(256)) * 6]:
        enc = must_ok("h", sample, p_ch)
        assert enc[:2] == b"\x1F\x9D", f"UNIX .Z bad magic: {enc[:3].hex()}"
        exp_bits = 16 if p_ch == "0" else 9
        assert enc[2] == (0x80 | exp_bits), f"UNIX .Z flags={enc[2]:#x}"
        assert must_ok("H", enc, p_ch) == sample
assert len(must_ok("h", english, "0")) < len(english) * 0.55
must_fail("H", b"\x1F\x9E\x90")           # bad magic
must_fail("H", b"\x1F\x9D\x88")           # invalid max_bits=8
must_fail("H", b"\x1F\x9D\x90\xFF\x01")   # invalid code 511 > next_code (257)
must_fail("H", must_ok("h", english, "0"), "0", small_cap=True)
# GIF LZW (8-bit + 2-bit 4-color palette):
for sample in [b"", b"A", b"A" * 300, english, bytes(range(256)) * 4]:
    enc = must_ok("i", sample, "8")
    assert must_ok("I", enc, "8") == sample
assert len(must_ok("i", english, "8")) < len(english) * 0.55
gif_4col = bytes([i % 4 for i in range(500)]) + bytes([0] * 200 + [3] * 100)
enc_g2 = must_ok("i", gif_4col, "2")
assert len(enc_g2) < len(gif_4col) * 0.4
assert must_ok("I", enc_g2, "2") == gif_4col
must_fail("I", b"", "8")                  # empty/missing EOI
must_fail("I", must_ok("i", english, "8")[:-2], "8")  # truncated missing EOI
must_fail("I", must_ok("i", english, "8"), "8", small_cap=True)

# TIFF LZW (MSB + early_change=1):
for sample in [b"", b"A", b"T" * 400, english, bytes(range(256)) * 6]:
    enc = must_ok("j", sample)
    assert must_ok("J", enc) == sample
assert len(must_ok("j", english)) < len(english) * 0.55
must_fail("J", must_ok("j", english)[:-2])
must_fail("J", must_ok("j", english), small_cap=True)

# PDF LZW (MSB + early_change=0 and early_change=1):
for ec in ["0", "1"]:
    for sample in [b"", b"A", b"P" * 400, english, bytes(range(256)) * 6]:
        enc = must_ok("k", sample, ec)
        assert must_ok("K", enc, ec) == sample
    assert len(must_ok("k", english, ec)) < len(english) * 0.55
must_fail("K", must_ok("k", english, "1")[:-2], "1")

# =====================================================================
# 4. lz78.asm: Classic LZ78
# =====================================================================
for sample in [b"", b"A", b"Q" * 300, b"ABABABABABAB", bytes(range(256)), english]:
    enc = must_ok("l", sample)
    assert must_ok("L", enc) == sample
enc_lz78 = must_ok("l", english)
assert len(enc_lz78) < len(english) * 0.80, f"LZ78 ratio: {len(enc_lz78)} / {len(english)}"
must_fail("L", b"\x01")                   # truncated
must_fail("L", enc_lz78[:-1])             # truncated
must_fail("L", enc_lz78, small_cap=True)

# =====================================================================
# 5. shannon_fano.asm: Classic Shannon-Fano (1949)
# =====================================================================
for sample in [b"", b"A", b"X" * 150, b"AAABBC", bytes(range(256)), english]:
    enc = must_ok("m", sample)
    assert must_ok("M", enc) == sample
assert len(must_ok("m", b"X" * 150)) == 9  # single-symbol header only!
assert len(must_ok("m", english)) < len(english) * 0.70
must_fail("M", b"XX\x05\x00\x00\x00\x00\x41\x00")  # bad magic
must_fail("M", b"SF\x05\x00\x00\x00\x01\x41\x02\x42\x02")  # Kraft sum = 0.5 != 1
must_fail("M", must_ok("m", english)[:-2])  # truncated bitstream
must_fail("M", must_ok("m", english), small_cap=True)

# =====================================================================
# 6. adaptive_huffman.asm: Vitter (Algorithm Lambda) Adaptive Huffman
# =====================================================================
for sample in [b"", b"A", b"Y" * 150, b"abracadabra", bytes(range(256)) * 2, english]:
    enc = must_ok("n", sample)
    assert must_ok("N", enc) == sample
assert len(must_ok("n", b"Y" * 150)) < 35
assert len(must_ok("n", english)) < len(english) * 0.65
must_fail("N", b"\x05\x00\x00")            # truncated header
must_fail("N", must_ok("n", english)[:-2]) # truncated bitstream
must_fail("N", must_ok("n", english), small_cap=True)

print(f"ALL 6 LEGACY COMPRESSION MODULES PASSED ON {bin_path}!")
PYEOF
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "x86_64" ]; then
		run_suite_for_bin "x86_64 (native)" "" "$TMP/harness_x64"
	else
		run_suite_for_bin "x86_64 (qemu)" "$X64_QEMU" "$TMP/harness_x64"
	fi
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "aarch64" ]; then
		run_suite_for_bin "aarch64 (native)" "" "$TMP/harness_a64"
	else
		run_suite_for_bin "aarch64 (qemu)" "$A64_QEMU" "$TMP/harness_a64"
	fi
else
	echo "WARN: AArch64 runner unavailable; skipping runtime aarch64 execution"
fi

echo "=== ALL TESTS PASSED: test_std_compress_legacy_a.sh ==="
