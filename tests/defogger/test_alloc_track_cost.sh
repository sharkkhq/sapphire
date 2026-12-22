#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc-cost.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

if [[ ! -x "${DEFOGGER}" ]]; then
	make -s defogger
fi

gcc -O0 -g -fno-omit-frame-pointer -fno-pie -no-pie \
	"${ROOT}/tests/defogger/fixtures/cpu/alloc_cost.c" -o "${TMP}/cost"
{ echo '## Symbols'; nm -n "${TMP}/cost" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${TMP}/cost.map"

python3 - "$DEFOGGER" "$TMP" <<'PY'
import subprocess as sp
import sys
import time

debugger, tmp = sys.argv[1], sys.argv[2]
calls = 10000


def bench(args):
    times = []
    output = ''
    for _ in range(3):
        start = time.perf_counter()
        result = sp.run([debugger, 'live', '-m', f'{tmp}/cost.map', *args],
                        capture_output=True, text=True, check=True)
        times.append(time.perf_counter() - start)
        output = result.stdout
    assert 'exited with code 0' in output, output
    return sorted(times)[1], output


base, _ = bench(['-e', f'run {tmp}/cost', '-e', 'c', '-e', 'quit'])
tracked, out = bench([
    '-e', f'run {tmp}/cost',
    '-e', 'allocation add alloc cost_alloc',
    '-e', 'allocation start',
    '-e', 'c',
    '-e', 'allocation stop',
    '-e', 'allocation report',
    '-e', 'quit',
])
assert f'live=8 ' in out, out
minimum, min_out = bench([
    '-e', f'run {tmp}/cost',
    '-e', 'allocation add alloc cost_alloc',
    '-e', 'allocation min 64',
    '-e', 'allocation start',
    '-e', 'c',
    '-e', 'allocation stop',
    '-e', 'allocation report',
    '-e', 'quit',
])
assert 'live=0 ' in min_out, min_out
track_cost = (tracked - base) / calls * 1e6
min_cost = (minimum - base) / calls * 1e6
print(f'PASS: allocation cost: base={base:.4f}s tracked={tracked:.4f}s '
      f'({track_cost:.1f} us/call) min-skip={minimum:.4f}s ({min_cost:.1f} us/call)')
PY
