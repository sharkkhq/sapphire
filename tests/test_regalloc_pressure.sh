#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
mkdir -p .cache
TMP="$(mktemp -d "$ROOT/.cache/regalloc-pressure.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP/pressure.hydro" <<'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
with path.open('w') as out:
    out.write('module_version 1, 0, 0\nregion text\n')
    for name, typ, expr, ret, count in [('gp', 'u64', 'total + {i}', 'total + total', 130),
                                        ('scalar', 'f64', 'total + {i}.0', 'total + total', 70),
                                        ('vec', 'f32x4', 'total + seed', 'total.x', 70)]:
        param = 'f32x4' if name == 'vec' else typ
        result = 'f32' if name == 'vec' else typ
        out.write(f'export function {name}(seed: {param}): {result}\n\tlocal total = seed\n')
        for i in range(count):
            out.write(f'\tlocal v{i} = {expr.format(i=i+1)}\n')
        condition = 'seed.x == 0.0' if name == 'vec' else 'seed == 0.0' if name == 'scalar' else 'seed == 0'
        out.write(f'\tif {condition} then\n')
        for i in range(count):
            out.write(f'\t\ttotal += v{i}\n')
        out.write(f'\tend\n\treturn {ret}\nend\n')
    out.write('end\n')
PY

for abi in sysv_x64 aapcs64; do
	for item in 'gp 133 0 0' 'scalar 1 73 0' 'vec 1 2 72'; do
		read -r symbol gp fp vec <<< "$item"
		"$SAP" inspect cost "$symbol" --target "$abi" --json "$TMP/pressure.hydro" > "$TMP/cost.json"
		python3 - "$TMP/cost.json" "$symbol" "$gp" "$fp" "$vec" <<'PY'
import json, sys
row = json.load(open(sys.argv[1]))['routines'][0]
assert row['symbol'] == sys.argv[2], row
assert (row['live_gp'], row['live_fp'], row['live_vec']) == tuple(map(int, sys.argv[3:])), row
assert row['spill_reason'] == 'live_pressure' and row['planned_spills'] > 0, row
assert row['spill_source'].endswith(' mov'), row
PY
	done
	"$SAP" build --target "$abi" --no-cache --no-legacy-hydro-text "$TMP/pressure.hydro" -o "$TMP/$abi.bin"
done

sed '/export function gp(seed: u64): u64/a\	spills 0' "$TMP/pressure.hydro" > "$TMP/budget.hydro"
cat > "$TMP/driver.asm" <<'EOF'
import "budget.hydro" as pressure
emit pressure.text
EOF
set +e
"$SAP" check --only gp --target sysv_x64 --failures-only --contracts "$TMP/driver.asm" > "$TMP/diag" 2>&1
status=$?
set -e
[ "$status" -ne 0 ]
grep -q 'live=gp:133/fp:0/vec:0 reason=live_pressure source=.*budget.hydro:16 mov insn=mov @ +7' "$TMP/diag"
grep -q 'Contract VIOLATED for `pressure.gp`: artifact contract violated:  spills budget.' "$TMP/diag"
echo 'PASS: register pressure across bitmap words, mixed classes and spill diagnostics'
