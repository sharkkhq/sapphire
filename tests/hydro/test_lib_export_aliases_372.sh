#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/direct.hydro" <<'EOF'
region text, exec
	export "c" function combine(a: i64, b: i64, c: i64, d: i64, e: i64, f: i64, g: i64): i64
		return a + b + c + d + e + f + g
	end
	export "c" function scale(value: i64): i64
		return value * 3
	end
end
EOF
sed '$d' "$d/direct.hydro" >"$d/implementation.hydro"
cat >>"$d/implementation.hydro" <<'EOF'
	export "c" function incidental(): i64
		return 33
	end
	export function internal(): i64
		return 55
	end
end
EOF
cat >"$d/public.hydro" <<'EOF'
export from "implementation.hydro" { combine, scale, internal }
EOF
cat >"$d/library.hydro" <<'EOF'
import "public.hydro" as impl
export "c" total = impl.combine
export "c" legacy_total = impl.combine
export "c" triple = impl.scale
EOF
cat >"$d/main.c" <<'EOF'
#include <stdint.h>
typedef int64_t Sum(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t);
extern Sum total, legacy_total;
extern int64_t triple(int64_t);
int main(void) {
	return total(1,2,3,4,5,6,-70) != -49 || legacy_total(-1,2,3,4,5,6,70) != 89 || triple(-7) != -21;
}
EOF
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	for name in direct library; do
		"$sap" build --emit obj --target "$abi" --prune --no-cache "$d/$name.hydro" -o "$d/$name.o"
	done
	python3 - "$abi" "$d" <<'PY'
import subprocess, sys
abi, path = sys.argv[1:]
prefix = '_' if abi.startswith('darwin') else ''
def inspect(name):
    obj = f'{path}/{name}.o'
    def run(*args):
        return subprocess.check_output([*args, obj], text=True)
    symbols = {}
    for line in run('llvm-nm', '-g').splitlines():
        address, kind, symbol = line.split()
        assert kind == 'T' and symbol.startswith(prefix) and symbol not in symbols, line
        symbols[symbol] = int(address, 16)
    sections = [line.split()[1] for line in run('llvm-objdump', '-h').splitlines() if line.endswith('TEXT')]
    assert sections == ['__text' if prefix else '.text'], sections
    text = run('llvm-objdump', '-s', '-j', sections[0]).split('Contents of section ')[1]
    return symbols, text
base, code = inspect('direct')
public, actual = inspect('library')
expected = {prefix+k: base[prefix+v] for k,v in [('total','combine'), ('legacy_total','combine'), ('triple','scale')]}
assert public == expected and len(set(public.values())) == 2, (abi, public, expected)
assert actual == code, (abi, actual, code)
PY
	case $abi in
		sysv_x64) compiler=cc; runner=() ;;
		aapcs64) compiler=aarch64-linux-gnu-gcc; runner=(qemu-aarch64 -L /usr/aarch64-linux-gnu) ;;
		*) echo "PASS: $abi object"; continue ;;
	esac
	"$compiler" -shared -nostdlib -Wl,-z,text,-z,defs "$d/library.o" -o "$d/libexample.so"
	readelf -dW "$d/libexample.so" | awk '/TEXTREL|NEEDED/ {exit 1}'
	"$compiler" "$d/main.c" -L"$d" -lexample -Wl,-rpath,'$ORIGIN' -o "$d/run"
	"${runner[@]}" "$d/run"
	echo "PASS: $abi object and shared execution"
done
for bad in 'total = impl.scale' 'wrong = impl.internal' 'wrong = impl.absent'; do
	cp "$d/library.hydro" "$d/bad.hydro"
	printf 'export "c" %s\n' "$bad" >>"$d/bad.hydro"
	if "$sap" build --emit obj "$d/bad.hydro" -o "$d/bad.o" >"$d/msg" 2>&1; then exit 1; fi
	if [[ $bad == total* ]]; then grep -q 'duplicate C export name' "$d/msg"
	else grep -q 'C alias requires a public' "$d/msg"; fi
done
# Also reject an export "c" alias followed by an extern "c" declaration of the same name.
cp "$d/library.hydro" "$d/bad_extern.hydro"
printf 'extern "c" function total(a: i32, b: i32): i32\n' >>"$d/bad_extern.hydro"
if "$sap" build --emit obj "$d/bad_extern.hydro" -o "$d/bad_extern.o" >"$d/msg" 2>&1; then exit 1; fi
grep -q 'duplicate C export name' "$d/msg"
