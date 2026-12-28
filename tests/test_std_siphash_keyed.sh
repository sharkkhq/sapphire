#!/usr/bin/env bash
# tests/test_std_siphash_keyed.sh — Dual-Arch Verification Suite for siphash13_keyed
# Verifies 0-byte import, stdlib check across all 6 ABIs, and bit-for-bit differential
# equality between siphash13_keyed(k0, k1, src, len) and siphash13(&[k0, k1], src, len)
# for lengths 0..65, multiple keys, and aligned/unaligned inputs.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_siphash_keyed.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_siphash_keyed.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

TARGETS="sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64"

echo "=== 1. Zero-Byte-on-Import (All 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hash/siphash.hydro" as siphash
EOF
for abi in $TARGETS; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: std/hash/siphash.hydro emits 0 bytes on import across all 6 ABIs."

echo "=== 2. --profile stdlib Check Across All 6 ABIs ==="
check_out=$("$SAPPHIRE" check --profile stdlib --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 std/hash/siphash.hydro 2>&1)
printf '%s\n' "$check_out"
if printf '%s\n' "$check_out" | grep -qE 'VIOLATED|UNPROVEN|error:'; then
	echo "FAIL: check reported violations or errors"
	exit 1
fi
clean=$(printf '%s\n' "$check_out" | grep -c '5 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$clean" -ne 6 ]; then
	echo "FAIL: expected 6 clean target summaries (got $clean)"
	exit 1
fi
leaf_zero=$(printf '%s\n' "$check_out" | grep -c 'siphash\.siphash13_keyed .*stack peak=0, net=0' || true)
if [ "$leaf_zero" -ne 6 ]; then
	echo "FAIL: expected siphash13_keyed stack peak=0, net=0 on all 6 targets (got $leaf_zero)"
	exit 1
fi
echo "PASS: 0 findings across all 6 ABIs and siphash13_keyed proves stack peak=0, net=0 on all 6."

echo "=== 3. Dual-Arch Differential Runtime (sysv_x64 native + aapcs64 QEMU) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys

out = []
keys = [
	(0x0000000000000000, 0x0000000000000000),
	(0x0123456789abcdef, 0xfedcba9876543210),
	(0xffffffffffffffff, 0xffffffffffffffff),
	(0x0706050403020100, 0x0f0e0d0c0b0a0908),
]
out.append("align 16")
out.append("keys:")
for k0, k1 in keys:
	out.append(f"\tqword 0x{k0:016x}")
	out.append(f"\tqword 0x{k1:016x}")

out.append("align 16")
out.append("seq_buf:")
seq = bytes(((i * 73 + 19) & 0xff) for i in range(80))
for i in range(0, len(seq), 16):
	out.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in seq[i:i + 16]))

with open(sys.argv[1], "w") as f:
	f.write("\n".join(out) + "\n")
PYEOF

cat > "$TMP/keyed_rt.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/hash/siphash.hydro" as siphash

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3
		let kp @ abi.s4

		frame locals(key16: u64[2], ref: u64), align 16
			addr.near @p0, keys
			p3 = 4
			while p3 ~= 0 do
				addr_stack @kp, frame.key16
				t0 = mem64[p0]
				t1 = mem64[p0 + 8]
				mem64[kp] = t0
				mem64[kp + 8] = t1
				p2 = 0
				while p2 <=u 3 do
					p1 = 0
					while p1 <=u 65 do
						addr_stack @a0, frame.key16
						addr.near @a1, seq_buf
						a1 += p2
						a2 = p1
						invoke siphash.siphash13
						mem64[stack + frame.ref] = rv

						addr_stack @t0, frame.key16
						a0 = mem64[t0]
						a1 = mem64[t0 + 8]
						addr.near @a2, seq_buf
						a2 += p2
						a3 = p1
						invoke siphash.siphash13_keyed
						t0 = mem64[stack + frame.ref]
						if rv ~= t0 then
							a0 = 10
							invoke _exit_code
						end
						p1 += 1
					end
					if p2 == 0 then
						p2 = 3
					else
						p2 = 4
					end
				end
				p0 += 16
				p3 -= 1
			end
			a0 = 0
			invoke _exit_code
		end
	end

EOF
cat "$TMP/vectors.inc" >> "$TMP/keyed_rt.asm"
cat >> "$TMP/keyed_rt.asm" <<'EOF'

emit siphash.text

_text_end:
align 4096
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/keyed_rt.asm" -o "$TMP/keyed_x64"
chmod +x "$TMP/keyed_x64"
run_x64 "$TMP/keyed_x64"
echo "PASS: sysv_x64 runtime differential (4 keys x lengths 0..65 x offsets 0,3)."

"$SAPPHIRE" build --target aapcs64 "$TMP/keyed_rt.asm" -o "$TMP/keyed_a64"
chmod +x "$TMP/keyed_a64"
run_a64 "$TMP/keyed_a64"
echo "PASS: aapcs64 runtime differential (4 keys x lengths 0..65 x offsets 0,3)."

echo "ALL TESTS PASSED: tests/test_std_siphash_keyed.sh"
