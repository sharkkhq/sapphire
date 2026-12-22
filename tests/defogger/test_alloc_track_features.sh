#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc-features.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
contains() { grep -Fq -- "$2" <<< "$1" || fail "$3 (missing '$2')"; }

if [[ ! -x "${DEFOGGER}" ]]; then
	make -s defogger
fi

build_fixture() {
	local src="$1" name="$2" bits="$3"
	local out="${TMP}/${name}${bits}"
	local flags="-O0 -g -fno-omit-frame-pointer -fno-pie -no-pie"
	if [[ "${bits}" == 32 ]]; then flags+=" -m32"; fi
	gcc ${flags} "${ROOT}/tests/defogger/fixtures/cpu/${src}" -o "${out}"
	{ echo '## Symbols'; nm -n "${out}" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${out}.map"
}

check_descending() {
	local out="$1" label="$2"
	awk '/^caller=/{ if (match($0, / bytes=[0-9]+/)) { b=substr($0, RSTART+7, RLENGTH-7)+0; if (b > prev && seen) exit 1; prev=b; seen=1 } } END{ if (!seen) exit 1 }' <<< "${out}" \
		|| fail "${label}: report rows are not sorted by descending bytes"
}

run_ops() {
	local bits="$1"
	build_fixture alloc_ops.c ops "${bits}"
	local out
	out="$("${DEFOGGER}" live -m "${TMP}/ops${bits}.map" \
		-e "run ${TMP}/ops${bits}" \
		-e 'allocation add alloc op_alloc' \
		-e 'allocation add free op_free' \
		-e 'allocation add realloc op_realloc' \
		-e 'allocation add calloc op_calloc' \
		-e 'allocation add calloc op_calloc_wide' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report' \
		-e quit)"
	local huge_product="36893488147419103230"
	if [[ "${bits}" == 32 ]]; then huge_product="8589934590"; fi
	contains "${out}" "exited with code 0" "${bits}-bit ops fixture exited"
	contains "${out}" "allocation failure: caller=" "${bits}-bit failure reported"
	contains "${out}" " bytes=128" "${bits}-bit realloc failure reports requested bytes"
	contains "${out}" " bytes=${huge_product}" "${bits}-bit calloc overflow reports full requested bytes"
	contains "${out}" "count=1 bytes=80" "${bits}-bit same-pointer realloc keeps one 80-byte record"
	contains "${out}" "count=1 bytes=96" "${bits}-bit caller_c retained"
	contains "${out}" "count=1 bytes=48" "${bits}-bit caller_b survives realloc failure"
	contains "${out}" "count=1 bytes=16" "${bits}-bit caller_d retained"
	contains "${out}" "count=1 bytes=${huge_product}" "${bits}-bit wide calloc tracked with exact 128-bit bytes"
	contains "${out}" "live=6 dropped=0 failures=2" "${bits}-bit exact live and failure counts"
	# The moved block's original 16-byte caller must be gone; caller_d is the
	# only 16-byte caller left.
	[[ "$(grep -c 'count=1 bytes=16' <<< "${out}")" == 1 ]] || fail "${bits}-bit moving realloc left stale caller"
	# Identity is cached while the target is alive and survives exit.
	[[ "$(grep -cE '^caller=0x[0-9a-f]+ \(ops[0-9]+\+0x[0-9a-f]+\) count=' <<< "${out}")" == 6 ]] \
		|| fail "${bits}-bit report lacks cached module+offset identities"
	check_descending "${out}" "${bits}-bit ops"
	# One realloc failure and one overflowing calloc failure were reported.
	[[ "$(grep -c 'allocation failure:' <<< "${out}")" == 2 ]] || fail "${bits}-bit unexpected failure count"
}

run_ops 64
run_ops 32

run_min() {
	local bits="$1"
	build_fixture alloc_min.c min "${bits}"
	local out
	out="$("${DEFOGGER}" live -m "${TMP}/min${bits}.map" \
		-e "run ${TMP}/min${bits}" \
		-e 'allocation add alloc min_alloc' \
		-e 'allocation add realloc min_realloc' \
		-e 'allocation min 32' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e 'allocation min 64' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report' \
		-e quit)"
	contains "${out}" "allocation minimum size 32" "${bits}-bit min reported"
	contains "${out}" "locked while active" "${bits}-bit min locked during active tracking"
	contains "${out}" "live=1 dropped=0 failures=1" "${bits}-bit min filters small allocations and shrinks"
	contains "${out}" "count=1 bytes=64" "${bits}-bit exact threshold allocation retained"
	if [[ "${bits}" == 32 ]]; then
		contains "${out}" " bytes=4294967295" "${bits}-bit large 32-bit failure reports bytes"
	else
		contains "${out}" " bytes=18446744073709551615" "${bits}-bit large failure reports bytes"
	fi
	[[ "$(grep -c '^caller=' <<< "${out}")" == 1 ]] || fail "${bits}-bit min report should have one caller"
	check_descending "${out}" "${bits}-bit min"
}

# The failure line for a below-min allocation is not emitted; the only failure
# in this fixture requests UINTPTR_MAX and is above the threshold.
run_min 64
run_min 32

bash "${ROOT}/tests/defogger/test_alloc_track_regress.sh"
echo "PASS: realloc, calloc, overflow, failure bytes, min size, sorting and cached module identities (x86-64, x86-32)"
