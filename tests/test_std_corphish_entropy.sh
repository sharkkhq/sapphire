#!/usr/bin/env bash
# tests/test_std_corphish_entropy.sh — Dual-Arch Verification Suite for std/compress/corphish/entropy.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
MOD="std/compress/corphish/entropy.hydro"
TMP="$(mktemp -d /tmp/opencode/test_std_corphish_entropy.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_corphish_entropy.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/corphish/entropy.hydro" as ent
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: $MOD contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -q 'abi\.s5'; then
	echo "FAIL: $MOD touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on all 4 ABIs; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$MOD" 2>&1)
printf '%s\n' "$out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out"
	echo "FAIL: direct 4-ABI check failed on $MOD"
	exit 1
fi
echo "PASS: direct 4-ABI proof + lint + fmt passed with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs (rans + entropy) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/enc/rans.hydro" as rans
import "std/compress/corphish/entropy.hydro" as ent

org 0x400000

emit rans.text
emit ent.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/corphish/entropy.hydro" as ent

region text
export function check_entropy_ffi(
	ep: *const ent.EntropyEncParams,
	dp: *const ent.EntropyDecParams
): usize
	local es: usize = ent.enc_scratch_size(65536)
	local ds: usize = ent.dec_scratch_size()
	local n1, ok1 = ent.encode_mode(ep, 2)
	local n2, ok2 = ent.encode_best(ep)
	local n3, ok3 = ent.decode(dp)
	if ok1 and ok2 and ok3 then
		return es + ds + n1 + n2 + n3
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
	echo "PASS: Hydro FFI check passed."
fi

echo "=== 5. Build Dual-Arch Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/rans.hydro" as rans
import "std/compress/corphish/entropy.hydro" as ent

BASE = 0x400000
org BASE

IN_CAP      = 262144
OUT_CAP     = 262144
SCRATCH_CAP = 393216
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit rans.text
emit ent.text

// Modes (argv[1][0]):
//   '0'..'4' : encode_mode(p, mode)
//   'b'      : encode_best(p) with allowed_modes = 0x1F
//   'd'      : decode(p) single stream + verify exact consumption & ENT_RAW zero-copy!
//   'm'      : decode(p) loop back-to-back multi-stream until EOF
//   'l'      : decode(p) with max_raw_len = 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let in_p @ abi.s0, in_n @ abi.s1, out_p @ abi.s2, scr_p @ abi.s3, mch @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		// Read argv[1][0] from initial Linux stack: [sp]=argc, [sp+8]=argv[0], [sp+16]=argv[1]
		if_arch x86_64
			mov @in_p, rsp
		elseif_arch aarch64
			mov @in_p, sp
		end
		t0 = mem64[in_p]
		if t0 <u 2 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end
		in_p = mem64[in_p + 16]
		mch = mem8[in_p]

		// Read all of stdin into in_buf (bss_base)
		addr.near @in_p, bss_base
		in_n = 0
		movi @out_p, IN_CAP
		while in_n <u out_p do
			a0 = 0
			a1 := in_p
			a1 += in_n
			a2 := out_p
			a2 -= in_n
			sys_trap sys.SYS_READ
			if r0 <=s 0 then
				break
			end
			in_n += r0
		end

		// in_p = in_buf, in_n = in_len, mch = mode_char
		// out_buf = bss_base + IN_CAP, scratch = bss_base + IN_CAP + OUT_CAP
		frame locals(ep: u64[7], dp: u64[8], out_ptr: u64, out_len: u64, pos: u64), align 16
			addr.near @out_p, bss_base
			movi @t0, IN_CAP
			out_p += t0
			scr_p := out_p
			movi @t0, OUT_CAP
			scr_p += t0

			if mch == 'd' then
				addr_stack @a0, frame.dp
				mem64[a0 + ent.EntropyDecParams.src] = in_p
				mem64[a0 + ent.EntropyDecParams.src_len] = in_n
				mem64[a0 + ent.EntropyDecParams.dst] = out_p
				movi @t0, OUT_CAP
				mem64[a0 + ent.EntropyDecParams.max_raw_len] = t0
				mem64[a0 + ent.EntropyDecParams.scratch] = scr_p
				movi @t0, SCRATCH_CAP
				mem64[a0 + ent.EntropyDecParams.scratch_len] = t0
				addr_stack @t0, frame.out_ptr
				mem64[a0 + ent.EntropyDecParams.out_ptr] = t0
				addr_stack @t0, frame.out_len
				mem64[a0 + ent.EntropyDecParams.out_raw_len] = t0

				invoke ent.decode
				if r1 == 0 then
					a0 = 1
					sys_trap sys.SYS_EXIT
				end
				if r0 ~= in_n then
					a0 = 3
					sys_trap sys.SYS_EXIT
				end

				// Verify ZERO-COPY when mode byte == ENT_RAW (0)
				t0 = mem8[in_p]
				t1 = mem64[stack + frame.out_ptr]
				if t0 == ent.ENT_RAW then
					if t1 <u in_p then
						a0 = 42
						sys_trap sys.SYS_EXIT
					end
					t0 := in_p
					t0 += in_n
					if t1 >u t0 then
						a0 = 42
						sys_trap sys.SYS_EXIT
					end
				end

				// Write *out_ptr[0..*out_len] to stdout
				out_p := t1
				scr_p = mem64[stack + frame.out_len]
				t1 = 0
				while t1 <u scr_p do
					a0 = 1
					a1 := out_p
					a1 += t1
					a2 := scr_p
					a2 -= t1
					sys_trap sys.SYS_WRITE
					if r0 <=s 0 then
						a0 = 4
						sys_trap sys.SYS_EXIT
					end
					t1 += r0
				end
			elseif mch == 'l' then
				addr_stack @a0, frame.dp
				mem64[a0 + ent.EntropyDecParams.src] = in_p
				mem64[a0 + ent.EntropyDecParams.src_len] = in_n
				mem64[a0 + ent.EntropyDecParams.dst] = out_p
				t0 = 16
				mem64[a0 + ent.EntropyDecParams.max_raw_len] = t0
				mem64[a0 + ent.EntropyDecParams.scratch] = scr_p
				movi @t0, SCRATCH_CAP
				mem64[a0 + ent.EntropyDecParams.scratch_len] = t0
				addr_stack @t0, frame.out_ptr
				mem64[a0 + ent.EntropyDecParams.out_ptr] = t0
				addr_stack @t0, frame.out_len
				mem64[a0 + ent.EntropyDecParams.out_raw_len] = t0

				invoke ent.decode
				if r1 == 0 then
					a0 = 1
					sys_trap sys.SYS_EXIT
				end
			elseif mch == 'm' then
				t0 = 0
				mem64[stack + frame.pos] = t0
				while t0 <u in_n do
					addr_stack @a0, frame.dp
					t1 := in_p
					t1 += t0
					mem64[a0 + ent.EntropyDecParams.src] = t1
					t1 := in_n
					t1 -= t0
					mem64[a0 + ent.EntropyDecParams.src_len] = t1
					mem64[a0 + ent.EntropyDecParams.dst] = out_p
					movi @t1, OUT_CAP
					mem64[a0 + ent.EntropyDecParams.max_raw_len] = t1
					mem64[a0 + ent.EntropyDecParams.scratch] = scr_p
					movi @t1, SCRATCH_CAP
					mem64[a0 + ent.EntropyDecParams.scratch_len] = t1
					addr_stack @t1, frame.out_ptr
					mem64[a0 + ent.EntropyDecParams.out_ptr] = t1
					addr_stack @t1, frame.out_len
					mem64[a0 + ent.EntropyDecParams.out_raw_len] = t1

					invoke ent.decode
					if r1 == 0 then
						a0 = 1
						sys_trap sys.SYS_EXIT
					end
					t0 = mem64[stack + frame.pos]
					t0 += r0
					mem64[stack + frame.pos] = t0

					// Write decoded slice to stdout
					mch = mem64[stack + frame.out_ptr]
					t1 = mem64[stack + frame.out_len]
					a3 = 0
					while a3 <u t1 do
						a0 = 1
						a1 := mch
						a1 += a3
						a2 := t1
						a2 -= a3
						sys_trap sys.SYS_WRITE
						if r0 <=s 0 then
							a0 = 4
							sys_trap sys.SYS_EXIT
						end
						a3 += r0
					end
					t0 = mem64[stack + frame.pos]
				end
			else
				// Encode modes: '0'..'4' or 'b'
				addr_stack @a0, frame.ep
				mem64[a0 + ent.EntropyEncParams.src] = in_p
				mem64[a0 + ent.EntropyEncParams.src_len] = in_n
				mem64[a0 + ent.EntropyEncParams.dst] = out_p
				movi @t0, OUT_CAP
				mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
				mem64[a0 + ent.EntropyEncParams.scratch] = scr_p
				movi @t0, SCRATCH_CAP
				mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
				t0 = 31
				mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0

				if mch == 'b' then
					invoke ent.encode_best
				else
					a1 := mch
					a1 -= '0'
					invoke ent.encode_mode
				end

				if r1 == 0 then
					a0 = 1
					sys_trap sys.SYS_EXIT
				end

				// Write encoded bytes to stdout
				scr_p := r0
				t1 = 0
				while t1 <u scr_p do
					a0 = 1
					a1 := out_p
					a1 += t1
					a2 := scr_p
					a2 -= t1
					sys_trap sys.SYS_WRITE
					if r0 <=s 0 then
						a0 = 4
						sys_trap sys.SYS_EXIT
					end
					t1 += r0
				end
			end
		end

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

align 16
file_end:
bss_base = (file_end + 4095) & ~4095
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"

echo "=== 6. Dual-Arch Runtime Vectors, Edge Lengths, Distributions & Adversarial Rejections ==="
python3 - "$TMP/harness_x64" "$TMP/harness_a64" "$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)" <<'PYEOF'
import os, sys, subprocess

bin_x64, bin_a64, qemu_a64 = sys.argv[1], sys.argv[2], sys.argv[3]
runners = [("x86_64", [bin_x64])]
if qemu_a64:
    runners.append(("aarch64", [qemu_a64, bin_a64]))
else:
    print("WARN: qemu-aarch64 not found; running x86_64 native only")

def run_cmd(cmd_prefix, mode, data):
    p = subprocess.run(cmd_prefix + [mode], input=data, capture_output=True)
    return p.returncode, p.stdout

def assert_roundtrip(name, cmd_prefix, mode, data, check_mode_byte=None):
    rc, enc = run_cmd(cmd_prefix, mode, data)
    assert rc == 0, f"[{name}] encode mode={mode} failed rc={rc}"
    if check_mode_byte is not None:
        assert len(enc) >= 2 and enc[0] == check_mode_byte, f"[{name}] expected mode byte {check_mode_byte}, got {enc[:4]!r}"
    rc2, dec = run_cmd(cmd_prefix, "d", enc)
    assert rc2 == 0, f"[{name}] decode failed rc={rc2} (enc len={len(enc)}, hdr={enc[:16].hex()})"
    assert dec == data, f"[{name}] mismatch: dec len={len(dec)} vs raw len={len(data)}"
    return enc

# Build test corpora
english = (
    b"The quick brown fox jumps over the lazy dog. "
    b"Corphish is Sapphire's freestanding clean-room multi-tier compression family "
    b"spanning the full Ratio vs Decode Speed Pareto frontier with a single unified framing format. "
    b"Canonical Huffman with 4-way round-robin bitstreams and 4/8-way interleaved rANS provide "
    b"near-Shannon-limit compression ratios while keeping decode tables compact and O(1). "
) * 16  # ~6 KiB prose

# Fibonacci-skewed histogram (> 11-bit unconstrained Huffman depth: 18 symbols, Fib(1..18))
fib = [1, 1]
while len(fib) < 18:
    fib.append(fib[-1] + fib[-2])
fib_data = bytearray()
for sym, cnt in enumerate(fib):
    fib_data.extend([sym] * cnt)
fib_data = bytes(fib_data)  # sum = 6764 bytes, unconstrained depth = 17 > 11!

uniform_256 = bytes(range(256)) * 16  # 4096 bytes, all 256 symbols equally frequent
single_sym = b"Z" * 1000
large_64k = (english * 11)[:65536]

for arch, cmd in runners:
    print(f"  Running runtime suite on {arch}...")

    # 1. Empty stream -> ENT_RAW = [0x00, 0x00]
    enc_empty = assert_roundtrip(f"{arch}/empty_raw", cmd, "0", b"", 0)
    assert enc_empty == b"\x00\x00", f"empty RAW must be 0x00 0x00, got {enc_empty.hex()}"
    enc_empty_b = assert_roundtrip(f"{arch}/empty_best", cmd, "b", b"", 0)
    assert enc_empty_b == b"\x00\x00"

    # 2. Edge lengths: 0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 65536
    for n in [0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 65536]:
        if n == 65536:
            buf = large_64k
        else:
            buf = bytes(((i * 37 + 13) % 7) + 65 for i in range(n))
        assert_roundtrip(f"{arch}/edge_raw_{n}", cmd, "0", buf, 0)
        assert_roundtrip(f"{arch}/edge_best_{n}", cmd, "b", buf)
        if n >= 1:
            assert_roundtrip(f"{arch}/edge_rle_{n}", cmd, "1", b"\xAB" * n, 1)
        if n >= 4:
            assert_roundtrip(f"{arch}/edge_huff4_{n}", cmd, "2", buf, 2)
            assert_roundtrip(f"{arch}/edge_rans4_{n}", cmd, "3", buf, 3)
        if n >= 8:
            assert_roundtrip(f"{arch}/edge_rans8_{n}", cmd, "4", buf, 4)

    # 3. Skewed Fibonacci distribution (tests HUFF4 max-11-bit Kraft-repair!)
    enc_fib_h = assert_roundtrip(f"{arch}/fib_huff4", cmd, "2", fib_data, 2)
    enc_fib_r4 = assert_roundtrip(f"{arch}/fib_rans4", cmd, "3", fib_data, 3)
    enc_fib_r8 = assert_roundtrip(f"{arch}/fib_rans8", cmd, "4", fib_data, 4)
    enc_fib_b = assert_roundtrip(f"{arch}/fib_best", cmd, "b", fib_data)
    assert len(enc_fib_h) < len(fib_data) // 2, f"HUFF4 should crush Fibonacci data: {len(enc_fib_h)} vs {len(fib_data)}"

    # 4. All-256 uniform distribution
    assert_roundtrip(f"{arch}/u256_raw", cmd, "0", uniform_256, 0)
    assert_roundtrip(f"{arch}/u256_huff4", cmd, "2", uniform_256, 2)
    assert_roundtrip(f"{arch}/u256_rans4", cmd, "3", uniform_256, 3)
    assert_roundtrip(f"{arch}/u256_rans8", cmd, "4", uniform_256, 4)
    enc_u256_b = assert_roundtrip(f"{arch}/u256_best", cmd, "b", uniform_256)
    assert enc_u256_b[0] == 0, f"uniform 256 should pick RAW in encode_best, got mode {enc_u256_b[0]}"

    # 5. Single symbol -> RLE (3..4 bytes!) + RANS4/8 support + HUFF4 rejects 1-sym
    enc_rle = assert_roundtrip(f"{arch}/single_rle", cmd, "1", single_sym, 1)
    assert len(enc_rle) == 4, f"RLE(1000) should be 4 bytes, got {len(enc_rle)}"
    enc_single_b = assert_roundtrip(f"{arch}/single_best", cmd, "b", single_sym, 1)
    assert len(enc_single_b) == 4
    assert_roundtrip(f"{arch}/single_rans4", cmd, "3", single_sym, 3)
    assert_roundtrip(f"{arch}/single_rans8", cmd, "4", single_sym, 4)
    rc_h1, _ = run_cmd(cmd, "2", single_sym)
    assert rc_h1 != 0, "HUFF4 must reject 1-symbol input"

    # 6. English prose: verify HUFF4, RANS4, RANS8 all beat RAW significantly!
    enc_en_h = assert_roundtrip(f"{arch}/en_huff4", cmd, "2", english, 2)
    enc_en_r4 = assert_roundtrip(f"{arch}/en_rans4", cmd, "3", english, 3)
    enc_en_r8 = assert_roundtrip(f"{arch}/en_rans8", cmd, "4", english, 4)
    enc_en_b = assert_roundtrip(f"{arch}/en_best", cmd, "b", english)
    assert len(enc_en_h) < int(len(english) * 0.65), f"HUFF4 ratio weak: {len(enc_en_h)}/{len(english)}"
    assert len(enc_en_r4) < int(len(english) * 0.65), f"RANS4 ratio weak: {len(enc_en_r4)}/{len(english)}"
    assert len(enc_en_r8) < int(len(english) * 0.65), f"RANS8 ratio weak: {len(enc_en_r8)}/{len(english)}"
    assert len(enc_en_b) <= min(len(enc_en_h), len(enc_en_r4), len(enc_en_r8))
    print(f"    English ({len(english)}B): HUFF4={len(enc_en_h)}B, RANS4={len(enc_en_r4)}B, RANS8={len(enc_en_r8)}B, BEST={len(enc_en_b)}B (mode={enc_en_b[0]})")

    # 7. Back-to-back multi-stream decode (all 5 modes concatenated!)
    s0 = b"raw-slice!"
    s1 = b"R" * 40
    s2 = b"huffman-four-way-stream-test-data!" * 3
    s3 = b"rans-four-way-interleaved-stream!!" * 4
    s4 = b"rans-eight-way-interleaved-stream!" * 5
    _, e0 = run_cmd(cmd, "0", s0)
    _, e1 = run_cmd(cmd, "1", s1)
    _, e2 = run_cmd(cmd, "2", s2)
    _, e3 = run_cmd(cmd, "3", s3)
    _, e4 = run_cmd(cmd, "4", s4)
    rc_m, dec_m = run_cmd(cmd, "m", e0 + e1 + e2 + e3 + e4)
    assert rc_m == 0 and dec_m == s0 + s1 + s2 + s3 + s4, f"{arch}/multi-stream decode failed"

    # 8. Adversarial rejections
    bad_cases = [
        ("unknown_mode_5", b"\x05\x04\x00\x00\x00\x00"),
        ("rle_raw_len_0", b"\x01\x00\x41"),
        ("rle_missing_fill", b"\x01\x05"),
        ("raw_truncated", b"\x00\x05abc"),
        ("non_minimal_uleb_0", b"\x00\x80\x00"),
        ("non_minimal_uleb_1", b"\x00\x81\x00A"),
        ("uleb_5_bytes", b"\x00\x80\x80\x80\x80\x01"),
        ("huff4_raw_len_3", b"\x02\x03\x05\x01\x11\x00\x00\x00"),
        ("huff4_num_syms_1", b"\x02\x04\x05\x00\x01\x00\x00\x00"),
        ("huff4_nibble_12", b"\x02\x04\x05\x01\xC1\x00\x00\x00"),
        ("huff4_kraft_under", b"\x02\x04\x05\x01\x22\x00\x00\x00"),
        ("huff4_kraft_over", b"\x02\x04\x06\x02\x11\x01\x00\x00\x00"),
        ("huff4_1_nonzero", b"\x02\x04\x05\x01\x01\x00\x00\x00"),
        ("rans4_raw_len_3", b"\x03\x03\x02\xCF\xFF"),
        ("rans8_raw_len_7", b"\x04\x07\x02\xCF\xFF"),
        ("rans4_reserved_0xE0", b"\x03\x04\x02\xE0\x00"),
        ("rans4_bad_sum", b"\x03\x04\x04\x80\x7F\x7E\x00"),
        ("rans4_truncated", enc_en_r4[:-1]),
        ("huff4_truncated", enc_en_h[:-1]),
    ]
    for bname, payload in bad_cases:
        rc_b, _ = run_cmd(cmd, "d", payload)
        assert rc_b != 0, f"[{arch}] adversarial case '{bname}' was NOT rejected!"

    # raw_len > max_raw_len (mode 'l' has max_raw_len = 16)
    _, enc_17 = run_cmd(cmd, "0", b"A" * 17)
    rc_lim, _ = run_cmd(cmd, "l", enc_17)
    assert rc_lim != 0, f"[{arch}] raw_len=17 > max_raw_len=16 was NOT rejected!"
    _, enc_16 = run_cmd(cmd, "0", b"A" * 16)
    rc_ok16, _ = run_cmd(cmd, "l", enc_16)
    assert rc_ok16 == 0, f"[{arch}] raw_len=16 <= max_raw_len=16 should succeed!"

    print(f"  PASS {arch}: all modes, edge lengths, distributions, multi-stream, zero-copy & 20 adversarial checks!")
PYEOF

echo "ALL TESTS PASSED: std/compress/corphish/entropy.hydro"
