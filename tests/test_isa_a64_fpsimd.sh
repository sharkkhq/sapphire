#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: $SAPPHIRE not found or not executable; run 'make sapphire' first" >&2
    exit 1
fi

python3 tools/isa_audit/a64_fpsimd.py --sapphire "$SAPPHIRE" "$@"
