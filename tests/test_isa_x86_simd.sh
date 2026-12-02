#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

exec python3 -B tools/isa_audit/x86_simd.py "$@"
