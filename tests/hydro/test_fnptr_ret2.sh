#!/usr/bin/env bash
# tests/hydro/test_fnptr_ret2.sh — Regression tests for 2-return typed function pointers
#   1. Cross-module .hydro -> .asm -> .hydro round-trip of `function(*u8, usize): (*u8, usize)`
#   2. Private-type rejection in return slot 2 (`check_type_exported`)
#   3. Span and wide-vector (>8B) rejection in 2-return callback signatures
#   4. Verbatim variant names inside native `enum Name ... end` (no legacy prefix stripping)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HYDRO="${HYDRO:-$ROOT/hydro}"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"

TMP="$(mktemp -d /tmp/opencode/hydro_fnptr_ret2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 2-return callback interop round-trip (.hydro -> .asm -> .hydro) ==="
cat > "$TMP/provider.hydro" <<'EOF'
module_version 1, 0, 0

export type AllocPagesFn = function(*u8, usize): (*u8, usize)

export enum Tag: u32
	Tag__Verbatim = 7
	Normal = 3
end

region text
	export function call_alloc(cb: AllocPagesFn, ctx: *u8, n: usize): (*u8, usize)
		local p, sz = cb(ctx, n)
		return p, sz
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/provider.hydro" -o "$TMP/provider.asm"
grep -q 'function(\*u8, usize): (\*u8, usize)' "$TMP/provider.asm"
grep -q 'outputs   abi.ret0, abi.ret1' "$TMP/provider.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$TMP/provider.asm" >/dev/null

cat > "$TMP/consumer.hydro" <<'EOF'
import "provider.asm" as prov

const assert((prov.Tag.Tag__Verbatim as u32) == 7)
const assert((prov.Tag.Normal as u32) == 3)

region text
	function my_alloc(ctx: *u8, n: usize): (*u8, usize)
		return ctx, n + 16
	end

	export function run(buf: *u8): usize
		local cb: function(*u8, usize): (*u8, usize) = my_alloc
		local p, sz = prov.call_alloc(cb, buf, 26)
		if (p as usize) ~= (buf as usize) then
			return 0
		end
		return sz
	end
end
EOF

out="$("$HYDRO" check "$TMP/consumer.hydro" 2>&1)"
if [ "$out" != "ok" ]; then
	echo "FAIL: consumer.hydro check returned: $out"
	exit 1
fi
"$HYDRO" compile --reproducible "$TMP/consumer.hydro" -o "$TMP/consumer.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$TMP/consumer.asm" >/dev/null
echo "  PASS: 2-return callback round-trip and verbatim native enum variant verified"

echo "=== 2. Private-type rejection in return slot 2 ==="
cat > "$TMP/neg_priv_r2.hydro" <<'EOF'
struct Secret
	x: u64
end

region text
	export function leak(cb: function(u64): (u64, *Secret)): u64
		local a, _ = cb(1)
		return a
	end
end
EOF
if "$HYDRO" check "$TMP/neg_priv_r2.hydro" >/dev/null 2>&1; then
	echo "FAIL: private type in return 2 was not rejected"
	exit 1
fi
echo "  PASS: private type in return 2 rejected"

echo "=== 3. Span and wide-vector (>8B) rejection in 2-return callbacks ==="
cat > "$TMP/neg_vec_r2.hydro" <<'EOF'
region text
	export function bad_vec(cb: function(u64): (u64, f32x4)): u64
		local a, _ = cb(1)
		return a
	end
end
EOF
if "$HYDRO" check "$TMP/neg_vec_r2.hydro" >/dev/null 2>&1; then
	echo "FAIL: f32x4 in 2-return callback was not rejected"
	exit 1
fi

cat > "$TMP/neg_span_r2.hydro" <<'EOF'
region text
	export function bad_span(cb: function(u64): (u64, []u8)): u64
		local a, _ = cb(1)
		return a
	end
end
EOF
if "$HYDRO" check "$TMP/neg_span_r2.hydro" >/dev/null 2>&1; then
	echo "FAIL: []u8 span in 2-return callback was not rejected"
	exit 1
fi
echo "  PASS: wide-vector and span 2-return callbacks rejected"

echo "ALL TESTS PASSED: tests/hydro/test_fnptr_ret2.sh"
