#!/usr/bin/env bash
# tests/test_std_blake3.sh — std/crypto/blake3.hydro unrolled GP compression kernel
#   1. Zero-byte import, 6-ABI contract proofs and a GP-only (--no-simd) `text` region
#   2. Hash, keyed-hash and derive-key with 64-byte XOF output against the
#      Python reference, both one-shot and through uneven streaming updates,
#      across block and chunk boundaries on sysv_x64 and aapcs64 (and
#      win64_x64 under wine with SAPPHIRE_TEST_WINE=1).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_blake3.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-byte import and 6-ABI contract proofs ==="
sapphire_zero_import "$SAPPHIRE" std/crypto/blake3.hydro "$TMP"
out=$("$SAPPHIRE" check --target "${SIX_ABI_LIST// /,}" --check-unemitted --contracts --std-pin --pin-safe --lint --fmt std/crypto/blake3.hydro 2>&1)
if [ "$(grep -c '^# check summary: [0-9]* proven, 0 violated, 0 unproven, 0 findings$' <<< "$out")" -ne 6 ]; then
	printf 'FAIL: blake3 6-ABI contract proofs\n%s\n' "$out"
	exit 1
fi
grep -q 'PROVEN  \] blake3._compress_gp' <<< "$out" || { echo "FAIL: _compress_gp contract not proven"; exit 1; }
printf 'import "std/crypto/blake3.hydro" as blake3\nemit blake3.text\n' > "$TMP/text_only.asm"
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64 --contracts --pin-safe --no-simd "$TMP/text_only.asm" 2>&1)
if [ "$(grep -c '0 violated, 0 unproven, 0 findings' <<< "$out")" -ne 3 ]; then
	printf 'FAIL: blake3.text must stay GP-only\n%s\n' "$out"
	exit 1
fi
echo "PASS: 0-byte import, clean 6-ABI contract proofs and GP-only blake3.text"

echo "=== 2. Reference vectors (hash / keyed / derive-key, XOF 64) ==="
LENGTHS="0 1 63 64 65 1023 1024 1025 2047 2048 2049 3072 3073 4096 4097 5121 8193 16385 31745"
python3 - "$TMP/vectors.inc" $LENGTHS <<'EOF'
import struct, sys
sys.path.insert(0, "tools")
from blake3_reference import _IV, _compress, _words

KEY = b"whats the Elvish word for friend"
CONTEXT = b"BLAKE3 2019-12-27 16:29:52 test vectors context"

def chunk_out(key, flags, chunk, counter):
	cv = list(key)
	blocks = [chunk[i:i + 64] for i in range(0, len(chunk), 64)] or [b""]
	for i, block in enumerate(blocks[:-1]):
		cv = _compress(cv, _words(block), counter, 64, flags | (1 if i == 0 else 0))[:8]
	last = blocks[-1]
	return cv, _words(last), counter, len(last), flags | 2 | (1 if len(blocks) == 1 else 0)

def parent(key, flags, left, right):
	return list(key), list(left) + list(right), 0, 64, flags | 4

def cv_of(out):
	cv, words, counter, length, flags = out
	return _compress(cv, words, counter, length, flags)[:8]

def tree(data, key, flags, out_len):
	chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
	stack = []
	for i, chunk in enumerate(chunks[:-1]):
		cv = cv_of(chunk_out(key, flags, chunk, i))
		total = i + 1
		while total & 1 == 0:
			cv = cv_of(parent(key, flags, stack.pop(), cv))
			total >>= 1
		stack.append(cv)
	out = chunk_out(key, flags, chunks[-1], len(chunks) - 1)
	for left in reversed(stack):
		out = parent(key, flags, left, cv_of(out))
	cv, words, _, length, root_flags = out
	result = b""
	counter = 0
	while len(result) < out_len:
		result += struct.pack("<16I", *_compress(cv, words, counter, length, root_flags | 8))
		counter += 1
	return result[:out_len]

key_words = struct.unpack("<8I", KEY)
derived = struct.unpack("<8I", tree(CONTEXT, _IV, 32, 32))
with open(sys.argv[1], "w") as f:
	for n in map(int, sys.argv[2:]):
		data = bytes(i % 251 for i in range(n))
		f.write(f"\tqword {n}\n")
		for digest in (tree(data, _IV, 0, 64), tree(data, key_words, 16, 64), tree(data, derived, 64, 64)):
			f.write("\tbyte " + ", ".join(str(b) for b in digest) + "\n")
	f.write("\tqword 0xffffffffffffffff\n")
EOF
COUNT=$(wc -w <<< "$LENGTHS")
ALL_DONE=200

cat > "$TMP/driver.hydro" <<'EOF'
import "std/crypto/blake3.hydro" as blake3

region text
// strings: the 32-byte test-vector key followed by the 47-byte context.
function _begin(ctx: *blake3.Blake3Ctx, mode: usize, strings: *const u8)
	if mode == 0 then
		blake3.init(ctx)
	elseif mode == 1 then
		blake3.init_keyed(ctx, strings)
	else
		blake3.init_derive_key(ctx, &strings[32], 47)
	end
end

// Returns 200 when every vector matches, else 1 + the failing case index.
export function check(input: *u8, vectors: *const u8, strings: *const u8): u64
	local i: usize = 0
	while i < 32768 do
		input[i] = (i % 251) as u8
		i += 1
	end
	local ctx: blake3.Blake3Ctx
	local out: [64]u8
	local index: u64 = 0
	local at: usize = 0
	while true do
		local len = (vectors as *const u64)[at / 8] as usize
		if len > 32768 then break end
		at += 8
		local mode: usize = 0
		while mode < 3 do
			local pass: usize = 0
			while pass < 2 do
				_begin(&ctx, mode, strings)
				if pass == 0 then
					blake3.update(&ctx, input, len)
				else
					// Uneven pieces start compressions from every buffer phase.
					local pos: usize = 0
					local step: usize = 1
					while pos < len do
						local n = step
						if n > len - pos then n = len - pos end
						blake3.update(&ctx, &input[pos], n)
						pos += n
						step = step * 7 + 5
						if step > 5000 then step = step % 4999 end
					end
				end
				blake3.finish(&ctx, &out[0], 64)
				i = 0
				while i < 64 do
					if out[i] ~= vectors[at + i] then return index + 1 end
					i += 1
				end
				index += 1
				pass += 1
			end
			at += 64
			mode += 1
		end
	end
	return 200
end
end
EOF

cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "driver.hydro" as driver
import "std/crypto/blake3.hydro" as blake3

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			addr.near @a0, input
			addr.near @a1, vectors
			addr.near @a2, strings
			invoke driver.check
		end
		ret
	end
emit driver.text
emit blake3.text

strings:
	byte "whats the Elvish word for friend"
	byte "BLAKE3 2019-12-27 16:29:52 test vectors context"

align 8
vectors:
	include "vectors.inc"

align host.PAGE_SIZE
text_end:
input:
	fill 32768, 0
emit host.footer
mem_end:
EOF

run_vectors() {
	local abi=$1 status=0
	shift
	"$SAPPHIRE" build --target "$abi" "$TMP/driver.asm" -o "$TMP/driver_$abi"
	chmod +x "$TMP/driver_$abi"
	"$@" "$TMP/driver_$abi" || status=$?
	if [ "$status" -ne "$ALL_DONE" ]; then
		echo "FAIL: $abi BLAKE3 vector case $((status - 1)) mismatched (exit $status)"
		exit 1
	fi
	echo "PASS: $abi $((COUNT * 6)) hash/keyed/derive XOF vectors (one-shot + streaming)"
}

run_vectors sysv_x64 run_x64
if [ "$A64_CAN_RUN" = 1 ]; then
	run_vectors aapcs64 run_a64
else
	echo "SKIP: aapcs64 execution unavailable"
fi
if [ "${SAPPHIRE_TEST_WINE:-0}" = 1 ] && command -v wine >/dev/null 2>&1; then
	"$SAPPHIRE" build --target win64_x64 "$TMP/driver.asm" -o "$TMP/driver.exe"
	status=0
	WINEDEBUG=-all WINEDLLOVERRIDES='mscoree,mshtml=' timeout 180 wine "$TMP/driver.exe" || status=$?
	[ "$status" -eq "$ALL_DONE" ] || { echo "FAIL: win64_x64 BLAKE3 vectors (exit $status)"; exit 1; }
	echo "PASS: win64_x64 BLAKE3 vectors under wine"
fi
echo "ALL BLAKE3 TESTS PASSED"
