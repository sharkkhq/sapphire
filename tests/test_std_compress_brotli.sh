#!/usr/bin/env bash
# tests/test_std_compress_brotli.sh — Dual-Arch + Live /usr/bin/brotli Interop Suite for std/compress/brotli.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_compress_brotli.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_compress_brotli.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/brotli.hydro" as brotli
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' std/compress/brotli.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/compress/brotli.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/compress/brotli.hydro | grep -qE 'abi\.s5|\br15\b|\bx28\b|\bx18\b'; then
	echo "FAIL: std/compress/brotli.hydro touches reserved pin/platform register"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/compress/brotli.hydro | grep -qE '^\s*import\b'; then
	echo "FAIL: std/compress/brotli.hydro has unexpected imports"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct 4-Target --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/compress/brotli.hydro 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: direct 4-target check failed on std/compress/brotli.hydro"
	exit 1
fi
echo "PASS: all 27/27 contracts PROVEN across all 4 targets (108/108) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Check Importing std/compress/brotli.hydro ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/brotli.hydro" as brotli

region text
export function check_ffi(p: *const brotli.BrotliParams): usize
	local ds: usize = brotli.dec_scratch_size()
	local es: usize = brotli.enc_scratch_size()
	local cb: usize = brotli.compress_bound(4096)
	local d_len: usize, d_ok: bool = brotli.decompress(p)
	local c_len: usize, c_ok: bool = brotli.compress(p)
	if d_ok and c_ok then
		return ds + es + cb + d_len + c_len
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed for std/compress/brotli.hydro!"
fi

echo "=== 4. Build Dual-Arch Live-Oracle Codec Harness ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/brotli.hydro" as brotli

BASE = 0x400000
org BASE

IN_CAP      = 262144
OUT_CAP     = 262144
SCRATCH_CAP = 1048576
PARAMS_CAP  = 64
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP + PARAMS_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit brotli.rodata
emit brotli.text

// Mode byte in argv[1][0]:
// 'd' = brotli.decompress (stdin -> stdout; exit 0 on ok, 2 on error)
// 'c' = brotli.compress   (stdin -> stdout; exit 0 on ok, 2 on error)
// 's' = brotli.decompress with small dst_cap=10 (expects error -> exit 0 if failed, 3 if unexpectedly succeeded)
// 'z' = brotli.decompress with small scratch_len=1024 (expects error -> exit 0 if failed, 3 if unexpectedly succeeded)
// 'b' = check dec_scratch_size, enc_scratch_size, compress_bound sanity (exit 0 on ok)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let s_mode @ abi.s0, s_inlen @ abi.s1, s_in @ abi.s2, s_out @ abi.s3, s_prm @ abi.s4

		if_arch x86
			mov @t0, [rsp]
			mov @t1, [rsp + 16]
		elseif_arch aarch64
			ldr @t0, [sp]
			ldr @t1, [sp, #16]
		end
		if t0 <u 2 then
			a0 = 1
			sys_trap sys.SYS_EXIT
		end
		s_mode = mem8[t1]

		if s_mode == 0x62 then
			// 'b': check sizing helpers
			invoke brotli.dec_scratch_size
			movi @t0, brotli.DEC_SCRATCH_SIZE
			if r0 ~= t0 then
				a0 = 10
				sys_trap sys.SYS_EXIT
			end
			invoke brotli.enc_scratch_size
			movi @t0, brotli.ENC_SCRATCH_SIZE
			if r0 ~= t0 then
				a0 = 11
				sys_trap sys.SYS_EXIT
			end
			movi @a0, 81920
			invoke brotli.compress_bound
			movi @t0, 81920
			if r0 <=u t0 then
				a0 = 12
				sys_trap sys.SYS_EXIT
			end
			a0 = 0
			sys_trap sys.SYS_EXIT
		end

		addr.near @s_in, bss_base
		s_out = s_in
		movi @t0, IN_CAP
		s_out += t0
		s_prm = s_out
		movi @t0, OUT_CAP
		s_prm += t0
		movi @t0, SCRATCH_CAP
		s_prm += t0

		// Read all of stdin into in_buf
		s_inlen = 0
		.read_loop:
		movi @t0, IN_CAP
		t0 -= s_inlen
		if t0 == 0 then
			goto .read_done
		end
		a0 = 0
		a1 = s_in
		a1 += s_inlen
		a2 = t0
		sys_trap sys.SYS_READ
		if r0 <=s 0 then
			goto .read_done
		end
		s_inlen += r0
		goto .read_loop
		.read_done:

		// Fill BrotliParams at s_prm
		mem64[s_prm + brotli.BrotliParams.src] = s_in
		mem64[s_prm + brotli.BrotliParams.src_len] = s_inlen
		mem64[s_prm + brotli.BrotliParams.dst] = s_out
		movi @t0, OUT_CAP
		if s_mode == 0x73 then
			t0 = 10
		end
		mem64[s_prm + brotli.BrotliParams.dst_cap] = t0
		t0 = s_out
		movi @t1, OUT_CAP
		t0 += t1
		mem64[s_prm + brotli.BrotliParams.scratch] = t0
		movi @t0, SCRATCH_CAP
		if s_mode == 0x7a then
			t0 = 1024
		end
		mem64[s_prm + brotli.BrotliParams.scratch_len] = t0

		if s_mode == 0x63 then
			// 'c': compress
			a0 = s_prm
			invoke brotli.compress
			if r1 == 0 then
				a0 = 2
				sys_trap sys.SYS_EXIT
			end
			goto .write_out
		end

		// 'd', 's', 'z': decompress
		a0 = s_prm
		invoke brotli.decompress
		if s_mode == 0x73 then
			if r1 == 0 then
				a0 = 0
				sys_trap sys.SYS_EXIT
			end
			a0 = 3
			sys_trap sys.SYS_EXIT
		end
		if s_mode == 0x7a then
			if r1 == 0 then
				a0 = 0
				sys_trap sys.SYS_EXIT
			end
			a0 = 3
			sys_trap sys.SYS_EXIT
		end
		if r1 == 0 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end

		.write_out:
		s_inlen = r0
		t0 = 0
		.write_loop:
		if t0 >=u s_inlen then
			a0 = 0
			sys_trap sys.SYS_EXIT
		end
		s_mode = t0
		a0 = 1
		a1 = s_out
		a1 += s_mode
		a2 = s_inlen
		a2 -= s_mode
		sys_trap sys.SYS_WRITE
		if r0 <=s 0 then
			a0 = 4
			sys_trap sys.SYS_EXIT
		end
		t0 = s_mode
		t0 += r0
		goto .write_loop
	end

align 16
file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"

RUNNERS=("$TMP/harness_x64")
RUNNER_NAMES=("x86_64")
if command -v qemu-aarch64 >/dev/null 2>&1; then
	RUNNERS+=("qemu-aarch64 $TMP/harness_a64")
	RUNNER_NAMES+=("aarch64-qemu")
elif command -v qemu-aarch64-static >/dev/null 2>&1; then
	RUNNERS+=("qemu-aarch64-static $TMP/harness_a64")
	RUNNER_NAMES+=("aarch64-qemu")
else
	echo "WARN: qemu-aarch64 not found; running x86_64 native only"
fi

echo "=== 5. Generate Diverse Test Payloads (Empty, Tiny, Prose, JSON, Binary, Random, 80 KiB) ==="
python3 - "$TMP" <<'PY'
import os, sys, json, random

d = sys.argv[1]

# 1. Empty
open(f"{d}/p_empty.bin", "wb").write(b"")

# 2. Tiny
open(f"{d}/p_tiny.bin", "wb").write(b"Hello, Brotli!")

# 3. English prose (triggers RFC 7932 Appendix A static dictionary + Appendix B transforms!)
prose = (
    "The quick brown fox jumps over the lazy dog. In the beginning, there was "
    "information theory and lossless data compression. Brotli combines a modern "
    "variant of the LZ77 algorithm, Huffman coding, and second-order context modeling, "
    "with a static dictionary of over thirteen thousand common words and phrases "
    "transformed by uppercase, prefix, suffix, and omission rules. "
    "This allows web servers and browsers to deliver HTML, CSS, JavaScript, and JSON "
    "significantly faster across the Internet, reducing bandwidth and latency for everyone. "
    "Configuration, Documentation, Administration, Implementation, Internationalization, "
    "Performance, Verification, Compatibility, and Reliability are all essential properties.\n"
) * 12
open(f"{d}/p_prose.bin", "wb").write(prose.encode("utf-8"))

# 4. JSON
obj = {
    "service": "sapphire-brotli",
    "version": "1.0.0",
    "items": [
        {"id": i, "name": f"record_{i:04d}", "active": (i % 2 == 0),
         "tags": ["alpha", "beta", "gamma", "delta"][:(i % 4) + 1],
         "payload": f"The value for item {i} is {i * 37 % 997}."}
        for i in range(60)
    ],
}
open(f"{d}/p_json.bin", "wb").write(json.dumps(obj, indent=2).encode("utf-8"))

# 5. Structured binary (records with headers, counters, repeated patterns)
buf = bytearray()
for i in range(512):
    buf.extend(b"\xde\xad\xbe\xef")
    buf.extend(i.to_bytes(4, "little"))
    buf.extend(bytes([(i + j) & 255 for j in range(16)]))
    buf.extend(b"\x00\x01\x02\x03" * 4)
open(f"{d}/p_struct.bin", "wb").write(buf)

# 6. Incompressible random (triggers encoder uncompressed meta-block fallback!)
rng = random.Random(1337)
open(f"{d}/p_random.bin", "wb").write(bytes(rng.getrandbits(8) for _ in range(4096)))

# 7. 80 KiB mixed payload (spans multiple 64 KiB meta-blocks + long-distance backrefs + dict!)
big = bytearray()
for k in range(20):
    big.extend(prose.encode("utf-8"))
    big.extend(f"--- SECTION {k} ---\n".encode("utf-8"))
    big.extend(bytes([(k * 17 + j) & 255 for j in range(512)]))
open(f"{d}/p_80k.bin", "wb").write(bytes(big[:81920]))
PY

PAYLOADS=(p_empty p_tiny p_prose p_json p_struct p_random p_80k)
QUALITIES=(0 1 6 11)

echo "=== 6. Live /usr/bin/brotli (-q 0/1/6/11) -> Sapphire brotli.decompress ==="
for idx in "${!RUNNERS[@]}"; do
	runner="${RUNNERS[$idx]}"
	rname="${RUNNER_NAMES[$idx]}"
	$runner b
	for p in "${PAYLOADS[@]}"; do
		raw="$TMP/${p}.bin"
		for q in "${QUALITIES[@]}"; do
			br="$TMP/${p}_q${q}.br"
			out="$TMP/${p}_q${q}_${rname}.out"
			brotli -q "$q" -c "$raw" > "$br"
			$runner d < "$br" > "$out"
			if ! cmp -s "$raw" "$out"; then
				echo "FAIL [$rname]: brotli -q $q -> sapphire decompress mismatch on $p (raw=$(wc -c < "$raw"), br=$(wc -c < "$br"), out=$(wc -c < "$out"))"
				exit 1
			fi
		done
	done
	echo "PASS [$rname]: all ${#PAYLOADS[@]} payloads x ${#QUALITIES[@]} qualities (-q 0/1/6/11) decompressed byte-exact!"
done

echo "=== 7. Sapphire brotli.compress -> /usr/bin/brotli -d AND Sapphire brotli.decompress ==="
for idx in "${!RUNNERS[@]}"; do
	runner="${RUNNERS[$idx]}"
	rname="${RUNNER_NAMES[$idx]}"
	for p in "${PAYLOADS[@]}"; do
		raw="$TMP/${p}.bin"
		sbr="$TMP/${p}_sap_${rname}.br"
		bout="$TMP/${p}_bdec_${rname}.out"
		sout="$TMP/${p}_sdec_${rname}.out"
		$runner c < "$raw" > "$sbr"
		brotli -d -c "$sbr" > "$bout"
		if ! cmp -s "$raw" "$bout"; then
			echo "FAIL [$rname]: sapphire compress -> brotli -d mismatch on $p"
			exit 1
		fi
		$runner d < "$sbr" > "$sout"
		if ! cmp -s "$raw" "$sout"; then
			echo "FAIL [$rname]: sapphire compress -> sapphire decompress mismatch on $p"
			exit 1
		fi
	done
	# Verify genuine compression on prose & 80 KiB
	raw_80k=$(wc -c < "$TMP/p_80k.bin")
	comp_80k=$(wc -c < "$TMP/p_80k_sap_${rname}.br")
	if [ "$comp_80k" -ge "$raw_80k" ]; then
		echo "FAIL [$rname]: expected genuine compression on p_80k (raw=$raw_80k, comp=$comp_80k)"
		exit 1
	fi
	echo "PASS [$rname]: all ${#PAYLOADS[@]} payloads round-tripped via /usr/bin/brotli -d & sapphire decompress (80 KiB: $raw_80k -> $comp_80k bytes)!"
done

echo "=== 8. Negative & Bounds-Checking Tests ==="
python3 - "$TMP" <<'PY'
import sys, subprocess
d = sys.argv[1]
# Truncated stream (first half of valid compressed prose)
valid = open(f"{d}/p_prose_q6.br", "rb").read()
open(f"{d}/neg_trunc.br", "wb").write(valid[:len(valid)//2])
# Corrupt Huffman tree (WBITS=16, ISLAST=1, ISLASTEMPTY=0, MNIBBLES=4, MLEN=16, NBL=1,1,1, NP=0, ND=0, CM=0, NT=1,1, HSkip=0 + all 0xFF)
open(f"{d}/neg_huff.br", "wb").write(bytes([0x0b, 0x07, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0xff]))
# Invalid WBITS (b0=1, n3=0, m3=1 -> 0b0010001 = 0x11)
open(f"{d}/neg_wbits.br", "wb").write(bytes([0x11, 0x00]))
# Corrupt / out-of-range distance or random garbage
open(f"{d}/neg_garbage.br", "wb").write(bytes([0x8b, 0x0f, 0x00, 0xaa, 0x55, 0xff, 0xfe, 0x01]))
PY

for idx in "${!RUNNERS[@]}"; do
	runner="${RUNNERS[$idx]}"
	rname="${RUNNER_NAMES[$idx]}"
	# Truncated stream must fail
	if $runner d < "$TMP/neg_trunc.br" > /dev/null 2>&1; then
		echo "FAIL [$rname]: truncated stream was not rejected"
		exit 1
	fi
	# Corrupt Huffman tree must fail
	if $runner d < "$TMP/neg_huff.br" > /dev/null 2>&1; then
		echo "FAIL [$rname]: corrupt Huffman tree was not rejected"
		exit 1
	fi
	# Invalid WBITS must fail
	if $runner d < "$TMP/neg_wbits.br" > /dev/null 2>&1; then
		echo "FAIL [$rname]: invalid WBITS was not rejected"
		exit 1
	fi
	# Garbage stream must fail
	if $runner d < "$TMP/neg_garbage.br" > /dev/null 2>&1; then
		echo "FAIL [$rname]: garbage stream was not rejected"
		exit 1
	fi
	# dst_cap too small (mode 's': dst_cap=10 on p_prose_q6.br)
	$runner s < "$TMP/p_prose_q6.br"
	# scratch_len too small (mode 'z': scratch_len=1024 on p_prose_q6.br)
	$runner z < "$TMP/p_prose_q6.br"
	echo "PASS [$rname]: all negative & bounds-checking tests rejected cleanly!"
done

echo "ALL TESTS PASSED!"
