#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_asm_enum_interop.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

case "$HOST_ARCH" in
    x86_64) TARGET=sysv_x64 ;;
    aarch64) TARGET=aapcs64 ;;
    *) echo "FAIL: unsupported host architecture: $HOST_ARCH"; exit 1 ;;
esac

cat > "$TMP/enums.asm" << 'EOF'
BASE_FLAG = 1

enum Op
	KEEP = 0
	ZERO = 1
	REPLACE = 3
	INCR_CLAMP = 5
	DECR_CLAMP
	INVERT
end

enum Status
	ERR_FAIL = -1
	ERR_NONE
end

enum Flags
	A = BASE_FLAG
	B = BASE_FLAG + 1
end
COMBINED = Flags.A | Flags.B
ALIAS_VAL = Op.REPLACE + 10

// hydro: enum TypedEnum: u32
TypedEnum__A = 29
// hydro: end

enum PlainEnum
	X
	Y
	Z
end

if_arch x86
	enum Native
		X86_ONLY = 86
	end
else
	enum Native
		ARM_ONLY = 64
	end
end

enum AfterBranch // inline header comment
	READY = 17 /* block comment */
end // inline end comment

enum Empty
end

enum HiBits
	BIT63 = 1 << 63
	MAX64 = 0xffffffffffffffff
	WRAP0
end
HI_SHIFT = HiBits.BIT63 >> 63
assert HI_SHIFT == 1
assert HiBits.COUNT == 3
assert Empty.COUNT == 0
assert Op.COUNT == 6
assert Op.DECR_CLAMP == 6
assert Op.INVERT == 7
assert Status.ERR_FAIL == -1
assert Status.ERR_NONE == 0
assert COMBINED == 3
assert ALIAS_VAL == 13
EOF

cat > "$TMP/wrapper.asm" << 'EOF'
import "enums.asm" as inner
alias Op = inner.Op
EOF

echo "=== 1. Native Sapphire enum imports, expressions and aliases ==="
cat > "$TMP/app.hydro" << 'EOF'
import "enums.asm" as m
import "wrapper.asm" as wrap

const REPLACE_VALUE: u32 = m.Op.REPLACE
const assert(m.Op.COUNT == 6)
const assert(sizeof([m.Op.COUNT]u32) == 24)
const assert(m.Status.COUNT == 2)
const assert(m.PlainEnum.COUNT == 3)
const assert(m.COMBINED == 3)
const assert(m.ALIAS_VAL == 13)
const assert(m.Empty.COUNT == 0)
const assert(m.HiBits.COUNT == 3)
const assert(m.HI_SHIFT == 1)
const assert(m.HiBits.WRAP0 == 0)
const assert(wrap.Op.COUNT == 6)

struct Values
	small: u8
	word_value: u32
	wide: u64
	status: i32
end

region text
	export function run_enums(): u64
		local small: u8 = m.Op.REPLACE
		local word_value: u32 = m.Op.REPLACE
		local wide: u64 = m.Op.REPLACE
		local status: i32 = m.Status.ERR_FAIL
		if small ~= 3 or word_value ~= 3 or wide ~= 3 or status ~= -1 then
			return 1
		end
		local values: Values = {
			small = m.Op.DECR_CLAMP,
			word_value = m.Op.INVERT,
			wide = wrap.Op.REPLACE,
			status = m.Status.ERR_FAIL
		}
		if values.small ~= 6 or values.word_value ~= 7 or values.wide ~= 3 or values.status ~= -1 then
			return 2
		end
		if m.Status.ERR_NONE ~= 0 or m.Op.KEEP ~= 0 or m.Op.ZERO ~= 1 then
			return 3
		end
		local slots: [m.Op.COUNT]u32
		slots[m.Op.INCR_CLAMP] = REPLACE_VALUE
		if slots[5] ~= 3 then
			return 4
		end
		match word_value
		when m.Op.KEEP then
			return 5
		when m.Op.REPLACE then
			word_value = m.Flags.A | m.Flags.B
		else
			return 6
		end
		if word_value ~= 3 or (word_value & m.Flags.B) ~= 2 then
			return 7
		end
		local typed: m.TypedEnum = m.TypedEnum.A
		if (typed as u32) ~= 29 or m.PlainEnum.X ~= 0 or m.PlainEnum.Y ~= 1 or m.PlainEnum.Z ~= 2 then
			return 8
		end
		return 42
	end
end
EOF

cat > "$TMP/harness.asm" << 'EOF'
import "std/host_exe.asm" as host
import "app.asm" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		tail_invoke app.run_enums
	end
emit app.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

./hydro compile --target "$TARGET" -I "$TMP" "$TMP/app.hydro" -o "$TMP/app.asm"
"$KY" build --target "$TARGET" -I "$TMP" "$TMP/harness.asm" -o "$TMP/run"
chmod +x "$TMP/run"
set +e
"$TMP/run"
rc=$?
set -e
if [ "$rc" -ne 42 ]; then
    echo "  FAIL: run_enums ($HOST_ARCH) exited with $rc (expected 42)"
    exit 1
fi
echo "  PASS: run_enums ($HOST_ARCH) exited with 42"

check_neg() {
    local target="$1" member="$2" out rc
    cat > "$TMP/missing.hydro" << EOF
import "enums.asm" as mod
function missing(): u32
	return mod.$member
end
EOF
    set +e
    out="$(./hydro check --target "$target" -I "$TMP" "$TMP/missing.hydro" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -eq 0 ] || [ "$rc" -ge 128 ] || [[ $out != *'error:'* ]]; then
        echo "  FAIL: expected a diagnostic for mod.$member ($target, exit=$rc): $out"
        exit 1
    fi
    echo "  PASS: mod.$member rejected ($target, exit=$rc): ${out%%$'\n'*}"
}

echo "=== 2. if_arch selects only the active enum and preserves nesting ==="
check_branch() {
    local target="$1" active="$2" value="$3" inactive="$4"
    cat > "$TMP/branch.hydro" << EOF
import "enums.asm" as mod
const assert(mod.Native.$active == $value)
const assert(mod.Native.COUNT == 1)
const assert(mod.AfterBranch.READY == 17)
EOF
    ./hydro check --target "$target" -I "$TMP" "$TMP/branch.hydro"
    check_neg "$target" "Native.$inactive"
}
check_branch sysv_x64 X86_ONLY 86 ARM_ONLY
check_branch aapcs64 ARM_ONLY 64 X86_ONLY

echo "=== 3. Unknown enum member diagnostic ==="
check_neg "$TARGET" Op.NO_SUCH_MEMBER

echo "=== 4. Bifrost facade enum re-exports ==="
cat > "$TMP/bifrost_facade.hydro" << 'EOF'
import "std/bifrost/bifrost.asm" as bf
const assert(bf.Compare.LESS == 1)
const assert(bf.Compare.GEQUAL == 4)
const assert(bf.StencilOp.KEEP == 0)
const assert(bf.StencilOp.REPLACE == 3)
const assert(bf.StencilOp.DECR_WRAP == 9)
const assert(bf.StencilOp.COUNT == 8)
EOF
./hydro check --target "$TARGET" "$TMP/bifrost_facade.hydro"
echo "  PASS: bifrost facade enums verified"

echo "=== 5. Malformed enum initializer invalidates enum cleanly ==="
cat > "$TMP/bad_enum.asm" << 'EOF'
enum Broken
	OK_FIRST = 1
	BAD_INIT = NO_SUCH_SYM_XYZ
	SHOULD_NOT_DRIFT
end
enum Healthy
	GOOD = 9
end
EOF
cat > "$TMP/use_healthy.hydro" << 'EOF'
import "bad_enum.asm" as b
const assert(b.Healthy.GOOD == 9)
const assert(b.Healthy.COUNT == 1)
EOF
./hydro check --target "$TARGET" -I "$TMP" "$TMP/use_healthy.hydro"
cat > "$TMP/use_broken.hydro" << 'EOF'
import "bad_enum.asm" as b
function f(): u32
	return b.Broken.SHOULD_NOT_DRIFT
end
EOF
set +e
out="$(./hydro check --target "$TARGET" -I "$TMP" "$TMP/use_broken.hydro" 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 0 ] || [ "$rc" -ge 128 ] || [[ $out != *'error:'* ]]; then
    echo "  FAIL: expected Broken enum to be unlinked after failed initializer (exit=$rc): $out"
    exit 1
fi
echo "  PASS: malformed enum unlinked cleanly without corrupting subsequent enums"
