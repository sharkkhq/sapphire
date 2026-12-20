// Sapphire Formal Verification — Cross-ABI & Optimizer Equivalence Prover
// Implements `sapphire prove --equiv --target <abiA>,<abiB> <file>` and
// `sapphire prove --opt-equiv <safe|max> [--target ...] <file>`.
// 100% portable across sysv_x64, aapcs64, and darwin_a64; zero artificial limits.

VE_PST_PROVEN    = 0
VE_PST_VIOLATED  = 1
VE_PST_UNPROVEN  = 2
VE_PST_OK_SENTINEL = 3

VE_SOLVE_UNSAT   = 0
VE_SOLVE_SAT     = 1
VE_SOLVE_UNKNOWN = 2

VE_MODE_EQUIV    = 0
VE_MODE_OPT      = 1

// ============================================================================
// Structs
// ============================================================================

struct SideArgs
	cd:        u64   // ContractDecl*
	ct_idx:    u64   // contract index in current state
	arch:      u64   // sapphire.ARCH_*
	abi:       u64   // sapphire.ABI_*
	nregs:     u64   // 16 or 32
	sp_reg:    u64   // 4 or 31
	sym2stmt:  u64   // u64[sym_len]
	sb:        u64   // StrBuf*
	next_id:   u64   // starting SSA id
	side:      u64   // 0 = Side A, 1 = Side B
	same_isa:  u64   // 1 = opt-equiv (same ABI both sides)
	active_in: u64   // bitmask of active canonical slots 0..5 (args) and 6 (pin0)
	out:       u64   // SideOut*
end
assert SideArgs.SIZE == 104

struct SideOut
	ret0_id:       u64   // SSA t_<id> for canonical abi.ret0
	ret1_id:       u64   // SSA t_<id> for canonical abi.ret1
	mem_ver:       u64   // final merged mem_<ver>
	next_id:       u64   // SSA next id after execution
	regs:          u64[32] // final merged SSA version per physical GP reg
	flags:         u64[4]  // final flag versions (informational)
	has_stk_wr:    u64   // 1 if any stack-relative write occurred
	has_nonstk_wr: u64   // 1 if any non-stack write occurred
	detail:        u64   // error reason C string (0 = success)
	fail_line:     u64   // failing source line (0 = none)
	reach_id:      u64   // merged exit reachability pc_<id> (0 = unconditional true)
end
assert SideOut.SIZE == 360

struct EquivJob
	mod_name:    u64
	sym_name:    u64
	ct_idx_a:    u64
	ct_idx_b:    u64
	abi_a:       u64
	abi_b:       u64
	arch_a:      u64
	arch_b:      u64
	nregs_a:     u64
	nregs_b:     u64
	sp_reg_a:    u64
	sp_reg_b:    u64
	in_mask_a:   u64
	out_mask_a:  u64
	in_mask_b:   u64
	out_mask_b:  u64
	ct_flags_a:  u64
	ct_flags_b:  u64
	active_in:   u64
	same_isa:    u64
	smt:         u8[verify_expr.StrBuf.SIZE]
	out_a:       u8[SideOut.SIZE]
	out_b:       u8[SideOut.SIZE]
	status:      u64
	detail:      u64
	cex:         u64
	fail_line:   u64
	target_name: u64
	solver_proc: u64
end
assert EquivJob.SIZE == 952

// ============================================================================
// Contracts
// ============================================================================

contract _ve_bit_test
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ve_abi_arg_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ve_abi_pin_reg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ve_abi_slot_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ve_abi_ret_reg
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ve_abi_cs_mask
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _ve_emit_declare_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_declare_arg
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_declare_named64
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_declare_flag
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_define_reg_arg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_define_reg_sp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_define_reg_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_define_flag_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_tmp_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_eq_tmp
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_eq_mem
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_eq_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_disjoint_assert
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_emit_preconditions
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_merge_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_merge_mem
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_merge_flag
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_merge_reach
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_sym_exec_side
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_only_matches
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ve_find_contract_by_mod_name
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _ve_fill_sideargs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _ve_assemble_side
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_format_cex
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_extract_cex
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_build_and_solve
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _ve_report_job
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_equiv_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_opt_equiv_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// ABI Register-Role Helpers
// ============================================================================

align 4
// _ve_bit_test(arg0=mask, arg1=bit) -> ret0=(mask >> bit) & 1
_ve_bit_test:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = a1
			while t0 >u 0 do
				a0 >>= 1
				t0 -= 1
			end
			a0 &= 1
			r0 := a0
		end
		ret
	end

align 4
// _ve_abi_arg_reg(arg0=abi, arg1=slot 0..5) -> ret0=physical GP reg or -1
_ve_abi_arg_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = a0
			if t0 == sapphire.ABI_SYSV_X64 then
				goto .ve_arg_x64
			end
			if t0 == sapphire.ABI_DARWIN_X64 then
				goto .ve_arg_x64
			end
			if t0 == sapphire.ABI_WIN64_X64 then
				if a1 >=u 4 then
					r0 = -1
					goto .ve_arg_ret
				end
				addr.near @t1, .ve_arg_w64
				t0 = a1
				t0 <<= 3
				t1 += t0
				r0 = mem64[t1]
				goto .ve_arg_ret
			end
			if t0 == sapphire.ABI_AAPCS64 then
				goto .ve_arg_a64
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				goto .ve_arg_a64
			end
			if t0 == sapphire.ABI_DARWIN_A64 then
				goto .ve_arg_a64
			end
			r0 = -1
			goto .ve_arg_ret
			.ve_arg_a64:
			if a1 >=u 6 then
				r0 = -1
			else
				r0 = a1
			end
			goto .ve_arg_ret
			.ve_arg_x64:
			if a1 >=u 6 then
				r0 = -1
				goto .ve_arg_ret
			end
			addr.near @t1, .ve_arg_tbl_x64
			t0 = a1
			t0 <<= 3
			t1 += t0
			r0 = mem64[t1]
			.ve_arg_ret:
		end
		ret
	end
.ve_arg_tbl_x64:
	qword 7, 6, 2, 1, 8, 9
.ve_arg_w64:
	qword 1, 2, 8, 9

align 4
// _ve_abi_pin_reg(arg0=abi) -> ret0=physical GP reg reserved for canonical pin0 (r15/x28) or -1
_ve_abi_pin_reg:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = a0
			if t0 == sapphire.ABI_SYSV_X64 then
				r0 = 15
				goto .ve_pin_ret
			end
			if t0 == sapphire.ABI_WIN64_X64 then
				r0 = 15
				goto .ve_pin_ret
			end
			if t0 == sapphire.ABI_DARWIN_X64 then
				r0 = 15
				goto .ve_pin_ret
			end
			if t0 == sapphire.ABI_AAPCS64 then
				r0 = 28
				goto .ve_pin_ret
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				r0 = 28
				goto .ve_pin_ret
			end
			if t0 == sapphire.ABI_DARWIN_A64 then
				r0 = 28
				goto .ve_pin_ret
			end
			r0 = -1
			.ve_pin_ret:
		end
		ret
	end

align 4
// _ve_abi_slot_reg(arg0=abi, arg1=slot 0..6) -> physical GP reg or -1 (slot 6 = canonical pin0)
_ve_abi_slot_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			if a1 >=u 6 then
				if a1 == 6 then
					invoke _ve_abi_pin_reg
					goto .ve_slot_ret
				end
				r0 = -1
				goto .ve_slot_ret
			end
			invoke _ve_abi_arg_reg
			.ve_slot_ret:
		end
		ret
	end

align 4
// _ve_abi_ret_reg(arg0=abi, arg1=which(0=ret0,1=ret1)) -> ret0=phys reg
_ve_abi_ret_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = a0
			if t0 == sapphire.ABI_AAPCS64 then
				if a1 == 0 then
					r0 = 0
				else
					r0 = 1
				end
				goto .ve_rr_ret
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				if a1 == 0 then
					r0 = 0
				else
					r0 = 1
				end
				goto .ve_rr_ret
			end
			if t0 == sapphire.ABI_DARWIN_A64 then
				if a1 == 0 then
					r0 = 0
				else
					r0 = 1
				end
				goto .ve_rr_ret
			end
			if a1 == 0 then
				r0 = 0
			else
				r0 = 2
			end
			.ve_rr_ret:
		end
		ret
	end

align 4
// _ve_abi_cs_mask(arg0=abi) -> ret0=callee-saved GP mask
_ve_abi_cs_mask:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = a0
			if t0 == sapphire.ABI_WIN64_X64 then
				movi @r0, 0xF0E8
				goto .ve_cs_ret
			end
			if t0 == sapphire.ABI_SYSV_X64 then
				movi @r0, 0xF028
				goto .ve_cs_ret
			end
			if t0 == sapphire.ABI_DARWIN_X64 then
				movi @r0, 0xF028
				goto .ve_cs_ret
			end
			if t0 == sapphire.ABI_AAPCS64 then
				movi @r0, 0x1FF80000
				goto .ve_cs_ret
			end
			if t0 == sapphire.ABI_WIN64_A64 then
				movi @r0, 0x1FF80000
				goto .ve_cs_ret
			end
			if t0 == sapphire.ABI_DARWIN_A64 then
				movi @r0, 0x1FF80000
				goto .ve_cs_ret
			end
			r0 = 0
			.ve_cs_ret:
		end
		ret
	end

// ============================================================================
// SMT-LIB2 Emission Helpers
// ============================================================================

align 4
// _ve_emit_declare_reg(arg0=sb*, arg1=reg, arg2=ver)
_ve_emit_declare_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let s_sb @ abi.s0, s_reg @ abi.s1, s_ver @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_sb = a0
			s_reg = a1
			s_ver = a2
			a0 = s_sb
			addr.near @a1, ve_s_decl_reg_p
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_bv64_close
			invoke verify_expr.sb_puts
		end
		ret
	end
ve_s_decl_reg_p:  byte "(declare-const ", 0
ve_s_bv64_close:  byte " (_ BitVec 64))\n", 0

align 4
// _ve_emit_declare_arg(arg0=sb*, arg1=slot)
_ve_emit_declare_arg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let s_sb @ abi.s0, s_slot @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_sb = a0
			s_slot = a1
			a0 = s_sb
			addr.near @a1, .ve_darg_p
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_slot
			invoke verify_expr.sb_put_u64
			a0 = s_sb
			addr.near @a1, ve_s_bv64_close
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_darg_p:      byte "(declare-const arg_", 0

align 4
// _ve_emit_declare_named64(arg0=sb*, arg1=name_cstr)
_ve_emit_declare_named64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let s_sb @ abi.s0, s_name @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_sb = a0
			s_name = a1
			a0 = s_sb
			addr.near @a1, .ve_dn64_p
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_name
			invoke verify_expr.sb_puts
			a0 = s_sb
			addr.near @a1, ve_s_bv64_close
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_dn64_p:      byte "(declare-const ", 0

align 4
// _ve_emit_declare_flag(arg0=sb*, arg1=pfx_cstr, arg2=ver)
_ve_emit_declare_flag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let s_sb @ abi.s0, s_pfx @ abi.s1, s_ver @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_sb = a0
			s_pfx = a1
			s_ver = a2
			a0 = s_sb
			addr.near @a1, ve_s_decl_reg_p
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_pfx
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_ver
			invoke verify_expr.sb_put_u64
			a0 = s_sb
			addr.near @a1, .ve_bool_close
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_bool_close:  byte " Bool)\n", 0

align 4
// _ve_emit_define_reg_arg(arg0=sb*, arg1=reg, arg2=ver, arg3=slot)
_ve_emit_define_reg_arg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_sb @ abi.s0, s_reg @ abi.s1, s_ver @ abi.s2, s_slot @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sb = a0
			s_reg = a1
			s_ver = a2
			s_slot = a3
			a0 = s_sb
			addr.near @a1, ve_s_def_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_bv64_eq
			invoke verify_expr.sb_puts
			if s_slot == 6 then
				a0 = s_sb
				addr.near @a1, ve_s_pin0
				invoke verify_expr.sb_puts
			else
				a0 = s_sb
				addr.near @a1, ve_s_arg_pref
				invoke verify_expr.sb_puts
				a0 = s_sb
				a1 = s_slot
				invoke verify_expr.sb_put_u64
			end
			a0 = s_sb
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end
ve_s_def_open:    byte "(define-fun ", 0
ve_s_bv64_eq:     byte " () (_ BitVec 64) ", 0
ve_s_arg_pref:    byte "arg_", 0
ve_s_pin0:        byte "pin0", 0
ve_s_close_nl:    byte ")\n", 0

align 4
// _ve_emit_define_reg_sp(arg0=sb*, arg1=reg, arg2=ver, arg3=sp_cstr)
_ve_emit_define_reg_sp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_sb @ abi.s0, s_reg @ abi.s1, s_ver @ abi.s2, s_sp @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sb = a0
			s_reg = a1
			s_ver = a2
			s_sp = a3
			a0 = s_sb
			addr.near @a1, ve_s_def_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_bv64_eq
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_sp
			invoke verify_expr.sb_puts
			a0 = s_sb
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end

align 4
// _ve_emit_define_reg_reg(arg0=sb*, arg1=reg, arg2=ver, arg3=canon_reg, arg4=canon_ver)
_ve_emit_define_reg_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let s_sb @ abi.s0, s_reg @ abi.s1, s_ver @ abi.s2, s_cr @ abi.s3, s_cv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_sb = a0
			s_reg = a1
			s_ver = a2
			s_cr = a3
			s_cv = a4
			a0 = s_sb
			addr.near @a1, ve_s_def_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_bv64_eq
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_cr
			a2 = s_cv
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end

align 4
// _ve_emit_define_flag_eq(arg0=sb*, arg1=pfx_cstr, arg2=ver, arg3=canon_cstr)
_ve_emit_define_flag_eq:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_sb @ abi.s0, s_pfx @ abi.s1, s_ver @ abi.s2, s_can @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sb = a0
			s_pfx = a1
			s_ver = a2
			s_can = a3
			a0 = s_sb
			addr.near @a1, ve_s_def_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_pfx
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_ver
			invoke verify_expr.sb_put_u64
			a0 = s_sb
			addr.near @a1, .ve_bool_eq
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_can
			invoke verify_expr.sb_puts
			a0 = s_sb
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_bool_eq:     byte " () Bool ", 0

align 4
// _ve_emit_tmp_reg(arg0=sb*, arg1=tmp_id, arg2=reg, arg3=ver)
_ve_emit_tmp_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_sb @ abi.s0, s_tid @ abi.s1, s_reg @ abi.s2, s_ver @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sb = a0
			s_tid = a1
			s_reg = a2
			s_ver = a3
			a0 = s_sb
			addr.near @a1, .ve_def_tmp_p
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_tid
			invoke verify_expr.sb_put_u64
			a0 = s_sb
			addr.near @a1, ve_s_bv64_eq
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_def_tmp_p:   byte "(define-fun t_", 0

align 4
// _ve_emit_eq_tmp(arg0=sb*, arg1=tmpA, arg2=tmpB)
_ve_emit_eq_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let s_sb @ abi.s0, s_ta @ abi.s1, s_tb @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_sb = a0
			s_ta = a1
			s_tb = a2
			a0 = s_sb
			addr.near @a1, ve_s_eq_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_ta
			invoke verify_isa._put_tmp
			a0 = s_sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = s_sb
			a1 = s_tb
			invoke verify_isa._put_tmp
			a0 = s_sb
			a1 = ')'
			invoke verify_expr.sb_putc
		end
		ret
	end
ve_s_eq_open:     byte " (= ", 0

align 4
// _ve_emit_eq_mem(arg0=sb*, arg1=verA, arg2=verB)
_ve_emit_eq_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let s_sb @ abi.s0, s_va @ abi.s1, s_vb @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_sb = a0
			s_va = a1
			s_vb = a2
			a0 = s_sb
			addr.near @a1, ve_s_eq_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_va
			invoke verify_expr.sb_put_mem_ssa
			a0 = s_sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = s_sb
			a1 = s_vb
			invoke verify_expr.sb_put_mem_ssa
			a0 = s_sb
			a1 = ')'
			invoke verify_expr.sb_putc
		end
		ret
	end

align 4
// _ve_emit_eq_reg(arg0=sb*, arg1=reg, arg2=verA, arg3=verB)
_ve_emit_eq_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let s_sb @ abi.s0, s_reg @ abi.s1, s_va @ abi.s2, s_vb @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_sb = a0
			s_reg = a1
			s_va = a2
			s_vb = a3
			a0 = s_sb
			addr.near @a1, ve_s_eq_open
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = s_reg
			a2 = s_va
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = s_sb
			a1 = s_reg
			a2 = s_vb
			invoke verify_expr.sb_put_reg_ssa
			a0 = s_sb
			a1 = ')'
			invoke verify_expr.sb_putc
		end
		ret
	end

align 4
// _ve_emit_disjoint_assert(arg0=sb*, arg1=DisjSpec*, arg2=EmitEnv*)
_ve_emit_disjoint_assert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let s_sb @ abi.s0, s_dj @ abi.s1, s_env @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(b1: u64, l1: u64, b2: u64, l2: u64), align 16
			s_sb = a0
			s_dj = a1
			s_env = a2
			t0 = mem64[s_dj + verify.DisjSpec.b1]
			mem64[stack + frame.b1] = t0
			t0 = mem64[s_dj + verify.DisjSpec.l1]
			mem64[stack + frame.l1] = t0
			t0 = mem64[s_dj + verify.DisjSpec.b2]
			mem64[stack + frame.b2] = t0
			t0 = mem64[s_dj + verify.DisjSpec.l2]
			mem64[stack + frame.l2] = t0
			a0 = s_sb
			addr.near @a1, .ve_dj1
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = mem64[stack + frame.b1]
			a2 = s_env
			invoke verify_expr.emit_smt_bv64
			a0 = s_sb
			addr.near @a1, .ve_dj2
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = mem64[stack + frame.l1]
			a2 = s_env
			invoke verify_expr.emit_smt_bv64
			a0 = s_sb
			addr.near @a1, .ve_dj3
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = mem64[stack + frame.b2]
			a2 = s_env
			invoke verify_expr.emit_smt_bv64
			a0 = s_sb
			addr.near @a1, .ve_dj4
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = mem64[stack + frame.l2]
			a2 = s_env
			invoke verify_expr.emit_smt_bv64
			a0 = s_sb
			addr.near @a1, .ve_dj5
			invoke verify_expr.sb_puts
		end
		ret
	end
.ve_dj1: byte "(assert (let ((_b1 ", 0
.ve_dj2: byte ") (_l1 ", 0
.ve_dj3: byte ") (_b2 ", 0
.ve_dj4: byte ") (_l2 ", 0
.ve_dj5: byte ")) (let ((_e1 (bvadd _b1 _l1)) (_e2 (bvadd _b2 _l2))) (and (bvuge _e1 _b1) (bvuge _e2 _b2) (or (= _l1 #x0000000000000000) (= _l2 #x0000000000000000) (bvule _e1 _b2) (bvule _e2 _b1))))))\n", 0

align 4
// _ve_emit_preconditions(arg0=ProveCtx*, arg1=sb*, arg2=IsaState*)
_ve_emit_preconditions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_pctx @ abi.s0, s_sb @ abi.s1, s_is @ abi.s2, s_i @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(env: u8[verify_expr.EmitEnv.SIZE]), align 16
			s_pctx = a0
			s_sb = a1
			s_is = a2
			addr_stack @t0, frame.env
			mem64[t0 + verify_expr.EmitEnv.cur_regs] = s_is
			mem64[t0 + verify_expr.EmitEnv.old_regs] = s_is
			t1 = 0
			mem64[t0 + verify_expr.EmitEnv.cur_mem] = t1
			mem64[t0 + verify_expr.EmitEnv.old_mem] = t1

			// Assert routine requires clauses
			s_i = 0
			.ve_pre_req_lp:
			t0 = mem64[s_pctx + verify.ProveCtx.req_len]
			if s_i >=u t0 then
				goto .ve_pre_req_dn
			end
			a0 = s_sb
			addr.near @a1, .ve_asrt_open
			invoke verify_expr.sb_puts
			t0 = mem64[s_pctx + verify.ProveCtx.req_arr]
			a1 = mem64[t0 + s_i * 8]
			a0 = s_sb
			addr_stack @a2, frame.env
			invoke verify_expr.emit_smt_bool
			a0 = s_sb
			addr.near @a1, .ve_asrt_close
			invoke verify_expr.sb_puts
			s_i += 1
			goto .ve_pre_req_lp
			.ve_pre_req_dn:

			// Assert disjoint clauses
			s_i = 0
			.ve_pre_dj_lp:
			t0 = mem64[s_pctx + verify.ProveCtx.dj_len]
			if s_i >=u t0 then
				goto .ve_pre_dj_dn
			end
			a1 = verify.DisjSpec.SIZE
			a1 *= s_i
			t0 = mem64[s_pctx + verify.ProveCtx.dj_arr]
			a1 += t0
			a0 = s_sb
			addr_stack @a2, frame.env
			invoke _ve_emit_disjoint_assert
			s_i += 1
			goto .ve_pre_dj_lp
			.ve_pre_dj_dn:
			r0 = 1
		end
		ret
	end
.ve_asrt_open:  byte "(assert ", 0
.ve_asrt_close: byte ")\n", 0

// ============================================================================
// Exit-State Phi Merging
// ============================================================================

align 4
// _ve_merge_reg(arg0=IsaState*, arg1=ProveCtx*, arg2=phys_reg) -> ret0=final SSA ver
_ve_merge_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_is @ abi.s0, s_pctx @ abi.s1, s_reg @ abi.s2, s_n @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(edges: u64, sb: u64, v0: u64, vi: u64, nver: u64, pc: u64, off: u64), align 16
			s_is = a0
			s_pctx = a1
			s_reg = a2
			t0 = mem64[s_pctx + verify.ProveCtx.exit_len]
			s_n = t0
			if s_n == 0 then
				r0 = 0
				goto .ve_mr_ret
			end
			t0 = mem64[s_pctx + verify.ProveCtx.exits]
			mem64[stack + frame.edges] = t0
			t0 = s_reg
			t0 <<= 3
			t0 += 8
			mem64[stack + frame.off] = t0
			t1 = mem64[stack + frame.edges]
			t1 += t0
			t1 = mem64[t1]
			mem64[stack + frame.v0] = t1
			if s_n == 1 then
				r0 = t1
				goto .ve_mr_ret
			end
			s_i = 1
			.ve_mr_chk_lp:
			if s_i >=u s_n then
				t1 = mem64[stack + frame.v0]
				r0 = t1
				goto .ve_mr_ret
			end
			t0 = verify.InEdge.SIZE
			t0 *= s_i
			t1 = mem64[stack + frame.edges]
			t0 += t1
			t1 = mem64[stack + frame.off]
			t0 += t1
			t1 = mem64[t0]
			t0 = mem64[stack + frame.v0]
			if t1 ~= t0 then
				goto .ve_mr_diff
			end
			s_i += 1
			goto .ve_mr_chk_lp
			.ve_mr_diff:
			t0 = mem64[s_is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			a0 = s_is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nver] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_mr_def_open
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = s_reg
			a2 = mem64[stack + frame.nver]
			invoke verify_expr.sb_put_reg_ssa
			a0 = mem64[stack + frame.sb]
			addr.near @a1, ve_s_bv64_eq
			invoke verify_expr.sb_puts
			s_i = 0
			.ve_mr_ite_lp:
			t0 = s_n
			t0 -= 1
			if s_i >=u t0 then
				goto .ve_mr_ite_last
			end
			t0 = verify.InEdge.SIZE
			t0 *= s_i
			t1 = mem64[stack + frame.edges]
			t0 += t1
			t1 = mem64[t0 + verify.InEdge.pc_id]
			mem64[stack + frame.pc] = t1
			t1 = mem64[stack + frame.off]
			t0 += t1
			t1 = mem64[t0]
			mem64[stack + frame.vi] = t1
			t0 = mem64[stack + frame.pc]
			a0 = mem64[stack + frame.sb]
			if t0 == 0 then
				addr.near @a1, ve_s_ite_true
				invoke verify_expr.sb_puts
			else
				addr.near @a1, ve_s_ite_pc
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.pc]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a0 = mem64[stack + frame.sb]
			a1 = s_reg
			a2 = mem64[stack + frame.vi]
			invoke verify_expr.sb_put_reg_ssa
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			s_i += 1
			goto .ve_mr_ite_lp
			.ve_mr_ite_last:
			t0 = s_n
			t0 -= 1
			t1 = verify.InEdge.SIZE
			t1 *= t0
			t0 = mem64[stack + frame.edges]
			t1 += t0
			t0 = mem64[stack + frame.off]
			t1 += t0
			t1 = mem64[t1]
			a0 = mem64[stack + frame.sb]
			a1 = s_reg
			a2 = t1
			invoke verify_expr.sb_put_reg_ssa
			t1 = s_n
			t1 -= 1
			mem64[stack + frame.vi] = t1
			.ve_mr_close_lp:
			t1 = mem64[stack + frame.vi]
			if t1 == 0 then
				goto .ve_mr_close_dn
			end
			a0 = mem64[stack + frame.sb]
			a1 = ')'
			invoke verify_expr.sb_putc
			t1 = mem64[stack + frame.vi]
			t1 -= 1
			mem64[stack + frame.vi] = t1
			goto .ve_mr_close_lp
			.ve_mr_close_dn:
			a0 = mem64[stack + frame.sb]
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
			r0 = mem64[stack + frame.nver]
			.ve_mr_ret:
		end
		ret
	end
.ve_mr_def_open: byte "(define-fun ", 0
ve_s_ite_true:    byte "(ite true ", 0
ve_s_ite_pc:      byte "(ite pc_", 0

align 4
// _ve_merge_mem(arg0=IsaState*, arg1=ProveCtx*) -> ret0=final mem_<ver>
_ve_merge_mem:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_is @ abi.s0, s_pctx @ abi.s1, s_n @ abi.s2, s_i @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(edges: u64, sb: u64, v0: u64, vi: u64, nver: u64, pc: u64), align 16
			s_is = a0
			s_pctx = a1
			t0 = mem64[s_pctx + verify.ProveCtx.exit_len]
			s_n = t0
			if s_n == 0 then
				r0 = 0
				goto .ve_mm_ret
			end
			t0 = mem64[s_pctx + verify.ProveCtx.exits]
			mem64[stack + frame.edges] = t0
			t1 = mem64[t0 + verify.InEdge.mem_ver]
			mem64[stack + frame.v0] = t1
			if s_n == 1 then
				r0 = t1
				goto .ve_mm_ret
			end
			s_i = 1
			.ve_mm_chk_lp:
			if s_i >=u s_n then
				t1 = mem64[stack + frame.v0]
				r0 = t1
				goto .ve_mm_ret
			end
			t1 = verify.InEdge.SIZE
			t1 *= s_i
			t0 = mem64[stack + frame.edges]
			t1 += t0
			t1 = mem64[t1 + verify.InEdge.mem_ver]
			t0 = mem64[stack + frame.v0]
			if t1 ~= t0 then
				goto .ve_mm_diff
			end
			s_i += 1
			goto .ve_mm_chk_lp
			.ve_mm_diff:
			t0 = mem64[s_is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			a0 = s_is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nver] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_mm_def_open
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.nver]
			invoke verify_expr.sb_put_mem_ssa
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_mm_arr
			invoke verify_expr.sb_puts
			s_i = 0
			.ve_mm_ite_lp:
			t0 = s_n
			t0 -= 1
			if s_i >=u t0 then
				goto .ve_mm_ite_last
			end
			t0 = verify.InEdge.SIZE
			t0 *= s_i
			t1 = mem64[stack + frame.edges]
			t0 += t1
			t1 = mem64[t0 + verify.InEdge.pc_id]
			mem64[stack + frame.pc] = t1
			t1 = mem64[t0 + verify.InEdge.mem_ver]
			mem64[stack + frame.vi] = t1
			t0 = mem64[stack + frame.pc]
			a0 = mem64[stack + frame.sb]
			if t0 == 0 then
				addr.near @a1, ve_s_ite_true
				invoke verify_expr.sb_puts
			else
				addr.near @a1, ve_s_ite_pc
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.pc]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.vi]
			invoke verify_expr.sb_put_mem_ssa
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			s_i += 1
			goto .ve_mm_ite_lp
			.ve_mm_ite_last:
			t0 = s_n
			t0 -= 1
			t1 = verify.InEdge.SIZE
			t1 *= t0
			t0 = mem64[stack + frame.edges]
			t1 += t0
			t1 = mem64[t1 + verify.InEdge.mem_ver]
			a0 = mem64[stack + frame.sb]
			a1 = t1
			invoke verify_expr.sb_put_mem_ssa
			t1 = s_n
			t1 -= 1
			mem64[stack + frame.vi] = t1
			.ve_mm_close_lp:
			t1 = mem64[stack + frame.vi]
			if t1 == 0 then
				goto .ve_mm_close_dn
			end
			a0 = mem64[stack + frame.sb]
			a1 = ')'
			invoke verify_expr.sb_putc
			t1 = mem64[stack + frame.vi]
			t1 -= 1
			mem64[stack + frame.vi] = t1
			goto .ve_mm_close_lp
			.ve_mm_close_dn:
			a0 = mem64[stack + frame.sb]
			addr.near @a1, ve_s_close_nl
			invoke verify_expr.sb_puts
			r0 = mem64[stack + frame.nver]
			.ve_mm_ret:
		end
		ret
	end
.ve_mm_def_open: byte "(define-fun ", 0
.ve_mm_arr:      byte " () (Array (_ BitVec 64) (_ BitVec 8)) ", 0

align 4
// _ve_merge_flag(arg0=ProveCtx*, arg1=IsaState*, arg2=flg_idx(0..3)) -> ret0=merged flag version
_ve_merge_flag:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_pctx @ abi.s0, s_is @ abi.s1, s_fi @ abi.s2, s_ex @ abi.s3, s_n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, off: u64, v0: u64, diff: u64, i: u64, nv: u64, pc: u64), align 16
			s_pctx = a0
			s_is = a1
			s_fi = a2
			s_ex = mem64[s_pctx + verify.ProveCtx.exits]
			s_n = mem64[s_pctx + verify.ProveCtx.exit_len]
			t0 = mem64[s_is + verify_isa.IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			t0 = s_fi
			t0 <<= 3
			t0 += verify.InEdge.flg_z
			mem64[stack + frame.off] = t0
			t1 = mem64[s_ex + t0]
			mem64[stack + frame.v0] = t1
			if s_n <=u 1 then
				r0 = t1
				goto .vmf_ret
			end
			t0 = 0
			mem64[stack + frame.diff] = t0
			t0 = 1
			mem64[stack + frame.i] = t0
			.vmf_chk:
			t0 = mem64[stack + frame.i]
			if t0 >=u s_n then
				goto .vmf_chk_dn
			end
			a0 = verify.InEdge.SIZE
			a0 *= t0
			a0 += s_ex
			t1 = mem64[stack + frame.off]
			t1 = mem64[a0 + t1]
			a1 = mem64[stack + frame.v0]
			if t1 ~= a1 then
				t0 = 1
				mem64[stack + frame.diff] = t0
				goto .vmf_chk_dn
			end
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .vmf_chk
			.vmf_chk_dn:
			t0 = mem64[stack + frame.diff]
			if t0 == 0 then
				r0 = mem64[stack + frame.v0]
				goto .vmf_ret
			end
			a0 = s_is
			match s_fi
				when 0 then
					addr.near @a1, .vmf_fz
				when 1 then
					addr.near @a1, .vmf_fn
				when 2 then
					addr.near @a1, .vmf_fc
				else
					addr.near @a1, .vmf_fv
			end
			invoke verify_isa._def_bool_open
			mem64[stack + frame.nv] = r0
			t0 = 0
			mem64[stack + frame.i] = t0
			.vmf_ite:
			t0 = mem64[stack + frame.i]
			t1 = s_n
			t1 -= 1
			if t0 >=u t1 then
				goto .vmf_last
			end
			a0 = verify.InEdge.SIZE
			a0 *= t0
			a0 += s_ex
			t1 = mem64[a0 + verify.InEdge.pc_id]
			mem64[stack + frame.pc] = t1
			t1 = mem64[stack + frame.off]
			t1 = mem64[a0 + t1]
			mem64[stack + frame.v0] = t1
			a0 = mem64[stack + frame.sb]
			t0 = mem64[stack + frame.pc]
			if t0 == 0 then
				addr.near @a1, .vmf_ite_t
				invoke verify_expr.sb_puts
			else
				addr.near @a1, .vmf_ite_pc
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.pc]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			a0 = mem64[stack + frame.sb]
			match s_fi
				when 0 then
					addr.near @a1, .vmf_fz
				when 1 then
					addr.near @a1, .vmf_fn
				when 2 then
					addr.near @a1, .vmf_fc
				else
					addr.near @a1, .vmf_fv
			end
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.v0]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .vmf_ite
			.vmf_last:
			a0 = verify.InEdge.SIZE
			a0 *= t1
			a0 += s_ex
			t1 = mem64[stack + frame.off]
			t1 = mem64[a0 + t1]
			mem64[stack + frame.v0] = t1
			a0 = mem64[stack + frame.sb]
			match s_fi
				when 0 then
					addr.near @a1, .vmf_fz
				when 1 then
					addr.near @a1, .vmf_fn
				when 2 then
					addr.near @a1, .vmf_fc
				else
					addr.near @a1, .vmf_fv
			end
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.v0]
			invoke verify_expr.sb_put_u64
			t0 = s_n
			t0 -= 1
			mem64[stack + frame.i] = t0
			while t0 >u 0 do
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
				t0 = mem64[stack + frame.i]
				t0 -= 1
				mem64[stack + frame.i] = t0
			end
			a0 = s_is
			invoke verify_isa._def_close
			r0 = mem64[stack + frame.nv]
			.vmf_ret:
		end
		ret
	end
.vmf_fz:     byte "fz_", 0
.vmf_fn:     byte "fn_", 0
.vmf_fc:     byte "fc_", 0
.vmf_fv:     byte "fv_", 0
.vmf_ite_t:  byte "(ite true ", 0
.vmf_ite_pc: byte "(ite pc_", 0

align 4
// _ve_merge_reach(arg0=ProveCtx*, arg1=IsaState*) -> ret0=merged exit reachability pc_<id> (0 if unconditional true)
_ve_merge_reach:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_pctx @ abi.s0, s_is @ abi.s1, s_ex @ abi.s2, s_n @ abi.s3, s_sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64, nv: u64, pc: u64), align 16
			s_pctx = a0
			s_is = a1
			s_ex = mem64[s_pctx + verify.ProveCtx.exits]
			s_n = mem64[s_pctx + verify.ProveCtx.exit_len]
			s_sb = mem64[s_is + verify_isa.IsaState.sb_defs]
			if s_n == 0 then
				r0 = 0
				goto .vmr_ret
			end
			// If any exit has pc_id == 0 (unconditional true), disjunction is unconditional true (0)
			t0 = 0
			while t0 <u s_n do
				a0 = verify.InEdge.SIZE
				a0 *= t0
				a0 += s_ex
				t1 = mem64[a0 + verify.InEdge.pc_id]
				if t1 == 0 then
					r0 = 0
					goto .vmr_ret
				end
				t0 += 1
			end
			if s_n == 1 then
				r0 = mem64[s_ex + verify.InEdge.pc_id]
				goto .vmr_ret
			end
			a0 = s_is
			addr.near @a1, .vmr_pc
			invoke verify_isa._def_bool_open
			mem64[stack + frame.nv] = r0
			a0 = s_sb
			addr.near @a1, .vmr_or
			invoke verify_expr.sb_puts
			t0 = 0
			mem64[stack + frame.i] = t0
			.vmr_lp:
			t0 = mem64[stack + frame.i]
			if t0 >=u s_n then
				goto .vmr_dn
			end
			a0 = verify.InEdge.SIZE
			a0 *= t0
			a0 += s_ex
			t1 = mem64[a0 + verify.InEdge.pc_id]
			mem64[stack + frame.pc] = t1
			a0 = s_sb
			addr.near @a1, .vmr_sp_pc
			invoke verify_expr.sb_puts
			a0 = s_sb
			a1 = mem64[stack + frame.pc]
			invoke verify_expr.sb_put_u64
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .vmr_lp
			.vmr_dn:
			a0 = s_sb
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = s_is
			invoke verify_isa._def_close
			r0 = mem64[stack + frame.nv]
			.vmr_ret:
		end
		ret
	end
.vmr_pc:    byte "pc_", 0
.vmr_or:    byte "(or", 0
.vmr_sp_pc: byte " pc_", 0

// ============================================================================
// Shared Symbolic Executor
// ============================================================================

align 4
// _ve_sym_exec_side(arg0=SideArgs*) -> ret0=ok(1/0); fills SideOut at args->out
_ve_sym_exec_side:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let args @ abi.s0, is @ abi.s1, pctx @ abi.s2, sb @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cd: u64, entry_st: u64, ti: u64, tj: u64, nv: u64, slot_bit: u64, nd: u64, st: u64, pcid: u64, hstk: u64, hnon: u64, rphys: u64, rver: u64, pctx_buf: u8[verify.ProveCtx.SIZE], is_buf: u8[verify_isa.IsaState.SIZE], env: u8[verify_expr.EmitEnv.SIZE]), align 16
			args = a0
			t0 = mem64[args + SideArgs.cd]
			mem64[stack + frame.cd] = t0
			sb = mem64[args + SideArgs.sb]
			out = mem64[args + SideArgs.out]
			addr_stack @pctx, frame.pctx_buf
			addr_stack @is, frame.is_buf
			// clear SideOut result fields
			t0 = 0
			mem64[out + SideOut.ret0_id] = t0
			mem64[out + SideOut.ret1_id] = t0
			mem64[out + SideOut.mem_ver] = t0
			mem64[out + SideOut.next_id] = t0
			mem64[out + SideOut.has_stk_wr] = t0
			mem64[out + SideOut.has_nonstk_wr] = t0
			mem64[out + SideOut.detail] = t0
			mem64[out + SideOut.fail_line] = t0
			t1 = 0
			mem64[stack + frame.ti] = t0
			// zero pctx
			t0 = 0
			t1 = 0
			.ve_ses_zp:
			if t0 >=u verify.ProveCtx.SIZE then
				goto .ve_ses_zp_dn
			end
			mem64[pctx + t0] = t1
			t0 += 8
			goto .ve_ses_zp
			.ve_ses_zp_dn:
			// zero is
			t0 = 0
			t1 = 0
			.ve_ses_zi:
			if t0 >=u verify_isa.IsaState.SIZE then
				goto .ve_ses_zi_dn
			end
			mem64[is + t0] = t1
			t0 += 8
			goto .ve_ses_zi
			.ve_ses_zi_dn:
			// populate pctx fields
			mem64[pctx + verify.ProveCtx.cfg] = t1
			t0 = mem64[args + SideArgs.cd]
			mem64[pctx + verify.ProveCtx.cd] = t0
			t0 = mem64[args + SideArgs.ct_idx]
			mem64[pctx + verify.ProveCtx.ct_idx] = t0
			t0 = mem64[args + SideArgs.arch]
			mem64[pctx + verify.ProveCtx.arch] = t0
			mem64[is + verify_isa.IsaState.arch] = t0
			t0 = mem64[args + SideArgs.abi]
			mem64[pctx + verify.ProveCtx.abi] = t0
			t0 = mem64[args + SideArgs.nregs]
			mem64[pctx + verify.ProveCtx.nregs] = t0
			t0 = mem64[args + SideArgs.sp_reg]
			mem64[pctx + verify.ProveCtx.sp_reg] = t0
			t0 = mem64[args + SideArgs.sym2stmt]
			mem64[pctx + verify.ProveCtx.sym2stmt] = t0
			// populate is fields
			mem64[is + verify_isa.IsaState.sb_defs] = sb
			t0 = mem64[args + SideArgs.next_id]
			if t0 == 0 then
				t0 = 1
			end
			mem64[is + verify_isa.IsaState.next_id] = t0
			t0 = 1
			mem64[is + verify_isa.IsaState.check_mem] = t0
			t0 = 0
			mem64[is + verify_isa.IsaState.check_arith] = t0
			mem64[is + verify_isa.IsaState.path_cond] = t0
			// Resolve entry statement
			t0 = mem64[stack + frame.cd]
			a0 = mem64[t0 + sapphire.CT_MOD]
			a1 = mem64[t0 + sapphire.CT_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				addr.near @t0, .ve_m_nosym
				addr.near @t1, .ve_m_nosym
				mem64[out + SideOut.detail] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			a0 := r0
			invoke core.resolve_alias_sym
			if r0 <s 0 then
				addr.near @t0, .ve_m_nosym
				mem64[out + SideOut.detail] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			t0 = mem64[args + SideArgs.sym2stmt]
			t0 = mem64[t0 + r0 * 8]
			if t0 <s 0 then
				addr.near @t0, .ve_m_nosym
				mem64[out + SideOut.detail] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			mem64[stack + frame.entry_st] = t0
			// Build CFG
			a0 = pctx
			a1 = t0
			invoke verify._pc_build_cfg
			if r0 == 0 then
				t0 = mem64[pctx + verify.ProveCtx.detail]
				if t0 == 0 then
					addr.near @t0, .ve_m_cfg
				end
				mem64[out + SideOut.detail] = t0
				t0 = mem64[pctx + verify.ProveCtx.fail_line]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			t0 = mem64[pctx + verify.ProveCtx.has_loop]
			if t0 ~= 0 then
				addr.near @t0, .ve_m_loop
				mem64[out + SideOut.detail] = t0
				t0 = mem64[pctx + verify.ProveCtx.loop_line]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			// Emit symbolic initial state & bindings
			t0 = mem64[args + SideArgs.side]
			if t0 == 0 then
				goto .ve_ses_init_a
			end
			goto .ve_ses_init_b

			.ve_ses_init_a:
			a0 = sb
			addr.near @a1, .ve_smt_hdr
			invoke verify_expr.sb_puts
			t0 = mem64[args + SideArgs.same_isa]
			if t0 ~= 0 then
				// Opt-equiv Side A: declare all entry GP regs as r<R>_0
				t0 = 0
				mem64[stack + frame.ti] = t0
				.ve_ses_a_sreg_lp:
				t0 = mem64[stack + frame.ti]
				t1 = mem64[args + SideArgs.nregs]
				if t0 >=u t1 then
					goto .ve_ses_a_sreg_dn
				end
				a0 = sb
				a1 = t0
				a2 = 0
				invoke _ve_emit_declare_reg
				t0 = mem64[stack + frame.ti]
				t0 += 1
				mem64[stack + frame.ti] = t0
				goto .ve_ses_a_sreg_lp
				.ve_ses_a_sreg_dn:
				a0 = sb
				addr.near @a1, .ve_smt_flags_mem
				invoke verify_expr.sb_puts
				goto .ve_ses_after_init
			end
			// Cross-ABI Side A: declare canonical arg_0..arg_5, pin0, sp_A/sp_B, flags, mem_0
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_a_darg_lp:
			t0 = mem64[stack + frame.ti]
			if t0 >=u 6 then
				goto .ve_ses_a_darg_dn
			end
			a0 = sb
			a1 = t0
			invoke _ve_emit_declare_arg
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_a_darg_lp
			.ve_ses_a_darg_dn:
			a0 = sb
			addr.near @a1, .ve_smt_sp_ab
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, .ve_smt_flags_mem
			invoke verify_expr.sb_puts
			// bind entry GP regs
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_a_creg_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[args + SideArgs.nregs]
			if t0 >=u t1 then
				goto .ve_ses_after_init
			end
			t0 = mem64[args + SideArgs.sp_reg]
			t1 = mem64[stack + frame.ti]
			if t0 == t1 then
				a0 = sb
				a1 = t1
				a2 = 0
				addr.near @a3, .ve_sp_a
				invoke _ve_emit_define_reg_sp
				goto .ve_ses_a_creg_nx
			end
			// check active canonical slots (0..5 args, 6 pin0) for this physical register
			t0 = 0
			mem64[stack + frame.tj] = t0
			t0 = 1
			mem64[stack + frame.slot_bit] = t0
			.ve_ses_a_slot_lp:
			t0 = mem64[stack + frame.tj]
			if t0 >=u 7 then
				goto .ve_ses_a_creg_decl
			end
			// if active_in & slot_bit and abi_slot_reg(abi, slot) == reg
			t0 = mem64[args + SideArgs.active_in]
			t1 = mem64[stack + frame.slot_bit]
			t0 &= t1
			if t0 == 0 then
				goto .ve_ses_a_slot_nx
			end
			a0 = mem64[args + SideArgs.abi]
			a1 = mem64[stack + frame.tj]
			invoke _ve_abi_slot_reg
			t0 = mem64[stack + frame.ti]
			if r0 == t0 then
				a0 = sb
				a1 = t0
				a2 = 0
				a3 = mem64[stack + frame.tj]
				invoke _ve_emit_define_reg_arg
				goto .ve_ses_a_creg_nx
			end
			.ve_ses_a_slot_nx:
			t0 = mem64[stack + frame.slot_bit]
			t0 <<= 1
			mem64[stack + frame.slot_bit] = t0
			t0 = mem64[stack + frame.tj]
			t0 += 1
			mem64[stack + frame.tj] = t0
			goto .ve_ses_a_slot_lp
			.ve_ses_a_creg_decl:
			a0 = sb
			a1 = mem64[stack + frame.ti]
			a2 = 0
			invoke _ve_emit_declare_reg
			.ve_ses_a_creg_nx:
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_a_creg_lp

			.ve_ses_init_b:
			t0 = mem64[args + SideArgs.same_isa]
			if t0 ~= 0 then
				// Opt-equiv Side B: fresh entry versions defined equal to Side A r<R>_0
				t0 = 0
				mem64[stack + frame.ti] = t0
				.ve_ses_b_sreg_lp:
				t0 = mem64[stack + frame.ti]
				t1 = mem64[args + SideArgs.nregs]
				if t0 >=u t1 then
					goto .ve_ses_b_sflags
				end
				a0 = is
				invoke verify_isa._fresh_id
				mem64[stack + frame.nv] = r0
				a0 = sb
				a1 = mem64[stack + frame.ti]
				a2 = mem64[stack + frame.nv]
				a3 = mem64[stack + frame.ti]
				a4 = 0
				invoke _ve_emit_define_reg_reg
				t1 = mem64[stack + frame.ti]
				t1 <<= 3
				t0 = mem64[stack + frame.nv]
				mem64[is + t1] = t0
				t0 = mem64[stack + frame.ti]
				t0 += 1
				mem64[stack + frame.ti] = t0
				goto .ve_ses_b_sreg_lp
				.ve_ses_b_sflags:
				// flags fz/fn/fc/fv
				t0 = 0
				mem64[stack + frame.tj] = t0
				.ve_ses_b_sflg_lp:
				t0 = mem64[stack + frame.tj]
				if t0 >=u 4 then
					goto .ve_ses_after_init
				end
				a0 = is
				invoke verify_isa._fresh_id
				mem64[stack + frame.nv] = r0
				// select prefix and canonical
				t0 = mem64[stack + frame.tj]
				match t0
					when 0 then
						addr.near @t1, .ve_fz
						addr.near @a3, .ve_fz0
					when 1 then
						addr.near @t1, .ve_fn
						addr.near @a3, .ve_fn0
					when 2 then
						addr.near @t1, .ve_fc
						addr.near @a3, .ve_fc0
					else
						addr.near @t1, .ve_fv
						addr.near @a3, .ve_fv0
				end
				a0 = sb
				a1 = t1
				a2 = mem64[stack + frame.nv]
				invoke _ve_emit_define_flag_eq
				t1 = mem64[stack + frame.tj]
				t1 <<= 3
				t1 += 256
				t0 = mem64[stack + frame.nv]
				mem64[is + t1] = t0
				t0 = mem64[stack + frame.tj]
				t0 += 1
				mem64[stack + frame.tj] = t0
				goto .ve_ses_b_sflg_lp
			end
			// Cross-ABI Side B: bind active args to canonical arg_<slot>, sp_B, fresh flags
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_b_creg_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[args + SideArgs.nregs]
			if t0 >=u t1 then
				goto .ve_ses_b_cflags
			end
			a0 = is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nv] = r0
			t0 = mem64[args + SideArgs.sp_reg]
			t1 = mem64[stack + frame.ti]
			if t0 == t1 then
				a0 = sb
				a1 = t1
				a2 = mem64[stack + frame.nv]
				addr.near @a3, .ve_sp_b
				invoke _ve_emit_define_reg_sp
				goto .ve_ses_b_creg_set
			end
			t0 = 0
			mem64[stack + frame.tj] = t0
			t0 = 1
			mem64[stack + frame.slot_bit] = t0
			.ve_ses_b_slot_lp:
			t0 = mem64[stack + frame.tj]
			if t0 >=u 7 then
				goto .ve_ses_b_creg_decl
			end
			t0 = mem64[args + SideArgs.active_in]
			t1 = mem64[stack + frame.slot_bit]
			t0 &= t1
			if t0 == 0 then
				goto .ve_ses_b_slot_nx
			end
			a0 = mem64[args + SideArgs.abi]
			a1 = mem64[stack + frame.tj]
			invoke _ve_abi_slot_reg
			t0 = mem64[stack + frame.ti]
			if r0 == t0 then
				a0 = sb
				a1 = t0
				a2 = mem64[stack + frame.nv]
				a3 = mem64[stack + frame.tj]
				invoke _ve_emit_define_reg_arg
				goto .ve_ses_b_creg_set
			end
			.ve_ses_b_slot_nx:
			t0 = mem64[stack + frame.slot_bit]
			t0 <<= 1
			mem64[stack + frame.slot_bit] = t0
			t0 = mem64[stack + frame.tj]
			t0 += 1
			mem64[stack + frame.tj] = t0
			goto .ve_ses_b_slot_lp
			.ve_ses_b_creg_decl:
			a0 = sb
			a1 = mem64[stack + frame.ti]
			a2 = mem64[stack + frame.nv]
			invoke _ve_emit_declare_reg
			.ve_ses_b_creg_set:
			t1 = mem64[stack + frame.ti]
			t1 <<= 3
			t0 = mem64[stack + frame.nv]
			mem64[is + t1] = t0
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_b_creg_lp
			.ve_ses_b_cflags:
			t0 = 0
			mem64[stack + frame.tj] = t0
			.ve_ses_b_cflg_lp:
			t0 = mem64[stack + frame.tj]
			if t0 >=u 4 then
				goto .ve_ses_after_init
			end
			a0 = is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nv] = r0
			t0 = mem64[stack + frame.tj]
			match t0
				when 0 then
					addr.near @t1, .ve_fz
				when 1 then
					addr.near @t1, .ve_fn
				when 2 then
					addr.near @t1, .ve_fc
				else
					addr.near @t1, .ve_fv
			end
			a0 = sb
			a1 = t1
			a2 = mem64[stack + frame.nv]
			invoke _ve_emit_declare_flag
			t1 = mem64[stack + frame.tj]
			t1 <<= 3
			t1 += 256
			t0 = mem64[stack + frame.nv]
			mem64[is + t1] = t0
			t0 = mem64[stack + frame.tj]
			t0 += 1
			mem64[stack + frame.tj] = t0
			goto .ve_ses_b_cflg_lp

			.ve_ses_after_init:
			// Assert Side A preconditions (requires + disjoint)
			t0 = mem64[args + SideArgs.side]
			if t0 ~= 0 then
				goto .ve_ses_pre_dn
			end
			a0 = pctx
			invoke verify._pc_gather_clauses
			if r0 == 0 then
				t0 = mem64[pctx + verify.ProveCtx.detail]
				if t0 == 0 then
					addr.near @t0, .ve_m_clause
				end
				mem64[out + SideOut.detail] = t0
				t0 = mem64[pctx + verify.ProveCtx.fail_line]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			a0 = pctx
			a1 = sb
			a2 = is
			invoke _ve_emit_preconditions
			.ve_ses_pre_dn:
			// Seed entry node 0
			a0 = mem64[pctx + verify.ProveCtx.nodes]
			a1 = is
			a2 = 0
			invoke verify._pc_push_edge
			// Walk topological order
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_topo_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[pctx + verify.ProveCtx.topo_len]
			if t0 >=u t1 then
				goto .ve_ses_topo_dn
			end
			t1 = mem64[pctx + verify.ProveCtx.topo]
			t0 = mem64[t1 + t0 * 8]
			t1 = verify.CfgNode.SIZE
			t1 *= t0
			t0 = mem64[pctx + verify.ProveCtx.nodes]
			t1 += t0
			mem64[stack + frame.nd] = t1
			a0 = pctx
			a1 = t1
			a2 = is
			invoke verify._pc_merge_node
			a1 = mem64[stack + frame.nd]
			a0 = mem64[a1 + verify.CfgNode.stmt_idx]
			invoke core.stmt_ptr
			mem64[stack + frame.st] = r0
			a0 = is
			a1 = mem64[stack + frame.st]
			invoke verify_isa.step_insn
			if r0 == verify_isa.STEP_UNSUP then
				t0 = mem64[is + verify_isa.IsaState.err_msg]
				if t0 == 0 then
					addr.near @t0, .ve_m_unsup
				end
				mem64[out + SideOut.detail] = t0
				t1 = mem64[stack + frame.st]
				t0 = mem64[t1 + sapphire.SN_LINE]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			if r0 == verify_isa.STEP_CALL then
				addr.near @t0, .ve_m_call
				mem64[out + SideOut.detail] = t0
				t1 = mem64[stack + frame.st]
				t0 = mem64[t1 + sapphire.SN_LINE]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			if r0 == verify_isa.STEP_RET then
				a0 = pctx
				a1 = is
				a2 = mem64[is + verify_isa.IsaState.path_cond]
				invoke verify._pc_push_exit
				goto .ve_ses_topo_nx
			end
			if r0 == verify_isa.STEP_JCC then
				t0 = mem64[is + verify_isa.IsaState.path_cond]
				mem64[stack + frame.pcid] = t0
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + verify.CfgNode.succ1]
				if t1 >=s 0 then
					a0 = is
					a1 = mem64[stack + frame.pcid]
					a2 = mem64[is + verify_isa.IsaState.br_cond_id]
					a3 = 0
					invoke verify._pc_emit_and_pc
					mem64[stack + frame.pcid] = r0
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + verify.CfgNode.succ1]
					a0 = verify.CfgNode.SIZE
					a0 *= t1
					t0 = mem64[pctx + verify.ProveCtx.nodes]
					a0 += t0
					a1 = is
					a2 = mem64[stack + frame.pcid]
					invoke verify._pc_push_edge
					// restore original pcid for successor 0
					t0 = mem64[is + verify_isa.IsaState.path_cond]
					mem64[stack + frame.pcid] = t0
				end
				a1 = mem64[stack + frame.nd]
				t1 = mem64[a1 + verify.CfgNode.succ0]
				if t1 >=s 0 then
					a0 = is
					a1 = mem64[stack + frame.pcid]
					a2 = mem64[is + verify_isa.IsaState.br_cond_id]
					a3 = 1
					invoke verify._pc_emit_and_pc
					mem64[stack + frame.pcid] = r0
					a1 = mem64[stack + frame.nd]
					t1 = mem64[a1 + verify.CfgNode.succ0]
					a0 = verify.CfgNode.SIZE
					a0 *= t1
					t0 = mem64[pctx + verify.ProveCtx.nodes]
					a0 += t0
					a1 = is
					a2 = mem64[stack + frame.pcid]
					invoke verify._pc_push_edge
				end
				goto .ve_ses_topo_nx
			end
			// STEP_NEXT or STEP_JMP -> succ0 (fail closed if reachable node falls off end without ret!)
			a1 = mem64[stack + frame.nd]
			t1 = mem64[a1 + verify.CfgNode.succ0]
			if t1 >=s 0 then
				a0 = verify.CfgNode.SIZE
				a0 *= t1
				t0 = mem64[pctx + verify.ProveCtx.nodes]
				a0 += t0
				a1 = is
				a2 = mem64[is + verify_isa.IsaState.path_cond]
				invoke verify._pc_push_edge
			else
				addr.near @t0, .ve_m_dead
				mem64[out + SideOut.detail] = t0
				a0 = mem64[stack + frame.st]
				t0 = mem64[a0 + sapphire.SN_LINE]
				mem64[out + SideOut.fail_line] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			.ve_ses_topo_nx:
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_topo_lp
			.ve_ses_topo_dn:
			// Check exits
			t0 = mem64[pctx + verify.ProveCtx.exit_len]
			if t0 == 0 then
				addr.near @t0, .ve_m_noret
				mem64[out + SideOut.detail] = t0
				r0 = 0
				goto .ve_ses_ret
			end
			// Scan memory accesses for stack / non-stack writes
			t0 = 0
			mem64[stack + frame.hstk] = t0
			mem64[stack + frame.hnon] = t0
			mem64[stack + frame.ti] = t0
			.ve_ses_mem_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[is + verify_isa.IsaState.mem_acc_len]
			if t0 >=u t1 then
				goto .ve_ses_mem_dn
			end
			t1 = verify_isa.MemAcc.SIZE
			t1 *= t0
			t0 = mem64[is + verify_isa.IsaState.mem_accs]
			t1 += t0
			t0 = mem64[t1 + verify_isa.MemAcc.is_write]
			if t0 == 0 then
				goto .ve_ses_mem_nx
			end
			t0 = mem64[t1 + verify_isa.MemAcc.is_stack_rel]
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.hstk] = t0
			else
				t0 = 1
				mem64[stack + frame.hnon] = t0
			end
			.ve_ses_mem_nx:
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_mem_lp
			.ve_ses_mem_dn:
			t0 = mem64[stack + frame.hstk]
			mem64[out + SideOut.has_stk_wr] = t0
			t0 = mem64[stack + frame.hnon]
			mem64[out + SideOut.has_nonstk_wr] = t0
			// Zero all 32 final reg slots
			t0 = 0
			t1 = 0
			.ve_ses_zregs:
			if t0 >=u 32 then
				goto .ve_ses_zregs_dn
			end
			a0 = out
			a0 += SideOut.regs
			a1 = t0
			a1 <<= 3
			a0 += a1
			mem64[a0] = t1
			t0 += 1
			goto .ve_ses_zregs
			.ve_ses_zregs_dn:
			// Merge final register versions for 0..nregs-1
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_mreg_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[args + SideArgs.nregs]
			if t0 >=u t1 then
				goto .ve_ses_mreg_dn
			end
			a0 = is
			a1 = pctx
			a2 = t0
			invoke _ve_merge_reg
			t1 = mem64[stack + frame.ti]
			t1 <<= 3
			t1 += SideOut.regs
			t0 = out
			t0 += t1
			mem64[t0] = r0
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_mreg_lp
			.ve_ses_mreg_dn:
			// Merge final memory version
			a0 = is
			a1 = pctx
			invoke _ve_merge_mem
			mem64[out + SideOut.mem_ver] = r0
			// Final ret0 temp
			a0 = mem64[args + SideArgs.abi]
			a1 = 0
			invoke _ve_abi_ret_reg
			mem64[stack + frame.rphys] = r0
			t0 = r0
			t0 <<= 3
			t0 += SideOut.regs
			t1 = out
			t1 += t0
			t1 = mem64[t1]
			mem64[stack + frame.rver] = t1
			a0 = is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nv] = r0
			a0 = sb
			a1 = mem64[stack + frame.nv]
			a2 = mem64[stack + frame.rphys]
			a3 = mem64[stack + frame.rver]
			invoke _ve_emit_tmp_reg
			t0 = mem64[stack + frame.nv]
			mem64[out + SideOut.ret0_id] = t0
			// Final ret1 temp
			a0 = mem64[args + SideArgs.abi]
			a1 = 1
			invoke _ve_abi_ret_reg
			mem64[stack + frame.rphys] = r0
			t0 = r0
			t0 <<= 3
			t0 += SideOut.regs
			t1 = out
			t1 += t0
			t1 = mem64[t1]
			mem64[stack + frame.rver] = t1
			a0 = is
			invoke verify_isa._fresh_id
			mem64[stack + frame.nv] = r0
			a0 = sb
			a1 = mem64[stack + frame.nv]
			a2 = mem64[stack + frame.rphys]
			a3 = mem64[stack + frame.rver]
			invoke _ve_emit_tmp_reg
			t0 = mem64[stack + frame.nv]
			mem64[out + SideOut.ret1_id] = t0
			// Merge all 4 flags across all exits + compute exit reachability pc_<id>
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ve_ses_flg_lp:
			t0 = mem64[stack + frame.ti]
			if t0 >=u 4 then
				goto .ve_ses_flg_dn
			end
			a0 = pctx
			a1 = is
			a2 = t0
			invoke _ve_merge_flag
			t1 = r0
			t0 = mem64[stack + frame.ti]
			a1 = t0
			a1 <<= 3
			a1 += SideOut.flags
			a0 = out
			a0 += a1
			mem64[a0] = t1
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ve_ses_flg_lp
			.ve_ses_flg_dn:
			a0 = pctx
			a1 = is
			invoke _ve_merge_reach
			mem64[out + SideOut.reach_id] = r0
			// next_id
			t0 = mem64[is + verify_isa.IsaState.next_id]
			mem64[out + SideOut.next_id] = t0
			r0 = 1
			.ve_ses_ret:
		end
		ret
	end
.ve_m_nosym:  byte "routine label not found", 0
.ve_m_cfg:    byte "CFG construction failed", 0
.ve_m_loop:   byte "equivalence proof requires acyclic CFG", 0
.ve_m_clause: byte "failed to parse contract verification clause", 0
.ve_m_unsup:  byte "unsupported instruction in equivalence proof", 0
.ve_m_call:   byte "interprocedural call not supported in equivalence proof", 0
.ve_m_noret:  byte "routine has no return path", 0
.ve_m_dead:   byte "reachable non-return dead end in CFG", 0
.ve_smt_hdr:  byte "(set-logic QF_ABV)\n", 0
.ve_smt_flags_mem: byte "(declare-const fz_0 Bool)\n(declare-const fn_0 Bool)\n(declare-const fc_0 Bool)\n(declare-const fv_0 Bool)\n(declare-const mem_0 (Array (_ BitVec 64) (_ BitVec 8)))\n", 0
.ve_smt_sp_ab: byte "(declare-const sp_A (_ BitVec 64))\n(declare-const sp_B (_ BitVec 64))\n(declare-const pin0 (_ BitVec 64))\n", 0
.ve_sp_a:    byte "sp_A", 0
.ve_sp_b:    byte "sp_B", 0
.ve_fz:      byte "fz_", 0
.ve_fn:      byte "fn_", 0
.ve_fc:      byte "fc_", 0
.ve_fv:      byte "fv_", 0
.ve_fz0:     byte "fz_0", 0
.ve_fn0:     byte "fn_0", 0
.ve_fc0:     byte "fc_0", 0
.ve_fv0:     byte "fv_0", 0

// ============================================================================
// Driver Helpers
// ============================================================================

align 4
// _ve_only_matches(arg0=mod_name_cstr, arg1=sym_name_cstr) -> ret0=1 if --only accepts this (mod, sym)
// Accepts bare `sym`, exact `mod.sym` (split at last '.'), and comma/repeated lists from ST_ONLY_SYMS.
_ve_only_matches:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_sym @ abi.s1, s_pat @ abi.s2, s_i @ abi.s3, s_n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scan: u64, lastdot: u64, plen: u64, idx: u64), align 16
			s_mod = a0
			s_sym = a1
			s_n = mem64[state + sapphire.ST_ONLY_LEN]
			if s_n == 0 then
				r0 = 1
				goto .ve_om_ret
			end
			s_i = 0
			.ve_om_lp:
			if s_i >=u s_n then
				r0 = 0
				goto .ve_om_ret
			end
			t0 = mem64[state + sapphire.ST_ONLY_SYMS]
			s_pat = mem64[t0 + s_i * 8]
			mem64[stack + frame.scan] = s_pat
			t0 = 0
			mem64[stack + frame.lastdot] = t0
			.ve_om_dot_lp:
			t1 = mem64[stack + frame.scan]
			t0:32 = mem8[t1]
			if t0:32 == 0 then
				goto .ve_om_dot_dn
			end
			if t0:32 == '.' then
				mem64[stack + frame.lastdot] = t1
			end
			t1 += 1
			mem64[stack + frame.scan] = t1
			goto .ve_om_dot_lp
			.ve_om_dot_dn:
			t0 = mem64[stack + frame.lastdot]
			if t0 == 0 then
				a0 = s_pat
				a1 = s_sym
				invoke sys.streq
				if r0 ~= 0 then
					r0 = 1
					goto .ve_om_ret
				end
				goto .ve_om_nx
			end
			t1 = t0
			t1 -= s_pat
			mem64[stack + frame.plen] = t1
			a0 = s_mod
			invoke sys.strlen
			t1 = mem64[stack + frame.plen]
			if r0 ~= t1 then
				goto .ve_om_nx
			end
			t0 = 0
			mem64[stack + frame.idx] = t0
			.ve_om_cmp:
			t0 = mem64[stack + frame.idx]
			t1 = mem64[stack + frame.plen]
			if t0 >=u t1 then
				goto .ve_om_suf
			end
			t1 = s_pat
			t1 += t0
			a2:32 = mem8[t1]
			t1 = s_mod
			t1 += t0
			t1:32 = mem8[t1]
			if a2:32 ~= t1:32 then
				goto .ve_om_nx
			end
			t0 += 1
			mem64[stack + frame.idx] = t0
			goto .ve_om_cmp
			.ve_om_suf:
			a0 = mem64[stack + frame.lastdot]
			a0 += 1
			a1 = s_sym
			invoke sys.streq
			if r0 ~= 0 then
				r0 = 1
				goto .ve_om_ret
			end
			.ve_om_nx:
			s_i += 1
			goto .ve_om_lp
			.ve_om_ret:
		end
		ret
	end

align 4
// _ve_find_contract_by_mod_name(arg0=mod_name_cstr, arg1=sym_name_cstr) -> ret0=contract_idx or -1
_ve_find_contract_by_mod_name:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_sym @ abi.s1, s_i @ abi.s2, s_ct @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_mod = a0
			s_sym = a1
			s_i = 0
			.ve_fcm_lp:
			t0 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if s_i >=u t0 then
				r0 = -1
				goto .ve_fcm_ret
			end
			t0 = sapphire.CT_SIZE
			t0 *= s_i
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			s_ct = t0
			a0 = s_sym
			a1 = mem64[s_ct + sapphire.CT_NAME]
			invoke sys.streq
			if r0 == 0 then
				goto .ve_fcm_nx
			end
			a0 = mem64[s_ct + sapphire.CT_MOD]
			invoke core.mod_ptr
			a1 = mem64[r0 + sapphire.MOD_NAME]
			a0 = s_mod
			invoke sys.streq
			if r0 ~= 0 then
				r0 = s_i
				goto .ve_fcm_ret
			end
			.ve_fcm_nx:
			s_i += 1
			goto .ve_fcm_lp
			.ve_fcm_ret:
		end
		ret
	end

align 4
// _ve_assemble_side(arg0=in_path, arg1=snap, arg2=target_or_0, arg3=opt_override_or_-1,
//                  arg4=out_actx_ptr, arg5=out_sym2stmt_ptr) -> ret0=ok(1/0)
_ve_assemble_side:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_in @ abi.s0, s_snap @ abi.s1, s_tgt @ abi.s2, s_opt @ abi.s3, s_oa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_out: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, actx: u64, adv_flags: u64), align 16
			s_in = a0
			s_snap = a1
			s_tgt = a2
			s_opt = a3
			s_oa = a4
			mem64[stack + frame.sym_out] = a5
			// Preserve live output buffer across snapshot restore
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			t1 = mem64[state + sapphire.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + sapphire.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1
			// Restore snapshot
			t0 = 0
			.ve_as_rest_lp:
			if t0 >=u sapphire.ST_SIZE then
				goto .ve_as_rest_dn
			end
			t1 = mem64[s_snap + t0]
			mem64[state + t0] = t1
			t0 += 8
			goto .ve_as_rest_lp
			.ve_as_rest_dn:
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + sapphire.ST_OUT_MMAP] = t0
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0
			// Select target if requested
			if s_tgt ~= 0 then
				a0 = s_tgt
				invoke cli.parse_target
			end
			// Override optimization level if requested
			if s_opt >=s 0 then
				mem64[state + sapphire.ST_OPT_LEVEL] = s_opt
			end
			// Assemble with full bodies (save/zero/restore ST_ONLY_LEN so lexer doesn't skip callees)
			t0 = mem64[state + sapphire.ST_ONLY_LEN]
			mem64[stack + frame.adv_flags] = t0
			t1 = 0
			mem64[state + sapphire.ST_ONLY_LEN] = t1
			a0 = s_in
			invoke core_emit.assemble_file
			t0 = mem64[stack + frame.adv_flags]
			mem64[state + sapphire.ST_ONLY_LEN] = t0
			if r0 == 0 then
				r0 = 0
				goto .ve_as_ret
			end
			// Build CFG and ABI-contract prerequisite
			a0 = advise.AC_SIZE
			invoke sys.alloc
			mem64[stack + frame.actx] = r0
			movi @a0, 1024
			a0 <<= 6
			invoke sys.alloc
			t0 = mem64[stack + frame.actx]
			mem64[t0 + advise.AC_FINDINGS] = r0
			movi @t1, 1024
			mem64[t0 + advise.AC_FIND_CAP] = t1
			a0 = t0
			invoke advise.build_cfg
			t0 = mem64[state + sapphire.ST_ADV_FLAGS]
			mem64[stack + frame.adv_flags] = t0
			t1 = sapphire.ADVF_STRICT | sapphire.ADVF_FAILURES_ONLY
			mem64[state + sapphire.ST_ADV_FLAGS] = t1
			a0 = mem64[stack + frame.actx]
			invoke advise_contracts.check_contracts
			t0 = mem64[stack + frame.adv_flags]
			mem64[state + sapphire.ST_ADV_FLAGS] = t0
			// Fail closed if any ABI/stack contract is violated or unproven!
			t0 = mem64[stack + frame.actx]
			t1 = mem64[t0 + advise.AC_CT_VIOL]
			a0 = mem64[t0 + advise.AC_CT_UNPROV]
			t1 |= a0
			if t1 ~= 0 then
				r0 = 0
				goto .ve_as_ret
			end
			// Return actx and sym2stmt
			t0 = mem64[stack + frame.actx]
			if s_oa ~= 0 then
				mem64[s_oa] = t0
			end
			t1 = mem64[t0 + advise.AC_SYM2STMT]
			t0 = mem64[stack + frame.sym_out]
			if t0 ~= 0 then
				mem64[t0] = t1
			end
			r0 = 1
			.ve_as_ret:
		end
		ret
	end

align 4
// _ve_format_cex(arg0=z3_out_cstr, arg1=is_opt(0=arg,1=reg)) -> ret0=cex_cstr or 0
_ve_format_cex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_sb @ abi.s0, s_p @ abi.s1, s_q @ abi.s2, s_first @ abi.s3, s_mode @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u8[verify_expr.StrBuf.SIZE]), align 16
			addr_stack @s_sb, frame.sb
			s_p = a0
			s_mode = a1
			a0 = s_sb
			a1 = 256
			invoke verify_expr.sb_init
			s_first = 1
			.ve_fc_scan:
			t0 = mem8[s_p]
			if t0 == 0 then
				goto .ve_fc_done
			end
			if t0 ~= '(' then
				goto .ve_fc_nx
			end
			if s_mode == 0 then
				t0 = mem8[s_p + 1]
				if t0 ~= 'a' then
					goto .ve_fc_nx
				end
				t0 = mem8[s_p + 2]
				if t0 ~= 'r' then
					goto .ve_fc_nx
				end
				t0 = mem8[s_p + 3]
				if t0 ~= 'g' then
					goto .ve_fc_nx
				end
				t0 = mem8[s_p + 4]
				if t0 ~= '_' then
					goto .ve_fc_nx
				end
			else
				t0 = mem8[s_p + 1]
				if t0 ~= 'r' then
					goto .ve_fc_nx
				end
				t0 = mem8[s_p + 2]
				if t0 <s '0' then
					goto .ve_fc_nx
				end
				if t0 >s '9' then
					goto .ve_fc_nx
				end
			end
			if s_first == 0 then
				a0 = s_sb
				addr.near @a1, .ve_cex_sep
				invoke verify_expr.sb_puts
			end
			s_first = 0
			s_q = s_p
			s_q += 1
			.ve_fc_name_lp:
			t0 = mem8[s_q]
			if t0 == 0 then
				goto .ve_fc_done
			end
			if t0 == ' ' then
				goto .ve_fc_name_dn
			end
			if t0 == ')' then
				goto .ve_fc_name_dn
			end
			if s_mode == 0 then
				if t0 ~= '_' then
					a0 = s_sb
					a1 = t0
					invoke verify_expr.sb_putc
				end
			else
				if t0 == '_' then
					goto .ve_fc_name_dn
				end
				a0 = s_sb
				a1 = t0
				invoke verify_expr.sb_putc
			end
			s_q += 1
			goto .ve_fc_name_lp
			.ve_fc_name_dn:
			a0 = s_sb
			addr.near @a1, .ve_cex_eq0x
			invoke verify_expr.sb_puts
			.ve_fc_find_hx:
			t0 = mem8[s_q]
			if t0 == 0 then
				goto .ve_fc_done
			end
			if t0 == '#' then
				t1 = mem8[s_q + 1]
				if t1 == 'x' then
					s_q += 2
					goto .ve_fc_hex
				end
			end
			s_q += 1
			goto .ve_fc_find_hx
			.ve_fc_hex:
			t0 = mem8[s_q]
			if t0 == 0 then
				goto .ve_fc_done
			end
			if t0 == ')' then
				s_p = s_q
				goto .ve_fc_nx
			end
			if t0 == ' ' then
				s_p = s_q
				goto .ve_fc_nx
			end
			if t0 == 10 then
				s_p = s_q
				goto .ve_fc_nx
			end
			if t0 == 13 then
				s_p = s_q
				goto .ve_fc_nx
			end
			if t0 == 9 then
				s_p = s_q
				goto .ve_fc_nx
			end
			a0 = s_sb
			a1 = t0
			invoke verify_expr.sb_putc
			s_q += 1
			goto .ve_fc_hex
			.ve_fc_nx:
			s_p += 1
			goto .ve_fc_scan
			.ve_fc_done:
			t0 = mem64[s_sb + verify_expr.StrBuf.len]
			if t0 == 0 then
				r0 = 0
			else
				r0 = mem64[s_sb + verify_expr.StrBuf.data]
			end
		end
		ret
	end
.ve_cex_sep:  byte ", ", 0
.ve_cex_eq0x: byte "=0x", 0

align 4
// _ve_extract_cex(arg0=StrBuf* sb, arg1=solver_path, arg2=timeout_ms, arg3=mask, arg4=is_opt, arg5=SolverProc*_or_0)
// Appends `(get-value (...))` and returns formatted counterexample cstring or 0.
_ve_extract_cex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_sb @ abi.s0, s_sol @ abi.s1, s_to @ abi.s2, s_mask @ abi.s3, s_opt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(obuf: u64, i: u64, bit: u64, sproc: u64), align 16
			s_sb = a0
			s_sol = a1
			s_to = a2
			s_mask = a3
			s_opt = a4
			mem64[stack + frame.sproc] = a5
			a0 = s_sb
			addr.near @a1, .ve_gv_open
			invoke verify_expr.sb_puts
			if s_opt == 0 then
				t0 = 0
				mem64[stack + frame.i] = t0
				.ve_ex_arg_lp:
				t0 = mem64[stack + frame.i]
				if t0 >=u 6 then
					goto .ve_ex_list_dn
				end
				a0 = s_sb
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = s_sb
				addr.near @a1, ve_s_arg_pref
				invoke verify_expr.sb_puts
				a0 = s_sb
				a1 = mem64[stack + frame.i]
				invoke verify_expr.sb_put_u64
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
				goto .ve_ex_arg_lp
			else
				t0 = 0
				mem64[stack + frame.i] = t0
				t1 = 1
				mem64[stack + frame.bit] = t1
				.ve_ex_reg_lp:
				t0 = mem64[stack + frame.i]
				if t0 >=u 32 then
					goto .ve_ex_list_dn
				end
				t0 = s_mask
				t1 = mem64[stack + frame.bit]
				t0 &= t1
				if t0 == 0 then
					goto .ve_ex_reg_nx
				end
				a0 = s_sb
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = s_sb
				a1 = 'r'
				invoke verify_expr.sb_putc
				a0 = s_sb
				a1 = mem64[stack + frame.i]
				invoke verify_expr.sb_put_u64
				a0 = s_sb
				addr.near @a1, .ve_reg0_suf
				invoke verify_expr.sb_puts
				.ve_ex_reg_nx:
				t0 = mem64[stack + frame.bit]
				t0 <<= 1
				mem64[stack + frame.bit] = t0
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
				goto .ve_ex_reg_lp
			end
			.ve_ex_list_dn:
			a0 = s_sb
			addr.near @a1, .ve_gv_close
			invoke verify_expr.sb_puts
			t0 = 0
			mem64[stack + frame.obuf] = t0
			a0 = mem64[stack + frame.sproc]
			a1 = s_sol
			a2 = mem64[s_sb + verify_expr.StrBuf.data]
			a3 = mem64[s_sb + verify_expr.StrBuf.len]
			a4 = s_to
			addr_stack @a5, frame.obuf
			invoke verify._pc_run_solver
			if r0 ~= VE_SOLVE_SAT then
				r0 = 0
				goto .ve_ex_ret
			end
			a0 = mem64[stack + frame.obuf]
			if a0 == 0 then
				r0 = 0
				goto .ve_ex_ret
			end
			a1 = s_opt
			invoke _ve_format_cex
			.ve_ex_ret:
		end
		ret
	end
.ve_gv_open:  byte "(get-value (", 0
.ve_gv_close: byte "))\n", 0
.ve_reg0_suf: byte "_0", 0

align 4
// _ve_build_and_solve(arg0=EquivJob*, arg1=CliCfg*, arg2=solver_path, arg3=timeout_ms, arg4=is_opt)
// -> ret0=VE_PST_PROVEN|VIOLATED|UNPROVEN; sets job.status/detail/cex
_ve_build_and_solve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_job @ abi.s0, s_cfg @ abi.s1, s_sol @ abi.s2, s_to @ abi.s3, s_opt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, oa: u64, ob: u64, f0: u64, f1: u64, fm: u64, n_eq: u64, i: u64, mask: u64, cmask: u64, obuf: u64, detail: u64, cex: u64, status: u64), align 16
			s_job = a0
			s_cfg = a1
			s_sol = a2
			s_to = a3
			s_opt = a4
			t0 = s_job
			t0 += EquivJob.smt
			mem64[stack + frame.sb] = t0
			t0 = s_job
			t0 += EquivJob.out_a
			mem64[stack + frame.oa] = t0
			t0 = s_job
			t0 += EquivJob.out_b
			mem64[stack + frame.ob] = t0
			t0 = 0
			mem64[stack + frame.f0] = t0
			mem64[stack + frame.f1] = t0
			mem64[stack + frame.fm] = t0
			mem64[stack + frame.n_eq] = t0
			mem64[stack + frame.cex] = t0
			mem64[stack + frame.detail] = t0

			if s_opt ~= 0 then
				goto .ve_bs_opt
			end

			// ---- Cross-ABI obligations ----
			// 1. Validate canonical inputs on BOTH Side A & Side B (no non-arg0..5 inputs, no arity mismatch!)
			t0 = 0
			mem64[stack + frame.mask] = t0       // allowed in_mask on abi_a
			mem64[stack + frame.cmask] = t0      // allowed in_mask on abi_b
			mem64[stack + frame.f0] = t0         // active_in_b
			mem64[stack + frame.i] = t0
			.ve_bs_in_chk:
			t0 = mem64[stack + frame.i]
			if t0 >=u 7 then
				goto .ve_bs_in_chk_dn
			end
			a0 = mem64[s_job + EquivJob.abi_a]
			a1 = t0
			invoke _ve_abi_slot_reg
			if r0 >=s 0 then
				a1 = r0
				a0 = 1
				while a1 >u 0 do
					a0 <<= 1
					a1 -= 1
				end
				t1 = mem64[stack + frame.mask]
				t1 |= a0
				mem64[stack + frame.mask] = t1
			end
			a0 = mem64[s_job + EquivJob.abi_b]
			a1 = mem64[stack + frame.i]
			invoke _ve_abi_slot_reg
			if r0 >=s 0 then
				a2 = r0
				a0 = 1
				a1 = a2
				while a1 >u 0 do
					a0 <<= 1
					a1 -= 1
				end
				t1 = mem64[stack + frame.cmask]
				t1 |= a0
				mem64[stack + frame.cmask] = t1
				a0 = mem64[s_job + EquivJob.in_mask_b]
				a1 = a2
				invoke _ve_bit_test
				if r0 ~= 0 then
					a0 = 1
					a1 = mem64[stack + frame.i]
					while a1 >u 0 do
						a0 <<= 1
						a1 -= 1
					end
					t1 = mem64[stack + frame.f0]
					t1 |= a0
					mem64[stack + frame.f0] = t1
				end
			end
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .ve_bs_in_chk
			.ve_bs_in_chk_dn:
			// Reject any bit in in_mask_a outside mask, any bit in in_mask_b outside cmask, or active_in != active_in_b!
			t0 = mem64[stack + frame.mask]
			t0 = ~t0
			t1 = mem64[s_job + EquivJob.in_mask_a]
			t1 &= t0
			if t1 ~= 0 then
				addr.near @t0, .ve_m_in_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			t0 = mem64[stack + frame.cmask]
			t0 = ~t0
			t1 = mem64[s_job + EquivJob.in_mask_b]
			t1 &= t0
			if t1 ~= 0 then
				addr.near @t0, .ve_m_in_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			t0 = mem64[s_job + EquivJob.active_in]
			t1 = mem64[stack + frame.f0]
			if t0 ~= t1 then
				addr.near @t0, .ve_m_in_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			t0 = 0
			mem64[stack + frame.f0] = t0

			// 2. Validate canonical outputs on BOTH Side A & Side B (only ret0/ret1, and matching sets!)
			t0 = 0
			mem64[stack + frame.mask] = t0
			mem64[stack + frame.cmask] = t0
			a0 = mem64[s_job + EquivJob.abi_a]
			a1 = 0
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = 1
			while a1 >u 0 do
				a0 <<= 1
				a1 -= 1
			end
			mem64[stack + frame.mask] = a0
			a0 = mem64[s_job + EquivJob.abi_a]
			a1 = 1
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = 1
			while a1 >u 0 do
				a0 <<= 1
				a1 -= 1
			end
			t0 = mem64[stack + frame.mask]
			t0 |= a0
			t0 = ~t0
			t1 = mem64[s_job + EquivJob.out_mask_a]
			t1 &= t0
			if t1 ~= 0 then
				addr.near @t0, .ve_m_out_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			a0 = mem64[s_job + EquivJob.abi_b]
			a1 = 0
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = 1
			while a1 >u 0 do
				a0 <<= 1
				a1 -= 1
			end
			mem64[stack + frame.cmask] = a0
			a0 = mem64[s_job + EquivJob.abi_b]
			a1 = 1
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = 1
			while a1 >u 0 do
				a0 <<= 1
				a1 -= 1
			end
			t0 = mem64[stack + frame.cmask]
			t0 |= a0
			t0 = ~t0
			t1 = mem64[s_job + EquivJob.out_mask_b]
			t1 &= t0
			if t1 ~= 0 then
				addr.near @t0, .ve_m_out_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end

			t0 = mem64[stack + frame.oa]
			t1 = mem64[t0 + SideOut.has_stk_wr]
			t0 = mem64[stack + frame.ob]
			t0 = mem64[t0 + SideOut.has_stk_wr]
			t0 |= t1
			if t0 == 0 then
				goto .ve_bs_x_nostk
			end
			t0 = mem64[stack + frame.oa]
			t1 = mem64[t0 + SideOut.has_nonstk_wr]
			t0 = mem64[stack + frame.ob]
			t0 = mem64[t0 + SideOut.has_nonstk_wr]
			t0 |= t1
			if t0 ~= 0 then
				addr.near @t0, .ve_m_mixed
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			goto .ve_bs_x_rets
			.ve_bs_x_nostk:
			t0 = mem64[stack + frame.oa]
			t1 = mem64[t0 + SideOut.mem_ver]
			t0 = mem64[stack + frame.ob]
			t0 = mem64[t0 + SideOut.mem_ver]
			t0 |= t1
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.fm] = t0
			end
			.ve_bs_x_rets:
			// ret0 obligation (must match between Side A & Side B!)
			a0 = mem64[s_job + EquivJob.abi_a]
			a1 = 0
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = mem64[s_job + EquivJob.out_mask_a]
			invoke _ve_bit_test
			mem64[stack + frame.f0] = r0
			a0 = mem64[s_job + EquivJob.abi_b]
			a1 = 0
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = mem64[s_job + EquivJob.out_mask_b]
			invoke _ve_bit_test
			t0 = mem64[stack + frame.f0]
			if r0 ~= t0 then
				addr.near @t0, .ve_m_out_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			// ret1 obligation (must match between Side A & Side B!)
			a0 = mem64[s_job + EquivJob.abi_a]
			a1 = 1
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = mem64[s_job + EquivJob.out_mask_a]
			invoke _ve_bit_test
			mem64[stack + frame.f1] = r0
			a0 = mem64[s_job + EquivJob.abi_b]
			a1 = 1
			invoke _ve_abi_ret_reg
			a1 = r0
			a0 = mem64[s_job + EquivJob.out_mask_b]
			invoke _ve_bit_test
			t0 = mem64[stack + frame.f1]
			if r0 ~= t0 then
				addr.near @t0, .ve_m_out_bad
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			t0 = mem64[stack + frame.f0]
			t1 = mem64[stack + frame.f1]
			t0 += t1
			t1 = mem64[stack + frame.fm]
			t0 += t1
			// Also check exit reachability equality if either side has conditional reachability!
			a0 = mem64[stack + frame.oa]
			a1 = mem64[a0 + SideOut.reach_id]
			a0 = mem64[stack + frame.ob]
			a0 = mem64[a0 + SideOut.reach_id]
			a0 |= a1
			if a0 ~= 0 then
				t0 += 1
			end
			mem64[stack + frame.n_eq] = t0
			if t0 ~= 0 then
				goto .ve_bs_x_emit_vc
			end
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_vc_trivial
			invoke verify_expr.sb_puts
			goto .ve_bs_after_vc
			.ve_bs_x_emit_vc:
			// Emit VC
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_vc_open
			invoke verify_expr.sb_puts
			// Emit reachability equality if needed
			a0 = mem64[stack + frame.oa]
			a1 = mem64[a0 + SideOut.reach_id]
			a0 = mem64[stack + frame.ob]
			a2 = mem64[a0 + SideOut.reach_id]
			t0 = a1
			t0 |= a2
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ve_eq_open
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.oa]
				t0 = mem64[a0 + SideOut.reach_id]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .ve_s_true
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .ve_s_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.oa]
					a1 = mem64[a0 + SideOut.reach_id]
					a0 = mem64[stack + frame.sb]
					invoke verify_expr.sb_put_u64
				end
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.ob]
				t0 = mem64[a0 + SideOut.reach_id]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .ve_s_true
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .ve_s_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.ob]
					a1 = mem64[a0 + SideOut.reach_id]
					a0 = mem64[stack + frame.sb]
					invoke verify_expr.sb_put_u64
				end
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			t0 = mem64[stack + frame.f0]
			if t0 == 0 then
				goto .ve_bs_x_e0
			end
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.oa]
			a1 = mem64[a1 + SideOut.ret0_id]
			a2 = mem64[stack + frame.ob]
			a2 = mem64[a2 + SideOut.ret0_id]
			invoke _ve_emit_eq_tmp
			.ve_bs_x_e0:
			t0 = mem64[stack + frame.f1]
			if t0 == 0 then
				goto .ve_bs_x_e1
			end
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.oa]
			a1 = mem64[a1 + SideOut.ret1_id]
			a2 = mem64[stack + frame.ob]
			a2 = mem64[a2 + SideOut.ret1_id]
			invoke _ve_emit_eq_tmp
			.ve_bs_x_e1:
			t0 = mem64[stack + frame.fm]
			if t0 == 0 then
				goto .ve_bs_emit_close
			end
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.oa]
			a1 = mem64[a1 + SideOut.mem_ver]
			a2 = mem64[stack + frame.ob]
			a2 = mem64[a2 + SideOut.mem_ver]
			invoke _ve_emit_eq_mem
			goto .ve_bs_emit_close

			// ---- Opt-equiv obligations ----
			// Outputs in CT_OUT_MASK (+ SP, + x29/x30 on AArch64): Side A final == Side B final.
			// Callee-saved regs not listed as outputs: final == entry r<R>_0 on both sides.
			// Flags when CT_FLG_CLOB_FLAGS == 0: f*_A == f*_B and f*_B == f*_0!
			.ve_bs_opt:
			t0 = mem64[s_job + EquivJob.out_mask_a]
			// Always include stack pointer (rsp=4 / sp=31) in final_A == final_B
			a0 = 1
			a1 = mem64[s_job + EquivJob.sp_reg_a]
			while a1 >u 0 do
				a0 <<= 1
				a1 -= 1
			end
			t0 |= a0
			// On AArch64 also always compare x29 (FP) & x30 (LR)
			t1 = mem64[s_job + EquivJob.arch_a]
			if t1 == sapphire.ARCH_AARCH64 then
				movi @a0, (1 << 29) | (1 << 30)
				t0 |= a0
			end
			mem64[stack + frame.mask] = t0
			a0 = mem64[s_job + EquivJob.abi_a]
			invoke _ve_abi_cs_mask
			t1 = mem64[stack + frame.mask]
			t0 = t1
			t0 = ~t0
			t1 = r0
			t1 &= t0
			mem64[stack + frame.cmask] = t1
			// Count flag preservation obligations when CT_FLG_CLOB_FLAGS == 0
			t0 = mem64[s_job + EquivJob.ct_flags_a]
			t0 &= sapphire.CT_FLG_CLOB_FLAGS
			if t0 == 0 then
				t1 = mem64[stack + frame.n_eq]
				t1 += 4
				mem64[stack + frame.n_eq] = t1
			end
			// Count reachability equality obligation if either side has conditional reachability
			a0 = mem64[stack + frame.oa]
			a1 = mem64[a0 + SideOut.reach_id]
			a0 = mem64[stack + frame.ob]
			a0 = mem64[a0 + SideOut.reach_id]
			a0 |= a1
			if a0 ~= 0 then
				t1 = mem64[stack + frame.n_eq]
				t1 += 1
				mem64[stack + frame.n_eq] = t1
			end
			t0 = 0
			mem64[stack + frame.i] = t0
			.ve_bs_opt_cnt:
			t0 = mem64[stack + frame.i]
			t1 = mem64[s_job + EquivJob.nregs_a]
			if t0 >=u t1 then
				goto .ve_bs_opt_mem
			end
			a0 = mem64[stack + frame.mask]
			a1 = mem64[stack + frame.i]
			invoke _ve_bit_test
			if r0 ~= 0 then
				t0 = mem64[stack + frame.n_eq]
				t0 += 1
				mem64[stack + frame.n_eq] = t0
			end
			a0 = mem64[stack + frame.cmask]
			a1 = mem64[stack + frame.i]
			invoke _ve_bit_test
			if r0 ~= 0 then
				t0 = mem64[stack + frame.n_eq]
				t0 += 2
				mem64[stack + frame.n_eq] = t0
			end
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .ve_bs_opt_cnt
			.ve_bs_opt_mem:
			t0 = mem64[stack + frame.oa]
			t1 = mem64[t0 + SideOut.mem_ver]
			t0 = mem64[stack + frame.ob]
			t0 = mem64[t0 + SideOut.mem_ver]
			t0 |= t1
			if t0 ~= 0 then
				t0 = 1
				mem64[stack + frame.fm] = t0
				t1 = mem64[stack + frame.n_eq]
				t1 += 1
				mem64[stack + frame.n_eq] = t1
			end
			t0 = mem64[stack + frame.n_eq]
			if t0 ~= 0 then
				goto .ve_bs_opt_emit_vc
			end
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_vc_trivial
			invoke verify_expr.sb_puts
			goto .ve_bs_after_vc
			.ve_bs_opt_emit_vc:
			// Emit VC
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_vc_open
			invoke verify_expr.sb_puts
			t0 = 0
			mem64[stack + frame.i] = t0
			.ve_bs_opt_emit_lp:
			t0 = mem64[stack + frame.i]
			t1 = mem64[s_job + EquivJob.nregs_a]
			if t0 >=u t1 then
				goto .ve_bs_opt_emit_mem
			end
			a0 = mem64[stack + frame.mask]
			a1 = mem64[stack + frame.i]
			invoke _ve_bit_test
			if r0 == 0 then
				goto .ve_bs_opt_chk_cs
			end
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.i]
			t0 = mem64[stack + frame.i]
			t0 <<= 3
			t1 = mem64[stack + frame.oa]
			t1 += SideOut.regs
			t1 += t0
			a2 = mem64[t1]
			t1 = mem64[stack + frame.ob]
			t1 += SideOut.regs
			t1 += t0
			a3 = mem64[t1]
			invoke _ve_emit_eq_reg
			goto .ve_bs_opt_emit_nx
			.ve_bs_opt_chk_cs:
			a0 = mem64[stack + frame.cmask]
			a1 = mem64[stack + frame.i]
			invoke _ve_bit_test
			if r0 == 0 then
				goto .ve_bs_opt_emit_nx
			end
			// Side A final == entry r<R>_0
			t0 = mem64[stack + frame.i]
			t0 <<= 3
			t1 = mem64[stack + frame.oa]
			t1 += SideOut.regs
			t1 += t0
			a2 = mem64[t1]
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.i]
			a3 = 0
			invoke _ve_emit_eq_reg
			// Side B final == entry r<R>_0
			t0 = mem64[stack + frame.i]
			t0 <<= 3
			t1 = mem64[stack + frame.ob]
			t1 += SideOut.regs
			t1 += t0
			a3 = mem64[t1]
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.i]
			a2 = 0
			invoke _ve_emit_eq_reg
			.ve_bs_opt_emit_nx:
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .ve_bs_opt_emit_lp
			.ve_bs_opt_emit_mem:
			t0 = mem64[stack + frame.fm]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.oa]
				a1 = mem64[a1 + SideOut.mem_ver]
				a2 = mem64[stack + frame.ob]
				a2 = mem64[a2 + SideOut.mem_ver]
				invoke _ve_emit_eq_mem
			end
			// Emit flag preservation & equality when CT_FLG_CLOB_FLAGS == 0
			t0 = mem64[s_job + EquivJob.ct_flags_a]
			t0 &= sapphire.CT_FLG_CLOB_FLAGS
			if t0 == 0 then
				t1 = 0
				mem64[stack + frame.i] = t1
				.ve_bs_opt_flg_lp:
				t1 = mem64[stack + frame.i]
				if t1 >=u 4 then
					goto .ve_bs_opt_flg_dn
				end
				// Emit ` (= f<k>_<va> f<k>_<vb>) (= f<k>_<vb> f<k>_0)`
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ve_eq_open
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				t1 = mem64[stack + frame.i]
				match t1
					when 0 then
						addr.near @a1, .ve_s_fz
					when 1 then
						addr.near @a1, .ve_s_fn
					when 2 then
						addr.near @a1, .ve_s_fc
					else
						addr.near @a1, .ve_s_fv
				end
				invoke verify_expr.sb_puts
				t1 = mem64[stack + frame.i]
				t1 <<= 3
				t1 += SideOut.flags
				a2 = mem64[stack + frame.oa]
				a1 = mem64[a2 + t1]
				a0 = mem64[stack + frame.sb]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.sb]
				t1 = mem64[stack + frame.i]
				match t1
					when 0 then
						addr.near @a1, .ve_s_fz
					when 1 then
						addr.near @a1, .ve_s_fn
					when 2 then
						addr.near @a1, .ve_s_fc
					else
						addr.near @a1, .ve_s_fv
				end
				invoke verify_expr.sb_puts
				t1 = mem64[stack + frame.i]
				t1 <<= 3
				t1 += SideOut.flags
				a2 = mem64[stack + frame.ob]
				a1 = mem64[a2 + t1]
				a0 = mem64[stack + frame.sb]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
				// Also require f<k>_B == f<k>_0 (strict flag preservation)
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ve_eq_open
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				t1 = mem64[stack + frame.i]
				match t1
					when 0 then
						addr.near @a1, .ve_s_fz
					when 1 then
						addr.near @a1, .ve_s_fn
					when 2 then
						addr.near @a1, .ve_s_fc
					else
						addr.near @a1, .ve_s_fv
				end
				invoke verify_expr.sb_puts
				t1 = mem64[stack + frame.i]
				t1 <<= 3
				t1 += SideOut.flags
				a2 = mem64[stack + frame.ob]
				a1 = mem64[a2 + t1]
				a0 = mem64[stack + frame.sb]
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.sb]
				t1 = mem64[stack + frame.i]
				match t1
					when 0 then
						addr.near @a1, .ve_s_fz
					when 1 then
						addr.near @a1, .ve_s_fn
					when 2 then
						addr.near @a1, .ve_s_fc
					else
						addr.near @a1, .ve_s_fv
				end
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = 0
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
				t1 = mem64[stack + frame.i]
				t1 += 1
				mem64[stack + frame.i] = t1
				goto .ve_bs_opt_flg_lp
				.ve_bs_opt_flg_dn:
			end
			// Emit reachability equality if needed
			a0 = mem64[stack + frame.oa]
			a1 = mem64[a0 + SideOut.reach_id]
			a0 = mem64[stack + frame.ob]
			a2 = mem64[a0 + SideOut.reach_id]
			t0 = a1
			t0 |= a2
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ve_eq_open
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.oa]
				t0 = mem64[a0 + SideOut.reach_id]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .ve_s_true
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .ve_s_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.oa]
					a1 = mem64[a0 + SideOut.reach_id]
					a0 = mem64[stack + frame.sb]
					invoke verify_expr.sb_put_u64
				end
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.ob]
				t0 = mem64[a0 + SideOut.reach_id]
				a0 = mem64[stack + frame.sb]
				if t0 == 0 then
					addr.near @a1, .ve_s_true
					invoke verify_expr.sb_puts
				else
					addr.near @a1, .ve_s_pc
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.ob]
					a1 = mem64[a0 + SideOut.reach_id]
					a0 = mem64[stack + frame.sb]
					invoke verify_expr.sb_put_u64
				end
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end

			.ve_bs_emit_close:
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ve_vc_close
			invoke verify_expr.sb_puts
			.ve_bs_after_vc:

			// Optional --emit-smt -
			t0 = mem64[s_cfg + cli.CFG_EMIT_SMT]
			if t0 == 0 then
				goto .ve_bs_no_emit
			end
			t1 = mem8[t0]
			if t1 ~= '-' then
				goto .ve_bs_no_emit
			end
			t1 = mem8[t0 + 1]
			if t1 ~= 0 then
				goto .ve_bs_no_emit
			end
			a0 = 1
			t1 = mem64[stack + frame.sb]
			a1 = mem64[t1 + verify_expr.StrBuf.data]
			a2 = mem64[t1 + verify_expr.StrBuf.len]
			invoke sys.write_fd
			.ve_bs_no_emit:
			// Zero obligations => trivially proven
			t0 = mem64[stack + frame.n_eq]
			if t0 ~= 0 then
				goto .ve_bs_solve
			end
			t0 = VE_PST_PROVEN
			mem64[stack + frame.status] = t0
			r0 = t0
			goto .ve_bs_store_ok
			.ve_bs_solve:
			if s_sol ~= 0 then
				goto .ve_bs_have_sol
			end
			t0 = mem64[s_cfg + cli.CFG_EMIT_SMT]
			if t0 ~= 0 then
				t1 = mem8[t0]
				if t1 == '-' then
					t0 = mem8[t0 + 1]
					if t0 == 0 then
						addr.near @t0, .ve_m_emit_only
						mem64[stack + frame.detail] = t0
						r0 = VE_PST_UNPROVEN
						goto .ve_bs_store_fail
					end
				end
			end
			addr.near @t0, .ve_m_noslv
			mem64[stack + frame.detail] = t0
			r0 = VE_PST_UNPROVEN
			goto .ve_bs_store_fail
			.ve_bs_have_sol:
			a0 = mem64[s_job + EquivJob.solver_proc]
			a1 = s_sol
			t1 = mem64[stack + frame.sb]
			a2 = mem64[t1 + verify_expr.StrBuf.data]
			a3 = mem64[t1 + verify_expr.StrBuf.len]
			a4 = s_to
			a5 = 0
			invoke verify._pc_run_solver
			if r0 == VE_SOLVE_UNSAT then
				t0 = VE_PST_PROVEN
				mem64[stack + frame.status] = t0
				r0 = t0
				goto .ve_bs_store_ok
			end
			if r0 ~= VE_SOLVE_SAT then
				addr.near @t0, .ve_m_unk
				mem64[stack + frame.detail] = t0
				r0 = VE_PST_UNPROVEN
				goto .ve_bs_store_fail
			end
			// SAT: divergence counterexample
			if s_opt ~= 0 then
				addr.near @t0, .ve_m_opt_div
			else
				addr.near @t0, .ve_m_xabi_div
			end
			mem64[stack + frame.detail] = t0
			if s_opt == 0 then
				t0 = 0x3F
				a3 = t0
				a4 = 0
			else
				t0 = mem64[s_job + EquivJob.in_mask_a]
				if t0 ~= 0 then
					a3 = t0
				else
					// fallback: all entry registers
					t0 = 1
					t1 = mem64[s_job + EquivJob.nregs_a]
					.ve_bs_mk_mask:
					if t1 == 0 then
						goto .ve_bs_mk_dn
					end
					t0 <<= 1
					t1 -= 1
					goto .ve_bs_mk_mask
					.ve_bs_mk_dn:
					t0 -= 1
					a3 = t0
				end
				a4 = 1
			end
			a0 = mem64[stack + frame.sb]
			a1 = s_sol
			a2 = s_to
			a5 = mem64[s_job + EquivJob.solver_proc]
			invoke _ve_extract_cex
			mem64[stack + frame.cex] = r0
			t0 = VE_PST_VIOLATED
			mem64[stack + frame.status] = t0
			r0 = t0
			goto .ve_bs_store_viol

			.ve_bs_store_ok:
			mem64[s_job + EquivJob.status] = r0
			t0 = 0
			mem64[s_job + EquivJob.detail] = t0
			mem64[s_job + EquivJob.cex] = t0
			goto .ve_bs_ret
			.ve_bs_store_fail:
			mem64[stack + frame.status] = r0
			mem64[s_job + EquivJob.status] = r0
			t0 = mem64[stack + frame.detail]
			mem64[s_job + EquivJob.detail] = t0
			t0 = 0
			mem64[s_job + EquivJob.cex] = t0
			goto .ve_bs_ret
			.ve_bs_store_viol:
			mem64[s_job + EquivJob.status] = r0
			t0 = mem64[stack + frame.detail]
			mem64[s_job + EquivJob.detail] = t0
			t0 = mem64[stack + frame.cex]
			mem64[s_job + EquivJob.cex] = t0
			.ve_bs_ret:
		end
		ret
	end
.ve_vc_open:   byte "(assert (not (and", 0
.ve_vc_close:  byte ")))\n(check-sat)\n", 0
.ve_vc_trivial: byte "(assert false)\n(check-sat)\n", 0
.ve_m_mixed:   byte "cross-ABI equivalence with stack and non-stack memory writes is unsupported", 0
.ve_m_in_bad:  byte "incompatible or non-canonical input contract across ABIs", 0
.ve_m_out_bad: byte "incompatible or non-canonical output contract across ABIs", 0
.ve_eq_open:   byte " (= ", 0
.ve_s_true:    byte "true", 0
.ve_s_pc:      byte "pc_", 0
.ve_s_fz:      byte "fz_", 0
.ve_s_fn:      byte "fn_", 0
.ve_s_fc:      byte "fc_", 0
.ve_s_fv:      byte "fv_", 0
.ve_m_noslv:   byte "SMT solver (unown) not found; pass --solver <path>", 0
.ve_m_emit_only: byte "SMT emitted without solver", 0
.ve_m_unk:     byte "SMT solver returned unknown or timed out", 0
.ve_m_xabi_div: byte "cross-ABI divergence", 0
.ve_m_opt_div: byte "optimizer semantic divergence", 0

align 4
// _ve_report_job(arg0=job*, arg1=is_json, arg2=json_first_ptr, arg3=mode,
//                arg4=name_a, arg5=name_b)
_ve_report_job:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		let s_job @ abi.s0, s_json @ abi.s1, s_first @ abi.s2, s_mode @ abi.s3, s_na @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nb: u64, sym: u64, status: u64, detail: u64, cex: u64), align 16
			s_job = a0
			s_json = a1
			s_first = a2
			s_mode = a3
			s_na = a4
			mem64[stack + frame.nb] = a5
			t0 = mem64[s_job + EquivJob.sym_name]
			mem64[stack + frame.sym] = t0
			t0 = mem64[s_job + EquivJob.status]
			mem64[stack + frame.status] = t0
			t0 = mem64[s_job + EquivJob.detail]
			mem64[stack + frame.detail] = t0
			t0 = mem64[s_job + EquivJob.cex]
			mem64[stack + frame.cex] = t0
			if s_json ~= 0 then
				goto .ve_rj_json
			end
			// ---- Text mode ----
			t0 = mem64[stack + frame.status]
			if t0 == VE_PST_PROVEN then
				if s_mode == 0 then
					a0 = 1
					addr.near @a1, .ve_t_equiv
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.sym]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_lp
					invoke sys.write_cstr
					a0 = 1
					a1 = s_na
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_eqeq
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.nb]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_rpnl
					invoke sys.write_cstr
				else
					a0 = 1
					addr.near @a1, .ve_t_prov
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.sym]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_optpfx
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.nb]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_rpnl
					invoke sys.write_cstr
				end
			else
				t0 = mem64[stack + frame.status]
				if t0 == VE_PST_VIOLATED then
					a0 = 1
					addr.near @a1, .ve_t_viol
					invoke sys.write_cstr
				a0 = 1
				a1 = mem64[stack + frame.sym]
				invoke sys.write_cstr
				a0 = 1
				addr.near @a1, .ve_t_dash
				invoke sys.write_cstr
				if s_mode == 0 then
					a0 = 1
					addr.near @a1, .ve_t_xdiv1
					invoke sys.write_cstr
					a0 = 1
					a1 = s_na
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_xdiv2
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.nb]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_rp
					invoke sys.write_cstr
				else
					a0 = 1
					addr.near @a1, .ve_t_odiv
					invoke sys.write_cstr
				end
				t0 = mem64[stack + frame.cex]
				if t0 ~= 0 then
					a0 = 1
					addr.near @a1, .ve_t_cex1
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.cex]
					invoke sys.write_cstr
					a0 = 1
					addr.near @a1, .ve_t_rb
					invoke sys.write_cstr
				end
				a0 = 1
				addr.near @a1, .ve_t_nl
				invoke sys.write_cstr
				else
					a0 = 1
					addr.near @a1, .ve_t_unp
					invoke sys.write_cstr
					a0 = 1
					a1 = mem64[stack + frame.sym]
					invoke sys.write_cstr
					t0 = mem64[stack + frame.detail]
					if t0 ~= 0 then
						a0 = 1
						addr.near @a1, .ve_t_dash
						invoke sys.write_cstr
						a0 = 1
						a1 = mem64[stack + frame.detail]
						invoke sys.write_cstr
					end
					a0 = 1
					addr.near @a1, .ve_t_nl
					invoke sys.write_cstr
				end
			end
			goto .ve_rj_ret

			.ve_rj_json:
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			t0 = mem64[s_first]
			if t0 == 0 then
				addr.near @a0, .ve_j_comma
				invoke sys.out_cstr
			else
				t1 = 0
				mem64[s_first] = t1
			end
			addr.near @a0, .ve_j_sym
			invoke sys.out_cstr
			a0 = mem64[stack + frame.sym]
			invoke sys.out_json_cstr
			addr.near @a0, .ve_j_st
			invoke sys.out_cstr
			t0 = mem64[stack + frame.status]
			if t0 == VE_PST_PROVEN then
				addr.near @a0, .ve_j_pr
			elseif t0 == VE_PST_VIOLATED then
				addr.near @a0, .ve_j_vi
			else
				addr.near @a0, .ve_j_un
			end
			invoke sys.out_cstr
			addr.near @a0, .ve_j_q
			invoke sys.out_cstr
			if s_mode ~= 0 then
				addr.near @a0, .ve_j_tgt
				invoke sys.out_cstr
				a0 = s_na
				invoke sys.out_json_cstr
			end
			t0 = mem64[s_job + EquivJob.fail_line]
			if t0 ~= 0 then
				addr.near @a0, .ve_j_line
				invoke sys.out_cstr
				a0 = mem64[s_job + EquivJob.fail_line]
				invoke sys.out_dec
			end
			t0 = mem64[stack + frame.detail]
			if t0 ~= 0 then
				addr.near @a0, .ve_j_det
				invoke sys.out_cstr
				a0 = mem64[stack + frame.detail]
				invoke sys.out_json_cstr
			end
			t0 = mem64[stack + frame.cex]
			if t0 ~= 0 then
				addr.near @a0, .ve_j_cex
				invoke sys.out_cstr
				a0 = mem64[stack + frame.cex]
				invoke sys.out_json_cstr
			end
			addr.near @a0, .ve_j_end
			invoke sys.out_cstr
			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			.ve_rj_ret:
		end
		ret
	end
.ve_t_equiv:   byte "[EQUIV   ] ", 0
.ve_t_prov:    byte "[PROVEN  ] ", 0
.ve_t_viol:    byte "[VIOLATED] ", 0
.ve_t_unp:     byte "[UNPROVEN] ", 0
.ve_t_lp:      byte " (", 0
.ve_t_eqeq:    byte " == ", 0
.ve_t_rpnl:    byte ")\n", 0
.ve_t_optpfx:  byte " (--opt none == --opt ", 0
.ve_t_dash:    byte " -- ", 0
.ve_t_xdiv1:   byte "cross-ABI divergence (", 0
.ve_t_xdiv2:   byte " != ", 0
.ve_t_rp:      byte ")", 0
.ve_t_odiv:    byte "optimizer semantic divergence", 0
.ve_t_cex1:    byte " [counterexample: ", 0
.ve_t_rb:      byte "]", 0
.ve_t_nl:      byte "\n", 0
.ve_j_comma:   byte ",", 0
.ve_j_sym:     byte "{\"symbol\":", 0
.ve_j_st:      byte ",\"status\":\"", 0
.ve_j_pr:      byte "proven", 0
.ve_j_vi:      byte "violated", 0
.ve_j_un:      byte "unproven", 0
.ve_j_q:       byte "\"", 0
.ve_j_tgt:     byte ",\"target\":", 0
.ve_j_line:    byte ",\"line\":", 0
.ve_j_det:     byte ",\"detail\":", 0
.ve_j_cex:     byte ",\"counterexample\":", 0
.ve_j_end:     byte "}", 0

align 4
// _ve_fill_sideargs(arg0=SideArgs*, arg1=EquivJob*, arg2=side, arg3=sym2stmt, arg4=cd*, arg5=ct_idx)
_ve_fill_sideargs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = a0
		mem64[t0 + SideArgs.cd] = a4
		mem64[t0 + SideArgs.ct_idx] = a5
		mem64[t0 + SideArgs.sym2stmt] = a3
		mem64[t0 + SideArgs.side] = a2
		t1 = a1
		t1 += EquivJob.smt
		mem64[t0 + SideArgs.sb] = t1
		t1 = mem64[a1 + EquivJob.same_isa]
		mem64[t0 + SideArgs.same_isa] = t1
		t1 = mem64[a1 + EquivJob.active_in]
		mem64[t0 + SideArgs.active_in] = t1
		if a2 == 0 then
			t1 = mem64[a1 + EquivJob.arch_a]
			mem64[t0 + SideArgs.arch] = t1
			t1 = mem64[a1 + EquivJob.abi_a]
			mem64[t0 + SideArgs.abi] = t1
			t1 = mem64[a1 + EquivJob.nregs_a]
			mem64[t0 + SideArgs.nregs] = t1
			t1 = mem64[a1 + EquivJob.sp_reg_a]
			mem64[t0 + SideArgs.sp_reg] = t1
			t1 = 1
			mem64[t0 + SideArgs.next_id] = t1
			t1 = a1
			t1 += EquivJob.out_a
			mem64[t0 + SideArgs.out] = t1
		else
			t1 = mem64[a1 + EquivJob.arch_b]
			mem64[t0 + SideArgs.arch] = t1
			t1 = mem64[a1 + EquivJob.abi_b]
			mem64[t0 + SideArgs.abi] = t1
			t1 = mem64[a1 + EquivJob.nregs_b]
			mem64[t0 + SideArgs.nregs] = t1
			t1 = mem64[a1 + EquivJob.sp_reg_b]
			mem64[t0 + SideArgs.sp_reg] = t1
			t1 = a1
			t1 += EquivJob.out_a
			t1 = mem64[t1 + SideOut.next_id]
			mem64[t0 + SideArgs.next_id] = t1
			t1 = a1
			t1 += EquivJob.out_b
			mem64[t0 + SideArgs.out] = t1
		end
		ret
	end

align 4
// run_equiv_cmd(arg0=CliCfg*) -> ret0=exit_code
run_equiv_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cfg @ abi.s0, s_in @ abi.s1, s_snap @ abi.s2, s_t0 @ abi.s3, s_t1 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(solver: u64, timeout: u64, is_json: u64, jobs_ptr: u64, jobs_len: u64, jobs_cap: u64, jidx: u64, cti: u64, cdptr: u64, jobptr: u64, actx: u64, sym2stmt: u64, abi_a_name: u64, abi_b_name: u64, json_first: u64, n_proven: u64, n_violated: u64, n_unproven: u64, slot: u64, slot_bit: u64, status: u64, sa_ptr: u64, sa: u8[SideArgs.SIZE], sproc: u8[sys.SP_SIZE]), align 16
			s_cfg = a0
			t0 = mem64[s_cfg + cli.CFG_IN]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, .re_m_noin
				invoke sys.write_cstr
				r0 = 2
				goto .re_ret
			end
			s_in = t0
			t0 = mem64[s_cfg + cli.CFG_NTARGETS]
			if t0 ~= 2 then
				a0 = 2
				addr.near @a1, .re_m_need2
				invoke sys.write_cstr
				r0 = 2
				goto .re_ret
			end
			invoke toml.discover_and_load
			if r0 == 0 then
				r0 = 1
				goto .re_ret
			end
			invoke toml.discover_std
			// Warm cwd and stdin
			invoke sys.getcwd
			t0 = mem8[s_in]
			if t0 == '-' then
				t1 = mem8[s_in + 1]
				if t1 == 0 then
					a0 = s_in
					invoke sys.read_file
				end
			end
			// Snapshot base State
			a0 = sapphire.ST_SIZE
			invoke sys.alloc
			s_snap = r0
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[s_snap + t0] = t1
				t0 += 8
			end
			// Resolve solver, timeout, output mode
			addr_stack @a0, frame.sproc
			invoke sys.solver_proc_init
			a0 = mem64[s_cfg + cli.CFG_SOLVER]
			invoke sys.find_solver
			mem64[stack + frame.solver] = r0
			t0 = mem64[s_cfg + cli.CFG_TIMEOUT]
			mem64[stack + frame.timeout] = t0
			t0 = mem64[s_cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.is_json] = t0
			// Target strings
			t0 = s_cfg
			t0 += cli.CFG_TARGETS
			t0 = mem64[t0]
			s_t0 = t0
			t0 = s_cfg
			t0 += cli.CFG_TARGETS
			t0 += 8
			t0 = mem64[t0]
			s_t1 = t0
			// Canonical ABI names
			a0 = s_t0
			invoke cli.parse_target
			mem64[stack + frame.abi_a_name] = r0
			a0 = s_t1
			invoke cli.parse_target
			mem64[stack + frame.abi_b_name] = r0
			// Init counters and jobs array
			t0 = 0
			mem64[stack + frame.json_first] = t0
			mem64[stack + frame.n_proven] = t0
			mem64[stack + frame.n_violated] = t0
			mem64[stack + frame.n_unproven] = t0
			mem64[stack + frame.jobs_ptr] = t0
			mem64[stack + frame.jobs_len] = t0
			mem64[stack + frame.jobs_cap] = t0
			t0 = mem64[stack + frame.is_json]
			if t0 == 0 then
				goto .re_no_jopen
			end
			a0 = 1
			addr.near @a1, .re_j_open
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.abi_a_name]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .re_j_sep
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.abi_b_name]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .re_j_arr
			invoke sys.write_cstr
			t0 = 1
			mem64[stack + frame.json_first] = t0
			.re_no_jopen:
			// Side A assembly
			a0 = s_in
			a1 = s_snap
			a2 = s_t0
			a3 = -1
			addr_stack @a4, frame.actx
			addr_stack @a5, frame.sym2stmt
			invoke _ve_assemble_side
			if r0 == 0 then
				goto .re_asm_fail
			end
			addr_stack @t0, frame.sa
			mem64[stack + frame.sa_ptr] = t0
			// Collect matching contracted non-callback routines
			t0 = 0
			mem64[stack + frame.cti] = t0
			.re_a_lp:
			t0 = mem64[stack + frame.cti]
			t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if t0 >=u t1 then
				goto .re_a_dn
			end
			t0 = sapphire.CT_SIZE
			t1 = mem64[stack + frame.cti]
			t0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			mem64[stack + frame.cdptr] = t0
			t1 = mem64[t0 + sapphire.CT_FLAGS]
			t1 &= sapphire.CT_FLG_CALLBACK
			if t1 ~= 0 then
				goto .re_a_nx
			end
			a0 = mem64[stack + frame.cdptr]
			a0 = mem64[a0 + sapphire.CT_MOD]
			invoke core.mod_ptr
			a0 = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[stack + frame.cdptr]
			a1 = mem64[t0 + sapphire.CT_NAME]
			invoke _ve_only_matches
			if r0 == 0 then
				goto .re_a_nx
			end
			// Allocate and initialize EquivJob
			a0 = EquivJob.SIZE
			invoke sys.alloc
			mem64[stack + frame.jobptr] = r0
			t0 = r0
			t1 = 0
			mem64[t0 + EquivJob.ct_idx_b] = t1
			mem64[t0 + EquivJob.abi_b] = t1
			mem64[t0 + EquivJob.arch_b] = t1
			mem64[t0 + EquivJob.nregs_b] = t1
			mem64[t0 + EquivJob.sp_reg_b] = t1
			mem64[t0 + EquivJob.active_in] = t1
			mem64[t0 + EquivJob.same_isa] = t1
			mem64[t0 + EquivJob.detail] = t1
			mem64[t0 + EquivJob.cex] = t1
			mem64[t0 + EquivJob.fail_line] = t1
			mem64[t0 + EquivJob.target_name] = t1
			t1 = VE_PST_UNPROVEN
			mem64[t0 + EquivJob.status] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_NAME]
			mem64[t0 + EquivJob.sym_name] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_MOD]
			a0 = t1
			invoke core.mod_ptr
			t1 = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[stack + frame.jobptr]
			mem64[t0 + EquivJob.mod_name] = t1
			t1 = mem64[stack + frame.cti]
			mem64[t0 + EquivJob.ct_idx_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_IN_MASK]
			mem64[t0 + EquivJob.in_mask_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_OUT_MASK]
			mem64[t0 + EquivJob.out_mask_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_FLAGS]
			mem64[t0 + EquivJob.ct_flags_a] = t1
			t1 = mem64[state + sapphire.ST_ABI]
			mem64[t0 + EquivJob.abi_a] = t1
			t1 = mem64[state + sapphire.ST_ARCH]
			mem64[t0 + EquivJob.arch_a] = t1
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = 32
				mem64[t0 + EquivJob.nregs_a] = t1
				t1 = 31
				mem64[t0 + EquivJob.sp_reg_a] = t1
			else
				t1 = 16
				mem64[t0 + EquivJob.nregs_a] = t1
				t1 = 4
				mem64[t0 + EquivJob.sp_reg_a] = t1
			end
			// Compute active canonical input slots
			t0 = 0
			mem64[stack + frame.slot] = t0
			t1 = 1
			mem64[stack + frame.slot_bit] = t1
			.re_slot_lp:
			t0 = mem64[stack + frame.slot]
			if t0 >=u 7 then
				goto .re_slot_dn
			end
			t0 = mem64[stack + frame.jobptr]
			a0 = mem64[t0 + EquivJob.abi_a]
			a1 = mem64[stack + frame.slot]
			invoke _ve_abi_slot_reg
			if r0 <s 0 then
				goto .re_slot_nx
			end
			a1 = r0
			t0 = mem64[stack + frame.jobptr]
			a0 = mem64[t0 + EquivJob.in_mask_a]
			invoke _ve_bit_test
			if r0 == 0 then
				goto .re_slot_nx
			end
			t0 = mem64[stack + frame.jobptr]
			t1 = mem64[stack + frame.slot_bit]
			a0 = mem64[t0 + EquivJob.active_in]
			a0 |= t1
			mem64[t0 + EquivJob.active_in] = a0
			.re_slot_nx:
			t0 = mem64[stack + frame.slot_bit]
			t0 <<= 1
			mem64[stack + frame.slot_bit] = t0
			t0 = mem64[stack + frame.slot]
			t0 += 1
			mem64[stack + frame.slot] = t0
			goto .re_slot_lp
			.re_slot_dn:
			// Init per-job StrBuf
			t0 = mem64[stack + frame.jobptr]
			t0 += EquivJob.smt
			a0 = t0
			a1 = 4096
			invoke verify_expr.sb_init
			// Fill SideArgs and run Side A symbolic execution
			a0 = mem64[stack + frame.sa_ptr]
			a1 = mem64[stack + frame.jobptr]
			a2 = 0
			a3 = mem64[stack + frame.sym2stmt]
			a4 = mem64[stack + frame.cdptr]
			a5 = mem64[stack + frame.cti]
			invoke _ve_fill_sideargs
			a0 = mem64[stack + frame.sa_ptr]
			invoke _ve_sym_exec_side
			if r0 ~= 0 then
				goto .re_a_push
			end
			t0 = mem64[stack + frame.jobptr]
			t1 = t0
			t1 += EquivJob.out_a
			a0 = mem64[t1 + SideOut.detail]
			if a0 == 0 then
				addr.near @a0, .re_m_sidefail
			end
			mem64[t0 + EquivJob.detail] = a0
			a0 = mem64[t1 + SideOut.fail_line]
			mem64[t0 + EquivJob.fail_line] = a0
			.re_a_push:
			addr_stack @a0, frame.jobs_ptr
			addr_stack @a1, frame.jobs_len
			addr_stack @a2, frame.jobs_cap
			a3 = mem64[stack + frame.jobptr]
			invoke verify._pc_push_u64
			.re_a_nx:
			t0 = mem64[stack + frame.cti]
			t0 += 1
			mem64[stack + frame.cti] = t0
			goto .re_a_lp
			.re_a_dn:
			// Side B assembly
			a0 = s_in
			a1 = s_snap
			a2 = s_t1
			a3 = -1
			addr_stack @a4, frame.actx
			addr_stack @a5, frame.sym2stmt
			invoke _ve_assemble_side
			if r0 == 0 then
				goto .re_asm_fail
			end
			// Evaluate all jobs
			t0 = 0
			mem64[stack + frame.jidx] = t0
			.re_j_lp:
			t0 = mem64[stack + frame.jidx]
			t1 = mem64[stack + frame.jobs_len]
			if t0 >=u t1 then
				goto .re_j_dn
			end
			t0 = mem64[stack + frame.jobs_ptr]
			t1 = mem64[stack + frame.jidx]
			t0 = mem64[t0 + t1 * 8]
			mem64[stack + frame.jobptr] = t0
			t1 = mem64[t0 + EquivJob.detail]
			if t1 ~= 0 then
				goto .re_j_failed
			end
			a0 = mem64[t0 + EquivJob.mod_name]
			a1 = mem64[t0 + EquivJob.sym_name]
			invoke _ve_find_contract_by_mod_name
			if r0 <s 0 then
				t0 = mem64[stack + frame.jobptr]
				addr.near @t1, .re_m_nob
				mem64[t0 + EquivJob.detail] = t1
				goto .re_j_failed
			end
			mem64[stack + frame.cti] = r0
			t0 = sapphire.CT_SIZE
			t0 *= r0
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			mem64[stack + frame.cdptr] = t0
			t0 = mem64[stack + frame.jobptr]
			t1 = mem64[stack + frame.cti]
			mem64[t0 + EquivJob.ct_idx_b] = t1
			t1 = mem64[stack + frame.cdptr]
			a0 = mem64[t1 + sapphire.CT_IN_MASK]
			mem64[t0 + EquivJob.in_mask_b] = a0
			a0 = mem64[t1 + sapphire.CT_OUT_MASK]
			mem64[t0 + EquivJob.out_mask_b] = a0
			a0 = mem64[t1 + sapphire.CT_FLAGS]
			mem64[t0 + EquivJob.ct_flags_b] = a0
			t1 = mem64[state + sapphire.ST_ABI]
			mem64[t0 + EquivJob.abi_b] = t1
			t1 = mem64[state + sapphire.ST_ARCH]
			mem64[t0 + EquivJob.arch_b] = t1
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = 32
				mem64[t0 + EquivJob.nregs_b] = t1
				t1 = 31
				mem64[t0 + EquivJob.sp_reg_b] = t1
			else
				t1 = 16
				mem64[t0 + EquivJob.nregs_b] = t1
				t1 = 4
				mem64[t0 + EquivJob.sp_reg_b] = t1
			end
			a0 = mem64[stack + frame.sa_ptr]
			a1 = mem64[stack + frame.jobptr]
			a2 = 1
			a3 = mem64[stack + frame.sym2stmt]
			a4 = mem64[stack + frame.cdptr]
			a5 = mem64[stack + frame.cti]
			invoke _ve_fill_sideargs
			a0 = mem64[stack + frame.sa_ptr]
			invoke _ve_sym_exec_side
			if r0 == 0 then
				t0 = mem64[stack + frame.jobptr]
				t1 = t0
				t1 += EquivJob.out_b
				a0 = mem64[t1 + SideOut.detail]
				if a0 == 0 then
					addr.near @a0, .re_m_sidefail
				end
				mem64[t0 + EquivJob.detail] = a0
				a0 = mem64[t1 + SideOut.fail_line]
				mem64[t0 + EquivJob.fail_line] = a0
				goto .re_j_failed
			end
			a0 = mem64[stack + frame.jobptr]
			addr_stack @t0, frame.sproc
			mem64[a0 + EquivJob.solver_proc] = t0
			a1 = s_cfg
			a2 = mem64[stack + frame.solver]
			a3 = mem64[stack + frame.timeout]
			a4 = 0
			invoke _ve_build_and_solve
			t0 = mem64[stack + frame.jobptr]
			mem64[t0 + EquivJob.status] = r0
			goto .re_j_reported
			.re_j_failed:
			t0 = mem64[stack + frame.jobptr]
			t1 = VE_PST_UNPROVEN
			mem64[t0 + EquivJob.status] = t1
			t1 = mem64[t0 + EquivJob.detail]
			if t1 == 0 then
				addr.near @t1, .re_m_sidefail
				mem64[t0 + EquivJob.detail] = t1
			end
			.re_j_reported:
			t0 = mem64[stack + frame.jobptr]
			t1 = mem64[t0 + EquivJob.status]
			if t1 == VE_PST_PROVEN then
				t0 = mem64[stack + frame.n_proven]
				t0 += 1
				mem64[stack + frame.n_proven] = t0
			else
				if t1 == VE_PST_VIOLATED then
					t0 = mem64[stack + frame.n_violated]
					t0 += 1
					mem64[stack + frame.n_violated] = t0
				else
					t0 = mem64[stack + frame.n_unproven]
					t0 += 1
					mem64[stack + frame.n_unproven] = t0
				end
			end
			a0 = mem64[stack + frame.jobptr]
			a1 = mem64[stack + frame.is_json]
			addr_stack @a2, frame.json_first
			a3 = VE_MODE_EQUIV
			a4 = mem64[stack + frame.abi_a_name]
			a5 = mem64[stack + frame.abi_b_name]
			invoke _ve_report_job
			t0 = mem64[stack + frame.jidx]
			t0 += 1
			mem64[stack + frame.jidx] = t0
			goto .re_j_lp
			.re_j_dn:
			addr_stack @a0, frame.sproc
			a1 = 0
			invoke sys.solver_proc_close
			// Finish output
			t0 = mem64[stack + frame.is_json]
			if t0 == 0 then
				goto .re_text_sum
			end
			a0 = 1
			addr.near @a1, .re_j_sum1
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_proven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_j_sum2
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_violated]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_j_sum3
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_unproven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_j_sum4
			invoke sys.write_cstr
			t0 = mem64[stack + frame.n_violated]
			t1 = mem64[stack + frame.n_unproven]
			t0 |= t1
			if t0 == 0 then
				addr.near @a1, .re_j_true
			else
				addr.near @a1, .re_j_false
			end
			a0 = 1
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .re_j_end
			invoke sys.write_cstr
			goto .re_rc
			.re_text_sum:
			a0 = 1
			addr.near @a1, .re_t_sum1
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_proven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_t_sum2
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_violated]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_t_sum3
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_unproven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .re_t_sum4
			invoke sys.write_cstr
			.re_rc:
			t0 = mem64[stack + frame.n_violated]
			t1 = mem64[stack + frame.n_unproven]
			t0 |= t1
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			goto .re_ret
			.re_asm_fail:
			t0 = mem64[stack + frame.is_json]
			if t0 ~= 0 then
				a0 = 1
				addr.near @a1, .re_j_failclose
				invoke sys.write_cstr
			end
			r0 = 1
			.re_ret:
		end
		ret
	end
.re_m_noin:    byte "error: missing input file\n", 0
.re_m_need2:   byte "error: --equiv requires exactly two --target ABIs (e.g. --target sysv_x64,aapcs64)\n", 0
.re_m_sidefail: byte "symbolic execution failed", 0
.re_m_nob:     byte "routine not found in second target", 0
.re_j_open:    byte "{\"mode\":\"equiv\",\"targets\":[\"", 0
.re_j_sep:     byte "\",\"", 0
.re_j_arr:     byte "\"],\"routines\":[", 0
.re_j_sum1:    byte "],\"summary\":{\"proven\":", 0
.re_j_sum2:    byte ",\"violated\":", 0
.re_j_sum3:    byte ",\"unproven\":", 0
.re_j_sum4:    byte "},\"ok\":", 0
.re_j_true:    byte "true", 0
.re_j_false:   byte "false", 0
.re_j_end:     byte "}\n", 0
.re_j_failclose: byte "],\"summary\":{\"proven\":0,\"violated\":0,\"unproven\":0},\"ok\":false}\n", 0
.re_t_sum1:    byte "# equiv summary: ", 0
.re_t_sum2:    byte " proven, ", 0
.re_t_sum3:    byte " violated, ", 0
.re_t_sum4:    byte " unproven\n", 0

align 4
// run_opt_equiv_cmd(arg0=CliCfg*) -> ret0=exit_code
run_opt_equiv_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cfg @ abi.s0, s_in @ abi.s1, s_snap @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(solver: u64, timeout: u64, is_json: u64, opt_name: u64, opt_lvl: u64, jobs_ptr: u64, jobs_len: u64, jobs_cap: u64, jidx: u64, cti: u64, cdptr: u64, jobptr: u64, actx: u64, sym2stmt: u64, json_first: u64, n_proven: u64, n_violated: u64, n_unproven: u64, slot: u64, slot_bit: u64, ti: u64, ntgts: u64, target_ptr: u64, tgt_name: u64, asm_failed: u64, sa_ptr: u64, sa: u8[SideArgs.SIZE], sproc: u8[sys.SP_SIZE]), align 16
			s_cfg = a0
			t0 = mem64[s_cfg + cli.CFG_IN]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, .ro_m_noin
				invoke sys.write_cstr
				r0 = 2
				goto .ro_ret
			end
			s_in = t0
			t0 = mem64[s_cfg + cli.CFG_OPT_EQUIV]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, .ro_m_badopt
				invoke sys.write_cstr
				r0 = 2
				goto .ro_ret
			end
			mem64[stack + frame.opt_lvl] = t0
			if t0 == sapphire.OPT_LVL_SAFE then
				addr.near @a0, .ro_opt_safe
			else
				addr.near @a0, .ro_opt_max
			end
			mem64[stack + frame.opt_name] = a0
			invoke toml.discover_and_load
			if r0 == 0 then
				r0 = 1
				goto .ro_ret
			end
			invoke toml.discover_std
			invoke sys.getcwd
			t0 = mem8[s_in]
			if t0 == '-' then
				t1 = mem8[s_in + 1]
				if t1 == 0 then
					a0 = s_in
					invoke sys.read_file
				end
			end
			a0 = sapphire.ST_SIZE
			invoke sys.alloc
			s_snap = r0
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[s_snap + t0] = t1
				t0 += 8
			end
			addr_stack @a0, frame.sproc
			invoke sys.solver_proc_init
			a0 = mem64[s_cfg + cli.CFG_SOLVER]
			invoke sys.find_solver
			mem64[stack + frame.solver] = r0
			t0 = mem64[s_cfg + cli.CFG_TIMEOUT]
			mem64[stack + frame.timeout] = t0
			t0 = mem64[s_cfg + cli.CFG_FLAGS]
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				t0 = 1
			end
			mem64[stack + frame.is_json] = t0
			t0 = mem64[s_cfg + cli.CFG_NTARGETS]
			if t0 <=s 0 then
				t0 = 1
			end
			mem64[stack + frame.ntgts] = t0
			// Init counters and state flags
			t1 = 0
			mem64[stack + frame.json_first] = t1
			mem64[stack + frame.n_proven] = t1
			mem64[stack + frame.n_violated] = t1
			mem64[stack + frame.n_unproven] = t1
			mem64[stack + frame.asm_failed] = t1
			// JSON header
			t0 = mem64[stack + frame.is_json]
			if t0 == 0 then
				goto .ro_loop_start
			end
			a0 = 1
			addr.near @a1, .ro_j_open
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.opt_name]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .ro_j_tgts
			invoke sys.write_cstr
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ro_jname_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[stack + frame.ntgts]
			if t0 >=s t1 then
				goto .ro_jname_dn
			end
			if t0 ~= 0 then
				a0 = 1
				addr.near @a1, .ro_j_comma
				invoke sys.write_cstr
			end
			// determine target string
			t0 = mem64[s_cfg + cli.CFG_NTARGETS]
			if t0 <=s 0 then
				addr.near @a0, ve_host_target
			else
				t0 = mem64[stack + frame.ti]
				t0 <<= 3
				t1 = s_cfg
				t1 += cli.CFG_TARGETS
				t1 += t0
				a0 = mem64[t1]
			end
			invoke cli.parse_target
			mem64[stack + frame.tgt_name] = r0
			a0 = 1
			addr.near @a1, .ro_j_q
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.tgt_name]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .ro_j_q
			invoke sys.write_cstr
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ro_jname_lp
			.ro_jname_dn:
			a0 = 1
			addr.near @a1, .ro_j_arr
			invoke sys.write_cstr
			t0 = 1
			mem64[stack + frame.json_first] = t0
			.ro_loop_start:
			t0 = 0
			mem64[stack + frame.ti] = t0
			.ro_target_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[stack + frame.ntgts]
			if t0 >=s t1 then
				goto .ro_target_dn
			end
			// determine target string pointer
			t0 = mem64[s_cfg + cli.CFG_NTARGETS]
			if t0 <=s 0 then
				addr.near @t1, ve_host_target
			else
				t0 = mem64[stack + frame.ti]
				t0 <<= 3
				t1 = s_cfg
				t1 += cli.CFG_TARGETS
				t1 += t0
				t1 = mem64[t1]
			end
			mem64[stack + frame.target_ptr] = t1
			// fresh jobs list for this target
			t0 = 0
			mem64[stack + frame.jobs_ptr] = t0
			mem64[stack + frame.jobs_len] = t0
			mem64[stack + frame.jobs_cap] = t0
			// Side A (--opt none)
			a0 = s_in
			a1 = s_snap
			a2 = mem64[stack + frame.target_ptr]
			a3 = 0
			addr_stack @a4, frame.actx
			addr_stack @a5, frame.sym2stmt
			invoke _ve_assemble_side
			if r0 == 0 then
				t0 = 1
				mem64[stack + frame.asm_failed] = t0
				goto .ro_target_dn
			end
			t0 = mem64[state + sapphire.ST_ABI_NAME]
			if t0 == 0 then
				addr.near @t0, .ro_unk_abi
			end
			mem64[stack + frame.tgt_name] = t0
			// Text header only for multi-target runs
			t0 = mem64[stack + frame.is_json]
			if t0 ~= 0 then
				goto .ro_no_thdr
			end
			t1 = mem64[stack + frame.ntgts]
			if t1 <=s 1 then
				goto .ro_no_thdr
			end
			a0 = 1
			addr.near @a1, .ro_t_hdr
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.tgt_name]
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .ro_t_nl
			invoke sys.write_cstr
			.ro_no_thdr:
			addr_stack @t0, frame.sa
			mem64[stack + frame.sa_ptr] = t0
			// Collect jobs for side A
			t0 = 0
			mem64[stack + frame.cti] = t0
			.ro_a_lp:
			t0 = mem64[stack + frame.cti]
			t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
			if t0 >=u t1 then
				goto .ro_a_dn
			end
			t0 = sapphire.CT_SIZE
			t1 = mem64[stack + frame.cti]
			t0 *= t1
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			mem64[stack + frame.cdptr] = t0
			t1 = mem64[t0 + sapphire.CT_FLAGS]
			t1 &= sapphire.CT_FLG_CALLBACK
			if t1 ~= 0 then
				goto .ro_a_nx
			end
			a0 = mem64[stack + frame.cdptr]
			a0 = mem64[a0 + sapphire.CT_MOD]
			invoke core.mod_ptr
			a0 = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[stack + frame.cdptr]
			a1 = mem64[t0 + sapphire.CT_NAME]
			invoke _ve_only_matches
			if r0 == 0 then
				goto .ro_a_nx
			end
			a0 = EquivJob.SIZE
			invoke sys.alloc
			mem64[stack + frame.jobptr] = r0
			t0 = r0
			t1 = 0
			mem64[t0 + EquivJob.ct_idx_b] = t1
			mem64[t0 + EquivJob.abi_b] = t1
			mem64[t0 + EquivJob.arch_b] = t1
			mem64[t0 + EquivJob.nregs_b] = t1
			mem64[t0 + EquivJob.sp_reg_b] = t1
			mem64[t0 + EquivJob.active_in] = t1
			mem64[t0 + EquivJob.detail] = t1
			mem64[t0 + EquivJob.cex] = t1
			mem64[t0 + EquivJob.fail_line] = t1
			t1 = 1
			mem64[t0 + EquivJob.same_isa] = t1
			t1 = mem64[stack + frame.tgt_name]
			mem64[t0 + EquivJob.target_name] = t1
			t1 = VE_PST_UNPROVEN
			mem64[t0 + EquivJob.status] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_NAME]
			mem64[t0 + EquivJob.sym_name] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_MOD]
			a0 = t1
			invoke core.mod_ptr
			t1 = mem64[r0 + sapphire.MOD_NAME]
			t0 = mem64[stack + frame.jobptr]
			mem64[t0 + EquivJob.mod_name] = t1
			t1 = mem64[stack + frame.cti]
			mem64[t0 + EquivJob.ct_idx_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_IN_MASK]
			mem64[t0 + EquivJob.in_mask_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_OUT_MASK]
			mem64[t0 + EquivJob.out_mask_a] = t1
			t1 = mem64[stack + frame.cdptr]
			t1 = mem64[t1 + sapphire.CT_FLAGS]
			mem64[t0 + EquivJob.ct_flags_a] = t1
			t1 = mem64[state + sapphire.ST_ABI]
			mem64[t0 + EquivJob.abi_a] = t1
			t1 = mem64[state + sapphire.ST_ARCH]
			mem64[t0 + EquivJob.arch_a] = t1
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = 32
				mem64[t0 + EquivJob.nregs_a] = t1
				t1 = 31
				mem64[t0 + EquivJob.sp_reg_a] = t1
			else
				t1 = 16
				mem64[t0 + EquivJob.nregs_a] = t1
				t1 = 4
				mem64[t0 + EquivJob.sp_reg_a] = t1
			end
			t0 = mem64[stack + frame.jobptr]
			t0 += EquivJob.smt
			a0 = t0
			a1 = 4096
			invoke verify_expr.sb_init
			a0 = mem64[stack + frame.sa_ptr]
			a1 = mem64[stack + frame.jobptr]
			a2 = 0
			a3 = mem64[stack + frame.sym2stmt]
			a4 = mem64[stack + frame.cdptr]
			a5 = mem64[stack + frame.cti]
			invoke _ve_fill_sideargs
			a0 = mem64[stack + frame.sa_ptr]
			invoke _ve_sym_exec_side
			if r0 ~= 0 then
				goto .ro_a_push
			end
			t0 = mem64[stack + frame.jobptr]
			t1 = t0
			t1 += EquivJob.out_a
			a0 = mem64[t1 + SideOut.detail]
			if a0 == 0 then
				addr.near @a0, .ro_m_sidefail
			end
			mem64[t0 + EquivJob.detail] = a0
			a0 = mem64[t1 + SideOut.fail_line]
			mem64[t0 + EquivJob.fail_line] = a0
			.ro_a_push:
			addr_stack @a0, frame.jobs_ptr
			addr_stack @a1, frame.jobs_len
			addr_stack @a2, frame.jobs_cap
			a3 = mem64[stack + frame.jobptr]
			invoke verify._pc_push_u64
			.ro_a_nx:
			t0 = mem64[stack + frame.cti]
			t0 += 1
			mem64[stack + frame.cti] = t0
			goto .ro_a_lp
			.ro_a_dn:
			// Side B (--opt safe|max)
			a0 = s_in
			a1 = s_snap
			a2 = mem64[stack + frame.target_ptr]
			a3 = mem64[stack + frame.opt_lvl]
			addr_stack @a4, frame.actx
			addr_stack @a5, frame.sym2stmt
			invoke _ve_assemble_side
			if r0 == 0 then
				t0 = 1
				mem64[stack + frame.asm_failed] = t0
				goto .ro_target_dn
			end
			// Evaluate jobs
			t0 = 0
			mem64[stack + frame.jidx] = t0
			.ro_j_lp:
			t0 = mem64[stack + frame.jidx]
			t1 = mem64[stack + frame.jobs_len]
			if t0 >=u t1 then
				goto .ro_j_dn
			end
			t0 = mem64[stack + frame.jobs_ptr]
			t1 = mem64[stack + frame.jidx]
			t0 = mem64[t0 + t1 * 8]
			mem64[stack + frame.jobptr] = t0
			t1 = mem64[t0 + EquivJob.detail]
			if t1 ~= 0 then
				goto .ro_j_failed
			end
			a0 = mem64[t0 + EquivJob.mod_name]
			a1 = mem64[t0 + EquivJob.sym_name]
			invoke _ve_find_contract_by_mod_name
			if r0 <s 0 then
				t0 = mem64[stack + frame.jobptr]
				addr.near @t1, .ro_m_nob
				mem64[t0 + EquivJob.detail] = t1
				goto .ro_j_failed
			end
			mem64[stack + frame.cti] = r0
			t0 = sapphire.CT_SIZE
			t0 *= r0
			t1 = mem64[state + sapphire.ST_CONTRACTS]
			t0 += t1
			mem64[stack + frame.cdptr] = t0
			t0 = mem64[stack + frame.jobptr]
			t1 = mem64[stack + frame.cti]
			mem64[t0 + EquivJob.ct_idx_b] = t1
			t1 = mem64[stack + frame.cdptr]
			a0 = mem64[t1 + sapphire.CT_IN_MASK]
			mem64[t0 + EquivJob.in_mask_b] = a0
			a0 = mem64[t1 + sapphire.CT_OUT_MASK]
			mem64[t0 + EquivJob.out_mask_b] = a0
			a0 = mem64[t1 + sapphire.CT_FLAGS]
			mem64[t0 + EquivJob.ct_flags_b] = a0
			t1 = mem64[state + sapphire.ST_ABI]
			mem64[t0 + EquivJob.abi_b] = t1
			t1 = mem64[state + sapphire.ST_ARCH]
			mem64[t0 + EquivJob.arch_b] = t1
			if t1 == sapphire.ARCH_AARCH64 then
				t1 = 32
				mem64[t0 + EquivJob.nregs_b] = t1
				t1 = 31
				mem64[t0 + EquivJob.sp_reg_b] = t1
			else
				t1 = 16
				mem64[t0 + EquivJob.nregs_b] = t1
				t1 = 4
				mem64[t0 + EquivJob.sp_reg_b] = t1
			end
			a0 = mem64[stack + frame.sa_ptr]
			a1 = mem64[stack + frame.jobptr]
			a2 = 1
			a3 = mem64[stack + frame.sym2stmt]
			a4 = mem64[stack + frame.cdptr]
			a5 = mem64[stack + frame.cti]
			invoke _ve_fill_sideargs
			a0 = mem64[stack + frame.sa_ptr]
			invoke _ve_sym_exec_side
			if r0 == 0 then
				t0 = mem64[stack + frame.jobptr]
				t1 = t0
				t1 += EquivJob.out_b
				a0 = mem64[t1 + SideOut.detail]
				if a0 == 0 then
					addr.near @a0, .ro_m_sidefail
				end
				mem64[t0 + EquivJob.detail] = a0
				a0 = mem64[t1 + SideOut.fail_line]
				mem64[t0 + EquivJob.fail_line] = a0
				goto .ro_j_failed
			end
			a0 = mem64[stack + frame.jobptr]
			addr_stack @t0, frame.sproc
			mem64[a0 + EquivJob.solver_proc] = t0
			a1 = s_cfg
			a2 = mem64[stack + frame.solver]
			a3 = mem64[stack + frame.timeout]
			a4 = 1
			invoke _ve_build_and_solve
			t0 = mem64[stack + frame.jobptr]
			mem64[t0 + EquivJob.status] = r0
			goto .ro_j_reported
			.ro_j_failed:
			t0 = mem64[stack + frame.jobptr]
			t1 = VE_PST_UNPROVEN
			mem64[t0 + EquivJob.status] = t1
			t1 = mem64[t0 + EquivJob.detail]
			if t1 == 0 then
				addr.near @t1, .ro_m_sidefail
				mem64[t0 + EquivJob.detail] = t1
			end
			.ro_j_reported:
			t0 = mem64[stack + frame.jobptr]
			t1 = mem64[t0 + EquivJob.status]
			if t1 == VE_PST_PROVEN then
				t0 = mem64[stack + frame.n_proven]
				t0 += 1
				mem64[stack + frame.n_proven] = t0
			else
				if t1 == VE_PST_VIOLATED then
					t0 = mem64[stack + frame.n_violated]
					t0 += 1
					mem64[stack + frame.n_violated] = t0
				else
					t0 = mem64[stack + frame.n_unproven]
					t0 += 1
					mem64[stack + frame.n_unproven] = t0
				end
			end
			a0 = mem64[stack + frame.jobptr]
			a1 = mem64[stack + frame.is_json]
			addr_stack @a2, frame.json_first
			a3 = VE_MODE_OPT
			a4 = mem64[stack + frame.tgt_name]
			a5 = mem64[stack + frame.opt_name]
			invoke _ve_report_job
			t0 = mem64[stack + frame.jidx]
			t0 += 1
			mem64[stack + frame.jidx] = t0
			goto .ro_j_lp
			.ro_j_dn:
			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .ro_target_lp
			.ro_target_dn:
			addr_stack @a0, frame.sproc
			a1 = 0
			invoke sys.solver_proc_close
			// Finish output
			t0 = mem64[stack + frame.is_json]
			if t0 == 0 then
				goto .ro_text_sum
			end
			a0 = 1
			addr.near @a1, .ro_j_sum1
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_proven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_j_sum2
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_violated]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_j_sum3
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_unproven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_j_sum4
			invoke sys.write_cstr
			t0 = mem64[stack + frame.n_violated]
			t1 = mem64[stack + frame.n_unproven]
			t0 |= t1
			t1 = mem64[stack + frame.asm_failed]
			t0 |= t1
			if t0 == 0 then
				addr.near @a1, .ro_j_true
			else
				addr.near @a1, .ro_j_false
			end
			a0 = 1
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, .ro_j_end
			invoke sys.write_cstr
			goto .ro_rc
			.ro_text_sum:
			a0 = 1
			addr.near @a1, .ro_t_sum1
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_proven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_t_sum2
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_violated]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_t_sum3
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.n_unproven]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, .ro_t_sum4
			invoke sys.write_cstr
			.ro_rc:
			t0 = mem64[stack + frame.n_violated]
			t1 = mem64[stack + frame.n_unproven]
			t0 |= t1
			t1 = mem64[stack + frame.asm_failed]
			t0 |= t1
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			.ro_ret:
		end
		ret
	end
.ro_m_noin:    byte "error: missing input file\n", 0
.ro_m_badopt:  byte "error: --opt-equiv requires <safe|max>\n", 0
.ro_m_sidefail: byte "symbolic execution failed", 0
.ro_m_nob:     byte "routine not found in optimized target", 0
.ro_unk_abi:   byte "unknown", 0
.ro_opt_safe:  byte "safe", 0
.ro_opt_max:   byte "max", 0
.ro_t_hdr:     byte "# target: ", 0
.ro_t_nl:      byte "\n", 0
.ro_j_open:    byte "{\"mode\":\"opt-equiv\",\"opt\":\"", 0
.ro_j_tgts:    byte "\",\"targets\":[", 0
.ro_j_comma:   byte ",", 0
.ro_j_q:       byte "\"", 0
.ro_j_arr:     byte "],\"routines\":[", 0
.ro_j_sum1:    byte "],\"summary\":{\"proven\":", 0
.ro_j_sum2:    byte ",\"violated\":", 0
.ro_j_sum3:    byte ",\"unproven\":", 0
.ro_j_sum4:    byte "},\"ok\":", 0
.ro_j_true:    byte "true", 0
.ro_j_false:   byte "false", 0
.ro_j_end:     byte "}\n", 0
.ro_t_sum1:    byte "# opt-equiv summary: ", 0
.ro_t_sum2:    byte " proven, ", 0
.ro_t_sum3:    byte " violated, ", 0
.ro_t_sum4:    byte " unproven\n", 0

align 4
if_abi sysv_x64
ve_host_target: byte "sysv_x64", 0
elseif_abi aapcs64
ve_host_target: byte "aapcs64", 0
else
ve_host_target: byte "darwin_a64", 0
end

align 4
