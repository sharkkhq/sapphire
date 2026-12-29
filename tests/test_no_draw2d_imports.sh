#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
python3 - "$ROOT" "$0" <<'PY'
import os
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
guard = Path(sys.argv[2]).resolve()
pattern = re.compile(r'''\bimport\s*(?:\(\s*)?["']std/draw2d(?:/|["'])|\bimport\s+std/draw2d(?:/|\b)''')
roots = ('src', 'std', 'tools', 'tests', 'examples')
failed = False
for name in roots:
    for current, dirs, files in os.walk(root / name):
        dirs[:] = sorted(d for d in dirs if d not in ('.git', 'build', '__pycache__', '.cache'))
        for filename in sorted(files):
            path = Path(current) / filename
            if path == guard or path.suffix not in ('.asm', '.hydro', '.sh', '.py'):
                continue
            for number, line in enumerate(path.read_text(encoding='utf-8', errors='replace').splitlines(), 1):
                if pattern.search(line):
                    print(f'{path.relative_to(root)}:{number}: retired draw2d import', file=sys.stderr)
                    failed = True
if failed:
    sys.exit(1)
print('PASS: no retired draw2d imports in active sources, tests, tools, or examples')
PY
