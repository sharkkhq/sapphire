#!/usr/bin/env bash
# PIC / ASLR Invariance Proof for src/sapphire.asm (#45) and tools/hydro/hydro.asm (#92)
# Builds each root binary at two different org load addresses across sysv_x64,
# aapcs64, and darwin_a64 and asserts that EVERY byte after the executable
# header is 100% bit-for-bit identical (zero absolute pointer tables or
# load-address-dependent code/data anywhere in the self-hosted toolchain).
set -euo pipefail

SAPPHIRE="$(realpath "${SAPPHIRE:-./sapphire}")"
TMP="${TMPDIR:-/tmp/opencode}/sapphire_pic_test_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

echo "=== Sapphire Self-Hosted Toolchain PIC / ASLR Invariance Proof (#45, #92) ==="

python3 - "$SAPPHIRE" "$TMP" <<'PY'
import os, subprocess, sys

sapphire, tmp = sys.argv[1], sys.argv[2]

BINARIES = [
    ("sapphire", "src/sapphire.asm", "src", "src/spine.asm", "org 0x100000000", "org 0x300000000", "org 0x400000", "org 0x1200000"),
    ("hydro", "tools/hydro/hydro.asm", "tools/hydro", "tools/hydro/spine.asm", "org 0x200000000", "org 0x300000000", "org 0x400000", "org 0x1200000"),
]

# Header sizes: Linux ELF64 ehdr (64) + 1 phdr (56) = 120 bytes; macOS Mach-O hdr = 4096 bytes
TARGETS = [("sysv_x64", 120), ("aapcs64", 120), ("darwin_a64", 4096)]

for name, root_path, inc_dir, spine_path, dar_org, dar_shift, elf_org, elf_shift in BINARIES:
    orig = open(root_path, "r", encoding="utf-8").read()
    assert dar_org in orig and elf_org in orig, f"expected org directives in {root_path}"

    shifted = orig.replace(dar_org, dar_shift).replace(elf_org, elf_shift)
    # Root file must preserve its basename so included modules resolve <root>.* constants
    sh_dir = os.path.join(tmp, name)
    os.makedirs(sh_dir, exist_ok=True)
    sh_src = os.path.join(sh_dir, os.path.basename(root_path))
    open(sh_src, "w", encoding="utf-8").write(shifted)

    for target, hdr_bytes in TARGETS:
        b_base = os.path.join(sh_dir, f"{target}_base.bin")
        b_shift = os.path.join(sh_dir, f"{target}_shift.bin")
        for src, out in [(root_path, b_base), (sh_src, b_shift)]:
            r = subprocess.run([sapphire, "build", "--no-cache", "--target", target, "-I", inc_dir, src, "-o", out],
                               capture_output=True, text=True)
            if r.returncode != 0:
                sys.stderr.write(f"FAIL: {name} build {target} ({src}) failed:\n{r.stderr}\n")
                sys.exit(1)
        d1 = open(b_base, "rb").read()
        d2 = open(b_shift, "rb").read()
        if len(d1) != len(d2):
            sys.stderr.write(f"FAIL: {name} {target} size changed across org shift ({len(d1)} vs {len(d2)})\n")
            sys.exit(1)
        p1, p2 = d1[hdr_bytes:], d2[hdr_bytes:]
        diffs = [i + hdr_bytes for i in range(len(p1)) if p1[i] != p2[i]]
        if diffs:
            sys.stderr.write(f"FAIL: {name} {target} has {len(diffs)} load-address-dependent bytes after header (first 10: {[hex(x) for x in diffs[:10]]})\n")
            sys.exit(1)
        print(f"  PASS: {name:6s} {target:10s} — {len(p1):6d} / {len(p1):6d} payload bytes bit-identical across shifted org (0 non-PIC bytes)")

    spine = open(spine_path, "r", encoding="utf-8").read()
    assert "MAP_FIXED" not in spine and ".dar_cpy" not in spine and ".hdar_cpy" not in spine, \
        f"stale shadow-mirror found in {spine_path}"
    print(f"  PASS: zero MAP_FIXED shadow-mirror workaround in {spine_path}")
PY

echo "=== ALL PIC / ASLR INVARIANCE CHECKS PASSED ==="
