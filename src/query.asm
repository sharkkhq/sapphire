// src/query.asm — Compiler-native semantic queries (`sapphire query`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified.
// Subcommands:
//   sapphire query abi [--target <abi,...>] [--json]
//   sapphire query ident <name...> [--json]
//   sapphire query symbol <file.asm> <sym> [--target <abi>] [--check-unemitted] [--std-pin] [--json]
//   sapphire query state <file.asm> <line> [--target <abi>] [--check-unemitted] [--std-pin] [--json]
//   sapphire query scope <file.asm> <line> [--prefix <tok.>] [--target <abi>] [--pin-safe] [--json]

// ============================================================================
// Contracts
// ============================================================================

QMODE_COST = 6

contract _run_query_cost
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 4096
	stack_net 0
end

contract _abi_num_from_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _abi_gp_lim
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_role_kv
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_overlaps
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_reserved
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _emit_one_abi
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_query_abi
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _classify_ident
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_query_ident
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _out_reg_mask
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_query_symbol
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_query_state
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _run_query_scope
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_query_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Subcommand 1: `sapphire query abi`
// ============================================================================

align 4
// _abi_num_from_name(arg0=cstr) -> ret0=ABI_* (0 if unknown)
_abi_num_from_name:
	do
		let a0 @ abi.arg0, result @ abi.ret0
		frame save abi.lr, align 16
			invoke sapphire.lookup_abi_tag
			if result >u sapphire.ABI_COUNT then
				result = 0
			end
		end
		ret
	end

align 4
// _abi_gp_lim(arg0=abi_id) -> ret0=physical GP register count for mask formatting
_abi_gp_lim:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let prof @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke sapphire.abi_profile
			prof = r0
			t0 = mem64[prof + sapphire.AP_ARCH]
			if t0 == sapphire.ARCH_X86 then
				t1 = mem64[prof + sapphire.AP_WORD]
				if t1 == 4 then
					r0 = 8
				else
					r0 = 16
				end
			else
				r0 = 31
			end
		end
		ret
	end

align 4
// _emit_overlaps(arg0=abi_id) — writes comma-separated argN==retM (reg) overlaps
_emit_overlaps:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let abid @ abi.s0, i @ abi.s1, j @ abi.s2, any @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(va: u64, arg_p: u64, ret_p: u64), align 16
			abid = a0
			any = 0
			i = 0
			while i <u 8 do
				addr.near @t0, q_role_tbl
				t1 = i
				t1 <<= 3
				t1 += t0
				t0 = mem64[t1]
				t0 += t1
				mem64[stack + frame.arg_p] = t0
				a0 = abid
				a1 = t0
				invoke core_abi.abi_resolve_role_for
				mem64[stack + frame.va] = a1
				if r0 == 1 then
					j = 0
					while j <u 2 do
						addr.near @t0, q_return_roles
						t1 = j
						t1 <<= 3
						t1 += t0
						t0 = mem64[t1]
						t0 += t1
						mem64[stack + frame.ret_p] = t0
						a0 = abid
						a1 = t0
						invoke core_abi.abi_resolve_role_for
						if r0 == 1 then
							t0 = mem64[stack + frame.va]
							if a1 == t0 then
								if any ~= 0 then
									addr.near @a0, q_s_comma
									invoke sys.out_cstr
								end
								a0 = mem64[stack + frame.arg_p]
								invoke sys.out_cstr
								addr.near @a0, q_s_eqeq
								invoke sys.out_cstr
								a0 = mem64[stack + frame.ret_p]
								invoke sys.out_cstr
								addr.near @a0, q_s_sp_lp
								invoke sys.out_cstr
								a0 = abid
								a1 = mem64[stack + frame.va]
								invoke core_abi.abi_phys_reg_name
								a0 := r0
								invoke sys.out_cstr
								a0 = ')'
								invoke sys.out_push_byte
								any = 1
							end
						end
						j += 1
					end
				end
				i += 1
			end
			if any == 0 then
				addr.near @a0, q_s_none
				invoke sys.out_cstr
			end
		end
		ret
	end

align 4
// _emit_reserved(arg0=abi_id) — writes pin-safe and OS-reserved physical registers
_emit_reserved:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let abid @ abi.s0, any @ abi.s1, prof @ abi.s2, rnum @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			abid = a0
			any = 0
			a0 = abid
			invoke sapphire.abi_profile
			prof = r0
			t0 = mem64[prof + sapphire.AP_ROLES]
			t0 += prof
			rnum = smem8[t0 + sapphire.AR_DEFAULT_PIN]
			if rnum >=s 0 then
				a0 = abid
				a1 = rnum
				invoke core_abi.abi_phys_reg_name
				a0 := r0
				invoke sys.out_cstr
				addr.near @a0, q_s_res_pinsafe
				invoke sys.out_cstr
				any = 1
			end
			t0 = mem64[prof + sapphire.AP_ARCH]
			if t0 == sapphire.ARCH_AARCH64 then
				t0 = mem64[prof + sapphire.AP_OBJECT]
				if t0 ~= sapphire.OBJ_ELF then
					if any ~= 0 then
						addr.near @a0, q_s_comma
						invoke sys.out_cstr
					end
					addr.near @a0, q_s_res_x18
					invoke sys.out_cstr
					any = 1
				end
			end
			if any == 0 then
				addr.near @a0, q_s_none
				invoke sys.out_cstr
			end
		end
		ret
	end

align 4
// _emit_role_kv(arg0=abi_id, arg1=role_cstr, arg2=is_json) -> ret0=1 if mapped, 0 if unavailable
_emit_role_kv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let abid @ abi.s0, role @ abi.s1, is_j @ abi.s2, reg_nm @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			abid = a0
			role = a1
			is_j = a2
			a0 = abid
			a1 = role
			invoke core_abi.abi_resolve_role_for
			if r0 == 0 then
				r0 = 0
				goto .erk_ret
			end
			// r0 = kind (1=gp, 4=lr_noop on x86-64); a1 = rnum
			if r0 == 4 then
				addr.near @reg_nm, q_s_stack_lr
			else
				a0 = abid
				invoke core_abi.abi_phys_reg_name
				reg_nm = r0
			end
			if is_j ~= 0 then
				a0 = role
				invoke sys.out_json_cstr
				a0 = ':'
				invoke sys.out_push_byte
				a0 = reg_nm
				invoke sys.out_json_cstr
			else
				a0 = role
				invoke sys.out_cstr
				a0 = '='
				invoke sys.out_push_byte
				a0 = reg_nm
				invoke sys.out_cstr
			end
			r0 = 1
			.erk_ret:
		end
		ret
	end

// Text and JSON expose the same numeric fields in the same order.
contract _emit_profile_fields
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_emit_profile_fields:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, tmp @ abi.t0
		let profile @ abi.s0, json @ abi.s1, entry @ abi.s2, name @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			profile = a0
			json = a1
			addr.near @entry, q_profile_fields
			repeat
				name = mem64[entry]
				if name == 0 then
					break
				end
				addr.near @tmp, q_profile_fields
				name += tmp
				a0 = ','
				invoke sys.out_push_byte
				if json ~= 0 then
					a0 = name
					invoke sys.out_json_cstr
					a0 = ':'
				else
					a0 = ' '
					invoke sys.out_push_byte
					a0 = name
					invoke sys.out_cstr
					a0 = '='
				end
				invoke sys.out_push_byte
				tmp = mem64[entry + 8]
				a0 = mem64[profile + tmp]
				invoke sys.out_dec
				entry += 16
			until entry == 0
		end
		ret
	end

align 4
// _emit_one_abi(arg0=abi_id, arg1=is_json)
_emit_one_abi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let abid @ abi.s0, is_j @ abi.s1, tbl @ abi.s2, any @ abi.s3, aname @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prof: u64, arch_nm: u64, obj_nm: u64), align 16
			abid = a0
			is_j = a1
			a0 = abid
			invoke sapphire.abi_profile
			mem64[stack + frame.prof] = r0
			t0 = mem64[r0 + sapphire.AP_ARCH]
			a2 = mem64[r0 + sapphire.AP_WORD]
			if t0 == sapphire.ARCH_X86 then
				if a2 == 4 then
					addr.near @t0, q_s_x86_32
				else
					addr.near @t0, q_s_x86_64
				end
			else
				addr.near @t0, q_s_aarch64
			end
			mem64[stack + frame.arch_nm] = t0
			t0 = mem64[r0 + sapphire.AP_OBJECT]
			if t0 == sapphire.OBJ_ELF then
				addr.near @t0, q_s_obj_elf
			elseif t0 == sapphire.OBJ_COFF then
				addr.near @t0, q_s_obj_coff
			else
				addr.near @t0, q_s_obj_macho
			end
			mem64[stack + frame.obj_nm] = t0
			a0 = abid
			invoke core_abi.abi_canon_name
			aname = r0

			if is_j ~= 0 then
				addr.near @a0, q_j_abi_1
				invoke sys.out_cstr
				a0 = aname
				invoke sys.out_json_cstr
				addr.near @a0, q_j_abi_arch
				invoke sys.out_cstr
				a0 = mem64[stack + frame.arch_nm]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_abi_obj
				invoke sys.out_cstr
				a0 = mem64[stack + frame.obj_nm]
				invoke sys.out_json_cstr
				a0 = mem64[stack + frame.prof]
				a1 = is_j
				invoke _emit_profile_fields
				addr.near @a0, q_j_abi_ov
				invoke sys.out_cstr
				a0 = '"'
				invoke sys.out_push_byte
				a0 = abid
				invoke _emit_overlaps
				a0 = '"'
				invoke sys.out_push_byte
				addr.near @a0, q_j_abi_res
				invoke sys.out_cstr
				a0 = '"'
				invoke sys.out_push_byte
				a0 = abid
				invoke _emit_reserved
				a0 = '"'
				invoke sys.out_push_byte
				addr.near @a0, q_j_abi_roles
				invoke sys.out_cstr
				addr.near @tbl, q_role_tbl
				any = 0
				.eoa_jlp:
				t0 = mem64[tbl]
				if t0 == 0 then
					goto .eoa_jdone
				end
				a1 = t0
				a1 += tbl
				a0 = abid
				invoke core_abi.abi_resolve_role_for
				if r0 ~= 0 then
					if any ~= 0 then
						a0 = ','
						invoke sys.out_push_byte
					end
					a0 = abid
					a1 = mem64[tbl]
					a1 += tbl
					a2 = 1
					invoke _emit_role_kv
					any = 1
				end
				tbl += 8
				goto .eoa_jlp
				.eoa_jdone:
				addr.near @a0, q_j_abi_end
				invoke sys.out_cstr
			else
				// Compact text summary
				a0 = aname
				invoke sys.out_cstr
				addr.near @a0, q_t_abi_hdr
				invoke sys.out_cstr
				a0 = mem64[stack + frame.arch_nm]
				invoke sys.out_cstr
				addr.near @a0, q_t_abi_obj
				invoke sys.out_cstr
				a0 = mem64[stack + frame.obj_nm]
				invoke sys.out_cstr
				a0 = mem64[stack + frame.prof]
				a1 = is_j
				invoke _emit_profile_fields
				addr.near @a0, q_t_abi_ov
				invoke sys.out_cstr
				a0 = abid
				invoke _emit_overlaps
				addr.near @a0, q_t_abi_res
				invoke sys.out_cstr
				a0 = abid
				invoke _emit_reserved
				addr.near @a0, q_t_abi_roles
				invoke sys.out_cstr
				addr.near @tbl, q_role_tbl
				any = 0
				.eoa_tlp:
				t0 = mem64[tbl]
				if t0 == 0 then
					goto .eoa_tdone
				end
				a1 = t0
				a1 += tbl
				a0 = abid
				invoke core_abi.abi_resolve_role_for
				if r0 ~= 0 then
					if any ~= 0 then
						a0 = ' '
						invoke sys.out_push_byte
					end
					a0 = abid
					a1 = mem64[tbl]
					a1 += tbl
					a2 = 0
					invoke _emit_role_kv
					any = 1
				end
				tbl += 8
				goto .eoa_tlp
				.eoa_tdone:
				a0 = 10
				invoke sys.out_push_byte
			end
		end
		ret
	end

align 4
// _run_query_abi(arg0=CliCfg*) -> ret0=exit_code
_run_query_abi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let cfg @ abi.s0, is_j @ abi.s1, idx @ abi.s2, cnt @ abi.s3, abid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cfg = a0
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			if is_j ~= 0 then
				addr.near @a0, q_j_abis_open
				invoke sys.out_cstr
			end

			cnt = mem64[cfg + cli.CFG_NTARGETS]
			if cnt == 0 then
				// Default: every canonical ABI profile
				idx = 1
				while idx <=u sapphire.ABI_COUNT do
					if is_j ~= 0 then
						if idx ~= 1 then
							a0 = ','
							invoke sys.out_push_byte
						end
					end
					a0 = idx
					a1 = is_j
					invoke _emit_one_abi
					idx += 1
				end
			else
				idx = 0
				while idx <u cnt do
					t0 = idx
					t0 <<= 3
					t0 += cli.CFG_TARGETS
					a0 = mem64[cfg + t0]
					invoke _abi_num_from_name
					abid = r0
					if abid == 0 then
						// Fall back to sysv_x64 / aapcs64 for generic x86 / aarch64
						t0 = idx
						t0 <<= 3
						t0 += cli.CFG_TARGETS
						a0 = mem64[cfg + t0]
						addr.near @a1, q_s_aarch64
						invoke sys.streq
						if r0 ~= 0 then
							abid = sapphire.ABI_AAPCS64
						else
							abid = sapphire.ABI_SYSV_X64
						end
					end
					if is_j ~= 0 then
						if idx ~= 0 then
							a0 = ','
							invoke sys.out_push_byte
						end
					end
					a0 = abid
					a1 = is_j
					invoke _emit_one_abi
					idx += 1
				end
			end

			if is_j ~= 0 then
				addr.near @a0, q_j_arr_close
				invoke sys.out_cstr
			end
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = 0
		end
		ret
	end

// ============================================================================
// Subcommand 2: `sapphire query ident <name...>`
// ============================================================================

align 4
// _classify_ident(arg0=name_cstr) -> ret0=reason_cstr (0 if legal identifier)
_classify_ident:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let name @ abi.s0
		frame save abi.lr, abi.s0, align 16
			name = a0
			invoke sys.is_valid_ident
			if r0 == 0 then
				addr.near @r0, q_s_id_bad
				goto .ci_ret
			end
			a0 = name
			invoke ext.is_any_arch_reg
			if r0 ~= 0 then
				addr.near @r0, q_s_id_reg
				goto .ci_ret
			end
			a0 = name
			invoke core.is_directive
			if r0 ~= 0 then
				addr.near @r0, q_s_id_dir
				goto .ci_ret
			end
			a0 = name
			invoke ext.is_syntax_word
			if r0 ~= 0 then
				addr.near @r0, q_s_id_syn
				goto .ci_ret
			end
			a0 = name
			invoke core.is_reserved
			if r0 ~= 0 then
				addr.near @r0, q_s_id_res
				goto .ci_ret
			end
			a0 = name
			invoke advise_lint.is_reserved_ident
			if r0 ~= 0 then
				addr.near @r0, q_s_id_mnem
				goto .ci_ret
			end
			r0 = 0
			.ci_ret:
		end
		ret
	end

align 4
// _run_query_ident(arg0=CliCfg*) -> ret0=exit_code (0 if all ok, 1 if any reserved/invalid)
_run_query_ident:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let cfg @ abi.s0, is_j @ abi.s1, idx @ abi.s2, cnt @ abi.s3, any_bad @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nm: u64, rsn: u64), align 16
			cfg = a0
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON
			cnt = mem64[cfg + cli.CFG_POS_LEN]
			if cnt <u 2 then
				a0 = 2
				addr.near @a1, q_err_ident_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqi_ret
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			any_bad = 0

			if is_j ~= 0 then
				addr.near @a0, q_j_id_open
				invoke sys.out_cstr
			end

			idx = 1
			while idx <u cnt do
				t0 = mem64[cfg + cli.CFG_POS_ARGS]
				a0 = mem64[t0 + idx * 8]
				mem64[stack + frame.nm] = a0
				invoke _classify_ident
				mem64[stack + frame.rsn] = r0
				if r0 ~= 0 then
					any_bad = 1
				end

				if is_j ~= 0 then
					if idx >u 1 then
						a0 = ','
						invoke sys.out_push_byte
					end
					addr.near @a0, q_j_id_nm
					invoke sys.out_cstr
					a0 = mem64[stack + frame.nm]
					invoke sys.out_json_cstr
					addr.near @a0, q_j_id_ok
					invoke sys.out_cstr
					t0 = mem64[stack + frame.rsn]
					if t0 == 0 then
						addr.near @a0, q_j_true
						invoke sys.out_cstr
					else
						addr.near @a0, q_j_false
						invoke sys.out_cstr
						addr.near @a0, q_j_id_rsn
						invoke sys.out_cstr
						a0 = mem64[stack + frame.rsn]
						invoke sys.out_json_cstr
					end
					a0 = '}'
					invoke sys.out_push_byte
				else
					a0 = mem64[stack + frame.nm]
					invoke sys.out_cstr
					a0 = ':'
					invoke sys.out_push_byte
					a0 = ' '
					invoke sys.out_push_byte
					t0 = mem64[stack + frame.rsn]
					if t0 == 0 then
						addr.near @a0, q_s_ok
					else
						a0 = t0
					end
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
				end
				idx += 1
			end

			if is_j ~= 0 then
				addr.near @a0, q_j_arr_close
				invoke sys.out_cstr
			end
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = any_bad
			.rqi_ret:
		end
		ret
	end

// ============================================================================
// Shared Register Mask Formatter for `query symbol` / `query state`
// ============================================================================

align 4
// _out_reg_mask(arg0=gp_mask, arg1=abi_id) — writes comma-separated physical GP reg names to ST_OUT_BUF
_out_reg_mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let mask @ abi.s0, abid @ abi.s1, bit @ abi.s2, any @ abi.s3, lim @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			mask = a0
			abid = a1
			any = 0
			a0 = abid
			invoke _abi_gp_lim
			lim = r0
			bit = 0
			while bit <u lim do
				t0 = mask
				t0 &= 1
				if t0 ~= 0 then
					if any ~= 0 then
						addr.near @a0, q_s_comma
						invoke sys.out_cstr
					end
					a0 = abid
					a1 = bit
					invoke core_abi.abi_phys_reg_name
					a0 := r0
					invoke sys.out_cstr
					any = 1
				end
				mask >>= 1
				bit += 1
			end
			if any == 0 then
				addr.near @a0, q_s_none
				invoke sys.out_cstr
			end
		end
		ret
	end

// ============================================================================
// Subcommand 3: `sapphire query symbol <file.asm> <sym>`
// ============================================================================

align 4
// _run_query_symbol(arg0=CliCfg*) -> ret0=exit_code
_run_query_symbol:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, is_j @ abi.s1, sym_q @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_p: u64, found_sym: u64, found_ct: u64, mod_nm: u64, reg_nm: u64, abid: u64, sym_idx: u64, cur_sym: u64, cur_mod_nm: u64), align 16
			cfg = a0
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON
			cnt = mem64[cfg + cli.CFG_POS_LEN]
			if cnt <u 3 then
				a0 = 2
				addr.near @a1, q_err_sym_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqs_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			a0 = mem64[t0 + 8]
			mem64[stack + frame.in_p] = a0
			sym_q = mem64[t0 + 16]

			invoke toml.discover_and_load
			invoke toml.discover_std

			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					t0 = sapphire.ABI_AAPCS64
				else
					t0 = sapphire.ABI_SYSV_X64
				end
				mem64[state + sapphire.ST_ABI] = t0
			end
			mem64[stack + frame.abid] = t0

			a0 = mem64[stack + frame.in_p]
			invoke core_emit.assemble_file
			if r0 == 0 then
				r0 = 1
				goto .rqs_ret
			end

			t0 = 0
			mem64[stack + frame.found_sym] = t0
			mem64[stack + frame.found_ct] = t0
			mem64[stack + frame.mod_nm] = t0
			mem64[stack + frame.reg_nm] = t0
			t0 = -1
			mem64[stack + frame.sym_idx] = t0

			// Search ST_SYMS for exact bare or mod.sym match
			cnt = mem64[state + sapphire.ST_SYM_LEN]
			idx = 0
			while idx <u cnt do
				a0 = idx
				invoke core.sym_ptr
				mem64[stack + frame.cur_sym] = r0
				a2 = r0
				t0 = mem64[a2 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_LOCAL_LABEL then
					idx += 1
					continue
				end
				if t0 == sapphire.SYM_PRIVATE_LABEL then
					idx += 1
					continue
				end
				a0 = mem64[a2 + sapphire.SM_NAME]
				a1 = sym_q
				invoke sys.streq
				if r0 ~= 0 then
					a2 = mem64[stack + frame.cur_sym]
					mem64[stack + frame.found_sym] = a2
					mem64[stack + frame.sym_idx] = idx
					a0 = mem64[a2 + sapphire.SM_MOD]
					invoke core.mod_ptr
					t0 = mem64[r0 + sapphire.MOD_NAME]
					mem64[stack + frame.mod_nm] = t0
					break
				end
				// Also try mod.sym qualified match
				a2 = mem64[stack + frame.cur_sym]
				a0 = mem64[a2 + sapphire.SM_MOD]
				invoke core.mod_ptr
				a1 = mem64[r0 + sapphire.MOD_NAME]
				mem64[stack + frame.cur_mod_nm] = a1
				if a1 ~= 0 then
					a0 = sym_q
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						a0 = mem64[stack + frame.cur_mod_nm]
						invoke sys.strlen
						t0 = sym_q
						t0 += r0
						t1:32 = mem8[t0]
						if t1:32 == '.' then
							a0 = t0
							a0 += 1
							a2 = mem64[stack + frame.cur_sym]
							a1 = mem64[a2 + sapphire.SM_NAME]
							invoke sys.streq
							if r0 ~= 0 then
								a2 = mem64[stack + frame.cur_sym]
								mem64[stack + frame.found_sym] = a2
								mem64[stack + frame.sym_idx] = idx
								t0 = mem64[stack + frame.cur_mod_nm]
								mem64[stack + frame.mod_nm] = t0
								break
							end
						end
					end
				end
				idx += 1
			end

			t0 = mem64[stack + frame.found_sym]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, q_err_sym_nf
				invoke sys.write_cstr
				a0 = 2
				a1 = sym_q
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, q_s_nl
				invoke sys.write_cstr
				r0 = 1
				goto .rqs_ret
			end

			// Resolve region name if placed in a region
			t1 = mem64[t0 + sapphire.SM_REG_IDX]
			if t1 >=s 0 then
				a0 = t1
				invoke core.reg_ptr
				t1 = mem64[r0 + sapphire.RG_NAME]
				mem64[stack + frame.reg_nm] = t1
			end

			// Find matching contract in ST_CONTRACTS
			cnt = mem64[state + sapphire.ST_CONTRACT_LEN]
			idx = 0
			while idx <u cnt do
				t0 = sapphire.CT_SIZE
				a2 = idx
				a2 *= t0
				t0 = mem64[state + sapphire.ST_CONTRACTS]
				a2 += t0
				mem64[stack + frame.cur_sym] = a2
				t0 = mem64[stack + frame.found_sym]
				t1 = mem64[t0 + sapphire.SM_MOD]
				a0 = mem64[a2 + sapphire.CT_MOD]
				if a0 == t1 then
					a0 = mem64[a2 + sapphire.CT_NAME]
					a1 = mem64[t0 + sapphire.SM_NAME]
					invoke sys.streq
					if r0 ~= 0 then
						a2 = mem64[stack + frame.cur_sym]
						mem64[stack + frame.found_ct] = a2
						break
					end
				end
				idx += 1
			end

			// Emit output
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			a2 = mem64[stack + frame.found_sym]
			if is_j ~= 0 then
				addr.near @a0, q_j_sym_1
				invoke sys.out_cstr
				a0 = mem64[stack + frame.mod_nm]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_sym_nm
				invoke sys.out_cstr
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_NAME]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_sym_file
				invoke sys.out_cstr
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_FILE]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_sym_line
				invoke sys.out_cstr
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_LINE]
				invoke sys.out_dec
				t0 = mem64[stack + frame.reg_nm]
				if t0 ~= 0 then
					addr.near @a0, q_j_sym_reg
					invoke sys.out_cstr
					a0 = mem64[stack + frame.reg_nm]
					invoke sys.out_json_cstr
				end
				a2 = mem64[stack + frame.found_sym]
				t0 = mem64[a2 + sapphire.SM_KIND]
				if t0 == sapphire.SYM_CONST then
					addr.near @a0, q_j_sym_val
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_sym]
					a0 = mem64[a2 + sapphire.SM_CACHE_LO]
					invoke sys.out_dec
				end
				a2 = mem64[stack + frame.found_ct]
				if a2 ~= 0 then
					addr.near @a0, q_j_sym_ct
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_IN_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_j_sym_out
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_OUT_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_j_sym_clob
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_CLOB_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_j_sym_smax
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_STACK_MAX]
					invoke sys.out_dec
					addr.near @a0, q_j_sym_snet
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					t0 = mem64[a2 + sapphire.CT_STACK_NET]
					if t0 <s 0 then
						a0 = '-'
						invoke sys.out_push_byte
						a2 = mem64[stack + frame.found_ct]
						t0 = mem64[a2 + sapphire.CT_STACK_NET]
						a0 = 0
						a0 -= t0
					else
						a0 = t0
					end
					invoke sys.out_dec
					a0 = '}'
					invoke sys.out_push_byte
				end
				addr.near @a0, q_j_obj_close
				invoke sys.out_cstr
			else
				a0 = mem64[stack + frame.mod_nm]
				if a0 ~= 0 then
					invoke sys.out_cstr
					a0 = '.'
					invoke sys.out_push_byte
				end
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_NAME]
				invoke sys.out_cstr
				addr.near @a0, q_t_at
				invoke sys.out_cstr
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_FILE]
				invoke sys.out_cstr
				a0 = ':'
				invoke sys.out_push_byte
				a2 = mem64[stack + frame.found_sym]
				a0 = mem64[a2 + sapphire.SM_LINE]
				invoke sys.out_dec
				t0 = mem64[stack + frame.reg_nm]
				if t0 ~= 0 then
					addr.near @a0, q_t_reg
					invoke sys.out_cstr
					a0 = mem64[stack + frame.reg_nm]
					invoke sys.out_cstr
					a0 = ']'
					invoke sys.out_push_byte
				end
				a0 = 10
				invoke sys.out_push_byte
				a2 = mem64[stack + frame.found_ct]
				if a2 ~= 0 then
					addr.near @a0, q_t_ct_in
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_IN_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_t_ct_out
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_OUT_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_t_ct_clob
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_CLOB_MASK]
					a1 = mem64[stack + frame.abid]
					invoke _out_reg_mask
					addr.near @a0, q_t_ct_smax
					invoke sys.out_cstr
					a2 = mem64[stack + frame.found_ct]
					a0 = mem64[a2 + sapphire.CT_STACK_MAX]
					invoke sys.out_dec
					a0 = 10
					invoke sys.out_push_byte
				end
			end

			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = 0
			.rqs_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 4: `sapphire query state <file.asm> <line>`
// ============================================================================

align 4
// _run_query_state(arg0=CliCfg*) -> ret0=exit_code
_run_query_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, is_j @ abi.s1, qso @ abi.s2, abid @ abi.s3, bit @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_p: u64, line_v: u64, actx: u64, lim: u64, any: u64, cl_st: u64, cl_nm: u64), align 16
			cfg = a0
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 3 then
				a0 = 2
				addr.near @a1, q_err_state_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqst_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			a0 = mem64[t0 + 8]
			mem64[stack + frame.in_p] = a0
			a0 = mem64[t0 + 16]
			invoke sys.parse_u64
			if r1 == 0 then
				a0 = 2
				addr.near @a1, q_err_state_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqst_ret
			end
			if r0 == 0 then
				a0 = 2
				addr.near @a1, q_err_state_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqst_ret
			end
			mem64[stack + frame.line_v] = r0

			invoke toml.discover_and_load
			invoke toml.discover_std

			abid = mem64[state + sapphire.ST_ABI]
			if abid == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					abid = sapphire.ABI_AAPCS64
				else
					abid = sapphire.ABI_SYSV_X64
				end
				mem64[state + sapphire.ST_ABI] = abid
			end

			a0 = mem64[stack + frame.in_p]
			invoke core_emit.assemble_file
			if r0 == 0 then
				r0 = 1
				goto .rqst_ret
			end

			// Allocate QueryStateOut + AdviseCtx and run contract prover silently in query mode
			a0 = advise_contracts.QSO_SIZE
			invoke sys.alloc
			qso = r0
			mem64[state + sapphire.ST_QUERY_OUT] = qso
			t0 = mem64[stack + frame.line_v]
			mem64[state + sapphire.ST_QUERY_LINE] = t0

			a0 = advise.AC_SIZE
			invoke sys.alloc
			mem64[stack + frame.actx] = r0
			a0 = 1024
			a0 <<= 6
			invoke sys.alloc
			a1 = mem64[stack + frame.actx]
			mem64[a1 + advise.AC_FINDINGS] = r0
			movi @t0, 1024
			mem64[a1 + advise.AC_FIND_CAP] = t0

			// Suppress normal contract text output during state capture
			t0 = 0
			mem64[state + sapphire.ST_ADV_FLAGS] = t0
			a0 = a1
			invoke advise.build_cfg
			a0 = mem64[stack + frame.actx]
			invoke advise_contracts.check_contracts

			t0 = 0
			mem64[state + sapphire.ST_QUERY_LINE] = t0
			mem64[state + sapphire.ST_QUERY_OUT] = t0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			t0 = mem64[qso + advise_contracts.QSO_FOUND]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, q_err_state_nf
				invoke sys.write_cstr
				r0 = 1
				goto .rqst_ret
			end

			a0 = abid
			invoke _abi_gp_lim
			mem64[stack + frame.lim] = r0

			if is_j ~= 0 then
				addr.near @a0, q_j_st_1
				invoke sys.out_cstr
				a0 = abid
				invoke core_abi.abi_canon_name
				a0 := r0
				invoke sys.out_json_cstr
				addr.near @a0, q_j_st_mod
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_MOD]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_st_sym
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_SYM]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_st_line
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_LINE]
				invoke sys.out_dec
				addr.near @a0, q_j_st_sdep
				invoke sys.out_cstr
				t0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_SDEPTH]
				if t0 <s 0 then
					a0 = '-'
					invoke sys.out_push_byte
					t0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_SDEPTH]
					a0 = 0
					a0 -= t0
				else
					a0 = t0
				end
				invoke sys.out_dec
				addr.near @a0, q_j_st_def
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_VAL_GP]
				a1 = abid
				invoke _out_reg_mask
				addr.near @a0, q_j_st_pres
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_PRES_GP]
				a1 = abid
				invoke _out_reg_mask
				addr.near @a0, q_j_st_unsp
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_UNSP_GP]
				a1 = abid
				invoke _out_reg_mask
				addr.near @a0, q_j_st_clobs
				invoke sys.out_cstr

				t0 = 0
				mem64[stack + frame.any] = t0
				bit = 0
				.rqst_cl_lp:
				t0 = mem64[stack + frame.lim]
				if bit >=u t0 then
					goto .rqst_cl_done
				end
					a0 = qso
					a0 += advise_contracts.QSO_CLOBS
					t0 = bit
					t0 <<= 4
					a0 += t0
					t0 = mem64[a0]
					t1 = mem64[a0 + 8]
					if t0 >u 1 then
						if t1 ~= 0 then
							mem64[stack + frame.cl_st] = t0
							mem64[stack + frame.cl_nm] = t1
							t0 = mem64[stack + frame.any]
							if t0 ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							t0 += 1
							mem64[stack + frame.any] = t0
							addr.near @a0, q_j_cl_reg
							invoke sys.out_cstr
							a0 = abid
							a1 = bit
							invoke core_abi.abi_phys_reg_name
							a0 := r0
							invoke sys.out_json_cstr
							addr.near @a0, q_j_cl_by
							invoke sys.out_cstr
							a0 = mem64[stack + frame.cl_nm]
							invoke sys.out_json_cstr
							addr.near @a0, q_j_cl_line
							invoke sys.out_cstr
							a0 = mem64[stack + frame.cl_st]
							a0 = mem64[a0 + sapphire.SN_LINE]
							invoke sys.out_dec
							a0 = '}'
							invoke sys.out_push_byte
						end
					end
					bit += 1
					goto .rqst_cl_lp
				.rqst_cl_done:
				addr.near @a0, q_j_arr_close
				invoke sys.out_cstr
			else
				a0 = mem64[qso + advise_contracts.QSO_MOD]
				invoke sys.out_cstr
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[qso + advise_contracts.QSO_SYM]
				invoke sys.out_cstr
				addr.near @a0, q_t_st_line
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_LINE]
				invoke sys.out_dec
				addr.near @a0, q_t_st_sdep
				invoke sys.out_cstr
				t0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_SDEPTH]
				if t0 <s 0 then
					a0 = '-'
					invoke sys.out_push_byte
					t0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_SDEPTH]
					a0 = 0
					a0 -= t0
				else
					a0 = t0
				end
				invoke sys.out_dec
				addr.near @a0, q_t_st_def
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_VAL_GP]
				a1 = abid
				invoke _out_reg_mask
				addr.near @a0, q_t_st_pres
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_PRES_GP]
				a1 = abid
				invoke _out_reg_mask
				addr.near @a0, q_t_st_unsp
				invoke sys.out_cstr
				a0 = mem64[qso + advise_contracts.QSO_CSTATE + advise.CS_UNSP_GP]
				a1 = abid
				invoke _out_reg_mask
				a0 = 10
				invoke sys.out_push_byte
			end

			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = 0
			.rqst_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 5: `sapphire query scope <file.asm> <line> [--prefix <tok.>]`
// ============================================================================

align 4
// _run_query_scope(arg0=CliCfg*) -> ret0=exit_code
_run_query_scope:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, is_j @ abi.s1, pfx @ abi.s2, abid @ abi.s3, any @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_p: u64, line_v: u64, plen: u64, idx: u64, cnt: u64, target_mid: u64, symp: u64, pin_safe: u64, tbl: u64), align 16
			cfg = a0
			is_j = mem64[cfg + cli.CFG_FLAGS]
			is_j &= cli.CFGF_JSON
			pfx = mem64[cfg + cli.CFG_KEY]
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			t0 &= sapphire.ADVF_PIN_SAFE
			mem64[stack + frame.pin_safe] = t0

			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 <u 3 then
				a0 = 2
				addr.near @a1, q_err_scope_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqsc_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			a0 = mem64[t0 + 8]
			mem64[stack + frame.in_p] = a0
			a0 = mem64[t0 + 16]
			invoke sys.parse_u64
			if r1 == 0 then
				a0 = 2
				addr.near @a1, q_err_scope_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqsc_ret
			end
			mem64[stack + frame.line_v] = r0

			invoke toml.discover_and_load
			invoke toml.discover_std

			abid = mem64[state + sapphire.ST_ABI]
			if abid == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					abid = sapphire.ABI_AAPCS64
				else
					abid = sapphire.ABI_SYSV_X64
				end
				mem64[state + sapphire.ST_ABI] = abid
			end

			// Strip trailing '.' from prefix if present
			t0 = 0
			mem64[stack + frame.plen] = t0
			if pfx ~= 0 then
				a0 = pfx
				invoke sys.strlen
				if r0 >u 0 then
					t0 = r0
					t0 -= 1
					t1:32 = mem8[pfx + t0]
					if t1:32 == '.' then
						// Copy without trailing '.'
						mem64[stack + frame.plen] = t0
						a0 = t0
						a0 += 1
						invoke sys.alloc
						a1 = r0
						t0 = 0
						t1 = mem64[stack + frame.plen]
						while t0 <u t1 do
							a2:32 = mem8[pfx + t0]
							mem8[a1 + t0] = a2:32
							t0 += 1
						end
						a2 = 0
						mem8[a1 + t1] = a2:32
						pfx = a1
					else
						mem64[stack + frame.plen] = r0
					end
				end
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			any = 0

			// Special case: --prefix abi. doesn't even require full assembly
			if pfx ~= 0 then
				a0 = pfx
				addr.near @a1, q_s_abi
				invoke sys.streq
				if r0 ~= 0 then
					if is_j ~= 0 then
						addr.near @a0, q_j_sc_open
						invoke sys.out_cstr
					end
					addr.near @t0, q_role_tbl
					mem64[stack + frame.tbl] = t0
					.rqsc_abi_lp:
					a2 = mem64[stack + frame.tbl]
					t0 = mem64[a2]
					if t0 == 0 then
						goto .rqsc_done
					end
					a0 = t0
					a0 += a2
					// Under --pin-safe, hide s5
					t1 = mem64[stack + frame.pin_safe]
					if t1 ~= 0 then
						addr.near @a1, q_r_s5
						invoke sys.streq
						if r0 ~= 0 then
							a2 = mem64[stack + frame.tbl]
							a2 += 8
							mem64[stack + frame.tbl] = a2
							goto .rqsc_abi_lp
						end
						a2 = mem64[stack + frame.tbl]
						a0 = mem64[a2]
						a0 += a2
					end
					a1 := a0
					a0 = abid
					invoke core_abi.abi_resolve_role_for
					if r0 ~= 0 then
						if r0 == 4 then
							addr.near @r0, q_s_stack_lr
							mem64[stack + frame.symp] = r0
						else
							a0 = abid
							invoke core_abi.abi_phys_reg_name
							mem64[stack + frame.symp] = r0
						end
						if is_j ~= 0 then
							if any ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							addr.near @a0, q_j_sc_nm
							invoke sys.out_cstr
							a2 = mem64[stack + frame.tbl]
							a0 = mem64[a2]
							a0 += a2
							invoke sys.out_json_cstr
							addr.near @a0, q_j_sc_k_abi
							invoke sys.out_cstr
							a0 = mem64[stack + frame.symp]
							invoke sys.out_json_cstr
							a0 = '}'
							invoke sys.out_push_byte
						else
							addr.near @a0, q_s_abi_dot
							invoke sys.out_cstr
							a2 = mem64[stack + frame.tbl]
							a0 = mem64[a2]
							a0 += a2
							invoke sys.out_cstr
							a0 = ' '
							invoke sys.out_push_byte
							a0 = '('
							invoke sys.out_push_byte
							a0 = mem64[stack + frame.symp]
							invoke sys.out_cstr
							a0 = ')'
							invoke sys.out_push_byte
							a0 = 10
							invoke sys.out_push_byte
						end
						any = 1
					end
					a2 = mem64[stack + frame.tbl]
					a2 += 8
					mem64[stack + frame.tbl] = a2
					goto .rqsc_abi_lp
				end
			end

			// Assemble file to inspect symbols, module aliases, structs, and frames
			a0 = mem64[stack + frame.in_p]
			invoke core_emit.assemble_file
			if r0 == 0 then
				r0 = 1
				goto .rqsc_ret
			end
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			if is_j ~= 0 then
				addr.near @a0, q_j_sc_open
				invoke sys.out_cstr
			end

			// Case A: --prefix <mod>. (imported module alias)
			t0 = -1
			mem64[stack + frame.target_mid] = t0
			if pfx ~= 0 then
				a0 = 0
				a1 = pfx
				invoke core.find_mod_alias
				if r0 >=s 0 then
					mem64[stack + frame.target_mid] = r0
				end
			end

			t0 = mem64[stack + frame.target_mid]
			if t0 >=s 0 then
				// List public symbols + regions of target_mid
				t0 = mem64[state + sapphire.ST_SYM_LEN]
				mem64[stack + frame.cnt] = t0
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rqsc_mod_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .rqsc_mod_regs
				end
				a0 = t0
				invoke core.sym_ptr
				mem64[stack + frame.symp] = r0
				t0 = mem64[r0 + sapphire.SM_MOD]
				t1 = mem64[stack + frame.target_mid]
				if t0 == t1 then
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 ~= sapphire.SYM_LOCAL_LABEL then
						if t0 ~= sapphire.SYM_PRIVATE_LABEL then
							a0 = mem64[r0 + sapphire.SM_NAME]
							t1:32 = mem8[a0]
							if t1:32 ~= '_' then
								if is_j ~= 0 then
									if any ~= 0 then
										a0 = ','
										invoke sys.out_push_byte
									end
									addr.near @a0, q_j_sc_nm
									invoke sys.out_cstr
									a1 = mem64[stack + frame.symp]
									a0 = mem64[a1 + sapphire.SM_NAME]
									invoke sys.out_json_cstr
									addr.near @a0, q_j_sc_k_sym
									invoke sys.out_cstr
								else
									a0 = pfx
									invoke sys.out_cstr
									a0 = '.'
									invoke sys.out_push_byte
									a1 = mem64[stack + frame.symp]
									a0 = mem64[a1 + sapphire.SM_NAME]
									invoke sys.out_cstr
									a0 = 10
									invoke sys.out_push_byte
								end
								any = 1
							end
						end
					end
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rqsc_mod_lp

				.rqsc_mod_regs:
				t0 = mem64[state + sapphire.ST_REG_LEN]
				mem64[stack + frame.cnt] = t0
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rqsc_rg_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .rqsc_done
				end
				a0 = t0
				invoke core.reg_ptr
				mem64[stack + frame.symp] = r0
				t0 = mem64[r0 + sapphire.RG_MOD]
				t1 = mem64[stack + frame.target_mid]
				if t0 == t1 then
					if is_j ~= 0 then
						if any ~= 0 then
							a0 = ','
							invoke sys.out_push_byte
						end
						addr.near @a0, q_j_sc_nm
						invoke sys.out_cstr
						a1 = mem64[stack + frame.symp]
						a0 = mem64[a1 + sapphire.RG_NAME]
						invoke sys.out_json_cstr
						addr.near @a0, q_j_sc_k_reg
						invoke sys.out_cstr
					else
						a0 = pfx
						invoke sys.out_cstr
						a0 = '.'
						invoke sys.out_push_byte
						a1 = mem64[stack + frame.symp]
						a0 = mem64[a1 + sapphire.RG_NAME]
						invoke sys.out_cstr
						addr.near @a0, q_t_reg_tag
						invoke sys.out_cstr
					end
					any = 1
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rqsc_rg_lp
			end

			// Case B: --prefix <Struct>. / <Enum>. (dot-prefixed SYM_CONST in module 0)
			if pfx ~= 0 then
				t0 = mem64[state + sapphire.ST_SYM_LEN]
				mem64[stack + frame.cnt] = t0
				t0 = 0
				mem64[stack + frame.idx] = t0
				.rqsc_dot_lp:
				t0 = mem64[stack + frame.idx]
				t1 = mem64[stack + frame.cnt]
				if t0 >=u t1 then
					goto .rqsc_done
				end
				a0 = t0
				invoke core.sym_ptr
				mem64[stack + frame.symp] = r0
				t0 = mem64[r0 + sapphire.SM_MOD]
				if t0 == 0 then
					a0 = mem64[r0 + sapphire.SM_NAME]
					a1 = pfx
					invoke advise.str_has_prefix
					if r0 ~= 0 then
						a1 = mem64[stack + frame.symp]
						a0 = mem64[a1 + sapphire.SM_NAME]
						t0 = mem64[stack + frame.plen]
						t1:32 = mem8[a0 + t0]
						if t1:32 == '.' then
							if is_j ~= 0 then
								if any ~= 0 then
									a0 = ','
									invoke sys.out_push_byte
								end
								addr.near @a0, q_j_sc_nm
								invoke sys.out_cstr
								a1 = mem64[stack + frame.symp]
								a0 = mem64[a1 + sapphire.SM_NAME]
								invoke sys.out_json_cstr
								addr.near @a0, q_j_sc_k_cst
								invoke sys.out_cstr
								a1 = mem64[stack + frame.symp]
								a0 = mem64[a1 + sapphire.SM_CACHE_LO]
								invoke sys.out_dec
								a0 = '}'
								invoke sys.out_push_byte
							else
								a1 = mem64[stack + frame.symp]
								a0 = mem64[a1 + sapphire.SM_NAME]
								invoke sys.out_cstr
								a0 = ' '
								invoke sys.out_push_byte
								a0 = '='
								invoke sys.out_push_byte
								a0 = ' '
								invoke sys.out_push_byte
								a1 = mem64[stack + frame.symp]
								a0 = mem64[a1 + sapphire.SM_CACHE_LO]
								invoke sys.out_dec
								a0 = 10
								invoke sys.out_push_byte
							end
							any = 1
						end
					end
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .rqsc_dot_lp
			end

			// Case C: Bare scope (no --prefix): list imported module aliases + module 0 top-level symbols
			a0 = 0
			invoke core.mod_ptr
			a2 = mem64[r0 + sapphire.MOD_ALIASES]
			mem64[stack + frame.symp] = a2
			.rqsc_al_lp:
			a2 = mem64[stack + frame.symp]
			if a2 == 0 then
				goto .rqsc_top_syms
			end
			if is_j ~= 0 then
				if any ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				addr.near @a0, q_j_sc_nm
				invoke sys.out_cstr
				a2 = mem64[stack + frame.symp]
				a0 = mem64[a2 + sapphire.MA_NAME]
				invoke sys.out_json_cstr
				addr.near @a0, q_j_sc_k_mod
				invoke sys.out_cstr
			else
				a2 = mem64[stack + frame.symp]
				a0 = mem64[a2 + sapphire.MA_NAME]
				invoke sys.out_cstr
				addr.near @a0, q_t_mod_tag
				invoke sys.out_cstr
			end
			any = 1
			a2 = mem64[stack + frame.symp]
			a2 = mem64[a2 + sapphire.MA_NEXT]
			mem64[stack + frame.symp] = a2
			goto .rqsc_al_lp

			.rqsc_top_syms:
			t0 = mem64[state + sapphire.ST_SYM_LEN]
			mem64[stack + frame.cnt] = t0
			t0 = 0
			mem64[stack + frame.idx] = t0
			.rqsc_ts_lp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.cnt]
			if t0 >=u t1 then
				goto .rqsc_done
			end
			a0 = t0
			invoke core.sym_ptr
			mem64[stack + frame.symp] = r0
			t0 = mem64[r0 + sapphire.SM_MOD]
			if t0 == 0 then
				t0 = mem64[r0 + sapphire.SM_KIND]
				if t0 ~= sapphire.SYM_LOCAL_LABEL then
					if t0 ~= sapphire.SYM_PRIVATE_LABEL then
						if is_j ~= 0 then
							if any ~= 0 then
								a0 = ','
								invoke sys.out_push_byte
							end
							addr.near @a0, q_j_sc_nm
							invoke sys.out_cstr
							a1 = mem64[stack + frame.symp]
							a0 = mem64[a1 + sapphire.SM_NAME]
							invoke sys.out_json_cstr
							addr.near @a0, q_j_sc_k_sym
							invoke sys.out_cstr
						else
							a1 = mem64[stack + frame.symp]
							a0 = mem64[a1 + sapphire.SM_NAME]
							invoke sys.out_cstr
							a0 = 10
							invoke sys.out_push_byte
						end
						any = 1
					end
				end
			end
			t0 = mem64[stack + frame.idx]
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .rqsc_ts_lp

			.rqsc_done:
			if is_j ~= 0 then
				addr.near @a0, q_j_arr_close
				invoke sys.out_cstr
			end
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = 0
			.rqsc_ret:
		end
		ret
	end

// ============================================================================
// Subcommand 6: inspect cost [sym] <file> [--json]
// ============================================================================

_run_query_cost:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, arr @ abi.s1, ctx @ abi.s2, idx @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: u64, json: u64, first: u64, cd: u64, af: u64, item: u64, status: u64, plan: u64, bviol: u64, sb: u64), align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			mem64[stack + frame.json] = t0
			count = mem64[cfg + cli.CFG_POS_LEN]
			if count <u 2 then
				goto .qc_usage
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			if count >=u 3 then
				a0 = mem64[t0 + 8]
				invoke cli.add_only_syms
				t0 = mem64[cfg + cli.CFG_POS_ARGS]
				a0 = mem64[t0 + 16]
			else
				a0 = mem64[t0 + 8]
			end
			mem64[stack + frame.path] = a0
			invoke toml.discover_and_load
			invoke toml.discover_std
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 == 0 then
				t1 = mem64[state + sapphire.ST_ARCH]
				if t1 == sapphire.ARCH_AARCH64 then
					t0 = sapphire.ABI_AAPCS64
				else
					t0 = sapphire.ABI_SYSV_X64
				end
				mem64[state + sapphire.ST_ABI] = t0
			end
			a0 = mem64[stack + frame.path]
			invoke core_emit.assemble_file
			if r0 == 0 then
				r0 = 1
				goto .qc_done
			end
			a0 = 8
			invoke sys.alloc
			mem64[state + sapphire.ST_QUERY_OUT] = r0
			t0 = -2
			mem64[state + sapphire.ST_QUERY_LINE] = t0
			a0 = advise.AC_SIZE
			invoke sys.alloc
			ctx = r0
			movi @a0, 65536
			invoke sys.alloc
			mem64[ctx + advise.AC_FINDINGS] = r0
			t0 = 1024
			mem64[ctx + advise.AC_FIND_CAP] = t0
			movi @t0, sapphire.ADVF_JSON | sapphire.ADVF_CONTRACTS
			mem64[state + sapphire.ST_ADV_FLAGS] = t0
			a0 = ctx
			invoke advise.build_cfg
			a0 = ctx
			invoke advise_contracts.check_contracts
			t0 = mem64[state + sapphire.ST_QUERY_OUT]
			arr = mem64[t0]
			t0 = 0
			mem64[state + sapphire.ST_QUERY_OUT] = t0
			mem64[state + sapphire.ST_QUERY_LINE] = t0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[stack + frame.first] = t0
			t0 = mem64[stack + frame.json]
			if t0 ~= 0 then
				addr.near @a0, .qc_json_open
				invoke sys.out_cstr
			else
				addr.near @a0, .qc_header
				invoke sys.out_cstr
			end
			idx = 0
			.qc_loop:
			count = mem64[state + sapphire.ST_CONTRACT_LEN]
			if idx >=u count then
				goto .qc_end
			end
			t0 = idx
			t1 = sapphire.CT_SIZE
			t0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			mem64[stack + frame.cd] = t0
			t1 = mem64[t0 + sapphire.CT_FLAGS]
			t1 &= sapphire.CT_FLG_CALLBACK
			if t1 ~= 0 then
				goto .qc_next
			end
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.cd]
				a0 = mem64[a0 + sapphire.CT_MOD]
				invoke core.mod_ptr
				a0 = mem64[r0 + sapphire.MOD_NAME]
				t0 = mem64[stack + frame.cd]
				a1 = mem64[t0 + sapphire.CT_NAME]
				invoke advise_contracts.sym_matches_only
				if r0 == 0 then
					goto .qc_next
				end
			end
			a0 = arr
			a1 = mem64[stack + frame.cd]
			invoke advise_contracts.artifact_for
			if r0 == 0 then
				goto .qc_next
			end
			mem64[stack + frame.af] = r0
			t0 = mem64[r0 + advise_contracts.AF_PLAN_PTR]
			mem64[stack + frame.plan] = t0
			a0 = mem64[stack + frame.cd]
			a1 = mem64[stack + frame.af]
			invoke advise_contracts.artifact_violated
			mem64[stack + frame.bviol] = r0
			t0 = 0
			mem64[stack + frame.item] = t0
			t0 = mem64[ctx + advise.AC_CT_ITEMS]
			t1 = mem64[ctx + advise.AC_CT_LEN]
			count = 0
			while count <u t1 do
				a0 = count
				a0 <<= 7
				a0 += t0
				a1 = mem64[a0 + advise.CTI_SYM]
				a2 = mem64[stack + frame.cd]
				a2 = mem64[a2 + sapphire.CT_NAME]
				if a1 == a2 then
					mem64[stack + frame.item] = a0
					break
				end
				count += 1
			end
			t0 = mem64[stack + frame.item]
			if t0 == 0 then
				t0 = 2
			else
				t0 = mem64[t0 + advise.CTI_STATUS]
			end
			mem64[stack + frame.status] = t0
			t0 = mem64[stack + frame.json]
			if t0 ~= 0 then
				t0 = mem64[stack + frame.first]
				if t0 ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				addr.near @a0, .qc_obj
				invoke sys.out_cstr
				a0 = mem64[state + sapphire.ST_ABI]
				invoke core_abi.abi_canon_name
				a0 := r0
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_sym
				invoke sys.out_cstr
				a0 = mem64[stack + frame.cd]
				a0 = mem64[a0 + sapphire.CT_NAME]
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_bytes
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_BYTES]
				invoke sys.out_dec
				addr.near @a0, .qc_j_peak
				invoke sys.out_cstr
				a0 = 0
				t0 = mem64[stack + frame.item]
				if t0 ~= 0 then
					a0 = mem64[t0 + advise.CTI_PEAK_STACK]
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_net
				invoke sys.out_cstr
				a0 = 0
				t0 = mem64[stack + frame.item]
				if t0 ~= 0 then
					a0 = mem64[t0 + advise.CTI_STACK_NET]
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_saves
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SAVES]
				invoke sys.out_dec
				addr.near @a0, .qc_j_spills
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SPILLS]
				invoke sys.out_dec
				addr.near @a0, .qc_j_calls
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_CALLS]
				invoke sys.out_dec
				addr.near @a0, .qc_j_syscalls
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SYSCALLS]
				invoke sys.out_dec
				addr.near @a0, .qc_j_allocs
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_ALLOCS]
				invoke sys.out_dec
				addr.near @a0, .qc_j_abi
				invoke sys.out_cstr
				t0 = mem64[stack + frame.status]
				if t0 == 1 then
					addr.near @a0, .qc_violated
				elseif t0 == 2 then
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_unproven
					end
				else
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_proven
					end
				end
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_abi_status
				invoke sys.out_cstr
				t0 = mem64[stack + frame.status]
				if t0 == 1 then
					addr.near @a0, .qc_violated
				elseif t0 == 2 then
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_unproven
					end
				else
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_proven
					end
				end
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_budget
				invoke sys.out_cstr
				t0 = mem64[stack + frame.bviol]
				if t0 ~= 0 then
					addr.near @a0, .qc_violated
				else
					addr.near @a0, .qc_proven
				end
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_pstack
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0 = mem64[t0 + ir_builder.IrPlannedCost.planned_stack]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_pspills
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0 = mem64[t0 + ir_builder.IrPlannedCost.planned_spills]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_sreason
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem32[t0 + ir_builder.IrPlannedCost.spill_reason]
				else
					a0 = 0
				end
				invoke advise_contracts.spill_reason_name
				a0 := r0
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_lgp
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_gp]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_lfp
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_fp]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_lvec
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_vec]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_j_fsinsn
				invoke sys.out_cstr
				t0 = mem64[stack + frame.af]
				t1 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_MNEM]
				if t1 ~= 0 then
					invoke advise.sb_begin
					mem64[stack + frame.sb] = r0
					t0 = mem64[stack + frame.af]
					a0 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_MNEM]
					invoke advise.sb_cstr
					addr.near @a0, .qc_t_at
					invoke advise.sb_cstr
					t0 = mem64[stack + frame.af]
					a0 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_OFF]
					invoke advise.sb_u64
					a0 = mem64[stack + frame.sb]
					invoke advise.sb_end
					a0 := r0
				else
					addr.near @a0, .qc_empty
				end
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_ssrc
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a1 = mem64[t0 + ir_builder.IrPlannedCost.spill_file]
					a2 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
					if a1 ~= 0 then
						invoke advise.sb_begin
						mem64[stack + frame.sb] = r0
						t0 = mem64[stack + frame.plan]
						a0 = mem64[t0 + ir_builder.IrPlannedCost.spill_file]
						invoke advise.sb_cstr
						a0 = ':'
						invoke advise.sb_ch
						t0 = mem64[stack + frame.plan]
						a0:32 = mem32[t0 + ir_builder.IrPlannedCost.spill_line]
						invoke advise.sb_u64
						t0 = mem64[stack + frame.plan]
						t1 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
						if t1 ~= 0 then
							a0 = ' '
							invoke advise.sb_ch
							t0 = mem64[stack + frame.plan]
							a0 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
							invoke advise.sb_cstr
						end
						a0 = mem64[stack + frame.sb]
						invoke advise.sb_end
						a0 := r0
					elseif a2 ~= 0 then
						a0 = a2
					else
						addr.near @a0, .qc_empty
					end
				else
					addr.near @a0, .qc_empty
				end
				invoke sys.out_json_cstr
				addr.near @a0, .qc_j_prec
				invoke sys.out_cstr
				t0 = mem64[stack + frame.af]
				t1 = mem64[t0 + advise_contracts.AF_PLAN_PTR]
				if t1 == 0 then
					addr.near @a0, q_j_null
				else
					t0 = mem64[t0 + advise_contracts.AF_PLAN_MISMATCH]
					if t0 ~= 0 then
						addr.near @a0, q_j_false
					else
						addr.near @a0, q_j_true
					end
				end
				invoke sys.out_cstr
				a0 = '}'
				invoke sys.out_push_byte
			else
				a0 = mem64[state + sapphire.ST_ABI]
				invoke core_abi.abi_canon_name
				a0 := r0
				invoke sys.out_cstr
				a0 = ' '
				invoke sys.out_push_byte
				a0 = mem64[stack + frame.cd]
				a0 = mem64[a0 + sapphire.CT_NAME]
				invoke sys.out_cstr
				addr.near @a0, .qc_t_bytes
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_BYTES]
				invoke sys.out_dec
				addr.near @a0, .qc_t_peak
				invoke sys.out_cstr
				a0 = 0
				t0 = mem64[stack + frame.item]
				if t0 ~= 0 then
					a0 = mem64[t0 + advise.CTI_PEAK_STACK]
				end
				invoke sys.out_dec
				addr.near @a0, .qc_t_net
				invoke sys.out_cstr
				a0 = 0
				t0 = mem64[stack + frame.item]
				if t0 ~= 0 then
					a0 = mem64[t0 + advise.CTI_STACK_NET]
				end
				invoke sys.out_dec
				addr.near @a0, .qc_t_saves
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SAVES]
				invoke sys.out_dec
				addr.near @a0, .qc_t_spills
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SPILLS]
				invoke sys.out_dec
				addr.near @a0, .qc_t_calls
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_CALLS]
				invoke sys.out_dec
				addr.near @a0, .qc_t_syscalls
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_SYSCALLS]
				invoke sys.out_dec
				addr.near @a0, .qc_t_allocs
				invoke sys.out_cstr
				a0 = mem64[stack + frame.af]
				a0 = mem64[a0 + advise_contracts.AF_ALLOCS]
				invoke sys.out_dec
				addr.near @a0, .qc_t_abi
				invoke sys.out_cstr
				t0 = mem64[stack + frame.status]
				if t0 == 1 then
					addr.near @a0, .qc_violated
				elseif t0 == 2 then
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_unproven
					end
				else
					a0 = mem64[stack + frame.cd]
					t0 = mem64[a0 + sapphire.CT_FLAGS]
					t0 &= sapphire.CT_FLG_TRUSTED
					if t0 ~= 0 then
						addr.near @a0, .qc_trusted
					else
						addr.near @a0, .qc_proven
					end
				end
				invoke sys.out_cstr
				addr.near @a0, .qc_t_budget
				invoke sys.out_cstr
				t0 = mem64[stack + frame.bviol]
				if t0 ~= 0 then
					addr.near @a0, .qc_violated
				else
					addr.near @a0, .qc_proven
				end
				invoke sys.out_cstr
				a0 = 10
				invoke sys.out_push_byte
				// Concise indented explanation line when budget/contract violated or spills present with provenance
				t0 = mem64[stack + frame.bviol]
				t1 = mem64[stack + frame.status]
				if t0 ~= 0 then
					goto .qc_explain
				end
				if t1 == 1 then
					goto .qc_explain
				end
				t0 = mem64[stack + frame.af]
				t1 = mem64[t0 + advise_contracts.AF_SPILLS]
				if t1 ~= 0 then
					t1 = mem64[stack + frame.plan]
					if t1 ~= 0 then
						goto .qc_explain
					end
					t1 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_MNEM]
					if t1 ~= 0 then
						goto .qc_explain
					end
				end
				goto .qc_explain_done
				.qc_explain:
				addr.near @a0, .qc_t_cause
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_gp]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_t_fp
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_fp]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_t_vec
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem16[t0 + ir_builder.IrPlannedCost.max_live_vec]
				else
					a0 = 0
				end
				invoke sys.out_dec
				addr.near @a0, .qc_t_rsn
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a0:32 = mem32[t0 + ir_builder.IrPlannedCost.spill_reason]
				else
					a0 = 0
				end
				invoke advise_contracts.spill_reason_name
				a0 := r0
				invoke sys.out_cstr
				t0 = mem64[stack + frame.plan]
				if t0 ~= 0 then
					a1 = mem64[t0 + ir_builder.IrPlannedCost.spill_file]
					a2 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
					if a1 ~= 0 then
						addr.near @a0, .qc_t_src
						invoke sys.out_cstr
						t0 = mem64[stack + frame.plan]
						a0 = mem64[t0 + ir_builder.IrPlannedCost.spill_file]
						invoke sys.out_cstr
						a0 = ':'
						invoke sys.out_push_byte
						t0 = mem64[stack + frame.plan]
						a0:32 = mem32[t0 + ir_builder.IrPlannedCost.spill_line]
						invoke sys.out_dec
						t0 = mem64[stack + frame.plan]
						t1 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
						if t1 ~= 0 then
							a0 = ' '
							invoke sys.out_push_byte
							t0 = mem64[stack + frame.plan]
							a0 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
							invoke sys.out_cstr
						end
					elseif a2 ~= 0 then
						addr.near @a0, .qc_t_src
						invoke sys.out_cstr
						t0 = mem64[stack + frame.plan]
						a0 = mem64[t0 + ir_builder.IrPlannedCost.spill_op]
						invoke sys.out_cstr
					end
				end
				t0 = mem64[stack + frame.af]
				t1 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_MNEM]
				if t1 ~= 0 then
					addr.near @a0, .qc_t_insn
					invoke sys.out_cstr
					t0 = mem64[stack + frame.af]
					a0 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_MNEM]
					invoke sys.out_cstr
					addr.near @a0, .qc_t_at
					invoke sys.out_cstr
					t0 = mem64[stack + frame.af]
					a0 = mem64[t0 + advise_contracts.AF_FIRST_SPILL_OFF]
					invoke sys.out_dec
				end
				a0 = 10
				invoke sys.out_push_byte
				.qc_explain_done:
			end
			t0 = 1
			mem64[stack + frame.first] = t0
			.qc_next:
			idx += 1
			goto .qc_loop
			.qc_end:
			t0 = mem64[stack + frame.json]
			if t0 ~= 0 then
				addr.near @a0, .qc_json_close
				invoke sys.out_cstr
			end
			t0 = mem64[cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_NO_STDOUT
			if t0 == 0 then
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
			end
			r0 = 0
			goto .qc_done
			.qc_usage:
			a0 = 2
			addr.near @a1, .qc_usage_msg
			invoke sys.write_cstr
			r0 = 2
			.qc_done:
		end
		ret
	end

.qc_usage_msg: byte "usage: sapphire inspect cost [sym] <file> [--only sym] [--json]\n", 0
.qc_header: byte "target routine code_bytes stack_peak stack_net saves spills calls syscalls allocations abi budget\n", 0
.qc_json_open: byte "{\"routines\":[", 0
.qc_json_close: byte "]}\n", 0
.qc_obj: byte "{\"target\":", 0
.qc_j_sym: byte ",\"symbol\":", 0
.qc_j_bytes: byte ",\"code_bytes\":", 0
.qc_j_peak: byte ",\"stack_peak\":", 0
.qc_j_net: byte ",\"stack_net\":", 0
.qc_j_saves: byte ",\"saves\":", 0
.qc_j_spills: byte ",\"spills\":", 0
.qc_j_calls: byte ",\"calls\":", 0
.qc_j_syscalls: byte ",\"syscalls\":", 0
.qc_j_allocs: byte ",\"allocations\":", 0
.qc_j_abi: byte ",\"abi\":", 0
.qc_j_abi_status: byte ",\"abi_status\":", 0
.qc_j_budget: byte ",\"budget\":", 0
.qc_j_pstack: byte ",\"planned_stack\":", 0
.qc_j_pspills: byte ",\"planned_spills\":", 0
.qc_j_sreason: byte ",\"spill_reason\":", 0
.qc_j_lgp: byte ",\"live_gp\":", 0
.qc_j_lfp: byte ",\"live_fp\":", 0
.qc_j_lvec: byte ",\"live_vec\":", 0
.qc_j_fsinsn: byte ",\"first_spill_insn\":", 0
.qc_j_ssrc: byte ",\"spill_source\":", 0
.qc_j_prec: byte ",\"plan_reconciled\":", 0
.qc_empty: byte "", 0
.qc_t_cause: byte "  cause: live=gp:", 0
.qc_t_fp: byte "/fp:", 0
.qc_t_vec: byte "/vec:", 0
.qc_t_rsn: byte " reason=", 0
.qc_t_src: byte " source=", 0
.qc_t_insn: byte " insn=", 0
.qc_t_at: byte " @ +", 0
.qc_t_bytes: byte " ", 0
.qc_t_peak: byte " ", 0
.qc_t_net: byte " ", 0
.qc_t_saves: byte " ", 0
.qc_t_spills: byte " ", 0
.qc_t_calls: byte " ", 0
.qc_t_syscalls: byte " ", 0
.qc_t_allocs: byte " ", 0
.qc_t_abi: byte " ", 0
.qc_t_budget: byte " ", 0
.qc_proven: byte "proven", 0
.qc_violated: byte "violated", 0
.qc_unproven: byte "unproven", 0
.qc_trusted: byte "trusted", 0

// ============================================================================
// Top-Level Dispatcher: `run_query_cmd(CliCfg*) -> exit_code`
// ============================================================================

align 4
run_query_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let cfg @ abi.s0, sub @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cfg = a0
			t0 = mem64[cfg + cli.CFG_POS_LEN]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, q_err_usage
				invoke sys.write_cstr
				r0 = 2
				goto .rqc_ret
			end
			t0 = mem64[cfg + cli.CFG_POS_ARGS]
			sub = mem64[t0]

			a0 = sub
			addr.near @a1, q_sub_abi
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_abi
				goto .rqc_ret
			end
			a0 = sub
			addr.near @a1, q_sub_ident
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_ident
				goto .rqc_ret
			end
			a0 = sub
			addr.near @a1, q_sub_symbol
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_symbol
				goto .rqc_ret
			end
			a0 = sub
			addr.near @a1, q_sub_state
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_state
				goto .rqc_ret
			end
			a0 = sub
			addr.near @a1, q_sub_scope
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_scope
				goto .rqc_ret
			end
			a0 = sub
			addr.near @a1, q_sub_cost
			invoke sys.streq
			if r0 ~= 0 then
				a0 = cfg
				invoke _run_query_cost
				goto .rqc_ret
			end

			a0 = 2
			addr.near @a1, q_err_usage
			invoke sys.write_cstr
			r0 = 2
			.rqc_ret:
		end
		ret
	end

// ============================================================================
// String & Role Tables
// ============================================================================

q_sub_abi:    byte "abi", 0
q_sub_ident:  byte "ident", 0
q_sub_symbol: byte "symbol", 0
q_sub_state:  byte "state", 0
q_sub_scope:  byte "scope", 0
q_sub_cost:   byte "cost", 0

q_s_x86_32:      byte "x86_32", 0
q_s_x86_64:      byte "x86_64", 0
q_s_aarch64:     byte "aarch64", 0
q_s_obj_elf:     byte "elf", 0
q_s_obj_coff:    byte "coff", 0
q_s_obj_macho:   byte "macho", 0
q_s_eqeq:        byte "==", 0
q_s_sp_lp:       byte " (", 0
q_s_res_pinsafe: byte " (pin-safe)", 0
q_s_res_x18:     byte "x18 (OS TLS/TEB)", 0
q_s_ok:          byte "ok", 0
q_s_none:        byte "none", 0
q_s_comma:       byte ", ", 0
q_s_nl:          byte "\n", 0
q_s_abi:         byte "abi", 0
q_s_abi_dot:     byte "abi.", 0
q_s_stack_lr:    byte "stack", 0

q_s_id_bad:   byte "invalid_identifier_syntax", 0
q_s_id_reg:   byte "reserved_arch_register", 0
q_s_id_dir:   byte "reserved_directive", 0
q_s_id_syn:   byte "reserved_syntax_word", 0
q_s_id_res:   byte "reserved_keyword", 0
q_s_id_mnem:  byte "reserved_mnemonic", 0

q_r_arg0: byte "arg0", 0
q_r_arg1: byte "arg1", 0
q_r_arg2: byte "arg2", 0
q_r_arg3: byte "arg3", 0
q_r_arg4: byte "arg4", 0
q_r_arg5: byte "arg5", 0
q_r_arg6: byte "arg6", 0
q_r_arg7: byte "arg7", 0
q_r_ret0: byte "ret0", 0
q_r_ret1: byte "ret1", 0
q_r_t0:   byte "t0", 0
q_r_t1:   byte "t1", 0
q_r_s0:   byte "s0", 0
q_r_s1:   byte "s1", 0
q_r_s2:   byte "s2", 0
q_r_s3:   byte "s3", 0
q_r_s4:   byte "s4", 0
q_r_s5:   byte "s5", 0
q_r_s6: byte "s6", 0
q_r_s7: byte "s7", 0
q_r_s8: byte "s8", 0
q_r_s9: byte "s9", 0
q_r_lr:   byte "lr", 0

align 8
q_role_tbl:
	qword q_r_arg0 - (q_role_tbl + 0)
	qword q_r_arg1 - (q_role_tbl + 8)
	qword q_r_arg2 - (q_role_tbl + 16)
	qword q_r_arg3 - (q_role_tbl + 24)
	qword q_r_arg4 - (q_role_tbl + 32)
	qword q_r_arg5 - (q_role_tbl + 40)
	qword q_r_arg6 - (q_role_tbl + 48)
	qword q_r_arg7 - (q_role_tbl + 56)
q_return_roles:
	qword q_r_ret0 - (q_role_tbl + 64)
	qword q_r_ret1 - (q_role_tbl + 72)
	qword q_r_t0 - (q_role_tbl + 80)
	qword q_r_t1 - (q_role_tbl + 88)
	qword q_r_s0 - (q_role_tbl + 96)
	qword q_r_s1 - (q_role_tbl + 104)
	qword q_r_s2 - (q_role_tbl + 112)
	qword q_r_s3 - (q_role_tbl + 120)
	qword q_r_s4 - (q_role_tbl + 128)
	qword q_r_s5 - (q_role_tbl + 136)
	qword q_r_s6 - (q_role_tbl + 144)
	qword q_r_s7 - (q_role_tbl + 152)
	qword q_r_s8 - (q_role_tbl + 160)
	qword q_r_s9 - (q_role_tbl + 168)
	qword q_r_lr - (q_role_tbl + 176)
	qword 0

q_profile_fields:
	qword q_field_pointer_size - q_profile_fields, sapphire.AP_WORD
	qword q_field_long_size - q_profile_fields, sapphire.AP_LONG
	qword q_field_stack_align - q_profile_fields, sapphire.AP_STACK_ALIGN
	qword q_field_max_gp_args - q_profile_fields, sapphire.AP_INT_ARGS
	qword q_field_fp_args - q_profile_fields, sapphire.AP_FP_ARGS
	qword q_field_red_zone - q_profile_fields, sapphire.AP_RED_ZONE
	qword q_field_shadow_space - q_profile_fields, sapphire.AP_SHADOW
	qword q_field_volatile_gp - q_profile_fields, sapphire.AP_VOLATILE_GP
	qword q_field_saved_gp - q_profile_fields, sapphire.AP_SAVED_GP
	qword q_field_wide_align - q_profile_fields, sapphire.AP_WIDE_ALIGN
	qword q_field_sret_pop - q_profile_fields, sapphire.AP_SRET_POP
	qword 0,0
q_field_pointer_size: byte "pointer_size", 0
q_field_long_size: byte "long_size", 0
q_field_stack_align: byte "stack_align", 0
q_field_max_gp_args: byte "max_gp_args", 0
q_field_fp_args: byte "fp_args", 0
q_field_red_zone: byte "red_zone", 0
q_field_shadow_space: byte "shadow_space", 0
q_field_volatile_gp: byte "volatile_gp", 0
q_field_saved_gp: byte "saved_gp", 0
q_field_wide_align: byte "wide_align", 0
q_field_sret_pop: byte "sret_pop", 0

q_j_abis_open:  byte "{\"abis\":[", 0
q_j_abi_1:      byte "{\"abi\":", 0
q_j_abi_arch:   byte ",\"arch\":", 0
q_j_abi_obj:    byte ",\"object_format\":", 0
q_j_abi_ov:     byte ",\"overlaps\":", 0
q_j_abi_res:    byte ",\"reserved\":", 0
q_j_abi_roles:  byte ",\"roles\":{", 0
q_j_abi_end:    byte "}}", 0
q_j_arr_close:  byte "]}\n", 0
q_j_obj_close:  byte "}\n", 0
q_j_true:       byte "true", 0
q_j_false:      byte "false", 0
q_j_null:       byte "null", 0

q_t_abi_hdr:    byte " (arch=", 0
q_t_abi_obj:    byte ", object_format=", 0
q_t_abi_ov:     byte ", overlaps=", 0
q_t_abi_res:    byte ", reserved=", 0
q_t_abi_roles:  byte ")\n  ", 0

q_j_id_open:   byte "{\"identifiers\":[", 0
q_j_id_nm:     byte "{\"name\":", 0
q_j_id_ok:     byte ",\"ok\":", 0
q_j_id_rsn:    byte ",\"reason\":", 0

q_j_sym_1:     byte "{\"module\":", 0
q_j_sym_nm:    byte ",\"symbol\":", 0
q_j_sym_file:  byte ",\"file\":", 0
q_j_sym_line:  byte ",\"line\":", 0
q_j_sym_reg:   byte ",\"region\":", 0
q_j_sym_val:   byte ",\"value\":", 0
q_j_sym_ct:    byte ",\"contract\":{\"inputs\":\"", 0
q_j_sym_out:   byte "\",\"outputs\":\"", 0
q_j_sym_clob:  byte "\",\"clobbers\":\"", 0
q_j_sym_smax:  byte "\",\"stack_max\":", 0
q_j_sym_snet:  byte ",\"stack_net\":", 0
q_t_at:        byte " @ ", 0
q_t_reg:       byte " [region ", 0
q_t_ct_in:     byte "  inputs: ", 0
q_t_ct_out:    byte " | outputs: ", 0
q_t_ct_clob:   byte " | clobbers: ", 0
q_t_ct_smax:   byte " | stack_max: ", 0

q_j_st_1:      byte "{\"target\":", 0
q_j_st_mod:    byte ",\"module\":", 0
q_j_st_sym:    byte ",\"symbol\":", 0
q_j_st_line:   byte ",\"line\":", 0
q_j_st_sdep:   byte ",\"stack_depth\":", 0
q_j_st_def:    byte ",\"defined_gp\":\"", 0
q_j_st_pres:   byte "\",\"preserved_gp\":\"", 0
q_j_st_unsp:   byte "\",\"unspecified_gp\":\"", 0
q_j_st_clobs:  byte "\",\"clobbered_by\":[", 0
q_j_cl_reg:    byte "{\"reg\":", 0
q_j_cl_by:     byte ",\"callee\":", 0
q_j_cl_line:   byte ",\"line\":", 0
q_t_st_line:   byte " line ", 0
q_t_st_sdep:   byte " (sdepth=", 0
q_t_st_def:    byte ")\n  defined:     ", 0
q_t_st_pres:   byte "\n  preserved:   ", 0
q_t_st_unsp:   byte "\n  unspecified: ", 0

q_j_sc_open:   byte "{\"items\":[", 0
q_j_sc_nm:     byte "{\"name\":", 0
q_j_sc_k_abi:  byte ",\"kind\":\"abi_role\",\"reg\":", 0
q_j_sc_k_sym:  byte ",\"kind\":\"symbol\"}", 0
q_j_sc_k_reg:  byte ",\"kind\":\"region\"}", 0
q_j_sc_k_mod:  byte ",\"kind\":\"module\"}", 0
q_j_sc_k_cst:  byte ",\"kind\":\"const\",\"value\":", 0
q_t_reg_tag:   byte " [region]\n", 0
q_t_mod_tag:   byte " [module]\n", 0

q_err_usage:       byte "usage: sapphire query <abi|ident|symbol|state|scope|cost> [args...] [--target <ABI,...>] [--json]\n", 0
q_err_ident_usage: byte "usage: sapphire query ident <name...> [--json]\n", 0
q_err_sym_usage:   byte "usage: sapphire query symbol <file.asm> <sym> [--target <ABI>] [--check-unemitted] [--std-pin] [--json]\n", 0
q_err_sym_nf:      byte "sapphire query symbol: symbol not found: ", 0
q_err_state_usage: byte "usage: sapphire query state <file.asm> <line> [--target <ABI>] [--check-unemitted] [--std-pin] [--json]\n", 0
q_err_state_nf:    byte "sapphire query state: no contracted routine covers that line (try --check-unemitted)\n", 0
q_err_scope_usage: byte "usage: sapphire query scope <file.asm> <line> [--prefix <tok.>] [--target <ABI>] [--pin-safe] [--json]\n", 0
align 4
