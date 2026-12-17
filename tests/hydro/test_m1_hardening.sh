#!/usr/bin/env bash
# tests/hydro/test_m1_hardening.sh — Milestone 1 Runtime/OS/Lexer/Parser/CLI Hardening Suite
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_hydro_m1.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Lexer: Exact IEEE-754 Subnormal & Trailing-Zero Float Literals ==="
cat > "$TMP/floats.hydro" <<'EOF'
const F_DBL_MIN_TZ: f64 = 1.0000000000000000000000000000000000000000e-308
const F_DBL_TRUE_MIN: f64 = 4.94065645841246544e-324
const F_SUB_HALF: f64 = 2.2250738585072009e-308
const F_F32_SUB: f32 = 1.401298464324817e-45
const F_PI: f64 = 3.141592653589793
region text
	export function get_dbl_min_tz(): f64
		return F_DBL_MIN_TZ
	end
	export function get_true_min(): f64
		return F_DBL_TRUE_MIN
	end
	export function get_f32_sub(): f32
		return F_F32_SUB
	end
end
EOF
"$HYDRO" compile "$TMP/floats.hydro" -o "$TMP/floats.asm"
python3 - "$TMP/floats.asm" <<'EOF'
import sys, struct, re
txt = open(sys.argv[1]).read()
def get_c(name):
    m = re.search(rf'^{name}\s*=\s*(\d+)', txt, re.M)
    assert m, f"missing {name}"
    return int(m.group(1))
assert get_c("F_DBL_MIN_TZ") == struct.unpack("<Q", struct.pack("<d", 1e-308))[0], f"got {get_c('F_DBL_MIN_TZ')}"
assert get_c("F_DBL_TRUE_MIN") == 1, f"got {get_c('F_DBL_TRUE_MIN')}"
assert get_c("F_SUB_HALF") == struct.unpack("<Q", struct.pack("<d", 2.2250738585072009e-308))[0]
assert get_c("F_F32_SUB") == 1, f"got {get_c('F_F32_SUB')}"
assert get_c("F_PI") == struct.unpack("<Q", struct.pack("<d", 3.141592653589793))[0]
print("  PASS: exact IEEE-754 f64/f32 subnormal & trailing-zero bit patterns")
EOF

echo "=== 2. Lexer/Parser: Reject u64 Literal Overflow & Line Tracking on \\<LF> ==="
if printf 'const X: u64 = 18446744073709551616\nregion text\nfunction f(): u64 return X end\nend\n' | "$HYDRO" check - >/dev/null 2>&1; then
	echo "FAIL: u64 overflow literal was not rejected" >&2; exit 1
fi
if printf 'const X: u64 = 0x10000000000000000\nregion text\nfunction f(): u64 return X end\nend\n' | "$HYDRO" check - >/dev/null 2>&1; then
	echo "FAIL: hex u64 overflow literal was not rejected" >&2; exit 1
fi
# Escaped newline inside string must not corrupt line numbers for subsequent lines
ESC_ERR=$(printf 'region text\nfunction f()\nlocal s: *const u8 = "abc\\\nlocal bad: u64 = $\nend\nend\n' | "$HYDRO" check - 2>&1 || true)
if ! echo "$ESC_ERR" | grep -q -- "-:4: error:"; then
	echo "FAIL: line number corrupted after \\<LF> escape: $ESC_ERR" >&2; exit 1
fi
echo "  PASS: u64 overflow rejected & \\<LF> line numbers preserved"

echo "=== 3. Parser: Depth Overflow, Deep elseif, Malformed asm portable, defer.* ==="
# 200 nested parentheses must error cleanly without hanging
python3 -c 'print("region text\nfunction f(): u64\nreturn " + "("*200 + "1" + ")"*200 + "\nend\nend")' \
	| timeout 3 "$HYDRO" check - >/dev/null 2>&1 && { echo "FAIL: 200 nested parens accepted" >&2; exit 1; } || rc=$?
[ "$rc" -eq 1 ] || { echo "FAIL: 200 nested parens hung/crashed (rc=$rc)" >&2; exit 1; }

# 200 chained elseif must succeed cleanly (iterative loop, no stack overflow)
python3 - <<'EOF' > "$TMP/deep_elseif.hydro"
print("region text")
print("export function pick(x: u64): u64")
print("  if x == 0 then return 10")
for i in range(1, 200):
    print(f"  elseif x == {i} then return {i + 10}")
print("  else return 999 end")
print("end")
print("end")
EOF
timeout 3 "$HYDRO" compile "$TMP/deep_elseif.hydro" -o "$TMP/deep_elseif.asm"

# Malformed asm portable must error cleanly without hanging or OOM
printf 'region text\nfunction f()\nasm portable (in(;)) [=[ nop ]=]\nend\nend\n' \
	| timeout 3 "$HYDRO" check - >/dev/null 2>&1 && { echo "FAIL: malformed asm portable accepted" >&2; exit 1; } || rc=$?
[ "$rc" -eq 1 ] || { echo "FAIL: malformed asm portable hung/crashed (rc=$rc)" >&2; exit 1; }

# Pointer variable named `defer` with `defer.* = val` must compile cleanly
cat > "$TMP/defer_deref.hydro" <<'EOF'
region text
export function write_defer(defer: *u64): u64
	defer.* = 42
	return defer.*
end
end
EOF
"$HYDRO" compile "$TMP/defer_deref.hydro" -o "$TMP/defer_deref.asm"
"$SAP" check --check-unemitted --target sysv_x64,aapcs64 --contracts "$TMP/defer_deref.asm" >/dev/null
echo "  PASS: parser depth, 200 elseif, malformed asm portable, defer.* all clean"

echo "=== 4. CLI & OS Seam: -o -, /dev/full ENOSPC, check --json, api signed & 2048-sym boundary, hydro test ==="
# -o - writes to stdout (and does NOT create ./-)
OUT_STDOUT=$(printf 'region text\nfunction f(): u64 return 7 end\nend\n' | "$HYDRO" compile - -o -)
echo "$OUT_STDOUT" | grep -q "f:"
[ ! -e "$ROOT/-" ] || { echo "FAIL: -o - created literal file ./-" >&2; exit 1; }

# Write error on /dev/full must exit non-zero
if [ -w /dev/full ]; then
	if printf 'region text\nfunction f(): u64 return 7 end\nend\n' | "$HYDRO" compile - -o /dev/full >/dev/null 2>&1; then
		echo "FAIL: write to /dev/full exited 0" >&2; exit 1
	fi
fi

# hydro check --json on missing file must emit valid JSON and exit 1
MISS_JSON=$("$HYDRO" check --json "$TMP/does_not_exist.hydro" 2>/dev/null || true)
python3 -c 'import json, sys; d = json.loads(sys.argv[1]); assert d["ok"] is False and d["errors"] >= 1' "$MISS_JSON"

# hydro api: signed negative consts, namespace kind, and exact 2048-symbol boundary (no SIGSEGV)
python3 - <<'EOF' > "$TMP/api_2048.hydro"
print("export const NEG_ONE: i64 = -1")
print("export const NEG_SMALL: i32 = -42")
print("namespace ns")
print("  export const IN_NS: u64 = 5")
print("end")
for i in range(2044):
    print(f"const C_{i}: u64 = {i}")
print("region text")
print("  export function f(): u64 return 0 end")
print("end")
EOF
API_JSON=$("$HYDRO" api "$TMP/api_2048.hydro" --json)
python3 - "$API_JSON" <<'EOF'
import json, sys
d = json.loads(sys.argv[1])
by_name = {it["name"]: it for it in d["items"]}
assert by_name["NEG_ONE"]["value"] == -1, f"NEG_ONE={by_name['NEG_ONE']}"
assert by_name["NEG_SMALL"]["value"] == -42, f"NEG_SMALL={by_name['NEG_SMALL']}"
assert by_name["ns"]["kind"] == "namespace", f"ns={by_name['ns']}"
print("  PASS: hydro api signed consts, namespace kind & 2048-sym boundary clean")
EOF

# hydro test: unknown flag rejected & empty dir exits non-zero
mkdir -p "$TMP/empty_tests"
if "$HYDRO" test --bogus-flag "$TMP/empty_tests" >/dev/null 2>&1; then
	echo "FAIL: hydro test accepted unknown flag" >&2; exit 1
fi
if "$HYDRO" test "$TMP/empty_tests" >/dev/null 2>&1; then
	echo "FAIL: hydro test exited 0 on 0 matching tests" >&2; exit 1
fi
echo "  PASS: CLI -o -, /dev/full ENOSPC, check --json, hydro test flags/empty dir"

echo "=== 5. EXE1 OS-Seam Parity Build (sysv_x64 & aapcs64) ==="
"$SAP" build --target sysv_x64 --emit exe "$ROOT/tools/hydro/hydro_exe.asm" -o "$TMP/hydro_x64.exe"
"$SAP" build --target aapcs64  --emit exe "$ROOT/tools/hydro/hydro_exe.asm" -o "$TMP/hydro_a64.exe"
echo "  PASS: hydro_exe.asm builds cleanly on sysv_x64 & aapcs64"

echo "=== ALL MILESTONE 1 HARDENING TESTS PASSED ==="
