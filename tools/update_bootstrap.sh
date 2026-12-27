#!/usr/bin/env bash
# tools/update_bootstrap.sh — Promote verified Stage-1 == Stage-2 Sapphire binaries into bootstrap/ goldens
# Usage: bash tools/update_bootstrap.sh [--from ./sapphire]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAP="${1:-$ROOT/sapphire}"
if [ "${1:-}" = "--from" ]; then
	test $# -ge 2 || { echo "Usage: bash tools/update_bootstrap.sh [--from ./sapphire]" >&2; exit 2; }
	SAP="$2"
fi

test -x "$SAP" || { echo "error: $SAP not found or not executable (run 'make' first)" >&2; exit 2; }

STAGE="$(mktemp -d "${TMPDIR:-${RUNNER_TEMP:-/tmp}}/update_bootstrap.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

echo "=== 1. Cross-building all 3 host golden seeds from src/sapphire.asm (--no-cache --no-legacy-hydro-text) ==="
"$SAP" build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o "$STAGE/sapphire-sysv_x64"
"$SAP" build --no-cache --no-legacy-hydro-text --target aapcs64 src/sapphire.asm -o "$STAGE/sapphire-aapcs64"
"$SAP" build --no-cache --no-legacy-hydro-text --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/sapphire-darwin_a64"
chmod +x "$STAGE"/sapphire-*

echo "=== 2. Verifying binary headers & signatures on all 3 goldens ==="
python3 - "$STAGE/sapphire-sysv_x64" "$STAGE/sapphire-aapcs64" "$STAGE/sapphire-darwin_a64" <<'PY'
import struct, sys

p_x64, p_a64, p_dar = sys.argv[1:4]
b = open(p_x64, "rb").read(20)
if not (b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 62):
    raise SystemExit("bad x86_64 ELF")
b = open(p_a64, "rb").read(20)
if not (b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 183):
    raise SystemExit("bad aarch64 ELF")
b = open(p_dar, "rb").read()
magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
if not (magic == 0xfeedfacf and cputype == 0x0100000c):
    raise SystemExit("bad darwin_a64 Mach-O")
off = 32
has_dyld_info = False
has_sig = False
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", b, off)
    if cmd == 0x80000022:  # LC_DYLD_INFO_ONLY
        if cmdsize == 48 and b[off + 8 : off + 48] == bytes(40):
            has_dyld_info = True
    if cmd == 0x1d:  # LC_CODE_SIGNATURE
        if cmdsize != 16:
            raise SystemExit(f"bad LC_CODE_SIGNATURE cmdsize {cmdsize}")
        dataoff, datasize = struct.unpack_from("<II", b, off + 8)
        if dataoff + datasize > len(b) or datasize < 12:
            raise SystemExit("LC_CODE_SIGNATURE payload out of bounds")
        sig = b[dataoff : dataoff + datasize]
        sb_magic, sb_len, sb_count = struct.unpack_from(">III", sig, 0)
        if sb_magic != 0xfade0cc0 or sb_len > datasize or sb_count < 1:
            raise SystemExit(f"bad SuperBlob header: magic=0x{sb_magic:x} len={sb_len} count={sb_count}")
        has_cd = False
        for i in range(sb_count):
            _btype, boff = struct.unpack_from(">II", sig, 12 + i * 8)
            if boff + 8 <= len(sig):
                bmagic, _blen = struct.unpack_from(">II", sig, boff)
                if bmagic == 0xfade0c02:
                    has_cd = True
        if not has_cd:
            raise SystemExit("LC_CODE_SIGNATURE missing CodeDirectory (0xfade0c02)")
        has_sig = True
    off += cmdsize
if not has_dyld_info:
    raise SystemExit("darwin_a64 golden missing or non-empty LC_DYLD_INFO_ONLY")
if not has_sig:
    raise SystemExit("darwin_a64 golden missing LC_CODE_SIGNATURE")
print("  PASS: ELF64 x86-64, ELF64 AArch64, and signed Mach-O arm64 headers + SuperBlob/CodeDirectory valid")
PY

echo "=== 3. Verifying Stage-0 -> Stage-1 == Stage-2 fixed point with new goldens ==="
HOST_ABI="${HOST_ABI:-}"
if [ -z "$HOST_ABI" ]; then
	case "$(uname -s)-$(uname -m)" in
		Darwin-arm64|Darwin-aarch64) HOST_ABI="darwin_a64" ;;
		Linux-x86_64)                HOST_ABI="sysv_x64" ;;
		Linux-aarch64|Linux-arm64)   HOST_ABI="aapcs64" ;;
		*) echo "error: unsupported host $(uname -s)-$(uname -m)" >&2; exit 2 ;;
	esac
fi

mkdir -p "$STAGE/chk" "$STAGE/chk3"
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o "$STAGE/chk/sapphire-sysv_x64"
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target aapcs64 src/sapphire.asm -o "$STAGE/chk/sapphire-aapcs64"
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk/sapphire-darwin_a64"
cmp "$STAGE/sapphire-sysv_x64"   "$STAGE/chk/sapphire-sysv_x64"
cmp "$STAGE/sapphire-aapcs64"    "$STAGE/chk/sapphire-aapcs64"
cmp "$STAGE/sapphire-darwin_a64" "$STAGE/chk/sapphire-darwin_a64"
chmod +x "$STAGE/chk/sapphire-${HOST_ABI}"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o "$STAGE/chk3/sapphire-sysv_x64"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target aapcs64 src/sapphire.asm -o "$STAGE/chk3/sapphire-aapcs64"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --no-legacy-hydro-text --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk3/sapphire-darwin_a64"
cmp "$STAGE/chk/sapphire-sysv_x64"   "$STAGE/chk3/sapphire-sysv_x64"
cmp "$STAGE/chk/sapphire-aapcs64"    "$STAGE/chk3/sapphire-aapcs64"
cmp "$STAGE/chk/sapphire-darwin_a64" "$STAGE/chk3/sapphire-darwin_a64"
echo "  PASS: new ${HOST_ABI} golden reproduces all 3 goldens byte-for-byte across Stage-1 == Stage-2 == Stage-3 (--no-cache --no-legacy-hydro-text)!"

if [ "$HOST_ABI" = "sysv_x64" ] && command -v qemu-aarch64 >/dev/null 2>&1; then
	mkdir -p "$STAGE/chk_a64" "$STAGE/chk_a64_s3"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text --target aapcs64 src/sapphire.asm -o "$STAGE/chk_a64/sapphire-aapcs64"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o "$STAGE/chk_a64/sapphire-sysv_x64"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk_a64/sapphire-darwin_a64"
	cmp "$STAGE/sapphire-aapcs64"    "$STAGE/chk_a64/sapphire-aapcs64"
	cmp "$STAGE/sapphire-sysv_x64"   "$STAGE/chk_a64/sapphire-sysv_x64"
	cmp "$STAGE/sapphire-darwin_a64" "$STAGE/chk_a64/sapphire-darwin_a64"
	chmod +x "$STAGE/chk_a64/sapphire-aapcs64"
	qemu-aarch64 "$STAGE/chk_a64/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text --target aapcs64 src/sapphire.asm -o "$STAGE/chk_a64_s3/sapphire-aapcs64"
	cmp "$STAGE/chk_a64/sapphire-aapcs64" "$STAGE/chk_a64_s3/sapphire-aapcs64"
	echo "  PASS: new aapcs64 golden self-hosts (Stage-1..3) & cross-builds sysv_x64 + darwin_a64 byte-identically under qemu-aarch64!"
fi

SAPPHIRE="$STAGE/sapphire-${HOST_ABI}" bash "$ROOT/tests/test_exe_seams.sh"

echo "=== 4. Promoting verified goldens into bootstrap/ ==="
mkdir -p "$ROOT/bootstrap"
mv -f "$STAGE/sapphire-sysv_x64"   "$ROOT/bootstrap/sapphire-sysv_x64"
mv -f "$STAGE/sapphire-aapcs64"    "$ROOT/bootstrap/sapphire-aapcs64"
mv -f "$STAGE/sapphire-darwin_a64" "$ROOT/bootstrap/sapphire-darwin_a64"
(
	cd "$ROOT/bootstrap"
	if command -v sha256sum >/dev/null 2>&1; then
		LC_ALL=C sha256sum sapphire-aapcs64 sapphire-darwin_a64 sapphire-sysv_x64 > SHA256SUMS
	else
		LC_ALL=C shasum -a 256 sapphire-aapcs64 sapphire-darwin_a64 sapphire-sysv_x64 > SHA256SUMS
	fi
)
cp -f "$ROOT/bootstrap/sapphire-${HOST_ABI}" "$ROOT/bootstrap/sapphire"
chmod +x "$ROOT/bootstrap/sapphire"
cat "$ROOT/bootstrap/SHA256SUMS"
echo "=== Golden bootstrap seeds updated cleanly ==="
