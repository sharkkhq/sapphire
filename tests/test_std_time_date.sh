#!/usr/bin/env bash
# tests/test_std_time_date.sh — Issue #175 verification:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract, pin-safety, lint & fmt checks (0 findings)
#   - ./hydro check importing std/time/date.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * leap years (1900/2000/2024/2026) & days_in_month
#     * epoch 0, negative pre-1970 & BC dates, weekday_from_days
#     * ISO-8601 parse + format round-trip (UTC, ±HH:MM, .mmm, negative epoch_ms)
#     * RFC-2822 parse + format round-trip (GMT, GMT±HHMM, EST, trailing (UTC) comment)
#     * strict rejection of invalid dates (2026-02-31, 1900-02-29, 2026-13-01, etc.)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MOD="std/time/date.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_time_date.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/time/date.hydro" as date
EOF
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$ROOT/$MOD"; then
	echo "FAIL: $MOD contains OS syscall/svc/sys_trap"
	exit 1
fi
if grep -qE 'import\s+"[^"]*os/' "$ROOT/$MOD"; then
	echo "FAIL: $MOD imports Layer 2 OS module"
	exit 1
fi
echo "PASS: 0-byte import on all 6 ABIs; Layer 1 pure."

echo "=== 2. 6-ABI Check (--no-simd --pin-safe --lint --fmt --contracts --check-unemitted) ==="
out=$("$KY" check --target "$ALL_ABIS" --no-simd --pin-safe --lint --fmt --contracts --check-unemitted "$ROOT/$MOD" 2>&1)
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	summary=$(printf '%s\n' "$out" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if ! printf '%s\n' "$summary" | grep -q '0 violated, 0 unproven, 0 findings'; then
		echo "FAIL [$tgt]: $summary"
		printf '%s\n' "$out"
		exit 1
	fi
	echo "PASS [$tgt]: $summary"
done

echo "=== 3. Hydro FFI Check ==="
cat > "$TMP/hydro_imp.hydro" <<'EOF'
import "std/time/date.hydro" as date

function main(): i32
	return 0
end
EOF
hydro_out=$("$HYDRO" check "$TMP/hydro_imp.hydro" 2>&1)
if [ "$hydro_out" != "ok" ]; then
	echo "FAIL: ./hydro check returned: $hydro_out"
	exit 1
fi
echo "PASS: ./hydro check -> ok."

echo "=== 4. Dual-Arch Linux Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_date_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/time/date.hydro" as date

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t_ref @ abi.s0, buf @ abi.s1, cd @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1

		addr.near @buf, g_buf
		addr.near @cd, g_cd

		// 1. days_in_month: 1900-02=28, 2000-02=29, 2024-02=29, 2026-02=28, month 13=0
		movi @a0, 1900
		a1 = 2
		invoke date.days_in_month
		if r0 ~= 28 then
			a0 = 1
			invoke exit_with
		end
		movi @a0, 2000
		a1 = 2
		invoke date.days_in_month
		if r0 ~= 29 then
			a0 = 2
			invoke exit_with
		end
		movi @a0, 2024
		a1 = 2
		invoke date.days_in_month
		if r0 ~= 29 then
			a0 = 3
			invoke exit_with
		end
		movi @a0, 2026
		a1 = 2
		invoke date.days_in_month
		if r0 ~= 28 then
			a0 = 4
			invoke exit_with
		end
		movi @a0, 2026
		a1 = 13
		invoke date.days_in_month
		if r0 ~= 0 then
			a0 = 5
			invoke exit_with
		end

		// 2. days_from_civil & weekday_from_days: epoch 0 (1970-01-01 = Thu=4)
		movi @a0, 1970
		a1 = 1
		a2 = 1
		invoke date.days_from_civil
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end
		a0 = 0
		invoke date.weekday_from_days
		if r0 ~= 4 then
			a0 = 7
			invoke exit_with
		end

		// Pre-1970: 1969-12-31 = -1 (Wed=3)
		movi @a0, 1969
		a1 = 12
		a2 = 31
		invoke date.days_from_civil
		movi @t0, -1
		if r0 ~= t0 then
			a0 = 8
			invoke exit_with
		end
		movi @a0, -1
		invoke date.weekday_from_days
		if r0 ~= 3 then
			a0 = 9
			invoke exit_with
		end

		// BC year round-trip: -44-03-15
		movi @a0, -44
		a1 = 3
		a2 = 15
		invoke date.days_from_civil
		a0 := r0
		a1 := cd
		invoke date.civil_from_days
		t0 = mem64[cd + date.CivilDate.year]
		movi @t1, -44
		if t0 ~= t1 then
			a0 = 10
			invoke exit_with
		end
		t0 = mem32[cd + date.CivilDate.month]
		if t0 ~= 3 then
			a0 = 11
			invoke exit_with
		end
		t0 = mem32[cd + date.CivilDate.day]
		if t0 ~= 15 then
			a0 = 12
			invoke exit_with
		end

		// 3. parse_iso8601 epoch 0
		addr.near @a0, s_iso_epoch
		a1 = 24
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 13
			invoke exit_with
		end
		if r0 ~= 0 then
			a0 = 14
			invoke exit_with
		end

		// 4. ISO-8601 with .123ms + format_iso8601 round-trip
		addr.near @a0, s_iso_ms
		a1 = 24
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 15
			invoke exit_with
		end
		t_ref := r0

		a0 := t_ref
		a1 := buf
		a2 = 64
		invoke date.format_iso8601
		if r0 ~= 24 then
			a0 = 16
			invoke exit_with
		end
		a0 := buf
		a1 = 24
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 17
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 18
			invoke exit_with
		end

		// 5. ISO-8601 with ±HH:MM offset matches UTC
		addr.near @a0, s_iso_utc
		a1 = 20
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 19
			invoke exit_with
		end
		t_ref := r0

		addr.near @a0, s_iso_tz
		a1 = 25
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 20
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 21
			invoke exit_with
		end

		// 6. Negative pre-1970 epoch_ms (-500ms = 1969-12-31T23:59:59.500Z) round-trip
		addr.near @a0, s_iso_neg
		a1 = 24
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 22
			invoke exit_with
		end
		movi @t0, -500
		if r0 ~= t0 then
			a0 = 23
			invoke exit_with
		end
		movi @a0, -500
		a1 := buf
		a2 = 64
		invoke date.format_iso8601
		if r0 ~= 24 then
			a0 = 24
			invoke exit_with
		end
		a0 := buf
		a1 = 24
		invoke date.parse_iso8601
		if r1 == 0 then
			a0 = 25
			invoke exit_with
		end
		movi @t0, -500
		if r0 ~= t0 then
			a0 = 26
			invoke exit_with
		end

		// 7. Invalid ISO-8601 dates rejected
		addr.near @a0, s_bad_feb31
		a1 = 20
		invoke date.parse_iso8601
		if r1 ~= 0 then
			a0 = 27
			invoke exit_with
		end
		addr.near @a0, s_bad_1900
		a1 = 20
		invoke date.parse_iso8601
		if r1 ~= 0 then
			a0 = 28
			invoke exit_with
		end
		addr.near @a0, s_bad_mo13
		a1 = 20
		invoke date.parse_iso8601
		if r1 ~= 0 then
			a0 = 29
			invoke exit_with
		end

		// 8. RFC-2822: GMT, EST, GMT+0200 (UTC) all equal t_ref (2026-12-14T12:00:00Z)
		addr.near @a0, s_rfc_gmt
		a1 = 29
		invoke date.parse_rfc2822
		if r1 == 0 then
			a0 = 30
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 31
			invoke exit_with
		end

		addr.near @a0, s_rfc_est
		a1 = 29
		invoke date.parse_rfc2822
		if r1 == 0 then
			a0 = 32
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 33
			invoke exit_with
		end

		addr.near @a0, s_rfc_gmtoff
		a1 = 40
		invoke date.parse_rfc2822
		if r1 == 0 then
			a0 = 34
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 35
			invoke exit_with
		end

		// 9. format_rfc2822 round-trip
		a0 := t_ref
		a1 := buf
		a2 = 64
		invoke date.format_rfc2822
		if r0 ~= 29 then
			a0 = 36
			invoke exit_with
		end
		a0 := buf
		a1 = 29
		invoke date.parse_rfc2822
		if r1 == 0 then
			a0 = 37
			invoke exit_with
		end
		if r0 ~= t_ref then
			a0 = 38
			invoke exit_with
		end

		// Invalid RFC-2822 rejected
		addr.near @a0, s_rfc_bad
		a1 = 29
		invoke date.parse_rfc2822
		if r1 ~= 0 then
			a0 = 39
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit date.rodata
emit date.text

s_iso_epoch:  cstr "1970-01-01T00:00:00.000Z"
s_iso_ms:     cstr "2026-12-14T12:00:00.123Z"
s_iso_utc:    cstr "2026-12-14T12:00:00Z"
s_iso_tz:     cstr "2026-12-14T14:30:00+02:30"
s_iso_neg:    cstr "1969-12-31T23:59:59.500Z"
s_bad_feb31:  cstr "2026-02-31T00:00:00Z"
s_bad_1900:   cstr "1900-02-29T00:00:00Z"
s_bad_mo13:   cstr "2026-13-01T00:00:00Z"
s_rfc_gmt:    cstr "Mon, 14 Dec 2026 12:00:00 GMT"
s_rfc_est:    cstr "Mon, 14 Dec 2026 07:00:00 EST"
s_rfc_gmtoff: cstr "Mon, 14 Dec 2026 14:00:00 GMT+0200 (UTC)"
s_rfc_bad:    cstr "Tue, 31 Feb 2026 12:00:00 GMT"

_text_end:
align 4096

align 8
g_cd:  fill date.CivilDate.SIZE, 0
g_buf: fill 64, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_date_rt.asm" -o "$TMP/test_date_x64"
chmod +x "$TMP/test_date_x64"
run_x64 "$TMP/test_date_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_date_rt.asm" -o "$TMP/test_date_a64"
chmod +x "$TMP/test_date_a64"
run_a64 "$TMP/test_date_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/time/date.hydro (#175)"
