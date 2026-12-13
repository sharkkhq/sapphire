#!/usr/bin/env bash
# Regression suite for Milestone 2: x86-64/x87/SIMD/disasm and AArch64/NEON/disasm correctness fixes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SH="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_audit_m2.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

hex_of() { od -An -tx1 -v "$1" | tr -d ' \n'; }

expect_fail() {
	local target="$1" desc="$2" code="$3"
	printf '%s\n' "$code" > "$TMP/neg.asm"
	set +e
	"$SH" build --target "$target" "$TMP/neg.asm" -o "$TMP/neg.bin" 2>"$TMP/neg.err"
	local rc=$?
	set -e
	if [ "$rc" -ne 1 ]; then
		echo "FAIL [$desc]: expected rc=1, got rc=$rc" >&2
		cat "$TMP/neg.err" >&2
		exit 1
	fi
}

echo "=== M2.1: x87 waiting stores emit 0x9B before REX/SEG/67 ==="
cat > "$TMP/x87.asm" <<'EOF'
fstcw word [r8]
fstsw word [r9 + 8]
fstcw word [fs:rax]
fstcw word [eax]
EOF
"$SH" build --target x86 "$TMP/x87.asm" -o "$TMP/x87.bin"
got="$(hex_of "$TMP/x87.bin")"
exp="9b41d9389b41dd79089b64d9389b67d938"
[ "$got" = "$exp" ] || { echo "FAIL x87: got $got, expected $exp" >&2; exit 1; }
echo "  PASS: x87 waiting stores ($got)"

echo "=== M2.2: x86-64 range checks, XI_REP validation, 15B max len, i128 checks ==="
expect_fail x86 "jmp rel32 ovf" "org 0"$'\n'"jmp 0x200000000"
expect_fail x86 "call rel32 ovf" "org 0"$'\n'"call 0x200000000"
expect_fail x86 "je rel32 ovf" "org 0"$'\n'"je 0x200000000"
expect_fail x86 "lea rip ovf" "org 0"$'\n'"lea rax, [rel 0x200000000]"
expect_fail x86 "bits16 jmp ovf" "bits 16"$'\n'"org 0"$'\n'"jmp near 0x20000"
expect_fail x86 "rep jmp" "rep jmp lbl"$'\n'"lbl: nop"
expect_fail x86 "rep add" "rep add rax, rbx"
expect_fail x86 "mov 1<<64" "mov rax, 1 << 64"
expect_fail x86 "movabs (1<<64)+5" "movabs rax, (1 << 64) + 5"
expect_fail x86 "pshufd imm8 ovf" "pshufd xmm0, xmm1, (1 << 64) + 1"
expect_fail x86 "a32 movabs ovf" "a32 movabs rax, [0x100000000]"
echo "  PASS: all 12 x86-64 negative cases rejected cleanly"

echo "=== M2.3: x86-64 disasm EVEX reg-reg stores, 15B max len, signed imm32 round-trip ==="
python3 - "$TMP" <<'PY'
import sys
from pathlib import Path
tmp = Path(sys.argv[1])
(tmp / "evex.bin").write_bytes(bytes.fromhex("62f17c4811c862f17c4829c862f1fe487fc8"))
(tmp / "long17.bin").write_bytes(b"\x66" * 16 + b"\x90")
(tmp / "signed_imm.bin").write_bytes(bytes.fromhex("48a90000008048f7c30000008068000000806663c3"))
PY
ev_out=$("$SH" disasm --target x86 --bits 64 "$TMP/evex.bin")
echo "$ev_out" | grep -q "vmovups zmm0, zmm1"
echo "$ev_out" | grep -q "vmovaps zmm0, zmm1"
echo "$ev_out" | grep -q "vmovdqu64 zmm0, zmm1"

l17_out=$("$SH" disasm --target x86 --bits 64 "$TMP/long17.bin")
echo "$l17_out" | grep -q "byte 0x66"

si_out=$("$SH" disasm --target x86 --bits 64 "$TMP/signed_imm.bin")
echo "$si_out" | sed 's/^[^:]*:[[:space:]]*//' > "$TMP/si_rt.asm"
"$SH" build --target x86 "$TMP/si_rt.asm" -o "$TMP/si_rt.bin"
cmp "$TMP/signed_imm.bin" "$TMP/si_rt.bin"
echo "  PASS: EVEX stores, 15B max disasm, and signed imm32/movsxd round-trip"

echo "=== M2.4: AArch64 negative checks (no SIGSEGV, no silent drops, no opcode mutation) ==="
expect_fail aarch64 "ldr post-reg x2" "ldr x0, [x1], x2"
expect_fail aarch64 "ldr post-reg x0" "ldr x0, [x1], x0"
expect_fail aarch64 "ldp post-reg x3" "ldp x0, x1, [x2], x3"
expect_fail aarch64 "ldp post-reg x0" "ldp x0, x1, [x2], x0"
expect_fail aarch64 "ccmp reg op2" "ccmp x0, x1, x2, eq"
expect_fail aarch64 "ins .4b" "ins v0.4b[3], w1"
expect_fail aarch64 "umov .4b" "umov w0, v1.4b[3]"
expect_fail aarch64 "smov .4b" "smov x0, v1.4b[3]"
expect_fail aarch64 "cset x1" "cset x0, x1"
expect_fail aarch64 "csel #0" "csel x0, x1, x2, #0"
expect_fail aarch64 "ldr lsl" "ldr lsl, [x1]"
expect_fail aarch64 "stp lsl" "stp lsl, lsl, [x1]"
expect_fail aarch64 "ldr 1<<64" "ldr x0, [x1, #(1 << 64)]"
expect_fail aarch64 "movz 1<<64" "movz x0, #(1 << 64)"
expect_fail aarch64 "shl 1<<64" "shl v0.4s, v1.4s, #(1 << 64)"
expect_fail aarch64 "fmov illegal lsl" "fmov v0.4s, #1, lsl #8"
expect_fail aarch64 "fp ldr bare lsl" "ldr d0, [x1, x2, lsl]"
expect_fail aarch64 "fp ldnp Rt==Rt2" "ldnp d0, d0, [x2]"
echo "  PASS: all 18 AArch64/NEON negative cases rejected cleanly"

echo "=== M2.5: AArch64 PAuth disasm (Rn != x0) & FP16 integer-imm fmov ==="
cat > "$TMP/a64_pos.asm" <<'EOF'
braaz x1
brabz x2
blraaz x3
braa x1, x2
blrab x8, sp
fmov v0.4h, #1
fmov v1.8h, #1
EOF
"$SH" build --target aarch64 "$TMP/a64_pos.asm" -o "$TMP/a64_pos.bin"
a64_dis=$("$SH" disasm --target aarch64 "$TMP/a64_pos.bin")
echo "$a64_dis" | grep -q "braaz x1"
echo "$a64_dis" | grep -q "brabz x2"
echo "$a64_dis" | grep -q "blraaz x3"
echo "$a64_dis" | grep -q "braa x1, x2"
echo "$a64_dis" | grep -q "blrab x8, sp"
echo "$a64_dis" | grep -q "fmov v0.4h"
echo "$a64_dis" | grep -q "fmov v1.8h"
echo "  PASS: PAuth indirect branches & FP16 integer-imm fmov assemble and disassemble cleanly"
echo "ALL M2 REGRESSION TESTS PASSED!"
