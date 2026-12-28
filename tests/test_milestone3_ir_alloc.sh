#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAP="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_m3_ir_alloc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Milestone 3: Typed IR, Allocation, Machine Rewrites & Cost Reconciliation ==="

# ---------------------------------------------------------------------------
# 1. Forced register pressure (10+ live values) + impossible stack_max 0 / spills 0
#    Must FAIL check and report live values, spill reason, source op/location,
#    and final spill instruction in both inspect cost (human + JSON) and check.
# ---------------------------------------------------------------------------
cat > "$TMP/pressure.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function heavy_spill(a: u64, b: u64, c: u64, d: u64): u64
		stack_max 0
		spills 0
		calls none
		local v0: u64 = a + 1
		local v1: u64 = b + 2
		local v2: u64 = c + 3
		local v3: u64 = d + 4
		local v4: u64 = v0 ^ v1
		local v5: u64 = v2 ^ v3
		local v6: u64 = v0 + v2
		local v7: u64 = v1 + v3
		local v8: u64 = v4 + v5
		local v9: u64 = v6 + v7
		local v10: u64 = v8 ^ v9
		local v11: u64 = v0 + v1 + v2 + v3 + v4 + v5 + v6 + v7 + v8 + v9 + v10
		return v11
	end
end
EOF

cat > "$TMP/pressure_emit.asm" <<EOF
import "$TMP/pressure.hydro" as pr
emit pr.text
EOF

# Deliberately impossible budget MUST fail check
set +e
chk_out="$("$SAP" check --target sysv_x64 --failures-only --contracts "$TMP/pressure_emit.asm" 2>&1)"
chk_rc=$?
set -e
if [ "$chk_rc" -eq 0 ]; then
	echo "FAIL: impossible stack_max 0 / spills 0 budget unexpectedly passed check" >&2
	exit 1
fi
if ! printf '%s\n' "$chk_out" | grep -q "live=gp:" || ! printf '%s\n' "$chk_out" | grep -q "reason=" || ! printf '%s\n' "$chk_out" | grep -q "insn="; then
	echo "FAIL: check diagnostic missing live/reason/insn detail:" >&2
	printf '%s\n' "$chk_out" >&2
	exit 1
fi

cost_human="$("$SAP" inspect cost heavy_spill --target sysv_x64 "$TMP/pressure_emit.asm")"
if ! printf '%s\n' "$cost_human" | grep -q "cause: live=gp:" || ! printf '%s\n' "$cost_human" | grep -q "reason=" || ! printf '%s\n' "$cost_human" | grep -q "insn="; then
	echo "FAIL: inspect cost human output missing cause explanation:" >&2
	printf '%s\n' "$cost_human" >&2
	exit 1
fi

cost_json="$("$SAP" inspect cost heavy_spill --target sysv_x64 --json "$TMP/pressure_emit.asm")"
python3 - "$cost_json" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
rows = [r for r in data.get("routines", []) if r.get("symbol") == "heavy_spill"]
assert rows, f"heavy_spill missing in inspect cost JSON: {data}"
r = rows[0]
assert r["budget"] == "violated" or r["abi_status"] == "violated", f"expected violation: {r}"
assert r["spills"] > 0 or r["stack_peak"] > 0, f"expected spill/stack > 0: {r}"
assert r["first_spill_insn"], f"expected first_spill_insn: {r}"
for k in ("planned_stack", "planned_spills", "spill_reason", "live_gp", "live_fp", "live_vec", "spill_source", "plan_reconciled"):
    assert k in r, f"missing key {k} in inspect cost JSON: {r}"
PY
echo "  [1/7] forced register pressure + impossible budget diagnostic PASS"

# ---------------------------------------------------------------------------
# 2. Cyclic parallel copies (2-way & 3-way swap) — runtime verified x64 + a64
# ---------------------------------------------------------------------------
cat > "$TMP/cyclic.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function swap2(a: u64, b: u64): (u64, u64)
		calls none
		local x: u64 = a
		local y: u64 = b
		local tmp: u64 = x
		x = y
		y = tmp
		return x, y
	end

	export function rotate3(a: u64, b: u64, c: u64): u64
		calls none
		local x: u64 = a
		local y: u64 = b
		local z: u64 = c
		// 3-way cyclic rotation: (x, y, z) = (y, z, x)
		local t: u64 = x
		x = y
		y = z
		z = t
		return x * 100 + y * 10 + z
	end

	export function swap_ret(a: u64, b: u64): (u64, u64)
		calls none
		return b, a
	end
end
EOF

cat > "$TMP/cyclic_rt.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/cyclic.hydro" as cyc
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			a0 = 11
			a1 = 29
			invoke cyc.swap2
			if r0 ~= 29 then
				r0 = 1
				goto .done
			end
			if r1 ~= 11 then
				r0 = 2
				goto .done
			end
			a0 = 1
			a1 = 2
			a2 = 3
			invoke cyc.rotate3
			if r0 ~= 231 then
				r0 = 3
				goto .done
			end
			// Test 4: AArch64 return-register overlap: returning (b, a) where a=x0, b=x1
			a0 = 42
			a1 = 99
			invoke cyc.swap_ret
			if r0 ~= 99 then
				r0 = 4
				goto .done
			end
			if r1 ~= 42 then
				r0 = 5
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end
emit cyc.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

"$SAP" build --target sysv_x64 --opt safe --no-cache "$TMP/cyclic_rt.asm" -o "$TMP/cyclic_x64"
chmod +x "$TMP/cyclic_x64"
run_x64 "$TMP/cyclic_x64"
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 --opt safe --no-cache "$TMP/cyclic_rt.asm" -o "$TMP/cyclic_a64"
	chmod +x "$TMP/cyclic_a64"
	run_a64 "$TMP/cyclic_a64"
fi
echo "  [2/7 & 4/7] cyclic parallel copies & AArch64 return-register overlap runtime PASS"

# ---------------------------------------------------------------------------
# 3. Win64 stack arguments (5th and 6th GP args on win64_x64)
# ---------------------------------------------------------------------------
cat > "$TMP/win64_args.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function sum6(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64): u64
		calls none
		return a + b * 2 + c * 3 + d * 5 + e * 7 + f * 11
	end
end
EOF

cat > "$TMP/win64_args_emit.asm" <<EOF
import "$TMP/win64_args.hydro" as w6
emit w6.text
EOF

"$SAP" check --target win64_x64 --failures-only --contracts "$TMP/win64_args_emit.asm"
"$SAP" build --target win64_x64 --opt safe --no-cache "$TMP/win64_args_emit.asm" -o "$TMP/win64_args.bin"
w6_dis="$("$SAP" inspect disasm --target win64_x64 "$TMP/win64_args.bin")"
if ! printf '%s\n' "$w6_dis" | grep -qE '\[rsp[[:space:]]*\+'; then
	echo "FAIL: win64_x64 5th/6th stack-arg function disassembly missing [rsp + ...] load:" >&2
	printf '%s\n' "$w6_dis" >&2
	exit 1
fi
echo "  [3/7] win64_x64 5th & 6th stack arguments contract + disasm PASS"

# ---------------------------------------------------------------------------
# 5. Live values across exact asm blocks (asm portable / asm x86 / asm aarch64)
# ---------------------------------------------------------------------------
cat > "$TMP/exact_live.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function across_exact(a: u64, b: u64): u64
		calls none
		local x: u64 = a + 7
		local y: u64 = b * 3
		asm x86 () [=[
			nop
			nop
		]=]
		asm aarch64 () [=[
			nop
			nop
		]=]
		return x + y
	end
end
EOF

cat > "$TMP/exact_live_emit.asm" <<EOF
import "$TMP/exact_live.hydro" as ex
emit ex.text
EOF

for abi in sysv_x64 aapcs64; do
	"$SAP" build --target "$abi" --opt safe --no-cache "$TMP/exact_live_emit.asm" -o "$TMP/exact_${abi}.bin"
	edis="$("$SAP" inspect disasm --target "$abi" "$TMP/exact_${abi}.bin")"
	nop_cnt="$(printf '%s\n' "$edis" | grep -cE '^[0-9a-f]+:[[:space:]]+([0-9a-f]{8}[[:space:]]+)?nop\b' || true)"
	if [ "$nop_cnt" -lt 2 ]; then
		echo "FAIL: exact asm block nops were altered on $abi (found $nop_cnt, expected >= 2):" >&2
		printf '%s\n' "$edis" >&2
		exit 1
	fi
done

cat > "$TMP/exact_rt.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/exact_live.hydro" as ex
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 10
			a1 = 20
			invoke ex.across_exact
			if r0 ~= 77 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end
emit ex.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

"$SAP" build --target sysv_x64 --opt safe --no-cache "$TMP/exact_rt.asm" -o "$TMP/exact_rt_x64"
chmod +x "$TMP/exact_rt_x64"
run_x64 "$TMP/exact_rt_x64"
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 --opt safe --no-cache "$TMP/exact_rt.asm" -o "$TMP/exact_rt_a64"
	chmod +x "$TMP/exact_rt_a64"
	run_a64 "$TMP/exact_rt_a64"
fi
echo "  [5/7] live values across exact asm blocks (disasm + runtime) PASS"

# ---------------------------------------------------------------------------
# 6. Machine-statement rewrite pass-skip vs --force-all-passes parity
#    + 32-bit mov r32, r32 zero-extension preservation at runtime
# ---------------------------------------------------------------------------
cat > "$TMP/mrewrite.asm" <<'EOF'
import "std/host_exe.asm" as host
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)

// Stream with redundant self-move, stack store-then-load, dead consecutive store, and zext32
test_rw:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(slot: u64), align 16
			t0 = a0
			t0 = t0
			mem64[stack + frame.slot] = a1
			mem64[stack + frame.slot] = t0
			t0 = mem64[stack + frame.slot]
			// 32-bit zero-extension MUST be preserved!
			t0:32 = t0:32
			r0 := t0
		end
		ret
	end

// Pure register leaf (no stack mem -> OPTSKIP_MACHINE_REWRITE skipped)
pure_leaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = a0
		r0 = a0
		r0 += 5
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			// Pass 0x1_0000_002a: upper 32 bits must be zeroed by t0:32 = t0:32 -> 0x2a
			movi @a0, 0x10000002a
			a1 = 999
			invoke test_rw
			if r0 ~= 0x2a then
				r0 = 1
				goto .done
			end
			a0 = 7
			invoke pure_leaf
			if r0 ~= 12 then
				r0 = 2
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --opt safe --no-cache "$TMP/mrewrite.asm" -o "$TMP/mrewrite_skip_$target"
	"$SAP" build --target "$target" --opt safe --no-cache --force-all-passes "$TMP/mrewrite.asm" -o "$TMP/mrewrite_force_$target"
	if ! cmp -s "$TMP/mrewrite_skip_$target" "$TMP/mrewrite_force_$target"; then
		echo "FAIL: pass-skip vs --force-all-passes byte mismatch on $target" >&2
		exit 1
	fi
done
chmod +x "$TMP/mrewrite_skip_sysv_x64"
run_x64 "$TMP/mrewrite_skip_sysv_x64"
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	chmod +x "$TMP/mrewrite_skip_aapcs64"
	run_a64 "$TMP/mrewrite_skip_aapcs64"
fi

# Pure register-only file (no stack memory) differential parity check
cat > "$TMP/nostack.asm" <<'EOF'
pure_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a0 = a0
		r0 = a0
		r0 += a1
		ret
	end
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --opt safe --no-cache "$TMP/nostack.asm" -o "$TMP/nostack_skip_$target.bin"
	"$SAP" build --target "$target" --opt safe --no-cache --force-all-passes "$TMP/nostack.asm" -o "$TMP/nostack_force_$target.bin"
	if ! cmp -s "$TMP/nostack_skip_$target.bin" "$TMP/nostack_force_$target.bin"; then
		echo "FAIL: nostack pass-skip vs --force-all-passes byte mismatch on $target" >&2
		exit 1
	fi
done
echo "  [6/7] machine-statement rewrite pass-skip vs --force-all-passes parity + zext32 PASS"

# ---------------------------------------------------------------------------
# 7. Review regression coverage:
#    - Pure .asm routine emits "plan_reconciled":null in inspect cost --json
#    - darwin_a64 & win64_a64 builds of arena.alloc and high-pressure functions
#      NEVER emit x18/w18 in disassembly
#    - -O1 (--opt safe) pass-skip vs --force-all-passes parity on a
#      self-move-only AArch64/x64 function with zero stack memory
# ---------------------------------------------------------------------------
cat > "$TMP/handwritten.asm" <<'EOF'
contract hw_inc
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end

hw_inc:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end
EOF

hw_json="$("$SAP" inspect cost hw_inc --target sysv_x64 --json "$TMP/handwritten.asm")"
python3 - "$hw_json" <<'PY'
import json, sys
raw = sys.argv[1]
assert '"plan_reconciled":null' in raw, f"expected raw JSON plan_reconciled:null, got: {raw}"
data = json.loads(raw)
rows = [r for r in data.get("routines", []) if r.get("symbol") == "hw_inc"]
assert rows, f"hw_inc missing in inspect cost JSON: {data}"
assert rows[0]["plan_reconciled"] is None, f"expected plan_reconciled=None, got: {rows[0]}"
PY

# Exercise the same register pressure without the intentionally impossible budgets from case 1.
sed '/^[[:space:]]*stack_max 0$/d; /^[[:space:]]*spills 0$/d' "$TMP/pressure.hydro" > "$TMP/pressure_unbounded.hydro"
cat > "$TMP/no_x18_emit.asm" <<EOF
import "std/alloc/arena.hydro" as arena
import "$TMP/pressure_unbounded.hydro" as pr
emit arena.text
emit pr.text
EOF

for abi in aapcs64 darwin_a64 win64_a64; do
	"$SAP" build --target "$abi" --opt safe --no-cache "$TMP/no_x18_emit.asm" -o "$TMP/no_x18_${abi}.bin"
	dis_x18="$("$SAP" inspect disasm --target "$abi" "$TMP/no_x18_${abi}.bin")"
	if printf '%s\n' "$dis_x18" | grep -qE '\b[xw]18\b'; then
		echo "FAIL: reserved platform register x18/w18 emitted on $abi:" >&2
		printf '%s\n' "$dis_x18" | grep -E '\b[xw]18\b' >&2
		exit 1
	fi
done

cat > "$TMP/self_move_only.asm" <<'EOF'
self_move_only:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a0 = a0
		a1 = a1
		r0 = a0
		r0 = r0
		ret
	end
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" --opt safe --no-cache "$TMP/self_move_only.asm" -o "$TMP/sm_skip_${target}.bin"
	"$SAP" build --target "$target" --opt safe --no-cache --force-all-passes "$TMP/self_move_only.asm" -o "$TMP/sm_force_${target}.bin"
	if ! cmp -s "$TMP/sm_skip_${target}.bin" "$TMP/sm_force_${target}.bin"; then
		echo "FAIL: self_move_only -O1 pass-skip vs --force-all-passes byte mismatch on $target" >&2
		exit 1
	fi
done
echo "  [7/7] pure .asm plan_reconciled:null + darwin/win64 x18 guard + self-move -O1 parity PASS"

SAPPHIRE="$SAP" bash tests/test_regalloc_pressure.sh

echo "PASS: tests/test_milestone3_ir_alloc.sh (all 7 Milestone 3 IR/allocation/rewrite/cost scenarios)"
