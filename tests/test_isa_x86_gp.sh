#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

source tests/test_common.sh

if [ ! -x ./sapphire ]; then
    echo "FAIL: ./sapphire binary not found (run 'make sapphire' first)"
    exit 1
fi

MODE_FLAG="--quick"
for arg in "$@"; do
    case "$arg" in
        --full|--quick) MODE_FLAG="$arg" ;;
    esac
done

python3 tools/isa_audit/x86_gp.py "$MODE_FLAG"
