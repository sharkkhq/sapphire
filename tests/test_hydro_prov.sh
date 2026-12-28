#!/usr/bin/env bash
# Hydro Provenance Propagation Verification Suite (Issue #91 Part 2)
# Verifies normative @hydro-provenance v1 wire format, exact BLAKE3-256 digests,
# transitive .hydro/.asm tracking, canonical ASCII sorting & deduplication,
# zero emitted bytes when assembled, zero host absolute paths across directories,
# and cross-architecture hydro_a64 vs hydro_x64 provenance fidelity.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
STD_DIR="$ROOT/std"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_prov_test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Hydro Provenance Propagation Verification Suite (#91 Part 2) ==="

HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$KY" build --target aapcs64  tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"

if [ "$HOST_ARCH" = "aarch64" ]; then
	HYDRO_HOST="$HYDRO_A64"
else
	HYDRO_HOST="$HYDRO_X64"
fi

A64_RUNNER=()
if [ "$HOST_ARCH" != "aarch64" ]; then
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		A64_RUNNER=("$QEMU_A64")
	fi
fi

# Helper to populate an identical multi-module project in any root directory
make_project() {
	local base="$1"
	mkdir -p "$base/proj/sub" "$base/inc"

	cat > "$base/proj/shared.asm" <<'EOF'
// Unversioned shared helper (ver must default to 0.0.0)
// hydro: function shared_add(a: u64, b: u64): u64
contract shared_add
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end
region text, align=4
shared_add:
	do
		let a @ abi.arg0, b @ abi.arg1, r0 @ abi.ret0
		r0 := a
		r0 += b
		ret
	end
end
EOF

	cat > "$base/proj/sub/leaf.asm" <<'EOF'
module_version 0, 9, 1
// hydro: function leaf_mul2(x: u64): u64
contract leaf_mul2
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
region text, align=4
leaf_mul2:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += x
		ret
	end
end
EOF

	cat > "$base/inc/ext_util.asm" <<'EOF'
module_version 3, 2, 1
// hydro: function ext_inc(x: u64): u64
contract ext_inc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
region text, align=4
ext_inc:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 1
		ret
	end
end
EOF

	cat > "$base/proj/sub/mid.hydro" <<'EOF'
module_version 1, 5, 0
import "leaf.asm" as lf
import "../shared.asm" as sh
import "std/hash/crc32c.hydro" as crc_mid

export function mid_calc(x: u64): u64
	local y: u64 = lf.leaf_mul2(x)
	local z: u64 = sh.shared_add(y, 3)
	return crc_mid.hash(&z as *const u8, 8) as u64
end
EOF

	cat > "$base/proj/main.hydro" <<'EOF'
module_version 2, 3, 4
import "sub/mid.hydro" as m
import "std/hash/crc32c.hydro" as crc_root
import "ext_util.asm" as ex

export function entry_calc(x: u64): u64
	local a: u64 = ex.ext_inc(x)
	local b: u64 = m.mid_calc(a)
	return crc_root.hash(&b as *const u8, 8) as u64
end
EOF
}

DIR_A="$TMP/dir_a"
DIR_B="$TMP/dir_bb_longer/nested"
make_project "$DIR_A"
make_project "$DIR_B"

# 1. Compile across targets & directories
"$HYDRO_HOST" compile -S "$STD_DIR" -I "$DIR_A/inc" "$DIR_A/proj/main.hydro" -o "$TMP/out_a_portable.asm"
"$HYDRO_HOST" compile -S "$STD_DIR" -I "$DIR_B/inc" "$DIR_B/proj/main.hydro" -o "$TMP/out_b_portable.asm"
"$HYDRO_HOST" compile -S "$STD_DIR" -I "$DIR_A/inc" -t aapcs64  "$DIR_A/proj/main.hydro" -o "$TMP/out_a_aapcs64.asm"
"$HYDRO_HOST" compile -S "$STD_DIR" -I "$DIR_A/inc" -t sysv_x64 "$DIR_A/proj/main.hydro" -o "$TMP/out_a_sysv_x64.asm"

# Directory invariance check (must be 100% byte-identical including full provenance block!)
cmp "$TMP/out_a_portable.asm" "$TMP/out_b_portable.asm"
echo "  PASS: dir_a vs dir_bb_longer/nested emitted 100% byte-identical .asm (including provenance)"

# 2. Verify zero bytes emitted by provenance block when assembled by sapphire
# Compile a standalone .hydro file (no uncompiled sub-hydro imports) so sapphire assembles directly
cat > "$TMP/solo.hydro" <<'EOF'
module_version 4, 2, 0
export function add_one(x: u64): u64
	return x + 1
end
EOF
"$HYDRO_HOST" compile -S "$STD_DIR" "$TMP/solo.hydro" -o "$TMP/solo_with_prov.asm"
sed '/^\/\/ @hydro-provenance v1$/,/^\/\/ @hydro-provenance-end$/d' "$TMP/solo_with_prov.asm" > "$TMP/solo_no_prov.asm"
"$KY" build --target sysv_x64 "$TMP/solo_with_prov.asm" -o "$TMP/solo_with_prov.bin"
"$KY" build --target sysv_x64 "$TMP/solo_no_prov.asm"   -o "$TMP/solo_no_prov.bin"
cmp "$TMP/solo_with_prov.bin" "$TMP/solo_no_prov.bin"
echo "  PASS: provenance block emits exactly 0 bytes when assembled (sysv_x64)"

"$KY" build --target aapcs64 "$TMP/solo_with_prov.asm" -o "$TMP/solo_with_prov_a64.bin"
"$KY" build --target aapcs64 "$TMP/solo_no_prov.asm"   -o "$TMP/solo_no_prov_a64.bin"
cmp "$TMP/solo_with_prov_a64.bin" "$TMP/solo_no_prov_a64.bin"
echo "  PASS: provenance block emits exactly 0 bytes when assembled (aapcs64)"

# 3. Cross-arch compilation (if aarch64 runner available)
HAS_A64=0
if [ "$HOST_ARCH" = "aarch64" ] || [ "${#A64_RUNNER[@]}" -gt 0 ]; then
	HAS_A64=1
	if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
		"${A64_RUNNER[@]}" "$HYDRO_A64" compile -S "$STD_DIR" -I "$DIR_A/inc" "$DIR_A/proj/main.hydro" -o "$TMP/out_from_a64.asm"
	else
		"$HYDRO_A64" compile -S "$STD_DIR" -I "$DIR_A/inc" "$DIR_A/proj/main.hydro" -o "$TMP/out_from_a64.asm"
	fi
fi

# 4. Mutate 1 byte in transitive sub/leaf.asm and recompile
printf '\n// 1-byte mutation\n' >> "$DIR_A/proj/sub/leaf.asm"
"$HYDRO_HOST" compile -S "$STD_DIR" -I "$DIR_A/inc" "$DIR_A/proj/main.hydro" -o "$TMP/out_mutated.asm"

# 5. Independent Python BLAKE3-256 + full wire-format, sorting, deduplication & path-hygiene check
python3 - "$TMP" "$DIR_A" "$STD_DIR" "$HYDRO_HOST" "$HYDRO_A64" "$HAS_A64" <<'PY'
import os, re, struct, sys

tmp, dir_a, std_dir, hydro_host, hydro_a64, has_a64 = sys.argv[1:7]
has_a64 = int(has_a64)

# Pure-Python reference BLAKE3-256 implementation (matches official test vectors)
IV = [
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
]
MSG_PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
CHUNK_START = 1 << 0
CHUNK_END   = 1 << 1
PARENT      = 1 << 2
ROOT        = 1 << 3

def rotr32(x, n):
    return ((x >> n) | ((x << (32 - n)) & 0xFFFFFFFF)) & 0xFFFFFFFF

def g(s, a, b, c, d, mx, my):
    s[a] = (s[a] + s[b] + mx) & 0xFFFFFFFF
    s[d] = rotr32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = rotr32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b] + my) & 0xFFFFFFFF
    s[d] = rotr32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = rotr32(s[b] ^ s[c], 7)

def round_fn(s, m):
    g(s, 0, 4,  8, 12, m[0],  m[1])
    g(s, 1, 5,  9, 13, m[2],  m[3])
    g(s, 2, 6, 10, 14, m[4],  m[5])
    g(s, 3, 7, 11, 15, m[6],  m[7])
    g(s, 0, 5, 10, 15, m[8],  m[9])
    g(s, 1, 6, 11, 12, m[10], m[11])
    g(s, 2, 7,  8, 13, m[12], m[13])
    g(s, 3, 4,  9, 14, m[14], m[15])

def compress(cv, block_words, counter, block_len, flags):
    s = [
        cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
        IV[0], IV[1], IV[2], IV[3],
        counter & 0xFFFFFFFF, (counter >> 32) & 0xFFFFFFFF, block_len, flags,
    ]
    m = list(block_words)
    for r in range(7):
        round_fn(s, m)
        if r != 6:
            m = [m[i] for i in MSG_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s

def blake3_hex(data: bytes) -> str:
    def words_from_block(b: bytes):
        padded = b + b"\x00" * (64 - len(b))
        return list(struct.unpack("<16I", padded))

    def chunk_output(chunk_bytes: bytes, chunk_counter: int):
        cv = list(IV)
        if len(chunk_bytes) == 0:
            return (cv, [0] * 16, chunk_counter, 0, CHUNK_START | CHUNK_END)
        offset = 0
        blocks_compressed = 0
        while len(chunk_bytes) - offset > 64:
            bw = words_from_block(chunk_bytes[offset:offset + 64])
            fl = CHUNK_START if blocks_compressed == 0 else 0
            cv = compress(cv, bw, chunk_counter, 64, fl)[:8]
            blocks_compressed += 1
            offset += 64
        rem = chunk_bytes[offset:]
        bw = words_from_block(rem)
        fl = CHUNK_END | (CHUNK_START if blocks_compressed == 0 else 0)
        return (cv, bw, chunk_counter, len(rem), fl)

    def parent_output(left_cv, right_cv):
        return (list(IV), left_cv + right_cv, 0, 64, PARENT)

    def chaining_value(out):
        return compress(*out)[:8]

    cv_stack = []
    chunk_counter = 0
    pos = 0
    if len(data) <= 1024:
        out = chunk_output(data, 0)
        raw = compress(out[0], out[1], out[2], out[3], out[4] | ROOT)[:8]
        return struct.pack("<8I", *raw).hex()

    while len(data) - pos > 1024:
        out = chunk_output(data[pos:pos + 1024], chunk_counter)
        new_cv = chaining_value(out)
        chunk_counter += 1
        total_chunks = chunk_counter
        while (total_chunks & 1) == 0:
            left_cv = cv_stack.pop()
            new_cv = chaining_value(parent_output(left_cv, new_cv))
            total_chunks >>= 1
        cv_stack.append(new_cv)
        pos += 1024

    out = chunk_output(data[pos:], chunk_counter)
    while cv_stack:
        left_cv = cv_stack.pop()
        out = parent_output(left_cv, chaining_value(out))
    raw = compress(out[0], out[1], out[2], out[3], out[4] | ROOT)[:8]
    return struct.pack("<8I", *raw).hex()

# Sanity-check pure-Python BLAKE3 against official empty-input vector
assert blake3_hex(b"") == "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"

def blake3_file(path: str) -> str:
    return blake3_hex(open(path, "rb").read())

def parse_prov(asm_path: str):
    lines = open(asm_path, "r", encoding="utf-8").read().splitlines()
    assert lines[-1] == "// @hydro-provenance-end", f"last line must be end marker, got: {lines[-1]!r}"
    hdr_idx = None
    for i in range(len(lines) - 1, -1, -1):
        if lines[i] == "// @hydro-provenance v1":
            hdr_idx = i
            break
    assert hdr_idx is not None, f"missing '// @hydro-provenance v1' in {asm_path}"
    block = lines[hdr_idx:]
    assert len(block) >= 3, f"provenance block too short: {block}"
    m_tool = re.fullmatch(
        r"// @hydro-tool ver=(\d+\.\d+\.\d+) commit=([a-z0-9_.-]+) blake3=([0-9a-f]{64}) target=(portable|aapcs64|sysv_x64)",
        block[1],
    )
    assert m_tool, f"malformed @hydro-tool line: {block[1]!r}"
    tool = {
        "ver": m_tool.group(1),
        "commit": m_tool.group(2),
        "blake3": m_tool.group(3),
        "target": m_tool.group(4),
    }
    inputs = []
    for ln in block[2:-1]:
        m_in = re.fullmatch(
            r"// @hydro-input kind=(hydro|asm) path=(\S+) ver=(\d+\.\d+\.\d+) blake3=([0-9a-f]{64})",
            ln,
        )
        assert m_in, f"malformed @hydro-input line: {ln!r}"
        p = m_in.group(2)
        assert not p.startswith("/"), f"absolute path leaked in provenance: {p!r}"
        assert ".." not in p.split("/"), f"'..' leaked in provenance: {p!r}"
        assert "/tmp" not in p and "/home" not in p, f"host path leaked in provenance: {p!r}"
        inputs.append((m_in.group(1), p, m_in.group(3), m_in.group(4)))
    return tool, inputs, block

# Verify tool fingerprint & targets
import tomllib
with open('version.toml', 'rb') as f:
    hydro_version = tomllib.load(f)['toolchain']['hydro']
host_hash = blake3_file(hydro_host)
for tgt, fname in [
    ("portable", "out_a_portable.asm"),
    ("aapcs64",  "out_a_aapcs64.asm"),
    ("sysv_x64", "out_a_sysv_x64.asm"),
]:
    tool, inputs, _ = parse_prov(os.path.join(tmp, fname))
    assert tool["ver"] == hydro_version, f"unexpected ver: {tool}"
    assert tool["commit"] == "dev", f"unexpected commit: {tool}"
    assert tool["blake3"] == host_hash, f"tool blake3 mismatch: {tool['blake3']} != {host_hash}"
    assert tool["target"] == tgt, f"target mismatch: {tool['target']} != {tgt}"
print(f"  PASS: @hydro-tool exact format, targets (portable/aapcs64/sysv_x64), and BLAKE3 ({host_hash[:16]}...)")

# Verify exact transitive inputs, sorting, deduplication, versions, and BLAKE3 hashes
# Note: dir_a/proj/sub/leaf.asm was mutated AFTER out_a_portable.asm was compiled,
# so read original bytes from dir_b (unmutated identical copy)!
dir_orig = os.path.join(tmp, "dir_bb_longer", "nested")
expected = [
    ("asm",   "ext_util.asm",        "3.2.1", blake3_file(os.path.join(dir_orig, "inc/ext_util.asm"))),
    ("hydro", "main.hydro",          "2.3.4", blake3_file(os.path.join(dir_orig, "proj/main.hydro"))),
    ("asm",   "shared.asm",          "0.0.0", blake3_file(os.path.join(dir_orig, "proj/shared.asm"))),
    ("hydro", "std/hash/crc32c.hydro", "1.0.0", blake3_file(os.path.join(std_dir,  "hash/crc32c.hydro"))),
    ("asm",   "sub/leaf.asm",        "0.9.1", blake3_file(os.path.join(dir_orig, "proj/sub/leaf.asm"))),
    ("hydro", "sub/mid.hydro",       "1.5.0", blake3_file(os.path.join(dir_orig, "proj/sub/mid.hydro"))),
]
# Confirm expected is strictly sorted by ASCII path
paths = [e[1] for e in expected]
assert paths == sorted(set(paths))

_, inputs_a, _ = parse_prov(os.path.join(tmp, "out_a_portable.asm"))
assert inputs_a == expected, f"inputs mismatch:\n  got:      {inputs_a}\n  expected: {expected}"
print(f"  PASS: all {len(expected)} transitive .hydro/.asm inputs present, sorted, deduplicated, exact ver & BLAKE3")

# Verify mutation sensitivity on sub/leaf.asm
_, inputs_mut, _ = parse_prov(os.path.join(tmp, "out_mutated.asm"))
new_leaf_hash = blake3_file(os.path.join(dir_a, "proj/sub/leaf.asm"))
expected_mut = [
    (k, p, v, new_leaf_hash if p == "sub/leaf.asm" else h)
    for (k, p, v, h) in expected
]
assert new_leaf_hash != expected[4][3]
assert inputs_mut == expected_mut, f"mutated inputs mismatch:\n  got:      {inputs_mut}\n  expected: {expected_mut}"
print("  PASS: transitive 1-byte mutation updates only sub/leaf.asm BLAKE3 digest")

# Verify cross-arch hydro_a64 provenance
if has_a64:
    a64_hash = blake3_file(hydro_a64)
    tool_a64, inputs_a64, _ = parse_prov(os.path.join(tmp, "out_from_a64.asm"))
    assert tool_a64["blake3"] == a64_hash, f"hydro_a64 tool hash mismatch: {tool_a64['blake3']} != {a64_hash}"
    assert inputs_a64 == expected, "hydro_a64 @hydro-input entries differ from hydro_x64!"
    if hydro_host != hydro_a64:
        assert a64_hash != host_hash, "expected distinct tool hashes for hydro_a64 vs hydro_x64"
    print(f"  PASS: hydro_a64 emits exact aarch64 tool BLAKE3 ({a64_hash[:16]}...) and identical @hydro-input lines")
PY

echo "=== ALL HYDRO PROVENANCE TESTS PASSED ==="
