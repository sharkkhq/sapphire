#!/usr/bin/env bash
# Mechanical gate for EXE seam integrity:
#   - src/sapphire_exe.asm and tools/hydro/hydro_exe.asm build with --emit exe
#     and pass --contracts --failures-only on both sysv_x64 and aapcs64.
#   - Shared portable helpers are centralized (no hand-mirrored duplicates)
#     between sys.asm / os_ruby.asm via sys_common.asm.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
cd "$ROOT"
if [ "${SAPPHIRE#/}" = "$SAPPHIRE" ]; then
	SAPPHIRE="$ROOT/${SAPPHIRE#./}"
fi

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_exe_seams.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. EXE1 build & contract check (sysv_x64 + aapcs64) ==="
for src in src/sapphire_exe.asm tools/hydro/hydro_exe.asm; do
	stem="$(basename "$src" .asm)"
	for tgt in sysv_x64 aapcs64; do
		out="$TMP/${stem}_${tgt}.exe"
		"$SAPPHIRE" build --target "$tgt" --emit exe "$src" -o "$out"
		if [ ! -s "$out" ]; then
			echo "FAIL: empty EXE1 output for $src ($tgt)"
			exit 1
		fi
		# direct-match-dispatch is an orthogonal style advisor already present in src/*.asm.
		rc=0
		check_out="$("$SAPPHIRE" check --target "$tgt" --emit exe --contracts --failures-only -H direct-match-dispatch "$src" 2>&1)" || rc=$?
		if [ "$rc" -ne 0 ] || ! printf '%s\n' "$check_out" | grep -qE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$'; then
			printf '%s\n' "$check_out"
			echo "FAIL: contracts failed for $src ($tgt) (rc=$rc)"
			exit 1
		fi
		summary="$(printf '%s\n' "$check_out" | grep 'check summary:' | tail -n 1)"
		echo "  PASS: $src ($tgt) build+contracts -> $summary"
	done
done

echo "=== 2. Structural anti-mirror seam guard ==="
for seam in tools/hydro/sys.asm tools/hydro/os_ruby.asm; do
	if ! grep -q 'include once "sys_common.asm"' "$seam"; then
		echo "FAIL: $seam does not include once \"sys_common.asm\""
		exit 1
	fi
	for dup in '^diag_err:' '^out_u64:' '^write_cstr:' '^write_u64_fd:' '^alloc:' '^init_tables:' '^grow_out:' '^out_bytes:' '^out_cstr:' '^out_json_str:' '^out_json_cstr:' '^out_ch:' '^out_i64:' '^out_nl:' '^strlen:' '^streq_slice:' '^streq_cstr:'; do
		if grep -qE "$dup" "$seam"; then
			echo "FAIL: $seam still duplicates shared helper matching $dup (must live in sys_common.asm)"
			exit 1
		fi
	done
done
if ! grep -q 'mov @rem, rdx' tools/hydro/sys_common.asm; then
	echo "FAIL: tools/hydro/sys_common.asm missing Win64-safe explicit div remainder capture"
	exit 1
fi
for seam in src/sapphire.asm src/os_ruby.asm; do
	if ! grep -q 'include once "abi_profiles.asm"' "$seam" || grep -qE '^(abi_name_tbl|abi_canon_tbl|lookup_abi_tag):' "$seam"; then
		echo "FAIL: $seam must use the shared ABI registry"
		exit 1
	fi
	if ! grep -q 'include once "state.asm"' "$seam"; then
		echo "FAIL: $seam does not include once \"state.asm\""
		exit 1
	fi
	if grep -qE '^struct State\b' "$seam"; then
		echo "FAIL: $seam duplicates struct State (must live only in src/state.asm)"
		exit 1
	fi
done
for seam in src/sys.asm src/os_ruby.asm; do
	if ! grep -q 'include once "src/sys_common.asm"' "$seam"; then
		echo "FAIL: $seam does not include once \"src/sys_common.asm\""
		exit 1
	fi
	for dup in '^solver_proc_init:' '^strlen:' '^strcmp:' '^streq:' '^strcaseeq:' '^is_valid_ident:' '^parse_u64:' '^parse_i64:' '^i128_fits_signed:' '^i128_fits_unsigned:' '^semver_caret_matches:'; do
		if grep -qE "$dup" "$seam"; then
			echo "FAIL: $seam still duplicates shared helper matching $dup (must live in src/sys_common.asm)"
			exit 1
		fi
	done
done
echo "PASS: structural seams verified (sys_common.asm shared, no mirrored helpers)."
echo "PASS: all EXE seam checks passed."
