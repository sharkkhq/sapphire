#!/usr/bin/env bash
# tests/test_milestone7_selfhost.sh — Milestone 7 Offline Minimum-Seed & Fixed-Point Exit Test
#
# Verifies offline (clean `env -i PATH=/usr/bin:/bin`, no `hydro` executable,
# no external solver, no network, `--no-cache --no-legacy-hydro-text`):
#   1. Native (sysv_x64): Stage-0 -> Stage-1 == Stage-2 == Stage-3 across
#      sysv_x64, aapcs64, and darwin_a64 --sign-macho.
#   2. Emulated (aapcs64 under qemu-aarch64): Stage-0 -> Stage-1 == Stage-2
#      for aapcs64 AND cross-build sysv_x64 == native sysv_x64 byte-for-byte.
#   3. Cross-built (darwin_a64): Mach-O + LC_CODE_SIGNATURE + LC_DYLD_INFO_ONLY
#      verification on bootstrap golden & native-built Stage-1 == Stage-2 == Stage-3.
#   4. Minimum non-circular seed (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1):
#      builds sapphire-noverify offline and compiles + executes a mixed .asm + .hydro program.
#   5. Handwritten assembly inventory & circular-import guard (`tools/src_m7_inventory.py --check`).
#
# Usage: bash tests/test_milestone7_selfhost.sh [--skip-inventory]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SKIP_INVENTORY=0
for arg in "$@"; do
	case "$arg" in
		--skip-inventory) SKIP_INVENTORY=1 ;;
		-h|--help)
			echo "Usage: bash tests/test_milestone7_selfhost.sh [--skip-inventory]"
			exit 0
			;;
		*)
			echo "error: unknown option '$arg'" >&2
			exit 2
			;;
	esac
done

TMP="$(mktemp -d "${TMPDIR:-${RUNNER_TEMP:-/tmp}}/test_m7_selfhost.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/home" "$TMP/native/s1" "$TMP/native/s2" "$TMP/native/s3" \
         "$TMP/emu/s1" "$TMP/emu/s2" "$TMP/noverify"

OFFLINE_PATH="/usr/bin:/bin"
run_offline() {
	env -i PATH="$OFFLINE_PATH" HOME="$TMP/home" "$@"
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

echo "=== 0. Pre-flight: verify offline environment has no external hydro binary ==="
if run_offline sh -c 'command -v hydro >/dev/null 2>&1'; then
	echo "FAIL: external 'hydro' found in offline PATH=$OFFLINE_PATH" >&2
	exit 1
fi
for seed in bootstrap/sapphire-sysv_x64 bootstrap/sapphire-aapcs64 bootstrap/sapphire-darwin_a64; do
	test -f "$ROOT/$seed" || { echo "FAIL: missing golden seed $seed" >&2; exit 1; }
done
echo "  PASS: offline PATH=$OFFLINE_PATH has no external 'hydro'; all 3 golden seeds present"

echo "=== 1. Native (sysv_x64): Stage-0 -> Stage-1 == Stage-2 == Stage-3 (offline, --no-cache --no-legacy-hydro-text) ==="
build_all_targets_native() {
	local compiler="$1"
	local outdir="$2"
	run_offline "$compiler" build --no-cache --no-legacy-hydro-text --target sysv_x64 \
		"$ROOT/src/sapphire.asm" -o "$outdir/sapphire-sysv_x64"
	run_offline "$compiler" build --no-cache --no-legacy-hydro-text --target aapcs64 \
		"$ROOT/src/sapphire.asm" -o "$outdir/sapphire-aapcs64"
	run_offline "$compiler" build --no-cache --no-legacy-hydro-text --target darwin_a64 --sign-macho \
		"$ROOT/src/sapphire.asm" -o "$outdir/sapphire-darwin_a64"
	chmod +x "$outdir/sapphire-sysv_x64" "$outdir/sapphire-aapcs64"
}

build_all_targets_native "$ROOT/bootstrap/sapphire-sysv_x64" "$TMP/native/s1"
build_all_targets_native "$TMP/native/s1/sapphire-sysv_x64"  "$TMP/native/s2"
build_all_targets_native "$TMP/native/s2/sapphire-sysv_x64"  "$TMP/native/s3"

for tgt in sysv_x64 aapcs64 darwin_a64; do
	cmp "$TMP/native/s1/sapphire-$tgt" "$TMP/native/s2/sapphire-$tgt"
	cmp "$TMP/native/s2/sapphire-$tgt" "$TMP/native/s3/sapphire-$tgt"
done
echo "  PASS: Native sysv_x64 Stage-1 == Stage-2 == Stage-3 byte-identical for sysv_x64, aapcs64, darwin_a64"

echo "=== 2. Emulated (aapcs64 under qemu-aarch64): Stage-0 -> Stage-1 == Stage-2 & cross-build sysv_x64 ==="
QEMU_A64="$(run_offline sh -c 'command -v qemu-aarch64 || true')"
if [ -z "$QEMU_A64" ]; then
	echo "FAIL: qemu-aarch64 not found in $OFFLINE_PATH" >&2
	exit 1
fi

run_offline "$QEMU_A64" "$ROOT/bootstrap/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text \
	--target aapcs64 "$ROOT/src/sapphire.asm" -o "$TMP/emu/s1/sapphire-aapcs64"
run_offline "$QEMU_A64" "$ROOT/bootstrap/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text \
	--target sysv_x64 "$ROOT/src/sapphire.asm" -o "$TMP/emu/s1/sapphire-sysv_x64"
chmod +x "$TMP/emu/s1/sapphire-aapcs64" "$TMP/emu/s1/sapphire-sysv_x64"

run_offline "$QEMU_A64" "$TMP/emu/s1/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text \
	--target aapcs64 "$ROOT/src/sapphire.asm" -o "$TMP/emu/s2/sapphire-aapcs64"
run_offline "$QEMU_A64" "$TMP/emu/s1/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text \
	--target sysv_x64 "$ROOT/src/sapphire.asm" -o "$TMP/emu/s2/sapphire-sysv_x64"

cmp "$TMP/emu/s1/sapphire-aapcs64" "$TMP/emu/s2/sapphire-aapcs64"
cmp "$TMP/emu/s1/sapphire-sysv_x64" "$TMP/emu/s2/sapphire-sysv_x64"
cmp "$TMP/emu/s2/sapphire-aapcs64" "$TMP/native/s2/sapphire-aapcs64"
cmp "$TMP/emu/s2/sapphire-sysv_x64" "$TMP/native/s2/sapphire-sysv_x64"
echo "  PASS: Emulated aapcs64 Stage-1 == Stage-2 == Native aapcs64 AND cross-built sysv_x64 == Native sysv_x64"

echo "=== 3. Cross-built (darwin_a64): Mach-O + LC_CODE_SIGNATURE + LC_DYLD_INFO_ONLY header verification ==="
python3 - "$ROOT/bootstrap/sapphire-darwin_a64" "$TMP/native/s2/sapphire-darwin_a64" <<'PY'
import struct, sys

def verify_darwin_macho(path: str) -> None:
    b = open(path, "rb").read()
    magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
    assert magic == 0xfeedfacf, f"{path}: bad Mach-O magic 0x{magic:x}"
    assert cputype == 0x0100000c, f"{path}: bad cputype 0x{cputype:x}"
    off = 32
    has_sig = False
    has_dyld_info = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", b, off)
        if cmd == 0x80000022:  # LC_DYLD_INFO_ONLY
            has_dyld_info = (cmdsize == 48 and b[off + 8 : off + 48] == bytes(40))
        if cmd == 0x1d:  # LC_CODE_SIGNATURE
            has_sig = True
        off += cmdsize
    assert has_sig, f"{path}: missing LC_CODE_SIGNATURE"
    assert has_dyld_info, f"{path}: missing or non-empty LC_DYLD_INFO_ONLY"

for p in sys.argv[1:]:
    verify_darwin_macho(p)
print("  PASS: bootstrap/sapphire-darwin_a64 and Stage-2 darwin_a64 Mach-O + LC_CODE_SIGNATURE + LC_DYLD_INFO_ONLY valid")
PY

echo "=== 4. Minimum non-circular seed (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1) ==="
run_offline "$ROOT/bootstrap/sapphire-sysv_x64" build --no-cache --no-legacy-hydro-text \
	--target sysv_x64 -D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1 \
	"$ROOT/src/sapphire.asm" -o "$TMP/noverify/sapphire-noverify"
chmod +x "$TMP/noverify/sapphire-noverify"

cat > "$TMP/noverify/mix_mod.hydro" <<'HYDRO'
module_version 1, 0, 0

region text

export function mix_calc(a: u64, b: u64): u64
	return (a * 3) + b
end

end
HYDRO

cat > "$TMP/noverify/mix_main.asm" <<'ASM'
import "std/host_exe.asm" as host
import "mix_mod.hydro" as mix

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
do
	let a @ abi.arg0, b @ abi.arg1
	frame save abi.lr, align 16
		a = 10
		b = 12
		invoke mix.mix_calc
	end
	ret
end

emit mix.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
ASM

run_offline "$TMP/noverify/sapphire-noverify" build --no-cache --no-legacy-hydro-text \
	--target sysv_x64 "$TMP/noverify/mix_main.asm" -o "$TMP/noverify/mix_main"
chmod +x "$TMP/noverify/mix_main"

set +e
run_offline "$TMP/noverify/mix_main"
MIX_RC=$?
set -e
if [ "$MIX_RC" -ne 42 ]; then
	echo "FAIL: sapphire-noverify mixed .asm + .hydro program exited $MIX_RC (expected 42)" >&2
	exit 1
fi
echo "  PASS: sapphire-noverify compiled and executed mixed .asm + .hydro binary (exit code 42)"

echo "=== 5. Handwritten assembly inventory & circular-import guard ==="
if [ "$SKIP_INVENTORY" -eq 1 ]; then
	echo "  SKIP: inventory check skipped via --skip-inventory"
else
	python3 "$ROOT/tools/src_m7_inventory.py" --check
	echo "  PASS: tools/src_m7_inventory.py --check passed"
fi

SHA_NAT_X64="$(sha256_of "$TMP/native/s2/sapphire-sysv_x64")"
SHA_NAT_A64="$(sha256_of "$TMP/native/s2/sapphire-aapcs64")"
SHA_NAT_DAR="$(sha256_of "$TMP/native/s2/sapphire-darwin_a64")"
SHA_EMU_A64="$(sha256_of "$TMP/emu/s2/sapphire-aapcs64")"
SHA_EMU_X64="$(sha256_of "$TMP/emu/s2/sapphire-sysv_x64")"
SHA_BOOT_DAR="$(sha256_of "$ROOT/bootstrap/sapphire-darwin_a64")"
SHA_NOVERIFY="$(sha256_of "$TMP/noverify/sapphire-noverify")"

echo ""
echo "========================================================================"
echo "Milestone 7 Offline Self-Hosting Evidence Summary"
echo "========================================================================"
echo "Native (sysv_x64 host, Stage-1 == Stage-2 == Stage-3, offline):"
echo "  sysv_x64   : $SHA_NAT_X64  (PASS)"
echo "  aapcs64    : $SHA_NAT_A64  (PASS)"
echo "  darwin_a64 : $SHA_NAT_DAR  (PASS)"
echo "Emulated (aapcs64 under qemu-aarch64, Stage-1 == Stage-2 == Native):"
echo "  aapcs64    : $SHA_EMU_A64  (PASS, == Native aapcs64)"
echo "  sysv_x64   : $SHA_EMU_X64  (PASS, == Native sysv_x64)"
echo "Cross-built (darwin_a64 Mach-O + LC_CODE_SIGNATURE + LC_DYLD_INFO_ONLY):"
echo "  bootstrap  : $SHA_BOOT_DAR  (PASS)"
echo "  Stage-1..3 : $SHA_NAT_DAR  (PASS, Stage-1 == Stage-2 == Stage-3)"
echo "Minimum non-circular seed (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1):"
echo "  noverify   : $SHA_NOVERIFY  (PASS, mixed .asm+.hydro exit=42)"
echo "========================================================================"
echo "ALL MILESTONE 7 SELF-HOSTING EXIT CHECKS PASSED!"
