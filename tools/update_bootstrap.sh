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

echo "=== 1. Cross-building all 5 host golden seeds from src/sapphire.asm ==="
"$SAP" build --target sysv_x64 src/sapphire.asm -o "$STAGE/sapphire-sysv_x64"
"$SAP" build --target aapcs64 src/sapphire.asm -o "$STAGE/sapphire-aapcs64"
"$SAP" build --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/sapphire-darwin_a64"
"$SAP" build --target win64_a64 src/sapphire.asm -o "$STAGE/sapphire-win64_a64.exe"
"$SAP" build --target sysv_x64 -D SAP_WINDOWS_X64 src/sapphire.asm -o "$STAGE/sapphire-win64_x64.exe"
chmod +x "$STAGE"/sapphire-*

echo "=== 2. Verifying binary headers & signatures on all 5 goldens ==="
python3 - "$STAGE/sapphire-sysv_x64" "$STAGE/sapphire-aapcs64" "$STAGE/sapphire-darwin_a64" "$STAGE/sapphire-win64_a64.exe" "$STAGE/sapphire-win64_x64.exe" <<'PY'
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
for path, machine in zip(sys.argv[4:], (0xaa64, 0x8664), strict=True):
    b = open(path, 'rb').read()
    pe = struct.unpack_from('<I', b, 60)[0]
    assert b[:2] == b'MZ' and b[pe:pe+4] == b'PE\0\0', f'bad PE signature: {path}'
    assert struct.unpack_from('<H', b, pe+4)[0] == machine and struct.unpack_from('<H', b, pe+24)[0] == 0x20b, f'bad PE32+: {path}'
print('  PASS: ELF64, signed Mach-O arm64 and both PE32+ headers valid')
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

mkdir -p "$STAGE/chk"
"$STAGE/sapphire-${HOST_ABI}" build --target sysv_x64 src/sapphire.asm -o "$STAGE/chk/sapphire-sysv_x64"
"$STAGE/sapphire-${HOST_ABI}" build --target aapcs64 src/sapphire.asm -o "$STAGE/chk/sapphire-aapcs64"
"$STAGE/sapphire-${HOST_ABI}" build --target darwin_a64 --sign-macho src/sapphire.asm -o "$STAGE/chk/sapphire-darwin_a64"
"$STAGE/sapphire-${HOST_ABI}" build --target win64_a64 src/sapphire.asm -o "$STAGE/chk/sapphire-win64_a64.exe"
"$STAGE/sapphire-${HOST_ABI}" build --target sysv_x64 -D SAP_WINDOWS_X64 src/sapphire.asm -o "$STAGE/chk/sapphire-win64_x64.exe"
cmp "$STAGE/sapphire-win64_x64.exe" "$STAGE/chk/sapphire-win64_x64.exe"
cmp "$STAGE/sapphire-win64_a64.exe" "$STAGE/chk/sapphire-win64_a64.exe"
cmp "$STAGE/sapphire-sysv_x64"   "$STAGE/chk/sapphire-sysv_x64"
cmp "$STAGE/sapphire-aapcs64"    "$STAGE/chk/sapphire-aapcs64"
cmp "$STAGE/sapphire-darwin_a64" "$STAGE/chk/sapphire-darwin_a64"
echo "  PASS: new ${HOST_ABI} golden reproduces all 5 goldens byte-for-byte!"

if [ "$HOST_ABI" = "sysv_x64" ] && command -v qemu-aarch64 >/dev/null 2>&1; then
	mkdir -p "$STAGE/chk_a64"
	qemu-aarch64 "$STAGE/sapphire-aapcs64" build --target aapcs64 src/sapphire.asm -o "$STAGE/chk_a64/sapphire-aapcs64"
	cmp "$STAGE/sapphire-aapcs64" "$STAGE/chk_a64/sapphire-aapcs64"
	echo "  PASS: new aapcs64 golden self-hosts byte-identically under qemu-aarch64!"
fi

echo "=== 4. Promoting verified goldens into bootstrap/ ==="
mkdir -p "$ROOT/bootstrap"
mv -f "$STAGE/sapphire-win64_x64.exe" "$ROOT/bootstrap/sapphire-win64_x64.exe"
mv -f "$STAGE/sapphire-win64_a64.exe" "$ROOT/bootstrap/sapphire-win64_a64.exe"
mv -f "$STAGE/sapphire-sysv_x64"   "$ROOT/bootstrap/sapphire-sysv_x64"
mv -f "$STAGE/sapphire-aapcs64"    "$ROOT/bootstrap/sapphire-aapcs64"
mv -f "$STAGE/sapphire-darwin_a64" "$ROOT/bootstrap/sapphire-darwin_a64"
(
	cd "$ROOT/bootstrap"
	if command -v sha256sum >/dev/null 2>&1; then
		LC_ALL=C sha256sum sapphire-aapcs64 sapphire-darwin_a64 sapphire-sysv_x64 sapphire-win64_a64.exe sapphire-win64_x64.exe > SHA256SUMS
	else
		LC_ALL=C shasum -a 256 sapphire-aapcs64 sapphire-darwin_a64 sapphire-sysv_x64 sapphire-win64_a64.exe sapphire-win64_x64.exe > SHA256SUMS
	fi
)
cp -f "$ROOT/bootstrap/sapphire-${HOST_ABI}" "$ROOT/bootstrap/sapphire"
chmod +x "$ROOT/bootstrap/sapphire"
cat "$ROOT/bootstrap/SHA256SUMS"
echo "=== Golden bootstrap seeds updated cleanly ==="
