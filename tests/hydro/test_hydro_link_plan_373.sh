#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/shared.hydro" <<'EOF'
region common_code, exec, align=32
	export function twice(value: i64): i64
		return value * 2
	end
	export function unused(): i64
		return -1
	end
end
EOF
cat >"$d/left.hydro" <<'EOF'
import "shared.hydro" as shared
region left_code, exec
	export "c" function add(value: i64): i64
		return shared.twice(value) + 1
	end
end
EOF
cat >"$d/right.hydro" <<'EOF'
import "shared.hydro" as shared
region right_code, exec
	export "c" function subtract(value: i64): i64
		return shared.twice(value) - 1
	end
end
EOF
cat >"$d/kernels.hydro" <<'EOF'
region fast_code, exec, allow_simd, requires=avx2, align=64
	export "c" function callback(value: i64): i64
		return value + 19
	end
	function hidden(): i64
		return 0
	end
end
EOF
# A pre-existing data module, not a host or composition shim.
cat >"$d/assets.asm" <<'EOF'
region palette, alloc, align=16
colors:
	dword 0x12345678
end
region optional, alloc
logo:
	byte "unused asset"
end
EOF
cat >"$d/library.hydro" <<'EOF'
import "left.hydro" as left
import "right.hydro" as right
import "kernels.hydro" as kernels
import "assets.asm" as assets
emit left.left_code
export "c" plus_one = left.add
export "c" minus_one = right.subtract
link kernels.callback
link assets.colors
EOF
build=("$sap" build --target sysv_x64 --no-cache --emit obj --prune)
check=("$sap" check --target sysv_x64 --emit obj --prune --contracts)
for name in first again; do
	"${build[@]}" --link-report "$d/$name.plan" --map "$d/$name.map" "$d/library.hydro" -o "$d/$name.o"
done
cmp "$d/first.plan" "$d/again.plan"
cmp "$d/first.o" "$d/again.o"
grep -q 'roots=4 regions=5' "$d/first.plan"
grep -Eq 'region left.left_code .*section=text status=explicit' "$d/first.plan"
grep -Eq 'region shared.common_code .*section=text .*dedup=[1-9].*left.left_code' "$d/first.plan"
grep -Eq 'region assets.palette .*section=rodata' "$d/first.plan"
grep -q 'requires=avx2' "$d/first.map"
readelf -SW "$d/first.o" >"$d/sections"
python3 - "$d" <<'PY'
import re, sys, pathlib
p = pathlib.Path(sys.argv[1])
plan = (p/'first.plan').read_text()
sections = (p/'sections').read_text()
actual = {}
for line in sections.splitlines():
    m = re.match(r'\s*\[\s*\d+\]\s+\.(\w+)\s+PROGBITS\s+(.*)', line)
    if m:
        fields = m[2].split()
        actual[m[1]] = fields[4], int(fields[-1]), int(fields[2],16)
assert set(actual) == set(re.findall(r'  region \w+\.(\w+) ',plan)), sections
for name, (flags,align,size) in actual.items():
    assert flags == ('A' if name == 'palette' else 'AX') and size, actual
    assert align >= {'common_code':32,'fast_code':64,'palette':16}.get(name,1), actual
PY
"${check[@]}" "$d/library.hydro" >"$d/checked"
llvm-nm -j "$d/first.o" >"$d/names"
for name in twice callback add subtract; do
	grep -Fxq "$name" "$d/names"
	grep -Eq "PROVEN .*\\.$name " "$d/checked"
done
if grep -Eq 'unused|logo' "$d/names" "$d/checked"; then exit 1; fi
"$sap" check --target sysv_x64 --emit obj --no-prune --contracts --check-unemitted "$d/library.hydro" >"$d/all"
grep -q 'shared.unused' "$d/all"
cat >"$d/main.c" <<'EOF'
#include <stdint.h>
extern int64_t plus_one(int64_t), minus_one(int64_t);
int main(void) { return plus_one(7) != 15 || minus_one(7) != 13; }
EOF
cc "$d/main.c" "$d/first.o" -o "$d/run"
"$d/run"
sed '/^link assets.colors/d' "$d/library.hydro" >"$d/import.hydro"
sed '/^import "assets.asm"/d' "$d/import.hydro" >"$d/bare.hydro"
for name in import bare; do
	"${build[@]}" "$d/$name.hydro" -o "$d/$name.o"
done
cmp "$d/import.o" "$d/bare.o"
sed 's/^emit left.left_code$/region placed, exec, align=32\n\temit left.left_code\nend/' "$d/library.hydro" >"$d/typed.hydro"
"${build[@]}" --link-report "$d/typed.plan" "$d/typed.hydro" -o "$d/typed.o"
grep -Eq 'region typed.placed .*section=text' "$d/typed.plan"
readelf -SW "$d/typed.o" | grep -E '\.placed .* AX .* 32$' >/dev/null
cc "$d/main.c" "$d/typed.o" -o "$d/typed"
"$d/typed"
cat >"$d/app.hydro" <<'EOF'
import "kernels.hydro" as kernels
link kernels.callback
region text
	export function main(): i64
		return 0
	end
end
EOF
"$sap" build --target sysv_x64 --prune --link-report "$d/app.plan" "$d/app.hydro" -o "$d/app"
grep -Fxq 'root kernels.callback' "$d/app.plan"
grep -Fxq 'root app.main' "$d/app.plan"
chmod +x "$d/app"
"$d/app"
sed -i 's/kernels.callback/kernels.hidden/' "$d/app.hydro"
if "$sap" build --target sysv_x64 "$d/app.hydro" -o "$d/bad" >"$d/err" 2>&1; then exit 1; fi
grep -q 'link requires a public symbol' "$d/err"
for failure in missing ambiguous unknown; do
	case $failure in
		missing) attrs=''; message='no unambiguous section class' ;;
		ambiguous) attrs=', exec, write'; message='conflicting attributes' ;;
		unknown) attrs=', alloc'; message='unresolved reference' ;;
	esac
	printf 'region opaque%s\nentrypoint:\n\tbyte 1\nend\n' "$attrs" >"$d/bad.asm"
	printf 'import "bad.asm" as bad\nlink bad.entrypoint\n' >"$d/bad.hydro"
	if [[ $failure == unknown ]]; then sed -i 's/entrypoint/absent/' "$d/bad.hydro"; fi
	if "${build[@]}" "$d/bad.hydro" -o "$d/bad.o" >"$d/err" 2>&1; then exit 1; fi
	grep -q "$message" "$d/err"
	if "${check[@]}" "$d/bad.hydro" >"$d/err" 2>&1; then exit 1; fi
	grep -q "$message" "$d/err"
done
if "$sap" build --emit obj -t aapcs64 "$d/library.hydro" -o "$d/bad.o" >"$d/err" 2>&1; then exit 1; fi
grep -q 'not valid for target architecture' "$d/err"
echo 'PASS: deterministic Hydro roots, explicit placement, diamond, asset and ISA metadata'
