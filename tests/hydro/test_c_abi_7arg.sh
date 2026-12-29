#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/paint.hydro" <<'EOF'
export struct Quad
	color: u32
	tag: u64
end
export type Paint = function(*Quad, i32, i32, *Quad, u32, *u32, *u32): u32
region text
	export "c" function paint(source: *Quad, width: i32, height: i32, dest: *Quad, capacity: u32, count: *u32, overflow: *u32): u32
		dest.tag = source.tag
		dest.color = source.color + capacity
		count.* = (width as u32) + capacity
		overflow.* = height as u32
		return capacity
	end
	export "c" function nested(cb: Paint, source: *Quad, dest: *Quad, count: *u32, overflow: *u32): u32
		return cb(source, -23, -42, dest, paint(source, -3, -7, dest, 0x80000010, count, overflow), count, overflow) + count.*
	end
	export "c" function direct(): i64
		return narrow(-1, 2, -3, 4, -5, 6, -7)
	end
	export "c" function via_pointer(): i64
		local cb = narrow
		return cb(-1, 2, -3, 4, -5, 6, -7)
	end
	export "c" function narrow(a: i8, b: u8, c: i16, d: u16, e: i8, f: u16, g: i16): i64
		return (a as i64) + (b as i64) + (c as i64) + (d as i64) + (e as i64) + (f as i64) + (g as i64)
	end
end
EOF
cat >"$d/run.c" <<'EOF'
#include <stdint.h>
#include <assert.h>
typedef struct { uint32_t color; uint64_t tag; } Quad;
typedef uint32_t Paint(Quad *, int32_t, int32_t, Quad *, uint32_t, uint32_t *, uint32_t *);
extern Paint paint;
extern uint32_t nested(Paint *, Quad *, Quad *, uint32_t *, uint32_t *);
extern int64_t direct(void), via_pointer(void);
extern int64_t narrow(int8_t, uint8_t, int16_t, uint16_t, int8_t, uint16_t, int16_t);
static Quad source = { 17, UINT64_C(0xabcdef1234567890) }, dest;
static uint32_t count, overflow;
static uint32_t check(Quad *s, int32_t w, int32_t h, Quad *t, uint32_t n, uint32_t *c, uint32_t *o) {
	assert(s == &source && t == &dest && c == &count && o == &overflow);
	assert(w == -23 && h == -42 && n == 0x80000010u);
	assert(*c == n - 3 && *o == (uint32_t)-7);
	return paint(s, w, h, t, n, c, o);
}
int main(void) {
	assert(nested(check, &source, &dest, &count, &overflow) == 9);
	assert(count == 0x7ffffff9 && overflow == (uint32_t)-42);
	assert(dest.tag == source.tag && dest.color == 0x80000021);
	assert(direct() == -4 && via_pointer() == -4);
	assert(narrow(-123, 241, -30211, 54321, -87, 65531, -32123) == -123+241-30211+54321-87+65531-32123);
}
EOF
"${HYDRO:-./hydro}" compile "$d/paint.hydro" -o "$d/portable.asm"
for abi in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$sap" check --emit obj --target "$abi" --contracts --check-unemitted --failures-only "$d/paint.hydro" | tee "$d/check"
	grep -Fxq '# check summary: 5 proven, 0 violated, 0 unproven, 0 findings' "$d/check"
	"$sap" check --target "$abi" --contracts --check-unemitted --failures-only "$d/portable.asm" | grep -Fx '# check summary: 5 proven, 0 violated, 0 unproven, 0 findings'
	"$sap" build --no-cache --target "$abi" --emit obj "$d/paint.hydro" -o "$d/$abi.o"
	llvm-objdump --no-print-imm-hex --no-show-raw-insn -d "$d/$abi.o" >"$d/dis"
	python3 - "$abi" "$d/dis" <<'PY'
import re, sys
abi, path = sys.argv[1:]
text = open(path).read()
def body(name):
    return re.split(r'<_?' + name + r'>:\n', text)[1].split('\n\n')[0]
paint, nested = body('paint'), body('nested')
if abi.endswith('x64'):
    def frame(code):
        return int(re.search(r'subq\s+\$(\d+), %rsp', code)[1])
    offsets = [40, 48, 56] if abi == 'win64_x64' else [8]
    incoming = {int(n) - frame(paint) for n in re.findall(r'movq\s+(\d+)\(%rsp\),', paint)}
    assert set(offsets) <= incoming, (abi, incoming)
    assert frame(nested) % 16 == 8 and frame(nested) >= max(offsets)
    calls = re.split(r'callq\s+', nested)
    assert len(calls) == 3 and calls[-1].startswith('*')
    for setup in calls[:-1]:
        stores = {int(n or 0) for n in re.findall(r'movq\s+%\w+, (\d*)\(%rsp\)', setup)}
        assert {n - 8 for n in offsets} <= stores, (abi, stores)
else:
    assert re.search(r'\bx6\b', paint)
    assert re.search(r'\bblr\s+x\d+', nested)
    assert len(re.findall(r'ldr\s+x6,', nested)) == 2
    assert all(int(n) % 16 == 0 for n in re.findall(r'sub\s+sp, sp, #(\d+)', nested))
PY
	case $abi in
		sysv_x64) cc "$d/run.c" "$d/$abi.o" -o "$d/run"; "$d/run" ;;
		aapcs64) aarch64-linux-gnu-gcc -static "$d/run.c" "$d/$abi.o" -o "$d/run"; qemu-aarch64 "$d/run" ;;
	esac
	echo "PASS: $abi"
done
sed 's/export "c" function narrow/export function narrow/' "$d/paint.hydro" >"$d/private.hydro"
if "$sap" check "$d/private.hydro" >"$d/msg" 2>&1; then exit 1; fi
grep -Fq 'callbacks require a C ABI function' "$d/msg"
for signature in 'bad(value: Quad)' 'bad(): Quad'; do
	printf 'struct Quad\n\tvalue: u64\nend\nextern "c" function %s\n' "$signature" >"$d/bad.hydro"
	if "$sap" check "$d/bad.hydro" >"$d/msg" 2>&1; then exit 1; fi
	grep 'cannot be passed or returned by value' "$d/msg"
done
