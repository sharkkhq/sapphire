#!/usr/bin/env python3
"""Check or bump the versions embedded in the freestanding toolchain."""

import argparse
from pathlib import Path
import re
import tomllib


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'version.toml'
NUMBER = r'(?:0|[1-9][0-9]*)'
VERSION = rf'{NUMBER}\.{NUMBER}\.{NUMBER}'


def replace(text, pattern, value, count=1):
    result, matches = re.subn(pattern, lambda m: m[1] + value, text, flags=re.M)
    if matches != count:
        raise SystemExit(f'Expected {count} matches for {pattern!r}, found {matches}')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bump', choices=('minor', 'patch'))
    parser.add_argument('--tool', choices=('sapphire', 'hydro'), default='sapphire')
    parser.add_argument('--release-tag', nargs='?', const='', metavar='TAG',
                        help='print the manifest release tag, or validate an explicit tag')
    args = parser.parse_args()
    manifest = MANIFEST.read_text()
    versions = tomllib.loads(manifest)['toolchain']
    for name, version in versions.items():
        if not re.fullmatch(VERSION, version):
            raise SystemExit(f'Invalid {name} version: {version!r}')
    if args.release_tag is not None:
        tag = 'v' + versions['sapphire']
        if args.release_tag and args.release_tag != tag:
            if not re.fullmatch(r'ci-[A-Za-z0-9._-]+', args.release_tag):
                raise SystemExit(f'{args.release_tag!r} disagrees with version.toml ({tag})')
        if args.release_tag:
            print(args.release_tag)
        else:
            print(tag)
        return
    if args.bump:
        major, minor, patch = map(int, versions[args.tool].split('.'))
        minor, patch = (minor + 1, 0) if args.bump == 'minor' else (minor, patch + 1)
        versions[args.tool] = f'{major}.{minor}.{patch}'
        manifest = replace(manifest, rf'^({args.tool}\s*=\s*"){VERSION}', versions[args.tool])

    # Checked-in assembly remains directly buildable by the golden compiler.
    files = {MANIFEST: manifest}
    for tool, path in [('sapphire', 'src/state.asm'), ('hydro', 'tools/hydro/defs.asm')]:
        source = ROOT / path
        text = source.read_text()
        for name in (tool, 'stdlib'):
            for key, value in zip(('MAJOR', 'MINOR', 'PATCH'), versions[name].split('.')):
                text = replace(text, rf'^({name.upper()}_VER_{key}\s*=\s*)\d+', value)
        files[source] = text
    for path, count in [('src/serve.asm', 2), ('tools/defogger/mcp/server.asm', 1)]:
        source = ROOT / path
        files[source] = replace(source.read_text(), r'(\\"version\\":\\")' + VERSION,
                                versions['sapphire'], count)
    source = ROOT / 'tools/defogger/wb/session.hydro'
    files[source] = replace(source.read_text(), r'(function _version\(\): \*const u8\n\s*return ")' + VERSION,
                            versions['sapphire'])
    source = ROOT / 'tools/hydro/emit.asm'
    files[source] = replace(source.read_text(), r'("hydro-tool:)' + VERSION, versions['hydro'])

    for path, text in files.items():
        if text == path.read_text():
            continue
        if not args.bump:
            raise SystemExit(f'{path.relative_to(ROOT)} disagrees with version.toml')
        path.write_text(text)
    print(' '.join(f'{key}={value}' for key, value in versions.items()))


if __name__ == '__main__':
    main()
