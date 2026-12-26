// std/unicode/props.asm — Layer 1: Freestanding Unicode 17.0.0 Property Escape Tables & Queries
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable across all 6 canonical ABIs. Regions: rodata, text
//
// Tables ported verbatim from espresso/uprops.asm (Unicode 17.0.0):
//   1714 property expressions, 367 unique range sets, 7 string properties.
// Each range blob is ULEB128 delta-encoded: (delta_lo, span) pairs where
// lo = previous_hi + delta_lo and hi = lo + span. lookup/basic_emoji_ranges
// return the blob byte length; contains consumes that byte length directly.

module_version 1, 0, 0

alias UPROP_COUNT = props_data.UPROP_COUNT
alias UPROP_STR_COUNT = props_data.UPROP_STR_COUNT
alias UPROP_BE_RANGES_LEN = props_data.UPROP_BE_RANGES_LEN

// ============================================================================
// Contracts (Unified Portable 6-ABI)
// ============================================================================

// hydro: function lookup(name: *const u8, name_len: u32): (*const u8, u32)
contract lookup
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function lookup_strings(name: *const u8, name_len: u32): (*const u8, u32)
contract lookup_strings
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 112
	stack_net 0
end

// hydro: function basic_emoji_ranges(): (*const u8, u32)
contract basic_emoji_ranges
	inputs    none
	outputs   abi.ret0, abi.ret1
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function contains(blob: *const u8, count: u32, cp: u32): bool
contract contains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.ret1, flags
	stack_max 96
	stack_net 0
end

contract _uleb_next
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Unicode 17.0.0 Property Tables
// ============================================================================
region rodata, align=4
	include once "props_data.inc"

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// Decode one ULEB128 value at blob[pos..endp]: returns (value, next_pos).
_uleb_next:
	do
		let blob_in @ abi.arg0, pos_in @ abi.arg1, endp @ abi.arg2
		let blob @ abi.t0, pos @ abi.t1
		let b @ abi.arg0, tmp @ abi.arg1, val @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		blob = blob_in
		pos = pos_in
		val = 0
		if pos <u endp then
			b = mem8[blob + pos]
			pos += 1
			tmp = b
			tmp &= 0x7F
			val = tmp
			if b >=u 0x80 then
				if pos <u endp then
					b = mem8[blob + pos]
					pos += 1
					tmp = b
					tmp &= 0x7F
					tmp <<= 7
					val |= tmp
					if b >=u 0x80 then
						if pos <u endp then
							b = mem8[blob + pos]
							pos += 1
							tmp = b
							tmp &= 0x7F
							tmp <<= 14
							val |= tmp
							if b >=u 0x80 then
								if pos <u endp then
									b = mem8[blob + pos]
									pos += 1
									tmp = b
									tmp &= 0x7F
									tmp <<= 21
									val |= tmp
								end
							end
						end
					end
				end
			end
		end
		r0 = val
		r1 = pos
		ret
	end

// Binary search a property name/alias; returns (ULEB128 blob pointer, blob byte length) or (0, 0).
lookup:
	do
		let name_in @ abi.arg0, len_in @ abi.arg1
		let name_p @ abi.s0, name_l @ abi.s1, lo @ abi.s2, hi @ abi.s3, mid @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if name_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(entry: u64, key_ptr: u64, res_ptr: u64, res_len: u64), align 16
			name_p = name_in
			name_l = len_in
			name_l <<= 32
			name_l >>= 32
			lo = 0
			hi = UPROP_COUNT
			t0 = 0
			mem64[stack + frame.res_ptr] = t0
			mem64[stack + frame.res_len] = t0
			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo
				t0 = mid
				t0 <<= 1
				t0 += mid
				t0 <<= 2
				addr @t1, props_data._props_table
				t0 += t1
				mem64[stack + frame.entry] = t0
				t1 = mem32[t0]
				addr @a0, props_data._props_names
				t1 += a0
				mem64[stack + frame.key_ptr] = t1
				t0 = mem16[t0 + 4]
				a1 = t1
				a2 = t0
				t0 = 0
				a3 = 0
				while t0 <u name_l do
					if t0 >=u a2 then
						a3 = 2
						break
					end
					t1 = mem8[name_p + t0]
					a0 = mem8[a1 + t0]
					if t1 <u a0 then
						a3 = 1
						break
					end
					if t1 >u a0 then
						a3 = 2
						break
					end
					t0 += 1
				end
				if a3 == 0 then
					if name_l <u a2 then
						a3 = 1
					end
				end
				if a3 == 0 then
					t0 = mem64[stack + frame.entry]
					t1 = mem16[t0 + 6]
					mem64[stack + frame.res_len] = t1
					t1 = mem32[t0 + 8]
					addr @a0, props_data._props_blobs
					t1 += a0
					mem64[stack + frame.res_ptr] = t1
					break
				end
				if a3 == 1 then
					hi = mid
				else
					lo = mid
					lo += 1
				end
			end
			t0 = mem64[stack + frame.res_ptr]
			t1 = mem64[stack + frame.res_len]
			r0 = t0
			r1 = t1
		end
		ret
	end

// Exact-name lookup for Unicode properties of strings; returns (blob pointer, tagged byte length) or (0, 0).
lookup_strings:
	do
		let name_in @ abi.arg0, len_in @ abi.arg1
		let name_p @ abi.s0, name_l @ abi.s1, idx @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if name_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if len_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		frame save abi.s0, abi.s1, abi.s2, locals(entry: u64, res_ptr: u64, res_len: u64), align 16
			name_p = name_in
			name_l = len_in
			name_l <<= 32
			name_l >>= 32
			t0 = 0
			mem64[stack + frame.res_ptr] = t0
			mem64[stack + frame.res_len] = t0
			idx = 0
			while idx <u UPROP_STR_COUNT do
				t0 = idx
				t0 <<= 4
				addr @t1, props_data._props_str_table
				t0 += t1
				t1 = mem32[t0 + 4]
				if t1 == name_l then
					mem64[stack + frame.entry] = t0
					a1 = mem32[t0]
					addr @a0, props_data._props_str_names
					a1 += a0
					t0 = 0
					a2 = 1
					while t0 <u name_l do
						t1 = mem8[name_p + t0]
						a3 = mem8[a1 + t0]
						if t1 ~= a3 then
							a2 = 0
							break
						end
						t0 += 1
					end
					if a2 ~= 0 then
						t0 = mem64[stack + frame.entry]
						t1 = mem32[t0 + 8]
						addr @a0, props_data._props_str_blobs
						t1 += a0
						mem64[stack + frame.res_ptr] = t1
						t1 = mem32[t0 + 12]
						mem64[stack + frame.res_len] = t1
						break
					end
				end
				idx += 1
			end
			t0 = mem64[stack + frame.res_ptr]
			t1 = mem64[stack + frame.res_len]
			r0 = t0
			r1 = t1
		end
		ret
	end

// Single-codepoint ranges for Basic_Emoji; returns (ULEB128 blob pointer, blob byte length).
basic_emoji_ranges:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1

		addr @r0, props_data._props_be_ranges
		r1 = UPROP_BE_RANGES_LEN
		ret
	end

// Membership test over a ULEB128 delta-encoded range blob of `count` bytes.
contains:
	do
		let blob_in @ abi.arg0, end_in @ abi.arg1, cp_in @ abi.arg2
		let blob @ abi.s0, endp @ abi.s1, cp @ abi.s2, pos @ abi.s3, cur_hi @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		if blob_in == 0 then
			r0 = 0
			ret
		end
		t0 = end_in
		t0 <<= 32
		t0 >>= 32
		if t0 == 0 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res: u64, lo: u64), align 16
			blob = blob_in
			endp = end_in
			endp <<= 32
			endp >>= 32
			cp = cp_in
			cp <<= 32
			cp >>= 32
			pos = 0
			cur_hi = 0
			t0 = 0
			mem64[stack + frame.res] = t0
			while pos <u endp do
				a0 = blob
				a1 = pos
				a2 = endp
				invoke _uleb_next
				pos = r1
				if pos >=u endp then
					break
				end
				t0 = cur_hi
				t0 += r0
				mem64[stack + frame.lo] = t0
				a0 = blob
				a1 = pos
				a2 = endp
				invoke _uleb_next
				pos = r1
				t1 = mem64[stack + frame.lo]
				t0 = t1
				t0 += r0
				cur_hi = t0
				if cp <u t1 then
					break
				end
				if cp <=u t0 then
					t0 = 1
					mem64[stack + frame.res] = t0
					break
				end
			end
			r0 = mem64[stack + frame.res]
		end
		ret
	end

end
