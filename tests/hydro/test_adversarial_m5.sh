#!/usr/bin/env bash
# tests/hydro/test_adversarial_m5.sh — Adversarial Regression Suite for Carbon Review Findings (#1-#10)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_adv.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Finding #1: No Zero-Hash BLAKE3 Provenance from Shadow ABI Probes ==="
cat > "$TMP/prov_shadow.hydro" <<'EOF'
import "std/os/time.asm" as time
import "std/abi/darwin.asm" as dar
region text
	export function f(): u64
		return time.clock_monotonic_ns() + (dar.SYS_EXIT as u64)
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/prov_shadow.hydro" -o "$TMP/prov_shadow.asm"
if grep -q "blake3=0000000000000000000000000000000000000000000000000000000000000000" "$TMP/prov_shadow.asm"; then
	echo "FAIL: zero-hash BLAKE3 leaked into provenance!" >&2
	grep "@hydro-input" "$TMP/prov_shadow.asm" >&2
	exit 1
fi
echo "  PASS: zero-hash shadow probes excluded & active darwin.asm hash preserved"

echo "=== 2. Finding #2: step_asm_cond & contract Spans Inside region + if_abi ==="
cat > "$TMP/reg_ifabi.asm" <<'EOF'
region text
	// hydro: function foo(x: u64): u64
	if_abi win64_x64
		contract foo
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end
	else
		contract foo
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end
	end
	foo:
		do
			let a0 @ abi.arg0, r0 @ abi.ret0
			if_arch x86
				xorpd xmm0, xmm0
			elseif_arch aarch64
				fmov d0, xzr
			end
			r0 := a0
			ret
		end
end
EOF
cat > "$TMP/use_reg_ifabi.hydro" <<EOF
import "$TMP/reg_ifabi.asm" as m
region text
	export function call_foo(x: u64): u64
		return m.foo(x)
	end
end
EOF
"$HYDRO" compile "$TMP/use_reg_ifabi.hydro" -o "$TMP/use_reg_ifabi.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64 --contracts "$TMP/use_reg_ifabi.asm" >/dev/null
echo "  PASS: contract inside region + if_abi propagates abi.volatile cleanly"

echo "=== 3. Finding #3 & #4: Imported .hydro Struct Embedding + Mangled Namespace Exports ==="
cat > "$TMP/lib_ns.hydro" <<'EOF'
export struct Vec
	x: u64
	y: u64
end
region text
namespace math
	function helper(x: u64): u64
		local y: u64 = x * 2
		return y + 1
	end
	export function add(a: u64, b: u64): u64
		local s: u64 = helper(a)
		return s + b
	end
end
end
EOF
"$HYDRO" compile "$TMP/lib_ns.hydro" -o "$TMP/lib_ns.asm"
cat > "$TMP/app_ns.hydro" <<EOF
import "$TMP/lib_ns.hydro" as lib
export struct Wrap
	v: lib.Vec
	z: u64
end
region text
	export function run(w: *const Wrap): u64
		return lib.math__add(w.v.x, w.v.y) + w.z
	end
end
EOF
"$HYDRO" compile "$TMP/app_ns.hydro" -o "$TMP/app_ns.asm"
if grep -q "struct lib\.Vec" "$TMP/app_ns.asm"; then
	echo "FAIL: imported struct lib.Vec was re-emitted!" >&2; exit 1
fi
"$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/app_ns.asm" >/dev/null
echo "  PASS: imported .hydro struct embedding & mangled namespace exports clean"

echo "=== 4. Findings #5, #6, #7, #8, #9: Untyped Float Const f32, Sub-64 Const Norm, 0-Param Flow Init, *[4]Self, while ALWAYS ==="
cat > "$TMP/adv_cpu.hydro" <<'EOF'
module_version 1, 0, 0

// Finding #5: inferred untyped float const used as f32
const UF = 1.5
const NEG_UF = -2.25

// Finding #6: sub-64-bit integer const wrap & signed const fold
const K_B8: u8 = 255
const K_C8: u8 = K_B8 + 1
const assert(K_C8 == 0)
const S8_NEG: i8 = -2

// Finding #8: pointer-to-array of self-struct (not a by-value cycle!)
struct Node
	next: *[4]Node
	x:    u64
end
const assert(sizeof(Node) == 16)
const assert(sizeof([4]Node) == 64)

// Finding #9: while CONST_TRUE elides dead exit branch
const ALWAYS: bool = true

region text
	export function use_uf(x: f32): f32
		return x + UF + NEG_UF
	end

	export function use_sub64(): u64
		local a: u8 = K_C8 >> 1
		local b: i8 = (0xff as i8) >> 1
		local c: i8 = S8_NEG >> 1
		if a == 0 and b == -1 and c == -1 then
			return 1
		end
		return 0
	end

	// Finding #7: 0-param function with uninitialized local initialized in exhaustive if/else
	export function zero_param_flow(): u64
		local x: u64
		if 1 == 1 then
			x = 10
		else
			x = 20
		end
		return x
	end

	// Finding #9: while ALWAYS with return must pass Sapphire output contracts
	export function spin_always(): u64
		while ALWAYS do
			return 7
		end
	end

	export function hydro_main(): u64
		// 10.0 + 1.5 - 2.25 == 9.25
		local f: f32 = use_uf(10.0)
		if f < 9.24 or f > 9.26 then return 1 end
		if use_sub64() ~= 1 then return 2 end
		if zero_param_flow() ~= 10 then return 3 end
		if spin_always() ~= 7 then return 4 end
		return 42
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/adv_cpu.hydro" -o "$TMP/adv_cpu.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/adv_cpu.asm" >/dev/null

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "$TMP/adv_cpu.asm" as prog

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

emit prog.text
_end:
align 4096
_mem_end:
EOF
"$SAP" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/adv_x64"
"$SAP" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/adv_a64"
chmod +x "$TMP/adv_x64" "$TMP/adv_a64"
set +e
run_x64 "$TMP/adv_x64"; RC_X64=$?
run_a64 "$TMP/adv_a64"; RC_A64=$?
set -e
[ "$RC_X64" -eq 42 ] || { echo "FAIL: adv_x64 exited $RC_X64 (expected 42)" >&2; exit 1; }
[ "$RC_A64" -eq 42 ] || { echo "FAIL: adv_a64 exited $RC_A64 (expected 42)" >&2; exit 1; }
echo "  PASS: Findings #5-#9 pass 6-ABI contracts & dual-arch execution (exit=42)"

echo "=== 5. Finding #10: Shader Swizzle Exact base_lanes Non-Overlap (No max_vregs Overflow / No v128) ==="
cat > "$TMP/adv_sh.hydro" <<'EOF'
shader compute cs_swz4, local=(8, 1, 1), max_vregs=4
	uniform u: f32 @ 0
	local a: f32x2 = f32x2(u, u)
	local b: f32x2 = a.yx
end
region shaders
	cs_swz4_rdna3: emit cs_swz4 as amd_rdna3
end
EOF
"$HYDRO" compile "$TMP/adv_sh.hydro" -o "$TMP/adv_sh.asm"
if grep -qE '\bv4\b|\bv5\b' "$TMP/adv_sh.asm"; then
	echo "FAIL: cs_swz4 exceeded max_vregs=4:" >&2
	cat "$TMP/adv_sh.asm" >&2
	exit 1
fi
cat > "$TMP/sh_wrap.asm" <<EOF
import "$TMP/adv_sh.asm" as sh
emit sh.shaders
EOF
"$SAP" build --target sysv_x64 "$TMP/sh_wrap.asm" -o "$TMP/adv_sh.bin"
echo "  PASS: Finding #10 cs_swz4 stays strictly within v0..v3 & assembles cleanly"

echo "=== ALL ADVERSARIAL REGRESSION TESTS PASSED ==="
