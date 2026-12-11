// tools/defogger/desc/lookup_portable.asm — Portable KHD v1 Validator & O(log n) Lookup Library
// Targets: sysv_x64, aapcs64, darwin_a64. Zero OS dependencies, 0 bytes emitted on import.
// Regions: text

import "defogger/desc/schema.asm" as khd

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract validate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract find_section
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract str_ptr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract find_space
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

contract find_space_by_name
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract find_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract find_reg_by_name
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// find_section(base=arg0, kind=arg1) -> ret0=KhdDirEntry* or 0
find_section:
	do
		let base @ abi.arg0, kind @ abi.arg1
		let count @ abi.arg2, cur @ abi.arg3
		let off @ abi.t0, k @ abi.t1, rv @ abi.ret0

		if base == 0 then
			rv = 0
			ret
		end
		count:32 = mem32[base + khd.KhdHeader.dir_count]
		if count == 0 then
			rv = 0
			ret
		end
		off:32 = mem32[base + khd.KhdHeader.dir_off]
		cur = base
		cur += off
		while count >u 0 do
			k:32 = mem32[cur + khd.KhdDirEntry.kind]
			if k == kind then
				rv := cur
				ret
			end
			cur += khd.KhdDirEntry.SIZE
			count -= 1
		end
		rv = 0
		ret
	end

// str_ptr(base=arg0, str_off=arg1) -> ret0=cstr_ptr or 0
str_ptr:
	do
		let base @ abi.arg0, soff @ abi.arg1
		let base_off @ abi.t0, end_off @ abi.t1, rv @ abi.ret0

		if base == 0 then
			rv = 0
			ret
		end
		base_off:32 = mem32[base + khd.KhdHeader.str_off]
		end_off:32 = mem32[base + khd.KhdHeader.str_size]
		if soff <u base_off then
			rv = 0
			ret
		end
		end_off += base_off
		if soff >=u end_off then
			rv = 0
			ret
		end
		base += soff
		rv := base
		ret
	end

// validate(base=arg0, len=arg1) -> ret0=khd.OK (0) or khd.ERR_*
validate:
	do
		let base @ abi.s0, total @ abi.s1, dir_cur @ abi.s2
		let dir_rem @ abi.s3, sec_ptr @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rec_kind @ abi.arg2, rec_cnt @ abi.arg3, rec_off @ abi.arg4, rec_esz @ abi.arg5
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(sec_cnt: u64, prev_sp: u64, prev_off: u64), align 16
			base := a0
			if base == 0 then
				rv = khd.ERR_NULL
				goto .done
			end
			if a1 <u khd.KhdHeader.SIZE then
				rv = khd.ERR_TOO_SMALL
				goto .done
			end
			t0:32 = mem32[base + khd.KhdHeader.magic]
			movi @t1, khd.MAGIC
			if t0 ~= t1 then
				rv = khd.ERR_BAD_MAGIC
				goto .done
			end
			t0 = mem16[base + khd.KhdHeader.ver_major]
			if t0 ~= khd.VER_MAJOR then
				rv = khd.ERR_BAD_VERSION
				goto .done
			end
			total:32 = mem32[base + khd.KhdHeader.total_size]
			if total <u khd.KhdHeader.SIZE then
				rv = khd.ERR_BAD_SIZE
				goto .done
			end
			if total >u a1 then
				rv = khd.ERR_BAD_SIZE
				goto .done
			end

			// Validate string table bounds & NUL termination
			t0:32 = mem32[base + khd.KhdHeader.str_off]
			t1:32 = mem32[base + khd.KhdHeader.str_size]
			rec_kind = t0
			rec_kind += t1
			if rec_kind >u total then
				rv = khd.ERR_BAD_STRTAB
				goto .done
			end
			if t1 ~= 0 then
				rec_kind -= 1
				rec_cnt = mem8[base + rec_kind]
				if rec_cnt ~= 0 then
					rv = khd.ERR_BAD_STRTAB
					goto .done
				end
			end

			// Validate directory bounds
			rec_kind:32 = mem32[base + khd.KhdHeader.dir_off]
			dir_rem:32 = mem32[base + khd.KhdHeader.dir_count]
			t0 = dir_rem
			t0 <<= 4
			t0 += rec_kind
			if t0 >u total then
				rv = khd.ERR_BAD_DIR
				goto .done
			end
			dir_cur = base
			dir_cur += rec_kind

			while dir_rem >u 0 do
				rec_kind:32 = mem32[dir_cur + khd.KhdDirEntry.kind]
				rec_cnt:32 = mem32[dir_cur + khd.KhdDirEntry.count]
				rec_off:32 = mem32[dir_cur + khd.KhdDirEntry.offset]
				rec_esz:32 = mem32[dir_cur + khd.KhdDirEntry.entry_size]

				// Expected entry size by kind
				t0 = 0
				match rec_kind
					when khd.KIND_DEVICE then
						t0 = khd.KhdDevice.SIZE
					when khd.KIND_SPACE then
						t0 = khd.KhdSpace.SIZE
					when khd.KIND_REG then
						t0 = khd.KhdReg.SIZE
					when khd.KIND_FIELD then
						t0 = khd.KhdField.SIZE
					when khd.KIND_ENUM then
						t0 = khd.KhdEnum.SIZE
					when khd.KIND_PKT_FAMILY then
						t0 = khd.KhdPktFamily.SIZE
					when khd.KIND_PKT_OPCODE then
						t0 = khd.KhdPktOpcode.SIZE
					when khd.KIND_PKT_FIELD then
						t0 = khd.KhdPktField.SIZE
					when khd.KIND_PROTOCOL then
						t0 = khd.KhdProtocol.SIZE
					else
						rv = khd.ERR_BAD_ENTRY_SIZE
						goto .done
				end
				if rec_esz ~= t0 then
					rv = khd.ERR_BAD_ENTRY_SIZE
					goto .done
				end

				// Section bounds: offset + count * entry_size <= total
				t1 = rec_cnt
				t1 *= rec_esz
				t1 += rec_off
				if t1 >u total then
					rv = khd.ERR_BAD_SECTION
					goto .done
				end

				// Check sortedness & field slices for KIND_REG
				if rec_kind == khd.KIND_REG then
					sec_ptr = base
					sec_ptr += rec_off
					mem64[stack + frame.sec_cnt] = rec_cnt
					t0 = 0
					while t0 <u rec_cnt do
						t1:32 = mem32[sec_ptr + khd.KhdReg.field_count]
						if t1 ~= 0 then
							rec_off:32 = mem32[sec_ptr + khd.KhdReg.field_off]
							rec_esz = khd.KhdField.SIZE
							t1 *= rec_esz
							t1 += rec_off
							if t1 >u total then
								rv = khd.ERR_BAD_SLICE
								goto .done
							end
						end
						rec_off:32 = mem32[sec_ptr + khd.KhdReg.space_id]
						rec_esz = mem64[sec_ptr + khd.KhdReg.offset]
						if t0 ~= 0 then
							t1 = mem64[stack + frame.prev_sp]
							if t1 >u rec_off then
								rv = khd.ERR_UNSORTED_REGS
								goto .done
							end
							if t1 == rec_off then
								t1 = mem64[stack + frame.prev_off]
								if t1 >u rec_esz then
									rv = khd.ERR_UNSORTED_REGS
									goto .done
								end
							end
						end
						mem64[stack + frame.prev_sp] = rec_off
						mem64[stack + frame.prev_off] = rec_esz
						sec_ptr += khd.KhdReg.SIZE
						t0 += 1
						rec_cnt = mem64[stack + frame.sec_cnt]
					end
				end

				dir_cur += khd.KhdDirEntry.SIZE
				dir_rem -= 1
			end

			rv = khd.OK
.done:
		end
		ret
	end

// find_space(base=arg0, space_id=arg1) -> ret0=KhdSpace* or 0
find_space:
	do
		let base @ abi.s0, sp_id @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let cur @ abi.arg2, rem @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.lr, align 16
			base := a0
			sp_id := a1
			a1 = khd.KIND_SPACE
			invoke find_section
			if rv == 0 then
				goto .done
			end
			rem:32 = mem32[rv + khd.KhdDirEntry.count]
			t0:32 = mem32[rv + khd.KhdDirEntry.offset]
			cur = base
			cur += t0
			while rem >u 0 do
				t0:32 = mem32[cur + khd.KhdSpace.space_id]
				if t0 == sp_id then
					rv := cur
					goto .done
				end
				cur += khd.KhdSpace.SIZE
				rem -= 1
			end
			rv = 0
.done:
		end
		ret
	end

// find_space_by_name(base=arg0, name_ptr=arg1, name_len=arg2) -> ret0=KhdSpace* or 0
find_space_by_name:
	do
		let base @ abi.s0, nptr @ abi.s1, nlen @ abi.s2
		let cur @ abi.s3, rem @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			base := a0
			nptr := a1
			nlen := a2
			a1 = khd.KIND_SPACE
			invoke find_section
			if rv == 0 then
				goto .done
			end
			rem:32 = mem32[rv + khd.KhdDirEntry.count]
			t0:32 = mem32[rv + khd.KhdDirEntry.offset]
			cur = base
			cur += t0
			while rem >u 0 do
				a0 := base
				a1:32 = mem32[cur + khd.KhdSpace.name_off]
				invoke str_ptr
				if rv ~= 0 then
					a0 := rv
					a1 := nptr
					a2 := nlen
					invoke _cstr_eq_span
					if rv ~= 0 then
						rv := cur
						goto .done
					end
				end
				cur += khd.KhdSpace.SIZE
				rem -= 1
			end
			rv = 0
.done:
		end
		ret
	end

// find_reg(base=arg0, space_id=arg1, offset=arg2, gen_mask=arg3) -> ret0=KhdReg* or 0
// O(log n) binary search on sorted (space_id, offset) KhdReg table.
find_reg:
	do
		let base @ abi.s0, sp_id @ abi.s1, target_off @ abi.s2, gmask @ abi.s3
		let regs_base @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let lo @ abi.arg4, hi @ abi.arg5
		let mid @ abi.t0, entry @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(cnt: u64), align 16
			base := a0
			sp_id := a1
			target_off := a2
			gmask := a3
			a1 = khd.KIND_REG
			invoke find_section
			if rv == 0 then
				goto .done
			end
			hi:32 = mem32[rv + khd.KhdDirEntry.count]
			if hi == 0 then
				rv = 0
				goto .done
			end
			mem64[stack + frame.cnt] = hi
			mid:32 = mem32[rv + khd.KhdDirEntry.offset]
			regs_base = base
			regs_base += mid
			lo = 0

			while lo <u hi do
				mid = hi
				mid -= lo
				mid >>= 1
				mid += lo
				a0 = mid
				a1 = khd.KhdReg.SIZE
				a0 *= a1
				entry = regs_base
				entry += a0

				a0:32 = mem32[entry + khd.KhdReg.space_id]
				if a0 <u sp_id then
					lo = mid
					lo += 1
				elseif a0 >u sp_id then
					hi = mid
				else
					a1 = mem64[entry + khd.KhdReg.offset]
					if a1 <u target_off then
						lo = mid
						lo += 1
					elseif a1 >u target_off then
						hi = mid
					else
						// Exact (space_id, offset) match: check gen_mask
						if gmask == 0 then
							rv := entry
							goto .done
						end
						a2:32 = mem32[entry + khd.KhdReg.gen_mask]
						a2 &= gmask
						if a2 ~= 0 then
							rv := entry
							goto .done
						end
						rv = 0
						goto .done
					end
				end
			end
			rv = 0
.done:
		end
		ret
	end

// find_reg_by_name(base=arg0, space_id=arg1, name_ptr=arg2, name_len=arg3) -> ret0=KhdReg* or 0
find_reg_by_name:
	do
		let base @ abi.s0, sp_id @ abi.s1, nptr @ abi.s2, nlen @ abi.s3
		let cur @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(rem: u64), align 16
			base := a0
			sp_id := a1
			nptr := a2
			nlen := a3
			a1 = khd.KIND_REG
			invoke find_section
			if rv == 0 then
				goto .done
			end
			t0:32 = mem32[rv + khd.KhdDirEntry.count]
			mem64[stack + frame.rem] = t0
			t0:32 = mem32[rv + khd.KhdDirEntry.offset]
			cur = base
			cur += t0
.loop:
			t0 = mem64[stack + frame.rem]
			if t0 == 0 then
				rv = 0
				goto .done
			end
			t0:32 = mem32[cur + khd.KhdReg.space_id]
			if sp_id == 0 then
				goto .try_name
			end
			if t0 == sp_id then
.try_name:
				a0 := base
				a1:32 = mem32[cur + khd.KhdReg.name_off]
				invoke str_ptr
				if rv ~= 0 then
					a0 := rv
					a1 := nptr
					a2 := nlen
					invoke _cstr_eq_span
					if rv ~= 0 then
						rv := cur
						goto .done
					end
				end
			end
			cur += khd.KhdReg.SIZE
			t0 = mem64[stack + frame.rem]
			t0 -= 1
			mem64[stack + frame.rem] = t0
			goto .loop
.done:
		end
		ret
	end

// Internal helper: _cstr_eq_span(cstr=arg0, span_ptr=arg1, span_len=arg2) -> ret0=1 if equal else 0
contract _cstr_eq_span
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
_cstr_eq_span:
	do
		let zstr @ abi.arg0, span @ abi.arg1, slen @ abi.arg2
		let idx @ abi.arg3, byte_a @ abi.t0, byte_b @ abi.t1, rv @ abi.ret0

		idx = 0
		while idx <u slen do
			byte_a = mem8[zstr + idx]
			byte_b = mem8[span + idx]
			if byte_a ~= byte_b then
				rv = 0
				ret
			end
			idx += 1
		end
		byte_a = mem8[zstr + idx]
		if byte_a == 0 then
			rv = 1
		else
			rv = 0
		end
		ret
	end

end
