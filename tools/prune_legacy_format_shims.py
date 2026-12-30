#!/usr/bin/env python3
"""Retire the legacy format shims once all in-tree imports have migrated."""

import argparse
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SHIMS = (
    "std/image/tex.hydro",
    "std/image/tex_codec.hydro",
    "std/image/tex_mip.hydro",
    "std/scene/mex.hydro",
    "std/scene/mex_filter.hydro",
    "std/scene/mex_mat.hydro",
    "std/scene/mex_text.hydro",
    "std/storage/spk.hydro",
)
POINTERS = ("docs/tex-spec.md", "docs/mex-spec.md", "docs/spk-spec.md")
IMPORT = re.compile(rb'''^\s*import\s+["']([^"']+\.hydro)["']''')


def check_imports():
    total = 0
    for directory in ("std", "src", "examples", "tests"):
        count = 0
        for source in sorted((ROOT / directory).rglob("*")):
            if source.is_symlink() or not source.is_file():
                continue
            # Shell tests also embed Sapphire programs in here-documents.
            relative = source.relative_to(ROOT)
            with source.open("rb") as stream:
                for number, line in enumerate(stream, 1):
                    if b"import" not in line:
                        continue
                    match = IMPORT.match(line)
                    if not match:
                        continue
                    name = os.fsdecode(match[1])
                    target = os.path.normpath(relative.parent / name)
                    if os.path.normpath(name) in SHIMS or target in SHIMS:
                        print(f"{relative}:{number}: {name}")
                        count += 1
        print(f"{directory}/: {count} legacy imports")
        total += count
    return total


def prune():
    originals = {}
    for name in SHIMS + POINTERS:
        path = ROOT / name
        if not path.exists():
            continue
        marker = b"LEGACY TRANSITION SHIM" if name in SHIMS else b"(deprecated)"
        data = path.read_bytes()
        if path.is_symlink() or marker not in data:
            raise SystemExit(f"Refusing to remove unrecognized file: {name}")
        originals[path] = data

    # Let Sapphire recompute the Merkle root and both binary indexes as well.
    manifest_backups = {}
    for mname in ("std/manifest.toml", "std/manifest.kidx", "std/api.kidx"):
        mpath = ROOT / mname
        if mpath.exists():
            manifest_backups[mpath] = mpath.read_bytes()
    try:
        for path in originals:
            path.unlink()
        subprocess.run(["./sapphire", "std-manifest", "--write"], cwd=ROOT, check=True)
    except (OSError, subprocess.CalledProcessError):
        for path, data in originals.items():
            if not path.exists():
                path.write_bytes(data)
        for mpath, data in manifest_backups.items():
            mpath.write_bytes(data)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--list", action="store_true", help="list the files targeted for removal")
    mode.add_argument("--check", action="store_true", help="fail if any legacy imports remain")
    mode.add_argument("--apply", action="store_true", help="check, remove shims and pointers, and rebuild the manifest")
    args = parser.parse_args()
    if args.list:
        print(*SHIMS, *POINTERS, sep="\n")
        return 0
    if check_imports():
        return 1
    if args.apply:
        prune()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
