#!/usr/bin/env bash
# tools/build_release.sh — Deterministic multi-ABI release builder & verifier for Sapphire
# Works identically locally (`make release`), on GitHub Actions, and on Gitea Actions.
#
# Builds & verifies release bundles for every supported host & Ruby EXE1 ABI:
#   - linux-x86_64   (sysv_x64:   sapphire, hydro, defogger)
#   - linux-aarch64  (aapcs64:    sapphire, hydro, defogger)
#   - darwin-arm64   (darwin_a64: sapphire, hydro, defogger — signed via --sign-macho)
#   - windows-x86_64 (win64_x64: defogger.exe + checksum)
#   - ruby-x86_64    (sysv_x64    --emit exe: sapphire.exe, hydro.exe)
#   - ruby-aarch64   (aapcs64     --emit exe: sapphire.exe, hydro.exe)
#
# Usage:
#   bash tools/build_release.sh [--version <vX.Y.Z>] [--out <dir>] [--skip-bootstrap] [--studio]
#   A clean git archive may supply DEFOGGER_COMMIT=<40-hex revision>.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION=""
OUT_DIR="$ROOT/dist"
SKIP_BOOTSTRAP=0
STUDIO=0

while [ $# -gt 0 ]; do
	case "$1" in
		--version) VERSION="$2"; shift 2 ;;
		--out)     OUT_DIR="$2"; shift 2 ;;
		--skip-bootstrap) SKIP_BOOTSTRAP=1; shift ;;
		--studio) STUDIO=1; shift ;;
		-h|--help)
			sed -n '2,15p' "$0"
			exit 0
			;;
		*)
			echo "error: unknown argument '$1'" >&2
			exit 2
			;;
	esac
done

if [ -z "$VERSION" ]; then
	VERSION="$(python3 tools/version.py --release-tag)"
else
	VERSION="$(python3 tools/version.py --release-tag "$VERSION")"
fi
python3 tools/version.py
SAFE_VER="$VERSION"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || echo 1700000000)}"
export SOURCE_DATE_EPOCH

mkdir -p "$ROOT/build"
STAGE="$(mktemp -d "${SAPPHIRE_RELEASE_STAGE:-$ROOT/build}/sapphire_release.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

echo "=== Sapphire Multi-ABI Release Build (version=$SAFE_VER, out=$OUT_DIR) ==="

if [ "$SKIP_BOOTSTRAP" -eq 0 ]; then
	echo "--- 1. Bootstrap Stage-0 -> Stage-1 == Stage-2 fixed-point check ---"
	make sapphire
fi

SAP="$ROOT/sapphire"
test -x "$SAP" || { echo "error: $SAP not found or not executable" >&2; exit 1; }

echo "--- 2. Stdlib manifest & Hydro co-location freshness gates ---"
"$SAP" std-manifest --check
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	python3 tools/m8_inventory.py --check
else
	# The inventory uses git ls-files. Index only the clean source archive in
	# an external temporary Git dir; do not modify the source tree itself.
	git init -q --bare "$STAGE/git"
	GIT_DIR="$STAGE/git" GIT_WORK_TREE="$ROOT" git add --all
	GIT_DIR="$STAGE/git" GIT_WORK_TREE="$ROOT" python3 tools/m8_inventory.py --check
fi

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/sapphire-"$SAFE_VER"-*.tar.gz "$OUT_DIR/sapphire-$SAFE_VER-windows-x86_64.zip" "$OUT_DIR/SHA256SUMS"

# Official archives include Studio in the same image. Keep the base compiler
# and console build offline. An explicit local Milotic tree is also supported.
revision=$(sh tools/defogger/revision.sh)
debugger=(tools/defogger/main.asm)
if [[ $STUDIO == 1 || -n ${MILOTIC_DIR:-} ]]; then
	if [[ -z ${MILOTIC_DIR:-} ]]; then
		MILOTIC_DIR="$STAGE/milotic"
		git init -q "$MILOTIC_DIR"
		git -C "$MILOTIC_DIR" fetch -q --depth=1 https://github.com/sharkkhq/milotic.git 754819ea2f4dbec33846118d0a76f04c181f0d25
		git -C "$MILOTIC_DIR" checkout -q --detach FETCH_HEAD
	fi
	debugger=(-DDEFOGGER_STUDIO -I "$MILOTIC_DIR")
	if [[ -f $MILOTIC_DIR/font_glyf.asm ]]; then debugger+=(-DMILOTIC_BUNDLED_GLYF); fi
	debugger+=(tools/defogger/main.asm)
fi

# One tar/gzip implementation on Linux and macOS; archive paths and metadata are fixed.
pack_tar_gz() {
	python3 - "$1" "$2" "$SOURCE_DATE_EPOCH" <<'PY'
import gzip, pathlib, sys, tarfile
source, archive = map(pathlib.Path, sys.argv[1:3])
epoch = int(sys.argv[3])
with archive.open('wb') as output, gzip.GzipFile(filename='', mode='wb', fileobj=output, mtime=0) as compressed:
    with tarfile.open(fileobj=compressed, mode='w', format=tarfile.PAX_FORMAT) as tar:
        def add(path, name):
            info = tar.gettarinfo(str(path), arcname=name)
            info.uid = info.gid = 0
            info.uname = info.gname = ''
            info.mtime = epoch
            info.mode = 0o777 if info.issym() else (0o755 if info.isdir() or info.mode & 0o111 else 0o644)
            if info.isfile():
                with path.open('rb') as data:
                    tar.addfile(info, data)
            else:
                tar.addfile(info)
            if info.isdir():
                for entry in sorted(path.iterdir()):
                    add(entry, name + '/' + entry.name)
        add(source, source.name)
PY
}

# Copy shared stdlib, skills, and docs into a host bundle root
stage_shared_assets() {
	local dst="$1"
	mkdir -p "$dst/bin"
	cp -R "$ROOT/std" "$dst/std"
	if [ -d "$ROOT/skills" ]; then
		cp -R "$ROOT/skills" "$dst/skills"
	fi
	for f in README.md RELEASE_NOTES.md WISHLIST.md LICENSE LICENSE.md sapphire.toml version.toml; do
		if [ -f "$ROOT/$f" ]; then cp "$ROOT/$f" "$dst/$f"; fi
	done
	mkdir -p "$dst/docs"
	for f in README.md release-packaging.md sapphire-2.0-migration.md sapphire-2.0-verification.md; do
		cp "$ROOT/docs/$f" "$dst/docs/$f"
	done
}

build_host_bundle() {
	local label="$1"
	local abi="$2"
	local extra_flags="$3"

	local pkg_name="sapphire-${SAFE_VER}-${label}"
	local pkg_dir="$STAGE/$pkg_name"
	stage_shared_assets "$pkg_dir"

	echo "--- Building $label ($abi) ---"
	# Build sapphire, hydro and one Defogger image.
	# shellcheck disable=SC2086
	"$SAP" build --opt safe --target "$abi" $extra_flags src/sapphire.asm -o "$pkg_dir/bin/sapphire"
	# shellcheck disable=SC2086
	"$SAP" build --opt safe --target "$abi" $extra_flags tools/hydro/hydro.asm -o "$pkg_dir/bin/hydro"
	# shellcheck disable=SC2086
	"$SAP" build --opt safe --target "$abi" $extra_flags ${revision:+"$revision"} "${debugger[@]}" -o "$pkg_dir/bin/defogger"
	if [[ -n ${MILOTIC_DIR:-} ]]; then
		cp "$MILOTIC_DIR/LICENSE" "$pkg_dir/LICENSE-Milotic"
	fi
	chmod +x "$pkg_dir"/bin/*

	# Cross-ABI verification gates
	case "$abi" in
		sysv_x64)
			if [ "$(uname -s)" = "Linux" ] && [ "$(uname -m)" = "x86_64" ]; then
				"$pkg_dir/bin/sapphire" version | grep -q '^sapphire '
				"$pkg_dir/bin/hydro" version | grep -q '^hydro '
				"$pkg_dir/bin/defogger" hardware hw list | grep -Fx nvme
				"$pkg_dir/bin/defogger" -e help > "$STAGE/live-help"
				grep -q 'break ' "$STAGE/live-help"
				if [[ -n ${MILOTIC_DIR:-} ]]; then
					"$pkg_dir/bin/defogger" gui "$pkg_dir/bin/sapphire" --headless-png "$STAGE/studio.png"
					test -s "$STAGE/studio.png"
				fi
				# Verify self-recompilation fixed point on linux-x86_64
				"$pkg_dir/bin/sapphire" build --opt safe --target sysv_x64 src/sapphire.asm -o "$STAGE/verify_x64.bin"
				cmp "$pkg_dir/bin/sapphire" "$STAGE/verify_x64.bin"
				echo "  PASS: $label native smoke + byte-identical self-host check"
			fi
			;;
		aapcs64)
			local runner=""
			if [ "$(uname -s)" = "Linux" ] && [ "$(uname -m)" = "aarch64" ]; then
				runner=""
			elif command -v qemu-aarch64 >/dev/null 2>&1; then
				runner="qemu-aarch64"
			fi
			if [ -n "$runner" ] || { [ "$(uname -s)" = "Linux" ] && [ "$(uname -m)" = "aarch64" ]; }; then
				$runner "$pkg_dir/bin/sapphire" version | grep -q '^sapphire '
				$runner "$pkg_dir/bin/hydro" version | grep -q '^hydro '
				$runner "$pkg_dir/bin/defogger" hardware hw list | grep -Fx nvme
				echo "  PASS: $label (${runner:-native}) smoke check"
			else
				# Verify ELF64 AArch64 magic & e_machine=183 (0xb7)
				python3 - "$pkg_dir/bin/sapphire" "$pkg_dir/bin/hydro" "$pkg_dir/bin/defogger" <<'PY'
import struct, sys
for p in sys.argv[1:]:
    b = open(p, "rb").read(20)
    assert b[:4] == b"\x7fELF" and b[4] == 2 and struct.unpack_from("<H", b, 18)[0] == 183, p
PY
				echo "  PASS: $label ELF64 AArch64 header check"
			fi
			;;
		darwin_a64)
			# Verify Mach-O 64-bit little-endian magic (0xfeedfacf), CPU_TYPE_ARM64 (0x0100000c), & LC_CODE_SIGNATURE (0x1d)
			python3 - "$pkg_dir/bin/sapphire" "$pkg_dir/bin/hydro" "$pkg_dir/bin/defogger" <<'PY'
import struct, sys
for p in sys.argv[1:]:
    b = open(p, "rb").read()
    magic, cputype, _, _, ncmds, _ = struct.unpack_from("<IIIIII", b, 0)
    assert magic == 0xfeedfacf and cputype == 0x0100000c, (p, hex(magic), hex(cputype))
    off = 32
    has_sig = False
    has_fixups = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", b, off)
        if cmd == 0x1d:
            has_sig = True
        if cmd in (0x80000022, 0x80000034):  # dyld info or chained fixups
            has_fixups = True
        off += cmdsize
    assert has_sig, f"{p} missing LC_CODE_SIGNATURE"
    assert has_fixups, f"{p} missing dyld fixup information"
PY
			echo "  PASS: $label Mach-O arm64 + dyld fixups + ad-hoc LC_CODE_SIGNATURE check"
			;;
	esac

	pack_tar_gz "$pkg_dir" "$OUT_DIR/${pkg_name}.tar.gz"
}

build_ruby_exe_bundle() {
	local label="$1"
	local abi="$2"
	local pkg_name="sapphire-${SAFE_VER}-${label}"
	local pkg_dir="$STAGE/$pkg_name"
	mkdir -p "$pkg_dir/bin"
	for f in README.md RELEASE_NOTES.md WISHLIST.md LICENSE LICENSE.md version.toml; do
		if [ -f "$ROOT/$f" ]; then cp "$ROOT/$f" "$pkg_dir/$f"; fi
	done

	echo "--- Building $label ($abi EXE1) ---"
	"$SAP" build --emit exe --opt safe --target "$abi" src/sapphire_exe.asm -o "$pkg_dir/bin/sapphire.exe"
	"$SAP" build --emit exe --opt safe --target "$abi" tools/hydro/hydro_exe.asm -o "$pkg_dir/bin/hydro.exe"

	"$SAP" exe inspect "$pkg_dir/bin/sapphire.exe" >/dev/null
	"$SAP" exe inspect "$pkg_dir/bin/hydro.exe" >/dev/null
	echo "  PASS: $label EXE1 header & segment validation"

	pack_tar_gz "$pkg_dir" "$OUT_DIR/${pkg_name}.tar.gz"
}

# Build all supported release ABIs
build_host_bundle "linux-x86_64"  "sysv_x64"   ""
build_host_bundle "linux-aarch64" "aapcs64"    ""
build_host_bundle "darwin-arm64"  "darwin_a64" "--sign-macho"
build_ruby_exe_bundle "ruby-x86_64"  "sysv_x64"
build_ruby_exe_bundle "ruby-aarch64" "aapcs64"

"$SAP" build --target win64_x64 ${revision:+"$revision"} tools/defogger/main.asm -o "$STAGE/defogger.exe"
python3 tools/package_windows.py "$STAGE/defogger.exe" "$OUT_DIR/sapphire-$SAFE_VER-windows-x86_64.zip"

echo "--- Generating SHA256SUMS ---"
(
	cd "$OUT_DIR"
	if command -v sha256sum >/dev/null 2>&1; then
		LC_ALL=C sha256sum sapphire-"$SAFE_VER"-*.tar.gz "sapphire-$SAFE_VER-windows-x86_64.zip" > SHA256SUMS
	else
		LC_ALL=C shasum -a 256 sapphire-"$SAFE_VER"-*.tar.gz "sapphire-$SAFE_VER-windows-x86_64.zip" > SHA256SUMS
	fi
)

ls -lh "$OUT_DIR"/sapphire-"$SAFE_VER"-*.tar.gz "$OUT_DIR/sapphire-$SAFE_VER-windows-x86_64.zip" "$OUT_DIR/SHA256SUMS"
cat "$OUT_DIR/SHA256SUMS"
echo "=== Release build complete ==="
