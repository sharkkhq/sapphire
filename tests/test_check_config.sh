#!/usr/bin/env bash
# tests/test_check_config.sh — Verify [project] prune does not leak into check/advise/fix
# and [check] max_steps configures contract verifier step budget (overridable via --contract-steps).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"

TMP="$(mktemp -d /tmp/opencode/test_check_config.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. [project] prune = true must NOT prune unreferenced routines during check/advise ==="
mkdir -p "$TMP/p1"
cat > "$TMP/p1/sapphire.toml" <<'EOF'
[project]
name = "p1"
targets = ["sysv_x64"]
prune = true

[check]
profile = "fast"
EOF

cat > "$TMP/p1/lib.asm" <<'EOF'
module_version 1, 0, 0

contract used_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_net 0
end

contract unused_violator
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_net 0
end

region text, align=16
used_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		ret
	end

unused_violator:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = 42
		r0 := a0
		r0 += t0
		ret
	end
end
EOF

cat > "$TMP/p1/main.asm" <<'EOF'
import "lib.asm" as lib
org 0x400000
_start:
	do
		let a0 @ abi.arg0
		a0 = 1
		invoke lib.used_fn
		ret
	end
emit lib.text
EOF

# `sapphire check` must NOT inherit [project] prune=true -> must catch unused_violator!
set +e
OUT="$(cd "$TMP/p1" && "$KY" check --target sysv_x64 main.asm 2>&1)"
RC=$?
set -e
if [ "$RC" -eq 0 ] || ! printf '%s\n' "$OUT" | grep -q 'unused_violator'; then
	printf '%s\n' "$OUT"
	echo "FAIL: sapphire check silently pruned unused_violator via [project] prune = true!"
	exit 1
fi
echo "PASS: sapphire check caught unused_violator despite [project] prune = true."

# Explicit `--prune` on CLI MUST still prune unused_violator during check
OUT_EXPLICIT="$(cd "$TMP/p1" && "$KY" check --target sysv_x64 --prune main.asm 2>&1)"
if ! printf '%s\n' "$OUT_EXPLICIT" | grep -q '1 proven, 0 violated, 0 unproven'; then
	printf '%s\n' "$OUT_EXPLICIT"
	echo "FAIL: explicit --prune on sapphire check did not prune unused_violator"
	exit 1
fi
echo "PASS: explicit sapphire check --prune still prunes unused routines."

# `sapphire build` MUST still inherit [project] prune = true
(cd "$TMP/p1" && "$KY" build --target sysv_x64 main.asm -o "$TMP/p1/pruned.bin")
(cd "$TMP/p1" && "$KY" build --target sysv_x64 --no-prune main.asm -o "$TMP/p1/unpruned.bin")
SZ_PRUNED=$(wc -c < "$TMP/p1/pruned.bin")
SZ_UNPRUNED=$(wc -c < "$TMP/p1/unpruned.bin")
if [ "$SZ_PRUNED" -ge "$SZ_UNPRUNED" ]; then
	echo "FAIL: sapphire build did not inherit [project] prune = true (pruned=$SZ_PRUNED, unpruned=$SZ_UNPRUNED)"
	exit 1
fi
echo "PASS: sapphire build still inherits [project] prune = true (${SZ_PRUNED}B < ${SZ_UNPRUNED}B)."

echo "=== 2. [check] max_steps in sapphire.toml + CLI --contract-steps override ==="
mkdir -p "$TMP/p2"
cat > "$TMP/p2/sapphire.toml" <<'EOF'
[project]
name = "p2"
targets = ["sysv_x64"]

[check]
max_steps = 2
EOF

cat > "$TMP/p2/steps.asm" <<'EOF'
org 0x400000

contract work_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_net 0
end

work_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = a0
		t0 += 1
		t0 += 2
		t0 += 3
		t0 += 4
		t0 += 5
		r0 := t0
		ret
	end
EOF

# With [check] max_steps = 2, work_fn should hit analysis step limit (UNPROVEN)
set +e
OUT_LOW="$(cd "$TMP/p2" && "$KY" check --target sysv_x64 steps.asm 2>&1)"
RC_LOW=$?
set -e
if [ "$RC_LOW" -eq 0 ] || ! printf '%s\n' "$OUT_LOW" | grep -q 'analysis step limit reached'; then
	printf '%s\n' "$OUT_LOW"
	echo "FAIL: [check] max_steps = 2 was not applied!"
	exit 1
fi
echo "PASS: [check] max_steps = 2 enforced by sapphire check."

# CLI --contract-steps 1024 overrides [check] max_steps = 2
OUT_OVR="$(cd "$TMP/p2" && "$KY" check --target sysv_x64 --contract-steps 1024 steps.asm 2>&1)"
if ! printf '%s\n' "$OUT_OVR" | grep -q '1 proven, 0 violated, 0 unproven'; then
	printf '%s\n' "$OUT_OVR"
	echo "FAIL: CLI --contract-steps did not override [check] max_steps!"
	exit 1
fi
echo "PASS: CLI --contract-steps overrides [check] max_steps."

# Underscore separator in max_steps = 65_536
cat > "$TMP/p2/sapphire.toml" <<'EOF'
[project]
name = "p2"
targets = ["sysv_x64"]

[check]
max_steps = 65_536
EOF
OUT_US="$(cd "$TMP/p2" && "$KY" check --target sysv_x64 steps.asm 2>&1)"
if ! printf '%s\n' "$OUT_US" | grep -q '1 proven, 0 violated, 0 unproven'; then
	printf '%s\n' "$OUT_US"
	echo "FAIL: [check] max_steps = 65_536 failed!"
	exit 1
fi
echo "PASS: [check] max_steps = 65_536 parsed and applied cleanly."

# Invalid max_steps = 0 rejected cleanly
cat > "$TMP/p2/sapphire.toml" <<'EOF'
[project]
name = "p2"
targets = ["sysv_x64"]

[check]
max_steps = 0
EOF
set +e
OUT_BAD="$(cd "$TMP/p2" && "$KY" check --target sysv_x64 steps.asm 2>&1)"
RC_BAD=$?
set -e
if [ "$RC_BAD" -eq 0 ] || ! printf '%s\n' "$OUT_BAD" | grep -q 'expected positive integer'; then
	printf '%s\n' "$OUT_BAD"
	echo "FAIL: invalid max_steps = 0 was not rejected!"
	exit 1
fi
echo "PASS: invalid [check] max_steps = 0 rejected cleanly."

echo "ALL check config tests PASSED!"
