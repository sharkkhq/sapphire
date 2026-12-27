#!/usr/bin/env bash
# tools/update_bootstrap.sh — Promote verified Stage-1 == Stage-2 Sapphire binaries into bootstrap/ goldens
# Usage: bash tools/update_bootstrap.sh [--from ./sapphire]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAP="${1:-$ROOT/sapphire}"
if [ "${1:-}" = "--from" ]; then
	SAP="$2"
fi

test -x "$SAP" || { echo "error: $SAP not found or not executable (run 'make' first)" >&2; exit 2; }

STAGE="$(mktemp -d "${TMPDIR:-${RUNNER_TEMP:-/tmp}}/update_bootstrap.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

echo "=== 1. Cross-building all 3 host golden seeds from src/sapphire.asm (--no-cache) ==="
"$SAP" build --no-cache --target sysv_x64 src/sapphire.asm -o "$STAGE/sapphire-sysv_x64"
"$SAP" build --no-cache --target aapcs64 src/sapphire.asm -o "$STAGE/sapphire-aapcs64"
"$SAP" build --no-cache --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/sapphire-darwin_a64"
chmod +x "$STAGE"/sapphire-*

echo "=== 2. Verifying binary headers & signatures on all 3 goldens ==="
python3 - "$STAGE/sapphire-sysv_x64" "$STAGE/sapphire-aapcs64" "$STAGE/sapphire-darwin_a64" <<'PY'
import struct, sys

p_x64, p_a64, p_dar = sys.argv[1:4]
b = open(p_x64, "rb").read(20)
assert b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 62, "bad x86_64 ELF"
b = open(p_a64, "rb").read(20)
assert b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 183, "bad aarch64 ELF"
b = open(p_dar, "rb").read()
magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
assert magic == 0xfeedfacf and cputype == 0x0100000c, "bad darwin_a64 Mach-O"
off = 32
has_sig = False
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", b, off)
    if cmd == 0x1d:
        has_sig = True
    off += cmdsize
assert has_sig, "darwin_a64 golden missing LC_CODE_SIGNATURE"
print("  PASS: ELF64 x86-64, ELF64 AArch64, and signed Mach-O arm64 headers valid")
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
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --target sysv_x64 src/sapphire.asm -o "$STAGE/chk/sapphire-sysv_x64"
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --target aapcs64 src/sapphire.asm -o "$STAGE/chk/sapphire-aapcs64"
"$STAGE/sapphire-${HOST_ABI}" build --no-cache --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk/sapphire-darwin_a64"
cmp "$STAGE/sapphire-sysv_x64"   "$STAGE/chk/sapphire-sysv_x64"
cmp "$STAGE/sapphire-aapcs64"    "$STAGE/chk/sapphire-aapcs64"
cmp "$STAGE/sapphire-darwin_a64" "$STAGE/chk/sapphire-darwin_a64"
chmod +x "$STAGE/chk/sapphire-${HOST_ABI}"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --target sysv_x64 src/sapphire.asm -o "$STAGE/chk3/sapphire-sysv_x64"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --target aapcs64 src/sapphire.asm -o "$STAGE/chk3/sapphire-aapcs64"
"$STAGE/chk/sapphire-${HOST_ABI}" build --no-cache --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk3/sapphire-darwin_a64"
cmp "$STAGE/chk/sapphire-sysv_x64"   "$STAGE/chk3/sapphire-sysv_x64"
cmp "$STAGE/chk/sapphire-aapcs64"    "$STAGE/chk3/sapphire-aapcs64"
cmp "$STAGE/chk/sapphire-darwin_a64" "$STAGE/chk3/sapphire-darwin_a64"
echo "  PASS: new ${HOST_ABI} golden reproduces all 3 goldens byte-for-byte across Stage-1 == Stage-2 == Stage-3 (--no-cache)!"

if [ "$HOST_ABI" = "sysv_x64" ] && command -v qemu-aarch64 >/dev/null 2>&1; then
	mkdir -p "$STAGE/chk_a64"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --no-cache --target aapcs64 src/sapphire.asm -o "$STAGE/chk_a64/sapphire-aapcs64"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --no-cache --target sysv_x64 src/sapphire.asm -o "$STAGE/chk_a64/sapphire-sysv_x64"
	cmp "$STAGE/sapphire-aapcs64" "$STAGE/chk_a64/sapphire-aapcs64"
	cmp "$STAGE/sapphire-sysv_x64" "$STAGE/chk_a64/sapphire-sysv_x64"
	echo "  PASS: new aapcs64 golden self-hosts & cross-builds sysv_x64 byte-identically under qemu-aarch64!"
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
