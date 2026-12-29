#!/usr/bin/env bash
# Requires the built host tools and the README's Linux x86-64 execution host.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
python3 tools/doc_token_baseline.py --tokenizer estimate --check

work=$(mktemp -d /tmp/sapphire-reader.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$work"
python3 -B - "$root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / 'tools'))
from doc_token_baseline import links

packaging = 'docs/release-packaging.md'
guide = root / packaging
paths = {guide.parent / url.split('#')[0] for _, url in links(packaging) if not url.startswith('#')}
# Archive paths and CLI arguments are relative to the bundle root, unlike links.
paths.update(root / name for name in re.findall(r'(?<![\w/(.-])([\w./-]+\.md)\b', guide.read_text()))
for path in sorted(paths):
    if not path.is_file():
        sys.exit(f'{packaging}: missing {path}')
print(f'Packaging: {len(paths)} documentation paths present')

section = (root / 'README.md').read_bytes().split(b'## Run your first program\n')[1].split(b'\n## ')[0]
for language, filename in [(b'asm', 'hello.asm'), (b'text', 'expected')]:
    block, = re.findall(rb'^```' + language + rb'\n(.+?)^```$', section, re.M | re.S)
    Path(filename).write_bytes(block)
# Guard the commands below against drift without evaluating shell code from Markdown.
commands = re.findall(rb'^```sh\n(.+?)^```$', section, re.M | re.S)
if b''.join(commands).splitlines() != [
    b'make', b'./sapphire run hello.asm', b'./sapphire check -t sysv_x64 hello.asm',
    b'./sapphire prove -t sysv_x64 hello.asm', b'./sapphire build -t sysv_x64 hello.asm -o greet',
    b'chmod +x greet', b'./greet',
]:
    sys.exit('README.md: update the reader journey to match the shell examples')
PY

skills=(sapphire hydro defogger)
if [[ ${CHECK_REMOTE_SKILLS:-0} == 1 ]]; then
    gh api 'repos/sharkkhq/sapphire-skills/git/trees/HEAD?recursive=1' \
        --jq '.sha, (.tree[] | select(.type == "blob") | "\(.path) \(.sha)")' >published
    echo "sharkkhq/sapphire-skills: $(head -1 published)"
fi
for skill in "${skills[@]}"; do
    path=skills/$skill/SKILL.md
    local_file=$root/$path
    installed=$HOME/.gemini/config/$path
    grep -Fq "$skill --help" "$local_file" || { echo "Missing $skill --help in $path" >&2; exit 1; }
    if [[ -f $installed ]]; then
        if cmp -s "$local_file" "$installed"; then
            echo "MATCH: $path vs $installed"
        else
            echo "DRIFT: $path vs $installed" >&2
        fi
    else
        echo "Not installed: $installed"
    fi
    if [[ -f published ]]; then
        if grep -Fxq "$path $(git hash-object "$local_file")" published; then
            echo "MATCH: $path vs sharkkhq/sapphire-skills"
        else
            echo "DRIFT: $path differs or is missing in sharkkhq/sapphire-skills" >&2
        fi
    fi
done

if [[ $(uname -sm) != 'Linux x86_64' ]]; then
    echo 'SKIP: README and skill execution require Linux x86-64'
    exit 0
fi
sap=$root/sapphire
"$sap" run hello.asm >actual
cmp expected actual
"$sap" check -t sysv_x64 hello.asm | tee check.log
grep -Eq ' 0 violated, 0 unproven, 0 findings$' check.log
"$sap" prove -t sysv_x64 hello.asm | tee prove.log
grep -Eq '^\[PROVEN +\] write_status ' prove.log
grep -Fxq '# prove summary: 1 proven, 0 violated, 0 unproven, 0 bounded, 0 trusted' prove.log
"$sap" build -t sysv_x64 hello.asm -o greet
chmod +x greet
./greet >actual
cmp expected actual
cat actual

for skill in "${skills[@]}"; do
    "$root/$skill" --help >help.log 2>&1
    grep -Fq 'Usage:' help.log
done
grep -Eq '^sapphire inspect api --search ' "$root/skills/sapphire/SKILL.md"
grep -Eq '^hydro check +<in.hydro' "$root/skills/hydro/SKILL.md"
grep -Eq '^hydro compile +<in.hydro' "$root/skills/hydro/SKILL.md"
grep -Eq '^defogger info +<bin> \[summary' "$root/skills/defogger/SKILL.md"
"$sap" inspect api --search write_all >api.log
grep -E '^std/os/io\.asm:.*write_all' api.log >/dev/null
cp "$root/tests/fixtures/qualification/fold.hydro" app.hydro
"$root/hydro" check app.hydro
"$root/hydro" compile app.hydro -o generated.asm
"$sap" check --profile strict -t sysv_x64,aapcs64 generated.asm
"$root/defogger" info greet summary >info.json
python3 - <<'PY'
import json
import sys

with open('info.json') as file:
    info = json.load(file)
if (info['format'], info['arch']) != ('ELF64', 'x86_64'):
    sys.exit(f'Unexpected Defogger summary: {info}')
PY
echo 'PASS: README and Sapphire, Hydro, Defogger recipes outside checkout'
