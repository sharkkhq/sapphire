#!/usr/bin/env bash
# Optional paired benchmark: BASELINE_REF=<commit> bash tests/test_lexer_keyword_dispatch.sh --bench
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
OUT="${OUT:-$ROOT/.sapphire/lexer-keyword-dispatch}"
REL_OUT="${OUT#$ROOT/}"
mkdir -p "$OUT"

build() {
    local target=$1 source=$2 output=$3
    shift 3
    "$SAPPHIRE" build --target "$target" "$@" "$source" -o "$output"
    chmod +x "$output"
}

build sysv_x64 tests/fixtures/lexer_keyword_dispatch.asm "$OUT/native"
"$OUT/native"
if command -v qemu-aarch64 >/dev/null 2>&1; then
    build aapcs64 tests/fixtures/lexer_keyword_dispatch.asm "$OUT/a64"
    qemu-aarch64 "$OUT/a64"
fi
printf '%s\n' 'PASS: lexer keyword dispatch, interning, reset, growth and token text (native + AArch64 when available)'

if [ "${1:-}" = "--bench" ]; then
    if [ -n "${BASELINE_REF:-}" ]; then
        git show "$BASELINE_REF:src/lexer.asm" > "$OUT/lexer-baseline.asm"
        sed -e "s|src/lexer.asm|$REL_OUT/lexer-baseline.asm|" \
            -e 's|invoke lexer._lex_keyword_slot|a2 = 0|' -e 's|if a2 ~= a0 then|if a2 <u 0 then|' -e 's|if a2 ~= 0 then|if a2 <u 0 then|' \
            tests/fixtures/lexer_keyword_dispatch.asm > "$OUT/fixture-baseline.asm"
        build sysv_x64 "$OUT/fixture-baseline.asm" "$OUT/baseline"
        "$OUT/baseline"
    fi
    python3 - "$OUT" <<'PY'
import pathlib, statistics, subprocess, sys, time
root = pathlib.Path(sys.argv[1])
paths = {name: root / name for name in ('baseline', 'native') if (root / name).exists()}
for mode in ([], ['generic']):
    for path in paths.values():
        for _ in range(2):
            subprocess.run([path, 'bench', *mode], check=True)
    values = {name: [] for name in paths}
    for run in range(9):
        order = list(paths) if run % 2 == 0 else list(reversed(paths))
        for name in order:
            start = time.perf_counter_ns()
            subprocess.run([paths[name], 'bench', *mode], check=True)
            values[name].append((time.perf_counter_ns() - start) / 1e6)
    label = 'generic' if mode else 'keyword'
    for name, samples in values.items():
        print(f'{name} {label}: median {statistics.median(samples):.3f} ms (2000000 intern lookups; 9 runs)')
PY
fi
