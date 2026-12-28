#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
BOOTSTRAP_SAPPHIRE="${BOOTSTRAP_SAPPHIRE:-}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_versioning.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #90 Versioning, SemVer Imports & Stdlib Manifest Suite ==="

# Helper: independent pure-Python BLAKE3-256 reference + KIDX validator
cat > "$TMP/verify_b3.py" <<'PY'
import struct, sys, pathlib

IV = [
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
]
MSG_PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
CHUNK_START, CHUNK_END, PARENT, ROOT = 1, 2, 4, 8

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

def compress(cv, block, counter, block_len, flags):
    m = list(struct.unpack("<16I", block.ljust(64, b"\x00")))
    s = list(cv) + IV[:4] + [counter & 0xFFFFFFFF, (counter >> 32) & 0xFFFFFFFF, block_len, flags]
    for r in range(7):
        g(s, 0, 4, 8, 12, m[0], m[1])
        g(s, 1, 5, 9, 13, m[2], m[3])
        g(s, 2, 6, 10, 14, m[4], m[5])
        g(s, 3, 7, 11, 15, m[6], m[7])
        g(s, 0, 5, 10, 15, m[8], m[9])
        g(s, 1, 6, 11, 12, m[10], m[11])
        g(s, 2, 7, 8, 13, m[12], m[13])
        g(s, 3, 4, 9, 14, m[14], m[15])
        if r < 6:
            m = [m[i] for i in MSG_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s

def blake3_hash(data: bytes) -> bytes:
    cv_stack = []
    chunk_counter = 0
    pos = 0
    n = len(data)
    while True:
        chunk = data[pos:pos + 1024]
        pos += len(chunk)
        is_last = (pos >= n)
        cv = list(IV)
        if len(chunk) == 0:
            out = compress(cv, b"", chunk_counter, 0, CHUNK_START | CHUNK_END | (ROOT if not cv_stack else 0))
            if not cv_stack:
                return struct.pack("<8I", *out[:8])
            new_cv = out[:8]
        else:
            bpos = 0
            while bpos < len(chunk):
                blk = chunk[bpos:bpos + 64]
                fl = 0
                if bpos == 0:
                    fl |= CHUNK_START
                if bpos + 64 >= len(chunk):
                    fl |= CHUNK_END
                    if is_last and not cv_stack:
                        fl |= ROOT
                out = compress(cv, blk, chunk_counter, len(blk), fl)
                cv = out[:8]
                bpos += 64
            if is_last and not cv_stack:
                return struct.pack("<8I", *out[:8])
            new_cv = cv
        if not is_last:
            chunk_counter += 1
            total = chunk_counter
            while (total & 1) == 0:
                left = cv_stack.pop()
                blk = struct.pack("<8I8I", *(left + new_cv))
                new_cv = compress(IV, blk, 0, 64, PARENT)[:8]
                total >>= 1
            cv_stack.append(new_cv)
        else:
            while cv_stack:
                left = cv_stack.pop()
                fl = PARENT | (ROOT if not cv_stack else 0)
                blk = struct.pack("<8I8I", *(left + new_cv))
                out = compress(IV, blk, 0, 64, fl)
                if not cv_stack:
                    return struct.pack("<8I", *out[:8])
                new_cv = out[:8]

cmd = sys.argv[1]
if cmd == "hash-file":
    print(blake3_hash(pathlib.Path(sys.argv[2]).read_bytes()).hex())
elif cmd == "verify-manifest":
    std_dir = pathlib.Path(sys.argv[2])
    toml_txt = (std_dir / "manifest.toml").read_text("utf-8")
    kidx_raw = (std_dir / "manifest.kidx").read_bytes()

    # Check zero host absolute paths
    assert str(std_dir) not in toml_txt, "manifest.toml leaked host path"

    # Parse manifest.toml
    mods = []
    cur = None
    std_ver = None
    std_merkle = None
    for line in toml_txt.splitlines():
        line = line.strip()
        if line.startswith("stdlib_version = "):
            std_ver = line.split('"')[1]
        elif line.startswith("stdlib_merkle = "):
            std_merkle = line.split('"')[1]
        elif line == "[[module]]":
            cur = {}
            mods.append(cur)
        elif cur is not None and " = " in line:
            k, v = line.split(" = ", 1)
            cur[k.strip()] = v.strip().strip('"')

    assert std_ver == "1.1.0", f"unexpected stdlib_version {std_ver}"
    assert len(mods) >= 190, f"expected >= 190 std modules, got {len(mods)}"
    paths = [m["path"] for m in mods]
    assert paths == sorted(paths), "modules not canonically sorted"

    layers = {m['path']: (m['layer'], m['kind']) for m in mods}
    for path, (layer, kind) in layers.items():
        assert layer in ('L0', 'L1', 'L2'), path
        assert kind in (('data', 'silicon') if layer == 'L0' else ('code',)), path
    for name in ('types', 'gpu/types', 'elf64_dyn', 'elf64_exe', 'macho64_exe', 'pe64_exe'):
        assert layers[f'std/{name}.asm'] == ('L0', 'data'), name
    for name in ('atomic', 'arch/cpu', 'ffi'):
        assert layers[f'std/{name}.asm'] == ('L0', 'silicon'), name
    assert layers['std/mem.hydro'] == ('L1', 'code')
    assert layers["std/bifrost/ergo_setup.hydro"] == ("L2", "code")
    for name in ('static', 'core'):
        assert layers[f'std/bifrost/{name}.asm'] == ('L2', 'code'), name
    print('  PASS: manifest layers and module kinds')

    # Recompute every file hash & merkle root independently
    merkle_input = bytearray()
    for m in mods:
        p = m["path"]
        assert p.startswith("std/") and p.endswith((".asm", ".hydro")), f"bad logical path {p}"
        fs = std_dir / p[4:]
        h = blake3_hash(fs.read_bytes())
        assert h.hex() == m["blake3"], f"blake3 mismatch for {p}"
        maj, mn, pat = [int(x) for x in m["version"].split(".")]
        merkle_input += p.encode("utf-8") + b"\x00"
        merkle_input += struct.pack("<HHHH", maj, mn, pat, 0)
        merkle_input += h

    expected_merkle = blake3_hash(bytes(merkle_input))
    assert expected_merkle.hex() == std_merkle, f"merkle mismatch: {expected_merkle.hex()} != {std_merkle}"

    # Verify binary manifest.kidx format
    magic, ver, cnt, pool_sz, smaj, smin, spat, spre = struct.unpack_from("<4sIIIHHHH", kidx_raw, 0)
    kidx_merkle = kidx_raw[24:56]
    assert magic == b"KIDX", f"bad kidx magic {magic}"
    assert ver == 1, f"bad kidx ver {ver}"
    assert cnt == len(mods), f"kidx count {cnt} != {len(mods)}"
    assert (smaj, smin, spat, spre) == (1, 1, 0, 0)
    assert kidx_merkle == expected_merkle, "kidx merkle mismatch"
    rec_off = 56
    pool_off = 56 + cnt * 48
    assert len(kidx_raw) == pool_off + pool_sz, "kidx size mismatch"
    for i, m in enumerate(mods):
        poff, plen, maj, mn, pat, pre = struct.unpack_from("<IIHHHH", kidx_raw, rec_off + i * 48)
        b3 = kidx_raw[rec_off + i * 48 + 16 : rec_off + i * 48 + 48]
        raw_p = kidx_raw[pool_off + poff : pool_off + poff + plen].decode("utf-8")
        assert kidx_raw[pool_off + poff + plen] == 0
        assert raw_p == m["path"]
        assert f"{maj}.{mn}.{pat}" == m["version"]
        assert pre == 0
        assert b3.hex() == m["blake3"]
    print(f"VERIFIED {cnt} modules, merkle={std_merkle[:16]}..., kidx={len(kidx_raw)}B")
PY

echo "--- 1. Root version.toml & sapphire/hydro version [--toml] ---"
python3 tools/version.py
KY_VERSION=$(awk -F'"' '/^sapphire = / {print $2}' version.toml)
HY_VERSION=$(awk -F'"' '/^hydro = / {print $2}' version.toml)
grep -q '^stdlib = "1.1.0"$' version.toml

KY_B3_EXP="$(python3 "$TMP/verify_b3.py" hash-file "$SAPPHIRE")"
HY_B3_EXP="$(python3 "$TMP/verify_b3.py" hash-file "$HYDRO")"

KY_VER_TXT="$("$SAPPHIRE" version -S "$ROOT/std")"
KY_VER_TOML="$("$SAPPHIRE" version --toml -S "$ROOT/std")"
grep -Fq "sapphire $KY_VERSION " <<< "$KY_VER_TXT"
grep -q "binary_blake3: $KY_B3_EXP" <<< "$KY_VER_TXT"
grep -Fxq "sapphire_version = \"$KY_VERSION\"" <<< "$KY_VER_TOML"
grep -q '^commit = ' <<< "$KY_VER_TOML"
grep -q "^binary_blake3 = \"$KY_B3_EXP\"$" <<< "$KY_VER_TOML"
python3 - "$SAPPHIRE" "$KY_VER_TXT" "$KY_VER_TOML" <<'PY'
import json, subprocess, sys
sap, text, toml = sys.argv[1:]
profiles = json.loads(subprocess.check_output([sap, 'inspect', 'abi', '--json']))['abis']
expected = ['x86', 'aarch64'] + [p['abi'] for p in profiles]
assert 'targets: ' + ', '.join(expected) in text.splitlines()
assert 'targets = ' + json.dumps(expected) in toml.splitlines()
assert json.loads(subprocess.check_output([sap, 'version', '--json']))['targets'] == expected
PY
grep -q '^stdlib_version = "1.1.0"$' <<< "$KY_VER_TOML"
grep -q '^stdlib_merkle = "[0-9a-f]\{64\}"$' <<< "$KY_VER_TOML"
echo "  PASS: sapphire version & --toml verified (binary_blake3=${KY_B3_EXP:0:16}...)"

HY_VER_TXT="$("$HYDRO" version -S "$ROOT/std")"
HY_VER_TOML="$("$HYDRO" version --toml -S "$ROOT/std")"
grep -Fq "hydro $HY_VERSION " <<< "$HY_VER_TXT"
grep -q "binary_blake3: $HY_B3_EXP" <<< "$HY_VER_TXT"
grep -Fxq "hydro_version = \"$HY_VERSION\"" <<< "$HY_VER_TOML"
grep -q '^commit = ' <<< "$HY_VER_TOML"
grep -q "^binary_blake3 = \"$HY_B3_EXP\"$" <<< "$HY_VER_TOML"
grep -q '^targets = \["portable", "aapcs64", "sysv_x64", "darwin_a64", "darwin_x64", "win64_x64", "win64_a64"\]$' <<< "$HY_VER_TOML"
grep -q '^stdlib_version = "1.1.0"$' <<< "$HY_VER_TOML"
grep -q '^stdlib_merkle = "[0-9a-f]\{64\}"$' <<< "$HY_VER_TOML"
echo "  PASS: hydro version & --toml verified (binary_blake3=${HY_B3_EXP:0:16}...)"

echo "--- 2. Sapphire module_version (0-byte import, org, errors) ---"
cat > "$TMP/mod_v120.asm" <<'ASM'
module_version 1, 2, 0
VAL = 120
region text
fn_v120:
	ret
end
ASM

cat > "$TMP/mod_v153.asm" <<'ASM'
module_version 1, 5, 3
VAL = 153
ASM

cat > "$TMP/mod_v119.asm" <<'ASM'
module_version 1, 1, 9
VAL = 119
ASM

cat > "$TMP/mod_v200.asm" <<'ASM'
module_version 2, 0, 0
VAL = 200
ASM

cat > "$TMP/mod_v025.asm" <<'ASM'
module_version 0, 2, 5
VAL = 25
ASM

cat > "$TMP/mod_v030.asm" <<'ASM'
module_version 0, 3, 0
VAL = 30
ASM

cat > "$TMP/mod_v003.asm" <<'ASM'
module_version 0, 0, 3
VAL = 3
ASM

cat > "$TMP/mod_v004.asm" <<'ASM'
module_version 0, 0, 4
VAL = 4
ASM

cat > "$TMP/mod_unver.asm" <<'ASM'
VAL = 999
ASM

# Zero-byte import + does not block org on both sysv_x64 and aapcs64
cat > "$TMP/zero_imp.asm" <<'ASM'
module_version 1, 0, 0
org 0x400000
import "mod_v120.asm" as m120 require ^1.2
import "mod_v153.asm" as m153 require ^1.2
import "mod_v153.asm" as m153_again require ^1.2.0
import "mod_v025.asm" as m025 require ^0.2.0
import "mod_v003.asm" as m003 require ^0.0.3
import "std/mem.hydro" as mem require ^1.0
assert m120.VAL == 120
assert m153.VAL == 153
assert m025.VAL == 25
assert m003.VAL == 3
ASM

"$SAPPHIRE" build --target sysv_x64 -S "$ROOT/std" "$TMP/zero_imp.asm" -o "$TMP/zero_x64.bin"
"$SAPPHIRE" build --target aapcs64 -S "$ROOT/std" "$TMP/zero_imp.asm" -o "$TMP/zero_a64.bin"
[ "$(wc -c < "$TMP/zero_x64.bin")" -eq 0 ]
[ "$(wc -c < "$TMP/zero_a64.bin")" -eq 0 ]
echo "  PASS: module_version emits 0 bytes on sysv_x64 & aapcs64, does not block org, and valid ^ constraints pass"

# Negative cases on sapphire (and C17 bootstrap parity if BOOTSTRAP_SAPPHIRE is set)
expect_ky_fail() {
    local label="$1"
    local src="$2"
    local expect_pat="$3"
    local out
    if out="$("$SAPPHIRE" build --target sysv_x64 -S "$ROOT/std" "$src" -o "$TMP/fail.bin" 2>&1)"; then
        echo "  FAIL: expected sapphire to reject $label, but it succeeded!"
        exit 1
    fi
    echo "$out" | grep -qiE "$expect_pat" || {
        echo "  FAIL: sapphire diagnostic for $label did not match /$expect_pat/: $out"
        exit 1
    }
    if [ -n "$BOOTSTRAP_SAPPHIRE" ]; then
        if "$BOOTSTRAP_SAPPHIRE" build --target sysv_x64 -S "$ROOT/std" "$src" -o "$TMP/fail_c17.bin" >/dev/null 2>&1; then
            echo "  FAIL: C17 bootstrap did not reject $label!"
            exit 1
        fi
    fi
    echo "  PASS: sapphire rejected $label ($out)"
}

cat > "$TMP/neg_119.asm" <<'ASM'
import "mod_v119.asm" as m require ^1.2
ASM
expect_ky_fail "1.1.9 vs ^1.2" "$TMP/neg_119.asm" "mod_v119\.asm.*1\.1\.9.*1\.2\.0"

cat > "$TMP/neg_200.asm" <<'ASM'
import "mod_v200.asm" as m require ^1.2
ASM
expect_ky_fail "2.0.0 vs ^1.2" "$TMP/neg_200.asm" "mod_v200\.asm.*2\.0\.0.*1\.2\.0"

cat > "$TMP/neg_030.asm" <<'ASM'
import "mod_v030.asm" as m require ^0.2
ASM
expect_ky_fail "0.3.0 vs ^0.2" "$TMP/neg_030.asm" "mod_v030\.asm.*0\.3\.0.*0\.2\.0"

cat > "$TMP/neg_004.asm" <<'ASM'
import "mod_v004.asm" as m require ^0.0.3
ASM
expect_ky_fail "0.0.4 vs ^0.0.3" "$TMP/neg_004.asm" "mod_v004\.asm.*0\.0\.4.*0\.0\.3"

cat > "$TMP/neg_unver.asm" <<'ASM'
import "mod_unver.asm" as m require ^1.2
ASM
expect_ky_fail "unversioned vs ^1.2" "$TMP/neg_unver.asm" "mod_unver\.asm.*no 'module_version'"

cat > "$TMP/neg_in_reg.asm" <<'ASM'
region text
	module_version 1, 0, 0
end
ASM
expect_ky_fail "module_version inside region" "$TMP/neg_in_reg.asm" "region"

cat > "$TMP/neg_dup.asm" <<'ASM'
module_version 1, 0, 0
module_version 1, 0, 1
ASM
expect_ky_fail "duplicate module_version" "$TMP/neg_dup.asm" "duplicate"

cat > "$TMP/neg_range.asm" <<'ASM'
module_version 1, 65536, 0
ASM
expect_ky_fail "module_version component > 65535" "$TMP/neg_range.asm" "65535|range"

cat > "$TMP/neg_cached.asm" <<'ASM'
import "mod_v119.asm" as m1 require ^1.1
import "mod_v119.asm" as m2 require ^1.2
ASM
expect_ky_fail "cached re-import 1.1.9 vs ^1.2" "$TMP/neg_cached.asm" "mod_v119\.asm.*1\.1\.9.*1\.2\.0"

echo "--- 3. Hydro module_version & import ... require ^M.m[.p] ---"
cat > "$TMP/hlib_120.hydro" <<'HYDRO'
module_version 1, 2, 0;

region text
export function add_one(x: u64): u64
    return x + 1
end
end
HYDRO

cat > "$TMP/hlib_153.hydro" <<'HYDRO'
module_version 1, 5, 3

region text
export function add_two(x: u64): u64
    return x + 2
end
end
HYDRO

cat > "$TMP/hlib_119.hydro" <<'HYDRO'
module_version 1, 1, 9

export function old_fn(x: u64): u64
    return x
end
HYDRO

cat > "$TMP/hlib_200.hydro" <<'HYDRO'
module_version 2, 0, 0

export function v2_fn(x: u64): u64
    return x
end
HYDRO

cat > "$TMP/hlib_unver.hydro" <<'HYDRO'
export function unver_fn(x: u64): u64
    return x
end
HYDRO

cat > "$TMP/hmain_ok.hydro" <<'HYDRO'
module_version 1, 0, 0
import "hlib_120.hydro" as h120 require ^1.2;
import "hlib_153.hydro" as h153 require ^1.2.0
import "std/mem.hydro" as mem require ^1.0

emit h120.text
emit h153.text
emit mem.text

function main(x: u64): u64
    return h120.add_one(x) + h153.add_two(x)
end
HYDRO

"$HYDRO" compile -S "$ROOT/std" -I "$TMP" "$TMP/hlib_120.hydro" -o "$TMP/hlib_120.asm"
"$HYDRO" compile -S "$ROOT/std" -I "$TMP" "$TMP/hlib_153.hydro" -o "$TMP/hlib_153.asm"
"$HYDRO" compile -S "$ROOT/std" -I "$TMP" "$TMP/hmain_ok.hydro" -o "$TMP/hmain_ok.asm"
grep -q '^module_version 1, 2, 0$' "$TMP/hlib_120.asm"
grep -q '^module_version 1, 0, 0$' "$TMP/hmain_ok.asm"
grep -q 'import "hlib_120.hydro" as h120 require \^1\.2\.0' "$TMP/hmain_ok.asm"
grep -q 'import "std/mem.hydro" as mem require \^1\.0\.0' "$TMP/hmain_ok.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts -S "$ROOT/std" -I "$TMP" "$TMP/hmain_ok.asm" >/dev/null
echo "  PASS: hydro module_version emission & valid ^1.2 imports (both .hydro and .asm) pass + sapphire contracts proven"

expect_hy_fail() {
    local label="$1"
    local src="$2"
    local expect_pat="$3"
    local out
    if out="$("$HYDRO" check -S "$ROOT/std" -I "$TMP" "$src" 2>&1)"; then
        echo "  FAIL: expected hydro to reject $label, but it succeeded!"
        exit 1
    fi
    echo "$out" | grep -qiE "$expect_pat" || {
        echo "  FAIL: hydro diagnostic for $label did not match /$expect_pat/: $out"
        exit 1
    }
    echo "  PASS: hydro rejected $label ($out)"
}

cat > "$TMP/hneg_119.hydro" <<'HYDRO'
import "hlib_119.hydro" as h require ^1.2
function f(): u64
    return 0
end
HYDRO
expect_hy_fail ".hydro 1.1.9 vs ^1.2" "$TMP/hneg_119.hydro" "hlib_119\.hydro.*1\.1\.9.*1\.2\.0"

cat > "$TMP/hneg_200.hydro" <<'HYDRO'
import "hlib_200.hydro" as h require ^1.2
function f(): u64
    return 0
end
HYDRO
expect_hy_fail ".hydro 2.0.0 vs ^1.2" "$TMP/hneg_200.hydro" "hlib_200\.hydro.*2\.0\.0.*1\.2\.0"

cat > "$TMP/hneg_unver.hydro" <<'HYDRO'
import "hlib_unver.hydro" as h require ^1.2
function f(): u64
    return 0
end
HYDRO
expect_hy_fail ".hydro unversioned vs ^1.2" "$TMP/hneg_unver.hydro" "hlib_unver\.hydro.*no 'module_version'"

cat > "$TMP/hneg_asm_ver.hydro" <<'HYDRO'
import "mod_v119.asm" as m require ^1.2
function f(): u64
    return 0
end
HYDRO
expect_hy_fail ".asm 1.1.9 vs ^1.2" "$TMP/hneg_asm_ver.hydro" "mod_v119\.asm.*1\.1\.9.*1\.2\.0"

cat > "$TMP/hneg_asm_unver.hydro" <<'HYDRO'
import "mod_unver.asm" as m require ^1.2
function f(): u64
    return 0
end
HYDRO
expect_hy_fail ".asm unversioned vs ^1.2" "$TMP/hneg_asm_unver.hydro" "mod_unver\.asm.*no 'module_version'"

cat > "$TMP/hneg_dup_mv.hydro" <<'HYDRO'
module_version 1, 0, 0
module_version 1, 0, 1
function f(): u64
    return 0
end
HYDRO
expect_hy_fail "duplicate module_version" "$TMP/hneg_dup_mv.hydro" "duplicate"

echo "--- 4. Deterministic sapphire std-manifest [--write | --check] ---"
TSTD="$TMP/std_copy"
cp -a "$ROOT/std" "$TSTD"
rm -f "$TSTD/manifest.toml" "$TSTD/manifest.kidx"

# Seed module_version 1, 0, 0 into temp copy's exe files if not yet merged
for gf in "$TSTD/abi/exe.asm" "$TSTD/exe.asm"; do
    if [ -f "$gf" ] && ! grep -q '^module_version ' "$gf"; then
        python3 -c '
import pathlib, sys
p = pathlib.Path(sys.argv[1])
lines = p.read_text("utf-8").splitlines(keepends=True)
i = 0
while i < len(lines) and lines[i].lstrip().startswith("//"):
    i += 1
while i < len(lines) and lines[i].strip() == "":
    i += 1
p.write_text("".join(lines[:i] + ["module_version 1, 0, 0\n\n"] + lines[i:]), "utf-8")
' "$gf"
    fi
done

"$SAPPHIRE" std-manifest --write -S "$TSTD"
cp "$TSTD/manifest.toml" "$TMP/m1.toml"
cp "$TSTD/manifest.kidx" "$TMP/m1.kidx"
"$SAPPHIRE" std-manifest --write -S "$TSTD"
cmp "$TMP/m1.toml" "$TSTD/manifest.toml"
cmp "$TMP/m1.kidx" "$TSTD/manifest.kidx"
echo "  PASS: std-manifest --write is byte-deterministic"

python3 "$TMP/verify_b3.py" verify-manifest "$TSTD"

"$SAPPHIRE" std-manifest --check -S "$TSTD"
echo "  PASS: std-manifest --check passes on clean tree"

expect_graph_error() {
    local mode out
    for mode in --check --write; do
        if out="$("$SAPPHIRE" std-manifest "$mode" -S "$TSTD" 2>&1)" || ! grep -Fq "$1" <<< "$out"; then
            echo "  FAIL: expected $mode to reject $1, got: $out"
            exit 1
        fi
    done
    cmp "$TMP/m1.toml" "$TSTD/manifest.toml"
    cmp "$TMP/m1.kidx" "$TSTD/manifest.kidx"
    echo "  PASS: --check and --write rejected $1"
}

printf '\nimport "std/mem.hydro" as mem\n' >> "$TSTD/types.asm"
expect_graph_error 'std/types.asm (L0) -> std/mem.hydro (L1)'
cp "$ROOT/std/types.asm" "$TSTD/types.asm"

printf '\n\tinclude once "./os/io.asm" // ignored suffix\n' >> "$TSTD/mem.hydro"
expect_graph_error 'std/mem.hydro (L1) -> std/os/io.asm (L2)'
cp "$ROOT/std/mem.hydro" "$TSTD/mem.hydro"

cat > "$TSTD/cycle_a.asm" <<'ASM'
module_version 1, 0, 0
import "std/cycle_b.asm" as other
// import "std/os/io.asm" as ignored
region text
	ret
end
ASM
cat > "$TSTD/cycle_b.asm" <<'ASM'
module_version 1, 0, 0
include "cycle_a.asm"
region text
	ret
end
ASM
expect_graph_error 'import cycle: std/cycle_a.asm -> std/cycle_b.asm -> std/cycle_a.asm'
rm "$TSTD/cycle_a.asm" "$TSTD/cycle_b.asm"

# Mutate a std/ file -> --check MUST fail naming the module
printf '\n// tamper\n' >> "$TSTD/mem.hydro"
if OUT="$("$SAPPHIRE" std-manifest --check -S "$TSTD" 2>&1)"; then
    echo "  FAIL: std-manifest --check passed after mutating std/mem.hydro!"
    exit 1
fi
echo "$OUT" | grep -q "modified std/mem.hydro" || {
    echo "  FAIL: expected modified std/mem.hydro diagnostic, got: $OUT"
    exit 1
}
echo "  PASS: std-manifest --check caught mutated file ($OUT)"

# Restore mem.asm and test added module detection
cp "$ROOT/std/mem.hydro" "$TSTD/mem.hydro"
cat > "$TSTD/zzz_extra.asm" <<'ASM'
module_version 1, 0, 0
ASM
if OUT="$("$SAPPHIRE" std-manifest --check -S "$TSTD" 2>&1)"; then
    echo "  FAIL: std-manifest --check passed after adding zzz_extra.asm!"
    exit 1
fi
echo "$OUT" | grep -q "added std/zzz_extra.asm" || {
    echo "  FAIL: expected added std/zzz_extra.asm diagnostic, got: $OUT"
    exit 1
}
echo "  PASS: std-manifest --check caught added module ($OUT)"

# Test missing module_version rejection
cat > "$TSTD/zzz_extra.asm" <<'ASM'
FOO = 1
ASM
if OUT="$("$SAPPHIRE" std-manifest --check -S "$TSTD" 2>&1)"; then
    echo "  FAIL: std-manifest --check passed with unversioned module!"
    exit 1
fi
echo "$OUT" | grep -q "missing 'module_version' in std/zzz_extra.asm" || {
    echo "  FAIL: expected missing module_version diagnostic, got: $OUT"
    exit 1
}
echo "  PASS: std-manifest rejected unversioned module ($OUT)"
rm -f "$TSTD/zzz_extra.asm"

# Test removed module detection
mv "$TSTD/mem.hydro" "$TMP/mem_saved.asm"
if OUT="$("$SAPPHIRE" std-manifest --check -S "$TSTD" 2>&1)"; then
    echo "  FAIL: std-manifest --check passed after removing std/mem.hydro!"
    exit 1
fi
echo "$OUT" | grep -q "removed std/mem.hydro" || {
    echo "  FAIL: expected removed std/mem.hydro diagnostic, got: $OUT"
    exit 1
}
echo "  PASS: std-manifest --check caught removed module ($OUT)"
mv "$TMP/mem_saved.asm" "$TSTD/mem.hydro"

# Test corrupted manifest.kidx detection
printf 'XXXX' >> "$TSTD/manifest.kidx"
if OUT="$("$SAPPHIRE" std-manifest --check -S "$TSTD" 2>&1)"; then
    echo "  FAIL: std-manifest --check passed after corrupting manifest.kidx!"
    exit 1
fi
echo "$OUT" | grep -q "manifest.kidx" || {
    echo "  FAIL: expected manifest.kidx mismatch diagnostic, got: $OUT"
    exit 1
}
echo "  PASS: std-manifest --check caught corrupted manifest.kidx ($OUT)"

echo "=== ALL VERSIONING & MANIFEST CHECKS PASSED ==="
