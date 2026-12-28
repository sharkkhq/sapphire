#!/usr/bin/env bash
# Offline, reproducible sync and equivalence gate for the pinned freestanding
# L0/L1 QF_ABV + Model-Checker core of Unown in third_party/unown/.
#
# Usage:
#   bash tools/sync_unown_snapshot.sh --check
#   bash tools/sync_unown_snapshot.sh [--from /path/to/unown] [--commit REV]
#   bash tools/sync_unown_snapshot.sh --pin-embedded
#
# Implementation: tools/sync_unown_snapshot.py (Python standard library only).

set -euo pipefail

exec python3 "$(cd "$(dirname "$0")" && pwd)/sync_unown_snapshot.py" "$@"
