#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/api.hydro" <<'EOF'
export extern "c" function adjust(value: i64): i64
export extern "c" function last(a: i64, b: i64, c: i64, d: i64, e: i64, f: i64, g: i64): i64
export extern "c" function apply(cb: function(i64): i64, value: i64): i64
EOF
cat >"$d/public.hydro" <<'EOF'
export from "api.hydro" { adjust, apply }
EOF
cat >"$d/use.hydro" <<'EOF'
import "public.hydro" as api
import "api.hydro" as raw
extern "c" function finish(value: i64): i64
region text, exec
	export "c" function forward(value: i64): i64
		return api.adjust(value)
	end
	export "c" function send_callback(value: i64): i64
		return api.apply(forward, value)
	end
	export "c" function round_trip(value: i64): i64
		local result = api.apply(api.adjust, value)
		return finish(result) + api.adjust(value) + raw.last(1, 2, 3, 4, 5, 6, value)
	end
end
EOF
cat >"$d/run.c" <<'EOF'
#include <stdint.h>
extern int64_t forward(int64_t), round_trip(int64_t), send_callback(int64_t);
int64_t adjust(int64_t x) { return x * 3 + 2; }
int64_t apply(int64_t (*cb)(int64_t), int64_t x) { return cb == adjust ? cb(x - 7) : cb == forward ? cb(x + 5) : 999; }
int64_t last(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g) {
	return a + b + c + d + e + f + g;
}
int64_t finish(int64_t x) { return 5 * x; }
int main(void) { return forward(-11) != -31 || round_trip(4) != 4 || send_callback(8) != 41; }
EOF
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	obj=$d/$abi.o
	"$sap" check --emit obj --target "$abi" --contracts --check-unemitted --failures-only "$d/use.hydro" | tee "$d/check"
	grep -Fxq '# check summary: 3 proven, 0 violated, 0 unproven, 0 findings' "$d/check"
	"$sap" build --no-cache --emit obj --target "$abi" "$d/use.hydro" -o "$obj"
	llvm-readobj --relocations "$obj" >"$d/relocs"
	case $abi in
		sysv_x64) call=R_X86_64_PLT32; address=R_X86_64_GOTPCREL ;;
		aapcs64) call=R_AARCH64_CALL26; address='R_AARCH64_ADR_GOT_PAGE R_AARCH64_LD64_GOT_LO12_NC' ;;
		darwin_x64) call=X86_64_RELOC_BRANCH; address=X86_64_RELOC_GOT_LOAD ;;
		darwin_a64) call=ARM64_RELOC_BRANCH26; address='ARM64_RELOC_GOT_LOAD_PAGE21 ARM64_RELOC_GOT_LOAD_PAGEOFF12' ;;
		win64_x64) call=IMAGE_REL_AMD64_REL32; address=$call ;;
		win64_a64) call=IMAGE_REL_ARM64_BRANCH26; address='IMAGE_REL_ARM64_PAGEBASE_REL21 IMAGE_REL_ARM64_PAGEOFFSET_12A' ;;
	esac
	for name in apply finish adjust last; do
		grep -Eq "$call ([0-9]+ )?_?$name( |$)" "$d/relocs"
	done
	for kind in $address; do
		for name in adjust forward; do grep -Eq "$kind ([0-9]+ )?_?$name( |$)" "$d/relocs"; done
	done
	if [[ $abi == win64_x64 ]]; then [[ $(grep -c "$call adjust " "$d/relocs") == 3 ]]; fi
	echo "PASS: $abi relocations"
	case $abi in
		sysv_x64) compiler=cc; runner=() ;;
		aapcs64) compiler=aarch64-linux-gnu-gcc; runner=(qemu-aarch64 -L /usr/aarch64-linux-gnu) ;;
		*) continue ;;
	esac
	"$compiler" -shared -Wl,-z,text "$obj" -o "$d/libuse.so"
	readelf -dW "$d/libuse.so" | awk '/TEXTREL/ {exit 1}'
	"$compiler" "$d/run.c" -L"$d" -luse -Wl,-rpath,'$ORIGIN' -o "$d/run"
	"${runner[@]}" "$d/run"
done
