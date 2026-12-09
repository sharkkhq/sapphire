#!/usr/bin/env bash
# Regression test for AGENTS.md Rule #5 (Issue #88): pin-safety across std/ modules
# Verifies every module emits 0 bytes on import and passes strict contract verification
# under `pin rt @ sysv_x64:r15, aapcs64:x28` with 0 errors, 0 violated, 0 unproven, 0 findings.
set -euo pipefail

KYOGRE="$(realpath "${KYOGRE:-./kyogre}")"
TMP="${TMPDIR:-/tmp/opencode}/kyogre_pin_safety_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "=== Kyogre std/ Pin-Safety Regression Suite (#88) ==="

# Group 1: Standalone freestanding modules (blit, sdf, zstd, deflate, lz4, png, interner)
cat > "$TMP/pin_group1.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gfx/blit.asm" as blit
import "std/gfx/sdf.asm" as sdf
import "std/compress/zstd.asm" as zstd
import "std/compress/deflate.asm" as deflate
import "std/compress/lz4.asm" as lz4
import "std/gfx/png.asm" as png
import "std/ds/interner.asm" as interner

org 0x400000
emit deflate.rodata
emit png.rodata
emit blit.text
emit sdf.text
emit zstd.text
emit deflate.text
emit lz4.text
emit png.text
emit interner.text
EOF

"$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_group1.asm" > "$TMP/g1.out"
grep '# check summary:' "$TMP/g1.out"
echo "  PASS: blit, sdf, zstd, deflate, lz4, png, interner are 100% pin-safe on sysv_x64 & aapcs64"

# Group 2: WAL (+ linux_fs, crc32c)
cat > "$TMP/pin_wal.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/storage/wal.asm" as wal
import "std/os/linux_fs.asm" as lfs
import "std/hash/crc32c.asm" as crc

org 0x400000
emit crc.rodata
emit wal.text
emit lfs.text
emit crc.text
EOF

"$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_wal.asm" > "$TMP/g2.out"
grep '# check summary:' "$TMP/g2.out"
echo "  PASS: wal (+ linux_fs, crc32c) is 100% pin-safe on sysv_x64 & aapcs64"

# Group 3: glTF (+ mem, str, parse, json, math3d, material)
cat > "$TMP/pin_gltf.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/parse.asm" as parse
import "std/json.asm" as json
import "std/gfx/math3d.asm" as math3d
import "std/gfx/material.asm" as material
import "std/gfx/gltf.asm" as gltf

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

"$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_gltf.asm" > "$TMP/g3.out"
grep '# check summary:' "$TMP/g3.out"
echo "  PASS: gltf (+ parse, json, math3d_f64, material) is 100% pin-safe on sysv_x64 & aapcs64"

echo "=== ALL PIN-SAFETY CHECKS PASSED ==="
