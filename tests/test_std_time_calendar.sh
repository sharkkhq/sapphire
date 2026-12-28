#!/usr/bin/env bash
# tests/test_std_time_calendar.sh — Unit 1 (Milestone U3) verification:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract, pin-safety, lint & fmt checks (0 findings)
#   - ./hydro check importing std/time/calendar.hydro
#   - Dual-arch (sysv_x64 + aapcs64) runtime tests:
#     * parse_id (all 16 canonical names + aliases + case-insensitivity + invalid)
#     * parse_era (all eras across calendars + ERA_NONE + ERA_INVALID)
#     * Known reference dates across all 16 calendars (1970-01-01, 2000-02-29,
#       2019-04-30 Heisei 31, 2019-05-01 Reiwa 1, 2023-03-24 Chinese M02L,
#       2024-02-27 Hebrew 5784 M05L, 2024-04-10 Umm al-Qura 1445-10-01 / Persian 1403 / Indian 1946,
#       Coptic/Ethiopic/Ethioaa 13-month years, Buddhist +543, ROC -1911)
#     * Round-trip epoch_to_fields -> fields_to_epoch == epoch across ALL 16 calendars
#       on 8 diverse dates (1900, 1970, 2000, 2023, 2024, 2050, plus Metonic fallback ~3065)
#       using both ordinal month and monthCode (mc_num/mc_leap) and era/era_year!
#     * Reject vs constrain mode tests + error code checks (CAL_ERR_TYPE, CAL_ERR_RANGE)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
MOD="std/time/calendar.hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_time_calendar.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/time/calendar.hydro" as cal
EOF
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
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

echo "=== 2. 6-ABI Check (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
out=$("$KY" check --target "$ALL_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$MOD" 2>&1)
for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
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
import "std/time/calendar.hydro" as cal

function main(): i32
	local id: u32 = cal.parse_id("iso8601", 7)
	if id ~= cal.CAL_ISO8601 then return 1 end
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
cat > "$TMP/test_cal_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/time/date.hydro" as date
import "std/time/calendar.hydro" as cal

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

// Helper: zero out InputFields at abi.arg0
contract zero_inp
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

zero_inp:
	do
		let p @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = 0
		while t1 <u cal.InputFields.SIZE do
			mem64[p + t1] = t0
			t1 += 8
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let df @ abi.s0, inp @ abi.s1, cid @ abi.s2, idx @ abi.s3, ep @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		addr @df, g_df
		addr @inp, g_inp

		// ---- 1. parse_id: all 16 canonical IDs + aliases + case-insensitive + invalid ----
		addr @a0, s_iso
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISO8601 then
			a0 = 1
			invoke exit_with
		end

		addr @a0, s_iso_up
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISO8601 then
			a0 = 2
			invoke exit_with
		end

		addr @a0, s_greg
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_GREGORY then
			a0 = 3
			invoke exit_with
		end

		addr @a0, s_budd
		a1 = 8
		invoke cal.parse_id
		if r0 ~= cal.CAL_BUDDHIST then
			a0 = 4
			invoke exit_with
		end

		addr @a0, s_roc
		a1 = 3
		invoke cal.parse_id
		if r0 ~= cal.CAL_ROC then
			a0 = 5
			invoke exit_with
		end

		addr @a0, s_jp
		a1 = 8
		invoke cal.parse_id
		if r0 ~= cal.CAL_JAPANESE then
			a0 = 6
			invoke exit_with
		end

		addr @a0, s_cop
		a1 = 6
		invoke cal.parse_id
		if r0 ~= cal.CAL_COPTIC then
			a0 = 7
			invoke exit_with
		end

		addr @a0, s_eaa
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_ETHIOAA then
			a0 = 8
			invoke exit_with
		end

		addr @a0, s_eaa_alias
		a1 = 19
		invoke cal.parse_id
		if r0 ~= cal.CAL_ETHIOAA then
			a0 = 9
			invoke exit_with
		end

		addr @a0, s_eth
		a1 = 8
		invoke cal.parse_id
		if r0 ~= cal.CAL_ETHIOPIC then
			a0 = 10
			invoke exit_with
		end

		addr @a0, s_per
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_PERSIAN then
			a0 = 11
			invoke exit_with
		end

		addr @a0, s_ind
		a1 = 6
		invoke cal.parse_id
		if r0 ~= cal.CAL_INDIAN then
			a0 = 12
			invoke exit_with
		end

		addr @a0, s_iciv
		a1 = 13
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISLAMIC_CIVIL then
			a0 = 13
			invoke exit_with
		end

		addr @a0, s_iciv_alias
		a1 = 8
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISLAMIC_CIVIL then
			a0 = 14
			invoke exit_with
		end

		addr @a0, s_itbla
		a1 = 12
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISLAMIC_TBLA then
			a0 = 15
			invoke exit_with
		end

		addr @a0, s_iumal
		a1 = 16
		invoke cal.parse_id
		if r0 ~= cal.CAL_ISLAMIC_UMALQURA then
			a0 = 16
			invoke exit_with
		end

		addr @a0, s_heb
		a1 = 6
		invoke cal.parse_id
		if r0 ~= cal.CAL_HEBREW then
			a0 = 17
			invoke exit_with
		end

		addr @a0, s_chi
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_CHINESE then
			a0 = 18
			invoke exit_with
		end

		addr @a0, s_dan
		a1 = 5
		invoke cal.parse_id
		if r0 ~= cal.CAL_DANGI then
			a0 = 19
			invoke exit_with
		end

		addr @a0, s_bad
		a1 = 7
		invoke cal.parse_id
		if r0 ~= cal.CAL_INVALID then
			a0 = 20
			invoke exit_with
		end

		// ---- 2. parse_era checks ----
		a0 = cal.CAL_JAPANESE
		addr @a1, s_reiwa
		a2 = 5
		invoke cal.parse_era
		if r0 ~= cal.ERA_REIWA then
			a0 = 21
			invoke exit_with
		end

		a0 = cal.CAL_GREGORY
		addr @a1, s_reiwa
		a2 = 5
		invoke cal.parse_era
		if r0 ~= cal.ERA_INVALID then
			a0 = 22
			invoke exit_with
		end

		a0 = cal.CAL_ISO8601
		addr @a1, s_ce
		a2 = 2
		invoke cal.parse_era
		if r0 ~= cal.ERA_NONE then
			a0 = 23
			invoke exit_with
		end

		a0 = cal.CAL_ISLAMIC_UMALQURA
		addr @a1, s_ah
		a2 = 2
		invoke cal.parse_era
		if r0 ~= cal.ERA_AH then
			a0 = 24
			invoke exit_with
		end

		// ---- 3. Known Reference Dates ----

		// 3a. 1970-01-01 (epoch 0): Buddhist = 2513 BE, ROC = 59 ROC, Japanese = Showa 45
		a0 = cal.CAL_BUDDHIST
		a1 = 0
		a2 := df
		invoke cal.epoch_to_fields
		if r0 ~= cal.CAL_OK then
			a0 = 30
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 2513
		if t0 ~= t1 then
			a0 = 31
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.era_id]
		if t0 ~= cal.ERA_BE then
			a0 = 32
			invoke exit_with
		end

		a0 = cal.CAL_ROC
		a1 = 0
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		if t0 ~= 59 then
			a0 = 33
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.era_id]
		if t0 ~= cal.ERA_ROC then
			a0 = 34
			invoke exit_with
		end

		a0 = cal.CAL_JAPANESE
		a1 = 0
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.era_id]
		if t0 ~= cal.ERA_SHOWA then
			a0 = 35
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.era_year]
		if t0 ~= 45 then
			a0 = 36
			invoke exit_with
		end

		// 3b. 2000-02-29 (epoch 11016): ISO leap year, doy=60, dim=29, diy=366
		a0 = cal.CAL_ISO8601
		movi @a1, 11016
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 2000
		if t0 ~= t1 then
			a0 = 37
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 2 then
			a0 = 38
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.day]
		if t0 ~= 29 then
			a0 = 39
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.day_of_year]
		if t0 ~= 60 then
			a0 = 40
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.in_leap_year]
		if t0 ~= 1 then
			a0 = 41
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.days_in_year]
		if t0 ~= 366 then
			a0 = 42
			invoke exit_with
		end

		// 3c. Japanese era transition: 2019-04-30 (18016) = Heisei 31, 2019-05-01 (18017) = Reiwa 1
		a0 = cal.CAL_JAPANESE
		movi @a1, 18016
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.era_id]
		if t0 ~= cal.ERA_HEISEI then
			a0 = 43
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.era_year]
		if t0 ~= 31 then
			a0 = 44
			invoke exit_with
		end

		a0 = cal.CAL_JAPANESE
		movi @a1, 18017
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.era_id]
		if t0 ~= cal.ERA_REIWA then
			a0 = 45
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.era_year]
		if t0 ~= 1 then
			a0 = 46
			invoke exit_with
		end

		// 3d. Hebrew leap year 5784 (2024-02-27 = epoch 19780 -> 18 Adar I 5784: ord 6, M05L, 13 months)
		a0 = cal.CAL_HEBREW
		movi @a1, 19780
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 5784
		if t0 ~= t1 then
			a0 = 47
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.months_in_year]
		if t0 ~= 13 then
			a0 = 48
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 6 then
			a0 = 49
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.mc_num]
		if t0 ~= 5 then
			a0 = 50
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.mc_leap]
		if t0 ~= 1 then
			a0 = 51
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.in_leap_year]
		if t0 ~= 1 then
			a0 = 52
			invoke exit_with
		end

		// 3e. Chinese leap year 2023 (2023-03-24 = epoch 19440 -> M02L, ord 3, 13 months)
		a0 = cal.CAL_CHINESE
		movi @a1, 19440
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 2023
		if t0 ~= t1 then
			a0 = 53
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.months_in_year]
		if t0 ~= 13 then
			a0 = 54
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 3 then
			a0 = 55
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.mc_num]
		if t0 ~= 2 then
			a0 = 56
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.mc_leap]
		if t0 ~= 1 then
			a0 = 57
			invoke exit_with
		end

		// 3f. 2024-04-10 (epoch 19823): Umm al-Qura = 1445-10-01, Persian = 1403-01-22 (leap=1, 366d), Indian = 1946-01-21 (leap=1)
		a0 = cal.CAL_ISLAMIC_UMALQURA
		movi @a1, 19823
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 1445
		if t0 ~= t1 then
			a0 = 58
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 10 then
			a0 = 59
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.day]
		if t0 ~= 1 then
			a0 = 60
			invoke exit_with
		end

		a0 = cal.CAL_PERSIAN
		movi @a1, 19823
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 1403
		if t0 ~= t1 then
			a0 = 61
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 1 then
			a0 = 62
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.day]
		if t0 ~= 22 then
			a0 = 63
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.in_leap_year]
		if t0 ~= 1 then
			a0 = 64
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.days_in_year]
		if t0 ~= 366 then
			a0 = 65
			invoke exit_with
		end

		a0 = cal.CAL_INDIAN
		movi @a1, 19823
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.year]
		movi @t1, 1946
		if t0 ~= t1 then
			a0 = 66
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 1 then
			a0 = 67
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.day]
		if t0 ~= 21 then
			a0 = 68
			invoke exit_with
		end
		t0 = mem32[df + cal.DateFields.days_in_month]
		if t0 ~= 31 then
			a0 = 69
			invoke exit_with
		end

		// 3g. Coptic / Ethiopic / Ethioaa 13-month years & leap month 13 (6 days vs 5 days)
		a0 = cal.CAL_COPTIC
		movi @a1, 1739
		a2 = 13
		invoke cal.days_in_month
		if r0 ~= 6 then
			a0 = 70
			invoke exit_with
		end
		a0 = cal.CAL_COPTIC
		movi @a1, 1740
		a2 = 13
		invoke cal.days_in_month
		if r0 ~= 5 then
			a0 = 71
			invoke exit_with
		end
		a0 = cal.CAL_ETHIOAA
		movi @a1, 7515
		invoke cal.months_in_year
		if r0 ~= 13 then
			a0 = 72
			invoke exit_with
		end
		a0 = cal.CAL_INDIAN
		movi @a1, 1945
		a2 = 1
		invoke cal.days_in_month
		if r0 ~= 30 then
			a0 = 73
			invoke exit_with
		end

		// ---- 4. Full 16-Calendar Round-Trip (epoch_to_fields -> fields_to_epoch == epoch) ----
		// Test 8 diverse epochs across ALL 16 calendars (both ordinal month and monthCode!)
		cid = 0
		while cid <u 16 do
			idx = 0
			while idx <u 8 do
				addr @t0, g_epochs
				t1 = idx
				t1 <<= 3
				ep = mem64[t0 + t1]

				a0 := cid
				a1 := ep
				a2 := df
				invoke cal.epoch_to_fields
				if r0 ~= cal.CAL_OK then
					a0 = 80
					invoke exit_with
				end

				// Round-trip 4a: using year + ordinal month + day (reject mode)
				a0 := inp
				invoke zero_inp
				t0 = 1
				mem32[inp + cal.InputFields.has_year] = t0:32
				t0 = mem32[df + cal.DateFields.year]
				mem32[inp + cal.InputFields.year] = t0:32
				t0 = 1
				mem32[inp + cal.InputFields.has_month] = t0:32
				t0 = mem32[df + cal.DateFields.month]
				mem32[inp + cal.InputFields.month] = t0:32
				t0 = mem32[df + cal.DateFields.day]
				mem32[inp + cal.InputFields.day] = t0:32

				a0 := cid
				a1 := inp
				invoke cal.fields_to_epoch
				if r1 ~= cal.CAL_OK then
					a0 = 81
					invoke exit_with
				end
				if r0 ~= ep then
					a0 = 82
					invoke exit_with
				end

				// Round-trip 4b: using monthCode (mc_num, mc_leap) + era/era_year (if era != NONE)
				a0 := inp
				invoke zero_inp
				t0 = mem32[df + cal.DateFields.era_id]
				if t0 ~= cal.ERA_NONE then
					t1 = 1
					mem32[inp + cal.InputFields.has_era] = t1:32
					mem32[inp + cal.InputFields.era_id] = t0:32
					t0 = mem32[df + cal.DateFields.era_year]
					mem32[inp + cal.InputFields.era_year] = t0:32
				else
					t1 = 1
					mem32[inp + cal.InputFields.has_year] = t1:32
					t0 = mem32[df + cal.DateFields.year]
					mem32[inp + cal.InputFields.year] = t0:32
				end
				t1 = 1
				mem32[inp + cal.InputFields.has_mc] = t1:32
				t0 = mem32[df + cal.DateFields.mc_num]
				mem32[inp + cal.InputFields.mc_num] = t0:32
				t0 = mem32[df + cal.DateFields.mc_leap]
				mem32[inp + cal.InputFields.mc_leap] = t0:32
				t0 = mem32[df + cal.DateFields.day]
				mem32[inp + cal.InputFields.day] = t0:32

				a0 := cid
				a1 := inp
				invoke cal.fields_to_epoch
				if r1 ~= cal.CAL_OK then
					a0 = 83
					invoke exit_with
				end
				if r0 ~= ep then
					a0 = 84
					invoke exit_with
				end

				idx += 1
			end
			cid += 1
		end

		// ---- 5. Reject vs Constrain Mode & Error Tests ----

		// 5a. Day 31 in April 2024 (30-day month): reject -> CAL_ERR_RANGE, constrain -> 2024-04-30
		a0 := inp
		invoke zero_inp
		t0 = 1
		mem32[inp + cal.InputFields.has_year] = t0:32
		movi @t0, 2024
		mem32[inp + cal.InputFields.year] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.has_month] = t0:32
		t0 = 4
		mem32[inp + cal.InputFields.month] = t0:32
		t0 = 31
		mem32[inp + cal.InputFields.day] = t0:32
		t0 = 0
		mem32[inp + cal.InputFields.constrain] = t0:32

		a0 = cal.CAL_ISO8601
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_ERR_RANGE then
			a0 = 90
			invoke exit_with
		end

		t0 = 1
		mem32[inp + cal.InputFields.constrain] = t0:32
		a0 = cal.CAL_ISO8601
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_OK then
			a0 = 91
			invoke exit_with
		end
		// 2024-04-30 = 2024-04-10 (19823) + 20 = 19843
		movi @t0, 19843
		if r0 ~= t0 then
			a0 = 92
			invoke exit_with
		end

		// 5b. Non-existent Hebrew leap month M05L in common year 5783:
		//     constrain=0 -> CAL_ERR_RANGE, constrain=1 -> maps to M06 (ord 6)
		a0 := inp
		invoke zero_inp
		t0 = 1
		mem32[inp + cal.InputFields.has_year] = t0:32
		movi @t0, 5783
		mem32[inp + cal.InputFields.year] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.has_mc] = t0:32
		t0 = 5
		mem32[inp + cal.InputFields.mc_num] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.mc_leap] = t0:32
		t0 = 10
		mem32[inp + cal.InputFields.day] = t0:32
		t0 = 0
		mem32[inp + cal.InputFields.constrain] = t0:32

		a0 = cal.CAL_HEBREW
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_ERR_RANGE then
			a0 = 93
			invoke exit_with
		end

		t0 = 1
		mem32[inp + cal.InputFields.constrain] = t0:32
		a0 = cal.CAL_HEBREW
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_OK then
			a0 = 94
			invoke exit_with
		end
		a1 := r0
		a0 = cal.CAL_HEBREW
		a2 := df
		invoke cal.epoch_to_fields
		t0 = mem32[df + cal.DateFields.month]
		if t0 ~= 6 then
			a0 = 95
			invoke exit_with
		end

		// 5c. Missing year -> CAL_ERR_TYPE
		a0 := inp
		invoke zero_inp
		t0 = 1
		mem32[inp + cal.InputFields.has_month] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.month] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.day] = t0:32
		a0 = cal.CAL_ISO8601
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_ERR_TYPE then
			a0 = 96
			invoke exit_with
		end

		// 5d. Conflicting era + year (Japanese Reiwa 1 + year 2020) -> CAL_ERR_RANGE
		a0 := inp
		invoke zero_inp
		t0 = 1
		mem32[inp + cal.InputFields.has_era] = t0:32
		t0 = cal.ERA_REIWA
		mem32[inp + cal.InputFields.era_id] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.era_year] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.has_year] = t0:32
		movi @t0, 2020
		mem32[inp + cal.InputFields.year] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.has_month] = t0:32
		t0 = 5
		mem32[inp + cal.InputFields.month] = t0:32
		t0 = 1
		mem32[inp + cal.InputFields.day] = t0:32
		a0 = cal.CAL_JAPANESE
		a1 := inp
		invoke cal.fields_to_epoch
		if r1 ~= cal.CAL_ERR_RANGE then
			a0 = 97
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

emit date.rodata
emit date.text
emit cal.rodata
emit cal.text

align 8
g_epochs:
	qword -25567
	qword 0
	qword 11016
	qword 19440
	qword 19780
	qword 19823
	qword 29220
	qword 400000

s_iso:        cstr "iso8601"
s_iso_up:     cstr "ISO8601"
s_greg:       cstr "gregory"
s_budd:       cstr "buddhist"
s_roc:        cstr "roc"
s_jp:         cstr "japanese"
s_cop:        cstr "coptic"
s_eaa:        cstr "ethioaa"
s_eaa_alias:  cstr "ethiopic-amete-alem"
s_eth:        cstr "ethiopic"
s_per:        cstr "persian"
s_ind:        cstr "indian"
s_iciv:       cstr "islamic-civil"
s_iciv_alias: cstr "islamicc"
s_itbla:      cstr "islamic-tbla"
s_iumal:      cstr "islamic-umalqura"
s_heb:        cstr "hebrew"
s_chi:        cstr "chinese"
s_dan:        cstr "dangi"
s_bad:        cstr "unknown"
s_reiwa:      cstr "reiwa"
s_ce:         cstr "ce"
s_ah:         cstr "ah"

_text_end:
align 4096

align 8
g_df:  fill cal.DateFields.SIZE, 0
g_inp: fill cal.InputFields.SIZE, 0
_mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_cal_rt.asm" -o "$TMP/test_cal_x64"
chmod +x "$TMP/test_cal_x64"
run_x64 "$TMP/test_cal_x64"
echo "PASS: sysv_x64 runtime test passed."

"$KY" build --target aapcs64 "$TMP/test_cal_rt.asm" -o "$TMP/test_cal_a64"
chmod +x "$TMP/test_cal_a64"
run_a64 "$TMP/test_cal_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test passed."

echo "ALL TESTS PASSED: std/time/calendar.hydro (Milestone U3 Unit 1)"
