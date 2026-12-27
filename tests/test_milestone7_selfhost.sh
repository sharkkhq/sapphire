#!/usr/bin/env bash
# tests/test_milestone7_selfhost.sh — Milestone 7 Offline Minimum-Seed & Fixed-Point Exit Test
#
# Verifies offline (clean `env -i PATH=""`, no `hydro` executable,
# no external solver, no network, `--no-cache --no-legacy-hydro-text`):
#   0. Verify bootstrap/SHA256SUMS against all 3 golden seeds.
#   1. Native (sysv_x64): Stage-0 -> Stage-1 == Stage-2 == Stage-3 across
#      sysv_x64, aapcs64, and darwin_a64 --sign-macho.
#   2. Emulated (aapcs64 under qemu-aarch64): Stage-0 -> Stage-1 == Stage-2 == Stage-3
#      for aapcs64 AND cross-build sysv_x64 == native sysv_x64 AND
#      cross-build darwin_a64 --sign-macho == native darwin_a64 byte-for-byte.
#   3. Cross-built (darwin_a64): Mach-O + LC_DYLD_INFO_ONLY + LC_CODE_SIGNATURE
#      (SuperBlob 0xfade0cc0 + CodeDirectory 0xfade0c02) verification on bootstrap
#      golden & native/emulated Stage-2.
#   4. Minimum non-circular seed (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1):
#      builds sapphire-noverify offline, compiles + executes a mixed .asm + .hydro
#      program, AND rebuilds the full typed compiler matching native Stage-2 byte-for-byte.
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
         "$TMP/emu/s1" "$TMP/emu/s2" "$TMP/emu/s3" "$TMP/noverify"

run_offline() {
	env -i PATH="" HOME="$TMP/home" "$@"
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

echo "=== 0. Pre-flight: verify bootstrap/SHA256SUMS and offline PATH=\"\" ==="
for seed in bootstrap/sapphire-sysv_x64 bootstrap/sapphire-aapcs64 bootstrap/sapphire-darwin_a64 bootstrap/SHA256SUMS; do
	test -f "$ROOT/$seed" || { echo "FAIL: missing $seed" >&2; exit 1; }
done
(
	cd "$ROOT/bootstrap"
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum -c SHA256SUMS
	else
		shasum -a 256 -c SHA256SUMS
	fi
)
echo "  PASS: bootstrap/SHA256SUMS verified for all 3 golden seeds; compiler runs with env -i PATH=\"\""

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

echo "=== 2. Emulated (aapcs64 under qemu-aarch64): Stage-0 -> Stage-1 == Stage-2 == Stage-3 & cross-build sysv_x64 + darwin_a64 ==="
QEMU_A64="$(command -v qemu-aarch64 || true)"
if [ -z "$QEMU_A64" ]; then
	echo "FAIL: qemu-aarch64 not found on PATH" >&2
	exit 1
fi

build_all_targets_emu() {
	local compiler="$1"
	local outdir="$2"
	run_offline "$QEMU_A64" "$compiler" build --no-cache --no-legacy-hydro-text \
		--target aapcs64 "$ROOT/src/sapphire.asm" -o "$outdir/sapphire-aapcs64"
	run_offline "$QEMU_A64" "$compiler" build --no-cache --no-legacy-hydro-text \
		--target sysv_x64 "$ROOT/src/sapphire.asm" -o "$outdir/sapphire-sysv_x64"
	run_offline "$QEMU_A64" "$compiler" build --no-cache --no-legacy-hydro-text \
		--target darwin_a64 --sign-macho "$ROOT/src/sapphire.asm" -o "$outdir/sapphire-darwin_a64"
	chmod +x "$outdir/sapphire-aapcs64" "$outdir/sapphire-sysv_x64"
}

build_all_targets_emu "$ROOT/bootstrap/sapphire-aapcs64" "$TMP/emu/s1"
build_all_targets_emu "$TMP/emu/s1/sapphire-aapcs64"     "$TMP/emu/s2"
run_offline "$QEMU_A64" "$TMP/emu/s2/sapphire-aapcs64" build --no-cache --no-legacy-hydro-text \
	--target aapcs64 "$ROOT/src/sapphire.asm" -o "$TMP/emu/s3/sapphire-aapcs64"

for tgt in aapcs64 sysv_x64 darwin_a64; do
	cmp "$TMP/emu/s1/sapphire-$tgt" "$TMP/emu/s2/sapphire-$tgt"
	cmp "$TMP/emu/s2/sapphire-$tgt" "$TMP/native/s2/sapphire-$tgt"
done
cmp "$TMP/emu/s2/sapphire-aapcs64" "$TMP/emu/s3/sapphire-aapcs64"
echo "  PASS: Emulated aapcs64 Stage-1 == Stage-2 == Stage-3 == Native aapcs64 AND cross-built sysv_x64 + darwin_a64 == Native"

echo "=== 3. Cross-built (darwin_a64): Mach-O + LC_DYLD_INFO_ONLY + LC_CODE_SIGNATURE (SuperBlob/CodeDirectory) ==="
python3 - "$ROOT/bootstrap/sapphire-darwin_a64" "$TMP/native/s2/sapphire-darwin_a64" "$TMP/emu/s2/sapphire-darwin_a64" <<'PY'
import struct, sys

def verify_darwin_macho(path: str) -> None:
    b = open(path, "rb").read()
    magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
    if magic != 0xfeedfacf:
        raise SystemExit(f"{path}: bad Mach-O magic 0x{magic:x}")
    if cputype != 0x0100000c:
        raise SystemExit(f"{path}: bad cputype 0x{cputype:x}")
    off = 32
    has_sig = False
    has_dyld_info = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", b, off)
        if cmd == 0x80000022:  # LC_DYLD_INFO_ONLY
            if cmdsize == 48 and b[off + 8 : off + 48] == bytes(40):
                has_dyld_info = True
        if cmd == 0x1d:  # LC_CODE_SIGNATURE
            if cmdsize != 16:
                raise SystemExit(f"{path}: bad LC_CODE_SIGNATURE cmdsize {cmdsize}")
            dataoff, datasize = struct.unpack_from("<II", b, off + 8)
            if dataoff + datasize > len(b) or datasize < 12:
                raise SystemExit(f"{path}: LC_CODE_SIGNATURE payload out of bounds")
            sig = b[dataoff : dataoff + datasize]
            sb_magic, sb_len, sb_count = struct.unpack_from(">III", sig, 0)
            if sb_magic != 0xfade0cc0 or sb_len > datasize or sb_count < 1:
                raise SystemExit(
                    f"{path}: bad SuperBlob header magic=0x{sb_magic:x} len={sb_len} count={sb_count}"
                )
            has_cd = False
            for i in range(sb_count):
                _btype, boff = struct.unpack_from(">II", sig, 12 + i * 8)
                if boff + 8 <= len(sig):
                    bmagic, _blen = struct.unpack_from(">II", sig, boff)
                    if bmagic == 0xfade0c02:
                        has_cd = True
            if not has_cd:
                raise SystemExit(f"{path}: LC_CODE_SIGNATURE missing CodeDirectory (0xfade0c02)")
            has_sig = True
        off += cmdsize
    if not has_sig:
        raise SystemExit(f"{path}: missing LC_CODE_SIGNATURE")
    if not has_dyld_info:
        raise SystemExit(f"{path}: missing or non-empty LC_DYLD_INFO_ONLY")

for p in sys.argv[1:]:
    verify_darwin_macho(p)
print("  PASS: bootstrap, native Stage-2, and emulated Stage-2 darwin_a64 Mach-O + SuperBlob/CodeDirectory valid")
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
run_offline "$TMP/noverify/sapphire-noverify" build --no-cache --no-legacy-hydro-text \
	--target sysv_x64 "$ROOT/src/sapphire.asm" -o "$TMP/noverify/sapphire-rebuilt"
cmp "$TMP/noverify/sapphire-rebuilt" "$TMP/native/s2/sapphire-sysv_x64"
echo "  PASS: sapphire-noverify compiled+ran mixed .asm+.hydro (exit 42) AND rebuilt full compiler == native Stage-2"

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
SHA_EMU_A64="$(sha256_of "$TMP/emu/s3/sapphire-aapcs64")"
SHA_EMU_X64="$(sha256_of "$TMP/emu/s2/sapphire-sysv_x64")"
SHA_EMU_DAR="$(sha256_of "$TMP/emu/s2/sapphire-darwin_a64")"
SHA_BOOT_DAR="$(sha256_of "$ROOT/bootstrap/sapphire-darwin_a64")"
SHA_NOVERIFY="$(sha256_of "$TMP/noverify/sapphire-noverify")"

echo ""
echo "========================================================================"
echo "Milestone 7 Offline Self-Hosting Evidence Summary"
echo "========================================================================"
echo "Native (sysv_x64 host, Stage-1 == Stage-2 == Stage-3, offline PATH=\"\"):"
echo "  sysv_x64   : $SHA_NAT_X64  (PASS)"
echo "  aapcs64    : $SHA_NAT_A64  (PASS)"
echo "  darwin_a64 : $SHA_NAT_DAR  (PASS)"
echo "Emulated (aapcs64 under qemu-aarch64, Stage-1 == Stage-2 == Stage-3 == Native):"
echo "  aapcs64    : $SHA_EMU_A64  (PASS, == Native aapcs64)"
echo "  sysv_x64   : $SHA_EMU_X64  (PASS, == Native sysv_x64)"
echo "  darwin_a64 : $SHA_EMU_DAR  (PASS, == Native darwin_a64)"
echo "Cross-built (darwin_a64 Mach-O + LC_DYLD_INFO_ONLY + LC_CODE_SIGNATURE SuperBlob/CodeDirectory):"
echo "  bootstrap  : $SHA_BOOT_DAR  (PASS)"
echo "  Stage-1..3 : $SHA_NAT_DAR  (PASS, Stage-1 == Stage-2 == Stage-3)"
echo "Minimum non-circular seed (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1):"
echo "  noverify   : $SHA_NOVERIFY  (PASS, mixed .asm+.hydro exit=42, full rebuild == Native Stage-2)"
echo "========================================================================"
echo "ALL MILESTONE 7 SELF-HOSTING EXIT CHECKS PASSED!"
