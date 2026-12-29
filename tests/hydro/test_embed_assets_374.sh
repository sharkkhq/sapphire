#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/../.."
sap=$(realpath "${SAPPHIRE:-./sapphire}")
hydro=$(realpath "${HYDRO:-./hydro}")
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR
mkdir -p "$d/lib/data" "$d/work/data"
cd "$d/work"
printf 'wrong directory' >data/a.bin
printf '\x81\0ABC\xff' >../lib/data/a.bin
printf 'second\0payload!' >../lib/data/b.bin
: >../lib/data/empty.bin
cat >../lib/assets.hydro <<'EOF'
export embed alpha "data/a.bin", align=64
export embed beta "data/b.bin", align=256
export embed empty "data/empty.bin", align=32
EOF
printf 'import "../lib/assets.hydro" as assets\n' >none.hydro
"$sap" build --no-cache --prune -t sysv_x64 none.hydro -o none.bin
[[ ! -s none.bin ]]
"$hydro" compile ../lib/assets.hydro -o ../lib/lowered.asm
printf 'import "../lib/lowered.asm" as assets\nlink assets.alpha\n' >standalone.hydro

# Check actual ELF64 section flags, alignment, extent and bytes, not just names.
sections() {
	python3 - "$@" <<'PY'
import pathlib, struct, sys
image = pathlib.Path(sys.argv[1]).read_bytes()
offset, = struct.unpack_from('<Q', image, 40)
size, count, names = struct.unpack_from('<HHH', image, 58)
headers = [struct.unpack_from('<IIQQQQIIQQ', image, offset+i*size) for i in range(count)]
strings = headers[names][4]
expected = set(sys.argv[2:])
found = set()
for index, kind, flags, address, start, length, _, _, alignment, _ in headers:
    name = image[strings+index:].split(b'\0', 1)[0].decode()
    if not name.startswith('._asset__'):
        continue
    asset = name.removeprefix('._asset__')
    file, boundary = {'alpha': ('a',64), 'beta': ('b',256), 'empty': ('empty',32)}[asset]
    assert asset not in found and kind == 1 and flags == 2, name
    assert alignment == boundary and start % boundary == 0, name
    assert image[start:start+length] == pathlib.Path('../lib/data/'+file+'.bin').read_bytes(), name
    found.add(asset)
assert found == expected, (found, expected)
PY
}
for selection in none alpha beta both standalone; do
	case $selection in
		none) names=() ;;
		both) names=(alpha beta) ;;
		standalone) names=(alpha) ;;
		*) names=("$selection") ;;
	esac
	if [[ $selection != none && $selection != standalone ]]; then
		{ cat none.hydro; printf 'link assets.%s\n' "${names[@]}"; } >"$selection.hydro"
	fi
	"$sap" build --no-cache --emit obj --prune -t sysv_x64 "$selection.hydro" -o "$selection.o"
	sections "$selection.o" "${names[@]}"
done
: >bare.hydro
"$sap" build --no-cache --emit obj --prune -t sysv_x64 bare.hydro -o bare.o
cmp none.o bare.o

cat none.hydro >library.hydro
for name in alpha beta empty; do
	cat >>library.hydro <<EOF
region read_$name, exec
	export "c" function get_$name(length: *usize): *const u8
		local data, size = assets.$name()
		length[0] = size
		return data
	end
end
EOF
done
cat >run.c <<'EOF'
#include <stdint.h>
#include <string.h>
extern const unsigned char *get_alpha(size_t *), *get_beta(size_t *), *get_empty(size_t *);
int main(void) {
    size_t n, m;
    const unsigned char *a = get_alpha(&n);
    if (n != 6 || (uintptr_t)a % 64 || memcmp(a, "\x81\0ABC\xff", 6)) return 1;
    if (get_alpha(&m) != a || m != n) return 2;
    const unsigned char *b = get_beta(&n);
    if (n != 15 || (uintptr_t)b % 256 || memcmp(b, "second\0payload!", 15)) return 3;
    get_empty(&n);
    return n != 0;
}
EOF
for target in sysv_x64 aapcs64; do
	compiler=cc
	runner=()
	if [[ $target == aapcs64 ]]; then
		compiler=aarch64-linux-gnu-gcc
		runner=(qemu-aarch64 -L /usr/aarch64-linux-gnu)
	fi
	args=(--emit obj --prune -t "$target" library.hydro)
	"$sap" check --contracts "${args[@]}" >checked
	for name in alpha beta empty; do grep -Eq "PROVEN .*assets\.$name " checked; done
	"$sap" build --no-cache "${args[@]}" -o library.o
	sections library.o alpha beta empty
	"$compiler" -shared -Wl,-z,text library.o -o libassets.so
	readelf -dW libassets.so >dynamic
	if grep -q TEXTREL dynamic; then exit 1; fi
	"$compiler" run.c -L. -lassets -Wl,-rpath,'$ORIGIN' -o run
	"${runner[@]}" ./run
done

cached() {
	"$sap" build --emit obj --prune -t sysv_x64 --cache-dir cache --cache-report report.json alpha.hydro -o cached.o
	sections cached.o alpha
}
cached
cached
grep -q '"image_hit":true' report.json
cp -p ../lib/data/a.bin before
printf '\x81\0XYZ\xff' >../lib/data/a.bin
touch -r before ../lib/data/a.bin
cached
grep -q '"image_hit":false' report.json

reject() {
	if "$sap" build --emit obj -t sysv_x64 bad.hydro -o bad.o >err 2>&1; then exit 1; fi
	grep -Fq "$1" err
}
for alignment in 0 3; do
	printf 'embed bad "data/a.bin", align=%s\n' "$alignment" >bad.hydro
	reject 'positive power-of-two'
done
printf 'embed bad "absent.bin", align=8\n' >bad.hydro
reject 'incbin cannot open file'
for badpath in '../lib/data/a.bin' 'data/../a.bin' '..' '/etc/passwd'; do
	printf 'embed bad "%s", align=8\n' "$badpath" >bad.hydro
	reject 'expected top-level embed'
done
printf 'region r, exec\n\tembed bad "data/a.bin", align=8\nend\n' >bad.hydro
reject 'expected top-level embed'
sed 's/length\[0\] = size/data[0] = 1/' library.hydro >bad.hydro
reject 'cannot write through *const pointer'
echo 'PASS: exact, aligned, immutable Hydro assets, independent placement, warm cache and PIC execution'
