#!/usr/bin/env bash
# Regression suite for Milestone 1: core memory safety, uncapped dynamic tables,
# parser/evaluator bugfixes, exact IEEE-754 f64 >200-digit rounding, and Stage-0 darwin_a64 bootstrap.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SH="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_audit_m1.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== M1.1: Unbounded string literals (>4096 B, unescaped & escaped) ==="
python3 - "$TMP" <<'PY'
import sys
from pathlib import Path
tmp = Path(sys.argv[1])
s_raw = "A" * 8192
s_esc = ("B" * 3000) + "\\n" + ("C" * 3000) + "\\x41" + ("D" * 2000)
(tmp / "str_raw.asm").write_text(f'byte "{s_raw}"\n')
(tmp / "str_esc.asm").write_text(f'byte "{s_esc}"\n')
PY
"$SH" build --target sysv_x64 "$TMP/str_raw.asm" -o "$TMP/str_raw.bin"
"$SH" build --target sysv_x64 "$TMP/str_esc.asm" -o "$TMP/str_esc.bin"
python3 - "$TMP" <<'PY'
import sys
from pathlib import Path
tmp = Path(sys.argv[1])
assert (tmp / "str_raw.bin").read_bytes() == b"A" * 8192
assert (tmp / "str_esc.bin").read_bytes() == b"B" * 3000 + b"\n" + b"C" * 3000 + b"A" + b"D" * 2000
PY
echo "  PASS: 8192B raw & escaped string literals assemble cleanly"

echo "=== M1.2: dir_reserve non-ident after comma (no SIGSEGV) ==="
cat > "$TMP/bad_res.asm" <<'EOF'
region bss, nobits
	reserve u64, 16
end
emit bss
EOF
set +e
"$SH" build --target sysv_x64 "$TMP/bad_res.asm" -o "$TMP/bad_res.bin" 2>"$TMP/bad_res.err"
rc=$?
set -e
if [ "$rc" -ne 1 ]; then
	echo "FAIL: expected exit code 1 (not crash/0), got $rc" >&2
	cat "$TMP/bad_res.err" >&2
	exit 1
fi
echo "  PASS: reserve u64, 16 returns clean error (rc=1)"

echo "=== M1.3: ST_EVAL_REGION scoping in validate_asserts & validate_match_cases ==="
cat > "$TMP/assert_reg_b1.asm" <<'EOF'
X = 99
assert X == 99
region foo(X = 1)
	qword X
end
emit foo
EOF
"$SH" build --target sysv_x64 "$TMP/assert_reg_b1.asm" -o "$TMP/assert_reg_b1.bin"

cat > "$TMP/assert_reg_b2.asm" <<'EOF'
region foo(N = 8)
	qword N
	assert N == 8
end
emit foo
qword 0
EOF
"$SH" build --target sysv_x64 "$TMP/assert_reg_b2.asm" -o "$TMP/assert_reg_b2.bin"
echo "  PASS: top-level and parameterized-region asserts evaluate in exact region scope"

echo "=== M1.4: reserve <Struct> honors <Struct>.ALIGN ==="
cat > "$TMP/res_align.asm" <<'EOF'
struct CacheLine, layout=c
	align 64
	x: u64
end
assert CacheLine.ALIGN == 64
region mem, address=0x1000
	a: reserve u8
	b: reserve CacheLine
end
assert (b & 63) == 0
assert b == 0x1040
qword 0
EOF
"$SH" build --target sysv_x64 "$TMP/res_align.asm" -o "$TMP/res_align.bin"
echo "  PASS: reserve CacheLine aligns to 64 bytes"

echo "=== M1.5: align & anchor inside address= regions ==="
cat > "$TMP/addr_align.asm" <<'EOF'
region mmio, address=0x1000
	r0: reserve u8
	align 16
	r1: reserve u32
end
assert r0 == 0x1000
assert r1 == 0x1010
qword 0
EOF
"$SH" build --target sysv_x64 "$TMP/addr_align.asm" -o "$TMP/addr_align.bin"
echo "  PASS: align inside address= region lays out cleanly"

echo "=== M1.6: Dynamic ST_CONTRACTS (>2048), ST_EXPORTS (>4096), elf64_obj (>512 secs) ==="
python3 - "$TMP" <<'PY'
import sys
from pathlib import Path
tmp = Path(sys.argv[1])
lines = []
for i in range(2150):
    lines.append(f"contract fn_{i}\n\tinputs none\n\toutputs none\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\nfn_{i}:\n\tret\n")
(tmp / "many_contracts.asm").write_text("".join(lines))

el = []
for i in range(4200):
    el.append(f"export ex_{i}, function\n")
el.append("region text, alloc, exec\n")
for i in range(4200):
    el.append(f"ex_{i}:\n\tret\n")
el.append("end\n")
(tmp / "many_exports.asm").write_text("".join(el))

sl = []
for i in range(540):
    sl.append(f"region sec_{i}, alloc\n\tqword {i}\nend\n")
(tmp / "many_secs.asm").write_text("".join(sl))
PY
out=$("$SH" check --target sysv_x64 --contracts "$TMP/many_contracts.asm" | tail -n 1)
echo "$out" | grep -q "2150 proven, 0 violated, 0 unproven, 0 findings" || { echo "FAIL many_contracts: $out"; exit 1; }
"$SH" build --target sysv_x64 --emit obj "$TMP/many_exports.asm" -o "$TMP/many_exports.o"
"$SH" build --target sysv_x64 --emit obj "$TMP/many_secs.asm" -o "$TMP/many_secs.o"
echo "  PASS: 2150 contracts, 4200 exports, and 540 ELF sections succeed with dynamic growth"

echo "=== M1.7: Exact IEEE-754 f64 rounding on >200-digit decimal midpoints ==="
python3 - "$TMP" <<'PY'
import struct, sys
from decimal import Decimal, getcontext
from pathlib import Path
getcontext().prec = 1200
tmp = Path(sys.argv[1])
cases = [
    ("sub_half_plus_eps", str(Decimal(2) ** -1075 + Decimal("1e-530")), 0x0000000000000001),
    ("norm_tie_even_d200_k272", str((Decimal(2**53 + 1)) * (Decimal(2) ** -272)), 0x3240000000000000),
    ("norm_above_odd_d200_k271", str((Decimal(2**53 + 1)) * (Decimal(2) ** -271) + Decimal("1e-260")), 0x3250000000000001),
    ("norm_tie_odd_lsb_k273", str((Decimal(2**53 + 3)) * (Decimal(2) ** -273)), 0x3230000000000002),
]
asm = "".join(f"f64 {lit}\n" for _, lit, _ in cases)
(tmp / "ieee_mid.asm").write_text(asm)
(tmp / "ieee_exp.bin").write_bytes(b"".join(struct.pack("<Q", exp) for _, _, exp in cases))
PY
"$SH" build --target sysv_x64 "$TMP/ieee_mid.asm" -o "$TMP/ieee_mid.bin"
cmp "$TMP/ieee_mid.bin" "$TMP/ieee_exp.bin"
echo "  PASS: all 4 >200-digit IEEE-754 f64 midpoint cases match bit-for-bit"

echo "=== M1.8: Stage-0 bootstrap darwin_a64 byte-identity ==="
./bootstrap/sapphire build --target darwin_a64 src/sapphire.asm -o "$TMP/boot_dar"
"$SH" build --target darwin_a64 src/sapphire.asm -o "$TMP/sh_dar"
cmp "$TMP/boot_dar" "$TMP/sh_dar"
echo "  PASS: Stage-0 bootstrap darwin_a64 == self-hosted darwin_a64 ($(wc -c < "$TMP/sh_dar") bytes)"
echo "ALL M1 REGRESSION TESTS PASSED!"
