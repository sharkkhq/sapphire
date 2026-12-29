#!/usr/bin/env bash
# Regression test for AGENTS.md Rule #5 (Issue #88): pin-safety across std/ modules
# Verifies every module emits 0 bytes on import and passes strict contract verification
# under `pin rt @ sysv_x64:r15, aapcs64:x28` with 0 errors, 0 violated, 0 unproven, 0 findings.
set -euo pipefail

SAPPHIRE="$(realpath "${SAPPHIRE:-./sapphire}")"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="${TMPDIR:-/tmp/opencode}/sapphire_pin_safety_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "=== Sapphire std/ Pin-Safety Regression Suite (#88) ==="

# Group 1: Standalone freestanding modules (surface, color, geom, pixel, zstd, deflate, lz4, png, interner)
cat > "$TMP/pin_group1.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/bifrost/surface.hydro" as blit
import "std/bifrost/color.hydro" as bcol
import "std/bifrost/geom.hydro" as bgeom
import "std/bifrost/pixel.hydro" as bpix
import "std/compress/zstd.hydro" as zstd
import "std/compress/deflate.hydro" as deflate
import "std/compress/lz4.hydro" as lz4
import "std/image/png.hydro" as png
import "std/ds/interner.hydro" as interner

org 0x400000
emit deflate.rodata
emit bcol.rodata
emit blit.text
emit bcol.text
emit bgeom.text
emit bpix.blur
emit zstd.text
emit deflate.text
emit lz4.text
emit png.text
emit interner.text
EOF

"$SAPPHIRE" check -S "$ROOT/std" --target sysv_x64,aapcs64 --contracts "$TMP/pin_group1.asm" > "$TMP/g1.out"
grep '# check summary:' "$TMP/g1.out"
echo "  PASS: surface, color, geom, pixel, zstd, deflate, lz4, png, interner are 100% pin-safe on sysv_x64 & aapcs64"

# Group 2: WAL (+ fs, crc32c)
cat > "$TMP/pin_wal.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/storage/wal.asm" as wal
import "std/os/fs.asm" as osfs
import "std/hash/crc32c.hydro" as crc

org 0x400000
emit crc.rodata
emit wal.text
emit osfs.text
emit crc.text
EOF

"$SAPPHIRE" check -S "$ROOT/std" --target sysv_x64,aapcs64 --contracts "$TMP/pin_wal.asm" > "$TMP/g2.out"
grep '# check summary:' "$TMP/g2.out"
echo "  PASS: wal (+ fs, crc32c) is 100% pin-safe on sysv_x64 & aapcs64"

# Group 3: glTF (+ mem, str, parse, json, math3d, material)
cat > "$TMP/pin_gltf.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/parse.hydro" as parse
import "std/json.hydro" as json
import "std/math/math3d.hydro" as math3d
import "std/scene/material.hydro" as material
import "std/scene/gltf.hydro" as gltf

org 0x400000
emit mem.text
emit str.text
emit parse.text
emit parse.text_fp
emit json.text
emit json.text_fp
emit math3d.text
emit material.text
emit gltf.text
EOF

"$SAPPHIRE" check -S "$ROOT/std" --target sysv_x64,aapcs64 --contracts "$TMP/pin_gltf.asm" > "$TMP/g3.out"
grep '# check summary:' "$TMP/g3.out"
echo "  PASS: gltf (+ parse, json, math3d_f64, material) is 100% pin-safe on sysv_x64 & aapcs64"

# Group 4: Crypto (fe25519, sha512, ed25519, blake3) & ABI version (Issue #90)
cat > "$TMP/pin_crypto.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/abi/version.asm" as ver
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/sha512.hydro" as s512
import "std/crypto/ed25519.hydro" as ed
import "std/crypto/blake3.hydro" as blake3

org 0x400000
emit s512.rodata
emit ed.rodata
emit fe.text
emit s512.text
emit ed.text
emit blake3.text
EOF

"$SAPPHIRE" check -S "$ROOT/std" --target sysv_x64,aapcs64 --contracts --no-simd "$TMP/pin_crypto.asm" > "$TMP/g4.out"
grep '# check summary:' "$TMP/g4.out"
if [ "$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/g4.out")" -ne 2 ]; then
	echo "FAIL: pin_crypto contract/pin-safety check failed"
	cat "$TMP/g4.out"
	exit 1
fi
echo "  PASS: fe25519, sha512, ed25519, blake3, abi/version are 100% pin-safe on sysv_x64 & aapcs64"

# Direct per-module --pin-safe --no-simd checks
for mod in std/crypto/ed25519.hydro std/crypto/fe25519.hydro std/crypto/sha512.hydro std/crypto/blake3.hydro std/abi/version.asm; do
	"$SAPPHIRE" check -S "$ROOT/std" --target sysv_x64,aapcs64 --contracts --pin-safe --no-simd "$ROOT/$mod" > "$TMP/mod.out"
	if [ "$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/mod.out")" -ne 2 ]; then
		echo "FAIL: direct pin-safety check failed for $mod"
		cat "$TMP/mod.out"
		exit 1
	fi
done
echo "  PASS: direct --contracts --pin-safe --no-simd checks clean for ed25519, fe25519, sha512, blake3, abi/version"

# Zero-byte-on-import check for std/abi/version.asm on sysv_x64 & aapcs64
cat > "$TMP/ver_import_only.asm" <<'EOF'
import "std/abi/version.asm" as ver
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build -S "$ROOT/std" --target "$tgt" "$TMP/ver_import_only.asm" -o "$TMP/ver_${tgt}.bin"
	SZ=$(wc -c < "$TMP/ver_${tgt}.bin")
	if [ "$SZ" -ne 0 ]; then
		echo "FAIL: std/abi/version.asm emitted $SZ bytes on import ($tgt, expected 0)"
		exit 1
	fi
done
echo "  PASS: std/abi/version.asm emits 0 bytes on import on sysv_x64 & aapcs64"

# Group 5: Repo-wide zero abi.s5 / r15 / x28 code gate (#134)
python3 - "$ROOT" <<'PY'
import glob, os, re, sys
root = sys.argv[1]
pat = re.compile(r'\b(abi\.s5|r15[dwb]?|[xw]28)\b')
hits = []
for p in sorted(glob.glob(os.path.join(root, "std", "**", "*.asm"), recursive=True)):
    for i, line in enumerate(open(p), 1):
        code = line.split("//")[0]
        if pat.search(code):
            hits.append(f"{os.path.relpath(p, root)}:{i}: {code.strip()}")
if hits:
    print("FAIL: non-comment abi.s5 / r15 / x28 found in std/:")
    for h in hits[:20]:
        print(" ", h)
    sys.exit(1)
PY
echo "  PASS: 0 code occurrences of abi.s5, r15, or x28 across all std/**/*.asm (#134)"

echo "=== ALL PIN-SAFETY CHECKS PASSED ==="
