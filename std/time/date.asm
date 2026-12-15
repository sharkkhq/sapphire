// std/time/date.asm — Layer 1: Freestanding ISO-8601 & RFC-2822 Calendar / Date-Time Library
// Dependencies: none (genuinely freestanding, zero FP, zero libc, zero tzdata, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64).
// Regions: rodata, text
//
// Algorithms:
//   - Proleptic Gregorian calendar conversion via Howard Hinnant's exact integer formulas,
//     valid across negative/BC years and far-future years.
//   - Strict ISO-8601 and RFC-2822 parsers with full calendar-day validation and timezone offsets.

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layout (0 bytes emitted)
// ============================================================================

MS_PER_SEC  = 1000
MS_PER_MIN  = 60000
MS_PER_HOUR = 3600000
MS_PER_DAY  = 86400000

struct CivilDate, layout=c
	year:  i64 // +0  proleptic Gregorian year (1970 = Unix epoch, 0 = 1 BC, -1 = 2 BC)
	month: u32 // +8  1..12
	day:   u32 // +12 1..31
end
assert CivilDate.SIZE == 16
assert CivilDate.ALIGN == 8
assert CivilDate.year == 0
assert CivilDate.month == 8
assert CivilDate.day == 12

// ============================================================================
// Contracts (Unified Portable 6-ABI)
// ============================================================================

contract _sdivmod_floor
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _udivmod
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _parse_digits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _parse_month3
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _write_2d
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function days_from_civil(year: i64, month: u32, day: u32): i64
contract days_from_civil
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function civil_from_days(days: i64, out: *CivilDate)
contract civil_from_days
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 144
	stack_net 0
end

// hydro: function days_in_month(year: i64, month: u32): u32
contract days_in_month
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret1, abi.t0, abi.t1, flags
	stack_max 80
	stack_net 0
end

// hydro: function weekday_from_days(days: i64): u32
contract weekday_from_days
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function parse_iso8601(ptr: *const u8, len: usize): (i64, bool)
contract parse_iso8601
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 256
	stack_net 0
end

// hydro: function parse_rfc2822(ptr: *const u8, len: usize): (i64, bool)
contract parse_rfc2822
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 288
	stack_net 0
end

// hydro: function format_iso8601(epoch_ms: i64, dst: *u8, cap: usize): usize
contract format_iso8601
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 288
	stack_net 0
end

// hydro: function format_rfc2822(epoch_ms: i64, dst: *u8, cap: usize): usize
contract format_rfc2822
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 288
	stack_net 0
end

// ============================================================================
// Read-Only Lookup Tables
// ============================================================================

region rodata, align=4

_wday_names:
	cstr "SunMonTueWedThuFriSat"

_mon_names:
	cstr "JanFebMarAprMayJunJulAugSepOctNovDec"

end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Signed Euclidean/floor division: (q, r) = floor_divmod(a, b) with b > 0, 0 <= r < b.
_sdivmod_floor:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, r @ abi.ret1
		let tmp @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mov @t1, @a
			mov @tmp, @b
			sdiv @q, @t1, @tmp
			msub @r, @q, @tmp, @t1
		elseif_arch x86_64
			mov @tmp, @b
			mov rax, @a
			cqo
			idiv @tmp
		end

		if r <s 0 then
			q -= 1
			r += tmp
		end
		ret
	end

// Unsigned 64-bit division: (q, r) = udivmod(a, b) with b > 0.
_udivmod:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0, r @ abi.ret1
		let tmp @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mov @t1, @a
			mov @tmp, @b
			udiv @q, @t1, @tmp
			msub @r, @q, @tmp, @t1
		elseif_arch x86_64
			mov @tmp, @b
			mov rax, @a
			xor edx, edx
			div @tmp
		end
		ret
	end

// Parse exactly n ASCII decimal digits at ptr into u64. Returns (val, 1) on success, (0, 0) on bad char.
_parse_digits:
	do
		let ptr @ abi.arg0, cnt @ abi.arg1, ten @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = 0
		ten = 10
		while cnt ~= 0 do
			t1 = mem8[ptr]
			if t1 <u 48 then
				r0 = 0
				r1 = 0
				ret
			end
			if t1 >u 57 then
				r0 = 0
				r1 = 0
				ret
			end
			t1 -= 48
			t0 *= ten
			t0 += t1
			ptr += 1
			cnt -= 1
		end
		r0 := t0
		r1 = 1
		ret
	end

// Match 3-byte ASCII month name (case-insensitive) at ptr -> 1..12, or 0 on mismatch.
_parse_month3:
	do
		let ptr @ abi.arg0
		let tbl @ abi.arg1, idx @ abi.arg2, c0 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		addr.near @tbl, _mon_names
		idx = 0
		while idx <u 12 do
			// Compare 3 bytes case-insensitively (| 0x20)
			t0 = idx
			t0 <<= 1
			t0 += idx
			t0 += tbl

			c0 = mem8[ptr]
			c0 |= 0x20
			t1 = mem8[t0]
			t1 |= 0x20
			if c0 == t1 then
				c0 = mem8[ptr + 1]
				c0 |= 0x20
				t1 = mem8[t0 + 1]
				t1 |= 0x20
				if c0 == t1 then
					c0 = mem8[ptr + 2]
					c0 |= 0x20
					t1 = mem8[t0 + 2]
					t1 |= 0x20
					if c0 == t1 then
						r0 = idx
						r0 += 1
						ret
					end
				end
			end
			idx += 1
		end
		r0 = 0
		ret
	end

// Write 2-digit zero-padded decimal value (0..99) at dst.
_write_2d:
	do
		let dst_in @ abi.arg0, val_in @ abi.arg1
		let dst @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, align 16
			dst := dst_in
			a0  := val_in
			a1  = 10
			invoke _udivmod
			r0 += 48
			r1 += 48
			mem8[dst] = r0
			mem8[dst + 1] = r1
		end
		ret
	end

// Howard Hinnant proleptic Gregorian days_from_civil(year, month, day) -> days since 1970-01-01.
days_from_civil:
	do
		let y_in @ abi.arg0, m_in @ abi.arg1, d_in @ abi.arg2
		let y @ abi.s0, m @ abi.s1, d @ abi.s2, era @ abi.s3, yoe @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			y := y_in
			m = m_in
			m <<= 32
			m >>= 32
			d = d_in
			d <<= 32
			d >>= 32

			if m <=u 2 then
				y -= 1
			end

			// (era, yoe) = floor_divmod(y, 400)
			a0 := y
			a1 = 400
			invoke _sdivmod_floor
			era := r0
			yoe := r1

			// mp = m + (m > 2 ? -3 : 9)
			if m >u 2 then
				m -= 3
			else
				m += 9
			end

			// doy = (153 * mp + 2) / 5 + d - 1
			a0 = m
			t0 = 153
			a0 *= t0
			a0 += 2
			a1 = 5
			invoke _udivmod
			t0 = r0
			t0 += d
			t0 -= 1
			// Save doy in d
			d := t0

			// doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
			a0 := yoe
			a1 = 100
			invoke _udivmod
			// r0 = yoe / 100
			t0 = yoe
			t1 = 365
			t0 *= t1
			t1 = yoe
			t1 >>= 2
			t0 += t1
			t0 -= r0
			t0 += d

			// return era * 146097 + doe - 719468
			movi @t1, 146097
			era *= t1
			era += t0
			movi @t1, 719468
			era -= t1
			r0 := era
		end
		ret
	end

// Howard Hinnant proleptic Gregorian civil_from_days(days, out: *CivilDate).
civil_from_days:
	do
		let z_in @ abi.arg0, out_in @ abi.arg1
		let out @ abi.s0, era @ abi.s1, doe @ abi.s2, yoe @ abi.s3, doy @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_acc: u64), align 16
			out := out_in

			// z = days + 719468; (era, doe) = floor_divmod(z, 146097)
			a0 := z_in
			movi @t0, 719468
			a0 += t0
			movi @a1, 146097
			invoke _sdivmod_floor
			era := r0
			doe := r1

			// yoe = (doe - doe/1460 + doe/36524 - doe/146096) / 365
			a0 := doe
			movi @a1, 1460
			invoke _udivmod
			t0 = doe
			t0 -= r0
			mem64[stack + frame.tmp_acc] = t0

			a0 := doe
			movi @a1, 36524
			invoke _udivmod
			t0 = mem64[stack + frame.tmp_acc]
			t0 += r0
			mem64[stack + frame.tmp_acc] = t0

			a0 := doe
			movi @a1, 146096
			invoke _udivmod
			t0 = mem64[stack + frame.tmp_acc]
			t0 -= r0
			a0 := t0
			movi @a1, 365
			invoke _udivmod
			yoe := r0

			// doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
			a0 := yoe
			a1 = 100
			invoke _udivmod
			t0 = yoe
			t1 = 365
			t0 *= t1
			t1 = yoe
			t1 >>= 2
			t0 += t1
			t0 -= r0
			doy = doe
			doy -= t0

			// mp = (5 * doy + 2) / 153
			a0 = doy
			t0 = 5
			a0 *= t0
			a0 += 2
			a1 = 153
			invoke _udivmod
			// Save mp in doe
			doe := r0

			// d = doy - (153 * mp + 2) / 5 + 1
			a0 := doe
			t0 = 153
			a0 *= t0
			a0 += 2
			a1 = 5
			invoke _udivmod
			t0 = doy
			t0 -= r0
			t0 += 1
			mem32[out + CivilDate.day] = t0:32

			// m = mp + (mp < 10 ? 3 : -9)
			t1 = doe
			if t1 <u 10 then
				t1 += 3
			else
				t1 -= 9
			end
			mem32[out + CivilDate.month] = t1:32

			// y = yoe + era * 400 + (m <= 2 ? 1 : 0)
			t0 = era
			a0 = 400
			t0 *= a0
			t0 += yoe
			if t1 <=u 2 then
				t0 += 1
			end
			mem64[out + CivilDate.year] = t0
		end
		ret
	end

// Return number of days in (year, month), or 0 if month not in 1..12.
days_in_month:
	do
		let y_in @ abi.arg0, m_in @ abi.arg1
		let y @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0

		t0 = m_in
		t0 <<= 32
		t0 >>= 32
		if t0 == 0 then
			r0 = 0
			ret
		end
		if t0 >u 12 then
			r0 = 0
			ret
		end

		if t0 == 2 then
			// Leap year check: (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0)
			t0 = y_in
			t0 &= 3
			if t0 ~= 0 then
				r0 = 28
				ret
			end
			frame save abi.lr, abi.s0, align 16
				y := y_in
				a0 := y
				a1 = 100
				invoke _sdivmod_floor
				if r1 ~= 0 then
					r0 = 29
					goto .done
				end
				a0 := y
				a1 = 400
				invoke _sdivmod_floor
				if r1 == 0 then
					r0 = 29
				else
					r0 = 28
				end
				.done:
			end
			ret
		end

		if t0 == 4 then
			r0 = 30
			ret
		end
		if t0 == 6 then
			r0 = 30
			ret
		end
		if t0 == 9 then
			r0 = 30
			ret
		end
		if t0 == 11 then
			r0 = 30
			ret
		end
		r0 = 31
		ret
	end

// Return weekday 0=Sun..6=Sat for days since 1970-01-01 (Thu = 4).
weekday_from_days:
	do
		let days @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, align 16
			a0 := days
			a0 += 4
			a1 = 7
			invoke _sdivmod_floor
			r0 := r1
		end
		ret
	end

// Strict ISO-8601 parser: YYYY-MM-DD[T|t| HH:MM[:SS][.fff]][Z|z|±HH:MM|±HHMM]
// Supports optional leading '-' for negative years. Returns (epoch_ms, true) or (0, false).
parse_iso8601:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let p @ abi.s0, endp @ abi.s1, yr @ abi.s2, mo @ abi.s3, dy @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if ptr_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in <u 10 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hh: u64, mm: u64, ss: u64, ms: u64, tz_ms: i64, neg_yr: u64), align 16
			p    := ptr_in
			endp = ptr_in
			endp += len_in

			t0 = 0
			mem64[stack + frame.hh] = t0
			mem64[stack + frame.mm] = t0
			mem64[stack + frame.ss] = t0
			mem64[stack + frame.ms] = t0
			mem64[stack + frame.tz_ms] = t0
			mem64[stack + frame.neg_yr] = t0

			// Optional leading '-' for negative year
			t0 = mem8[p]
			if t0 == 45 then
				t1 = 1
				mem64[stack + frame.neg_yr] = t1
				p += 1
			end

			// Need at least 10 bytes remaining: YYYY-MM-DD
			t0 = endp
			t0 -= p
			if t0 <u 10 then
				goto .fail
			end

			// Year (4 digits)
			a0 := p
			a1 = 4
			invoke _parse_digits
			if r1 == 0 then
				goto .fail
			end
			yr := r0
			t0 = mem64[stack + frame.neg_yr]
			if t0 ~= 0 then
				t1 = 0
				t1 -= yr
				yr := t1
			end
			p += 4

			// '-'
			t0 = mem8[p]
			if t0 ~= 45 then
				goto .fail
			end
			p += 1

			// Month (2 digits)
			a0 := p
			a1 = 2
			invoke _parse_digits
			if r1 == 0 then
				goto .fail
			end
			mo := r0
			p += 2

			// '-'
			t0 = mem8[p]
			if t0 ~= 45 then
				goto .fail
			end
			p += 1

			// Day (2 digits)
			a0 := p
			a1 = 2
			invoke _parse_digits
			if r1 == 0 then
				goto .fail
			end
			dy := r0
			p += 2

			// Validate calendar date strictly
			a0 := yr
			a1 := mo
			invoke days_in_month
			if r0 == 0 then
				goto .fail
			end
			if dy == 0 then
				goto .fail
			end
			if dy >u r0 then
				goto .fail
			end

			// Optional time part
			if p <u endp then
				t0 = mem8[p]
				// Must be 'T' (84), 't' (116), or ' ' (32)
				if t0 ~= 84 then
					if t0 ~= 116 then
						if t0 ~= 32 then
							goto .fail
						end
					end
				end
				p += 1

				// Need at least HH:MM (5 bytes)
				t0 = endp
				t0 -= p
				if t0 <u 5 then
					goto .fail
				end

				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 23 then
					goto .fail
				end
				mem64[stack + frame.hh] = r0
				p += 2

				t0 = mem8[p]
				if t0 ~= 58 then
					goto .fail
				end
				p += 1

				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 59 then
					goto .fail
				end
				mem64[stack + frame.mm] = r0
				p += 2

				// Optional :SS
				if p <u endp then
					t0 = mem8[p]
					if t0 == 58 then
						p += 1
						t0 = endp
						t0 -= p
						if t0 <u 2 then
							goto .fail
						end
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 >u 59 then
							goto .fail
						end
						mem64[stack + frame.ss] = r0
						p += 2
					end
				end

				// Optional fractional seconds .f[ff...]
				if p <u endp then
					t0 = mem8[p]
					if t0 == 46 then
						p += 1
						if p >=u endp then
							goto .fail
						end
						// Parse up to 3 digits into milliseconds, validate any extra digits
						a0 = 0
						a1 = 100
						a2 = 0
						while p <u endp do
							t0 = mem8[p]
							if t0 <u 48 then
								break
							end
							if t0 >u 57 then
								break
							end
							t0 -= 48
							if a1 ~= 0 then
								t1 = t0
								t1 *= a1
								a0 += t1
								if a1 == 100 then
									a1 = 10
								elseif a1 == 10 then
									a1 = 1
								else
									a1 = 0
								end
							end
							a2 += 1
							p += 1
						end
						if a2 == 0 then
							goto .fail
						end
						mem64[stack + frame.ms] = a0
					end
				end

				// Optional timezone: Z / z / ±HH:MM / ±HHMM
				if p <u endp then
					t0 = mem8[p]
					if t0 == 90 then // advise:ignore match-opportunity
						p += 1
					elseif t0 == 122 then
						p += 1
					elseif t0 == 43 then
						// '+' offset
						p += 1
						t0 = endp
						t0 -= p
						if t0 <u 4 then
							goto .fail
						end
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 >u 23 then
							goto .fail
						end
						mem64[stack + frame.tz_ms] = r0
						p += 2
						if p <u endp then
							t0 = mem8[p]
							if t0 == 58 then
								p += 1
							end
						end
						t0 = endp
						t0 -= p
						if t0 <u 2 then
							goto .fail
						end
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 >u 59 then
							goto .fail
						end
						p += 2
						// tz_ms = (tz_hh * 60 + tz_mm) * 60000
						t0 = mem64[stack + frame.tz_ms]
						t1 = 60
						t0 *= t1
						t0 += r0
						movi @t1, MS_PER_MIN
						t0 *= t1
						mem64[stack + frame.tz_ms] = t0
					elseif t0 == 45 then
						// '-' offset
						p += 1
						t0 = endp
						t0 -= p
						if t0 <u 4 then
							goto .fail
						end
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 >u 23 then
							goto .fail
						end
						mem64[stack + frame.tz_ms] = r0
						p += 2
						if p <u endp then
							t0 = mem8[p]
							if t0 == 58 then
								p += 1
							end
						end
						t0 = endp
						t0 -= p
						if t0 <u 2 then
							goto .fail
						end
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 >u 59 then
							goto .fail
						end
						p += 2
						// tz_ms = -((tz_hh * 60 + tz_mm) * 60000)
						t0 = mem64[stack + frame.tz_ms]
						t1 = 60
						t0 *= t1
						t0 += r0
						movi @t1, MS_PER_MIN
						t0 *= t1
						t1 = 0
						t1 -= t0
						mem64[stack + frame.tz_ms] = t1
					else
						goto .fail
					end
				end
			end

			// Reject trailing garbage
			if p ~= endp then
				goto .fail
			end

			// Combine days + time - tz_ms
			a0 := yr
			a1 := mo
			a2 := dy
			invoke days_from_civil
			movi @t0, MS_PER_DAY
			r0 *= t0

			t0 = mem64[stack + frame.hh]
			movi @t1, MS_PER_HOUR
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.mm]
			movi @t1, MS_PER_MIN
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.ss]
			movi @t1, MS_PER_SEC
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.ms]
			r0 += t0

			t0 = mem64[stack + frame.tz_ms]
			r0 -= t0

			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// Strict RFC-2822 / IMF-fixdate parser: [Day, ]DD Mon YYYY HH:MM[:SS] (GMT|UTC|±HHMM|GMT±HHMM|EST|EDT|CST|CDT|MST|MDT|PST|PDT)[ (comment)]
// Returns (epoch_ms, true) or (0, false).
parse_rfc2822:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let p @ abi.s0, endp @ abi.s1, yr @ abi.s2, mo @ abi.s3, dy @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if ptr_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in <u 16 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hh: u64, mm: u64, ss: u64, tz_min: i64), align 16
			p    := ptr_in
			endp = ptr_in
			endp += len_in

			t0 = 0
			mem64[stack + frame.hh] = t0
			mem64[stack + frame.mm] = t0
			mem64[stack + frame.ss] = t0
			mem64[stack + frame.tz_min] = t0

			// Skip leading spaces/tabs
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end

			// Optional weekday prefix "Mon, " (3 letters + ',')
			t0 = endp
			t0 -= p
			if t0 >=u 4 then
				t1 = mem8[p + 3]
				if t1 == 44 then
					p += 4
					while p <u endp do
						t0 = mem8[p]
						if t0 ~= 32 then
							if t0 ~= 9 then
								break
							end
						end
						p += 1
					end
				end
			end

			// Parse 1 or 2 digit day
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 <u 48 then
				goto .fail
			end
			if t0 >u 57 then
				goto .fail
			end
			dy = t0
			dy -= 48
			p += 1
			if p <u endp then
				t0 = mem8[p]
				if t0 >=u 48 then
					if t0 <=u 57 then
						t1 = 10
						dy *= t1
						t0 -= 48
						dy += t0
						p += 1
					end
				end
			end

			// Require at least 1 space/tab
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 ~= 32 then
				if t0 ~= 9 then
					goto .fail
				end
			end
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end

			// 3-letter month name
			t0 = endp
			t0 -= p
			if t0 <u 3 then
				goto .fail
			end
			a0 := p
			invoke _parse_month3
			if r0 == 0 then
				goto .fail
			end
			mo := r0
			p += 3

			// Require whitespace
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 ~= 32 then
				if t0 ~= 9 then
					goto .fail
				end
			end
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end

			// Year: 4 digits (or 2 digits obsolete RFC-2822)
			t0 = endp
			t0 -= p
			if t0 <u 2 then
				goto .fail
			end
			if t0 >=u 4 then
				t1 = mem8[p + 2]
				if t1 >=u 48 then
					if t1 <=u 57 then
						a0 := p
						a1 = 4
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						yr := r0
						p += 4
					else
						a0 := p
						a1 = 2
						invoke _parse_digits
						if r1 == 0 then
							goto .fail
						end
						if r0 <u 50 then
							r0 += 2000
						else
							r0 += 1900
						end
						yr := r0
						p += 2
					end
				else
					a0 := p
					a1 = 2
					invoke _parse_digits
					if r1 == 0 then
						goto .fail
					end
					if r0 <u 50 then
						r0 += 2000
					else
						r0 += 1900
					end
					yr := r0
					p += 2
				end
			else
				goto .fail
			end

			// Validate calendar day
			a0 := yr
			a1 := mo
			invoke days_in_month
			if r0 == 0 then
				goto .fail
			end
			if dy == 0 then
				goto .fail
			end
			if dy >u r0 then
				goto .fail
			end

			// Whitespace before HH:MM[:SS]
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 ~= 32 then
				if t0 ~= 9 then
					goto .fail
				end
			end
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end

			// HH:MM
			t0 = endp
			t0 -= p
			if t0 <u 5 then
				goto .fail
			end
			a0 := p
			a1 = 2
			invoke _parse_digits
			if r1 == 0 then
				goto .fail
			end
			if r0 >u 23 then
				goto .fail
			end
			mem64[stack + frame.hh] = r0
			p += 2

			t0 = mem8[p]
			if t0 ~= 58 then
				goto .fail
			end
			p += 1

			a0 := p
			a1 = 2
			invoke _parse_digits
			if r1 == 0 then
				goto .fail
			end
			if r0 >u 59 then
				goto .fail
			end
			mem64[stack + frame.mm] = r0
			p += 2

			// Optional :SS
			if p <u endp then
				t0 = mem8[p]
				if t0 == 58 then
					p += 1
					t0 = endp
					t0 -= p
					if t0 <u 2 then
						goto .fail
					end
					a0 := p
					a1 = 2
					invoke _parse_digits
					if r1 == 0 then
						goto .fail
					end
					if r0 >u 59 then
						goto .fail
					end
					mem64[stack + frame.ss] = r0
					p += 2
				end
			end

			// Whitespace before timezone
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 ~= 32 then
				if t0 ~= 9 then
					goto .fail
				end
			end
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end

			// Parse timezone
			if p >=u endp then
				goto .fail
			end
			t0 = mem8[p]
			if t0 == 43 then
				// +HHMM
				p += 1
				t0 = endp
				t0 -= p
				if t0 <u 4 then
					goto .fail
				end
				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 23 then
					goto .fail
				end
				mem64[stack + frame.tz_min] = r0
				p += 2
				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 59 then
					goto .fail
				end
				p += 2
				t0 = mem64[stack + frame.tz_min]
				t1 = 60
				t0 *= t1
				t0 += r0
				mem64[stack + frame.tz_min] = t0
			elseif t0 == 45 then
				// -HHMM
				p += 1
				t0 = endp
				t0 -= p
				if t0 <u 4 then
					goto .fail
				end
				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 23 then
					goto .fail
				end
				mem64[stack + frame.tz_min] = r0
				p += 2
				a0 := p
				a1 = 2
				invoke _parse_digits
				if r1 == 0 then
					goto .fail
				end
				if r0 >u 59 then
					goto .fail
				end
				p += 2
				t0 = mem64[stack + frame.tz_min]
				t1 = 60
				t0 *= t1
				t0 += r0
				t1 = 0
				t1 -= t0
				mem64[stack + frame.tz_min] = t1
			else
				// Named timezone: UT, UTC, GMT (with optional ±HHMM), EST/EDT/CST/CDT/MST/MDT/PST/PDT
				t0 = endp
				t0 -= p
				if t0 <u 2 then
					goto .fail
				end
				a0 = mem8[p]
				a0 |= 0x20
				a1 = mem8[p + 1]
				a1 |= 0x20
				if a0 == 117 then
					// 'u'
					if a1 ~= 116 then
						goto .fail
					end
					p += 2
					if p <u endp then
						t1 = mem8[p]
						t1 |= 0x20
						if t1 == 99 then
							p += 1
						end
					end
					// Optional ±HHMM after UTC
					if p <u endp then
						t1 = mem8[p]
						if t1 == 43 then
							p += 1
							t0 = endp
							t0 -= p
							if t0 <u 4 then
								goto .fail
							end
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 23 then
								goto .fail
							end
							mem64[stack + frame.tz_min] = r0
							p += 2
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 59 then
								goto .fail
							end
							p += 2
							t0 = mem64[stack + frame.tz_min]
							t1 = 60
							t0 *= t1
							t0 += r0
							mem64[stack + frame.tz_min] = t0
						elseif t1 == 45 then
							p += 1
							t0 = endp
							t0 -= p
							if t0 <u 4 then
								goto .fail
							end
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 23 then
								goto .fail
							end
							mem64[stack + frame.tz_min] = r0
							p += 2
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 59 then
								goto .fail
							end
							p += 2
							t0 = mem64[stack + frame.tz_min]
							t1 = 60
							t0 *= t1
							t0 += r0
							t1 = 0
							t1 -= t0
							mem64[stack + frame.tz_min] = t1
						end
					end
				elseif a0 == 103 then
					// 'g' -> GMT[±HHMM]
					if t0 <u 3 then
						goto .fail
					end
					if a1 ~= 109 then
						goto .fail
					end
					t1 = mem8[p + 2]
					t1 |= 0x20
					if t1 ~= 116 then
						goto .fail
					end
					p += 3
					if p <u endp then
						t1 = mem8[p]
						if t1 == 43 then
							p += 1
							t0 = endp
							t0 -= p
							if t0 <u 4 then
								goto .fail
							end
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 23 then
								goto .fail
							end
							mem64[stack + frame.tz_min] = r0
							p += 2
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 59 then
								goto .fail
							end
							p += 2
							t0 = mem64[stack + frame.tz_min]
							t1 = 60
							t0 *= t1
							t0 += r0
							mem64[stack + frame.tz_min] = t0
						elseif t1 == 45 then
							p += 1
							t0 = endp
							t0 -= p
							if t0 <u 4 then
								goto .fail
							end
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 23 then
								goto .fail
							end
							mem64[stack + frame.tz_min] = r0
							p += 2
							a0 := p
							a1 = 2
							invoke _parse_digits
							if r1 == 0 then
								goto .fail
							end
							if r0 >u 59 then
								goto .fail
							end
							p += 2
							t0 = mem64[stack + frame.tz_min]
							t1 = 60
							t0 *= t1
							t0 += r0
							t1 = 0
							t1 -= t0
							mem64[stack + frame.tz_min] = t1
						end
					end
				else
					// 3-letter US zones: EST/EDT/CST/CDT/MST/MDT/PST/PDT
					if t0 <u 3 then
						goto .fail
					end
					t1 = mem8[p + 2]
					t1 |= 0x20
					if t1 ~= 116 then
						goto .fail
					end
					// a1 must be 's' (115) or 'd' (100)
					if a1 == 115 then
						if a0 == 101 then // advise:ignore match-opportunity
							movi @t0, -300
						elseif a0 == 99 then
							movi @t0, -360
						elseif a0 == 109 then
							movi @t0, -420
						elseif a0 == 112 then
							movi @t0, -480
						else
							goto .fail
						end
					elseif a1 == 100 then
						if a0 == 101 then // advise:ignore match-opportunity
							movi @t0, -240
						elseif a0 == 99 then
							movi @t0, -300
						elseif a0 == 109 then
							movi @t0, -360
						elseif a0 == 112 then
							movi @t0, -420
						else
							goto .fail
						end
					else
						goto .fail
					end
					mem64[stack + frame.tz_min] = t0
					p += 3
				end
			end

			// Skip optional trailing whitespace and optional "(...)" comment
			while p <u endp do
				t0 = mem8[p]
				if t0 ~= 32 then
					if t0 ~= 9 then
						break
					end
				end
				p += 1
			end
			if p <u endp then
				t0 = mem8[p]
				if t0 == 40 then
					p += 1
					t1 = 0
					while p <u endp do
						t0 = mem8[p]
						p += 1
						if t0 == 41 then
							t1 = 1
							break
						end
					end
					if t1 == 0 then
						goto .fail
					end
					while p <u endp do
						t0 = mem8[p]
						if t0 ~= 32 then
							if t0 ~= 9 then
								break
							end
						end
						p += 1
					end
				end
			end

			if p ~= endp then
				goto .fail
			end

			// Combine days + time - tz_min
			a0 := yr
			a1 := mo
			a2 := dy
			invoke days_from_civil
			movi @t0, MS_PER_DAY
			r0 *= t0

			t0 = mem64[stack + frame.hh]
			movi @t1, MS_PER_HOUR
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.mm]
			movi @t1, MS_PER_MIN
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.ss]
			movi @t1, MS_PER_SEC
			t0 *= t1
			r0 += t0

			t0 = mem64[stack + frame.tz_min]
			movi @t1, MS_PER_MIN
			t0 *= t1
			r0 -= t0

			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// Format UTC epoch_ms as ISO-8601 "YYYY-MM-DDTHH:MM:SS.mmmZ" (24 bytes, or 25 with leading '-').
// Returns byte count written, or 0 if dst == 0 or cap is insufficient.
format_iso8601:
	do
		let ems_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
		let dst @ abi.s0, rem_ms @ abi.s1, cap @ abi.s2, yr @ abi.s3, pos @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if dst_in == 0 then
			r0 = 0
			ret
		end
		if cap_in <u 24 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cd: CivilDate), align 16
			dst := dst_in
			cap := cap_in

			// (days, rem_ms) = floor_divmod(epoch_ms, 86400000)
			a0 := ems_in
			movi @a1, MS_PER_DAY
			invoke _sdivmod_floor
			rem_ms := r1

			// Convert days -> CivilDate
			a0 := r0
			addr_stack @a1, frame.cd
			invoke civil_from_days

			yr = mem64[stack + frame.cd + CivilDate.year]
			pos = 0
			if yr <s 0 then
				if cap <u 25 then
					r0 = 0
					goto .done
				end
				t0 = 45
				mem8[dst] = t0
				pos = 1
				t1 = 0
				t1 -= yr
				yr := t1
			end

			// Write 4-digit year (yr / 100, yr % 100)
			a0 := yr
			a1 = 100
			invoke _udivmod
			// Save yr%100 in yr
			yr := r1
			a1 := r0
			a0 = dst
			a0 += pos
			invoke _write_2d
			pos += 2
			a0 = dst
			a0 += pos
			a1 := yr
			invoke _write_2d
			pos += 2

			// '-'
			t0 = 45
			mem8[dst + pos] = t0
			pos += 1

			// MM
			a0 = dst
			a0 += pos
			a1 = mem32[stack + frame.cd + CivilDate.month]
			invoke _write_2d
			pos += 2

			// '-'
			t0 = 45
			mem8[dst + pos] = t0
			pos += 1

			// DD
			a0 = dst
			a0 += pos
			a1 = mem32[stack + frame.cd + CivilDate.day]
			invoke _write_2d
			pos += 2

			// 'T'
			t0 = 84
			mem8[dst + pos] = t0
			pos += 1

			// HH
			a0 := rem_ms
			movi @a1, MS_PER_HOUR
			invoke _udivmod
			rem_ms := r1
			a1 := r0
			a0 = dst
			a0 += pos
			invoke _write_2d
			pos += 2

			// ':'
			t0 = 58
			mem8[dst + pos] = t0
			pos += 1

			// MM
			a0 := rem_ms
			movi @a1, MS_PER_MIN
			invoke _udivmod
			rem_ms := r1
			a1 := r0
			a0 = dst
			a0 += pos
			invoke _write_2d
			pos += 2

			// ':'
			t0 = 58
			mem8[dst + pos] = t0
			pos += 1

			// SS
			a0 := rem_ms
			movi @a1, MS_PER_SEC
			invoke _udivmod
			rem_ms := r1
			a1 := r0
			a0 = dst
			a0 += pos
			invoke _write_2d
			pos += 2

			// '.' + 3-digit ms
			t0 = 46
			mem8[dst + pos] = t0
			pos += 1

			a0 := rem_ms
			a1 = 100
			invoke _udivmod
			r0 += 48
			mem8[dst + pos] = r0
			pos += 1
			a0 = dst
			a0 += pos
			a1 := r1
			invoke _write_2d
			pos += 2

			// 'Z'
			t0 = 90
			mem8[dst + pos] = t0
			pos += 1

			r0 := pos
			.done:
		end
		ret
	end

// Format UTC epoch_ms as RFC-2822 "Mon, 14 Dec 2026 12:00:00 GMT" (29 bytes).
// Returns 29 on success, or 0 if dst == 0, cap < 29, or year < 0 / year > 9999.
format_rfc2822:
	do
		let ems_in @ abi.arg0, dst_in @ abi.arg1, cap_in @ abi.arg2
		let dst @ abi.s0, rem_ms @ abi.s1, days @ abi.s2, yr @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if dst_in == 0 then
			r0 = 0
			ret
		end
		if cap_in <u 29 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cd: CivilDate), align 16
			dst := dst_in

			a0 := ems_in
			movi @a1, MS_PER_DAY
			invoke _sdivmod_floor
			days   := r0
			rem_ms := r1

			a0 := days
			addr_stack @a1, frame.cd
			invoke civil_from_days

			yr = mem64[stack + frame.cd + CivilDate.year]
			if yr <s 0 then
				r0 = 0
				goto .done
			end
			movi @t0, 9999
			if yr >s t0 then
				r0 = 0
				goto .done
			end

			// Weekday 3-char name at dst[0..2]
			a0 := days
			invoke weekday_from_days
			t0 = r0
			t0 <<= 1
			t0 += r0
			addr.near @t1, _wday_names
			t1 += t0
			t0 = mem8[t1]
			mem8[dst] = t0
			t0 = mem8[t1 + 1]
			mem8[dst + 1] = t0
			t0 = mem8[t1 + 2]
			mem8[dst + 2] = t0
			t0 = 44
			mem8[dst + 3] = t0
			t0 = 32
			mem8[dst + 4] = t0

			// DD at dst[5..6]
			a0 = dst
			a0 += 5
			a1 = mem32[stack + frame.cd + CivilDate.day]
			invoke _write_2d
			t0 = 32
			mem8[dst + 7] = t0

			// Month 3-char name at dst[8..10]
			t0 = mem32[stack + frame.cd + CivilDate.month]
			t0 -= 1
			t1 = t0
			t0 <<= 1
			t0 += t1
			addr.near @t1, _mon_names
			t1 += t0
			t0 = mem8[t1]
			mem8[dst + 8] = t0
			t0 = mem8[t1 + 1]
			mem8[dst + 9] = t0
			t0 = mem8[t1 + 2]
			mem8[dst + 10] = t0
			t0 = 32
			mem8[dst + 11] = t0

			// YYYY at dst[12..15]
			a0 := yr
			a1 = 100
			invoke _udivmod
			yr := r1
			a1 := r0
			a0 = dst
			a0 += 12
			invoke _write_2d
			a0 = dst
			a0 += 14
			a1 := yr
			invoke _write_2d
			t0 = 32
			mem8[dst + 16] = t0

			// HH at dst[17..18]
			a0 := rem_ms
			movi @a1, MS_PER_HOUR
			invoke _udivmod
			rem_ms := r1
			a1 := r0
			a0 = dst
			a0 += 17
			invoke _write_2d
			t0 = 58
			mem8[dst + 19] = t0

			// MM at dst[20..21]
			a0 := rem_ms
			movi @a1, MS_PER_MIN
			invoke _udivmod
			rem_ms := r1
			a1 := r0
			a0 = dst
			a0 += 20
			invoke _write_2d
			t0 = 58
			mem8[dst + 22] = t0

			// SS at dst[23..24]
			a0 := rem_ms
			movi @a1, MS_PER_SEC
			invoke _udivmod
			a1 := r0
			a0 = dst
			a0 += 23
			invoke _write_2d

			// " GMT" at dst[25..28]
			t0 = 32
			mem8[dst + 25] = t0
			t0 = 71
			mem8[dst + 26] = t0
			t0 = 77
			mem8[dst + 27] = t0
			t0 = 84
			mem8[dst + 28] = t0

			r0 = 29
			.done:
		end
		ret
	end

end
