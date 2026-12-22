#!/usr/bin/env bash
# Produce a self-contained native test directory using the Linux cross-tools.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=${1:-build/windows}
mkdir -p "$out"
export SAPPHIRE_WINDOWS_STAGE="$(cd "$out" && pwd)"
bash tests/test_i386_interop.sh
bash tests/defogger/test_issue297.sh "$out/observer"
cp tests/windows/run.ps1 "$out/"
