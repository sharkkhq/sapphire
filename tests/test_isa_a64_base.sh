#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=tests/test_common.sh
source "$SCRIPT_DIR/test_common.sh"

cd "$ROOT_DIR"

if [ ! -x ./sapphire ]; then
    echo "FAIL: ./sapphire not found (run 'make sapphire' first)"
    exit 1
fi

for tool in python3 llvm-mc aarch64-linux-gnu-as aarch64-linux-gnu-objdump; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required oracle tool '$tool' not found in PATH"
        exit 1
    fi
done

echo "=== Sapphire AArch64 Base ISA Form Audit ==="
python3 tools/isa_audit/a64_base.py --sapphire ./sapphire "$@"
