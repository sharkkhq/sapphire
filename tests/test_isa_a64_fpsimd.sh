#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

KYOGRE="${KYOGRE:-./kyogre}"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: $KYOGRE not found or not executable; run 'make kyogre' first" >&2
    exit 1
fi

python3 tools/isa_audit/a64_fpsimd.py --kyogre "$KYOGRE" "$@"
