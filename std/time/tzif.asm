// std/time/tzif.asm — Layer 1: Freestanding IANA TZif v1/v2/v3/v4 Parser & POSIX TZ Evaluator
// Dependencies: Layer 1 (std/time/date.asm)
// Zero OS imports, zero syscalls, zero hidden allocation, zero-copy view over caller's buffer.
// Portable across all 6 canonical ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Regions: text

module_version 1, 0, 0

import "std/time/date.asm" as date

// ============================================================================
// Layer 0: Constants & Caller-Owned Struct Layouts (0 bytes emitted)
// ============================================================================

MAGIC            = 0x545A6966 // "TZif" big-endian
HDR_SIZE         = 44
TTINFO_SIZE      = 6
SECS_PER_DAY     = 86400
DEFAULT_RULE_SEC = 7200       // 02:00:00 local time

struct TzifInfo, layout=c
	data_ptr:   ptr   // +0:  caller-owned TZif buffer
	data_len:   usize // +8:  length of caller buffer in bytes
	trans_off:  u32   // +16: byte offset of transition timestamps
	idx_off:    u32   // +20: byte offset of transition type indices (u8[timecnt])
	tt_off:     u32   // +24: byte offset of ttinfo records (6 B each)
	abbr_off:   u32   // +28: byte offset of NUL-terminated abbreviation pool
	timecnt:    u32   // +32: number of transitions
	typecnt:    u32   // +36: number of local time types (>= 1)
	charcnt:    u32   // +40: length of abbreviation pool in bytes
	version:    u8    // +44: 0 (v1), '2' (50), '3' (51), '4' (52)
	is_64:      u8    // +45: 0 = 32-bit v1 transitions, 1 = 64-bit v2/v3/v4 transitions
	_pad:       u16   // +46
	footer_off: u32   // +48: byte offset of POSIX TZ string inside \n...\n (0 if none)
	footer_len: u32   // +52: byte length of POSIX TZ string (0 if none)
end
assert TzifInfo.SIZE == 56
assert TzifInfo.ALIGN == 8
assert TzifInfo.data_ptr == 0
assert TzifInfo.data_len == 8
assert TzifInfo.trans_off == 16
assert TzifInfo.idx_off == 20
assert TzifInfo.tt_off == 24
assert TzifInfo.abbr_off == 28
assert TzifInfo.timecnt == 32
assert TzifInfo.typecnt == 36
assert TzifInfo.charcnt == 40
assert TzifInfo.version == 44
assert TzifInfo.is_64 == 45
assert TzifInfo._pad == 46
assert TzifInfo.footer_off == 48
assert TzifInfo.footer_len == 52

struct TzifResult, layout=c
	utoff:    i32 // +0: UTC offset in seconds (east positive: EST=-18000, JST=+32400)
	isdst:    u8  // +4: 0 = standard time, 1 = daylight saving time
	_pad0:    u8  // +5
	abbr_len: u16 // +6: byte length of abbreviation (excluding NUL)
	abbr_ptr: ptr // +8: pointer to abbreviation bytes inside caller's TZif buffer
end
assert TzifResult.SIZE == 16
assert TzifResult.ALIGN == 8
assert TzifResult.utoff == 0
assert TzifResult.isdst == 4
assert TzifResult._pad0 == 5
assert TzifResult.abbr_len == 6
assert TzifResult.abbr_ptr == 8

// ============================================================================
// Contracts (Unified Portable 6-ABI)
// ============================================================================

contract _read_be32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _read_be64
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract _read_trans
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

contract _fill_from_tt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract _floor_div_day
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _posix_parse_abbr
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _posix_parse_uint
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _posix_parse_hms
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 144
	stack_net 0
end

contract _posix_parse_rule
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 352
	stack_net 0
end

contract _eval_posix_tz
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 576
	stack_net 0
end

// hydro: function parse(buf: *const u8, len: usize, out: *TzifInfo): bool
contract parse
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 224
	stack_net 0
end

// hydro: function lookup(tz: *const TzifInfo, utc_sec: i64, out: *TzifResult): bool
contract lookup
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret1, abi.t0, abi.t1, flags
	stack_max 672
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Read big-endian u32 at ptr -> zero-extended u64 in ret0.
_read_be32:
	do
		let p @ abi.arg0
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = mem8[p]
		t0 <<= 24
		t1 = mem8[p + 1]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[p + 2]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[p + 3]
		t0 |= t1
		r0 := t0
		ret
	end

// Read big-endian i64 at ptr -> i64 in ret0.
_read_be64:
	do
		let p_in @ abi.arg0
		let hi @ abi.s0, p @ abi.s1
		let a0 @ abi.arg0
		let r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, align 16
			p  := p_in
			a0 := p
			invoke _read_be32
			hi = r0
			hi <<= 32
			a0 = p
			a0 += 4
			invoke _read_be32
			r0 |= hi
		end
		ret
	end

// Read transition timestamp tz[idx] as signed i64.
_read_trans:
	do
		let tz_in @ abi.arg0, idx_in @ abi.arg1
		let a0 @ abi.arg0
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, align 16
			t0 = mem64[tz_in + TzifInfo.data_ptr]
			t1 = mem32[tz_in + TzifInfo.trans_off]
			t0 += t1
			t1 = mem8[tz_in + TzifInfo.is_64]
			if t1 ~= 0 then
				idx_in <<= 3
				a0 = t0
				a0 += idx_in
				invoke _read_be64
			else
				idx_in <<= 2
				a0 = t0
				a0 += idx_in
				invoke _read_be32
				// Sign-extend 32-bit transition timestamp to i64
				movi @t0, 0x80000000
				if r0 >=u t0 then
					movi @t0, 0xFFFFFFFF00000000
					r0 |= t0
				end
			end
		end
		ret
	end

// Populate TzifResult from ttinfo[tt_idx].
_fill_from_tt:
	do
		let tz_in @ abi.arg0, idx_in @ abi.arg1, out_in @ abi.arg2
		let tz @ abi.s0, out @ abi.s1, ttp @ abi.s2
		let a0 @ abi.arg0
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			tz  := tz_in
			out := out_in

			// ttp = data_ptr + tt_off + tt_idx * 6
			ttp = mem64[tz + TzifInfo.data_ptr]
			t0 = mem32[tz + TzifInfo.tt_off]
			ttp += t0
			t0 = idx_in
			t0 <<= 2
			t1 = idx_in
			t1 <<= 1
			t0 += t1
			ttp += t0

			// utoff = be32(ttp)
			a0 := ttp
			invoke _read_be32
			mem32[out + TzifResult.utoff] = r0:32

			// isdst = mem8[ttp + 4]
			t0 = mem8[ttp + 4]
			mem8[out + TzifResult.isdst] = t0
			t0 = 0
			mem8[out + TzifResult._pad0] = t0

			// abbr_idx = mem8[ttp + 5]
			t0 = mem8[ttp + 5]
			t1 = mem32[tz + TzifInfo.charcnt]
			if t0 >=u t1 then
				t0 = 0
				mem64[out + TzifResult.abbr_ptr] = t0
				mem16[out + TzifResult.abbr_len] = t0
			else
				// abbr_ptr = data_ptr + abbr_off + abbr_idx; max_len = charcnt - abbr_idx
				t1 -= t0
				let ap @ abi.arg1
				ap = mem64[tz + TzifInfo.data_ptr]
				r0 = mem32[tz + TzifInfo.abbr_off]
				ap += r0
				ap += t0
				mem64[out + TzifResult.abbr_ptr] = ap
				// Scan NUL terminator within max_len (clamped to 65535)
				r0 = 0
				while r0 <u t1 do
					t0 = mem8[ap + r0]
					if t0 == 0 then
						break
					end
					r0 += 1
				end
				movi @t0, 65535
				if r0 >u t0 then
					r0 := t0
				end
				mem16[out + TzifResult.abbr_len] = r0
			end
		end
		ret
	end

// Floor divide signed seconds by 86400 -> days since 1970-01-01.
_floor_div_day:
	do
		let sec @ abi.arg0
		let q @ abi.ret0, r @ abi.ret1
		let dv @ abi.t0, tmp @ abi.t1

		movi @dv, SECS_PER_DAY
		if_arch aarch64
			mov @tmp, @sec
			sdiv @q, @tmp, @dv
			msub @r, @q, @dv, @tmp
		elseif_arch x86_64
			mov rax, @sec
			cqo
			idiv @dv
		end
		if r <s 0 then
			q -= 1
		end
		ret
	end

// Parse POSIX TZ abbreviation at [p, endp): either <quoted> or unquoted alpha (len >= 3).
// Writes abbr_ptr at [out_pair+0], abbr_len at [out_pair+8]. Returns new p, or 0 on failure.
_posix_parse_abbr:
	do
		let p @ abi.arg0, endp @ abi.arg1, outp @ abi.arg2
		let start @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if p >=u endp then
			r0 = 0
			ret
		end

		t0 = mem8[p]
		if t0 == 60 then
			// '<' quoted abbreviation
			p += 1
			start := p
			while p <u endp do
				t0 = mem8[p]
				if t0 == 62 then
					// '>'
					t1 = p
					t1 -= start
					if t1 == 0 then
						r0 = 0
						ret
					end
					mem64[outp] = start
					mem64[outp + 8] = t1
					p += 1
					r0 := p
					ret
				end
				p += 1
			end
			r0 = 0
			ret
		end

		// Unquoted alphabetic abbreviation (A-Z, a-z)
		start := p
		while p <u endp do
			t0 = mem8[p]
			t1 = t0
			t1 |= 0x20
			if t1 <u 97 then
				break
			end
			if t1 >u 122 then
				break
			end
			p += 1
		end
		t1 = p
		t1 -= start
		if t1 <u 3 then
			r0 = 0
			ret
		end
		mem64[outp] = start
		mem64[outp + 8] = t1
		r0 := p
		ret
	end

// Parse 1..4 ASCII decimal digits at [p, endp), writing value to [out_val]. Returns new p or 0.
_posix_parse_uint:
	do
		let p @ abi.arg0, endp @ abi.arg1, outp @ abi.arg2
		let cnt @ abi.arg3
		let acc @ abi.t0, byte_v @ abi.t1
		let r0 @ abi.ret0

		acc = 0
		cnt = 0
		while p <u endp do
			byte_v = mem8[p]
			if byte_v <u 48 then
				break
			end
			if byte_v >u 57 then
				break
			end
			if cnt >=u 4 then
				r0 = 0
				ret
			end
			byte_v -= 48
			acc <<= 1
			byte_v += acc
			acc <<= 2
			acc += byte_v
			p += 1
			cnt += 1
		end
		if cnt == 0 then
			r0 = 0
			ret
		end
		mem64[outp] = acc
		r0 := p
		ret
	end

// Parse signed [+|-]hh[:mm[:ss]] at [p, endp), writing signed seconds to [out_sec]. Returns new p or 0.
_posix_parse_hms:
	do
		let p_in @ abi.arg0, endp_in @ abi.arg1, out_in @ abi.arg2
		let p @ abi.s0, endp @ abi.s1, outp @ abi.s2, neg @ abi.s3, total @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(num: u64), align 16
			p    := p_in
			endp := endp_in
			outp := out_in
			neg  = 0

			if p >=u endp then
				r0 = 0
				goto .done
			end

			t0 = mem8[p]
			if t0 == 43 then
				// '+'
				p += 1
			elseif t0 == 45 then
				// '-'
				neg = 1
				p += 1
			end

			// Hours (0..167 per RFC 8536 §3.3.1)
			a0 := p
			a1 := endp
			addr_stack @a2, frame.num
			invoke _posix_parse_uint
			if r0 == 0 then
				goto .done
			end
			p := r0
			t0 = mem64[stack + frame.num]
			if t0 >u 167 then
				r0 = 0
				goto .done
			end
			movi @t1, 3600
			t0 *= t1
			total := t0

			// Optional :mm
			if p <u endp then
				t0 = mem8[p]
				if t0 == 58 then
					p += 1
					a0 := p
					a1 := endp
					addr_stack @a2, frame.num
					invoke _posix_parse_uint
					if r0 == 0 then
						goto .done
					end
					p := r0
					t0 = mem64[stack + frame.num]
					if t0 >u 59 then
						r0 = 0
						goto .done
					end
					t1 = 60
					t0 *= t1
					total += t0

					// Optional :ss
					if p <u endp then
						t0 = mem8[p]
						if t0 == 58 then
							p += 1
							a0 := p
							a1 := endp
							addr_stack @a2, frame.num
							invoke _posix_parse_uint
							if r0 == 0 then
								goto .done
							end
							p := r0
							t0 = mem64[stack + frame.num]
							if t0 >u 59 then
								r0 = 0
								goto .done
							end
							total += t0
						end
					end
				end
			end

			if neg ~= 0 then
				t0 = 0
				t0 -= total
				total := t0
			end
			mem64[outp] = total
			r0 := p
			.done:
		end
		ret
	end

// Parse POSIX TZ transition rule (Mm.n.d[/time] | Jn[/time] | n[/time]) at [p, endp).
// ctx_ptr points to u64[3]: [0]=year (i64), [1]=base_utoff (i64), [2]=out_utc (i64 written).
// Returns new p on success, or 0 on parse failure.
_posix_parse_rule:
	do
		let p_in @ abi.arg0, endp_in @ abi.arg1, ctx_in @ abi.arg2
		let p @ abi.s0, endp @ abi.s1, ctx @ abi.s2, days @ abi.s3, rsec @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v0: u64, v1: u64, v2: u64, tsec: i64), align 16
			p    := p_in
			endp := endp_in
			ctx  := ctx_in

			if p >=u endp then
				r0 = 0
				goto .done
			end

			t0 = mem8[p]
			if t0 == 77 then
				// 'M': Mm.n.d
				p += 1
				a0 := p
				a1 := endp
				addr_stack @a2, frame.v0
				invoke _posix_parse_uint
				if r0 == 0 then
					goto .done
				end
				p := r0
				t0 = mem64[stack + frame.v0]
				if t0 <u 1 then
					r0 = 0
					goto .done
				end
				if t0 >u 12 then
					r0 = 0
					goto .done
				end

				if p >=u endp then
					r0 = 0
					goto .done
				end
				t0 = mem8[p]
				if t0 ~= 46 then
					r0 = 0
					goto .done
				end
				p += 1

				a0 := p
				a1 := endp
				addr_stack @a2, frame.v1
				invoke _posix_parse_uint
				if r0 == 0 then
					goto .done
				end
				p := r0
				t0 = mem64[stack + frame.v1]
				if t0 <u 1 then
					r0 = 0
					goto .done
				end
				if t0 >u 5 then
					r0 = 0
					goto .done
				end

				if p >=u endp then
					r0 = 0
					goto .done
				end
				t0 = mem8[p]
				if t0 ~= 46 then
					r0 = 0
					goto .done
				end
				p += 1

				a0 := p
				a1 := endp
				addr_stack @a2, frame.v2
				invoke _posix_parse_uint
				if r0 == 0 then
					goto .done
				end
				p := r0
				t0 = mem64[stack + frame.v2]
				if t0 >u 6 then
					r0 = 0
					goto .done
				end

				// day1 = days_from_civil(year, m, 1)
				a0 = mem64[ctx]
				a1 = mem64[stack + frame.v0]
				a2 = 1
				invoke date.days_from_civil
				days := r0

				// wd1 = weekday_from_days(day1)
				a0 := days
				invoke date.weekday_from_days
				// delta = (d + 7 - wd1) % 7
				t0 = mem64[stack + frame.v2]
				t0 += 7
				t0 -= r0
				if t0 >=u 7 then
					t0 -= 7
				end
				// dom = 1 + delta + (n - 1) * 7
				t1 = mem64[stack + frame.v1]
				t1 -= 1
				rsec = t1
				t1 <<= 3
				t1 -= rsec
				t0 += t1
				t0 += 1
				// Save dom in rsec temporarily
				rsec := t0

				// Clamp week 5 to last occurrence in month
				a0 = mem64[ctx]
				a1 = mem64[stack + frame.v0]
				invoke date.days_in_month
				if rsec >u r0 then
					rsec -= 7
				end
				days += rsec
				days -= 1
			elseif t0 == 74 then
				// 'J': Jn (1..365, ignoring Feb 29)
				p += 1
				a0 := p
				a1 := endp
				addr_stack @a2, frame.v0
				invoke _posix_parse_uint
				if r0 == 0 then
					goto .done
				end
				p := r0
				t0 = mem64[stack + frame.v0]
				if t0 <u 1 then
					r0 = 0
					goto .done
				end
				if t0 >u 365 then
					r0 = 0
					goto .done
				end

				a0 = mem64[ctx]
				a1 = 1
				a2 = 1
				invoke date.days_from_civil
				days := r0
				t0 = mem64[stack + frame.v0]
				days += t0
				days -= 1

				if t0 >u 59 then
					a0 = mem64[ctx]
					a1 = 2
					invoke date.days_in_month
					if r0 == 29 then
						days += 1
					end
				end
			else
				// n (0..365, 0-based including Feb 29)
				a0 := p
				a1 := endp
				addr_stack @a2, frame.v0
				invoke _posix_parse_uint
				if r0 == 0 then
					goto .done
				end
				p := r0
				t0 = mem64[stack + frame.v0]
				if t0 >u 365 then
					r0 = 0
					goto .done
				end

				a0 = mem64[ctx]
				a1 = 1
				a2 = 1
				invoke date.days_from_civil
				days := r0
				t0 = mem64[stack + frame.v0]
				days += t0
			end

			// Optional /time (default 02:00:00 = 7200s)
			movi @rsec, DEFAULT_RULE_SEC
			if p <u endp then
				t0 = mem8[p]
				if t0 == 47 then
					// '/'
					p += 1
					a0 := p
					a1 := endp
					addr_stack @a2, frame.tsec
					invoke _posix_parse_hms
					if r0 == 0 then
						goto .done
					end
					p := r0
					rsec = mem64[stack + frame.tsec]
				end
			end

			// trans_utc = days * 86400 + rsec - base_utoff
			movi @t0, SECS_PER_DAY
			days *= t0
			days += rsec
			t0 = mem64[ctx + 8]
			days -= t0
			mem64[ctx + 16] = days
			r0 := p
			.done:
		end
		ret
	end

// Evaluate POSIX TZ footer on tz for utc_sec -> populates out, returns 1 on success or 0.
_eval_posix_tz:
	do
		let tz_in @ abi.arg0, utc_in @ abi.arg1, out_in @ abi.arg2
		let p @ abi.s0, endp @ abi.s1, out @ abi.s2, utc @ abi.s3, std_off @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(std_abbr: u64[2], dst_abbr: u64[2], tmp_off: i64, dst_off: i64, cd: date.CivilDate, rctx: u64[3], start_utc: i64), align 16
			utc := utc_in
			out := out_in

			p = mem64[tz_in + TzifInfo.data_ptr]
			t0 = mem32[tz_in + TzifInfo.footer_off]
			p += t0
			t1 = mem32[tz_in + TzifInfo.footer_len]
			if t1 == 0 then
				r0 = 0
				goto .done
			end
			endp = p
			endp += t1

			// 1. Parse STD abbreviation
			a0 := p
			a1 := endp
			addr_stack @a2, frame.std_abbr
			invoke _posix_parse_abbr
			if r0 == 0 then
				goto .done
			end
			p := r0

			// 2. Parse STD offset (POSIX sign inverted: utoff = -parsed)
			a0 := p
			a1 := endp
			addr_stack @a2, frame.tmp_off
			invoke _posix_parse_hms
			if r0 == 0 then
				goto .done
			end
			p := r0
			t0 = mem64[stack + frame.tmp_off]
			std_off = 0
			std_off -= t0

			// Fixed offset (no DST) if at end of footer
			if p == endp then
				mem32[out + TzifResult.utoff] = std_off:32
				t0 = 0
				mem8[out + TzifResult.isdst] = t0
				mem8[out + TzifResult._pad0] = t0
				t0 = mem64[stack + frame.std_abbr]
				mem64[out + TzifResult.abbr_ptr] = t0
				t0 = mem64[stack + frame.std_abbr + 8]
				movi @t1, 65535
				if t0 >u t1 then
					t0 := t1
				end
				mem16[out + TzifResult.abbr_len] = t0
				r0 = 1
				goto .done
			end

			// 3. Parse DST abbreviation
			a0 := p
			a1 := endp
			addr_stack @a2, frame.dst_abbr
			invoke _posix_parse_abbr
			if r0 == 0 then
				goto .done
			end
			p := r0

			// 4. Optional DST offset (default = std_off + 3600)
			t0 = std_off
			movi @t1, 3600
			t0 += t1
			mem64[stack + frame.dst_off] = t0
			if p <u endp then
				t0 = mem8[p]
				if t0 ~= 44 then
					a0 := p
					a1 := endp
					addr_stack @a2, frame.tmp_off
					invoke _posix_parse_hms
					if r0 == 0 then
						goto .done
					end
					p := r0
					t0 = mem64[stack + frame.tmp_off]
					t1 = 0
					t1 -= t0
					mem64[stack + frame.dst_off] = t1
				end
			end

			// 5. Expect ",start_rule,end_rule"
			if p >=u endp then
				r0 = 0
				goto .done
			end
			t0 = mem8[p]
			if t0 ~= 44 then
				r0 = 0
				goto .done
			end
			p += 1

			// Determine local civil year (utc + std_off) for POSIX DST transition rules
			a0 := utc
			a0 += std_off
			invoke _floor_div_day
			a0 := r0
			addr_stack @a1, frame.cd
			invoke date.civil_from_days
			t0 = mem64[stack + frame.cd + date.CivilDate.year]
			mem64[stack + frame.rctx] = t0

			// Parse start_rule (transitions from std_off)
			mem64[stack + frame.rctx + 8] = std_off
			a0 := p
			a1 := endp
			addr_stack @a2, frame.rctx
			invoke _posix_parse_rule
			if r0 == 0 then
				goto .done
			end
			p := r0
			t0 = mem64[stack + frame.rctx + 16]
			mem64[stack + frame.start_utc] = t0

			if p >=u endp then
				r0 = 0
				goto .done
			end
			t0 = mem8[p]
			if t0 ~= 44 then
				r0 = 0
				goto .done
			end
			p += 1

			// Parse end_rule (transitions from dst_off)
			t0 = mem64[stack + frame.dst_off]
			mem64[stack + frame.rctx + 8] = t0
			a0 := p
			a1 := endp
			addr_stack @a2, frame.rctx
			invoke _posix_parse_rule
			if r0 == 0 then
				goto .done
			end
			if r0 ~= endp then
				r0 = 0
				goto .done
			end

			// Determine whether DST is active
			t0 = mem64[stack + frame.start_utc]
			t1 = mem64[stack + frame.rctx + 16]
			r0 = 0
			if t0 <s t1 then
				// Northern hemisphere: DST in [start_utc, end_utc)
				if utc >=s t0 then
					if utc <s t1 then
						r0 = 1
					end
				end
			else
				// Southern hemisphere: DST if utc >= start_utc || utc < end_utc
				if utc >=s t0 then
					r0 = 1
				elseif utc <s t1 then
					r0 = 1
				end
			end

			if r0 ~= 0 then
				t0 = mem64[stack + frame.dst_off]
				mem32[out + TzifResult.utoff] = t0:32
				t0 = 1
				mem8[out + TzifResult.isdst] = t0
				t0 = 0
				mem8[out + TzifResult._pad0] = t0
				t0 = mem64[stack + frame.dst_abbr]
				mem64[out + TzifResult.abbr_ptr] = t0
				t0 = mem64[stack + frame.dst_abbr + 8]
				movi @t1, 65535
				if t0 >u t1 then
					t0 := t1
				end
				mem16[out + TzifResult.abbr_len] = t0
			else
				mem32[out + TzifResult.utoff] = std_off:32
				t0 = 0
				mem8[out + TzifResult.isdst] = t0
				mem8[out + TzifResult._pad0] = t0
				t0 = mem64[stack + frame.std_abbr]
				mem64[out + TzifResult.abbr_ptr] = t0
				t0 = mem64[stack + frame.std_abbr + 8]
				movi @t1, 65535
				if t0 >u t1 then
					t0 := t1
				end
				mem16[out + TzifResult.abbr_len] = t0
			end
			r0 = 1
			.done:
		end
		ret
	end

// Parse and strictly validate an IANA TZif v1/v2/v3/v4 binary buffer into out: *TzifInfo.
// Returns true (1) on valid TZif, false (0) on any corrupt or truncated input.
parse:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let buf @ abi.s0, len @ abi.s1, out @ abi.s2, hdr_off @ abi.s3, ts_sz @ abi.s4
		let a0 @ abi.arg0
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if buf_in == 0 then
			r0 = 0
			ret
		end
		if out_in == 0 then
			r0 = 0
			ret
		end
		if len_in <u HDR_SIZE then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ver: u64, isut: u64, isstd: u64, leap: u64, tcnt: u64, tycnt: u64, chcnt: u64, body_end: u64), align 16
			buf := buf_in
			len := len_in
			out := out_in

			// Check magic "TZif"
			a0 := buf
			invoke _read_be32
			movi @t0, MAGIC
			if r0 ~= t0 then
				r0 = 0
				goto .done
			end

			// Validate version: 0 (v1), '2' (50), '3' (51), '4' (52)
			t0 = mem8[buf + 4]
			mem64[stack + frame.ver] = t0
			if t0 == 0 then
				hdr_off = 0
				ts_sz = 4
			elseif t0 >=u 50 then
				if t0 >u 52 then
					r0 = 0
					goto .done
				end
				// Skip v1 header + v1 body to reach 64-bit v2/v3/v4 header
				a0 = buf
				a0 += 20
				invoke _read_be32
				mem64[stack + frame.isut] = r0
				a0 = buf
				a0 += 24
				invoke _read_be32
				mem64[stack + frame.isstd] = r0
				a0 = buf
				a0 += 28
				invoke _read_be32
				mem64[stack + frame.leap] = r0
				a0 = buf
				a0 += 32
				invoke _read_be32
				mem64[stack + frame.tcnt] = r0
				a0 = buf
				a0 += 36
				invoke _read_be32
				mem64[stack + frame.tycnt] = r0
				a0 = buf
				a0 += 40
				invoke _read_be32
				mem64[stack + frame.chcnt] = r0

				// v1_body = tcnt*5 + tycnt*6 + chcnt + leap*8 + isstd + isut
				t0 = mem64[stack + frame.tcnt]
				t1 = t0
				t1 <<= 2
				t0 += t1
				t1 = mem64[stack + frame.tycnt]
				r0 = t1
				r0 <<= 2
				t1 <<= 1
				t0 += r0
				t0 += t1
				t1 = mem64[stack + frame.chcnt]
				t0 += t1
				t1 = mem64[stack + frame.leap]
				t1 <<= 3
				t0 += t1
				t1 = mem64[stack + frame.isstd]
				t0 += t1
				t1 = mem64[stack + frame.isut]
				t0 += t1

				// Overflow-safe bounds check: 44 + v1_body + 44 <= len
				t1 = len
				t1 -= HDR_SIZE
				if t0 >u t1 then
					r0 = 0
					goto .done
				end
				hdr_off = t0
				hdr_off += HDR_SIZE
				t1 = len
				t1 -= hdr_off
				if t1 <u HDR_SIZE then
					r0 = 0
					goto .done
				end

				// Verify v2 header magic & version
				a0 = buf
				a0 += hdr_off
				invoke _read_be32
				movi @t0, MAGIC
				if r0 ~= t0 then
					r0 = 0
					goto .done
				end
				t0 = hdr_off
				t0 += 4
				t0 = mem8[buf + t0]
				if t0 <u 50 then
					r0 = 0
					goto .done
				end
				if t0 >u 52 then
					r0 = 0
					goto .done
				end
				ts_sz = 8
			else
				r0 = 0
				goto .done
			end

			// Parse active header (v1 at offset 0, or v2/v3/v4 at hdr_off)
			a0 = buf
			a0 += hdr_off
			a0 += 20
			invoke _read_be32
			mem64[stack + frame.isut] = r0
			a0 = buf
			a0 += hdr_off
			a0 += 24
			invoke _read_be32
			mem64[stack + frame.isstd] = r0
			a0 = buf
			a0 += hdr_off
			a0 += 28
			invoke _read_be32
			mem64[stack + frame.leap] = r0
			a0 = buf
			a0 += hdr_off
			a0 += 32
			invoke _read_be32
			mem64[stack + frame.tcnt] = r0
			a0 = buf
			a0 += hdr_off
			a0 += 36
			invoke _read_be32
			mem64[stack + frame.tycnt] = r0
			a0 = buf
			a0 += hdr_off
			a0 += 40
			invoke _read_be32
			mem64[stack + frame.chcnt] = r0

			// Strict header count validation
			t0 = mem64[stack + frame.tycnt]
			if t0 == 0 then
				r0 = 0
				goto .done
			end
			t1 = mem64[stack + frame.chcnt]
			if t1 == 0 then
				r0 = 0
				goto .done
			end
			t1 = mem64[stack + frame.isstd]
			if t1 ~= 0 then
				if t1 ~= t0 then
					r0 = 0
					goto .done
				end
			end
			t1 = mem64[stack + frame.isut]
			if t1 ~= 0 then
				if t1 ~= t0 then
					r0 = 0
					goto .done
				end
			end

			// Compute body_size = tcnt*(ts_sz+1) + tycnt*6 + chcnt + leap*(ts_sz+4) + isstd + isut
			t0 = mem64[stack + frame.tcnt]
			if ts_sz == 8 then
				t1 = t0
				t1 <<= 3
				t0 += t1
			else
				t1 = t0
				t1 <<= 2
				t0 += t1
			end
			t1 = mem64[stack + frame.tycnt]
			r0 = t1
			r0 <<= 2
			t1 <<= 1
			t0 += r0
			t0 += t1
			t1 = mem64[stack + frame.chcnt]
			t0 += t1
			t1 = mem64[stack + frame.leap]
			if ts_sz == 8 then
				r0 = t1
				r0 <<= 3
				t1 <<= 2
				t0 += r0
				t0 += t1
			else
				t1 <<= 3
				t0 += t1
			end
			t1 = mem64[stack + frame.isstd]
			t0 += t1
			t1 = mem64[stack + frame.isut]
			t0 += t1

			// Overflow-safe bounds check: hdr_off + 44 + body_size <= len
			t1 = len
			t1 -= hdr_off
			t1 -= HDR_SIZE
			if t0 >u t1 then
				r0 = 0
				goto .done
			end
			t1 = hdr_off
			t1 += HDR_SIZE
			t1 += t0
			mem64[stack + frame.body_end] = t1

			// Ensure all offsets fit in u32
			movi @t0, 0xFFFFFFFF
			if len >u t0 then
				if t1 >u t0 then
					r0 = 0
					goto .done
				end
			end

			// Compute section offsets
			// trans_off = hdr_off + 44
			t0 = hdr_off
			t0 += HDR_SIZE
			mem32[out + TzifInfo.trans_off] = t0:32

			// idx_off = trans_off + tcnt * ts_sz
			t1 = mem64[stack + frame.tcnt]
			if ts_sz == 8 then
				t1 <<= 3
			else
				t1 <<= 2
			end
			t0 += t1
			mem32[out + TzifInfo.idx_off] = t0:32

			// Validate EVERY t_indices[k] < typecnt
			let scan_p @ abi.arg1, scan_n @ abi.arg2
			scan_p = buf
			scan_p += t0
			scan_n = mem64[stack + frame.tcnt]
			t1 = mem64[stack + frame.tycnt]
			while scan_n ~= 0 do
				hdr_off = mem8[scan_p]
				if hdr_off >=u t1 then
					r0 = 0
					goto .done
				end
				scan_p += 1
				scan_n -= 1
			end

			// tt_off = idx_off + tcnt
			t1 = mem64[stack + frame.tcnt]
			t0 += t1
			mem32[out + TzifInfo.tt_off] = t0:32

			// Validate EVERY ttinfo[j].abbr_idx < charcnt
			scan_p = buf
			scan_p += t0
			scan_n = mem64[stack + frame.tycnt]
			t1 = mem64[stack + frame.chcnt]
			while scan_n ~= 0 do
				hdr_off = mem8[scan_p + 5]
				if hdr_off >=u t1 then
					r0 = 0
					goto .done
				end
				scan_p += TTINFO_SIZE
				scan_n -= 1
			end

			// abbr_off = tt_off + tycnt * 6
			t1 = mem64[stack + frame.tycnt]
			r0 = t1
			r0 <<= 2
			t1 <<= 1
			t0 += r0
			t0 += t1
			mem32[out + TzifInfo.abbr_off] = t0:32

			// Populate remaining TzifInfo fields
			mem64[out + TzifInfo.data_ptr] = buf
			mem64[out + TzifInfo.data_len] = len
			t0 = mem64[stack + frame.tcnt]
			mem32[out + TzifInfo.timecnt] = t0:32
			t0 = mem64[stack + frame.tycnt]
			mem32[out + TzifInfo.typecnt] = t0:32
			t0 = mem64[stack + frame.chcnt]
			mem32[out + TzifInfo.charcnt] = t0:32
			t0 = mem64[stack + frame.ver]
			mem8[out + TzifInfo.version] = t0
			if ts_sz == 8 then
				t0 = 1
			else
				t0 = 0
			end
			mem8[out + TzifInfo.is_64] = t0
			t0 = 0
			mem16[out + TzifInfo._pad] = t0
			mem32[out + TzifInfo.footer_off] = t0:32
			mem32[out + TzifInfo.footer_len] = t0:32

			// Locate optional trailing \n<POSIX_TZ>\n footer for v2/v3/v4
			t0 = mem64[stack + frame.body_end]
			if ts_sz == 8 then
				if t0 <u len then
					t1 = mem8[buf + t0]
					if t1 ~= 10 then
						r0 = 0
						goto .done
					end
					t0 += 1
					r0 := t0
					while r0 <u len do
						t1 = mem8[buf + r0]
						if t1 == 10 then
							break
						end
						r0 += 1
					end
					if r0 >=u len then
						// Missing closing '\n' -> truncated footer
						r0 = 0
						goto .done
					end
					movi @t1, 0xFFFFFFFF
					if r0 >u t1 then
						r0 = 0
						goto .done
					end
					t1 = r0
					t1 -= t0
					mem32[out + TzifInfo.footer_off] = t0:32
					mem32[out + TzifInfo.footer_len] = t1:32
				end
			end

			r0 = 1
			.done:
		end
		ret
	end

// Lookup UTC timestamp utc_sec in parsed TzifInfo -> populates out: *TzifResult.
// Returns true (1) on success, false (0) on invalid inputs.
lookup:
	do
		let tz_in @ abi.arg0, utc_in @ abi.arg1, out_in @ abi.arg2
		let tz @ abi.s0, utc @ abi.s1, out @ abi.s2, lo @ abi.s3, hi @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if tz_in == 0 then
			r0 = 0
			ret
		end
		if out_in == 0 then
			r0 = 0
			ret
		end
		t0 = mem64[tz_in + TzifInfo.data_ptr]
		if t0 == 0 then
			r0 = 0
			ret
		end
		t0 = mem32[tz_in + TzifInfo.typecnt]
		if t0 == 0 then
			r0 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			tz  := tz_in
			utc := utc_in
			out := out_in

			hi = mem32[tz + TzifInfo.timecnt]
			if hi == 0 then
				// No transitions: try POSIX TZ footer, else ttinfo[0]
				t0 = mem32[tz + TzifInfo.footer_len]
				if t0 ~= 0 then
					a0 := tz
					a1 := utc
					a2 := out
					invoke _eval_posix_tz
					if r0 ~= 0 then
						goto .done
					end
				end
				a0 := tz
				a1 = 0
				a2 := out
				invoke _fill_from_tt
				r0 = 1
				goto .done
			end

			// Check pre-first-transition: use first non-DST ttinfo (RFC 8536 §3.2)
			a0 := tz
			a1 = 0
			invoke _read_trans
			if utc <s r0 then
				lo = 0
				hi = mem32[tz + TzifInfo.typecnt]
				t0 = mem64[tz + TzifInfo.data_ptr]
				t1 = mem32[tz + TzifInfo.tt_off]
				t0 += t1
				a1 = 0
				while lo <u hi do
					t1 = mem8[t0 + 4]
					if t1 == 0 then
						a1 := lo
						break
					end
					t0 += TTINFO_SIZE
					lo += 1
				end
				a0 := tz
				a2 := out
				invoke _fill_from_tt
				r0 = 1
				goto .done
			end

			// Check post-last-transition: try POSIX TZ footer, else last transition
			a0 := tz
			a1 = hi
			a1 -= 1
			invoke _read_trans
			if utc >=s r0 then
				t0 = mem32[tz + TzifInfo.footer_len]
				if t0 ~= 0 then
					a0 := tz
					a1 := utc
					a2 := out
					invoke _eval_posix_tz
					if r0 ~= 0 then
						goto .done
					end
				end
				t0 = mem64[tz + TzifInfo.data_ptr]
				t1 = mem32[tz + TzifInfo.idx_off]
				t0 += t1
				hi -= 1
				a1 = mem8[t0 + hi]
				a0 := tz
				a2 := out
				invoke _fill_from_tt
				r0 = 1
				goto .done
			end

			// O(log N) binary search: find largest i in [0, timecnt) with trans[i] <= utc
			lo = 0
			while lo <u hi do
				a1 = hi
				a1 -= lo
				a1 >>= 1
				a1 += lo
				a0 := tz
				invoke _read_trans
				// Recompute mid = lo + ((hi - lo) >> 1)
				t0 = hi
				t0 -= lo
				t0 >>= 1
				t0 += lo
				if r0 <=s utc then
					lo = t0
					lo += 1
				else
					hi := t0
				end
			end

			lo -= 1
			t0 = mem64[tz + TzifInfo.data_ptr]
			t1 = mem32[tz + TzifInfo.idx_off]
			t0 += t1
			a1 = mem8[t0 + lo]
			a0 := tz
			a2 := out
			invoke _fill_from_tt
			r0 = 1
			.done:
		end
		ret
	end

end
