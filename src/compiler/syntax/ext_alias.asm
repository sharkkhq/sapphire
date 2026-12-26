// Portable contracts

contract resolve_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end
contract is_guard_term
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end
contract compound_to_binop
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract mem_width
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, flags
	stack_max 64
	stack_net 0
end
contract extend_kind
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, flags
	stack_max 64
	stack_net 0
end
contract check_unmapped_pin
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 896
	stack_net 0
end
contract bind_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract mmio_width
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract bitop_kind
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract fpop_kind
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract al_role_bit
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract al_record
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract al_read
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract al_write
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract al_copy
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end
contract al_clear
	inputs    abi.arg0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract al_join
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end
contract al_loop_push
	inputs    abi.arg0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract al_loop_check_back
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract al_check_ret
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract al_write_bit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end
contract al_find_contract
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract al_check_invoke
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract al_goto_label
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract al_define_label
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ---- Cross-Target `let` Alias Clobber Tracker (#42, #96, #98) ----
// Cross-ABI simultaneous reaching-writer & ret-clobber mask (`EC_AL_MASK`):
//   slot 0 (aapcs64 x0):   bit 0 = arg0, bit 1 = ret0
//   slot 1 (aapcs64 x1):   bit 2 = arg1, bit 3 = ret1
//   slot 2 (sysv_x64 rdx): bit 4 = arg2, bit 5 = ret1
//   bit 6 (64) = DEAD (current control-flow path terminated)
//   bits 8..10 (256 << slot) = live ret0/ret1 overwritten by colliding arg alias (checked at `ret`)
//   bits 12..14 (4096 << slot) = 64-bit same-slot handoff (`ret_shared`; arg write sets clob bit)

align 4
// al_role_bit(a0=ctx, a1=name) -> r0=role_bit (0=arg0, 1=ret0, 2=arg1, 3=ret1[also bit 5], 4=arg2) or -1
al_role_bit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, name @ abi.s1, idx @ abi.s2, aliases @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			name = a1
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				r0 = -1
				goto .arb_ret
			end
			invoke ext_helpers.find_alias
			if r0 <s 0 then
				r0 = -1
				goto .arb_ret
			end
			if r1 <s 0 then
				r0 = -1
				goto .arb_ret
			end
			// Normalize (r0, r1) to (a64_reg, x64_reg) regardless of active ST_ABI
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == sapphire.ABI_SYSV_X64 then
				t1 = r0
				r0 = r1
				r1 = t1
			elseif t0 == sapphire.ABI_DARWIN_X64 then
				t1 = r0
				r0 = r1
				r1 = t1
			elseif t0 == sapphire.ABI_WIN64_X64 then
				t1 = r0
				r0 = r1
				r1 = t1
			elseif t0 ~= sapphire.ABI_AAPCS64 then
				if t0 ~= sapphire.ABI_DARWIN_A64 then
					if t0 ~= sapphire.ABI_WIN64_A64 then
						r0 = -1
						goto .arb_ret
					end
				end
			end
			if r0 == 0 then
				if r1 == 7 then
					r0 = 0
					goto .arb_ret
				elseif r1 == 1 then
					if t0 == sapphire.ABI_WIN64_X64 then
						r0 = 0
						goto .arb_ret
					end
				elseif r1 == 0 then
					r0 = 1
					goto .arb_ret
				end
			elseif r0 == 1 then
				if r1 == 6 then
					r0 = 2
					goto .arb_ret
				elseif r1 == 2 then
					if t0 == sapphire.ABI_WIN64_X64 then
						// On win64_x64 both abi.arg1 and abi.ret1 resolve to (x1, rdx);
						// disambiguate via the alias's recorded abi_role (+24).
						idx = mem64[ctx + ext.EC_ALIAS_LEN]
						aliases = mem64[ctx + ext.EC_ALIASES]
						if idx ~= 0 then
							repeat
								idx -= 1
								t0 = idx
								t0 <<= 5
								t0 += aliases
								a1 = mem64[t0]
								a0 = name
								invoke sys.streq
								if r0 ~= 0 then
									t0 = idx
									t0 <<= 5
									t0 += aliases
									a0 = mem64[t0 + 24]
									if a0 ~= 0 then
										addr.near @a1, ext.ext_s_arg1
										invoke sys.streq
										if r0 ~= 0 then
											r0 = 2
											goto .arb_ret
										end
									end
									break
								end
							until idx == 0
						end
					end
					r0 = 3
					goto .arb_ret
				end
			elseif r0 == 2 then
				if r1 == 2 then
					r0 = 4
					goto .arb_ret
				end
			end
			r0 = -1
			.arb_ret:
		end
		ret
	end

align 4
// al_record(a0=ctx, a1=line, a2=rd_name, a3=wr_name, a4=wr_line, a5=slot)
al_record:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let file @ abi.s0, line @ abi.s1, rdn @ abi.s2, wrn @ abi.s3, arr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wline: u64, slot: u64, idx: u64, cnt: u64), align 16
			file = mem64[a0 + ext.EC_FILE]
			line = a1
			rdn = a2
			wrn = a3
			mem64[stack + frame.wline] = a4
			mem64[stack + frame.slot] = a5
			if rdn == 0 then
				goto .alr_ret
			end
			if wrn == 0 then
				goto .alr_ret
			end
			arr = mem64[state + sapphire.ST_AL_CLOBS]
			if arr == 0 then
				movi @a0, 1024 * sapphire.ALC_SIZE
				invoke sys.alloc
				arr = r0
				mem64[state + sapphire.ST_AL_CLOBS] = arr
			end
			t0 = mem64[state + sapphire.ST_AL_CLOB_LEN]
			mem64[stack + frame.cnt] = t0
			// Deduplicate identical (file, line, rd_name, slot)
			t0 = 0
			mem64[stack + frame.idx] = t0
			while t0 >=s 0 do
				t1 = mem64[stack + frame.cnt]
				if t0 >=s t1 then
					break
				end
				a0 = sapphire.ALC_SIZE
				a0 *= t0
				a0 += arr
				t1 = mem64[a0 + sapphire.ALC_LINE]
				if t1 == line then
					t1 = mem64[a0 + sapphire.ALC_SLOT]
					a1 = mem64[stack + frame.slot]
					if t1 == a1 then
						a1 = mem64[a0 + sapphire.ALC_FILE]
						if a1 == file then
							a0 = mem64[a0 + sapphire.ALC_RD]
							a1 = rdn
							invoke sys.streq
							if r0 ~= 0 then
								goto .alr_ret
							end
						end
					end
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
			end
			t0 = mem64[stack + frame.cnt]
			movi @t1, 1024
			if t0 >=s t1 then
				goto .alr_ret
			end
			a0 = sapphire.ALC_SIZE
			a0 *= t0
			a0 += arr
			mem64[a0 + sapphire.ALC_FILE] = file
			mem64[a0 + sapphire.ALC_LINE] = line
			mem64[a0 + sapphire.ALC_RD] = rdn
			mem64[a0 + sapphire.ALC_WR] = wrn
			t1 = mem64[stack + frame.wline]
			mem64[a0 + sapphire.ALC_WLINE] = t1
			t1 = mem64[stack + frame.slot]
			mem64[a0 + sapphire.ALC_SLOT] = t1
			t0 += 1
			mem64[state + sapphire.ST_AL_CLOB_LEN] = t0
			.alr_ret:
		end
		ret
	end

align 4
// al_read(a0=ctx, a1=name, a2=line)
al_read:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, b @ abi.s3, ob @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			name = a1
			line = a2
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .ard_ret
			end
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t0 &= 64
			if t0 ~= 0 then
				goto .ard_ret
			end
			a0 = ctx
			a1 = name
			invoke al_role_bit
			if r0 <s 0 then
				goto .ard_ret
			end
			b = r0
			.ard_bit:
			ob = b
			ob ~= 1                         // conflicting role bit
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t1 = 1
			if_arch aarch64
				lsl @t1, @t1, @ob
			elseif_arch x86
				mov rcx, @ob
				shl @t1, cl
			end
			t0 &= t1
			if t0 ~= 0 then
				a0 = ctx
				a1 = line
				a2 = name
				t0 = mem64[ctx + ext.EC_AL_WNAME]
				a3 = mem64[t0 + ob * 8]
				t0 = mem64[ctx + ext.EC_AL_WLINE]
				a4 = mem64[t0 + ob * 8]
				a5 = b
				a5 >>= 1
				invoke al_record
			end
			// Record first-read in active loop frame if this slot has not been written yet in loop
			t0 = mem64[ctx + ext.EC_LOOP_LEN]
			if t0 >s 0 then
				t0 -= 1
				t0 <<= 7
				a0 = mem64[ctx + ext.EC_AL_LOOPS]
				a0 += t0
				t1 = b
				t1 &= ~1
				a1 = 3
				if_arch aarch64
					lsl @a1, @a1, @t1
				elseif_arch x86
					mov rcx, @t1
					shl @a1, cl
				end
				t0 = mem64[a0 + ext.ALF_WRITTEN]
				t0 &= a1
				if t0 == 0 then
					a1 = 1
					if_arch aarch64
						lsl @a1, @a1, @b
					elseif_arch x86
						mov rcx, @b
						shl @a1, cl
					end
					t0 = mem64[a0 + ext.ALF_FREADS]
					t1 = t0
					t1 &= a1
					if t1 == 0 then
						t0 |= a1
						mem64[a0 + ext.ALF_FREADS] = t0
						a1 = a0
						a1 += ext.ALF_FR_NAME
						mem64[a1 + b * 8] = name
						a1 = a0
						a1 += ext.ALF_FR_LINE
						mem64[a1 + b * 8] = line
					end
				end
			end
			// abi.ret1 (bit 3) also collides with abi.arg2 on sysv_x64 (bit 5)
			if b == 3 then
				b = 5
				goto .ard_bit
			end
			.ard_ret:
		end
		ret
	end

align 4
// al_write_bit(a0=ctx, a1=b, a2=name, a3=line) — updates a single role bit (0..5) in EC_AL_MASK
al_write_bit:
	do
		let ctx @ abi.arg0, b @ abi.arg1, name @ abi.arg2, line_in @ abi.arg3
		let slot_bits @ abi.arg4, bit_mask @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let line @ abi.s0, clob_bit @ abi.s1
		frame save abi.s0, abi.s1, align 16
			line = line_in
			t1 = b
			t1 &= ~1
			slot_bits = 3
			bit_mask = 1
			if_arch aarch64
				lsl @slot_bits, @slot_bits, @t1
				lsl @bit_mask, @bit_mask, @b
			elseif_arch x86
				mov rcx, @t1
				shl @slot_bits, cl
				mov rcx, @b
				shl @bit_mask, cl
			end
			clob_bit = 256
			if b >=u 4 then
				clob_bit = 1024
			elseif b >=u 2 then
				clob_bit = 512
			end
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t1 = b
			t1 &= 1
			if t1 ~= 0 then
				// Writing ret0/ret1 clears both clob_bit (256<<slot) and shared_bit (4096<<slot)
				t1 = clob_bit
				t1 <<= 4
				t1 |= clob_bit
				t1 = ~t1
				t0 &= t1
			else
				// Writing arg0/arg1/arg2: if ret bit OR shared_bit is set, mark clob_bit
				t1 = clob_bit
				t1 <<= 4
				line_in = bit_mask
				line_in <<= 1
				line_in |= t1
				line_in &= t0
				if line_in ~= 0 then
					t0 |= clob_bit
				end
				// Clear shared_bit since arg was mutated
				t1 = ~t1
				t0 &= t1
			end
			t1 = slot_bits
			t1 = ~t1
			t0 &= t1
			t0 |= bit_mask
			mem64[ctx + ext.EC_AL_MASK] = t0
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			mem64[t0 + b * 8] = name
			t0 = mem64[ctx + ext.EC_AL_WLINE]
			mem64[t0 + b * 8] = line
			// Mark slot as written in active loop frame
			t0 = mem64[ctx + ext.EC_LOOP_LEN]
			if t0 >s 0 then
				t0 -= 1
				t0 <<= 7
				t1 = mem64[ctx + ext.EC_AL_LOOPS]
				t1 += t0
				t0 = mem64[t1 + ext.ALF_WRITTEN]
				t0 |= slot_bits
				mem64[t1 + ext.ALF_WRITTEN] = t0
			end
		end
		ret
	end

align 4
// al_write(a0=ctx, a1=name, a2=line)
al_write:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, b @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			name = a1
			line = a2
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .awr_ret
			end
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t0 &= 64
			if t0 ~= 0 then
				goto .awr_ret
			end
			a0 = ctx
			a1 = name
			invoke al_role_bit
			if r0 <s 0 then
				goto .awr_ret
			end
			b = r0
			a0 = ctx
			a1 = b
			a2 = name
			a3 = line
			invoke al_write_bit
			if b == 3 then
				a0 = ctx
				a1 = 5
				a2 = name
				a3 = line
				invoke al_write_bit
			end
			.awr_ret:
		end
		ret
	end

align 4
// al_copy(a0=ctx, a1=dst_name, a2=src_name, a3=line)
// Handles `d := s` and `d = s`: reads src first; for 64-bit same-slot handoffs clears slot bits & sets ret_shared.
al_copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, dname @ abi.s1, sname @ abi.s2, line @ abi.s3, bd @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bs: u64, slot: u64, extra: u64, rname: u64), align 16
			ctx = a0
			dname = a1
			sname = a2
			line = a3
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .acp_ret
			end
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t0 &= 64
			if t0 ~= 0 then
				goto .acp_ret
			end
			// Always check source read first
			a0 = ctx
			a1 = sname
			a2 = line
			invoke al_read
			t0 = mem64[ctx + ext.EC_W32]
			if t0 ~= 0 then
				a0 = ctx
				a1 = dname
				a2 = line
				invoke al_write
				goto .acp_ret
			end
			a0 = ctx
			a1 = dname
			invoke al_role_bit
			bd = r0
			a0 = ctx
			a1 = sname
			invoke al_role_bit
			mem64[stack + frame.bs] = r0
			t0 = -1
			mem64[stack + frame.slot] = t0
			mem64[stack + frame.extra] = t0
			mem64[stack + frame.rname] = dname
			if bd == 0 then
				if r0 == 1 then
					t0 = 0
					mem64[stack + frame.slot] = t0
					mem64[stack + frame.rname] = sname
				end
			elseif bd == 1 then
				if r0 == 0 then
					t0 = 0
					mem64[stack + frame.slot] = t0
				end
			elseif bd == 2 then
				if r0 == 3 then
					t0 = 1
					mem64[stack + frame.slot] = t0
					mem64[stack + frame.rname] = sname
				end
			elseif bd == 3 then
				if r0 == 2 then
					t0 = 1
					mem64[stack + frame.slot] = t0
					t0 = 5
					mem64[stack + frame.extra] = t0
				elseif r0 == 4 then
					t0 = 2
					mem64[stack + frame.slot] = t0
					t0 = 3
					mem64[stack + frame.extra] = t0
				end
			elseif bd == 4 then
				if r0 == 3 then
					t0 = 2
					mem64[stack + frame.slot] = t0
					mem64[stack + frame.rname] = sname
				end
			end
			t0 = mem64[stack + frame.slot]
			if t0 >=s 0 then
				// Same-slot 64-bit handoff: clear slot bits & clob_bit, set ret_shared (4096 << slot)
				t1 = t0
				t1 <<= 1
				a0 = 3
				if_arch aarch64
					lsl @a0, @a0, @t1
				elseif_arch x86
					mov rcx, @t1
					shl @a0, cl
				end
				a1 = a0
				a2 = 256
				if t0 == 2 then
					a2 = 1024
				elseif t0 == 1 then
					a2 = 512
				end
				a3 = a2
				a3 <<= 4
				a0 |= a2
				a0 = ~a0
				t0 = mem64[ctx + ext.EC_AL_MASK]
				t0 &= a0
				t0 |= a3
				mem64[ctx + ext.EC_AL_MASK] = t0
				// Record ret writer name & line so a subsequent arg clobber reports the right alias at `ret`
				t1 += 1
				t0 = mem64[ctx + ext.EC_AL_WNAME]
				a0 = mem64[stack + frame.rname]
				mem64[t0 + t1 * 8] = a0
				t0 = mem64[ctx + ext.EC_AL_WLINE]
				mem64[t0 + t1 * 8] = line
				t0 = mem64[ctx + ext.EC_LOOP_LEN]
				if t0 >s 0 then
					t0 -= 1
					t0 <<= 7
					a2 = mem64[ctx + ext.EC_AL_LOOPS]
					a2 += t0
					t0 = mem64[a2 + ext.ALF_WRITTEN]
					t0 |= a1
					mem64[a2 + ext.ALF_WRITTEN] = t0
				end
				a1 = mem64[stack + frame.extra]
				if a1 >=s 0 then
					a0 = ctx
					a2 = dname
					a3 = line
					invoke al_write_bit
				end
				goto .acp_ret
			end
			a0 = ctx
			a1 = dname
			a2 = line
			invoke al_write
			.acp_ret:
		end
		ret
	end

align 4
// al_clear(a0=ctx) — clears all tracked writers (invoke, user label, native arm)
al_clear:
	do
		let ctx @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[ctx + ext.EC_AL_WNAME]
		if t0 == 0 then
			ret
		end
		t0 = 0
		mem64[ctx + ext.EC_AL_MASK] = t0
		t0 = mem64[ctx + ext.EC_LOOP_LEN]
		if t0 >s 0 then
			t0 -= 1
			t0 <<= 7
			t1 = mem64[ctx + ext.EC_AL_LOOPS]
			t1 += t0
			t0 = 63
			mem64[t1 + ext.ALF_WRITTEN] = t0
		end
		ret
	end

align 4
// al_join(a0=m1, a1=m2) -> r0=joined mask (DEAD=64 is identity element)
al_join:
	do
		let m1 @ abi.arg0, m2 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		t0 = m1
		t0 &= 64
		if t0 ~= 0 then
			r0 = m2
			ret
		end
		t0 = m2
		t0 &= 64
		if t0 ~= 0 then
			r0 := m1
			ret
		end
		r0 := m1
		r0 |= m2
		r0 &= ~64
		ret
	end

align 4
// al_loop_push(a0=ctx) — initializes loop alias frame at EC_LOOP_LEN - 1
al_loop_push:
	do
		let ctx @ abi.arg0, lf @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[ctx + ext.EC_AL_WNAME]
		if t0 == 0 then
			ret
		end
		t0 = mem64[ctx + ext.EC_LOOP_LEN]
		if t0 <=s 0 then
			ret
		end
		t0 -= 1
		t0 <<= 7
		lf = mem64[ctx + ext.EC_AL_LOOPS]
		lf += t0
		t0 = 64
		mem64[lf + ext.ALF_BRK] = t0
		mem64[lf + ext.ALF_CONT] = t0
		t0 = 0
		mem64[lf + ext.ALF_FREADS] = t0
		mem64[lf + ext.ALF_WRITTEN] = t0
		ret
	end

align 4
// al_loop_check_back(a0=ctx, a1=back_mask) — checks all first_reads of top loop against back_mask
al_loop_check_back:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, bmask @ abi.s1, lf @ abi.s2, b @ abi.s3, ob @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			bmask = a1
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .lcb_ret
			end
			t0 = bmask
			t0 &= 64
			if t0 ~= 0 then
				goto .lcb_ret
			end
			t0 = mem64[ctx + ext.EC_LOOP_LEN]
			if t0 <=s 0 then
				goto .lcb_ret
			end
			t0 -= 1
			t0 <<= 7
			lf = mem64[ctx + ext.EC_AL_LOOPS]
			lf += t0
			b = 0
			while b <s 6 do
				t1 = 1
				if_arch aarch64
					lsl @t1, @t1, @b
				elseif_arch x86
					mov rcx, @b
					shl @t1, cl
				end
				t0 = mem64[lf + ext.ALF_FREADS]
				t0 &= t1
				if t0 ~= 0 then
					ob = b
					ob ~= 1
					t1 = 1
					if_arch aarch64
						lsl @t1, @t1, @ob
					elseif_arch x86
						mov rcx, @ob
						shl @t1, cl
					end
					t0 = bmask
					t0 &= t1
					if t0 ~= 0 then
						a0 = ctx
						a1 = lf
						a1 += ext.ALF_FR_LINE
						a1 = mem64[a1 + b * 8]
						a2 = lf
						a2 += ext.ALF_FR_NAME
						a2 = mem64[a2 + b * 8]
						t0 = mem64[ctx + ext.EC_AL_WNAME]
						a3 = mem64[t0 + ob * 8]
						t0 = mem64[ctx + ext.EC_AL_WLINE]
						a4 = mem64[t0 + ob * 8]
						a5 = b
						a5 >>= 1
						invoke al_record
					end
				end
				b += 1
			end
			.lcb_ret:
		end
		ret
	end

align 4
// al_check_ret(a0=ctx, a1=line) — flags any live ret0/ret1 overwritten by a colliding arg alias reaching `ret`
// Checks bits 8..10 of EC_AL_MASK; if the enclosing routine has a contract, filters by CT_OUT_MASK
// (slot 0=x0/ret0 bit 0, slot 1=x1/ret1 bit 1, slot 2=rdx/ret1 bit 2) so void routines are not flagged.
al_check_ret:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, line @ abi.s1, clobs @ abi.s2, slot @ abi.s3, ab @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cidx: u64, clen: u64, scope: u64), align 16
			ctx = a0
			line = a1
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .acr_ret
			end
			t0 = mem64[ctx + ext.EC_AL_MASK]
			t1 = t0
			t1 &= 64
			if t1 ~= 0 then
				goto .acr_ret
			end
			clobs = t0
			clobs >>= 8
			clobs &= 7
			if clobs == 0 then
				goto .acr_ret
			end
			// If the enclosing routine has a contract, filter clobs by its declared CT_OUT_MASK
			a0 = mem64[ctx + ext.EC_SCOPE_PTR]
			if a0 ~= 0 then
				a0 = mem64[a0]
				if a0 >=s 0 then
					t0 = mem64[state + sapphire.ST_SYMS]
					if t0 ~= 0 then
						t1 = sapphire.SM_SIZE
						a0 *= t1
						a0 += t0
						a0 = mem64[a0 + sapphire.SM_NAME]
					else
						a0 = 0
					end
				else
					a0 = 0
				end
			end
			mem64[stack + frame.scope] = a0
			if a0 ~= 0 then
				t0 = mem64[state + sapphire.ST_CONTRACTS]
				t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
				if t0 ~= 0 then
					mem64[stack + frame.clen] = t1
					t1 = 0
					mem64[stack + frame.cidx] = t1
					while t1 >=s 0 do
						t0 = mem64[stack + frame.clen]
						if t1 >=s t0 then
							break
						end
						a2 = sapphire.CT_SIZE
						a2 *= t1
						t0 = mem64[state + sapphire.ST_CONTRACTS]
						a2 += t0
						t0 = mem64[a2 + sapphire.CT_MOD]
						a3 = mem64[ctx + ext.EC_MOD]
						if t0 == a3 then
							a0 = mem64[a2 + sapphire.CT_NAME]
							a1 = mem64[stack + frame.scope]
							invoke sys.streq
							if r0 ~= 0 then
								t1 = mem64[stack + frame.cidx]
								a2 = sapphire.CT_SIZE
								a2 *= t1
								t0 = mem64[state + sapphire.ST_CONTRACTS]
								a2 += t0
								t0 = mem64[a2 + sapphire.CT_OUT_MASK]
								// Translate active-ABI physical CT_OUT_MASK to 3-bit slot mask:
								//   bit 0 = ret0 (rax/x0), bit 1 & bit 2 = ret1 (only if outputs subset of {ret0, ret1},
								//   not multi-return `abi.arg1, abi.arg2, ...` which share x1/rdx!)
								a0 = t0
								a0 &= 1
								a1 = mem64[state + sapphire.ST_ARCH]
								if a1 == sapphire.ARCH_X86 then
									a1 = t0
									a1 &= ~1
									a1 &= ~4
									if a1 == 0 then
										t0 &= 4
									else
										t0 = 0
									end
								else
									a1 = t0
									a1 &= ~3
									if a1 == 0 then
										t0 &= 2
									else
										t0 = 0
									end
								end
								if t0 ~= 0 then
									a0 |= 6
								end
								clobs &= a0
								break
							end
						end
						t1 = mem64[stack + frame.cidx]
						t1 += 1
						mem64[stack + frame.cidx] = t1
					end
				end
			end
			if clobs == 0 then
				goto .acr_ret
			end
			slot = 0
			while clobs ~= 0 do
				t0 = clobs
				t0 &= 1
				if t0 ~= 0 then
					ab = slot
					ab <<= 1
					a0 = ctx
					a1 = line
					t0 = mem64[ctx + ext.EC_AL_WNAME]
					t1 = ab
					t1 += 1
					a2 = mem64[t0 + t1 * 8]
					a3 = mem64[t0 + ab * 8]
					t0 = mem64[ctx + ext.EC_AL_WLINE]
					a4 = mem64[t0 + ab * 8]
					a5 = slot
					invoke al_record
				end
				clobs >>= 1
				slot += 1
			end
			.acr_ret:
		end
		ret
	end

align 4
// al_find_contract(a0=ctx, a1=tgt_expr) -> r0=ContractDecl* or 0
al_find_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, mod @ abi.s1, name @ abi.s2, cur @ abi.s3, idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alias: u64, mlen: u64), align 16
			ctx = a0
			if a1 == 0 then
				r0 = 0
				goto .afc_ret
			end
			t0 = mem64[state + sapphire.ST_CONTRACTS]
			if t0 == 0 then
				r0 = 0
				goto .afc_ret
			end
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_SYM then
				mod = mem64[ctx + ext.EC_MOD]
				name = mem64[a1 + sapphire.EX_B]
			elseif t0 == sapphire.EXPR_QUAL then
				t1 = mem64[a1 + sapphire.EX_A]
				mem64[stack + frame.alias] = t1
				name = mem64[a1 + sapphire.EX_B]
				mod = -1
				t0 = mem64[state + sapphire.ST_MODS]
				t1 = mem64[state + sapphire.ST_MOD_LEN]
				mem64[stack + frame.mlen] = t1
				if t0 == 0 then
					r0 = 0
					goto .afc_ret
				end
				// 1. Search current module's lexical import aliases
				idx = mem64[ctx + ext.EC_MOD]
				if idx >=s 0 then
					if idx <s t1 then
						a2 = sapphire.MOD_SIZE
						a2 *= idx
						a2 += t0
						cur = mem64[a2 + sapphire.MOD_ALIASES]
						while cur ~= 0 do
							a0 = mem64[cur + sapphire.MA_NAME]
							a1 = mem64[stack + frame.alias]
							if a0 == a1 then
								mod = mem64[cur + sapphire.MA_TARGET]
								goto .afc_scan
							end
							t0:32 = mem8[a0]
							t1:32 = mem8[a1]
							if t0:32 == t1:32 then
								invoke sys.streq
								if r0 ~= 0 then
									mod = mem64[cur + sapphire.MA_TARGET]
									goto .afc_scan
								end
							end
							cur = mem64[cur + sapphire.MA_NEXT]
						end
					end
				end
				// 2. Search root module (mod 0) lexical import aliases
				t1 = mem64[stack + frame.mlen]
				if t1 >s 0 then
					t0 = mem64[state + sapphire.ST_MODS]
					cur = mem64[t0 + sapphire.MOD_ALIASES]
					while cur ~= 0 do
						a0 = mem64[cur + sapphire.MA_NAME]
						a1 = mem64[stack + frame.alias]
						if a0 == a1 then
							mod = mem64[cur + sapphire.MA_TARGET]
							goto .afc_scan
						end
						t0:32 = mem8[a0]
						t1:32 = mem8[a1]
						if t0:32 == t1:32 then
							invoke sys.streq
							if r0 ~= 0 then
								mod = mem64[cur + sapphire.MA_TARGET]
								goto .afc_scan
							end
						end
						cur = mem64[cur + sapphire.MA_NEXT]
					end
				end
				// 3. Fallback: match canonical MOD_NAME across ST_MODS
				idx = 0
				while idx >=s 0 do
					t1 = mem64[stack + frame.mlen]
					if idx >=s t1 then
						break
					end
					t0 = mem64[state + sapphire.ST_MODS]
					a2 = sapphire.MOD_SIZE
					a2 *= idx
					a2 += t0
					a0 = mem64[a2 + sapphire.MOD_NAME]
					a1 = mem64[stack + frame.alias]
					if a0 == a1 then
						mod = idx
						goto .afc_scan
					end
					t0:32 = mem8[a0]
					t1:32 = mem8[a1]
					if t0:32 == t1:32 then
						invoke sys.streq
						if r0 ~= 0 then
							mod = idx
							goto .afc_scan
						end
					end
					idx += 1
				end
				if mod <s 0 then
					r0 = 0
					goto .afc_ret
				end
			else
				r0 = 0
				goto .afc_ret
			end
			.afc_scan:
			// O(1) ST_CT_HT lookup when available (guarded for compact difftest stubs)
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 ~= 0 then
				cur = mem64[state + sapphire.ST_CT_HT]
				if cur ~= 0 then
					a0 = mod
					a1 = name
					invoke core_abi.ct_ht_lookup
					goto .afc_ret
				end
			end
			idx = 0
			cur = mem64[state + sapphire.ST_CONTRACT_LEN]
			while idx <s cur do
				a2 = sapphire.CT_SIZE
				a2 *= idx
				t0 = mem64[state + sapphire.ST_CONTRACTS]
				a2 += t0
				t0 = mem64[a2 + sapphire.CT_MOD]
				if t0 == mod then
					a0 = mem64[a2 + sapphire.CT_NAME]
					a1 = name
					invoke sys.streq
					if r0 ~= 0 then
						r0 = sapphire.CT_SIZE
						r0 *= idx
						t0 = mem64[state + sapphire.ST_CONTRACTS]
						r0 += t0
						goto .afc_ret
					end
				end
				idx += 1
			end
			r0 = 0
			.afc_ret:
		end
		ret
	end

align 4
// al_check_invoke(a0=ctx, a1=tgt_expr, a2=line, a3=is_tail)
// Before call: checks callee's contracted arg0/arg1/arg2 inputs against conflicting ret writers in EC_AL_MASK.
// After call: marks DEAD for tail_invoke, or clears & seeds callee's contracted ret0/ret1 outputs for invoke.
al_check_invoke:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, ct @ abi.s1, line @ abi.s2, is_tail @ abi.s3, mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			line = a2
			is_tail = a3
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .aci_ret
			end
			a0 = ctx
			// a1 already holds tgt_expr
			invoke al_find_contract
			ct = r0
			mask = mem64[ctx + ext.EC_AL_MASK]
			t0 = mask
			t0 &= 64
			if t0 == 0 then
				if ct ~= 0 then
					// Check callee inputs arg0/arg1/arg2 against colliding ret0/ret1 bits (1, 3, 5)
					t0 = mem64[ct + sapphire.CT_IN_MASK]
					t1 = mem64[state + sapphire.ST_ABI]
					// Slot 0: arg0 (rdi=128 on sysv/darwin_x64, rcx=2 on win64_x64, x0=1 on a64) vs bit 1 (ret0)
					a0 = t0
					if t1 == sapphire.ABI_SYSV_X64 then
						a0 &= 128
					elseif t1 == sapphire.ABI_DARWIN_X64 then
						a0 &= 128
					elseif t1 == sapphire.ABI_WIN64_X64 then
						a0 &= 2
					else
						a0 &= 1
					end
					if a0 ~= 0 then
						a0 = mask
						a0 &= 2
						if a0 ~= 0 then
							a0 = ctx
							a1 = line
							addr.near @a2, ext.ext_al_arg0
							t0 = mem64[ctx + ext.EC_AL_WNAME]
							a3 = mem64[t0 + 8]
							t0 = mem64[ctx + ext.EC_AL_WLINE]
							a4 = mem64[t0 + 8]
							a5 = 0
							invoke al_record
						end
					end
					// Slot 1: arg1 (rsi=64 on sysv/darwin_x64, rdx=4 on win64_x64, x1=2 on a64) vs bit 3 (ret1)
					t0 = mem64[ct + sapphire.CT_IN_MASK]
					t1 = mem64[state + sapphire.ST_ABI]
					a0 = t0
					if t1 == sapphire.ABI_SYSV_X64 then
						a0 &= 64
					elseif t1 == sapphire.ABI_DARWIN_X64 then
						a0 &= 64
					elseif t1 == sapphire.ABI_WIN64_X64 then
						a0 &= 4
					else
						a0 &= 2
					end
					if a0 ~= 0 then
						a0 = mask
						a0 &= 8
						if a0 ~= 0 then
							a0 = ctx
							a1 = line
							addr.near @a2, ext.ext_al_arg1
							t0 = mem64[ctx + ext.EC_AL_WNAME]
							a3 = mem64[t0 + 24]
							t0 = mem64[ctx + ext.EC_AL_WLINE]
							a4 = mem64[t0 + 24]
							a5 = 1
							invoke al_record
						end
					end
					// Slot 2: arg2 (rdx=4 on sysv/darwin_x64, x2=4 on a64) vs bit 5 (ret1).
					// On win64_x64 arg2 is r8 (does not collide with ret1 rdx or a64 x1).
					t1 = mem64[state + sapphire.ST_ABI]
					if t1 ~= sapphire.ABI_WIN64_X64 then
						t0 = mem64[ct + sapphire.CT_IN_MASK]
						t0 &= 4
						if t0 ~= 0 then
							a0 = mask
							a0 &= 32
							if a0 ~= 0 then
								a0 = ctx
								a1 = line
								addr.near @a2, ext.ext_al_arg2
								t0 = mem64[ctx + ext.EC_AL_WNAME]
								a3 = mem64[t0 + 40]
								t0 = mem64[ctx + ext.EC_AL_WLINE]
								a4 = mem64[t0 + 40]
								a5 = 2
								invoke al_record
							end
						end
					end
				end
			end
			if is_tail ~= 0 then
				t0 = 64
				mem64[ctx + ext.EC_AL_MASK] = t0
				goto .aci_ret
			end
			a0 = ctx
			invoke al_clear
			if ct ~= 0 then
				t0 = mem64[ct + sapphire.CT_OUT_MASK]
				mask = 0
				a0 = t0
				a0 &= 1
				if a0 ~= 0 then
					mask |= 2
					t1 = mem64[ctx + ext.EC_AL_WNAME]
					addr.near @a1, ext.ext_al_ret0
					mem64[t1 + 8] = a1
					t1 = mem64[ctx + ext.EC_AL_WLINE]
					mem64[t1 + 8] = line
				end
				t1 = mem64[state + sapphire.ST_ARCH]
				a0 = t0
				if t1 == sapphire.ARCH_X86 then
					a1 = t0
					a1 &= ~1
					a1 &= ~4
					if a1 == 0 then
						a0 &= 4
					else
						a0 = 0
					end
				else
					a1 = t0
					a1 &= ~3
					if a1 == 0 then
						a0 &= 2
					else
						a0 = 0
					end
				end
				if a0 ~= 0 then
					mask |= 8
					mask |= 32
					t1 = mem64[ctx + ext.EC_AL_WNAME]
					addr.near @a1, ext.ext_al_ret1
					mem64[t1 + 24] = a1
					mem64[t1 + 40] = a1
					t1 = mem64[ctx + ext.EC_AL_WLINE]
					mem64[t1 + 24] = line
					mem64[t1 + 40] = line
				end
				mem64[ctx + ext.EC_AL_MASK] = mask
			end
			.aci_ret:
		end
		ret
	end

align 4
// al_goto_label(a0=ctx, a1=tgt_expr, a2=mask) — joins mask into pending local-label table
al_goto_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, name @ abi.s1, mask @ abi.s2, idx @ abi.s3, lbls @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			mask = a2
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .agl_ret
			end
			lbls = mem64[ctx + ext.EC_AL_LBLS]
			if lbls == 0 then
				goto .agl_ret
			end
			t0 = mask
			t0 &= 64
			if t0 ~= 0 then
				goto .agl_ret
			end
			if a1 == 0 then
				goto .agl_ret
			end
			t0:32 = mem32[a1 + sapphire.EX_KIND]
			if t0 ~= sapphire.EXPR_LOCAL then
				goto .agl_ret
			end
			name = mem64[a1 + sapphire.EX_B]
			idx = 0
			while idx >=s 0 do
				t0 = mem64[ctx + ext.EC_AL_LBLLEN]
				if idx >=s t0 then
					break
				end
				t1 = idx
				t1 <<= 4
				t1 += lbls
				a0 = mem64[t1]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					t1 = idx
					t1 <<= 4
					t1 += lbls
					a0 = mem64[t1 + 8]
					a1 = mask
					invoke al_join
					t1 = idx
					t1 <<= 4
					t1 += lbls
					mem64[t1 + 8] = r0
					goto .agl_ret
				end
				idx += 1
			end
			t0 = mem64[ctx + ext.EC_AL_LBLLEN]
			if t0 <s ext.EXT_MAX_ALLBLS then
				t1 = t0
				t1 <<= 4
				t1 += lbls
				mem64[t1] = name
				mem64[t1 + 8] = mask
				t0 += 1
				mem64[ctx + ext.EC_AL_LBLLEN] = t0
			end
			.agl_ret:
		end
		ret
	end

align 4
// al_define_label(a0=ctx, a1=lbl_name, a2=is_local) — restores pending forward-goto mask or clears on backward/global label
al_define_label:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, name @ abi.s1, idx @ abi.s2, lbls @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			name = a1
			t0 = mem64[ctx + ext.EC_AL_WNAME]
			if t0 == 0 then
				goto .adl_ret
			end
			if a2 == 0 then
				a0 = ctx
				invoke al_clear
				goto .adl_ret
			end
			lbls = mem64[ctx + ext.EC_AL_LBLS]
			if lbls == 0 then
				a0 = ctx
				invoke al_clear
				goto .adl_ret
			end
			cnt = mem64[ctx + ext.EC_AL_LBLLEN]
			idx = 0
			while idx <s cnt do
				t1 = idx
				t1 <<= 4
				t1 += lbls
				a0 = mem64[t1]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					t1 = idx
					t1 <<= 4
					t1 += lbls
					a1 = mem64[t1 + 8]
					t0 = 64
					mem64[t1 + 8] = t0
					a0 = mem64[ctx + ext.EC_AL_MASK]
					invoke al_join
					mem64[ctx + ext.EC_AL_MASK] = r0
					t0 = mem64[ctx + ext.EC_LOOP_LEN]
					if t0 >s 0 then
						t0 -= 1
						t0 <<= 7
						t1 = mem64[ctx + ext.EC_AL_LOOPS]
						t1 += t0
						t0 = 63
						mem64[t1 + ext.ALF_WRITTEN] = t0
					end
					goto .adl_ret
				end
				idx += 1
			end
			a0 = ctx
			invoke al_clear
			.adl_ret:
		end
		ret
	end

// check_unmapped_pin(a0=ctx, a1=name, a2=line) -> r0=1 if unmapped pin (error emitted), else 0
check_unmapped_pin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, name @ abi.s1, line @ abi.s2, pdecl @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = a0
			name = a1
			line = a2
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = name
				invoke core_abi.pin_find
				if r0 ~= 0 then
					pdecl = r0
					a0 := r0
					invoke core_abi.pin_active_reg
					if r0 <s 0 then
						a0 = mem64[ctx + ext.EC_FILE]
						a1 = line
						a2 = name
						invoke core_abi.err_pin_unmapped
						r0 = 1
						goto .ret
					end
					invoke ext_helpers.other_port_abi
					a3 = r0
					t0 = r0
					t0 -= 1
					t0 <<= 3
					t0 += core_abi.PIN_REGS
					t1 = mem64[pdecl + t0]
					if t1 <s 0 then
						a0 = mem64[ctx + ext.EC_FILE]
						a1 = line
						a2 = name
						invoke core_abi.err_pin_unmapped_for
						r0 = 1
						goto .ret
					end
				end
			end
			r0 = 0
			.ret:
		end
		ret
	end

// resolve_reg(a0=ctx, a1=name) -> r0=reg_num or -1, r1=reg_other or -1
resolve_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
		let ctx @ abi.s0, name @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = a0
			name = a1
			invoke ext_helpers.find_alias
			if r0 <s 0 then
				t0 = mem64[ctx + ext.EC_PORTABLE]
				if t0 ~= 0 then
					r0 = -1
					r1 = -1
				else
					a0 = name
					invoke ext_helpers.parse_elig_reg
					r1 = -1
				end
			end
		end
		ret
	end

// is_guard_term(a0=ctx, a1=delta) -> r0=1 if EOL/EOF/"then"/"do" else 0
is_guard_term:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		let tok @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke ext_helpers.peek_tok
			if r0 == 0 then
				r0 = 1
				goto .ret
			end
			tok = r0
			t0 = mem64[tok + sapphire.TK_KIND]
			if t0 == sapphire.TOK_NEWLINE then
				r0 = 1
				goto .ret
			end
			if t0 == sapphire.TOK_EOF then
				r0 = 1
				goto .ret
			end
			if t0 == sapphire.TOK_IDENT then
				a0 = mem64[tok + sapphire.TK_TEXT]
				addr.near @a1, ext.ext_kw_then
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 = mem64[tok + sapphire.TK_TEXT]
				addr.near @a1, ext.ext_kw_do
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
			end
			r0 = 0
			.ret:
		end
		ret
	end

// compound_to_binop(a0=tok_kind) -> r0=binop tok_kind or 0
compound_to_binop:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		match a0
			when sapphire.TOK_PLUSEQ then
				r0 = sapphire.TOK_PLUS
			when sapphire.TOK_MINUSEQ then
				r0 = sapphire.TOK_MINUS
			when sapphire.TOK_STAREQ then
				r0 = sapphire.TOK_STAR
			when sapphire.TOK_AMPEQ then
				r0 = sapphire.TOK_AMP
			when sapphire.TOK_PIPEEQ then
				r0 = sapphire.TOK_PIPE
			when sapphire.TOK_NEQ, sapphire.TOK_CARETEQ then
				r0 = sapphire.TOK_TILDE
			when sapphire.TOK_SHLEQ then
				r0 = sapphire.TOK_SHL
			when sapphire.TOK_SHREQ then
				r0 = sapphire.TOK_SHR
			when sapphire.TOK_ASHREQ then
				r0 = sapphire.TOK_ASHREQ
			else
				r0 = 0
		end
		ret
	end

// bind_alias(a0=ctx, a1=name, a2=reg, a3=line, a4=reg_other, a5=role_name) -> r0=ok
bind_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ctx @ abi.s0, name @ abi.s1, reg @ abi.s2, line @ abi.s3, reg_o @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(role_nm: u64), align 16
			ctx = a0
			name = a1
			reg = a2
			line = a3
			reg_o = a4
			mem64[stack + frame.role_nm] = a5

			a0 = name
			invoke ext_helpers.is_syntax_word
			if r0 ~= 0 then
				goto .err_name
			end
			a0 = name
			invoke core.is_reserved
			if r0 ~= 0 then
				goto .err_name
			end
			t0 = mem64[ctx + ext.EC_PORTABLE]
			if t0 ~= 0 then
				a0 = name
				invoke ext_native.is_any_arch_reg
				if r0 ~= 0 then
					goto .err_name
				end
				a0 = name
				addr.near @a1, ext.ext_kw_stack
				invoke sys.streq
				if r0 ~= 0 then
					goto .err_name
				end
				a0 = name
				addr.near @a1, ext.ext_kw_frame
				invoke sys.streq
				if r0 ~= 0 then
					goto .err_name
				end
				a0 = name
				invoke core_abi.pin_find
				if r0 ~= 0 then
					a0 = mem64[ctx + ext.EC_FILE]
					a1 = line
					a2 = name
					invoke core_abi.err_pin_alias_conflict
					r0 = 0
					goto .ret
				end
			end

			a0 = ctx
			a1 = name
			invoke ext_helpers.find_alias
			if r0 >=s 0 then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_dup_alias
				invoke ext_helpers.err
				r0 = 0
				goto .ret
			end

			t0 = mem64[ctx + ext.EC_ALIAS_LEN]
			if t0 >=s ext.EXT_MAX_ALIASES then
				a0 = ctx
				a1 = line
				addr.near @a2, ext.ext_m_max_alias
				invoke ext_helpers.err
				r0 = 0
				goto .ret
			end

			t1 = t0
			t1 <<= 5
			a2 = mem64[ctx + ext.EC_ALIASES]
			a2 += t1
			mem64[a2] = name
			mem64[a2 + 8] = reg
			mem64[a2 + 16] = reg_o
			t1 = mem64[stack + frame.role_nm]
			mem64[a2 + 24] = t1
			t0 += 1
			mem64[ctx + ext.EC_ALIAS_LEN] = t0
			r0 = 1
			goto .ret

			.err_name:
			a0 = ctx
			a1 = line
			addr.near @a2, ext.ext_m_bad_alias
			invoke ext_helpers.err
			r0 = 0
			.ret:
		end
		ret
	end

// parse_mem_width(a0=name) -> r0=1|2|4|8 or 0, r1=is_signed(0/1)
mem_width:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			addr.near @a1, ext.ext_kw_mem8
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 1
				r1 = 0
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mem16
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 2
				r1 = 0
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mem32
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 4
				r1 = 0
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mem64
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 8
				r1 = 0
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_smem8
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 1
				r1 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_smem16
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 2
				r1 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_smem32
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 4
				r1 = 1
				goto .ret
			end
			r0 = 0
			r1 = 0
			.ret:
		end
		ret
	end

// extend_kind(a0=str) -> r0=width(0/8/16/32), r1=is_signed(0/1)
extend_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			addr.near @a1, ext.ext_kw_sext8
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 8
				r1 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_sext16
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 16
				r1 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_sext32
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 32
				r1 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_zext8
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 8
				r1 = 0
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_zext16
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 16
				r1 = 0
				goto .ret
			end
			r0 = 0
			r1 = 0
			.ret:
		end
		ret
	end

// mmio_width(a0=name) -> r0=1|2|4|8 or 0
mmio_width:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			addr.near @a1, ext.ext_kw_mmio8
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mmio16
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 2
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mmio32
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 4
				goto .ret
			end
			a0 = name
			addr.near @a1, ext.ext_kw_mmio64
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 8
				goto .ret
			end
			r0 = 0
			.ret:
		end
		ret
	end

// bitop_kind(a0=name) -> r0=BOP_* (0 if none)
bitop_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let name @ abi.s0, tbl @ abi.s1, base @ abi.s2
		a1:32 = mem8[a0]
		if a1 ~= 'b' then
			if a1 ~= 'c' then
				if a1 ~= 'p' then
					if a1 ~= 'r' then
						r0 = 0
						ret
					end
				end
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			name = a0
			addr.near @tbl, ext.ext_bitop_tbl
			base = tbl
			.lp:
			a1 = mem64[tbl]
			if a1 == 0 then
				r0 = 0
				goto .ret
			end
			a1 += base
			a0 = name
			invoke sys.streq
			if r0 ~= 0 then
				r0 = mem64[tbl + 8]
				goto .ret
			end
			tbl += 16
			goto .lp
			.ret:
		end
		ret
	end

// fpop_kind(a0=name) -> r0=FPOP_* (0 if none)
fpop_kind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let name @ abi.s0, tbl @ abi.s1, base @ abi.s2
		a1:32 = mem8[a0]
		if a1 ~= 'f' then
			if a1 ~= 'i' then
				r0 = 0
				ret
			end
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			name = a0
			addr.near @tbl, ext.ext_fpop_tbl
			base = tbl
			.lp:
			a1 = mem64[tbl]
			if a1 == 0 then
				r0 = 0
				goto .ret
			end
			a1 += base
			a0 = name
			invoke sys.streq
			if r0 ~= 0 then
				r0 = mem64[tbl + 8]
				goto .ret
			end
			tbl += 16
			goto .lp
			.ret:
		end
		ret
	end

