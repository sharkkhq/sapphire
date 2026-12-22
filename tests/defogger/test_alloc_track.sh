#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc.XXXXXX")"
trap 'rm -rf "${TMP}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
contains() { grep -Fq -- "$2" <<< "$1" || fail "$3 (missing '$2')"; }

if [[ ! -x "${DEFOGGER}" ]]; then
	make -s defogger
fi

build_fixture() {
	local bits="$1"
	local out="${TMP}/alloc${bits}"
	local flags="-O0 -g -fno-omit-frame-pointer ${link_flags:--fno-pie -no-pie}"
	if [[ "${bits}" == 32 ]]; then flags+=" -m32"; fi
	gcc ${flags} "${ROOT}/tests/defogger/fixtures/cpu/alloc_live.c" -o "${out}"
	{ echo '## Symbols'; nm -n "${out}" | awk 'NF >= 3 { print "0x" $1, $3 }'; echo '## End'; } > "${TMP}/alloc${bits}.map"
	echo "${out}"
}

run_log() {
	local bits="$1" bin="$2"
	local out
	out="$("${DEFOGGER}" live -m "${TMP}/alloc${bits}.map" \
		-e "run ${bin}" \
		-e 'allocation add alloc fixture_alloc arg=0' \
		-e 'allocation add free fixture_free' \
		-e 'allocation add reserve fixture_reserve' \
		-e 'allocation add commit fixture_commit fail=nonzero' \
		-e 'allocation add reserve fixture_map fail=map_failed' \
		-e 'allocation fail invalid' \
		-e 'allocation fail log' \
		-e 'allocation start' \
		-e c \
		-e 'allocation stop' \
		-e 'allocation report' \
		-e quit)"
	contains "${out}" "error: invalid allocation tracking command or argument" "${bits}-bit invalid policy rejected"
	contains "${out}" "allocation failure:" "${bits}-bit reserve failure logged"
	contains "${out}" "#0 0x" "${bits}-bit failure includes shared backtrace"
	contains "${out}" "(logged; continuing)" "${bits}-bit log continues"
	contains "${out}" "caller=0x" "${bits}-bit grouped report has caller records"
	contains "${out}" " count=1 bytes=48" "${bits}-bit report preserves caller bytes"
	contains "${out}" " count=1 bytes=32" "${bits}-bit report groups live callers"
	[[ "$(grep -c '^caller=' <<< "${out}")" == 2 ]] || fail "${bits}-bit report must have two caller groups"
	contains "${out}" "exited with code 0" "${bits}-bit fixture completed"
}

BIN64="$(build_fixture 64)"
run_log 64 "${BIN64}"

BIN32="$(build_fixture 32)"
run_log 32 "${BIN32}"

OUT_ABI32="$("${DEFOGGER}" live -m "${TMP}/alloc32.map" \
	-e "run ${BIN32}" \
	-e 'allocation add reserve fixture_map fail=map_failed' \
	-e 'allocation add alloc fixture_arg8 arg=7' \
	-e 'allocation fail log' \
	-e 'allocation start' \
	-e c \
	-e 'allocation report' \
	-e quit)"
contains "${OUT_ABI32}" "allocation failure:" "32-bit MAP_FAILED failure detected"
contains "${OUT_ABI32}" " count=1 bytes=32" "32-bit cdecl arg index 7 tracked"

RESERVE_ADDR="$(nm -n "${BIN64}" | awk '$3=="fixture_reserve"{print $1}')"
OUT_STOP="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e "allocation add reserve 0x${RESERVE_ADDR}" \
	-e 'allocation fail stop' \
	-e 'allocation start' \
	-e c \
	-e 'allocation report' \
	-e c \
	-e quit)"
contains "${OUT_STOP}" "allocation failure:" "stop policy reports failure"
contains "${OUT_STOP}" "(stopping)" "stop policy stops"
contains "${OUT_STOP}" "hit breakpoint" "stop is a normal breakpoint stop"
contains "${OUT_STOP}" "exited with code 0" "stop session resumes"

CALLER_B="$(nm -n "${BIN64}" | awk '$3=="caller_b"{print $1}')"
OUT_BP="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'break caller_b' \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e c \
	-e regs \
	-e 'info break' \
	-e 'allocation stop' \
	-e c \
	-e quit)"
contains "${OUT_BP}" "hit breakpoint 1 at 0x${CALLER_B}" "ordinary breakpoint preserved during tracking"
contains "${OUT_BP}" "allocation tracking stopped" "tracking can be disarmed while stopped"
if grep -Fq '#3 sw ' <<< "${OUT_BP}"; then fail "completed allocation left a stale return breakpoint"; fi
if grep -Fq 'tp_id=2 hit=2' <<< "${OUT_BP}"; then fail "endpoint remained active after allocation stop"; fi
contains "${OUT_BP}" "exited with code 0" "target exits after tracker disarm"

OUT_COLLIDE="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'break fixture_alloc' \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e 'info break' \
	-e kill)"
contains "${OUT_COLLIDE}" "endpoint already has a debugger breakpoint" "tracker refuses user breakpoint ownership"
[[ "$(grep -c '#1 sw ' <<< "${OUT_COLLIDE}")" == 1 ]] || fail "user breakpoint lost during failed tracker start"
if grep -Fq "#2 sw " <<< "${OUT_COLLIDE}"; then fail "tracker partially armed after breakpoint collision"; fi

OUT_TP_COLLIDE="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'tracepoint fixture_alloc do "continue"' \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e 'info break' \
	-e kill)"
contains "${OUT_TP_COLLIDE}" "endpoint already has a debugger breakpoint" "tracker refuses existing tracepoint ownership"
[[ "$(grep -c '#1 sw ' <<< "${OUT_TP_COLLIDE}")" == 1 ]] || fail "user tracepoint lost during failed tracker start"

OUT_RECUR="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'allocation add alloc recursive_alloc' \
	-e 'allocation start' \
	-e c \
	-e 'allocation report' \
	-e kill)"
contains "${OUT_RECUR}" "pending=0" "recursive return sites drain all pending calls"
contains "${OUT_RECUR}" "exited with code 0" "recursive allocation session completes"

OUT_ACTIVE="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e 'allocation add free fixture_free' \
	-e kill)"
contains "${OUT_ACTIVE}" "locked while active" "active configuration is rejected"

OUT_RESTART="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e c \
	-e 'allocation report' \
	-e "run ${BIN64}" \
	-e 'allocation report' \
	-e kill)"
[[ "$(grep -c 'live allocations grouped by caller:' <<< "${OUT_RESTART}")" == 2 ]] || fail "new run did not preserve previous report"
[[ "$(grep -c ' count=1 bytes=48' <<< "${OUT_RESTART}")" == 2 ]] || fail "new run replaced or lost completed report"

OUT_RESET="$("${DEFOGGER}" live -m "${TMP}/alloc64.map" \
	-e "run ${BIN64}" \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e c \
	-e 'allocation reset' \
	-e 'allocation report' \
	-e "run ${BIN64}" \
	-e 'allocation add alloc fixture_alloc' \
	-e 'allocation start' \
	-e kill)"
contains "${OUT_RESET}" "no live allocations" "reset frees records and indexes"
contains "${OUT_RESET}" "allocation endpoint" "reset restores resolver/bindings"

# Only dynamic exports survive stripping. The wrapper tail-jumps to another
# tracked allocator: one physical return must retire both entry hits.
cat > "$TMP/wrapper.c" <<'C'
#include <stdint.h>
static unsigned char object;
__attribute__((noinline)) void *inner(uintptr_t n) { return n ? &object : 0; }
__attribute__((naked,noinline)) void *outer(uintptr_t n) { __asm__("jmp inner"); }
__attribute__((noinline)) void finish_window(void) {}
int main(void) { outer(47); finish_window(); return 0; }
C
for bits in 64 32; do
	cc -m"$bits" -O0 -rdynamic -s -fPIE -pie "$TMP/wrapper.c" -o "$TMP/wrapper"
	{ echo '## Symbols'; nm -D --defined-only "$TMP/wrapper" | awk '$2=="T"{print "0x"$1,$3}'; echo '## End'; } > "$TMP/export.map"
	OUT="$("$DEFOGGER" live -m "$TMP/export.map" -e "run $TMP/wrapper" \
		-e 'break finish_window' -e 'allocation add alloc inner fail=nonzero' \
		-e 'allocation add alloc outer' -e 'allocation add alloc outer' \
		-e 'allocation add alloc inner' -e 'allocation start' -e 'allocation start' \
		-e 'disable 2' -e 'delete 2' -e c -e 'allocation report' \
		-e 'allocation stop' -e 'allocation start' -e 'allocation report' -e c -e quit)"
	contains "$OUT" ' count=1 bytes=47' "tail call counted exactly once"
	contains "$OUT" 'pending=0 live=1 dropped=0' "tail call retired while target still alive"
	contains "$OUT" 'pending=0 live=0 dropped=0' "new allocation window clears previous report"
	contains "$OUT" 'exited with code 0' "stripped PIE with dynamic exports"
	if grep -q 'tp_id=' <<< "$OUT"; then fail 'profiler emitted ordinary tracepoint logs'; fi
done

link_flags='-fPIE -pie'
for bits in 64 32; do run_log "$bits" "$(build_fixture "$bits")"; done
bash "$ROOT/tests/defogger/test_alloc_track_attach.sh"
bash "$ROOT/tests/defogger/test_alloc_track_scale.sh"
bash "$ROOT/tests/defogger/test_alloc_track_features.sh"
bash "$ROOT/tests/defogger/test_alloc_track_cost.sh"
echo "PASS: allocation tracking live execution (x86-64, x86-32, stop/log, ownership, normal breakpoint)"
