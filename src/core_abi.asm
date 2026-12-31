// Sapphire Assembler Core — Contracts, ABI Register Roles/Constants & PE32+ dll_import

// ============================================================================
// Parameter Records (>6-arg internal routines) & Pin Record Layout
// ============================================================================

// parse_contract_reg_list(args: ContractRegListArgs*) -> flags_seen
CRLA_ALLOW_FLAGS = 0
CRLA_TOKS        = 8
CRLA_NTOKS       = 16
CRLA_POS_PTR     = 24
CRLA_FILE        = 32
CRLA_LINE        = 40
CRLA_GP_PTR      = 48
CRLA_VEC_PTR     = 56
CRLA_SIZE        = 64

// parse_contract_decl(args: ContractDeclArgs*)
CDA_MOD          = 0
CDA_SCOPE        = 8
CDA_TOKS         = 16
CDA_NTOKS        = 24
CDA_POS_PTR      = 32
CDA_FILE         = 40
CDA_LINE         = 48
CDA_SIZE         = 56

// parse_dll_import(args: DllImportArgs*)
DIA_MOD          = 0
DIA_SCOPE        = 8
DIA_BITS         = 16
DIA_TOKS         = 24
DIA_NTOKS        = 32
DIA_POS_PTR      = 40
DIA_FILE         = 48
DIA_KW_LINE      = 56
DIA_SIZE         = 64

PIN_NAME = 0
PIN_REGS = 8        // indexed by (abi - 1) * 8, -1 if unmapped
PIN_LINE = PIN_REGS + 8 * sapphire.ABI_COUNT
PIN_SIZE = PIN_LINE + 8
MAX_PINS = 32

// ============================================================================
// Contracts (self-contained routines; full 17/17 proven in wp9_abi_portable.asm)
// ============================================================================

contract abi_lookup_const
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract ct_ht_insert
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract ct_ht_lookup
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract gpu_lookup_const
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract abi_resolve_role
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

contract abi_resolve_role_for
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 96
	stack_net 0
end

contract abi_canon_name
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 32
	stack_net 0
end

contract abi_phys_reg_name
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_max 32
	stack_net 0
end

contract pin_buf_app
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract pin_find
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
	stack_max 64
	stack_net 0
end

contract pin_find_by_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract pin_active_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract err_pin_unmapped
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract err_pin_unmapped_for
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract err_pin_reserved
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract err_pin_reserved_for
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

contract err_pin_alias_conflict
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract parse_contract_reg_list
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract parse_contract_decl
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _capture_prove_clause
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract parse_dll_import
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 2048
	stack_net 0
end

contract parse_pin_decl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract parse_contract_reg_num
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract inject_cli_pins
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Machine-Checkable Contract Declaration Parser (0-byte advisory directive)
// ============================================================================

align 4
// parse_contract_reg_num(arg0=name) -> (ret0=ok(1/0), arg1=reg_num, arg2=is_vec(1/0))
parse_contract_reg_num:
	do
		let name @ abi.arg0
		let ok @ abi.ret0
		let rnum_in @ abi.ret1
		let out_num @ abi.arg1
		let out_vec @ abi.arg2
		let arch @ abi.t0
		let rcls @ abi.t1
		assert_distinct ok, out_num
		assert_distinct ok, out_vec
		assert_distinct out_num, out_vec

		frame save abi.lr, align 16
			arch = mem64[state + sapphire.ST_ARCH]
			if arch == sapphire.ARCH_AARCH64 then
				invoke a64_enc.parse_reg
				rcls = ok
				out_num := rnum_in
				if rcls == a64_enc.RCLS_X then
					if out_num <s 31 then
						ok = 1
						out_vec = 0
						goto .pcr_ret
					end
					goto .pcr_fail
				end
				if rcls == a64_enc.RCLS_W then
					if out_num <s 31 then
						ok = 1
						out_vec = 0
						goto .pcr_ret
					end
					goto .pcr_fail
				end
				if rcls >=s a64_enc.RCLS_B then
					if rcls <=s a64_enc.RCLS_V then
						if out_num <s 32 then
							ok = 1
							out_vec = 1
							goto .pcr_ret
						end
					end
				end
				goto .pcr_fail
			end

			invoke x86_enc.parse_reg
			rcls = ok
			out_num := rnum_in
			name = mem64[state + sapphire.ST_ABI]
			invoke sapphire.abi_profile
			arch = mem64[ok + sapphire.AP_WORD]
			if arch == 4 then
				if out_num >=u 8 then
					goto .pcr_fail
				end
				if rcls == x86_enc.XR_GP64 then
					goto .pcr_fail
				end
				if rcls == x86_enc.XR_GP8 then
					if out_num >=u 4 then
						goto .pcr_fail
					end
				end
			end
			if rcls == x86_enc.XR_GP8 then
				goto .pcr_x_gp
			end
			if rcls == x86_enc.XR_GP16 then
				goto .pcr_x_gp
			end
			if rcls == x86_enc.XR_GP32 then
				goto .pcr_x_gp
			end
			if rcls == x86_enc.XR_GP64 then
				goto .pcr_x_gp
			end
			if rcls == x86_enc.XR_XMM then
				if out_num >=s 16 then
					goto .pcr_fail
				end
				ok = 1
				out_vec = 1
				goto .pcr_ret
			end
			if rcls ~= x86_enc.XR_YMM then
				goto .pcr_fail
			end
			if out_num >=s 16 then
				goto .pcr_fail
			end
			ok = 1
			out_vec = 2
			goto .pcr_ret
			.pcr_x_gp:
			if out_num >=s 16 then
				goto .pcr_fail
			end
			ok = 1
			out_vec = 0
			goto .pcr_ret
			.pcr_fail:
			ok = 0
			out_num = 0
			out_vec = 0
			.pcr_ret:
		end
		ret
	end

align 4
// parse_contract_reg_list(arg0=ContractRegListArgs*) -> ret0=flags_seen(0/1)
parse_contract_reg_list:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let args @ abi.s0
		let toks @ abi.s1
		let pos_ptr @ abi.s2
		let flags_seen @ abi.s3
		let tok_txt @ abi.s4
		assert_distinct r0, a1
		assert_distinct r0, a2
		assert_distinct r0, a3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r0_num: u64, v0_flg: u64), align 16
			args = a0
			toks = mem64[args + CRLA_TOKS]
			pos_ptr = mem64[args + CRLA_POS_PTR]
			flags_seen = 0

			// Check initial token / 'none'
			t0 = mem64[pos_ptr]
			t1 = mem64[args + CRLA_NTOKS]
			if t0 >=s t1 then
				goto .pcrl_err
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcrl_err
			end
			tok_txt = mem64[r0 + sapphire.TK_TEXT]
			a0 = tok_txt
			addr.near @a1, pc_none
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[pos_ptr]
				t0 += 1
				mem64[pos_ptr] = t0
				goto .pcrl_ret
			end

			.pcrl_loop:
			t0 = mem64[pos_ptr]
			t1 = mem64[args + CRLA_NTOKS]
			if t0 >=s t1 then
				goto .pcrl_err
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcrl_err
			end
			tok_txt = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			t0 = mem64[args + CRLA_ALLOW_FLAGS]
			if t0 ~= 0 then
				a0 = tok_txt
				addr.near @a1, pc_flags
				invoke sys.strcaseeq
				if r0 ~= 0 then
					flags_seen = 1
					goto .pcrl_comma
				end
			end

			// Check abi.<role>
			a0 = tok_txt
			addr.near @a1, pc_abi_ns
			invoke sys.streq
			if r0 == 0 then
				goto .pcrl_phys
			end
			t0 = mem64[pos_ptr]
			t1 = t0
			t1 += 1
			a4 = mem64[args + CRLA_NTOKS]
			if t1 >=s a4 then
				goto .pcrl_phys
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_DOT then
				goto .pcrl_phys
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcrl_err
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[pos_ptr]
			t0 += 2
			mem64[pos_ptr] = t0
			invoke abi_resolve_role
			if r0 == 0 then
				goto .pcrl_err
			end
			if r0 == 4 then
				// abi.lr no-op on x86-64
				goto .pcrl_comma
			end
			if r0 == 3 then
				// mask: a1=gp_mask, a2=vec_mask, a3=flags_bit
				t0 = mem64[args + CRLA_GP_PTR]
				t1 = mem64[t0]
				t1 |= a1
				mem64[t0] = t1
				t0 = mem64[args + CRLA_VEC_PTR]
				t1 = mem64[t0]
				t1 |= a2
				mem64[t0] = t1
				if a3 ~= 0 then
					t0 = mem64[args + CRLA_ALLOW_FLAGS]
					if t0 ~= 0 then
						flags_seen = 1
					end
				end
				goto .pcrl_comma
			end
			// Single GP (r0==1) or Vec (r0==2) register in a1
			a3 = a1
			if_arch aarch64
				mov @t0, 1
				lsl @t0, @t0, @a3
			elseif_arch x86
				mov @t0, 1
				shl @t0, cl
			end
			if r0 == 2 then
				a4 = mem64[args + CRLA_VEC_PTR]
			else
				a4 = mem64[args + CRLA_GP_PTR]
			end
			t1 = mem64[a4]
			t1 |= t0
			mem64[a4] = t1
			goto .pcrl_comma

			.pcrl_phys:
			// Check declared pin name first
			a0 = tok_txt
			invoke pin_find
			if r0 ~= 0 then
				a0 := r0
				invoke pin_active_reg
				if r0 <s 0 then
					a0 = mem64[args + CRLA_FILE]
					a1 = mem64[args + CRLA_LINE]
					a2 = tok_txt
					invoke err_pin_unmapped
					goto .pcrl_ret
				end
				a3 = r0
				if_arch aarch64
					mov @t0, 1
					lsl @t0, @t0, @a3
				elseif_arch x86
					mov @t0, 1
					shl @t0, cl
				end
				a4 = mem64[args + CRLA_GP_PTR]
				t1 = mem64[a4]
				t1 |= t0
				mem64[a4] = t1
				goto .pcrl_comma
			end

			// Physical register or register range (r0..r1)
			a0 = tok_txt
			invoke parse_contract_reg_num
			if r0 == 0 then
				goto .pcrl_err
			end
			mem64[stack + frame.r0_num] = a1
			mem64[stack + frame.v0_flg] = a2

			// Check optional range: TOK_DOT + TOK_DOT_IDENT
			t0 = mem64[pos_ptr]
			t1 = t0
			t1 += 1
			a4 = mem64[args + CRLA_NTOKS]
			if t1 >=s a4 then
				goto .pcrl_single
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_DOT then
				goto .pcrl_single
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_DOT_IDENT then
				goto .pcrl_single
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			a0 += 1
			invoke parse_contract_reg_num
			if r0 == 0 then
				goto .pcrl_err
			end
			t0 = mem64[stack + frame.r0_num]
			t1 = mem64[stack + frame.v0_flg]
			if a2 ~= t1 then
				goto .pcrl_err
			end
			if a1 <s t0 then
				goto .pcrl_err
			end
			a4 = mem64[pos_ptr]
			a4 += 2
			mem64[pos_ptr] = a4

			// Set bits r0..r1 (t0..a1)
			if t1 ~= 0 then
				a4 = mem64[args + CRLA_VEC_PTR]
			else
				a4 = mem64[args + CRLA_GP_PTR]
			end
			a5 = mem64[a4]
			a3 = t0
			while a3 <=s a1 do
				if_arch aarch64
					mov @t0, 1
					lsl @t0, @t0, @a3
				elseif_arch x86
					mov @t0, 1
					shl @t0, cl
				end
				if t1 == 2 then
					r0 = t0
					r0 <<= 32
					t0 |= r0
				end
				a5 |= t0
				a3 += 1
			end
			mem64[a4] = a5
			goto .pcrl_comma

			.pcrl_single:
			a3 = mem64[stack + frame.r0_num]
			t1 = mem64[stack + frame.v0_flg]
			if_arch aarch64
				mov @t0, 1
				lsl @t0, @t0, @a3
			elseif_arch x86
				mov @t0, 1
				shl @t0, cl
			end
			if t1 == 2 then
				r0 = t0
				r0 <<= 32
				t0 |= r0
			end
			if t1 ~= 0 then
				a4 = mem64[args + CRLA_VEC_PTR]
			else
				a4 = mem64[args + CRLA_GP_PTR]
			end
			t1 = mem64[a4]
			t1 |= t0
			mem64[a4] = t1

			.pcrl_comma:
			t0 = mem64[pos_ptr]
			t1 = mem64[args + CRLA_NTOKS]
			if t0 >=s t1 then
				goto .pcrl_ret
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_COMMA then
				goto .pcrl_ret
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0
			goto .pcrl_loop

			.pcrl_err:
			a0 = mem64[args + CRLA_FILE]
			a1 = mem64[args + CRLA_LINE]
			addr.near @a2, m_pc_reg
			invoke sys.diag_err
			.pcrl_ret:
			r0 = flags_seen
		end
		ret
	end

align 4
// parse_contract_decl(arg0=ContractDeclArgs*)
parse_contract_decl:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let t1 @ abi.t1
		let args @ abi.s0
		let toks @ abi.s1
		let pos_ptr @ abi.s2
		let cur_tok @ abi.s3
		let ct @ abi.s4
		assert_distinct r0, a2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(decl_line: u64, routine_name: u64, crla: u64[8]), align 16
			args = a0
			toks = mem64[args + CDA_TOKS]
			pos_ptr = mem64[args + CDA_POS_PTR]

			// Expect routine label name
			t0 = mem64[pos_ptr]
			t1 = mem64[args + CDA_NTOKS]
			if t0 >=s t1 then
				goto .pcd_bad_name
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcd_bad_name
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.routine_name] = t0
			t0 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.decl_line] = t0
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0
			a0 = toks
			a1 = mem64[args + CDA_NTOKS]
			a2 = pos_ptr
			a3 = mem64[args + CDA_FILE]
			invoke core.expect_eol

			// Allocate/grow ContractDecl slot in ST_CONTRACTS (no fixed cap)
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			a1 = mem64[state + sapphire.ST_CONTRACT_CAP]
			if t1 == 0 then
				a1 = 256
				mem64[state + sapphire.ST_CONTRACT_CAP] = a1
				a0 = sapphire.CT_SIZE
				a0 *= a1
				invoke sys.alloc
				t1 = r0
				mem64[state + sapphire.ST_CONTRACTS] = t1
				t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			else
				if a1 == 0 then
					a1 = 2048
					mem64[state + sapphire.ST_CONTRACT_CAP] = a1
				end
				if t0 >=s a1 then
					a1 <<= 1
					mem64[state + sapphire.ST_CONTRACT_CAP] = a1
					a0 = sapphire.CT_SIZE
					a0 *= a1
					invoke sys.alloc
					a1 = mem64[state + sapphire.ST_CONTRACTS]
					a2 = mem64[state + sapphire.ST_CONTRACT_LEN]
					a3 = sapphire.CT_SIZE
					a2 *= a3
					a3 = r0
					while a2 ~= 0 do
						t0 = mem64[a1]
						mem64[a3] = t0
						a1 += 8
						a3 += 8
						a2 -= 8
					end
					t1 = r0
					mem64[state + sapphire.ST_CONTRACTS] = t1
					t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
				end
			end
			a0 = sapphire.CT_SIZE
			ct = t0
			ct *= a0
			ct += t1
			t0 = mem64[args + CDA_MOD]
			mem64[ct + sapphire.CT_MOD] = t0
			t0 = mem64[stack + frame.routine_name]
			mem64[ct + sapphire.CT_NAME] = t0
			t0 = mem64[args + CDA_FILE]
			mem64[ct + sapphire.CT_FILE] = t0
			t0 = mem64[stack + frame.decl_line]
			mem64[ct + sapphire.CT_LINE] = t0
			t0 = 0
			mem64[ct + sapphire.CT_STACK_ARGS] = t0

			.pcd_lp:
			t0 = mem64[pos_ptr]
			t1 = mem64[args + CDA_NTOKS]
			if t0 >=s t1 then
				goto .pcd_eof
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			cur_tok = r0
			t1 = mem64[cur_tok + sapphire.TK_KIND]
			if t1 == 0 then
				goto .pcd_eof
			end
			if t1 == sapphire.TOK_NEWLINE then
				t0 = mem64[pos_ptr]
				t0 += 1
				mem64[pos_ptr] = t0
				goto .pcd_lp
			end
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcd_bad_clause
			end

			// Check 'end'
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_end
			invoke sys.streq
			if r0 ~= 0 then
				t0 = mem64[pos_ptr]
				t0 += 1
				mem64[pos_ptr] = t0
				a0 = toks
				a1 = mem64[args + CDA_NTOKS]
				a2 = pos_ptr
				a3 = mem64[args + CDA_FILE]
				invoke core.expect_eol
				t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
				a0 = t0
				t0 += 1
				mem64[state + sapphire.ST_CONTRACT_LEN] = t0
				invoke ct_ht_insert
				goto .pcd_ret
			end

			// Advance past clause keyword
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_inputs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 0
				mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
				mem64[stack + frame.crla + CRLA_TOKS] = toks
				t0 = mem64[args + CDA_NTOKS]
				mem64[stack + frame.crla + CRLA_NTOKS] = t0
				mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
				t0 = mem64[args + CDA_FILE]
				mem64[stack + frame.crla + CRLA_FILE] = t0
				t0 = mem64[cur_tok + sapphire.TK_LINE]
				mem64[stack + frame.crla + CRLA_LINE] = t0
				t0 = ct
				t0 += sapphire.CT_IN_MASK
				mem64[stack + frame.crla + CRLA_GP_PTR] = t0
				t0 = ct
				t0 += sapphire.CT_IN_VEC
				mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
				addr_stack @a0, frame.crla
				invoke parse_contract_reg_list
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_outputs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 0
				mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
				mem64[stack + frame.crla + CRLA_TOKS] = toks
				t0 = mem64[args + CDA_NTOKS]
				mem64[stack + frame.crla + CRLA_NTOKS] = t0
				mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
				t0 = mem64[args + CDA_FILE]
				mem64[stack + frame.crla + CRLA_FILE] = t0
				t0 = mem64[cur_tok + sapphire.TK_LINE]
				mem64[stack + frame.crla + CRLA_LINE] = t0
				t0 = ct
				t0 += sapphire.CT_OUT_MASK
				mem64[stack + frame.crla + CRLA_GP_PTR] = t0
				t0 = ct
				t0 += sapphire.CT_OUT_VEC
				mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
				addr_stack @a0, frame.crla
				invoke parse_contract_reg_list
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_clobbers
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = 1
				mem64[stack + frame.crla + CRLA_ALLOW_FLAGS] = t0
				mem64[stack + frame.crla + CRLA_TOKS] = toks
				t0 = mem64[args + CDA_NTOKS]
				mem64[stack + frame.crla + CRLA_NTOKS] = t0
				mem64[stack + frame.crla + CRLA_POS_PTR] = pos_ptr
				t0 = mem64[args + CDA_FILE]
				mem64[stack + frame.crla + CRLA_FILE] = t0
				t0 = mem64[cur_tok + sapphire.TK_LINE]
				mem64[stack + frame.crla + CRLA_LINE] = t0
				t0 = ct
				t0 += sapphire.CT_CLOB_MASK
				mem64[stack + frame.crla + CRLA_GP_PTR] = t0
				t0 = ct
				t0 += sapphire.CT_CLOB_VEC
				mem64[stack + frame.crla + CRLA_VEC_PTR] = t0
				addr_stack @a0, frame.crla
				invoke parse_contract_reg_list
				if r0 ~= 0 then
					t0 = mem64[ct + sapphire.CT_FLAGS]
					t0 |= sapphire.CT_FLG_CLOB_FLAGS
					mem64[ct + sapphire.CT_FLAGS] = t0
				end
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_stack_args
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t0 &= sapphire.CT_FLG_HAS_ARGS
				if t0 ~= 0 then
					goto .pcd_args_bad
				end
				a0 = mem64[state + sapphire.ST_ABI]
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_WORD]
				if t0 ~= 4 then
					goto .pcd_args_bad
				end
				a0 = toks
				a1 = mem64[args + CDA_NTOKS]
				a2 = pos_ptr
				a3 = mem64[args + CDA_FILE]
				invoke expr.parse
				if r0 == 0 then
					goto .pcd_eol
				end
				a0 := r0
				a1 = mem64[args + CDA_MOD]
				a2 = mem64[args + CDA_SCOPE]
				invoke core.eval_layout_int
				if a2 == 0 then
					goto .pcd_eol
				end
				t0 = r0
				t0 >>= 32
				if t0 == 0 then
					t0 = r0
					t0 &= 3
					if t0 == 0 then
						mem64[ct + sapphire.CT_STACK_ARGS] = r0
						t0 = mem64[ct + sapphire.CT_FLAGS]
						t0 |= sapphire.CT_FLG_HAS_ARGS
						mem64[ct + sapphire.CT_FLAGS] = t0
						goto .pcd_eol
					end
				end
				.pcd_args_bad:
				a0 = mem64[args + CDA_FILE]
				a1 = mem64[cur_tok + sapphire.TK_LINE]
				addr.near @a2, .m_pc_args
				invoke sys.diag_err
				goto .pcd_skip
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_stack_max
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = toks
				a1 = mem64[args + CDA_NTOKS]
				a2 = pos_ptr
				a3 = mem64[args + CDA_FILE]
				invoke expr.parse
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[args + CDA_MOD]
					a2 = mem64[args + CDA_SCOPE]
					invoke core.eval_layout_int
					if a2 ~= 0 then
						mem64[ct + sapphire.CT_STACK_MAX] = r0
						t0 = mem64[ct + sapphire.CT_FLAGS]
						t0 |= sapphire.CT_FLG_HAS_SMAX
						mem64[ct + sapphire.CT_FLAGS] = t0
					end
				end
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_stack_net
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = toks
				a1 = mem64[args + CDA_NTOKS]
				a2 = pos_ptr
				a3 = mem64[args + CDA_FILE]
				invoke expr.parse
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[args + CDA_MOD]
					a2 = mem64[args + CDA_SCOPE]
					invoke core.eval_layout_int
					if a2 ~= 0 then
						mem64[ct + sapphire.CT_STACK_NET] = r0
						t0 = mem64[ct + sapphire.CT_FLAGS]
						t0 |= sapphire.CT_FLG_HAS_SNET
						mem64[ct + sapphire.CT_FLAGS] = t0
					end
				end
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_noreturn
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t0 |= sapphire.CT_FLG_NORETURN
				mem64[ct + sapphire.CT_FLAGS] = t0
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_callback
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t1 = t0
				t1 &= sapphire.CT_FLG_RAW_ENTRY
				if t1 ~= 0 then
					goto .pcd_bad_clause
				end
				t1 = t0
				t1 &= sapphire.CT_FLG_INTERNAL
				if t1 ~= 0 then
					goto .pcd_int_cb
				end
				t0 |= sapphire.CT_FLG_CALLBACK
				mem64[ct + sapphire.CT_FLAGS] = t0
				goto .pcd_eol
			end

			// Internal calling convention (i386): skip C-boundary preservation and
			// cleanup checks for private helpers. Exported symbols never relax.
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_internal
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t1 = t0
				t1 &= sapphire.CT_FLG_CALLBACK
				if t1 ~= 0 then
					goto .pcd_int_cb
				end
				a0 = mem64[state + sapphire.ST_ABI]
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_WORD]
				if t0 ~= 4 then
					a0 = mem64[args + CDA_FILE]
					a1 = mem64[cur_tok + sapphire.TK_LINE]
					addr.near @a2, .m_pc_internal
					invoke sys.diag_err
					goto .pcd_skip
				end
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t0 |= sapphire.CT_FLG_INTERNAL
				mem64[ct + sapphire.CT_FLAGS] = t0
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_naked
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mem64[cur_tok + sapphire.TK_TEXT]
				addr.near @a1, .pc_raw_entry
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t1 = t0
				t1 &= sapphire.CT_FLG_CALLBACK
				if t1 ~= 0 then
					goto .pcd_bad_clause
				end
				t0 |= sapphire.CT_FLG_RAW_ENTRY
				mem64[ct + sapphire.CT_FLAGS] = t0
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_calls
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.CT_FLG_CALLS_NONE
				goto .pcd_effect
			end
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_allocations
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.CT_FLG_ALLOCS_NONE
				goto .pcd_effect
			end
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_syscalls
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = sapphire.CT_FLG_SYSCALLS_NONE
				goto .pcd_effect
			end
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_trusted
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[ct + sapphire.CT_FLAGS]
				t0 |= sapphire.CT_FLG_TRUSTED
				mem64[ct + sapphire.CT_FLAGS] = t0
				goto .pcd_eol
			end
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_spills
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = toks
				a1 = mem64[args + CDA_NTOKS]
				a2 = pos_ptr
				a3 = mem64[args + CDA_FILE]
				invoke expr.parse
				if r0 ~= 0 then
					a0 := r0
					a1 = mem64[args + CDA_MOD]
					a2 = mem64[args + CDA_SCOPE]
					invoke core.eval_layout_int
					if a2 ~= 0 then
						if r0 <s 0 then
							a0 = mem64[args + CDA_FILE]
							a1 = mem64[cur_tok + sapphire.TK_LINE]
							addr.near @a2, .m_pc_spills
							invoke sys.diag_err
						else
							mem64[ct + sapphire.CT_SPILLS_MAX] = r0
							t0 = mem64[ct + sapphire.CT_FLAGS]
							t0 |= sapphire.CT_FLG_HAS_SPILLS
							mem64[ct + sapphire.CT_FLAGS] = t0
						end
					end
				end
				goto .pcd_eol
			end

			// Formal verification clauses: requires, ensures, reads, writes, disjoint
			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_requires
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = args
				a1 = sapphire.PC_REQUIRES
				a2 = mem64[cur_tok + sapphire.TK_LINE]
				invoke _capture_prove_clause
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_ensures
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = args
				a1 = sapphire.PC_ENSURES
				a2 = mem64[cur_tok + sapphire.TK_LINE]
				invoke _capture_prove_clause
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_reads
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = args
				a1 = sapphire.PC_READS
				a2 = mem64[cur_tok + sapphire.TK_LINE]
				invoke _capture_prove_clause
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_writes
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = args
				a1 = sapphire.PC_WRITES
				a2 = mem64[cur_tok + sapphire.TK_LINE]
				invoke _capture_prove_clause
				goto .pcd_eol
			end

			a0 = mem64[cur_tok + sapphire.TK_TEXT]
			addr.near @a1, .pc_disjoint
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = args
				a1 = sapphire.PC_DISJOINT
				a2 = mem64[cur_tok + sapphire.TK_LINE]
				invoke _capture_prove_clause
				goto .pcd_eol
			end

			.pcd_effect:
			mem64[stack + frame.crla] = t0
			t1 = mem64[pos_ptr]
			a0 = mem64[args + CDA_NTOKS]
			if t1 >=s a0 then
				goto .pcd_effect_bad
			end
			a0 = toks
			a1 = t1
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pcd_effect_bad
			end
			a0 = mem64[r0 + sapphire.TK_TEXT]
			addr.near @a1, pc_none
			invoke sys.strcaseeq
			if r0 == 0 then
				goto .pcd_effect_bad
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0
			t0 = mem64[ct + sapphire.CT_FLAGS]
			t1 = mem64[stack + frame.crla]
			t0 |= t1
			mem64[ct + sapphire.CT_FLAGS] = t0
			goto .pcd_eol
			.pcd_effect_bad:
			a0 = mem64[args + CDA_FILE]
			a1 = mem64[cur_tok + sapphire.TK_LINE]
			addr.near @a2, .m_pc_effect
			invoke sys.diag_err
			goto .pcd_skip

			.pcd_int_cb:
			a0 = mem64[args + CDA_FILE]
			a1 = mem64[cur_tok + sapphire.TK_LINE]
			addr.near @a2, .m_pc_int_cb
			invoke sys.diag_err
			goto .pcd_skip

			.pcd_bad_clause:
			a0 = mem64[args + CDA_FILE]
			a1 = mem64[cur_tok + sapphire.TK_LINE]
			addr.near @a2, .m_pc_clause
			invoke sys.diag_err
			.pcd_skip:
			a0 = toks
			a1 = mem64[args + CDA_NTOKS]
			a2 = pos_ptr
			invoke core.skip_eol
			goto .pcd_lp

			.pcd_eol:
			a0 = toks
			a1 = mem64[args + CDA_NTOKS]
			a2 = pos_ptr
			a3 = mem64[args + CDA_FILE]
			invoke core.expect_eol
			goto .pcd_lp

			.pcd_bad_name:
			a0 = mem64[args + CDA_FILE]
			a1 = mem64[args + CDA_LINE]
			addr.near @a2, .m_pc_name
			invoke sys.diag_err
			a0 = toks
			a1 = mem64[args + CDA_NTOKS]
			a2 = pos_ptr
			invoke core.skip_eol
			goto .pcd_ret

			.pcd_eof:
			a0 = mem64[args + CDA_FILE]
			a1 = mem64[args + CDA_LINE]
			addr.near @a2, .m_pc_eof
			invoke sys.diag_err

			.pcd_ret:
		end
		ret
	end

.pc_end:       byte "end", 0
.pc_inputs:    byte "inputs", 0
.pc_outputs:   byte "outputs", 0
.pc_clobbers:  byte "clobbers", 0
.pc_stack_max: byte "stack_max", 0
.pc_stack_net: byte "stack_net", 0
.pc_stack_args: byte "stack_args", 0
.pc_calls: byte "calls", 0
.pc_allocations: byte "allocations", 0
.pc_syscalls: byte "syscalls", 0
.pc_spills: byte "spills", 0
.pc_trusted: byte "trusted", 0
.m_pc_effect: byte "effect clause expects 'none'", 0
.m_pc_spills: byte "spills budget must be non-negative", 0
.m_pc_args: byte "stack_args requires an i386 ABI and one nonnegative, word-aligned byte count", 0
.pc_noreturn:  byte "noreturn", 0
.pc_callback:  byte "callback", 0
.pc_internal:  byte "internal", 0
.pc_naked:     byte "naked", 0
.pc_raw_entry: byte "raw_entry", 0
.pc_requires:  byte "requires", 0
.pc_ensures:   byte "ensures", 0
.pc_reads:     byte "reads", 0
.pc_writes:    byte "writes", 0
.pc_disjoint:  byte "disjoint", 0
.m_pc_name:    byte "expected routine label name after 'contract'", 0
.m_pc_clause:  byte "unknown clause in 'contract' block", 0
.m_pc_internal: byte "internal contract marker requires an i386 ABI", 0
.m_pc_int_cb:  byte "internal and callback clauses are mutually exclusive", 0
.m_pc_eof:     byte "unterminated 'contract' block before EOF", 0
m_pc_empty:    byte "formal verification clause in 'contract' cannot be empty", 0
m_pc_intovf:   byte "integer literal in formal verification clause exceeds 64 bits", 0
pc_none:       byte "none", 0
pc_flags:      byte "flags", 0
pc_abi_ns:     byte "abi", 0
m_pc_reg:      byte "invalid register or register range in contract clause", 0

align 4
// _capture_prove_clause(arg0=ContractDeclArgs*, arg1=pc_kind, arg2=line)
// Serializes tokens until EOL into an arena C string and records a ProveClause.
_capture_prove_clause:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let args @ abi.s0, bptr @ abi.s1, blen @ abi.s2, bcap @ abi.s3, prev_k @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkind: u64, pline: u64, tokp: u64, sptr: u64, slen: u64, hbuf: u8[24]), align 16
			args = a0
			mem64[stack + frame.pkind] = a1
			mem64[stack + frame.pline] = a2

			bcap = 128
			a0 = bcap
			invoke sys.alloc
			bptr = r0
			blen = 0
			prev_k = 0

			.cpc_loop:
			a2 = mem64[args + CDA_POS_PTR]
			t0 = mem64[a2]
			t1 = mem64[args + CDA_NTOKS]
			if t0 >=s t1 then
				goto .cpc_done
			end
			a0 = mem64[args + CDA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.tokp] = r0
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 == sapphire.TOK_EOF then
				goto .cpc_done
			end
			if t1 == sapphire.TOK_NEWLINE then
				goto .cpc_done
			end
			// Advance pos
			a2 = mem64[args + CDA_POS_PTR]
			t0 = mem64[a2]
			t0 += 1
			mem64[a2] = t0

			// Determine piece string (sptr, slen) and whether a leading space is needed
			if t1 == sapphire.TOK_IDENT then
				a0 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.sptr] = a0
				invoke sys.strlen
				mem64[stack + frame.slen] = r0
				// Leading space if prev was IDENT/INT, or if prev was cmp/shift and ident != "u"/"s"
				a3 = 0
				if prev_k == 1 then
					a3 = 1
				elseif prev_k == 2 then
					a1 = mem64[stack + frame.sptr]
					t0:32 = mem8[a1]
					a2 = mem64[stack + frame.slen]
					if a2 ~= 1 then
						a3 = 1
					elseif t0:32 ~= 'u' then
						if t0:32 ~= 's' then
							a3 = 1
						end
					end
				end
				prev_k = 1
				goto .cpc_append
			end
			if t1 == sapphire.TOK_DOT_IDENT then
				a0 = mem64[r0 + sapphire.TK_TEXT]
				mem64[stack + frame.sptr] = a0
				invoke sys.strlen
				mem64[stack + frame.slen] = r0
				a3 = 0
				if prev_k == 1 then
					a3 = 1
				end
				prev_k = 1
				goto .cpc_append
			end
			if t1 == sapphire.TOK_INT then
				// Reject 128-bit integer literals (TK_HI != 0) that would silently wrap mod 2^64!
				t0 = mem64[r0 + sapphire.TK_HI]
				if t0 ~= 0 then
					a0 = mem64[args + CDA_FILE]
					a1 = mem64[stack + frame.pline]
					addr.near @a2, m_pc_intovf
					invoke sys.diag_err
					goto .cpc_ret
				end
				// Format TK_LO as 0x<16 hex digits> in stack hbuf
				a1 = mem64[r0 + sapphire.TK_LO]
				addr_stack @a0, frame.hbuf
				mem64[stack + frame.sptr] = a0
				t0 = '0'
				mem8[a0] = t0
				t0 = 'x'
				mem8[a0 + 1] = t0
				t0 = 0
				mem8[a0 + 18] = t0
				a0 += 2
				addr.near @a2, .cpc_hex
				t1 = 16
				while t1 ~= 0 do
					t1 -= 1
					a3 = a1
					a3 &= 15
					a1 >>= 4
					t0:32 = mem8[a2 + a3]
					mem8[a0 + t1] = t0
				end
				t0 = 18
				mem64[stack + frame.slen] = t0
				a3 = 0
				if prev_k == 1 then
					a3 = 1
				end
				prev_k = 1
				goto .cpc_append
			end

			// Punctuation / operator token
			a3 = 0
			prev_k = 0
			match t1
				when sapphire.TOK_PLUS then
					addr.near @a0, .ct_plus
				when sapphire.TOK_MINUS then
					addr.near @a0, .ct_minus
				when sapphire.TOK_STAR then
					addr.near @a0, .ct_star
				when sapphire.TOK_TILDE then
					addr.near @a0, .ct_tilde
				when sapphire.TOK_AMP then
					addr.near @a0, .ct_amp
				when sapphire.TOK_CARET then
					addr.near @a0, .ct_caret
				when sapphire.TOK_PIPE then
					addr.near @a0, .ct_pipe
				when sapphire.TOK_SHL then
					addr.near @a0, .ct_shl
				when sapphire.TOK_SHR then
					addr.near @a0, .ct_shr
					prev_k = 2
				when sapphire.TOK_EQ then
					addr.near @a0, .ct_eq
				when sapphire.TOK_DOT then
					addr.near @a0, .ct_dot
				when sapphire.TOK_COLON then
					addr.near @a0, .ct_colon
				when sapphire.TOK_COMMA then
					addr.near @a0, .ct_comma
				when sapphire.TOK_LPAREN then
					addr.near @a0, .ct_lparen
				when sapphire.TOK_RPAREN then
					addr.near @a0, .ct_rparen
				when sapphire.TOK_LBRACKET then
					addr.near @a0, .ct_lbrack
				when sapphire.TOK_RBRACKET then
					addr.near @a0, .ct_rbrack
				when sapphire.TOK_BANG then
					addr.near @a0, .ct_bang
				when sapphire.TOK_EQEQ then
					addr.near @a0, .ct_eqeq
				when sapphire.TOK_NEQ then
					addr.near @a0, .ct_neq
				when sapphire.TOK_LT then
					addr.near @a0, .ct_lt
					prev_k = 2
				when sapphire.TOK_LE then
					addr.near @a0, .ct_le
					prev_k = 2
				when sapphire.TOK_GT then
					addr.near @a0, .ct_gt
					prev_k = 2
				when sapphire.TOK_GE then
					addr.near @a0, .ct_ge
					prev_k = 2
				else
					addr.near @a0, .ct_space
			end
			mem64[stack + frame.sptr] = a0
			invoke sys.strlen
			mem64[stack + frame.slen] = r0

			.cpc_append:
			// Need blen + a3 + slen + 1 <= bcap
			t0 = blen
			t0 += a3
			t1 = mem64[stack + frame.slen]
			t0 += t1
			t0 += 1
			if t0 >u bcap then
				while bcap <u t0 do
					bcap <<= 1
				end
				a0 = bcap
				mem64[stack + frame.tokp] = a3
				invoke sys.alloc
				a1 = r0
				t1 = 0
				while t1 <u blen do
					t0:32 = mem8[bptr + t1]
					mem8[a1 + t1] = t0
					t1 += 1
				end
				bptr = a1
				a3 = mem64[stack + frame.tokp]
			end
			if a3 ~= 0 then
				t0 = ' '
				mem8[bptr + blen] = t0
				blen += 1
			end
			a0 = mem64[stack + frame.sptr]
			a1 = mem64[stack + frame.slen]
			t1 = 0
			while t1 <u a1 do
				t0:32 = mem8[a0 + t1]
				mem8[bptr + blen] = t0
				blen += 1
				t1 += 1
			end
			goto .cpc_loop

			.cpc_done:
			t0 = 0
			mem8[bptr + blen] = t0
			if blen == 0 then
				a0 = mem64[args + CDA_FILE]
				a1 = mem64[stack + frame.pline]
				addr.near @a2, m_pc_empty
				invoke sys.diag_err
				goto .cpc_ret
			end

			// Tail-State guard for compact difftest stubs
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .cpc_ret
			end

			// Grow ST_PROVE_CLAUSES dynamically (no fixed cap)
			a1 = mem64[state + sapphire.ST_PROVE_CLAUSES]
			t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			a2 = mem64[state + sapphire.ST_PROVE_CLAUSE_CAP]
			if a1 == 0 then
				a2 = 64
				mem64[state + sapphire.ST_PROVE_CLAUSE_CAP] = a2
				a0 = sapphire.PCL_SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[state + sapphire.ST_PROVE_CLAUSES] = a1
				t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[state + sapphire.ST_PROVE_CLAUSE_CAP] = a2
				a0 = sapphire.PCL_SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_PROVE_CLAUSES]
				a2 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
				a3 = sapphire.PCL_SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[state + sapphire.ST_PROVE_CLAUSES] = a1
				t0 = mem64[state + sapphire.ST_PROVE_CLAUSE_LEN]
			end
			a0 = sapphire.PCL_SIZE
			a0 *= t0
			a0 += a1
			t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
			mem64[a0 + sapphire.PCL_CT_IDX] = t1
			t1 = mem64[stack + frame.pkind]
			mem64[a0 + sapphire.PCL_KIND] = t1
			t1 = mem64[args + CDA_FILE]
			mem64[a0 + sapphire.PCL_FILE] = t1
			t1 = mem64[stack + frame.pline]
			mem64[a0 + sapphire.PCL_LINE] = t1
			mem64[a0 + sapphire.PCL_TEXT] = bptr
			t1 = mem64[args + CDA_MOD]
			mem64[a0 + sapphire.PCL_MOD] = t1
			t0 += 1
			mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0

			.cpc_ret:
		end
		ret
	end

.cpc_hex:  byte "0123456789abcdef", 0
.ct_plus:  byte "+", 0
.ct_minus: byte "-", 0
.ct_star:  byte "*", 0
.ct_tilde: byte "~", 0
.ct_amp:   byte "&", 0
.ct_caret: byte "^", 0
.ct_pipe:  byte "|", 0
.ct_shl:   byte "<<", 0
.ct_shr:   byte ">>", 0
.ct_eq:    byte "=", 0
.ct_dot:   byte ".", 0
.ct_colon: byte ":", 0
.ct_comma: byte ",", 0
.ct_lparen: byte "(", 0
.ct_rparen: byte ")", 0
.ct_lbrack: byte "[", 0
.ct_rbrack: byte "]", 0
.ct_bang:  byte "!", 0
.ct_eqeq:  byte "==", 0
.ct_neq:   byte "~=", 0
.ct_lt:    byte "<", 0
.ct_le:    byte "<=", 0
.ct_gt:    byte ">", 0
.ct_ge:    byte ">=", 0
.ct_space: byte " ", 0

align 4
// abi_lookup_const(arg0=member_name) -> (ret0=val, ret1=found(1/0))
// Purely assembly-time ABI profile constants (0 bytes emitted).
abi_lookup_const:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let r0 @ abi.ret0
		let r1 @ abi.ret1
		let member @ abi.s0
		let cur_abi @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			member = a0
			cur_abi = mem64[state + sapphire.ST_ABI]
			if cur_abi == 0 then
				r0 = 0
				r1 = 0
				goto .alc_ret
			end

			a0 = cur_abi
			invoke sapphire.abi_profile
			cur_abi = r0
			a0 = member
			addr.near @a1, .ac_sret_pop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_SRET_POP]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_shadow
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_SHADOW]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_salign
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_STACK_ALIGN]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_ptrsz
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_WORD]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_longsz
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_LONG]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_intargs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_INT_ARGS]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_fpargs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_FP_ARGS]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_redzone
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_RED_ZONE]
				r1 = 1
				goto .alc_ret
			end
			a0 = member
			addr.near @a1, .ac_iswin
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_OBJECT]
				if r0 == sapphire.OBJ_COFF then
					goto .alc_true
				end
				goto .alc_false
			end
			a0 = member
			addr.near @a1, .ac_islp64
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = mem64[cur_abi + sapphire.AP_LONG]
				if r0 == 8 then
					goto .alc_true
				end
				goto .alc_false
			end
			a0 = member
			addr.near @a1, .ac_isilp32
			invoke sys.strcaseeq
			if r0 == 0 then
				r1 = 0
				goto .alc_ret
			end
			r0 = mem64[cur_abi + sapphire.AP_WORD]
			if r0 == 4 then
				.alc_true:
				r0 = 1
				r1 = 1
				goto .alc_ret
			end
			.alc_false:
			r0 = 0
			r1 = 1
			.alc_ret:
		end
		ret
	end
.ac_sret_pop: byte "SRET_POP", 0
.ac_shadow:  byte "SHADOW_SIZE", 0
.ac_salign:  byte "STACK_ALIGN", 0
.ac_ptrsz:   byte "PTR_SIZE", 0
.ac_longsz:  byte "LONG_SIZE", 0
.ac_intargs: byte "INT_ARGS", 0
.ac_fpargs:  byte "FP_ARGS", 0
.ac_redzone: byte "RED_ZONE", 0
.ac_iswin:   byte "IS_WINDOWS", 0
.ac_isilp32: byte "IS_ILP32", 0
.ac_islp64:  byte "IS_LP64", 0

align 4
// gpu_lookup_const(arg0=member_name) -> (ret0=val, ret1=found(1/0))
// Assembly-time GPU target constants (0 bytes emitted).
gpu_lookup_const:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let r0 @ abi.ret0
		let r1 @ abi.ret1
		let t0 @ abi.t0
		let t1 @ abi.t1
		let base @ abi.arg4
		let idx @ abi.arg5
		let member @ abi.s0
		let cur_gpu @ abi.s1
		let tbl @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			member = a0
			cur_gpu = mem64[state + sapphire.ST_GPU]
			if cur_gpu == 0 then
				goto .glc_no
			end
			addr.near @tbl, .glc_tbl
			.glc_lp:
			a1 = mem64[tbl]
			if a1 == 0 then
				goto .glc_no
			end
			addr.near @base, .glc_tbl
			a1 += base
			a0 = member
			invoke sys.strcaseeq
			if r0 ~= 0 then
				goto .glc_hit
			end
			tbl += 16
			goto .glc_lp
			.glc_hit:
			t0 = mem64[tbl + 8]         // kind 0..10
			if t0 == 10 then
				r0 = cur_gpu
				r1 = 1
				goto .glc_ret
			end
			if t0 == 5 then
				r0 = 1024
				r1 = 1
				goto .glc_ret
			end
			if t0 == 7 then
				if cur_gpu == sapphire.GPU_AMD_RDNA2 then
					r0 = 1
				else
					if cur_gpu == sapphire.GPU_AMD_RDNA3 then
						r0 = 1
					else
						r0 = 0
					end
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 8 then
				if cur_gpu == sapphire.GPU_ADRENO_A7XX then
					r0 = 1
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 9 then
				if cur_gpu == sapphire.GPU_SPIRV10 then
					r0 = 1
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 11 then
				if cur_gpu == sapphire.GPU_APPLE_MSL then
					r0 = 1
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 12 then
				if cur_gpu >=s sapphire.GPU_NVIDIA_SM80 then
					if cur_gpu <=s sapphire.GPU_NVIDIA_SM50 then
						r0 = 1
					else
						r0 = 0
					end
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 13 then
				if cur_gpu == sapphire.GPU_INTEL_XE then
					r0 = 1
				elseif cur_gpu >=s sapphire.GPU_INTEL_GEN9 then
					if cur_gpu <=s sapphire.GPU_INTEL_XE2 then
						r0 = 1
					else
						r0 = 0
					end
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 14 then
				if cur_gpu == sapphire.GPU_DXIL then
					r0 = 1
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			if t0 == 15 then
				if cur_gpu >=s sapphire.GPU_CPU_SSE2 then
					if cur_gpu <=s sapphire.GPU_CPU_NEON then
						r0 = 1
					else
						r0 = 0
					end
				else
					r0 = 0
				end
				r1 = 1
				goto .glc_ret
			end
			// Per-GPU numeric tables indexed by (cur_gpu - 1) in 0..17 (18 targets * 4 = 72 bytes/row)
			idx = cur_gpu
			idx -= 1
			t1 = 72
			t0 *= t1
			addr.near @base, .glc_vals
			base += t0
			r0:32 = mem32[base + idx * 4]
			r1 = 1
			goto .glc_ret
			.glc_no:
			r0 = 0
			r1 = 0
			.glc_ret:
		end
		ret
	end
.gc_shal:   byte "SHADER_ALIGN", 0
.gc_tpal:   byte "TEX_PITCH_ALIGN", 0
.gc_dal:    byte "DEPTH_ALIGN", 0
.gc_bal:    byte "MIN_BUF_ALIGN", 0
.gc_wave:   byte "WAVE_SIZE", 0
.gc_wg:     byte "MAX_WG_SIZE", 0
.gc_tslot:  byte "TEX_SLOT_BYTES", 0
.gc_isamd:  byte "IS_AMD", 0
.gc_isadr:  byte "IS_ADRENO", 0
.gc_isspv:  byte "IS_SPIRV", 0
.gc_tid:    byte "TARGET_ID", 0
.gc_isapl:  byte "IS_APPLE", 0
.gc_isnv:   byte "IS_NVIDIA", 0
.gc_isint:  byte "IS_INTEL", 0
.gc_isdxil: byte "IS_DXIL", 0
.gc_iscpu:  byte "IS_CPU", 0
align 8
.glc_tbl:
	qword .gc_shal - .glc_tbl, 0, .gc_tpal - .glc_tbl, 1, .gc_dal - .glc_tbl, 2, .gc_bal - .glc_tbl, 3
	qword .gc_wave - .glc_tbl, 4, .gc_wg - .glc_tbl, 5, .gc_tslot - .glc_tbl, 6
	qword .gc_isamd - .glc_tbl, 7, .gc_isadr - .glc_tbl, 8, .gc_isspv - .glc_tbl, 9, .gc_tid - .glc_tbl, 10, .gc_isapl - .glc_tbl, 11, .gc_isnv - .glc_tbl, 12, .gc_isint - .glc_tbl, 13, .gc_isdxil - .glc_tbl, 14, .gc_iscpu - .glc_tbl, 15, 0, 0
	align 4
.glc_vals:
	// a7xx, rdna2, rdna3, spirv10, shader_ir, apple_msl, intel_xe, nvidia_sm80, nvidia_sm30, nvidia_sm35, nvidia_sm50, intel_gen9, intel_gen12, intel_xe2, dxil, cpu_x64_sse2, cpu_x64_avx2, cpu_a64_neon
	dword 128, 256, 256, 4, 4, 1, 64, 128, 128, 128, 128, 64, 64, 64, 4, 16, 32, 16                  // 0: SHADER_ALIGN
	dword 64, 256, 256, 4, 4, 16, 64, 32, 32, 32, 32, 64, 64, 64, 256, 16, 32, 16                    // 1: TEX_PITCH_ALIGN
	dword 4096, 65536, 65536, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 4096, 64, 64, 64 // 2: DEPTH_ALIGN
	dword 4, 256, 256, 16, 4, 16, 64, 256, 256, 256, 256, 64, 64, 64, 256, 16, 32, 16                // 3: MIN_BUF_ALIGN
	dword 64, 32, 32, 32, 32, 32, 8, 32, 32, 32, 32, 8, 8, 16, 32, 4, 8, 4                           // 4: WAVE_SIZE
	dword 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024, 1024 // 5: MAX_WG_SIZE
	dword 80, 48, 48, 0, 0, 0, 64, 64, 64, 64, 64, 64, 64, 64, 0, 48, 48, 48                         // 6: TEX_SLOT_BYTES

align 4
// abi_resolve_role_for(arg0=abi, arg1=role_name) -> (ret0=kind, arg1=val1, arg2=val2, arg3=flags_bit)
abi_resolve_role_for:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, s_saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_saved = mem64[state + sapphire.ST_ABI]
			mem64[state + sapphire.ST_ABI] = a0
			a0 = a1
			invoke abi_resolve_role
			mem64[state + sapphire.ST_ABI] = s_saved
		end
		ret
	end

align 4
// abi_resolve_role(arg0=role_name) -> (ret0=kind(0=err,1=gp,2=vec,3=mask,4=lr_noop), arg1=val1, arg2=val2, arg3=flags_bit)
abi_resolve_role:
	do
		let a0 @ abi.arg0
		let kind @ abi.ret0
		let val1 @ abi.arg1
		let val2 @ abi.arg2
		let flgs @ abi.arg3
		let chr @ abi.t0
		let idx @ abi.t1
		let tbl @ abi.arg4
		let role @ abi.s0
		let cur_abi @ abi.s1
		assert_distinct kind, val1
		assert_distinct kind, val2
		assert_distinct kind, flgs
		assert_distinct val1, val2
		assert_distinct val1, flgs
		assert_distinct val2, flgs

		frame save abi.lr, abi.s0, abi.s1, align 16
			role = a0
			cur_abi = mem64[state + sapphire.ST_ABI]
			if cur_abi == 0 then
				a0 = role
				addr.near @val1, .ar_upper_vec
				invoke sys.strcaseeq
				if kind ~= 0 then
					kind = 3
					val1 = 0
					val2 = 0
					chr = mem64[state + sapphire.ST_ARCH]
					if chr == sapphire.ARCH_X86 then
						movi @val2, 0x0000FFFF00000000
					end
					flgs = 0
					goto .arr_ret
				end
				goto .arr_err
			end

			a0 = cur_abi
			invoke sapphire.abi_profile
			cur_abi = kind
			a0 = role
			addr.near @val1, .ar_vol
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = mem64[cur_abi + sapphire.AP_VOLATILE_GP]
				val2 = mem64[cur_abi + sapphire.AP_VOLATILE_VEC]
				chr = mem64[cur_abi + sapphire.AP_ARCH]
				if chr == sapphire.ARCH_X86 then
					idx = mem64[cur_abi + sapphire.AP_WORD]
					if idx == 4 then
						movi @chr, 0x000000FF00000000
					else
						movi @chr, 0x0000FFFF00000000
					end
					val2 |= chr
				end
				flgs = 1
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_vol_gp
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = mem64[cur_abi + sapphire.AP_VOLATILE_GP]
				val2 = 0
				flgs = 1
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_upper_vec
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = 0
				val2 = 0
				chr = mem64[cur_abi + sapphire.AP_ARCH]
				if chr == sapphire.ARCH_X86 then
					idx = mem64[cur_abi + sapphire.AP_WORD]
					if idx == 4 then
						movi @val2, 0x000000FF00000000
					else
						movi @val2, 0x0000FFFF00000000
					end
				end
				flgs = 0
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_cs_gp
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = mem64[cur_abi + sapphire.AP_SAVED_GP]
				val2 = 0
				flgs = 0
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_cs_vec
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = 0
				val2 = mem64[cur_abi + sapphire.AP_SAVED_VEC]
				flgs = 0
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_syscl
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = 3
				val1 = mem64[cur_abi + sapphire.AP_SYSCALL_MASK]
				val2 = 0
				flgs = 0
				goto .arr_ret
			end
			a0 = role
			addr.near @val1, .ar_lr
			invoke sys.strcaseeq
			if kind ~= 0 then
				kind = mem64[cur_abi + sapphire.AP_ARCH]
				if kind == sapphire.ARCH_X86 then
					kind = 4
					val1 = 0
				else
					kind = 1
					val1 = 30
				end
				val2 = 0
				flgs = 0
				goto .arr_ret
			end
			tbl = mem64[cur_abi + sapphire.AP_ROLES]
			tbl += cur_abi

			// arg0..arg7
			chr:32 = mem8[role + 0]
			chr:32 |= 32
			if chr:32 == 'a' then
				chr:32 = mem8[role + 1]
				chr:32 |= 32
				if chr:32 ~= 'r' then
					goto .arr_err
				end
				chr:32 = mem8[role + 2]
				chr:32 |= 32
				if chr:32 ~= 'g' then
					goto .arr_err
				end
				idx:32 = mem8[role + 3]
				idx:32 -= '0'
				if idx:32 >u 7 then
					goto .arr_err
				end
				chr:32 = mem8[role + 4]
				if chr:32 ~= 0 then
					goto .arr_err
				end
				goto .arr_gp
			end

			// ret0, ret1
			if chr:32 == 'r' then
				chr:32 = mem8[role + 1]
				chr:32 |= 32
				if chr:32 ~= 'e' then
					goto .arr_err
				end
				chr:32 = mem8[role + 2]
				chr:32 |= 32
				if chr:32 ~= 't' then
					goto .arr_err
				end
				idx:32 = mem8[role + 3]
				idx:32 -= '0'
				if idx:32 >u 1 then
					goto .arr_err
				end
				chr:32 = mem8[role + 4]
				if chr:32 ~= 0 then
					goto .arr_err
				end
				idx += sapphire.AR_RETURNS
				goto .arr_gp
			end

			// farg0..farg7, fret0..fret1, fs0..fs9
			if chr:32 == 'f' then
				chr:32 = mem8[role + 1]
				chr:32 |= 32
				if chr:32 == 'a' then
					chr:32 = mem8[role + 2]
					chr:32 |= 32
					if chr:32 ~= 'r' then
						goto .arr_err
					end
					chr:32 = mem8[role + 3]
					chr:32 |= 32
					if chr:32 ~= 'g' then
						goto .arr_err
					end
					idx:32 = mem8[role + 4]
					idx:32 -= '0'
					if idx:32 >u 7 then
						goto .arr_err
					end
					chr:32 = mem8[role + 5]
					if chr:32 ~= 0 then
						goto .arr_err
					end
					val1 = mem64[cur_abi + sapphire.AP_FP_ARGS]
					if idx >=u val1 then
						goto .arr_err
					end
					kind = 2
					val1 = idx
					val2 = 0
					flgs = 0
					goto .arr_ret
				end
				if chr:32 == 'r' then
					chr:32 = mem8[role + 2]
					chr:32 |= 32
					if chr:32 ~= 'e' then
						goto .arr_err
					end
					chr:32 = mem8[role + 3]
					chr:32 |= 32
					if chr:32 ~= 't' then
						goto .arr_err
					end
					idx:32 = mem8[role + 4]
					idx:32 -= '0'
					if idx:32 >u 1 then
						goto .arr_err
					end
					chr:32 = mem8[role + 5]
					if chr:32 ~= 0 then
						goto .arr_err
					end
					val1:32 = mem8[tbl + sapphire.AR_FP_RETURNS]
					if idx >=u val1 then
						goto .arr_err
					end
					kind = 2
					val1 = idx
					val2 = 0
					flgs = 0
					goto .arr_ret
				end
				if chr:32 == 's' then
					idx:32 = mem8[role + 2]
					idx:32 -= '0'
					if idx:32 >u 9 then
						goto .arr_err
					end
					chr:32 = mem8[role + 3]
					if chr:32 ~= 0 then
						goto .arr_err
					end
					val1:32 = mem8[tbl + sapphire.AR_FP_SAVED_COUNT]
					if idx >=u val1 then
						goto .arr_err
					end
					val1:32 = mem8[tbl + sapphire.AR_FP_SAVED_FIRST]
					val1 += idx
					kind = 2
					val2 = 0
					flgs = 0
					goto .arr_ret
				end
				goto .arr_err
			end

			// s0..s9 (callee-saved GP)
			if chr:32 == 's' then
				idx:32 = mem8[role + 1]
				idx:32 -= '0'
				if idx:32 >u 9 then
					goto .arr_err
				end
				chr:32 = mem8[role + 2]
				if chr:32 ~= 0 then
					goto .arr_err
				end
				idx += sapphire.AR_SAVED
				goto .arr_gp
			end

			// t0, t1 (dedicated scratch GP outside arg/ret regs)
			if chr:32 == 't' then
				idx:32 = mem8[role + 1]
				idx:32 -= '0'
				if idx:32 >u 1 then
					goto .arr_err
				end
				chr:32 = mem8[role + 2]
				if chr:32 ~= 0 then
					goto .arr_err
				end
				idx += sapphire.AR_TEMPORARIES
				goto .arr_gp
			end

			goto .arr_err
			.arr_gp:
			val1:32 = mem8[tbl + idx]
			if val1 ~= 255 then
				kind = 1
				val2 = 0
				flgs = 0
				goto .arr_ret
			end
			.arr_err:
			kind = 0
			val1 = 0
			val2 = 0
			flgs = 0
			.arr_ret:
		end
		ret
	end

.ar_vol:       byte "volatile", 0
.ar_vol_gp:    byte "volatile_gp", 0
.ar_upper_vec: byte "upper_vec", 0
.ar_cs_gp:    byte "callee_saved_gp", 0
.ar_cs_vec:   byte "callee_saved_vec", 0
.ar_syscl:    byte "syscall_clobbers", 0
.ar_lr:       byte "lr", 0

align 4
struct DllFunction
	name: u64
	argument_bytes: u64
	stdcall: u64
end

// parse_dll_import(arg0=DllImportArgs*)
// Declares 0-byte PE32+ import regions: <pfx>_iat, <pfx>_idt, <pfx>_rdata + iat_<fn> labels.
parse_dll_import:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let a5 @ abi.arg5
		let r0 @ abi.ret0
		let r1 @ abi.ret1
		let t0 @ abi.t0
		let t1 @ abi.t1
		let args @ abi.s0
		let cur @ abi.s1
		let prefix @ abi.s2
		let functions @ abi.s3
		let idx @ abi.s4
		assert_distinct a3, r0
		assert_distinct a2, a3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dll_name: u64, n_fns: u64, buf_start: u64, cur_tok: u64, fn_txt: u64, fn_cap: u64, current: u64, conv_is_std: u64, sym_p: u64), align 16
			args = a0

			// Expect: <prefix>, "<DLL>"
			cur = mem64[args + DIA_POS_PTR]
			t0 = mem64[cur]
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_err_hdr
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pdi_err_hdr
			end
			prefix = mem64[r0 + sapphire.TK_TEXT]
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_err_hdr
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_COMMA then
				goto .pdi_err_hdr
			end
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_err_hdr
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_STRING then
				goto .pdi_err_hdr
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.dll_name] = t0
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			a3 = mem64[args + DIA_FILE]
			invoke core.expect_eol

			// Keep the name and its convention together as the table grows.
			functions = 0
			t0 = 0
			mem64[stack + frame.fn_cap] = t0
			idx = 0                     // n_fns = 0

			.pdi_lp:
			t0 = mem64[cur]
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_err_eof
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.cur_tok] = r0
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 == 0 then
				goto .pdi_err_eof
			end
			if t1 == sapphire.TOK_NEWLINE then
				t0 = mem64[cur]
				t0 += 1
				mem64[cur] = t0
				goto .pdi_lp
			end
			if t1 ~= sapphire.TOK_IDENT then
				goto .pdi_err_item
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.fn_txt] = t0
			a0 = t0
			addr.near @a1, .pdi_s_end
			invoke sys.streq
			if r0 ~= 0 then
				goto .pdi_close
			end
			t1 = mem64[stack + frame.fn_cap]
			if idx >=u t1 then
				t1 <<= 1
				if t1 == 0 then
					t1 = 8
				end
				mem64[stack + frame.fn_cap] = t1
				a0 = DllFunction.SIZE
				a0 *= t1
				invoke sys.alloc
				a2 = DllFunction.SIZE
				a2 *= idx
				a1 = 0
				while a1 <u a2 do
					t0 = mem64[functions + a1]
					mem64[r0 + a1] = t0
					a1 += 8
				end
				functions = r0
			end
			t0 = DllFunction.SIZE
			t0 *= idx
			t0 += functions
			mem64[stack + frame.current] = t0
			t1 = mem64[stack + frame.fn_txt]
			mem64[t0 + DllFunction.name] = t1
			t1 = 0
			mem64[t0 + DllFunction.stdcall] = t1
			mem64[t0 + DllFunction.argument_bytes] = t1
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			// Peek optional explicit convention: `fn, stdcall N` or `fn, cdecl [N]`
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_item_done
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.cur_tok] = r0
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_COMMA then
				goto .pdi_item_done
			end
			// Explicit conventions are only supported for win32_x86
			t1 = mem64[state + sapphire.ST_ABI]
			if t1 ~= sapphire.ABI_WIN32_X86 then
				goto .pdi_err_conv_unsup
			end
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_err_conv
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.cur_tok] = r0
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .pdi_err_conv
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.fn_txt] = t0
			a0 = t0
			addr.near @a1, .pdi_kw_stdcall
			invoke sys.strcaseeq
			mem64[stack + frame.conv_is_std] = r0
			if r0 == 0 then
				a0 = mem64[stack + frame.fn_txt]
				addr.near @a1, .pdi_kw_cdecl
				invoke sys.strcaseeq
				if r0 == 0 then
					goto .pdi_err_conv
				end
			end
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			t1 = mem64[args + DIA_NTOKS]
			if t0 >=s t1 then
				goto .pdi_missing_bytes
			end
			a0 = mem64[args + DIA_TOKS]
			a1 = t0
			invoke lexer.tok_ptr
			mem64[stack + frame.cur_tok] = r0
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_INT then
				.pdi_missing_bytes:
				t0 = mem64[stack + frame.conv_is_std]
				if t0 ~= 0 then
					goto .pdi_err_conv
				end
				goto .pdi_item_done
			end
			t1 = mem64[r0 + sapphire.TK_HI]
			if t1 ~= 0 then
				goto .pdi_err_conv
			end
			t0 = mem64[r0 + sapphire.TK_LO]
			t1 = t0
			t1 &= 3
			if t1 ~= 0 then
				goto .pdi_err_conv
			end
			t1 = t0
			t1 >>= 32
			if t1 ~= 0 then
				goto .pdi_err_conv
			end
			a0 = mem64[stack + frame.current]
			mem64[a0 + DllFunction.argument_bytes] = t0
			t1 = mem64[stack + frame.conv_is_std]
			if t1 ~= 0 then
				t0 += 1
				mem64[a0 + DllFunction.stdcall] = t0
			end
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0

			.pdi_item_done:
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			a3 = mem64[args + DIA_FILE]
			invoke core.expect_eol
			idx += 1
			goto .pdi_lp

			.pdi_close:
			mem64[stack + frame.n_fns] = idx
			t0 = mem64[cur]
			t0 += 1
			mem64[cur] = t0
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			a3 = mem64[args + DIA_FILE]
			invoke core.expect_eol

			// Size synthesis buffer dynamically from exact prefix/dll/fn lengths (minimum 32 KiB)
			a0 = prefix
			invoke sys.strlen
			t0 = r0                     // pfx_len
			cur = t0
			cur <<= 5
			t1 = mem64[stack + frame.n_fns]
			t0 <<= 2                    // 4 * pfx_len
			t0 *= t1                    // n_fns * 4 * pfx_len
			cur += t0
			a0 = mem64[stack + frame.dll_name]
			invoke sys.strlen
			cur += r0
			cur += 1024
			idx = 0
			t1 = mem64[stack + frame.n_fns]
			while idx <s t1 do
				t0 = DllFunction.SIZE
				t0 *= idx
				t0 += functions
				mem64[stack + frame.current] = t0
				a0 = mem64[stack + frame.current]
				a0 = mem64[a0 + DllFunction.name]
				invoke sys.strlen
				r0 <<= 4                // 16 * len(fn)
				r0 += 512               // room for i386 extern/alias/contracts
				cur += r0
				idx += 1
				t1 = mem64[stack + frame.n_fns]
			end
			movi @t0, 32768
			if cur <u t0 then
				cur = t0
			end
			a0 = cur
			invoke sys.alloc
			mem64[stack + frame.buf_start] = r0
			cur = r0                    // reuse cur as output buffer cursor

			// Validate win32_x86 (#281) mode; existing 64-bit ABI behavior is unchanged.
			t1 = mem64[state + sapphire.ST_ABI]
			if t1 == sapphire.ABI_WIN32_X86 then
				t0 = mem64[state + sapphire.ST_OUT_FMT]
				if t0 ~= sapphire.FMT_OBJECT then
					goto .pdi_err_raw32
				end
			elseif t1 == sapphire.ABI_SYSV_X86 then
				goto .pdi_err_abi
			end

			// COFF object output: synthesize extern __imp_<fn>, object + alias iat_<fn> = __imp_<fn>
			// plus empty <pfx>_{iat,idt,rdata} regions for wrappers that emit them.
			t0 = mem64[state + sapphire.ST_OUT_FMT]
			if t0 == sapphire.FMT_OBJECT then
				idx = 0
				t1 = mem64[stack + frame.n_fns]
				while idx <s t1 do
					t0 = DllFunction.SIZE
					t0 *= idx
					t0 += functions
					mem64[stack + frame.current] = t0
					a0 = cur
					addr.near @a1, .pdi_obj_ext
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_WIN32_X86 then
						addr.near @a1, .pdi_obj_ext32
					end
					invoke frames.buf_cstr
					a0 := r0
					a1 = mem64[stack + frame.current]
					a1 = mem64[a1 + DllFunction.name]
					invoke frames.buf_cstr
					a0 := r0
					addr.near @a1, .pdi_obj_obj
					invoke frames.buf_cstr
					a0 := r0
					a1 = mem64[stack + frame.current]
					a1 = mem64[a1 + DllFunction.name]
					invoke frames.buf_cstr
					a0 := r0
					addr.near @a1, .pdi_obj_eq
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_WIN32_X86 then
						addr.near @a1, .pdi_obj_eq32
					end
					invoke frames.buf_cstr
					a0 := r0
					a1 = mem64[stack + frame.current]
					a1 = mem64[a1 + DllFunction.name]
					invoke frames.buf_cstr
					a0 := r0
					addr.near @a1, .pdi_obj_nl
					invoke frames.buf_cstr
					cur = r0
					t0 = mem64[state + sapphire.ST_ABI]
					if t0 == sapphire.ABI_WIN32_X86 then
						// The alias and direct IAT spelling share one contract.
						a0 = cur
						addr.near @a1, .pdi_ct_kw
						invoke frames.buf_cstr
						a0 := r0
						a1 = mem64[stack + frame.current]
						a1 = mem64[a1 + DllFunction.name]
						invoke frames.buf_cstr
						a0 := r0
						addr.near @a1, .pdi_ct_body
						invoke frames.buf_cstr
						a0 := r0
						t0 = mem64[stack + frame.current]
						a1 = mem64[t0 + DllFunction.argument_bytes]
						invoke frames.buf_u64
						a0 := r0
						addr.near @a1, .pdi_ct_net
						invoke frames.buf_cstr
						a0 := r0
						t0 = mem64[stack + frame.current]
						a1 = mem64[t0 + DllFunction.stdcall]
						if a1 ~= 0 then
							a1 -= 1
							if a1 ~= 0 then
								t1:32 = '-'
								mem8[a0] = t1:32
								a0 += 1
							end
						end
						invoke frames.buf_u64
						a0 := r0
						addr.near @a1, .pdi_ct_end
						invoke frames.buf_cstr
						cur = r0
					end
					idx += 1
					t1 = mem64[stack + frame.n_fns]
				end
				// region <pfx>_iat, align=8\nend\n
				a0 = cur
				addr.near @a1, .pdi_reg_iat
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_obj_iat
				t0 = mem64[state + sapphire.ST_ABI]
				if t0 == sapphire.ABI_WIN32_X86 then
					addr.near @a1, .pdi_obj_iat32
				end
				invoke frames.buf_cstr
				cur = r0
				// region <pfx>_idt, align=4\nend\n
				a0 = cur
				addr.near @a1, .pdi_reg_iat
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_obj_idt
				invoke frames.buf_cstr
				cur = r0
				// region <pfx>_rdata, align=2\nend\n
				a0 = cur
				addr.near @a1, .pdi_reg_iat
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_obj_rdata
				invoke frames.buf_cstr
				goto .pdi_feed
			end

			// region <pfx>_iat, align=8\n<pfx>_iat_start:\n
			a0 = cur
			addr.near @a1, .pdi_reg_iat
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_iat_hdr
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_iat_st
			invoke frames.buf_cstr
			cur = r0

			// iat_<fn>: qword __hn_<pfx>_<fn>\n
			idx = 0
			t1 = mem64[stack + frame.n_fns]
			while idx <s t1 do
				t0 = DllFunction.SIZE
				t0 *= idx
				t0 += functions
				mem64[stack + frame.current] = t0
				a0 = cur
				addr.near @a1, .pdi_iat_pfx
				invoke frames.buf_cstr
				a0 := r0
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_iat_mid
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				t0:32 = '_'
				mem8[r0] = t0:32
				a0 := r0
				a0 += 1
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				t0:32 = '\n'
				mem8[r0] = t0:32
				cur = r0
				cur += 1
				idx += 1
				t1 = mem64[stack + frame.n_fns]
			end
			a0 = cur
			addr.near @a1, .pdi_q0_end
			invoke frames.buf_cstr

			// region <pfx>_idt, align=4\n dword __ilt_<pfx>, 0, 0, __dll_<pfx>, <pfx>_iat_start\nend\n
			a0 := r0
			addr.near @a1, .pdi_reg_idt
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_idt_hdr
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_idt_mid
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_cm_sp
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_idt_end
			invoke frames.buf_cstr

			// region <pfx>_rdata, align=8\n__ilt_<pfx>:\n
			a0 := r0
			addr.near @a1, .pdi_reg_rd
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_rd_hdr
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_col_nl
			invoke frames.buf_cstr
			cur = r0

			// ILT qwords
			idx = 0
			t1 = mem64[stack + frame.n_fns]
			while idx <s t1 do
				t0 = DllFunction.SIZE
				t0 *= idx
				t0 += functions
				mem64[stack + frame.current] = t0
				a0 = cur
				addr.near @a1, .pdi_qw_hn
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				t0:32 = '_'
				mem8[r0] = t0:32
				a0 := r0
				a0 += 1
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				t0:32 = '\n'
				mem8[r0] = t0:32
				cur = r0
				cur += 1
				idx += 1
				t1 = mem64[stack + frame.n_fns]
			end
			a0 = cur
			addr.near @a1, .pdi_q0_dll
			invoke frames.buf_cstr
			a0 := r0
			a1 = prefix
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_cstr_q
			invoke frames.buf_cstr
			a0 := r0
			a1 = mem64[stack + frame.dll_name]
			invoke frames.buf_cstr
			a0 := r0
			addr.near @a1, .pdi_q_nl
			invoke frames.buf_cstr
			cur = r0

			// Hint/Name entries: align 2\n__hn_<pfx>_<fn>: word 0\n cstr "<fn>"\n
			idx = 0
			t1 = mem64[stack + frame.n_fns]
			while idx <s t1 do
				t0 = DllFunction.SIZE
				t0 *= idx
				t0 += functions
				mem64[stack + frame.current] = t0
				a0 = cur
				addr.near @a1, .pdi_hn_pfx
				invoke frames.buf_cstr
				a0 := r0
				a1 = prefix
				invoke frames.buf_cstr
				t0:32 = '_'
				mem8[r0] = t0:32
				a0 := r0
				a0 += 1
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_hn_mid
				invoke frames.buf_cstr
				a0 := r0
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				a0 := r0
				addr.near @a1, .pdi_q_nl
				invoke frames.buf_cstr
				cur = r0
				idx += 1
				t1 = mem64[stack + frame.n_fns]
			end
			a0 = cur
			addr.near @a1, .pdi_end_nl
			invoke frames.buf_cstr
			.pdi_feed:
			t0:32 = 0
			mem8[r0] = t0:32
			a1 = mem64[stack + frame.buf_start]
			a2 = r0
			a2 -= a1                    // buf_len
			a0 = mem64[args + DIA_FILE]
			invoke lexer.lex_source
			// The first generated region is the IAT. Its slots must stay in
			// lockstep with the lookup table, even for unused functions.
			idx = mem64[state + sapphire.ST_REG_LEN]
			// Parse generated tokens into current module with is_import=1
			a3 = r1                     // ntoks (saved before overwriting a2)
			a2 = r0                     // toks
			a0 = mem64[args + DIA_MOD]
			a1 = mem64[args + DIA_BITS]
			a4 = 0                      // is_root = 0
			a5 = 1                      // is_import = 1
			invoke core.parse_file_tokens
			t0 = mem64[state + sapphire.ST_REG_LEN]
			if idx <u t0 then
				a0 = idx
				invoke core.reg_ptr
				t0 = 1
				mem64[r0 + sapphire.RG_IMPORT_TABLE] = t0
			end
			// Annotate win32_x86 SYM_EXTERN __imp__<fn> symbols in DIA_MOD with stdcall bytes + 1
			t0 = mem64[state + sapphire.ST_ABI]
			if t0 ~= sapphire.ABI_WIN32_X86 then
				goto .pdi_ret
			end
			idx = 0
			t1 = mem64[stack + frame.n_fns]
			while idx <s t1 do
				t0 = DllFunction.SIZE
				t0 *= idx
				t0 += functions
				mem64[stack + frame.current] = t0
				a0 = mem64[stack + frame.current]
				a0 = mem64[a0 + DllFunction.name]
				invoke sys.strlen
				a0 := r0
				a0 += 8
				invoke sys.alloc
				mem64[stack + frame.sym_p] = r0
				a0 := r0
				addr.near @a1, .pdi_ct_ext
				invoke frames.buf_cstr
				a0 := r0
				a1 = mem64[stack + frame.current]
				a1 = mem64[a1 + DllFunction.name]
				invoke frames.buf_cstr
				a0 = mem64[args + DIA_MOD]
				a1 = mem64[stack + frame.sym_p]
				invoke core.find_ordinary_sym
				if r0 >=s 0 then
					a0 := r0
					invoke core.sym_ptr
					t0 = mem64[r0 + sapphire.SM_KIND]
					if t0 == sapphire.SYM_EXTERN then
						t0 = mem64[stack + frame.current]
						t1 = mem64[t0 + DllFunction.stdcall]
						mem64[r0 + sapphire.SM_STDCALL] = t1
						t0 = mem64[state + sapphire.ST_CT_HT]
						if t0 ~= 0 then
							a1 = mem64[r0 + sapphire.SM_NAME]
							a0 = mem64[r0 + sapphire.SM_MOD]
							invoke ct_ht_lookup
							if r0 ~= 0 then
								t0 = mem64[r0 + sapphire.CT_FLAGS]
								t0 |= sapphire.CT_FLG_IAT
								mem64[r0 + sapphire.CT_FLAGS] = t0
							end
						end
					end
				end
				idx += 1
				t1 = mem64[stack + frame.n_fns]
			end
			goto .pdi_ret

			.pdi_err_hdr:
			a0 = mem64[args + DIA_FILE]
			a1 = mem64[args + DIA_KW_LINE]
			addr.near @a2, .m_pdi_hdr
			invoke sys.diag_err
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			invoke core.skip_eol
			goto .pdi_ret

			.pdi_err_item:
			a0 = mem64[args + DIA_FILE]
			t0 = mem64[stack + frame.cur_tok]
			a1 = mem64[t0 + sapphire.TK_LINE]
			addr.near @a2, .m_pdi_item
			invoke sys.diag_err
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			invoke core.skip_eol
			goto .pdi_lp

			.pdi_err_conv:
			a0 = mem64[args + DIA_FILE]
			t0 = mem64[stack + frame.cur_tok]
			a1 = mem64[t0 + sapphire.TK_LINE]
			addr.near @a2, .m_pdi_conv
			invoke sys.diag_err
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			invoke core.skip_eol
			goto .pdi_lp

			.pdi_err_conv_unsup:
			a0 = mem64[args + DIA_FILE]
			t0 = mem64[stack + frame.cur_tok]
			a1 = mem64[t0 + sapphire.TK_LINE]
			addr.near @a2, .m_pdi_conv_abi
			invoke sys.diag_err
			a0 = mem64[args + DIA_TOKS]
			a1 = mem64[args + DIA_NTOKS]
			a2 = cur
			invoke core.skip_eol
			goto .pdi_lp

			.pdi_err_raw32:
			a0 = mem64[args + DIA_FILE]
			a1 = mem64[args + DIA_KW_LINE]
			addr.near @a2, .m_pdi_raw32
			invoke sys.diag_err
			goto .pdi_ret

			.pdi_err_abi:
			a0 = mem64[args + DIA_FILE]
			a1 = mem64[args + DIA_KW_LINE]
			addr.near @a2, .m_pdi_abi
			invoke sys.diag_err
			goto .pdi_ret

			.pdi_err_eof:
			a0 = mem64[args + DIA_FILE]
			a1 = mem64[args + DIA_KW_LINE]
			addr.near @a2, .m_pdi_eof
			invoke sys.diag_err

			.pdi_ret:
		end
		ret
	end
.pdi_s_end:   byte "end", 0
.pdi_kw_stdcall: byte "stdcall", 0
.pdi_kw_cdecl:   byte "cdecl", 0
.pdi_obj_ext: byte "extern __imp_", 0
.pdi_obj_obj: byte ", object\nalias iat_", 0
.pdi_obj_eq:  byte " = __imp_", 0
.pdi_obj_nl:  byte "\n", 0
.pdi_obj_ext32: byte "extern __imp__", 0
.pdi_obj_eq32:  byte " = __imp__", 0
.pdi_ct_kw:   byte "contract __imp__", 0
.pdi_ct_ext:  byte "__imp__", 0
.pdi_ct_body: byte "\n\tcallback\n\tinputs\tnone\n\toutputs\teax\n\tclobbers\tabi.volatile_gp, flags\n\tstack_args ", 0
.pdi_ct_net:  byte "\n\tstack_net ", 0
.pdi_ct_end:  byte "\n\tend\n", 0
.pdi_obj_iat: byte "_iat, align=8\nend\n", 0
.pdi_obj_idt: byte "_idt, align=4\nend\n", 0
.pdi_obj_rdata: byte "_rdata, align=2\nend\n", 0
.pdi_obj_iat32: byte "_iat, align=4\nend\n", 0
.pdi_reg_iat: byte "region ", 0
.pdi_iat_hdr: byte "_iat, align=8\n", 0
.pdi_iat_st:  byte "_iat_start:\n", 0
.pdi_iat_pfx: byte "iat_", 0
.pdi_iat_mid: byte ": qword __hn_", 0
.pdi_q0_end:  byte "qword 0\nend\n", 0
.pdi_reg_idt: byte "region ", 0
.pdi_idt_hdr: byte "_idt, align=4\ndword __ilt_", 0
.pdi_idt_mid: byte ", 0, 0, __dll_", 0
.pdi_cm_sp:   byte ", ", 0
.pdi_idt_end: byte "_iat_start\nend\n", 0
.pdi_reg_rd:  byte "region ", 0
.pdi_rd_hdr:  byte "_rdata, align=8\n__ilt_", 0
.pdi_col_nl:  byte ":\n", 0
.pdi_qw_hn:   byte "qword __hn_", 0
.pdi_q0_dll:  byte "qword 0\n__dll_", 0
.pdi_cstr_q:  byte ": cstr \"", 0
.pdi_q_nl:    byte "\"\n", 0
.pdi_hn_pfx:  byte "align 2\n__hn_", 0
.pdi_hn_mid:  byte ": word 0\ncstr \"", 0
.pdi_end_nl:  byte "end\n", 0
.m_pdi_hdr:   byte "malformed 'dll_import' (expected: dll_import <prefix>, \"<DLL>\")", 0
.m_pdi_item:  byte "expected function identifier inside 'dll_import' block", 0
.m_pdi_conv:  byte "expected 'stdcall <bytes>' or 'cdecl [bytes]' in 'dll_import' block", 0
.m_pdi_conv_abi: byte "explicit stdcall/cdecl imports require --target win32_x86", 0
.m_pdi_raw32: byte "raw PE32 import tables are not supported for win32_x86; build a COFF object with --emit obj", 0
.m_pdi_abi:   byte "'dll_import' is only supported for Windows target profiles", 0
.m_pdi_eof:   byte "unterminated 'dll_import' block before EOF", 0

// ============================================================================
// Portable Global Register Pins (`pin <name> @ <profile>:<reg>, ...`)
// ============================================================================

align 4
// abi_canon_name(arg0=abi) -> ret0=cstr
abi_canon_name:
	do
		let a0 @ abi.arg0, result @ abi.ret0, tmp @ abi.arg2
		frame save abi.lr, align 16
			invoke sapphire.abi_profile
			tmp = mem64[result + sapphire.AP_NAME]
			result += tmp
		end
		ret
	end

align 4
// abi_phys_reg_name(arg0=abi, arg1=reg_num) -> ret0=cstr
abi_phys_reg_name:
	do
		let cur_abi @ abi.arg0
		let rnum @ abi.arg1
		let tbl @ abi.arg2
		let res @ abi.ret0
		frame save abi.lr, align 16
			invoke sapphire.abi_profile
			tbl = mem64[res + sapphire.AP_ARCH]
			if tbl == sapphire.ARCH_X86 then
				tbl = mem64[res + sapphire.AP_WORD]
				if tbl == 4 then
					if rnum <u 8 then
						addr.near @tbl, .aprn_x86_tbl
						res = mem64[tbl + rnum * 8]
						res += tbl
					else
						addr.near @res, .aprn_s_q
					end
					goto .aprn_done
				end
				goto .aprn_x64
			end
			if rnum >=s 0 then
				if rnum <s 31 then
					addr.near @tbl, .aprn_a64_tbl
					res = mem64[tbl + rnum * 8]
					res += tbl
					goto .aprn_done
				end
			end
			addr.near @res, .aprn_s_q
			goto .aprn_done
			.aprn_x64:
			if rnum >=s 0 then
				if rnum <s 16 then
					addr.near @tbl, .aprn_x64_tbl
					res = mem64[tbl + rnum * 8]
					res += tbl
					goto .aprn_done
				end
			end
			addr.near @res, .aprn_s_q
			goto .aprn_done
			.aprn_done:
		end
		ret
	end
align 8
.aprn_x86_tbl:
	qword .er0 - .aprn_x86_tbl, .er1 - .aprn_x86_tbl, .er2 - .aprn_x86_tbl, .er3 - .aprn_x86_tbl
	qword .er4 - .aprn_x86_tbl, .er5 - .aprn_x86_tbl, .er6 - .aprn_x86_tbl, .er7 - .aprn_x86_tbl
.er0: byte "eax", 0
.er1: byte "ecx", 0
.er2: byte "edx", 0
.er3: byte "ebx", 0
.er4: byte "esp", 0
.er5: byte "ebp", 0
.er6: byte "esi", 0
.er7: byte "edi", 0
.aprn_s_q: byte "?", 0
.xr0:  byte "rax", 0
.xr1:  byte "rcx", 0
.xr2:  byte "rdx", 0
.xr3:  byte "rbx", 0
.xr4:  byte "rsp", 0
.xr5:  byte "rbp", 0
.xr6:  byte "rsi", 0
.xr7:  byte "rdi", 0
.xr8:  byte "r8", 0
.xr9:  byte "r9", 0
.xr10: byte "r10", 0
.xr11: byte "r11", 0
.xr12: byte "r12", 0
.xr13: byte "r13", 0
.xr14: byte "r14", 0
.xr15: byte "r15", 0
.ar0:  byte "x0", 0
.ar1:  byte "x1", 0
.ar2:  byte "x2", 0
.ar3:  byte "x3", 0
.ar4:  byte "x4", 0
.ar5:  byte "x5", 0
.ar6:  byte "x6", 0
.ar7:  byte "x7", 0
.ar8:  byte "x8", 0
.ar9:  byte "x9", 0
.ar10: byte "x10", 0
.ar11: byte "x11", 0
.ar12: byte "x12", 0
.ar13: byte "x13", 0
.ar14: byte "x14", 0
.ar15: byte "x15", 0
.ar16: byte "x16", 0
.ar17: byte "x17", 0
.ar18: byte "x18", 0
.ar19: byte "x19", 0
.ar20: byte "x20", 0
.ar21: byte "x21", 0
.ar22: byte "x22", 0
.ar23: byte "x23", 0
.ar24: byte "x24", 0
.ar25: byte "x25", 0
.ar26: byte "x26", 0
.ar27: byte "x27", 0
.ar28: byte "x28", 0
.ar29: byte "x29", 0
.ar30: byte "x30", 0
align 8
.aprn_x64_tbl:
	qword .xr0 - .aprn_x64_tbl, .xr1 - .aprn_x64_tbl, .xr2 - .aprn_x64_tbl, .xr3 - .aprn_x64_tbl, .xr4 - .aprn_x64_tbl, .xr5 - .aprn_x64_tbl, .xr6 - .aprn_x64_tbl, .xr7 - .aprn_x64_tbl
	qword .xr8 - .aprn_x64_tbl, .xr9 - .aprn_x64_tbl, .xr10 - .aprn_x64_tbl, .xr11 - .aprn_x64_tbl, .xr12 - .aprn_x64_tbl, .xr13 - .aprn_x64_tbl, .xr14 - .aprn_x64_tbl, .xr15 - .aprn_x64_tbl
.aprn_a64_tbl:
	qword .ar0 - .aprn_a64_tbl, .ar1 - .aprn_a64_tbl, .ar2 - .aprn_a64_tbl, .ar3 - .aprn_a64_tbl, .ar4 - .aprn_a64_tbl, .ar5 - .aprn_a64_tbl, .ar6 - .aprn_a64_tbl, .ar7 - .aprn_a64_tbl
	qword .ar8 - .aprn_a64_tbl, .ar9 - .aprn_a64_tbl, .ar10 - .aprn_a64_tbl, .ar11 - .aprn_a64_tbl, .ar12 - .aprn_a64_tbl, .ar13 - .aprn_a64_tbl, .ar14 - .aprn_a64_tbl, .ar15 - .aprn_a64_tbl
	qword .ar16 - .aprn_a64_tbl, .ar17 - .aprn_a64_tbl, .ar18 - .aprn_a64_tbl, .ar19 - .aprn_a64_tbl, .ar20 - .aprn_a64_tbl, .ar21 - .aprn_a64_tbl, .ar22 - .aprn_a64_tbl, .ar23 - .aprn_a64_tbl
	qword .ar24 - .aprn_a64_tbl, .ar25 - .aprn_a64_tbl, .ar26 - .aprn_a64_tbl, .ar27 - .aprn_a64_tbl, .ar28 - .aprn_a64_tbl, .ar29 - .aprn_a64_tbl, .ar30 - .aprn_a64_tbl

align 4
// pin_buf_app(arg0=cur, arg1=end, arg2=cstr) -> ret0=new_cur
pin_buf_app:
	do
		let cur @ abi.arg0
		let endp @ abi.arg1
		let src @ abi.arg2
		let chr @ abi.arg3
		let res @ abi.ret0
		if src ~= 0 then
			while cur <s endp do
				chr:32 = mem8[src]
				if chr:32 == 0 then
					goto .pba_done
				end
				mem8[cur] = chr:32
				cur += 1
				src += 1
			end
		end
		.pba_done:
		chr:32 = 0
		mem8[cur] = chr:32
		res := cur
		ret
	end

align 4
// pin_find(arg0=name) -> ret0=PinRec* or 0
pin_find:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let r0 @ abi.ret0
		let off @ abi.t0
		let name @ abi.s0
		let pins @ abi.s1
		let plen @ abi.s2
		let idx @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			name = a0
			pins = mem64[state + sapphire.ST_PINS]
			plen = mem64[state + sapphire.ST_PIN_LEN]
			if pins == 0 then
				r0 = 0
				goto .pf_ret
			end
			idx = 0
			while idx <s plen do
				off = PIN_SIZE
				off *= idx
				off += pins
				a0 = mem64[off + PIN_NAME]
				a1 = name
				invoke sys.streq
				if r0 ~= 0 then
					r0 = PIN_SIZE
					r0 *= idx
					r0 += pins
					goto .pf_ret
				end
				idx += 1
			end
			r0 = 0
			.pf_ret:
		end
		ret
	end

align 4
// pin_find_by_reg(arg0=abi, arg1=reg_num) -> ret0=PinRec* or 0
pin_find_by_reg:
	do
		let cur_abi @ abi.arg0
		let rnum @ abi.arg1
		let pins @ abi.arg2
		let plen @ abi.arg3
		let reg_off @ abi.arg4
		let idx @ abi.arg5
		let rec @ abi.t0
		let val @ abi.t1
		let res @ abi.ret0

		if cur_abi <s 1 then
			res = 0
			ret
		end
		if cur_abi >s sapphire.ABI_COUNT then
			res = 0
			ret
		end
		if rnum <s 0 then
			res = 0
			ret
		end
		pins = mem64[state + sapphire.ST_PINS]
		plen = mem64[state + sapphire.ST_PIN_LEN]
		if pins == 0 then
			res = 0
			ret
		end
		reg_off = cur_abi
		reg_off -= 1
		reg_off <<= 3
		reg_off += PIN_REGS
		idx = 0
		while idx <s plen do
			rec = PIN_SIZE
			rec *= idx
			rec += pins
			val = mem64[rec + reg_off]
			if val == rnum then
				res = rec
				ret
			end
			idx += 1
		end
		res = 0
		ret
	end

align 4
// pin_active_reg(arg0=PinRec*) -> ret0=reg_num or -1
pin_active_reg:
	do
		let rec @ abi.arg0
		let cur_abi @ abi.arg1
		let res @ abi.ret0
		if rec == 0 then
			res = -1
			ret
		end
		cur_abi = mem64[state + sapphire.ST_ABI]
		if cur_abi <s 1 then
			res = -1
			ret
		end
		if cur_abi >s sapphire.ABI_COUNT then
			res = -1
			ret
		end
		cur_abi -= 1
		cur_abi <<= 3
		cur_abi += PIN_REGS
		res = mem64[rec + cur_abi]
		ret
	end

align 4
// err_pin_unmapped(arg0=file, arg1=line, arg2=pin_name)
err_pin_unmapped:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let r0 @ abi.ret0
		let file @ abi.s0
		let line @ abi.s1
		let pname @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(msg: u8[192]), align 16
			file = a0
			line = a1
			pname = a2
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epu_1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epu_2
			invoke pin_buf_app
			pname = r0
			a0 = mem64[state + sapphire.ST_ABI]
			invoke abi_canon_name
			a2 = r0
			a0 = pname
			addr_stack @a1, frame.msg + 188
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epu_3
			invoke pin_buf_app
			a0 = file
			a1 = line
			addr_stack @a2, frame.msg
			invoke sys.diag_err
		end
		ret
	end
.epu_1: byte "pin '", 0
.epu_2: byte "' has no binding for active ABI '", 0
.epu_3: byte "'", 0

align 4
// err_pin_unmapped_for(arg0=file, arg1=line, arg2=pin_name, arg3=abi)
err_pin_unmapped_for:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let file @ abi.s0, line @ abi.s1, pname @ abi.s2, target_abi @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(msg: u8[192]), align 16
			file = a0
			line = a1
			pname = a2
			target_abi = a3
			t0 = mem64[state + sapphire.ST_ABI]
			if target_abi == t0 then
				invoke err_pin_unmapped
			else
				addr_stack @a0, frame.msg
				addr_stack @a1, frame.msg + 188
				addr.near @a2, .f_1
				invoke pin_buf_app
				a0 := r0
				addr_stack @a1, frame.msg + 188
				a2 = pname
				invoke pin_buf_app
				a0 := r0
				addr_stack @a1, frame.msg + 188
				addr.near @a2, .f_2
				invoke pin_buf_app
				pname = r0
				a0 = target_abi
				invoke abi_canon_name
				a2 = r0
				a0 = pname
				addr_stack @a1, frame.msg + 188
				invoke pin_buf_app
				a0 := r0
				addr_stack @a1, frame.msg + 188
				addr.near @a2, .f_3
				invoke pin_buf_app
				a0 = file
				a1 = line
				addr_stack @a2, frame.msg
				invoke sys.diag_err
			end
		end
		ret
	end
.f_1: byte "pin '", 0
.f_2: byte "' has no binding for portable ABI '", 0
.f_3: byte "'", 0

align 4
// err_pin_reserved(arg0=file, arg1=line, arg2=reg_num, arg3=role_or_0, arg4=pin_name)
err_pin_reserved:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let r0 @ abi.ret0
		let file @ abi.s0
		let line @ abi.s1
		let rnum @ abi.s2
		let role @ abi.s3
		let pname @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(msg: u8[192], cur_p: u64), align 16
			file = a0
			line = a1
			rnum = a2
			role = a3
			pname = a4
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epr_1
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[state + sapphire.ST_ABI]
			a1 = rnum
			invoke abi_phys_reg_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 188
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			if role ~= 0 then
				a0 := r0
				addr_stack @a1, frame.msg + 188
				addr.near @a2, .epr_role1
				invoke pin_buf_app
				a0 := r0
				addr_stack @a1, frame.msg + 188
				a2 = role
				invoke pin_buf_app
				a0 := r0
				addr_stack @a1, frame.msg + 188
				addr.near @a2, .epr_role2
				invoke pin_buf_app
				mem64[stack + frame.cur_p] = r0
			end
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epr_2
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epr_3
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[state + sapphire.ST_ABI]
			invoke abi_canon_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 188
			invoke pin_buf_app
			a0 = file
			a1 = line
			addr_stack @a2, frame.msg
			invoke sys.diag_err
		end
		ret
	end
.epr_1:     byte "register ", 0
.epr_role1: byte " (abi.", 0
.epr_role2: byte ")", 0
.epr_2:     byte " is reserved by pin '", 0
.epr_3:     byte "' on ", 0

align 4
// err_pin_reserved_for(arg0=file, arg1=line, arg2=reg_num, arg3=role_or_0, arg4=pin_name, arg5=abi)
err_pin_reserved_for:
	do
		let a5 @ abi.arg5, s_saved @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_saved = mem64[state + sapphire.ST_ABI]
			mem64[state + sapphire.ST_ABI] = a5
			invoke err_pin_reserved
			mem64[state + sapphire.ST_ABI] = s_saved
		end
		ret
	end

align 4
// err_pin_alias_conflict(arg0=file, arg1=line, arg2=name)
err_pin_alias_conflict:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let r0 @ abi.ret0
		let file @ abi.s0
		let line @ abi.s1
		let pname @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(msg: u8[192]), align 16
			file = a0
			line = a1
			pname = a2
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epac_1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 188
			addr.near @a2, .epac_2
			invoke pin_buf_app
			a0 = file
			a1 = line
			addr_stack @a2, frame.msg
			invoke sys.diag_err
		end
		ret
	end
.epac_1: byte "alias '", 0
.epac_2: byte "' conflicts with pinned register", 0

align 4
// parse_pin_decl(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=kw_line)
parse_pin_decl:
	do
		let a0 @ abi.arg0
		let a1 @ abi.arg1
		let a2 @ abi.arg2
		let a3 @ abi.arg3
		let a4 @ abi.arg4
		let r0 @ abi.ret0
		let r1 @ abi.ret1
		let t0 @ abi.t0
		let t1 @ abi.t1
		let toks @ abi.s0
		let ntoks @ abi.s1
		let pos_ptr @ abi.s2
		let file @ abi.s3
		let pname @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_regs: u64[sapphire.ABI_COUNT], kw_line: u64, pline: u64, count: u64, prof_s: u64, prof_line: u64, prof: u64, reg_s: u64, cur_p: u64, msg: u8[192]), align 16
			toks = a0
			ntoks = a1
			pos_ptr = a2
			file = a3
			mem64[stack + frame.kw_line] = a4

			// Reject inside a region block
			t0 = mem64[state + sapphire.ST_ACT_REG]
			if t0 >=s 0 then
				goto .ppd_err_reg
			end

			// Expect pin name (TOK_IDENT)
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_err_name_miss
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .ppd_err_name_miss
			end
			pname = mem64[r0 + sapphire.TK_TEXT]
			t1 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.pline] = t1
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			// Validate pin name: not directive, not ext keyword, not any-arch reg, not stack/frame
			a0 = pname
			invoke core.is_directive
			if r0 ~= 0 then
				goto .ppd_err_bad_name
			end
			a0 = pname
			invoke ext.is_syntax_word
			if r0 ~= 0 then
				goto .ppd_err_bad_name
			end
			a0 = pname
			invoke ext.is_any_arch_reg
			if r0 ~= 0 then
				goto .ppd_err_bad_name
			end
			a0 = pname
			addr.near @a1, .ppd_s_stack
			invoke sys.streq
			if r0 ~= 0 then
				goto .ppd_err_bad_name
			end
			a0 = pname
			addr.near @a1, .ppd_s_frame
			invoke sys.streq
			if r0 ~= 0 then
				goto .ppd_err_bad_name
			end

			// Check duplicate pin name
			a0 = pname
			invoke pin_find
			if r0 ~= 0 then
				goto .ppd_err_dup_name
			end

			// Expect '@'
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_err_at
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_AT then
				goto .ppd_err_at
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			addr_stack @a0, frame.tmp_regs
			t0 = -1
			t1 = 0
			while t1 <u sapphire.ABI_COUNT do
				mem64[a0 + t1 * 8] = t0
				t1 += 1
			end
			t0 = 0
			mem64[stack + frame.count] = t0

			.ppd_entry_lp:
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_err_expect_pair
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .ppd_err_expect_pair
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.prof_s] = t0
			t1 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.prof_line] = t1
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			// Lookup concrete ABI profile
			a0 = mem64[stack + frame.prof_s]
			invoke sapphire.lookup_abi_tag
			if r0 <s 1 then
				goto .ppd_err_prof
			end
			if r0 >s sapphire.ABI_COUNT then
				goto .ppd_err_prof
			end
			mem64[stack + frame.prof] = r0

			// Check duplicate profile in this pin
			t0 = r0
			t0 -= 1
			addr_stack @t1, frame.tmp_regs
			a0 = mem64[t1 + t0 * 8]
			if a0 >=s 0 then
				goto .ppd_err_dup_prof
			end

			// Expect ':'
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_err_colon
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_COLON then
				goto .ppd_err_colon
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			// Expect register ident
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_err_reg_miss
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_IDENT then
				goto .ppd_err_reg_miss
			end
			t0 = mem64[r0 + sapphire.TK_TEXT]
			mem64[stack + frame.reg_s] = t0
			t1 = mem64[r0 + sapphire.TK_LINE]
			mem64[stack + frame.prof_line] = t1
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0

			a0 = mem64[stack + frame.prof]
			invoke sapphire.abi_profile
			mem64[stack + frame.cur_p] = r0
			t0 = mem64[r0 + sapphire.AP_ARCH]
			if t0 == sapphire.ARCH_X86 then
				a0 = mem64[stack + frame.reg_s]
				invoke x86_enc.parse_reg
				t0 = mem64[stack + frame.cur_p]
				t0 = mem64[t0 + sapphire.AP_WORD]
				if t0 == 4 then
					if r0 ~= x86_enc.XR_GP32 then
						goto .ppd_err_not_pres
					end
				elseif r0 ~= x86_enc.XR_GP64 then
					goto .ppd_err_not_pres
				end
			else
				a0 = mem64[stack + frame.reg_s]
				invoke a64_enc.parse_reg
				if r0 ~= a64_enc.RCLS_X then
					goto .ppd_err_not_pres
				end
			end
			a3 = r1
			t1 = mem64[stack + frame.cur_p]
			t1 = mem64[t1 + sapphire.AP_SAVED_GP]
			// a3 = rnum, t1 = callee_saved_gp mask
			if_arch aarch64
				mov @t0, 1
				lsl @t0, @t0, @a3
			elseif_arch x86
				mov @t0, 1
				shl @t0, cl
			end
			t0 &= t1
			if t0 == 0 then
				goto .ppd_err_not_pres
			end
			mem64[stack + frame.reg_s] = a3     // reuse reg_s slot for rnum

			// Check if another pin already pinned (prof, rnum)
			a0 = mem64[stack + frame.prof]
			a1 = a3
			invoke pin_find_by_reg
			if r0 ~= 0 then
				goto .ppd_err_dup_reg
			end

			// Store tmp_regs[prof - 1] = rnum
			t0 = mem64[stack + frame.prof]
			t0 -= 1
			addr_stack @t1, frame.tmp_regs
			a0 = mem64[stack + frame.reg_s]
			mem64[t1 + t0 * 8] = a0
			t0 = mem64[stack + frame.count]
			t0 += 1
			mem64[stack + frame.count] = t0

			// Check comma for next entry
			t0 = mem64[pos_ptr]
			if t0 >=s ntoks then
				goto .ppd_commit
			end
			a0 = toks
			a1 = t0
			invoke lexer.tok_ptr
			t1 = mem64[r0 + sapphire.TK_KIND]
			if t1 ~= sapphire.TOK_COMMA then
				goto .ppd_commit
			end
			t0 = mem64[pos_ptr]
			t0 += 1
			mem64[pos_ptr] = t0
			goto .ppd_entry_lp

			.ppd_commit:
			a0 = toks
			a1 = ntoks
			a2 = pos_ptr
			a3 = file
			invoke core.expect_eol

			t0 = mem64[state + sapphire.ST_PINS]
			if t0 == 0 then
				a0 = MAX_PINS * PIN_SIZE
				invoke sys.alloc
				t0 = r0
				mem64[state + sapphire.ST_PINS] = t0
			end
			t1 = mem64[state + sapphire.ST_PIN_LEN]
			if t1 >=s MAX_PINS then
				goto .ppd_ret
			end
			a0 = PIN_SIZE
			a0 *= t1
			a0 += t0
			mem64[a0 + PIN_NAME] = pname
			addr_stack @a1, frame.tmp_regs
			a2 = a0
			a2 += PIN_REGS
			a3 = 0
			while a3 <u sapphire.ABI_COUNT do
				t0 = mem64[a1 + a3 * 8]
				mem64[a2 + a3 * 8] = t0
				a3 += 1
			end
			a1 = mem64[stack + frame.pline]
			mem64[a0 + PIN_LINE] = a1
			t1 += 1
			mem64[state + sapphire.ST_PIN_LEN] = t1
			goto .ppd_ret

			.ppd_err_reg:
			a0 = file
			a1 = mem64[stack + frame.kw_line]
			addr.near @a2, .m_ppd_reg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_name_miss:
			a0 = file
			a1 = mem64[stack + frame.kw_line]
			addr.near @a2, .m_ppd_name
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_bad_name:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_badn1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.pline]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_dup_name:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_dupn1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.pline]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_at:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_at1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.pline]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_expect_pair:
			a0 = file
			a1 = mem64[stack + frame.pline]
			addr.near @a2, .m_ppd_pair
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_prof:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_prof1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = mem64[stack + frame.prof_s]
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_prof2
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_dup_prof:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_dupp1
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[stack + frame.prof]
			invoke abi_canon_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 184
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_dupp2
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_colon:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_col1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = mem64[stack + frame.prof_s]
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_prof2
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_reg_miss:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_rmis1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = mem64[stack + frame.prof_s]
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_rmis2
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_not_pres:
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_np1
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = mem64[stack + frame.reg_s]
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_np2
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[stack + frame.prof]
			invoke abi_canon_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 184
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			goto .ppd_skip
			.ppd_err_dup_reg:
			// r0 = existing PinRec*
			pname = mem64[r0 + PIN_NAME]
			addr_stack @a0, frame.msg
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_np1
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[stack + frame.prof]
			a1 = mem64[stack + frame.reg_s]
			invoke abi_phys_reg_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 184
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_dupr2
			invoke pin_buf_app
			mem64[stack + frame.cur_p] = r0
			a0 = mem64[stack + frame.prof]
			invoke abi_canon_name
			a2 = r0
			a0 = mem64[stack + frame.cur_p]
			addr_stack @a1, frame.msg + 184
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_dupr3
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			a2 = pname
			invoke pin_buf_app
			a0 := r0
			addr_stack @a1, frame.msg + 184
			addr.near @a2, .m_ppd_q
			invoke pin_buf_app
			a0 = file
			a1 = mem64[stack + frame.prof_line]
			addr_stack @a2, frame.msg
			invoke sys.diag_err
			.ppd_skip:
			a0 = toks
			a1 = ntoks
			a2 = pos_ptr
			invoke core.skip_eol
			.ppd_ret:
		end
		ret
	end

.ppd_s_stack: byte "stack", 0
.ppd_s_frame: byte "frame", 0
.m_ppd_reg:   byte "'pin' is not allowed inside a 'region' block", 0
.m_ppd_name:  byte "expected pin name after 'pin'", 0
.m_ppd_badn1: byte "invalid pin name '", 0
.m_ppd_dupn1: byte "duplicate pin name '", 0
.m_ppd_at1:   byte "expected '@' after pin name '", 0
.m_ppd_pair:  byte "expected '<profile>:<reg>' in 'pin'", 0
.m_ppd_prof1: byte "unknown ABI profile '", 0
.m_ppd_prof2: byte "' in 'pin'", 0
.m_ppd_dupp1: byte "duplicate profile '", 0
.m_ppd_dupp2: byte "' in 'pin ", 0
.m_ppd_col1:  byte "expected ':' after profile '", 0
.m_ppd_rmis1: byte "expected register name after '", 0
.m_ppd_rmis2: byte ":' in 'pin'", 0
.m_ppd_np1:   byte "register '", 0
.m_ppd_np2:   byte "' is not a preserved GP register for profile '", 0
.m_ppd_dupr2: byte "' on '", 0
.m_ppd_dupr3: byte "' is already pinned by '", 0
.m_ppd_q:     byte "'", 0

align 4
// Bind command-line pins from the profile's saved register map. The CLI
// default is the highest available saved register, descending by slot.
contract _inject_pin
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end
_inject_pin:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let pname @ abi.s0, entry @ abi.s1, slot @ abi.s2, id @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pname = a0
			invoke pin_find
			if r0 ~= 0 then
				goto .done
			end
			slot = mem64[state + sapphire.ST_PIN_LEN]
			if slot >=u MAX_PINS then
				goto .done
			end
			entry = mem64[state + sapphire.ST_PINS]
			if entry == 0 then
				a0 = MAX_PINS * PIN_SIZE
				invoke sys.alloc
				entry = r0
				mem64[state + sapphire.ST_PINS] = entry
			end
			t0 = PIN_SIZE
			t0 *= slot
			entry += t0
			mem64[entry + PIN_NAME] = pname
			t0 = 0
			mem64[entry + PIN_LINE] = t0
			id = 1
			while id <=u sapphire.ABI_COUNT do
				a0 = id
				invoke sapphire.abi_profile
				t0 = mem64[r0 + sapphire.AP_ROLES]
				t0 += r0
				t1 = smem8[t0 + sapphire.AR_DEFAULT_PIN]
				t0:32 = mem8[t0 + sapphire.AR_PIN_COUNT]
				if slot <u t0 then
					t1 -= slot
				end
				mem64[entry + id * 8] = t1
				id += 1
			end
			slot += 1
			mem64[state + sapphire.ST_PIN_LEN] = slot
			.done:
		end
		ret
	end

inject_cli_pins:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, count @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			movi @t1, sapphire.ADVF_STD_PIN
			t0 &= t1
			if t0 ~= 0 then
				addr.near @a0, .s_pin_rt
				invoke _inject_pin
			end
			count = mem64[state + sapphire.ST_CLI_PIN_LEN]
			idx = 0
			while idx <u count do
				t0 = mem64[state + sapphire.ST_CLI_PINS]
				a0 = mem64[t0 + idx * 8]
				invoke _inject_pin
				idx += 1
			end
		end
		ret
	end
.s_pin_rt: byte "rt", 0

align 4
// ct_ht_insert(arg0=ct_idx) — inserts ST_CONTRACTS[ct_idx] into ST_CT_HT (grows geometrically, 0 caps)
ct_ht_insert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_idx @ abi.s0, s_ht @ abi.s1, s_mask @ abi.s2, s_arr @ abi.s3, s_i @ abi.s4
		t0 = mem64[state + sapphire.ST_OUT_BUF]
		if t0 == 0 then
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64), align 16
			s_idx = a0
			s_arr = mem64[state + sapphire.ST_CONTRACTS]
			s_ht = mem64[state + sapphire.ST_CT_HT]
			s_mask = mem64[state + sapphire.ST_CT_HT_MASK]
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if s_ht == 0 then
				movi @a0, 512 * 4
				invoke sys.alloc
				s_ht = r0
				movi @s_mask, 511
				mem64[state + sapphire.ST_CT_HT] = s_ht
				mem64[state + sapphire.ST_CT_HT_MASK] = s_mask
				// Reindex any pre-existing contracts 0..s_idx in order
				s_i = 0
				t0 = s_idx
				t0 += 1
				mem64[stack + frame.cnt] = t0
				goto .chi_rehash
			end
			t1 = t0
			t1 <<= 1
			if t1 >=u s_mask then
				t1 = s_mask
				t1 += 1
				t1 <<= 1
				a0 = t1
				a0 <<= 2
				s_mask = t1
				s_mask -= 1
				mem64[stack + frame.cnt] = t0
				invoke sys.alloc
				s_ht = r0
				mem64[state + sapphire.ST_CT_HT] = s_ht
				mem64[state + sapphire.ST_CT_HT_MASK] = s_mask
				s_i = 0
				.chi_rehash:
				a3 = mem64[stack + frame.cnt]
				while s_i <u a3 do
					a0 = sapphire.CT_SIZE
					a0 *= s_i
					a0 += s_arr
					t0 = mem64[a0 + sapphire.CT_MOD]
					a1 = mem64[a0 + sapphire.CT_NAME]
					a0 = t0
					invoke core.sym_hash
					a2 = r0
					a2 &= s_mask
					.chi_rhp:
					t0:32 = mem32[s_ht + a2 * 4]
					if t0:32 ~= 0 then
						a2 += 1
						a2 &= s_mask
						goto .chi_rhp
					end
					t0 = s_i
					t0 += 1
					mem32[s_ht + a2 * 4] = t0:32
					s_i += 1
					a3 = mem64[stack + frame.cnt]
				end
				goto .chi_done
			end
			// Fast path: insert single s_idx into existing s_ht
			a0 = sapphire.CT_SIZE
			a0 *= s_idx
			a0 += s_arr
			t0 = mem64[a0 + sapphire.CT_MOD]
			a1 = mem64[a0 + sapphire.CT_NAME]
			a0 = t0
			invoke core.sym_hash
			a2 = r0
			a2 &= s_mask
			.chi_p:
			t0:32 = mem32[s_ht + a2 * 4]
			if t0:32 ~= 0 then
				a2 += 1
				a2 &= s_mask
				goto .chi_p
			end
			t0 = s_idx
			t0 += 1
			mem32[s_ht + a2 * 4] = t0:32
			.chi_done:
		end
		ret
	end

align 4
// ct_ht_lookup(arg0=mod_idx, arg1=name) -> ret0=ContractDecl* or 0 (O(1) leaf; requires ST_CT_HT != 0)
ct_ht_lookup:
	do
		let mod @ abi.arg0, name @ abi.arg1, hash @ abi.arg2, ht @ abi.arg3
		let mask @ abi.arg4, cur @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		assert_distinct mod, hash
		assert_distinct name, hash
		// Match core.sym_hash (page-safe address-independent 8-byte SWAR hash)
		cur = name
		movi @hash, 0x811c9dc5
		hash:32 ~= mod:32
		movi @t1, 0x9e3779b185ebca87
		hash *= t1
		.chl_words:
		t1 = cur
		t1 &= 4095
		if t1 >u 4088 then
			mask = 0
			t0 = 0
			repeat
				t1:32 = mem8[cur + t0]
				if t1 == 0 then
					repeat
						mask >>= 8
						t0 += 1
					until t0 == 8
					goto .chl_tail
				end
				mask >>= 8
				t1 <<= 56
				mask |= t1
				t0 += 1
			until t0 == 8
		else
			mask = mem64[cur]
			t0 = mask
			movi @t1, 0x0101010101010101
			t0 -= t1
			t1 = mask
			t1 = ~t1
			t0 &= t1
			movi @t1, 0x8080808080808080
			t0 &= t1
			if t0 ~= 0 then
				t1 = t0
				t1 -= 1
				t1 ~= t0
				t1 >>= 8
				mask &= t1
				goto .chl_tail
			end
		end
		hash ~= mask
		movi @t1, 0x9e3779b185ebca87
		hash *= t1
		cur += 8
		goto .chl_words
		.chl_tail:
		movi @t1, 0x9e3779b185ebca87
		hash ~= mask
		hash *= t1
		t1 = hash
		t1 >>= 32
		hash:32 ~= t1:32
		ht = mem64[state + sapphire.ST_CT_HT]
		mask = mem64[state + sapphire.ST_CT_HT_MASK]
		hash &= mask
		.chl_probe:
		t0:32 = mem32[ht + hash * 4]
		if t0:32 == 0 then
			res = 0
			ret
		end
		t0 -= 1
		cur = sapphire.CT_SIZE
		cur *= t0
		t1 = mem64[state + sapphire.ST_CONTRACTS]
		cur += t1
		t0 = mem64[cur + sapphire.CT_MOD]
		if t0 == mod then
			t0 = mem64[cur + sapphire.CT_NAME]
			if t0 == name then
				res = cur
				ret
			end
			t1 = name
			.chl_eq:
			ht:32 = mem8[t0]
			mask:32 = mem8[t1]
			if ht:32 ~= mask:32 then
				ht = mem64[state + sapphire.ST_CT_HT]
				mask = mem64[state + sapphire.ST_CT_HT_MASK]
				goto .chl_nx
			end
			if ht:32 == 0 then
				res = cur
				ret
			end
			t0 += 1
			t1 += 1
			goto .chl_eq
		end
		.chl_nx:
		hash += 1
		hash &= mask
		goto .chl_probe
	end
