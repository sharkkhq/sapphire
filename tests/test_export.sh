#!/usr/bin/env bash
# Comprehensive 6-platform test suite for `sapphire export`:
#   1. Selective region export (std/storage/spk.hydro:decode) across all 6 ABIs,
#      auto-generated C99 header + Windows .def, 0 ghost sections, no encode leak.
#   2. Real static/dynamic linking on all 6 platforms (.a/.so/.dylib/.dll).
#   3. Live C99 caller using auto-generated headers, statically (.a) and
#      dynamically (.so) linking sha256 + crc32c with zero symbol collisions.
#   4. Negative safety gates (--freestanding, strict C-ABI), Win64 dll_import
#      undefined __imp_* imports, and >=4096-byte Win64 stack probing.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
mkdir -p /tmp/opencode
TMP="$(mktemp -d /tmp/opencode/test_export.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

ALL6=(sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64)
PASS=0

pass() { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() {
	echo "  [FAIL] $*" >&2
	exit 1
}
have() { command -v "$1" >/dev/null 2>&1; }
require() { have "$1" || fail "required tool '$1' not found in PATH"; }

for t in gcc readelf nm ar ld ld.lld lld-link llvm-readobj llvm-objdump llvm-nm llvm-ar python3; do
	require "$t"
done
test -x "$SAPPHIRE" || fail "sapphire binary not executable: $SAPPHIRE"

cat > "$TMP/export_check.py" <<'PY'
#!/usr/bin/env python3
import re
import subprocess
import sys


def die(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def check_elf_sections(path):
    out = subprocess.check_output(["readelf", "-SW", path], text=True)
    seen = {}
    found_text = False
    for line in out.splitlines():
        s = line.strip()
        if not s.startswith("["):
            continue
        parts = line.split("]", 1)
        if len(parts) != 2:
            continue
        toks = parts[1].split()
        if not toks or toks[0] == "NULL":
            continue
        if len(toks) < 5:
            continue
        name, typ, size_s = toks[0], toks[1], toks[4]
        try:
            size = int(size_s, 16)
        except ValueError:
            continue
        seen[name] = seen.get(name, 0) + 1
        if name == ".text" and size > 0:
            found_text = True
        if size == 0 and not (
            name == ".note.GNU-stack"
            or name in (".symtab", ".strtab", ".shstrtab")
            or typ in ("RELA", "REL")
            or name.startswith(".rela")
            or name.startswith(".rel.")
            or name.startswith(".note")
        ):
            die(f"ghost zero-size ELF section: {name} ({typ}) in {path}")
    dups = [n for n, c in seen.items() if c > 1]
    if dups:
        die(f"duplicate ELF section(s) in {path}: {dups}")
    if not found_text:
        die(f"missing non-empty .text section in {path}")


def check_macho_sections(path):
    out = subprocess.check_output(["llvm-readobj", "--sections", path], text=True)
    blocks = re.findall(r"Section \{(.*?)\n  \}", out, re.S)
    if not blocks:
        die(f"no Mach-O sections found in {path}")
    seen = set()
    for b in blocks:
        mn = re.search(r"^\s*Name:\s*(\S+)", b, re.M)
        ms = re.search(r"^\s*Size:\s*(0x[0-9A-Fa-f]+|\d+)", b, re.M)
        if not mn or not ms:
            die(f"malformed Mach-O section block in {path}")
        name = mn.group(1)
        size = int(ms.group(1), 0)
        if name in seen:
            die(f"duplicate Mach-O section {name} in {path}")
        seen.add(name)
        if size == 0:
            die(f"ghost zero-size Mach-O section {name} in {path}")


def check_coff_sections(path):
    out = subprocess.check_output(["llvm-readobj", "--sections", path], text=True)
    blocks = re.findall(r"Section \{(.*?)\n  \}", out, re.S)
    if not blocks:
        die(f"no COFF sections found in {path}")
    seen = set()
    for b in blocks:
        mn = re.search(r"^\s*Name:\s*(\S+)", b, re.M)
        mr = re.search(r"^\s*RawDataSize:\s*(0x[0-9A-Fa-f]+|\d+)", b, re.M)
        mv = re.search(r"^\s*VirtualSize:\s*(0x[0-9A-Fa-f]+|\d+)", b, re.M)
        if not mn or not mr:
            die(f"malformed COFF section block in {path}")
        name = mn.group(1)
        raw = int(mr.group(1), 0)
        virt = int(mv.group(1), 0) if mv else 0
        if name in seen:
            die(f"duplicate COFF section {name} in {path}")
        seen.add(name)
        if raw == 0 and virt == 0:
            die(f"ghost zero-size COFF section {name} in {path}")


def check_coff_undef(path, sym):
    out = subprocess.check_output(["llvm-readobj", "--symbols", path], text=True)
    for b in out.split("Symbol {")[1:]:
        if re.search(rf"^\s*Name:\s*{re.escape(sym)}(\s|$)", b, re.M):
            if not re.search(r"Section:\s*IMAGE_SYM_UNDEFINED", b):
                die(f"symbol {sym} in {path} is not IMAGE_SYM_UNDEFINED")
            return
    die(f"missing COFF undefined symbol {sym} in {path}")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "elf-sections":
        check_elf_sections(sys.argv[2])
    elif cmd == "macho-sections":
        check_macho_sections(sys.argv[2])
    elif cmd == "coff-sections":
        check_coff_sections(sys.argv[2])
    elif cmd == "coff-undef":
        check_coff_undef(sys.argv[2], sys.argv[3])
    else:
        die(f"unknown checker command: {cmd}")
PY

echo "=== 1. 6-ABI Selective Region Export (std/storage/spk.hydro:decode) ==="
for tgt in "${ALL6[@]}"; do
	case "$tgt" in
		win64_*)
			ext=obj
			dllexport=(--dllexport)
			sym_pfx=""
			;;
		darwin_*)
			ext=o
			dllexport=()
			sym_pfx="_"
			;;
		*)
			ext=o
			dllexport=()
			sym_pfx=""
			;;
	esac

	out="$TMP/spk_decode_${tgt}.${ext}"
	hdr="$TMP/spk_${tgt}.h"
	def="$TMP/spk_${tgt}.def"
	wrap="$TMP/spk_${tgt}_wrap.asm"

	"$SAPPHIRE" export --target "$tgt" --freestanding \
		--header "$hdr" --def "$def" --emit-asm "$wrap" \
		"${dllexport[@]}" \
		std/storage/spk.hydro:decode -o "$out"

	test -s "$out" || fail "$tgt: export produced empty object"
	test -s "$hdr" || fail "$tgt: --header produced empty file"
	test -s "$def" || fail "$tgt: --def produced empty file"
	test -s "$wrap" || fail "$tgt: --emit-asm produced empty file"
	grep -q 'spk' "$wrap" || fail "$tgt: --emit-asm wrapper does not mention spk"

	case "$tgt" in
		sysv_x64 | aapcs64) python3 "$TMP/export_check.py" elf-sections "$out" ;;
		darwin_x64 | darwin_a64) python3 "$TMP/export_check.py" macho-sections "$out" ;;
		win64_x64 | win64_a64) python3 "$TMP/export_check.py" coff-sections "$out" ;;
	esac

	llvm-readobj --symbols "$out" > "$TMP/spk_symbols_${tgt}.txt"
	for s in spk_validate spk_find spk_read_range; do
		if ! grep -Eq "Name: ${sym_pfx}${s}([[:space:]]|$)" "$TMP/spk_symbols_${tgt}.txt"; then
			fail "$tgt: missing exported symbol ${sym_pfx}${s}"
		fi
	done
	if grep -qE 'spk_build_init|spk_build_finish' "$TMP/spk_symbols_${tgt}.txt"; then
		fail "$tgt: encode symbols leaked into decode-only export"
	fi

	grep -q 'EXPORTS' "$def" || fail "$tgt: .def missing EXPORTS"
	for s in spk_validate spk_find spk_read_range; do
		if ! grep -Eq "(^|[[:space:]])${s}([[:space:]]|$)" "$def"; then
			fail "$tgt: .def missing $s"
		fi
	done

	cat > "$TMP/hdr_check_${tgt}.c" <<EOF
#include "spk_${tgt}.h"
int sapphire_export_header_check_${tgt}(void) { return 0; }
EOF
	gcc -std=c99 -Wall -Wextra -Werror -I"$TMP" -fsyntax-only "$TMP/hdr_check_${tgt}.c" \
		|| fail "$tgt: generated C99 header does not compile cleanly"

	pass "$tgt: selective decode export, 0 ghost sections, symbols, .def, C99 header"
done

echo "=== 2. Real 6-Platform Static & Dynamic Linking ==="
# ---- Linux sysv_x64: static .a + GNU ld & LLD shared .so ----
ar rcs "$TMP/libspk_sysv_x64.a" "$TMP/spk_decode_sysv_x64.o"
ar t "$TMP/libspk_sysv_x64.a" > "$TMP/ar_members.txt"
grep -q 'spk_decode_sysv_x64.o' "$TMP/ar_members.txt" \
	|| fail "sysv_x64: static archive missing exported object"
nm -g --defined-only "$TMP/libspk_sysv_x64.a" > "$TMP/archive_spk_syms.txt"
grep -Eq ' T spk_validate$' "$TMP/archive_spk_syms.txt" \
	|| fail "sysv_x64: static archive missing spk_validate"
cat > "$TMP/static_main.c" <<'EOF'
int main(void) { return 0; }
EOF
gcc -std=c99 -Wall -Wextra -Werror "$TMP/static_main.c" \
	-Wl,--whole-archive "$TMP/libspk_sysv_x64.a" -Wl,--no-whole-archive \
	-o "$TMP/spk_archive_test"
"$TMP/spk_archive_test"
pass "sysv_x64: ar rcs static .a links cleanly with --whole-archive"

check_elf_shared() {
	local so="$1" label="$2"
	test -s "$so" || fail "$label: shared library missing"
	if readelf -dW "$so" | grep -q 'TEXTREL'; then
		fail "$label: TEXTREL present in shared object"
	fi
	local stack
	stack="$(readelf -lW "$so" | grep 'GNU_STACK' || true)"
	[ -n "$stack" ] || fail "$label: missing GNU_STACK program header"
	if printf '%s\n' "$stack" | grep -q 'RWE'; then
		fail "$label: executable GNU_STACK (RWE)"
	fi
	printf '%s\n' "$stack" | grep -q 'RW' \
		|| fail "$label: GNU_STACK is not read/write non-executable"
	if nm -D "$so" | grep -q ' U '; then
		nm -D "$so" >&2
		fail "$label: undefined dynamic symbols in nm -D"
	fi
	local dyn
	dyn="$(nm -D --defined-only "$so")"
	for s in spk_validate spk_find spk_read_range; do
		if ! printf '%s\n' "$dyn" | grep -Eq " [TtWw] ${s}$"; then
			fail "$label: missing dynamic export ${s}"
		fi
	done
	pass "$label: TEXTREL=0, NX GNU_STACK, clean nm -D"
}

for linker in ld ld.lld; do
	tag="${linker//./_}"
	so="$TMP/libspk_sysv_x64_${tag}.so"
	"$linker" -shared "$TMP/spk_decode_sysv_x64.o" -o "$so"
	check_elf_shared "$so" "sysv_x64 ($linker .so)"
done

# ---- Linux aapcs64: aarch64-linux-gnu-ld (if present) & ld.lld shared .so ----
if have aarch64-linux-gnu-ld; then
	aarch64-linux-gnu-ld -shared "$TMP/spk_decode_aapcs64.o" -o "$TMP/libspk_aapcs64_gnu.so"
	check_elf_shared "$TMP/libspk_aapcs64_gnu.so" "aapcs64 (aarch64-linux-gnu-ld .so)"
else
	echo "  [SKIP] aarch64-linux-gnu-ld not present (GNU ld aapcs64 .so skipped)"
fi
ld.lld -shared "$TMP/spk_decode_aapcs64.o" -o "$TMP/libspk_aapcs64_lld.so"
check_elf_shared "$TMP/libspk_aapcs64_lld.so" "aapcs64 (ld.lld .so)"

# ---- macOS darwin_x64 & darwin_a64: ld64.lld -dylib (if present) ----
if have ld64.lld; then
	for pair in "darwin_x64 x86_64" "darwin_a64 arm64"; do
		set -- $pair
		abi="$1"
		mach="$2"
		dylib="$TMP/libspk_${abi}.dylib"
		ld64.lld -arch "$mach" -platform_version macos 11.0.0 11.0.0 -dylib \
			-e _spk_validate "$TMP/spk_decode_${abi}.o" -o "$dylib"
		test -s "$dylib" || fail "$abi: ld64.lld produced empty dylib"
		llvm-nm "$dylib" > "$TMP/nm_${abi}.txt"
		for s in spk_validate spk_find spk_read_range; do
			if ! grep -Eq " T _${s}$" "$TMP/nm_${abi}.txt"; then
				fail "$abi: dylib missing exported _${s}"
			fi
		done
		pass "$abi: ld64.lld -dylib exports _spk_validate/_spk_find/_spk_read_range"
	done
else
	echo "  [SKIP] ld64.lld not present (Mach-O dylib linking skipped)"
fi

# ---- Windows win64_x64 & win64_a64: lld-link /DLL /NOENTRY with ZERO /EXPORT CLI flags ----
for pair in "win64_x64 X64" "win64_a64 ARM64"; do
	set -- $pair
	abi="$1"
	mach="$2"
	obj="$TMP/spk_decode_${abi}.obj"
	dll="$TMP/libspk_${abi}.dll"
	# Deliberately pass no /EXPORT: flags; exports must come solely from --dllexport .drectve.
	lld-link /DLL /NOENTRY "/MACHINE:${mach}" "/OUT:${dll}" "$obj"
	test -s "$dll" || fail "$abi: lld-link produced empty DLL"
	for s in spk_validate spk_find spk_read_range; do
		if ! grep -aq "/EXPORT:${s}" "$obj"; then
			fail "$abi: .drectve missing /EXPORT:${s}"
		fi
	done
	llvm-readobj --coff-exports "$dll" > "$TMP/coff_exports_${abi}.txt"
	for s in spk_validate spk_find spk_read_range; do
		if ! grep -q "Name: ${s}" "$TMP/coff_exports_${abi}.txt"; then
			fail "$abi: DLL export table missing $s"
		fi
	done
	pass "$abi: lld-link /DLL /NOENTRY exports from .drectve only (no /EXPORT args)"
done

echo "=== 3. Live End-to-End C99 Caller Using Auto-Generated .h Headers ==="
HOST_ARCH="$(uname -m)"
A64_CAN_RUN=0
A64_CC=""
A64_QEMU=""
A64_SYSROOT=""
if have aarch64-linux-gnu-gcc && have qemu-aarch64; then
	A64_CC="$(command -v aarch64-linux-gnu-gcc)"
	A64_QEMU="$(command -v qemu-aarch64)"
	sr="$("$A64_CC" -print-sysroot 2>/dev/null || true)"
	if [ -n "$sr" ] && [ -d "$sr" ]; then
		A64_SYSROOT="$sr"
	elif [ -d /usr/aarch64-linux-gnu ]; then
		A64_SYSROOT="/usr/aarch64-linux-gnu"
	fi
	A64_CAN_RUN=1
fi

run_a64() {
	local ldpath="$1"
	shift
	if [ "$HOST_ARCH" = "aarch64" ]; then
		if [ -n "$ldpath" ]; then
			LD_LIBRARY_PATH="$ldpath" "$@"
		else
			env -u LD_LIBRARY_PATH "$@"
		fi
		return
	fi
	local args=()
	if [ -n "$A64_SYSROOT" ]; then
		args+=(-L "$A64_SYSROOT")
	fi
	if [ -n "$ldpath" ]; then
		args+=(-E "LD_LIBRARY_PATH=$ldpath")
	fi
	env -u LD_LIBRARY_PATH "$A64_QEMU" "${args[@]}" "$@"
}

assert_hash_output() {
	local label="$1" out="$2"
	if ! printf '%s\n' "$out" | grep -Fxq 'sha256=ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'; then
		printf '%s\n' "$out" >&2
		fail "$label: wrong SHA-256(\"abc\")"
	fi
	if ! printf '%s\n' "$out" | grep -Fxq 'crc32c=e3069283'; then
		printf '%s\n' "$out" >&2
		fail "$label: wrong CRC32C(\"123456789\")"
	fi
}

for tgt in sysv_x64 aapcs64; do
	if [ "$tgt" = "aapcs64" ]; then
		if [ "$A64_CAN_RUN" -ne 1 ]; then
			echo "  [SKIP] aapcs64: aarch64-linux-gnu-gcc + qemu-aarch64 not available"
			continue
		fi
		CC="$A64_CC"
		if have aarch64-linux-gnu-ar; then
			AR="$(command -v aarch64-linux-gnu-ar)"
		else
			AR="llvm-ar"
		fi
		if have aarch64-linux-gnu-ld; then
			SHARED_LD="aarch64-linux-gnu-ld"
		else
			SHARED_LD="ld.lld"
		fi
	else
		CC="gcc"
		AR="ar"
		SHARED_LD="ld"
	fi

	d="$TMP/sec3_${tgt}"
	mkdir -p "$d"

	"$SAPPHIRE" export --target "$tgt" --freestanding --prefix sha256_ \
		--header "$d/sha256.h" \
		std/crypto/sha256.hydro::hash -o "$d/sha256.o"
	"$SAPPHIRE" export --target "$tgt" --freestanding --prefix crc32c_ \
		--header "$d/crc32c.h" \
		std/hash/crc32c.hydro::hash -o "$d/crc32c.o"

	"$AR" rcs "$d/libhashes.a" "$d/sha256.o" "$d/crc32c.o"
	"$SHARED_LD" -shared "$d/sha256.o" "$d/crc32c.o" -o "$d/libhashes.so"

	# Both prefixed symbols must coexist in archive and dynamic symbol table with 0 collisions.
	nm -g --defined-only "$d/libhashes.a" > "$d/archive_syms.txt"
	grep -Eq ' T sha256_hash$' "$d/archive_syms.txt" \
		|| fail "$tgt: archive missing prefixed sha256_hash"
	grep -Eq ' T crc32c_hash$' "$d/archive_syms.txt" \
		|| fail "$tgt: archive missing prefixed crc32c_hash"
	if nm -D "$d/libhashes.so" | grep -q ' U '; then
		nm -D "$d/libhashes.so" >&2
		fail "$tgt: libhashes.so has undefined dynamic symbols"
	fi
	nm -D --defined-only "$d/libhashes.so" > "$d/dyn_syms.txt"
	grep -Eq ' T sha256_hash$' "$d/dyn_syms.txt" \
		|| fail "$tgt: libhashes.so missing prefixed sha256_hash"
	grep -Eq ' T crc32c_hash$' "$d/dyn_syms.txt" \
		|| fail "$tgt: libhashes.so missing prefixed crc32c_hash"
	if grep -Eq ' T hash$' "$d/dyn_syms.txt"; then
		fail "$tgt: unprefixed hash leaked into shared library (symbol collision risk)"
	fi

	cat > "$d/caller.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "sha256.h"
#include "crc32c.h"

int main(void)
{
	static const uint8_t msg_abc[3] = { 'a', 'b', 'c' };
	static const uint8_t msg_crc[9] = { '1', '2', '3', '4', '5', '6', '7', '8', '9' };
	static const char expect_sha[65] =
		"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
	static const char hx[] = "0123456789abcdef";
	uint8_t digest[32];
	char hex[65];
	size_t i;
	uint32_t crc;

	sha256_hash(msg_abc, sizeof msg_abc, digest);
	for (i = 0; i < 32; i++) {
		hex[i * 2] = hx[digest[i] >> 4];
		hex[i * 2 + 1] = hx[digest[i] & 15u];
	}
	hex[64] = '\0';
	crc = crc32c_hash(msg_crc, sizeof msg_crc);

	printf("sha256=%s\n", hex);
	printf("crc32c=%08x\n", (unsigned)crc);
	if (strcmp(hex, expect_sha) != 0) {
		return 1;
	}
	if (crc != 0xe3069283u) {
		return 1;
	}
	return 0;
}
EOF

	"$CC" -std=c99 -Wall -Wextra -Werror -I"$d" -c "$d/caller.c" -o "$d/caller.o"
	"$CC" "$d/caller.o" "$d/libhashes.a" -o "$d/caller_static"
	"$CC" "$d/caller.o" -L"$d" -lhashes -Wl,-rpath,"$d" -o "$d/caller_dynamic"
	readelf -dW "$d/caller_dynamic" | grep -q 'libhashes.so' \
		|| fail "$tgt: dynamic caller does not link libhashes.so"

	if [ "$tgt" = "sysv_x64" ]; then
		if ! out_static="$(env -u LD_LIBRARY_PATH "$d/caller_static")"; then
			fail "$tgt: static caller returned non-zero"
		fi
		if ! out_dynamic="$(env LD_LIBRARY_PATH="$d" "$d/caller_dynamic")"; then
			fail "$tgt: dynamic caller returned non-zero"
		fi
	else
		if ! out_static="$(run_a64 "" "$d/caller_static")"; then
			fail "$tgt: static caller returned non-zero"
		fi
		if ! out_dynamic="$(run_a64 "$d" "$d/caller_dynamic")"; then
			fail "$tgt: dynamic caller returned non-zero"
		fi
	fi

	assert_hash_output "$tgt static .a" "$out_static"
	assert_hash_output "$tgt dynamic .so" "$out_dynamic"
	pass "$tgt: C99 caller via auto-generated .h passes exact SHA-256 + CRC32C (static .a & dynamic .so)"
done

echo "=== 4. Layer-2 Windows dll_import + Stack Probing + Safety Gates ==="
# ---- 4a. --freestanding rejects Layer-2 std/os/time.asm ----
for tgt in sysv_x64 win64_x64; do
	errf="$TMP/freestanding_${tgt}.err"
	if "$SAPPHIRE" export --target "$tgt" --freestanding \
		std/os/time.asm::clock_monotonic_ns \
		-o "$TMP/time_freestanding_${tgt}.o" >"$errf" 2>&1; then
		fail "$tgt: --freestanding did not reject Layer-2 std/os/time.asm"
	fi
done
pass "--freestanding rejects Layer-2 std/os/time.asm::clock_monotonic_ns (non-zero exit)"

# ---- 4b. Layer-2 Win64 export emits undefined __imp_QueryPerformanceCounter ----
for tgt in win64_x64 win64_a64; do
	out="$TMP/time_${tgt}.obj"
	"$SAPPHIRE" export --target "$tgt" \
		std/os/time.asm::clock_monotonic_ns -o "$out"
	test -s "$out" || fail "$tgt: Layer-2 time export produced empty object"
	llvm-readobj --file-header "$out" | grep -q 'Format: COFF' \
		|| fail "$tgt: time export is not COFF"
	python3 "$TMP/export_check.py" coff-undef "$out" __imp_QueryPerformanceCounter
	pass "$tgt: Layer-2 export succeeds with IMAGE_SYM_UNDEFINED __imp_QueryPerformanceCounter"
done

# ---- 4c. Strict C-ABI gate rejects 2-register abi.ret1; --allow-non-c-abi overrides ----
cabi_err="$TMP/corphish_cabi_reject.err"
if "$SAPPHIRE" export --target sysv_x64 \
	std/compress/corphish.hydro::compress \
	-o "$TMP/corphish_reject.o" >"$cabi_err" 2>&1; then
	fail "strict C-ABI gate accepted std/compress/corphish.hydro::compress (abi.ret1 return)"
fi
pass "strict C-ABI gate rejects non-C-ABI 2-register return by default"

"$SAPPHIRE" export --target sysv_x64 --allow-non-c-abi \
	std/compress/corphish.hydro::compress -o "$TMP/corphish_ok.o"
test -s "$TMP/corphish_ok.o" || fail "--allow-non-c-abi produced empty object"
llvm-readobj --symbols "$TMP/corphish_ok.o" > "$TMP/corphish_ok.syms"
grep -q 'Name: compress' "$TMP/corphish_ok.syms" \
	|| fail "--allow-non-c-abi object missing compress symbol"
pass "--allow-non-c-abi exports std/compress/corphish.hydro::compress successfully"

# ---- 4d. win64_x64 & win64_a64 >= 4096-byte automatic frame stack probing via sapphire export ----
cat > "$TMP/big_frame_mod.asm" <<'EOF'
module_version 1, 0, 0
// hydro: function big_frame_sum(x: u64): u64
contract big_frame_sum
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 12544
	stack_net 0
end
region text, align=16
big_frame_sum:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		frame locals(buf: u8[12288]), align 16
			mem64[stack + frame.buf] = x
			r0 = mem64[stack + frame.buf]
		end
		ret
	end
end
EOF

big_x64="$TMP/big_frame_win64_x64.obj"
"$SAPPHIRE" export --target win64_x64 "$TMP/big_frame_mod.asm::big_frame_sum" -o "$big_x64"
test -s "$big_x64" || fail "win64_x64 big_frame export produced empty object"
llvm-objdump -d "$big_x64" > "$TMP/big_frame_win64_x64.dis"
if ! grep -Eq 'testl[[:space:]]+\$0x0, \(%rsp\)' "$TMP/big_frame_win64_x64.dis"; then
	fail "win64_x64 big_frame export missing >=4096-byte stack probe (testl \$0x0, (%rsp))"
fi
pass "win64_x64 big_frame export contains >=4096-byte stack probe (testl \$0x0, (%rsp))"

big_a64="$TMP/big_frame_win64_a64.obj"
"$SAPPHIRE" export --target win64_a64 "$TMP/big_frame_mod.asm::big_frame_sum" -o "$big_a64"
test -s "$big_a64" || fail "win64_a64 big_frame export produced empty object"
llvm-objdump -d "$big_a64" > "$TMP/big_frame_win64_a64.dis"
if ! grep -Eq 'ldr[[:space:]]+xzr, \[sp\]' "$TMP/big_frame_win64_a64.dis"; then
	fail "win64_a64 big_frame export missing >=4096-byte stack probe (ldr xzr, [sp])"
fi
pass "win64_a64 big_frame export contains >=4096-byte stack probe (ldr xzr, [sp])"

# ---- 4e. Empty / malformed symbol spec rejected ----
for bad_spec in "std/crypto/sha256.hydro::" "std/crypto/sha256.hydro::hash," "std/crypto/sha256.hydro::,hash" "std/crypto/sha256.hydro::hash,,init"; do
	if "$SAPPHIRE" export --target sysv_x64 "$bad_spec" -o "$TMP/bad_spec.o" >"$TMP/bad_spec.err" 2>&1; then
		fail "malformed symbol spec was unexpectedly accepted: $bad_spec"
	fi
done
pass "empty/malformed symbol specs (::, ::hash,, ::,hash, ::hash,,init) rejected"

# ---- 4f. Duplicate c_name across specs rejected pre-flight ----
if "$SAPPHIRE" export --target sysv_x64 \
	std/crypto/sha256.hydro::hash std/hash/crc32c.hydro::hash \
	-o "$TMP/dup_cname.o" >"$TMP/dup_cname.err" 2>&1; then
	fail "duplicate c_name across specs was unexpectedly accepted"
fi
grep -q 'duplicate exported symbol' "$TMP/dup_cname.err" \
	|| fail "duplicate c_name error message missing expected diagnostic"
pass "duplicate c_name across specs rejected pre-flight"

# ---- 4g. --target aarch64 produces AArch64 ELF object (not x86-64) ----
a64_arch_obj="$TMP/sha256_arch_aarch64.o"
"$SAPPHIRE" export --target aarch64 --freestanding std/crypto/sha256.hydro::hash -o "$a64_arch_obj"
test -s "$a64_arch_obj" || fail "--target aarch64 produced empty object"
readelf -h "$a64_arch_obj" | grep -Eq 'Machine:[[:space:]]+AArch64' \
	|| fail "--target aarch64 did not produce an AArch64 ELF object"
pass "--target aarch64 produces AArch64 ELF object (not host x86-64)"

# ---- 4h. Multi-target --target sysv_x64,aapcs64 rejected cleanly ----
if "$SAPPHIRE" export --target sysv_x64,aapcs64 --freestanding \
	std/crypto/sha256.hydro::hash -o "$TMP/multi_tgt.o" >"$TMP/multi_tgt.err" 2>&1; then
	fail "multi-target --target sysv_x64,aapcs64 was unexpectedly accepted"
fi
grep -qi 'error:' "$TMP/multi_tgt.err" \
	|| fail "multi-target error message missing error diagnostic"
pass "multi-target --target sysv_x64,aapcs64 rejected cleanly"

echo "=== 5. Contract Gate On The Assembled Export ==="
cat > "$TMP/export_contracts.asm" <<'EOF'
module_version 1, 0, 0
contract good
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract bad
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
if_arch x86
region text, exec
good:
	mov eax, 1
	ret
bad:
	mov r12, 2
	mov eax, 1
	ret
plain:
	mov eax, 3
	ret
end
else
region text, exec
good:
	mov x0, 1
	ret
bad:
	mov x21, 2
	mov x0, 1
	ret
plain:
	mov x0, 3
	ret
end
end
EOF

for tgt in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	viol_out="$TMP/contract_${tgt}.o"
	viol_hdr="$TMP/contract_${tgt}.h"
	viol_def="$TMP/contract_${tgt}.def"
	viol_asm="$TMP/contract_${tgt}.asm"
	if "$SAPPHIRE" export --target "$tgt" --header "$viol_hdr" --def "$viol_def" \
		--emit-asm "$viol_asm" "$TMP/export_contracts.asm::bad" -o "$viol_out" \
		>"$TMP/contract_${tgt}.err" 2>&1; then
		fail "$tgt: export accepted a VIOLATED contract"
	fi
	grep -q '\[VIOLATED\].*bad' "$TMP/contract_${tgt}.err" \
		|| fail "$tgt: VIOLATED export lacks verifier diagnostic"
	grep -q 'export refused' "$TMP/contract_${tgt}.err" \
		|| fail "$tgt: VIOLATED export lacks refusal diagnostic"
	for output in "$viol_out" "$viol_hdr" "$viol_def" "$viol_asm"; do
		test ! -e "$output" || fail "$tgt: VIOLATED export wrote $output"
	done

	"$SAPPHIRE" export --target "$tgt" --allow-contract-violations \
		"$TMP/export_contracts.asm::bad" -o "$TMP/contract_allowed_${tgt}.o" \
		>"$TMP/contract_allowed_${tgt}.err" 2>&1
	test -s "$TMP/contract_allowed_${tgt}.o" || fail "$tgt: VIOLATED override emitted no object"

	aux_hdr="$TMP/contract_aux_${tgt}.h"
	aux_def="$TMP/contract_aux_${tgt}.def"
	aux_asm="$TMP/contract_aux_${tgt}.asm"
	"$SAPPHIRE" export --target "$tgt" --header "$aux_hdr" --def "$aux_def" \
		--emit-asm "$aux_asm" "$TMP/export_contracts.asm::good"
	for output in "$aux_hdr" "$aux_def" "$aux_asm"; do
		test -s "$output" || fail "$tgt: generated-only export omitted $output"
	done
	pass "$tgt: assembled VIOLATED contract refused and all generated-only outputs verified"
done

# A pruned export must not be rejected by a VIOLATED routine omitted from the object.
"$SAPPHIRE" export --target sysv_x64 --prune \
	"$TMP/export_contracts.asm::good" -o "$TMP/pruned_good.o"
test -s "$TMP/pruned_good.o" || fail "pruned good export emitted no object"
pass "pruning verifies only the actually assembled selected contract closure"

cat > "$TMP/export_unproven.asm" <<'EOF'
module_version 1, 0, 0
contract unsure
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
region text, exec
unsure:
	jmp rax
end
EOF
"$SAPPHIRE" export --target sysv_x64 "$TMP/export_unproven.asm::unsure" \
	-o "$TMP/export_unproven.o" >"$TMP/export_unproven.err" 2>&1
test -s "$TMP/export_unproven.o" || fail "UNPROVEN export emitted no object"
grep -q '\[UNPROVEN\].*unsure' "$TMP/export_unproven.err" \
	|| fail "UNPROVEN export lacks status diagnostic"
grep -q 'no proof was established' "$TMP/export_unproven.err" \
	|| fail "UNPROVEN export warning misreports verification status"
pass "UNPROVEN remains distinct from PROVEN and VIOLATED"

"$SAPPHIRE" export --target sysv_x64 "$TMP/export_contracts.asm::plain" \
	-o "$TMP/export_plain.o"
test -s "$TMP/export_plain.o" || fail "uncontracted symbol export changed"
pass "uncontracted exports remain allowed"

cat > "$TMP/export_callbacks.asm" <<'EOF'
module_version 1, 0, 0
contract cb_ok
	callback
	inputs rdi
	outputs rax
	clobbers rcx, flags
	stack_max 16
	stack_net 0
end
contract caller_ok
	inputs rdi, rsi
	outputs rax
	clobbers rcx, flags
	stack_max 24
	stack_net 0
end
contract caller_viol
	inputs rdi, rsi
	outputs rax
	clobbers flags
	stack_max 24
	stack_net 0
end
contract caller_unann
	inputs rdi, rsi
	outputs rax
	clobbers rcx, flags
	stack_max 24
	stack_net 0
end
region text, exec
caller_ok:
	call rsi  // advise:contract cb_ok
	ret
caller_viol:
	call rsi  // advise:contract cb_ok
	ret
caller_unann:
	call rsi
	ret
end
EOF

"$SAPPHIRE" export --target sysv_x64 "$TMP/export_callbacks.asm::caller_ok" \
	-o "$TMP/export_callback_ok.o" >"$TMP/export_callback_ok.err" 2>&1
test -s "$TMP/export_callback_ok.o" || fail "annotated callback caller did not export"
if grep -q 'UNPROVEN\|VIOLATED' "$TMP/export_callback_ok.err"; then
	cat "$TMP/export_callback_ok.err" >&2
	fail "annotated callback caller was not verified as PROVEN"
fi
pass "annotated indirect callback contract is preserved for verification"

if "$SAPPHIRE" export --target sysv_x64 "$TMP/export_callbacks.asm::caller_viol" \
	-o "$TMP/export_callback_viol.o" >"$TMP/export_callback_viol.err" 2>&1; then
	fail "callback clobber violation was exported"
fi
test ! -e "$TMP/export_callback_viol.o" \
	|| fail "callback clobber violation produced an object"
grep -q '\[VIOLATED\].*caller_viol.*rcx' "$TMP/export_callback_viol.err" \
	|| fail "callback clobber violation lacks useful diagnostic"
"$SAPPHIRE" export --target sysv_x64 --allow-contract-violations \
	"$TMP/export_callbacks.asm::caller_viol" -o "$TMP/export_callback_override.o" \
	>"$TMP/export_callback_override.err" 2>&1
test -s "$TMP/export_callback_override.o" || fail "callback violation override emitted no object"
grep -q '\[VIOLATED\].*caller_viol' "$TMP/export_callback_override.err" \
	|| fail "callback violation override hid the diagnostic"
pass "annotated callback clobber violation is refused before output and overridable"

"$SAPPHIRE" export --target sysv_x64 "$TMP/export_callbacks.asm::caller_unann" \
	-o "$TMP/export_callback_unann.o" >"$TMP/export_callback_unann.err" 2>&1
test -s "$TMP/export_callback_unann.o" || fail "intentionally unannotated callback did not export"
grep -q '\[UNPROVEN\].*caller_unann' "$TMP/export_callback_unann.err" \
	|| fail "unannotated indirect callback was not reported UNPROVEN"
pass "unannotated indirect calls remain intentionally unproven"

cat > "$TMP/export_callback_field.asm" <<'EOF'
module_version 1, 0, 0
contract cb_io
	callback
	inputs rdi, rsi
	outputs rax
	clobbers rcx, rdx
	stack_max 32
	stack_net 0
end
struct Ops
	fn_slot: u64  // advise:callback cb_io
	tag: u64
end
contract fn_bad_in
	inputs rdi, rsi, rdx
	outputs rax
	clobbers rcx
	stack_max 16
	stack_net 0
end
contract pop_bad_in
	inputs rdi
	outputs none
	clobbers rax
	stack_max 0
	stack_net 0
end
region text, exec
fn_bad_in:
	mov rax, rdx
	ret
pop_bad_in:
	lea rax, [fn_bad_in]
	mov qword [rdi + Ops.fn_slot], rax
	ret
end
EOF
if "$SAPPHIRE" export --target sysv_x64 "$TMP/export_callback_field.asm::pop_bad_in" \
	-o "$TMP/export_callback_field.o" >"$TMP/export_callback_field.err" 2>&1; then
	fail "incompatible callback field store was exported"
fi
test ! -e "$TMP/export_callback_field.o" \
	|| fail "incompatible callback field store produced an object"
grep -q '\[VIOLATED\].*pop_bad_in.*callback contract mismatch' \
	"$TMP/export_callback_field.err" || fail "callback field mismatch lacks useful diagnostic"
"$SAPPHIRE" export --target sysv_x64 --allow-contract-violations \
	"$TMP/export_callback_field.asm::pop_bad_in" -o "$TMP/export_callback_field_override.o" \
	>"$TMP/export_callback_field_override.err" 2>&1
test -s "$TMP/export_callback_field_override.o" \
	|| fail "callback field violation override emitted no object"
grep -q '\[VIOLATED\].*pop_bad_in.*callback contract mismatch' \
	"$TMP/export_callback_field_override.err" || fail "callback field override hid the diagnostic"
pass "callback field metadata is collected and violations are overridable"

cat > "$TMP/export_callback_only.asm" <<'EOF'
module_version 1, 0, 0
contract collide
	callback
	inputs rdi
	outputs rax
	clobbers rcx, flags
	stack_max 16
	stack_net 0
end
region text, exec
collide:
	xor rax, rax
	mov rcx, 1
	ret
end
EOF
"$SAPPHIRE" export --target sysv_x64 "$TMP/export_callback_only.asm::collide" \
	-o "$TMP/export_callback_only.o" >"$TMP/export_callback_only.err" 2>&1
test -s "$TMP/export_callback_only.o" || fail "callback-only name was not treated as UNPROVEN"
grep -q '\[UNPROVEN\] collide .*only an abstract callback contract' \
	"$TMP/export_callback_only.err" || fail "callback-only concrete body was not reported unverified"
pass "same-name abstract callback is explicitly reported unverified"

echo "=== ALL ${PASS} EXPORT CHECKS PASSED ==="
