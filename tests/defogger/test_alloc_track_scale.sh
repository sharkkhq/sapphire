#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc-scale.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
contains() { grep -Fq -- "$2" <<< "$1" || fail "$3 (missing '$2')"; }

{
	cat <<'EOF'
#include <stdint.h>
#define CALLERS 300
#define ALLOCS 5000
static unsigned char slots[ALLOCS];
static unsigned int next_slot;
static void *live[ALLOCS];
__attribute__((noinline)) void *scale_alloc(uintptr_t size) { (void)size; if (next_slot >= ALLOCS) return 0; return &slots[next_slot++]; }
EOF
	for i in $(seq 0 299); do echo "__attribute__((noinline)) static void *caller_${i}(void) { return scale_alloc(1); }"; done
	echo 'typedef void *(*caller_fn)(void);'
	echo 'static caller_fn callers[CALLERS] = {'
	for i in $(seq 0 299); do echo "caller_${i},"; done
	echo '};'
	cat <<'EOF'
int main(void) {
	for (unsigned int i = 0; i < ALLOCS; ++i) live[i] = callers[i % CALLERS]();
	return 0;
}
EOF
} > "${TMP}/scale.c"

gcc -O0 -g -fno-omit-frame-pointer -fno-pie -no-pie "${TMP}/scale.c" -o "${TMP}/scale"
{ echo '## Symbols'; nm -n "${TMP}/scale" | awk 'NF>=3{print "0x"$1,$3}'; echo '## End'; } > "${TMP}/scale.map"
OUT="$("${DEFOGGER}" live -m "${TMP}/scale.map" \
	-e "run ${TMP}/scale" \
	-e 'allocation add alloc scale_alloc' \
	-e 'allocation start' \
	-e c \
	-e 'allocation stop' \
	-e 'allocation report' \
	-e quit)"
if ! grep -Fq -- " live=5000 " <<< "${OUT}"; then echo "${OUT}" >&2; fail "5000 live records retained"; fi
contains "${OUT}" " storage_errors=0" "tracker storage did not overflow"
CALLER_GROUP_COUNT="$(awk '/^caller=/{n++} END{print n+0}' <<< "${OUT}")"
[[ "${CALLER_GROUP_COUNT}" == "300" ]] || fail "expected 300 caller groups, got ${CALLER_GROUP_COUNT}"
contains "${OUT}" "exited with code 0" "scale fixture exited"

POOL_ARGS=(-m "${TMP}/scale.map" -e "run ${TMP}/scale")
for i in $(seq 0 63); do POOL_ARGS+=(-e "break caller_${i}"); done
POOL_ARGS+=(-e 'allocation add alloc scale_alloc' -e 'allocation start' -e 'info break' -e kill)
POOL_OUT="$("${DEFOGGER}" "${POOL_ARGS[@]}")"
contains "${POOL_OUT}" "breakpoint pool exhausted" "inherent debugger breakpoint pool is explicit"
if grep -Fq '#65 sw ' <<< "${POOL_OUT}"; then fail "tracker partially armed after breakpoint pool exhaustion"; fi

echo "PASS: allocation tracker scales beyond 4096 live records and 256 callers"
