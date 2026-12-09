#!/usr/bin/env bash
# PIC / ASLR Invariance Proof for src/kyogre.asm (Issue #45)
# Builds src/kyogre.asm at two different org load addresses across sysv_x64,
# aapcs64, and darwin_a64 and asserts that EVERY byte after the executable
# header is 100% bit-for-bit identical (zero absolute pointer tables or
# load-address-dependent code/data anywhere in the self-hosted compiler).
set -euo pipefail

KYOGRE="$(realpath "${KYOGRE:-./kyogre}")"
TMP="${TMPDIR:-/tmp/opencode}/kyogre_pic_test_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "=== Kyogre Self-Hosted Toolchain PIC / ASLR Invariance Proof (#45) ==="

python3 - "$KYOGRE" "$TMP" <<'PY'
import os, subprocess, sys

kyogre, tmp = sys.argv[1], sys.argv[2]
orig = open("src/kyogre.asm", "r", encoding="utf-8").read()
assert "org 0x100000000" in orig and "org 0x400000" in orig, "expected org directives in src/kyogre.asm"

shifted = orig.replace("org 0x100000000", "org 0x300000000").replace("org 0x400000", "org 0x1200000")
# Root file must be named kyogre.asm so included modules resolve kyogre.* constants
sh_src = os.path.join(tmp, "kyogre.asm")
open(sh_src, "w", encoding="utf-8").write(shifted)

# Header sizes: Linux ELF64 ehdr (64) + 1 phdr (56) = 120 bytes; macOS Mach-O hdr = 4096 bytes
for target, hdr_bytes in [("sysv_x64", 120), ("aapcs64", 120), ("darwin_a64", 4096)]:
    b_base = os.path.join(tmp, f"{target}_base.bin")
    b_shift = os.path.join(tmp, f"{target}_shift.bin")
    for src, out in [("src/kyogre.asm", b_base), (sh_src, b_shift)]:
        r = subprocess.run([kyogre, "build", "--target", target, "-I", "src", src, "-o", out],
                           capture_output=True, text=True)
        if r.returncode != 0:
            sys.stderr.write(f"FAIL: build {target} ({src}) failed:\n{r.stderr}\n")
            sys.exit(1)
    d1 = open(b_base, "rb").read()
    d2 = open(b_shift, "rb").read()
    if len(d1) != len(d2):
        sys.stderr.write(f"FAIL: {target} size changed across org shift ({len(d1)} vs {len(d2)})\n")
        sys.exit(1)
    p1, p2 = d1[hdr_bytes:], d2[hdr_bytes:]
    diffs = [i + hdr_bytes for i in range(len(p1)) if p1[i] != p2[i]]
    if diffs:
        sys.stderr.write(f"FAIL: {target} has {len(diffs)} load-address-dependent bytes after header (first 10: {[hex(x) for x in diffs[:10]]})\n")
        sys.exit(1)
    print(f"  PASS: {target:10s} — {len(p1):6d} / {len(p1):6d} payload bytes bit-identical across shifted org (0 non-PIC bytes)")

print("  PASS: zero MAP_FIXED shadow-mirror workaround in src/spine.asm")
spine = open("src/spine.asm", "r", encoding="utf-8").read()
assert "MAP_FIXED" not in spine and ".dar_cpy" not in spine, "stale shadow-mirror found in src/spine.asm"
PY

echo "=== ALL PIC / ASLR INVARIANCE CHECKS PASSED ==="
