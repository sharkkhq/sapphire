#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/hydro_ambiguous_296.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/good.hydro" <<'EOF'
region text
export function checked(a: bool, b: bool, x: u64, c: u64): bool
	if (not a) == b then return true end
	if (x & c) ~= 0 then return true end
	if x == (1 | 2 | 4) then return true end
	if (x ^ c) ~= 0 then return true end
	if (x << 1) == c then return true end
	if c == (x >> 1) then return true end
	return false
end
end
EOF
"$HYDRO" check "$TMP/good.hydro"
"$HYDRO" compile "$TMP/good.hydro" -o "$TMP/good.asm" --reproducible

cat > "$TMP/ffi.hydro" <<'EOF'
import "std/math/ops.hydro" as math
import "std/enc/varint.hydro" as varint
region text
export function checked_api(x: u64, f: f32): bool
	local _, exact = math.u64_to_f32_checked(x)
	local _, integral = math.f32_to_i64_checked(f)
	local payload, prefix = varint.uleb128_prefixed_read(nil, 0)
	return exact and integral and payload == 0 and prefix == 0
end
end
EOF
"$HYDRO" check "$TMP/ffi.hydro"
"$ROOT/sapphire" check --profile strict --target sysv_x64,aapcs64 "$TMP/good.asm"

for op in '&' '|' '^' '<<' '>>'; do
	for cmp in '==' '~=' '<' '<=' '>' '>='; do
		for side in left right; do
			if [ "$side" = left ]; then spec="x $op c $cmp 0"; else spec="0 $cmp x $op c"; fi
			cat > "$TMP/bad.hydro" <<EOF
region text
export function bad(a: bool, b: bool, x: u64, c: u64): bool
	return $spec
end
end
EOF
			if "$HYDRO" check "$TMP/bad.hydro" >"$TMP/out" 2>&1; then
				echo "unexpected success: $spec" >&2
				exit 1
			fi
			grep -q 'ambiguous operator mix; parenthesize the intended subexpression' "$TMP/out"
		done
	done
done

for spec in 'not a == b' 'x & c ~= 0' 'x == 1 | 2 | 4'; do
	cat > "$TMP/bad.hydro" <<EOF
region text
export function bad(a: bool, b: bool, x: u64, c: u64): bool
	return $spec
end
end
EOF
	if "$HYDRO" check "$TMP/bad.hydro" >"$TMP/out" 2>&1; then
		echo "unexpected success: $spec" >&2
		exit 1
	fi
	grep -q 'ambiguous operator mix; parenthesize the intended subexpression' "$TMP/out"
done
echo "Hydro ambiguous-operator semantics passed"
