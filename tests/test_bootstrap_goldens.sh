#!/usr/bin/env bash
# tests/test_bootstrap_goldens.sh — Verify integrity, formats & fixed-point self-hosting of bootstrap/ goldens
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-${RUNNER_TEMP:-/tmp}}/test_bootstrap_goldens.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Verify bootstrap/SHA256SUMS across all 4 host goldens ==="
(
	cd "$ROOT/bootstrap"
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum -c SHA256SUMS
	else
		shasum -a 256 -c SHA256SUMS
	fi
)

echo "=== 2. Verify ELF64 (x86-64, AArch64), signed Mach-O (darwin_a64) and PE32+ (win64_a64) headers ==="
python3 - bootstrap/sapphire-sysv_x64 bootstrap/sapphire-aapcs64 bootstrap/sapphire-darwin_a64 <<'PY'
import struct, sys

p_x64, p_a64, p_dar = sys.argv[1:4]
b = open(p_x64, "rb").read(20)
assert b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 62, "bad sysv_x64 ELF"
b = open(p_a64, "rb").read(20)
assert b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 183, "bad aapcs64 ELF"
b = open(p_dar, "rb").read()
magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
assert magic == 0xfeedfacf and cputype == 0x0100000c, "bad darwin_a64 Mach-O"
off = 32
has_sig = False
has_dyld_info = False
for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", b, off)
    if cmd == 0x80000022:  # LC_DYLD_INFO_ONLY
        has_dyld_info = cmdsize == 48 and b[off + 8:off + 48] == bytes(40)
    if cmd == 0x1d:
        has_sig = True
    off += cmdsize
assert has_sig, "darwin_a64 golden missing LC_CODE_SIGNATURE"
assert has_dyld_info, "darwin_a64 golden must declare empty dyld fixups"
b = open('bootstrap/sapphire-win64_a64.exe', 'rb').read()
pe = struct.unpack_from('<I', b, 60)[0]
assert b[:2] == b'MZ' and b[pe:pe+6] == b'PE\0\0\x64\xaa' and struct.unpack_from('<H', b, pe+24)[0] == 0x20b, 'bad ARM64 PE32+'
print('PASS: all 4 golden binaries have valid executable headers & signatures')
PY

HOST_ABI="${HOST_ABI:-}"
if [ -z "$HOST_ABI" ]; then
	case "$(uname -s)-$(uname -m)" in
		Darwin-arm64|Darwin-aarch64) HOST_ABI="darwin_a64" ;;
		Linux-x86_64)                HOST_ABI="sysv_x64" ;;
		Linux-aarch64|Linux-arm64)   HOST_ABI="aapcs64" ;;
		*) echo "FAIL: unsupported host" >&2; exit 1 ;;
	esac
fi

echo "=== 3. Verify golden Stage-0 ($HOST_ABI) -> Stage-1 == Stage-2 fixed point ==="
check_version() {
	local version
	version=$("$@" version) || { echo "FAIL: $* version exited $?" >&2; return 1; }
	printf '%s\n' "$version"
	grep -q '^sapphire ' <<< "$version"
}
check_version "$ROOT/bootstrap/sapphire-${HOST_ABI}"
if [ "$HOST_ABI" = "darwin_a64" ]; then
	mkdir -p "$TMP/s1" "$TMP/s2"
	"$ROOT/bootstrap/sapphire-darwin_a64" build --target darwin_a64 --sign-macho src/sapphire.asm -o "$TMP/s1/sapphire"
	chmod +x "$TMP/s1/sapphire"
	"$TMP/s1/sapphire" build --target darwin_a64 --sign-macho src/sapphire.asm -o "$TMP/s2/sapphire"
	cmp "$TMP/s1/sapphire" "$TMP/s2/sapphire"
else
	"$ROOT/bootstrap/sapphire-${HOST_ABI}" build --target "$HOST_ABI" src/sapphire.asm -o "$TMP/s1"
	chmod +x "$TMP/s1"
	"$TMP/s1" build --target "$HOST_ABI" src/sapphire.asm -o "$TMP/s2"
	cmp "$TMP/s1" "$TMP/s2"
fi
echo "PASS: golden $HOST_ABI Stage-0 -> Stage-1 == Stage-2 byte-identical!"

if [ "$HOST_ABI" = "sysv_x64" ] && command -v qemu-aarch64 >/dev/null 2>&1; then
	check_version qemu-aarch64 "$ROOT/bootstrap/sapphire-aapcs64"
	echo "PASS: golden aapcs64 runs cleanly under qemu-aarch64!"
fi

echo "ALL BOOTSTRAP GOLDEN CHECKS PASSED!"
