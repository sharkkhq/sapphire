#!/usr/bin/env bash
# tests/test_lexer_toml_fastpath.sh — Differential and behavioural checks for the
# src/lexer.asm, src/toml.asm, and tools/hydro/lexer.asm SWAR/LUT fast paths.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_lexer_toml_fastpath.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [ ! -x "$SAPPHIRE" ]; then
    echo "FAIL: SAPPHIRE binary not found/executable: $SAPPHIRE" >&2
    exit 1
fi
if [ ! -x "$HYDRO" ]; then
    "$SAPPHIRE" build --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro"
    chmod +x "$TMP/hydro"
    HYDRO="$TMP/hydro"
fi

echo "=== 1. src/lexer.asm differential fast-path coverage (36 vectors, x64 native + a64 qemu, ref + portable) ==="
python3 tests/difftest/difftest.py tests/difftest/specs/lexer_fastpath.spec \
    --mode both --sapphire "$SAPPHIRE" --root "$ROOT" | tee "$TMP/lexdiff.txt"
grep -q "PASS: 36/36 vectors matched (portable)" "$TMP/lexdiff.txt"
grep -q "PASS: 36/36 vectors matched (reference)" "$TMP/lexdiff.txt"
echo "PASS: src/lexer.asm long identifier/string/comment SWAR fast paths match reference"

echo "=== 2. tools/hydro/lexer.asm golden token dump (long comments/identifiers/strings/raw blocks) ==="
"$HYDRO" lex tests/fixtures/hydro_lexer_fastpath.hydro > "$TMP/hydro_lex.txt"
cmp tests/fixtures/hydro_lexer_fastpath.expected "$TMP/hydro_lex.txt"
echo "PASS: hydro lexer token dump matches frozen scalar reference output"

cat > "$TMP/valid.hydro" <<'EOF'
module_version 1, 0, 0
// long line comment with more than thirty two bytes of content for SWAR path
/* block comment
 * with stars *** and lines
 */
function identifier_with_more_than_thirty_two_characters_0123456789(a: u64): u64
    local s = "a string literal longer than thirty two bytes with escapes \n \t \x41 tail"
    return a + 1
end
EOF
"$HYDRO" compile "$TMP/valid.hydro" -o "$TMP/valid.asm"
grep -q "identifier_with_more_than_thirty_two_characters_0123456789" "$TMP/valid.asm"
grep -q 'a string literal longer than thirty two bytes' "$TMP/valid.asm"
echo "PASS: hydro compiler accepts long comments/identifiers/strings and emits expected symbols"

echo "=== 3. src/toml.asm rich manifest parsing (long lines/comments/arrays/strings) ==="
mkdir -p "$TMP/proj"
cat > "$TMP/proj/demo.asm" <<'EOF'
bits 64
org 0x400000
_start:
	hlt
EOF
cat > "$TMP/proj/sapphire.toml" <<'EOF'
# a long manifest comment line with enough bytes to exercise the SWAR newline scanner 0123456789 abcdefghijklmnopqrstuvwxyz
[packages]
alpha = "packages/team_alpha/long_component_name_0123456789"  # trailing comment
beta = "packages/team_beta/another_long_component_name_abcdefghijklmnop"
[project]
name = "sapphire_long_project_name_0123456789_abcdefghijklmnopqrstuvwxyz"
targets = ["sysv_x64", "aapcs64", "darwin_a64", "win64_x64"] # all targets
opt = "safe"
prune = true
gpu = "amd_rdna2"
include = ["include/alpha", "include/beta", "include/gamma", "include/delta", "include/epsilon"]
[check]
profile = "strict" # strict profile
max_steps = 1234567
failures_only = true
lint = true
fmt = true
pin_safe = true
[tools]
hydro = "./tools/hydro/hydro_binary_with_long_name_0123456789"
unown = "./tools/unown/unown_binary_with_long_name_0123456789"
sapphire = "./sapphire"
[defogger]
theme = "theme_long_value_0123456789_abcdefghijklmnop"
fonts = "fonts/primary_long_font_value_string_0123456789"
notes = "notes/current_long_notes_value_string_0123456789"
[bin.demo]
entry = "demo.asm"
out = "demo.bin"
targets = ["sysv_x64"] # build targets
opt = "safe"
prune = false
gpu = "amd_rdna2"
include = ["include/one", "include/two", "include/three", "include/four"]
sidecar = false
emit = "bin"
EOF
(cd "$TMP/proj" && "$SAPPHIRE" build demo)
[ -f "$TMP/proj/demo.bin" ]
[ "$(wc -c < "$TMP/proj/demo.bin" | tr -d ' ')" = "1" ]
[ "$(od -An -tx1 "$TMP/proj/demo.bin" | tr -d ' \n')" = "f4" ]
echo "PASS: rich sapphire.toml parsed and built demo.bin"

echo "=== 4. src/toml.asm long-string/control/trailing diagnostics ==="
expect_toml_fail() {
    local name="$1" expect="$2"
    local d="$TMP/neg_$name"
    mkdir -p "$d"
    printf 'bits 64\norg 0x400000\n_start:\n\thlt\n' > "$d/demo.asm"
    cp "$TMP/neg_$name.toml" "$d/sapphire.toml"
    if (cd "$d" && "$SAPPHIRE" build demo) >"$TMP/out_$name.txt" 2>&1; then
        echo "FAIL: invalid manifest '$name' unexpectedly parsed" >&2
        exit 1
    fi
    if ! grep -qF "$expect" "$TMP/out_$name.txt"; then
        echo "FAIL: invalid manifest '$name' missing diagnostic: $expect" >&2
        cat "$TMP/out_$name.txt" >&2
        exit 1
    fi
}
cat > "$TMP/neg_unterm.toml" <<'EOF'
[project]
name = "a long unterminated string literal beyond sixteen bytes
EOF
cat > "$TMP/neg_ctrl.toml" <<'EOF'
[packages]
p = "a long string literal with a control byte beyond sixteen bytes 0123456789
EOF
python3 - "$TMP/neg_ctrl.toml" <<'PY'
import sys
p = sys.argv[1]
b = open(p, 'rb').read()
b = b.replace(b'control byte', b'control\x01byte', 1)
b += b'"\n'
open(p, 'wb').write(b)
PY
cat > "$TMP/neg_trail.toml" <<'EOF'
[packages]
p = "a long string value followed by unexpected trailing garbage 0123456789" junk
EOF
expect_toml_fail unterm "expected double-quoted string value in sapphire.toml"
expect_toml_fail ctrl "invalid control character in string literal in sapphire.toml"
expect_toml_fail trail "unexpected trailing tokens after value in sapphire.toml"
echo "PASS: TOML diagnostics preserved for unterminated/control/trailing long strings"

SAPPHIRE="$SAPPHIRE" bash tests/test_lexer_keyword_dispatch.sh
echo "=== PASS: lexer/TOML fast-path tests completed ==="
