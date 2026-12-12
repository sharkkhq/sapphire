#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
SEED="${SEED:-./bootstrap/sapphire}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_port6abi.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. 6-ABI Portable do ... end (contracts + --pin-safe + seed parity) ==="
cat > "$TMP/port6.asm" <<'EOF'
// 6-ABI portable fixture: arg0..arg3, ret0..ret1, s0..s4, t0..t1, frame, invoke, if_arch/if_abi

contract leaf_pair
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract caller_work
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract native_arm_test
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 0
	stack_net 0
end

leaf_pair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0 = a0
		t0 += a1
		t1 = a2
		t1 += a3
		r0 = t0
		r1 = t1
		ret
	end

caller_work:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slot: u64), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			sv3 = a3
			sv4 = 7
			mem64[stack + frame.slot] = sv4
			invoke leaf_pair
			t0 = mem64[stack + frame.slot]
			r0 += t0
			r1 += sv0
			t1 = sv1
			t1 += sv2
			t1 += sv3
			r0 += t1
		end
		ret
	end

native_arm_test:
	do
		let x @ abi.arg0, r @ abi.ret0, t @ abi.t0
		t = x
		if_arch x86
			bswap @t:32
		elseif_arch aarch64
			rev @t:32, @t:32
		end
		r = t
		ret
	end
EOF

# 6-ABI contract + pin-safe check with self-hosted compiler
"$SAPPHIRE" check --target "$ALL6" --contracts --pin-safe "$TMP/port6.asm" > "$TMP/chk_self.out"
grep -q "0 violated, 0 unproven, 0 findings" "$TMP/chk_self.out"
echo "  PASS: $SAPPHIRE check --target $ALL6 --contracts --pin-safe -> 0 violated, 0 unproven, 0 findings"

# 6-ABI contract check with Stage-0 C17 seed
"$SEED" check --target "$ALL6" --contracts "$TMP/port6.asm" > "$TMP/chk_seed.out"
grep -q "0 violated, 0 unproven" "$TMP/chk_seed.out"
echo "  PASS: $SEED check --target $ALL6 --contracts -> 0 violated, 0 unproven"

# Byte-identical parity between self-hosted and C17 seed across all 6 ABIs
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/port6.asm" -o "$TMP/self_${abi}.bin"
	"$SEED" build --target "$abi" "$TMP/port6.asm" -o "$TMP/seed_${abi}.bin"
	cmp "$TMP/self_${abi}.bin" "$TMP/seed_${abi}.bin"
done
cmp "$TMP/self_sysv_x64.bin" "$TMP/self_darwin_x64.bin"
cmp "$TMP/self_aapcs64.bin" "$TMP/self_win64_a64.bin"
echo "  PASS: byte-identical parity between self-hosted & C17 seed on all 6 ABIs (sysv_x64==darwin_x64, aapcs64==win64_a64)"

echo "=== 2. Win64 x64 Automatic 32-Byte Shadow Space (invoke & invoke_ind) ==="
cat > "$TMP/w64_shadow.asm" <<'EOF'
callee:
	do
		let r0 @ abi.ret0
		r0 = 42
		ret
	end

call_direct:
	do
		frame save abi.lr, align 16
			invoke callee
		end
		ret
	end

call_with_local:
	do
		let t0 @ abi.t0
		frame save abi.lr, locals(tmp: u64), align 16
			t0 = 99
			mem64[stack + frame.tmp] = t0
			invoke callee
		end
		ret
	end

call_indirect:
	do
		let fn @ abi.arg0
		frame save abi.lr, align 16
			invoke_ind @fn
		end
		ret
	end

leaf_no_shadow:
	do
		let t0 @ abi.t0
		frame save abi.s0, locals(tmp: u64), align 16
			t0 = 1
			mem64[stack + frame.tmp] = t0
		end
		ret
	end

explicit_outargs_48:
	do
		frame save abi.lr, outargs 48, align 16
			invoke callee
		end
		ret
	end
EOF

"$SAPPHIRE" build --target win64_x64 "$TMP/w64_shadow.asm" -o "$TMP/w64_self.bin"
"$SEED" build --target win64_x64 "$TMP/w64_shadow.asm" -o "$TMP/w64_seed.bin"
cmp "$TMP/w64_self.bin" "$TMP/w64_seed.bin"

"$SAPPHIRE" disasm --target win64_x64 "$TMP/w64_self.bin" > "$TMP/w64.dis"
# call_direct & call_indirect: 32B shadow + 8B align = 40 (0x28)
grep -q "sub rsp, 0x28" "$TMP/w64.dis"
# call_with_local: 32B shadow + 8B local -> [rsp + 0x20] for frame.tmp
grep -q "\[rsp + 0x20\]" "$TMP/w64.dis"
# call_indirect: call rcx (abi.arg0 on win64_x64)
grep -q "call rcx" "$TMP/w64.dis"
# explicit_outargs_48: 48B outargs + 8B align = 56 (0x38)
grep -q "sub rsp, 0x38" "$TMP/w64.dis"
# leaf_no_shadow: 1 push (8B) + 8B local = 16B aligned -> sub rsp, 0x10 (NOT 0x30!)
grep -q "sub rsp, 0x10" "$TMP/w64.dis"
echo "  PASS: win64_x64 auto-reserves 32B shadow space for invoke/invoke_ind, shifts locals above [rsp+0x20], preserves explicit outargs, and avoids waste on leaf frames"

# Verify invoke_ind also works across all 6 ABIs
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/w64_shadow.asm" -o "$TMP/sh_${abi}.bin"
	"$SEED" build --target "$abi" "$TMP/w64_shadow.asm" -o "$TMP/sh_seed_${abi}.bin"
	cmp "$TMP/sh_${abi}.bin" "$TMP/sh_seed_${abi}.bin"
done
echo "  PASS: invoke + invoke_ind frame parity verified across all 6 ABIs"

echo "=== 3. Negative Diagnostics on win64_x64 (abi.arg4/arg5, pin collision, if_abi exhaustiveness) ==="
cat > "$TMP/neg_arg4.asm" <<'EOF'
f:
	do
		let a4 @ abi.arg4
		ret
	end
EOF
for bin in "$SAPPHIRE" "$SEED"; do
	if "$bin" build --target win64_x64 "$TMP/neg_arg4.asm" -o "$TMP/bad.bin" 2>"$TMP/err.txt"; then
		echo "FAIL: expected abi.arg4 to be rejected on win64_x64 ($bin)"
		exit 1
	fi
	grep -q "unavailable or unsupported ABI role" "$TMP/err.txt"
done
echo "  PASS: abi.arg4 cleanly rejected on win64_x64 (both self-hosted & seed)"

cat > "$TMP/neg_pin_w64.asm" <<'EOF'
pin rt @ sysv_x64:r15, win64_x64:rbx, aapcs64:x28, win64_a64:x28, darwin_a64:x28, darwin_x64:r15
f:
	do
		let sv0 @ abi.s0
		ret
	end
EOF
for bin in "$SAPPHIRE" "$SEED"; do
	if "$bin" build --target win64_x64 "$TMP/neg_pin_w64.asm" -o "$TMP/bad.bin" 2>"$TMP/err.txt"; then
		echo "FAIL: expected pin collision with abi.s0 (rbx) on win64_x64 ($bin)"
		exit 1
	fi
	grep -q "reserved by pin 'rt'" "$TMP/err.txt"
done
echo "  PASS: pin collision check enforced on win64_x64 (both self-hosted & seed)"

cat > "$TMP/neg_nonex_w64.asm" <<'EOF'
f:
	do
		let x @ abi.arg0
		if_abi win64_x64
			nop
		end
		ret
	end
EOF
for bin in "$SAPPHIRE" "$SEED"; do
	if "$bin" build --target win64_x64 "$TMP/neg_nonex_w64.asm" -o "$TMP/bad.bin" 2>"$TMP/err.txt"; then
		echo "FAIL: expected non-exhaustive if_abi on win64_x64 ($bin)"
		exit 1
	fi
	grep -q "non-exhaustive native arm" "$TMP/err.txt"
done
echo "  PASS: if_abi exhaustiveness enforced on win64_x64 (both self-hosted & seed)"

echo "=== 4. Issue #122: Dynamic Statement-Table Growth (>45,000 statements) ==="
python3 - "$TMP/stress_45k.asm" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    f.write("entry:\n")
    for _ in range(45000):
        f.write("\tnop\n")
    f.write("\tret\n")
PY

"$SAPPHIRE" build --target sysv_x64 "$TMP/stress_45k.asm" -o "$TMP/stress_self.bin"
"$SEED" build --target sysv_x64 "$TMP/stress_45k.asm" -o "$TMP/stress_seed.bin"
cmp "$TMP/stress_self.bin" "$TMP/stress_seed.bin"
SZ="$(wc -c < "$TMP/stress_self.bin")"
if [ "$SZ" -ne 45001 ]; then
	echo "FAIL: expected 45001 bytes for 45000 nops + ret, got $SZ"
	exit 1
fi
echo "  PASS: 45,001-statement flat assembly built cleanly & byte-identical to seed ($SZ bytes)"

echo "PASS: all 6-ABI portable do & dynamic statement-table tests succeeded!"
