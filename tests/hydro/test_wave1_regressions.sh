#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
trap 'echo "FAIL: line $LINENO: $BASH_COMMAND" >&2' ERR

# Library regions otherwise pass with zero contracts checked.
prove() {
	local targets=$1
	shift
	"$SAP" check --target "$targets" --contracts --check-unemitted --failures-only "$@" | tee "$TMP/check.log"
	local -a abis
	IFS=, read -ra abis <<<"$targets"
	[[ $(grep -Ec '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' "$TMP/check.log") == ${#abis[@]} ]]
}

reject() {
	if "$SAP" check --target sysv_x64 --contracts "$@" >"$TMP/rejected" 2>&1; then
		cat "$TMP/rejected" >&2
		echo "FAIL: unexpectedly accepted $*" >&2
		exit 1
	fi
}

# The void call defines neither a return value nor the caller's saved pointer.
cat >"$TMP/invalid.asm" <<'EOF'
contract dirty
	clobbers abi.volatile_gp, flags
	stack_net 0
end
dirty:
	do
		let result @ abi.ret0, tmp @ abi.t1
		result = 77
		tmp = 99
		ret
	end
contract bad_return
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
bad_return:
	do
		let result @ abi.ret0
		frame save abi.lr, align 16
			invoke dirty
			result += 1
		end
		ret
	end
contract bad_pointer
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
bad_pointer:
	do
		let input @ abi.arg0, saved @ abi.t1, result @ abi.ret0
		frame save abi.lr, align 16
			saved = input
			invoke dirty
			result = mem64[saved]
		end
		ret
	end
EOF

cat >"$TMP/record.hydro" <<'EOF'
struct Value
	kind: u64
	tag: u64
	number: u64
	payload: u64
end
region text
	noinline function dirty(p: *u64, x: u64)
		p.* = x * 7 + 3
	end
	noinline function record(x: u64): i64
		local mark: u64 = 0
		if x ~= 0 then dirty(&mark, x) end
		local v: Value = { kind = 1, number = x, ..0 }
		if v.kind ~= 1 or v.number ~= x then return 1 end
		if v.tag ~= 0 or v.payload ~= 0 then return 2 end
		if x ~= 0 and mark ~= x * 7 + 3 then return 3 end
		return 0
	end
	noinline function live(x: u64): u64
		local saved = x * 13 + 5
		local v: Value = { kind = 1, number = x, ..0 }
		if v.tag ~= 0 or v.payload ~= 0 then return 0 end
		return saved + v.number + v.kind
	end
	export function main(): i64
		if record(0) ~= 0 then return 4 end
		if record(17) ~= 0 then return 5 end
		if live(17) ~= 244 then return 6 end
		return 0
	end
end
EOF
prove sysv_x64,aapcs64 "$TMP/record.hydro"
"$SAP" build --target sysv_x64 "$TMP/record.hydro" -o "$TMP/record"
chmod +x "$TMP/record"
"$TMP/record"
reject --only bad_return "$TMP/invalid.asm"
grep -Fq 'meaningful read of undefined or unspecified register rax' "$TMP/rejected"
echo 'PASS #364: conditional void call, zero fields, live local and undefined return control'

# Emit the library region and expose its entry point to the system linker.
object_wrapper() {
	cat >"$TMP/$1.asm" <<EOF
import "$1.hydro" as lib
export $2, function
region text, exec, align=16
$2:
	do
		tail_invoke lib.$2
	end
	emit lib.text
end
EOF
}

cat >"$TMP/dispatch.hydro" <<'EOF'
region text
	export "c" function dispatch(k: u64): u64
		match k
		when 0 then return 100
		when 1 then return 101
		when 2 then return 104
		when 3 then return 109
		when 4 then return 116
		when 5 then return 125
		when 6 then return 136
		when 7 then return 149
		else return 9999
		end
	end
end
EOF
object_wrapper dispatch dispatch
for target in sysv_x64 aapcs64; do
	object="$TMP/$target.o"
	"$SAP" build --opt safe --emit obj --target "$target" "$TMP/dispatch.asm" -o "$object"
	readelf -rW "$object" | awk '
		/^Relocation section/ { text = /[.]rela[.]text[^.[:alnum:]_]/ }
		text && ($3 == "R_X86_64_64" || $3 == "R_AARCH64_ABS64") { print; exit 1 }'
done
# A compare chain would also pass the relocation checks.
objdump -d "$TMP/sysv_x64.o" >"$TMP/dispatch.dis"
grep -Eq 'movslq[[:space:]]+.*\(' "$TMP/dispatch.dis"
grep -Eq 'jmp[[:space:]]+\*%' "$TMP/dispatch.dis"
cc -shared -Wl,-z,text "$TMP/sysv_x64.o" -o "$TMP/libdispatch.so"
readelf -dW "$TMP/libdispatch.so" | awk '/TEXTREL/ { print; exit 1 }'
cat >"$TMP/run.c" <<'EOF'
#include <stdint.h>
extern uint64_t dispatch(uint64_t);
int main(void) {
	for (uint64_t i = 0; i < 8; ++i)
		if (dispatch(i) != 100 + i*i) return i + 1;
	return dispatch(8) != 9999 || dispatch(UINT64_MAX) != 9999;
}
EOF
cc "$TMP/run.c" -L"$TMP" -ldispatch -Wl,-rpath,'$ORIGIN' -o "$TMP/run"
"$TMP/run"
echo 'PASS #365: PIC jump table, no absolute text relocations or TEXTREL, 8 arms and fallback'

cat >"$TMP/backend.asm" <<'EOF'
import "std/gpu/backend/amd_drm.asm" as amd
emit amd.core
emit amd.compute
emit amd.gfx
EOF
prove sysv_x64,aapcs64 --only amd.cmd_begin "$TMP/backend.asm"
echo 'PASS #366: amd.cmd_begin alias contract'

cat >"$TMP/atomic.hydro" <<'EOF'
region text
	noinline function update(a: *u32, b: *u64): i64
		if atomic_fetch_add_u32(a, 7) ~= 10 then return 1 end
		if atomic_cas_u32(a, 17, 42) ~= 17 then return 2 end
		if atomic_cas_u32(a, 17, 99) ~= 42 then return 3 end
		if atomic_fetch_add_u64(b, 7) ~= 0xffffffff then return 4 end
		if atomic_cas_u64(b, 0x100000006, 0x200000042) ~= 0x100000006 then return 5 end
		if atomic_cas_u64(b, 0x42, 99) ~= 0x200000042 then return 6 end
		return 0
	end
	noinline function exercise(): i64
		local a: u32 = 10
		local b: u64 = 0xffffffff
		local status = update(&a, &b)
		if status ~= 0 then return status end
		if a ~= 42 or b ~= 0x200000042 then return 7 end
		return 0
	end
	export function main(): i64
		return exercise()
	end
end
EOF
prove aapcs64,sysv_x64 "$TMP/atomic.hydro"
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" "$TMP/atomic.hydro" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
"$TMP/sysv_x64"
echo 'PASS #367: sysv_x64 fetch-add, CAS success and failure (u32/u64)'
if runner=$(command -v qemu-aarch64 || command -v qemu-aarch64-static); then
	"$runner" "$TMP/aapcs64"
	echo 'PASS #367: aapcs64 fetch-add, CAS success and failure (u32/u64)'
else
	echo 'SKIP #367: aapcs64 execution (qemu-aarch64 unavailable)'
fi

reject --check-unemitted --contract-steps 5 std/mem.hydro
for marker in '[UNPROVEN]' 'limit=5' '--contract-steps' '[check] max_steps'; do
	grep -Fq -- "$marker" "$TMP/rejected"
done
prove sysv_x64 --contract-steps 32768 std/mem.hydro
echo 'PASS #368: step limit and both remedies reported; 32768 steps prove std/mem.hydro'

cat >"$TMP/ui.hydro" <<'EOF'
export struct Style
	alpha: u8
	elevation: u32
end
const assert(sizeof(Style) == 8)
const assert(offsetof(Style, elevation) == 4)
region text
	noinline function mix(low: u64, high: u64, t: u64): u64
		return low + (((high - low) * t + 32768) >> 16)
	end
	noinline function scale(value: u64, factor: u64): u64
		return (value * factor + 32768) >> 16
	end
	export "c" function style_at(out: *Style, level: u64, alpha: u64, factor: u64)
		local height: u64 = 0
		if level < 65536 then
			height = mix(0, 3, level)
		else
			height = mix(3, 12, level - 65536)
		end
		local opacity = scale(alpha, factor)
		local elevation = scale(height, factor)
		if opacity > 255 then opacity = 255 end
		out.alpha = opacity as u8
		out.elevation = elevation as u32
	end
end
EOF
cat >"$TMP/import.asm" <<'EOF'
before:
import "ui.hydro" as ui
assert $ == before
byte 1
EOF
"$SAP" build --target sysv_x64 "$TMP/import.asm" -o "$TMP/import.bin"
[[ $(wc -c <"$TMP/import.bin") == 1 ]]
prove sysv_x64,aapcs64 "$TMP/ui.hydro"
object_wrapper ui style_at
"$SAP" build --target sysv_x64 --emit obj "$TMP/ui.asm" -o "$TMP/ui.o"
cc -shared -Wl,-z,text "$TMP/ui.o" -o "$TMP/ui.so"
python3 - "$TMP/ui.so" <<'PY'
import ctypes as c
import itertools
import sys

class Style(c.Structure):
    _fields_ = [('alpha', c.c_uint8), ('elevation', c.c_uint32)]

style_at = c.CDLL(sys.argv[1]).style_at
style_at.argtypes = [c.POINTER(Style), c.c_uint64, c.c_uint64, c.c_uint64]
style_at.restype = None
unit = 1 << 16
levels = [0, 1, unit//2, unit-1, unit, unit+1, 3*unit//2, 2*unit-1, 2*unit]
factors = [0, 1, unit//3, unit//2, unit-1, unit, unit+1, 2*unit, 2**32-1]
tiers = [0, 3, 12]
count = 0
for level, alpha, factor in itertools.product(levels, [0, 1, 127, 254, 255], factors):
    tier = min(level // unit, 1)
    t = level - tier * unit
    height = ((unit-t)*tiers[tier] + t*tiers[tier+1] + unit//2) // unit
    expected = (min(255, (alpha*factor + unit//2) // unit), (height*factor + unit//2) // unit)
    result = Style(123, 0xffffffff)
    style_at(c.byref(result), level, alpha, factor)
    actual = (result.alpha, result.elevation)
    if actual != expected:
        raise SystemExit(f'FAIL #381: {(level, alpha, factor)}: {actual} != {expected}')
    count += 1
print(f'PASS #381: zero-byte import and {count} Q16 UI differential cases')
PY
reject --only bad_pointer "$TMP/invalid.asm"
grep -Fq 'meaningful read of undefined or unspecified register r11' "$TMP/rejected"
echo 'PASS #381: volatile pointer across call rejected'
