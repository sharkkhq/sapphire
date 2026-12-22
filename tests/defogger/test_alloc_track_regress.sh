#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc-regress.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
contains() { grep -Fq -- "$2" <<< "$1" || fail "$3 (missing '$2')"; }

if [[ ! -x "${DEFOGGER}" ]]; then
	make -s defogger
fi

build_regress() {
	local bits="$1"
	local out="${TMP}/regress${bits}"
	local flags="-O0 -g -fno-omit-frame-pointer -fno-pie -no-pie"
	if [[ "${bits}" == 32 ]]; then flags+=" -m32"; fi
	gcc ${flags} "${ROOT}/tests/defogger/fixtures/cpu/alloc_regress.c" -o "${out}"
	{ echo '## Symbols'; nm -n "${out}" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${out}.map"
}

run_case() {
	local bits="$1" scenario="$2"
	shift 2
	local out
	out="$("${DEFOGGER}" live -m "${TMP}/regress${bits}.map" \
		-e "run ${TMP}/regress${bits} ${scenario}" \
		"$@" \
		-e quit)"
	printf '%s' "${out}"
}

build_regress 64
build_regress 32

# 1. realloc(non-null, 0) frees returning NULL, including below minimum.
for bits in 64 32; do
	out="$(run_case "${bits}" zero \
		-e 'allocation add alloc reg_alloc' \
		-e 'allocation add realloc reg_realloc' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report')"
	contains "${out}" "exited with code 0" "${bits}-bit realloc-zero fixture exited"
	contains "${out}" "no live allocations" "${bits}-bit realloc-zero clears old block"
	contains "${out}" "live=0 dropped=0 failures=0" "${bits}-bit realloc-zero is not a failure"
	if grep -Fq 'allocation failure:' <<< "${out}"; then
		fail "${bits}-bit realloc(non-null, 0) was reported as a failure"
	fi

	out="$(run_case "${bits}" zero \
		-e 'allocation add alloc reg_alloc' \
		-e 'allocation add realloc reg_realloc' \
		-e 'allocation min 64' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report')"
	contains "${out}" "live=0 dropped=0 failures=0" "${bits}-bit below-min realloc-zero is not a failure"
	if grep -Fq 'allocation failure:' <<< "${out}"; then
		fail "${bits}-bit below-min realloc(non-null, 0) was reported as a failure"
	fi
done

# 2. Moving realloc must not remove a new generation reused at the old address.
for bits in 64 32; do
	out="$(run_case "${bits}" reuse \
		-e 'allocation add alloc reg_alloc' \
		-e 'allocation add free reg_free' \
		-e 'allocation add realloc reg_realloc' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report')"
	contains "${out}" "live=2 dropped=0 failures=0" "${bits}-bit reused generation survives moving realloc"
	contains "${out}" "count=1 bytes=16" "${bits}-bit reused old-address generation retained"
	contains "${out}" "count=1 bytes=999" "${bits}-bit moved block retained"
done

# 3. 128-bit caller total overflow preserves existing totals and drops the record.
out="$(run_case 64 overflow \
	-e 'allocation add calloc reg_calloc' \
	-e 'allocation fail log' \
	-e 'allocation start' \
	-e c \
	-e 'allocation stop' \
	-e 'allocation report')"
contains "${out}" "live=1 dropped=1 failures=0 storage_errors=0" "caller total overflow drops one record"
contains "${out}" "count=1 bytes=340282366920938463426481119284349108225" "existing caller total preserved on overflow"
contains "${out}" "caller total overflow" "caller total overflow reported"
contains "${out}" "exited with code 0" "overflow fixture exited"

# 4. Repeated alloc/free cycles and failures keep working with interned names.
for bits in 64 32; do
	out="$(run_case "${bits}" cycles \
		-e 'allocation add alloc reg_alloc' \
		-e 'allocation add free reg_free' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report')"
	contains "${out}" "live=0 dropped=0 failures=200" "${bits}-bit repeated cycles and failures counted"
	contains "${out}" "no live allocations" "${bits}-bit repeated cycles drain live set"
	[[ "$(grep -c 'allocation failure:' <<< "${out}")" == 200 ]] \
		|| fail "${bits}-bit repeated failures did not emit one report each"
done

# 5. dlclose + dlopen at the same address revalidates the new caller's module.
lib_src="${ROOT}/tests/defogger/fixtures/cpu/alloc_dlmod.c"
gcc -O0 -g -fPIC -shared -fno-omit-frame-pointer "${lib_src}" -o "${TMP}/liba.so"
gcc -O0 -g -fPIC -shared -fno-omit-frame-pointer "${lib_src}" -o "${TMP}/libb.so"
gcc -O0 -g -rdynamic -fno-omit-frame-pointer -fno-pie -no-pie -ldl \
	"${ROOT}/tests/defogger/fixtures/cpu/alloc_dlclose.c" -o "${TMP}/dlclose"
{ echo '## Symbols'; nm -n "${TMP}/dlclose" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${TMP}/dlclose.map"
out="$("${DEFOGGER}" live -m "${TMP}/dlclose.map" \
	-e "run ${TMP}/dlclose ${TMP}/liba.so ${TMP}/libb.so ${TMP}/addrs" \
	-e 'allocation add alloc tracked_alloc' \
	-e 'allocation add free tracked_free' \
	-e 'allocation fail log' \
	-e 'allocation start' \
	-e c \
	-e 'allocation stop' \
	-e 'allocation report' \
	-e quit)"
contains "${out}" "exited with code 0" "dlclose fixture exited"
contains "${out}" "live=1 dropped=0 failures=0" "dlclose revalidation live count"
contains "${out}" "count=1 bytes=48" "dlclose new allocation retained"
contains "${out}" "(libb.so+0x" "new module identity used after same-address dlclose"
if grep -Fq '(liba.so+0x' <<< "${out}"; then
	fail "stale liba.so identity remained after dlclose"
fi
read -r addr_a addr_b < "${TMP}/addrs"
if [[ "${addr_a}" != "${addr_b}" ]]; then
	fail "dlclose fixture did not reuse the same module address (${addr_a} vs ${addr_b})"
fi

# 6. Overflowing min/arg values are rejected before mutating configuration.
out="$("${DEFOGGER}" live -m "${TMP}/regress64.map" \
	-e "run ${TMP}/regress64 zero" \
	-e 'allocation min 32' \
	-e 'allocation min 18446744073709551616' \
	-e 'allocation min 0x10000000000000000' \
	-e 'allocation add alloc reg_alloc arg=18446744073709551616' \
	-e 'allocation add alloc reg_alloc arg=0x10000000000000000' \
	-e 'allocation start' \
	-e kill)"
contains "${out}" "allocation minimum size 32" "valid minimum retained"
[[ "$(grep -c 'error: invalid allocation tracking command or argument' <<< "${out}")" == 5 ]] \
	|| fail "overflowing min/arg values were not all rejected"
contains "${out}" "error: allocation tracking has no endpoints" "rejected arg= endpoints were not added"
if grep -Fq 'allocation endpoint ' <<< "${out}"; then
	fail "rejected arg= endpoint mutated configuration"
fi
out="$("${DEFOGGER}" live -m "${TMP}/regress64.map" \
	-e 'allocation min 18446744073709551615' \
	-e 'allocation min 0xffffffffffffffff' \
	-e quit)"
[[ "$(grep -c 'allocation minimum size 18446744073709551615' <<< "${out}")" == 2 ]] \
	|| fail "maximum 64-bit minimum was rejected"

# Overflowing minimum must not replace an existing valid minimum.
gcc -O0 -g -fno-omit-frame-pointer -fno-pie -no-pie \
	"${ROOT}/tests/defogger/fixtures/cpu/alloc_min.c" -o "${TMP}/min64"
{ echo '## Symbols'; nm -n "${TMP}/min64" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${TMP}/min64.map"
out="$("${DEFOGGER}" live -m "${TMP}/min64.map" \
	-e "run ${TMP}/min64" \
	-e 'allocation add alloc min_alloc' \
	-e 'allocation add realloc min_realloc' \
	-e 'allocation min 32' \
	-e 'allocation min 18446744073709551616' \
	-e 'allocation fail log' \
	-e 'allocation start' \
	-e c \
	-e 'allocation stop' \
	-e 'allocation report' \
	-e quit)"
contains "${out}" "live=1 dropped=0 failures=1" "overflowing minimum did not change filter"
contains "${out}" "count=1 bytes=64" "valid minimum still filters small allocations"
contains "${out}" "error: invalid allocation tracking command or argument" "overflowing minimum rejected"

echo "PASS: allocation regressions (realloc zero, generation reuse, caller overflow, cycles, dlclose identity, checked parsing)"
