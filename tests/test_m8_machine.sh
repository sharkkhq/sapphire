#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
if [[ "$SAP" != /* ]]; then SAP="$ROOT/$SAP"; fi
TMP="$ROOT/.m8-machine-test-$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/ops.hydro" <<'EOF'
module_version 1, 0, 0
struct Box
	value: f64
end
const assert(sizeof(Box) == 8)
const assert(offsetof(Box, value) == 0)
region text
	function clobber(x: u64): u64
		return x * 3 + 1
	end
	noinline function pair(): (u64, u64)
		return 99, 7
	end
	noinline function consume(x: u64): u64
		return x + 1
	end
	function later(p: *u64, value: u64)
		local retained = consume(value)
		defer p.* = retained
		p.* = consume(42)
	end
	function invoke_after_call(callback: function(u64): u64): u64
		local saved = callback
		local n = consume(1)
		return saved(n)
	end
	noinline function large(): u64
		local window: [32768]u8
		window[32767] = 5
		return consume(window[32767] as u64)
	end
	export function compound(a: f64, b: f64): f64
		local x: f64 = a
		x += b
		x -= b
		x *= b
		x /= b
		return x
	end
	export function memory(a: f64, b: f64): f64
		local box: Box
		box.value = a
		box.value += b
		box.value -= b
		box.value *= b
		box.value /= b
		return box.value
	end
	export function live_pointer(p: *u64): u64
		local result: u64 = clobber(p[0])
		result += clobber(p[1])
		return result + p[2]
	end
	export function signed_ops(x: i64): i64
		local v: i64 = x
		v /= 2
		v >>= 1
		return v
	end
	export function byte_ops(): u32
		local data: u8x16 = u8x16(0x80)
		local indices: u8x16 = u8x16(0)
		local shuffled: u8x16 = shuffle(data, indices)
		return movemask(shuffled)
	end
	export function main(): i64
		const assert(1 + 2 == 3)
		if compound(9.0, 2.0) ~= 9.0 then return 1 end
		if memory(9.0, 2.0) ~= 9.0 then return 2 end
		if signed_ops(-16) ~= -4 then return 4 end
		if byte_ops() ~= 65535 then return 5 end
		local data: [3]u64
		data[0] = 2
		data[1] = 3
		data[2] = 4
		if live_pointer(&data[0]) ~= 21 then return 3 end
		local unused, second = pair()
		if second ~= 7 then return 6 end
		later(&data[0], 9)
		if data[0] ~= 10 then return 7 end
		if invoke_after_call(consume) ~= 3 then return 8 end
		if large() ~= 6 then return 9 end
		return 0
	end
end
EOF

cat > "$TMP/invalid.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function main(): i64
		const assert(1 == 2)
		return 0
	end
end
EOF

for target in sysv_x64 aapcs64; do
	if [ "$target" = aapcs64 ] && [ "$(uname -m)" != aarch64 ] && ! command -v qemu-aarch64 >/dev/null; then continue; fi
	"$SAP" build --no-cache --no-legacy-hydro-text --target "$target" "$TMP/ops.hydro" -o "$TMP/ops-$target"
	chmod +x "$TMP/ops-$target"
	if [ "$target" = aapcs64 ] && [ "$(uname -m)" != aarch64 ]; then
		qemu-aarch64 "$TMP/ops-$target"
	else
		"$TMP/ops-$target"
	fi
	if "$SAP" build --no-cache --no-legacy-hydro-text --target "$target" "$TMP/invalid.hydro" -o "$TMP/invalid-$target" >"$TMP/invalid.log" 2>&1; then
		echo "FAIL: false const assert accepted ($target)" >&2
		exit 1
	fi
	grep -q 'const assert failed' "$TMP/invalid.log"
done

if command -v qemu-aarch64 >/dev/null 2>&1; then
	"$SAP" build --no-cache --no-legacy-hydro-text --opt max --target aapcs64 "$ROOT/src/sapphire.asm" -o "$TMP/compiler-a64"
	chmod +x "$TMP/compiler-a64"
	qemu-aarch64 "$TMP/compiler-a64" version >/dev/null
	qemu-aarch64 "$TMP/compiler-a64" build --no-cache --no-legacy-hydro-text --target aapcs64 "$TMP/ops.hydro" -o "$TMP/emu-ops"
	chmod +x "$TMP/emu-ops"
	qemu-aarch64 "$TMP/emu-ops"
fi

cat > "$TMP/live.asm" <<'EOF'
contract caller
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract callee
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t1, flags
	stack_net 0
end
align 4
callee:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, tmp @ abi.t1
		tmp = 99
		r0 = a0
		ret
	end
align 4
caller:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, ptr @ abi.t1
		frame save abi.lr, align 16
			ptr = a0
			invoke callee
			r0 = mem64[ptr]
		end
		ret
	end
EOF

if "$SAP" check --target sysv_x64 --contracts --only caller "$TMP/live.asm" >"$TMP/live.log" 2>&1; then
	echo 'FAIL: volatile live pointer accepted across call' >&2
	exit 1
fi
grep -q 'meaningful read of undefined or unspecified register r11' "$TMP/live.log"

echo 'PASS: M8 machine compound FP, const assert, and live-pointer ABI checks'
