// Sapphire Formal Verification — Exact x86-64 & AArch64 ISA-to-SMT (QF_ABV) Encoder
// Translates actual assembled machine instructions into linear-size SSA SMT-LIB2 definitions.
// Fail-closed: any unmodeled instruction returns STEP_UNSUP so proofs never guess.

STEP_NEXT  = 0
STEP_JMP   = 1
STEP_JCC   = 2
STEP_CALL  = 3
STEP_RET   = 4
STEP_UNSUP = 5

struct MemAcc
	addr_id:      u64   // SSA tmp_<addr_id> holding 64-bit effective address
	width:        u64   // 1, 2, 4, or 8 bytes
	is_write:     u64   // 0=read, 1=write
	is_stack_rel: u64   // 1 if base register is rsp/sp (stack frame access)
	path_cond:    u64   // SSA pc_<id> guard (0 = unconditional true)
	line:         u64   // source line
	stmt: u64
end
assert MemAcc.SIZE == 56

struct ArithVc
	vc_id:     u64      // SSA avc_<id> Bool expression that must hold
	path_cond: u64      // SSA pc_<id> guard (0 = true)
	line:      u64      // source line
	kind:      u64      // 1=div-by-zero, 2=sdiv-overflow, 3=shift-range
	stmt: u64
end
assert ArithVc.SIZE == 40

struct IsaState
	regs:          u64[32]  // current SSA version for GP reg 0..31 (0 = entry r<N>_0)
	flg_z:         u64      // SSA version for Bool flag fz_<V> (ZF / Z)
	flg_n:         u64      // SSA version for Bool flag fn_<V> (SF / N)
	flg_c:         u64      // SSA version for Bool flag fc_<V> (CF / C)
	flg_v:         u64      // SSA version for Bool flag fv_<V> (OF / V)
	mem_ver:       u64      // current memory SSA version mem_<V>
	next_id:       u64      // monotonic fresh SSA id counter (starts at 1)
	sb_defs:       u64      // StrBuf* for SMT-LIB2 definitions
	path_cond:     u64      // current path-condition pc_<id> (0 = true)
	arch:          u64      // sapphire.ARCH_X86 or sapphire.ARCH_AARCH64
	check_mem:     u64      // 1 = record MemAcc entries
	check_arith:   u64      // 1 = emit arithmetic trap-freedom VCs
	mem_accs:      u64      // MemAcc* growable array
	mem_acc_len:   u64
	mem_acc_cap:   u64
	arith_vcs:     u64      // ArithVc* growable array
	arith_vc_len:  u64
	arith_vc_cap:  u64
	br_cond_id:    u64      // output: fresh Bool br_<id> for STEP_JCC
	step_kind:     u64      // output: STEP_*
	err_msg:       u64      // output: C string reason on STEP_UNSUP
	cur_st:        u64      // current Stmt*
	zero_rdx: u64
	cqo_rax: u64
	cqo_rdx: u64
end
assert IsaState.SIZE == 448

// ============================================================================
// Contracts (100% dual-ABI verified on sysv_x64 & aapcs64)
// ============================================================================

contract _fresh_id
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract _put_tmp
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _def_tmp_open
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _def_bool_open
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _def_close
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _def_reg_from_tmp
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _def_tmp_const
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _def_tmp_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _def_tmp_bin
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _def_tmp_un
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _record_mem_acc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _record_arith_vc
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _emit_mem_load
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_mem_store
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_flags_sub
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_flags_add
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_flags_logic
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _havoc_flags
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_flags_shift_x86
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _emit_clz64_tmp
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _emit_ctz64_tmp
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _emit_rot_tmp
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _emit_flags_rotate_x86
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _emit_rbit_tmp
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _x64_eval_imm
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _expr_has_sym
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _x64_mem_addr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _x64_read_op
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _x64_write_op
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _x64_cond_code
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract _emit_x64_cond
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end
contract _emit_a64_cond
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _a64_read_reg
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _a64_write_reg
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end
contract _a64_apply_mod
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract _a64_mem_addr
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract step_x86
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract step_a64
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract step_insn
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Shared SMT-LIB2 SSA Helpers
// ============================================================================

align 4
_fresh_id:
	do
		let is @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[is + IsaState.next_id]
		if t0 == 0 then
			t0 = 1
		end
		t1 = t0
		t1 += 1
		mem64[is + IsaState.next_id] = t1
		r0 = t0
		ret
	end

align 4
// _put_tmp(arg0=sb*, arg1=tmp_id) -> emits `t_<id>`
_put_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sb @ abi.s0, id @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sb = a0
			id = a1
			a0 = sb
			addr.near @a1, .vi_t_pfx
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
		end
		ret
	end
.vi_t_pfx: byte "t_", 0

align 4
// _def_tmp_open(arg0=IsaState*) -> ret0=fresh id; emits `(define-fun t_<id> () (_ BitVec 64) `
_def_tmp_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, id @ abi.s1, sb @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			is = a0
			invoke _fresh_id
			id = r0
			sb = mem64[is + IsaState.sb_defs]
			a0 = sb
			addr.near @a1, .vi_def_t
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .vi_bv64_hd
			invoke verify_expr.sb_puts
			r0 = id
		end
		ret
	end
.vi_def_t:    byte "(define-fun t_", 0
.vi_bv64_hd:  byte " () (_ BitVec 64) ", 0

align 4
// _def_bool_open(arg0=IsaState*, arg1=prefix_cstr) -> ret0=fresh id; emits `(define-fun <pfx><id> () Bool `
_def_bool_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, pfx @ abi.s1, id @ abi.s2, sb @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			pfx = a1
			invoke _fresh_id
			id = r0
			sb = mem64[is + IsaState.sb_defs]
			a0 = sb
			addr.near @a1, .vi_def_open
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = pfx
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .vi_bool_hd
			invoke verify_expr.sb_puts
			r0 = id
		end
		ret
	end
.vi_def_open: byte "(define-fun ", 0
.vi_bool_hd:  byte " () Bool ", 0

align 4
// _def_close(arg0=IsaState*) -> emits `)\n`
_def_close:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, align 16
			a0 = mem64[a0 + IsaState.sb_defs]
			addr.near @a1, .vi_close_nl
			invoke verify_expr.sb_puts
		end
		ret
	end
.vi_close_nl: byte ")\n", 0

align 4
// _def_reg_from_tmp(arg0=IsaState*, arg1=reg_id, arg2=tmp_id)
// Updates IsaState.regs[reg_id] to a fresh SSA version defined as `t_<tmp_id>`.
_def_reg_from_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let is @ abi.s0, rid @ abi.s1, tid @ abi.s2, ver @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			is = a0
			rid = a1
			tid = a2
			invoke _fresh_id
			ver = r0
			sb = mem64[is + IsaState.sb_defs]
			a0 = sb
			addr.near @a1, .vi_dr_open
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = rid
			a2 = ver
			invoke verify_expr.sb_put_reg_ssa
			a0 = sb
			addr.near @a1, .vi_dr_mid
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = tid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .vi_dr_end
			invoke verify_expr.sb_puts
			mem64[is + rid * 8] = ver
		end
		ret
	end
.vi_dr_open: byte "(define-fun ", 0
.vi_dr_mid:  byte " () (_ BitVec 64) ", 0
.vi_dr_end:  byte ")\n", 0

align 4
// _def_tmp_const(arg0=IsaState*, arg1=u64_val) -> ret0=tmp_id
_def_tmp_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, val @ abi.s1, id @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			is = a0
			val = a1
			invoke _def_tmp_open
			id = r0
			a0 = mem64[is + IsaState.sb_defs]
			a1 = val
			invoke verify_expr.sb_put_hex64
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end

align 4
// _def_tmp_reg(arg0=IsaState*, arg1=reg_id) -> ret0=tmp_id
_def_tmp_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let is @ abi.s0, rid @ abi.s1, id @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			is = a0
			rid = a1
			invoke _def_tmp_open
			id = r0
			a0 = mem64[is + IsaState.sb_defs]
			a1 = rid
			a2 = mem64[is + rid * 8]
			invoke verify_expr.sb_put_reg_ssa
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end

align 4
// _def_tmp_bin(arg0=IsaState*, arg1=op_cstr, arg2=lhs_id, arg3=rhs_id) -> ret0=tmp_id
_def_tmp_bin:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let is @ abi.s0, op @ abi.s1, lhs @ abi.s2, rhs @ abi.s3, id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			is = a0
			op = a1
			lhs = a2
			rhs = a3
			invoke _def_tmp_open
			id = r0
			a0 = mem64[is + IsaState.sb_defs]
			a1 = '('
			invoke verify_expr.sb_putc
			a0 = mem64[is + IsaState.sb_defs]
			a1 = op
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[is + IsaState.sb_defs]
			a1 = lhs
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[is + IsaState.sb_defs]
			a1 = rhs
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end

align 4
// _def_tmp_un(arg0=IsaState*, arg1=prefix_cstr, arg2=src_id) -> ret0=tmp_id
// Emits `(define-fun t_<id> () (_ BitVec 64) (<prefix> t_<src>))`
_def_tmp_un:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let is @ abi.s0, pfx @ abi.s1, src @ abi.s2, id @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			pfx = a1
			src = a2
			invoke _def_tmp_open
			id = r0
			a0 = mem64[is + IsaState.sb_defs]
			a1 = pfx
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = src
			invoke _put_tmp
			// Close inner parens: caller includes exact opening parens in pfx; count '(' in pfx
			a0 = pfx
			a2 = 0
			.dtu_cnt:
			a1:32 = mem8[a0]
			if a1:32 == 0 then
				goto .dtu_cl
			end
			if a1:32 == '(' then
				a2 += 1
			elseif a1:32 == ')' then
				a2 -= 1
			end
			a0 += 1
			goto .dtu_cnt
			.dtu_cl:
			while a2 >s 0 do
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ')'
				mem64[is + IsaState.step_kind] = a2
				invoke verify_expr.sb_putc
				a2 = mem64[is + IsaState.step_kind]
				a2 -= 1
			end
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end

align 4
// _record_mem_acc(arg0=IsaState*, arg1=addr_id, arg2=width, arg3=is_write, arg4=is_stack_rel)
_record_mem_acc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let is @ abi.s0, aid @ abi.s1, wd @ abi.s2, isw @ abi.s3, iss @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			is = a0
			t0 = mem64[is + IsaState.check_mem]
			if t0 == 0 then
				goto .rma_ret
			end
			aid = a1
			wd = a2
			isw = a3
			iss = a4
			a1 = mem64[is + IsaState.mem_accs]
			t0 = mem64[is + IsaState.mem_acc_len]
			a2 = mem64[is + IsaState.mem_acc_cap]
			if a1 == 0 then
				a2 = 64
				mem64[is + IsaState.mem_acc_cap] = a2
				a0 = MemAcc.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[is + IsaState.mem_accs] = a1
				t0 = mem64[is + IsaState.mem_acc_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[is + IsaState.mem_acc_cap] = a2
				a0 = MemAcc.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[is + IsaState.mem_accs]
				a2 = mem64[is + IsaState.mem_acc_len]
				a3 = MemAcc.SIZE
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
				mem64[is + IsaState.mem_accs] = a1
				t0 = mem64[is + IsaState.mem_acc_len]
			end
			a0 = MemAcc.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + MemAcc.addr_id] = aid
			mem64[a0 + MemAcc.width] = wd
			mem64[a0 + MemAcc.is_write] = isw
			mem64[a0 + MemAcc.is_stack_rel] = iss
			t1 = mem64[is + IsaState.path_cond]
			mem64[a0 + MemAcc.path_cond] = t1
			t1 = mem64[is + IsaState.cur_st]
			mem64[a0 + MemAcc.stmt] = t1
			if t1 ~= 0 then
				t1 = mem64[t1 + sapphire.SN_LINE]
			end
			mem64[a0 + MemAcc.line] = t1
			t0 += 1
			mem64[is + IsaState.mem_acc_len] = t0
			.rma_ret:
		end
		ret
	end

align 4
// _record_arith_vc(arg0=IsaState*, arg1=vc_bool_id, arg2=kind)
_record_arith_vc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let is @ abi.s0, vid @ abi.s1, kind @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			is = a0
			vid = a1
			kind = a2
			a1 = mem64[is + IsaState.arith_vcs]
			t0 = mem64[is + IsaState.arith_vc_len]
			a2 = mem64[is + IsaState.arith_vc_cap]
			if a1 == 0 then
				a2 = 32
				mem64[is + IsaState.arith_vc_cap] = a2
				a0 = ArithVc.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[is + IsaState.arith_vcs] = a1
				t0 = mem64[is + IsaState.arith_vc_len]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[is + IsaState.arith_vc_cap] = a2
				a0 = ArithVc.SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[is + IsaState.arith_vcs]
				a2 = mem64[is + IsaState.arith_vc_len]
				a3 = ArithVc.SIZE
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
				mem64[is + IsaState.arith_vcs] = a1
				t0 = mem64[is + IsaState.arith_vc_len]
			end
			a0 = ArithVc.SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + ArithVc.vc_id] = vid
			t1 = mem64[is + IsaState.path_cond]
			mem64[a0 + ArithVc.path_cond] = t1
			t1 = mem64[is + IsaState.cur_st]
			mem64[a0 + ArithVc.stmt] = t1
			if t1 ~= 0 then
				t1 = mem64[t1 + sapphire.SN_LINE]
			end
			mem64[a0 + ArithVc.line] = t1
			mem64[a0 + ArithVc.kind] = kind
			t0 += 1
			mem64[is + IsaState.arith_vc_len] = t0
		end
		ret
	end

align 4
// _emit_mem_load(arg0=IsaState*, arg1=addr_id, arg2=width(1/2/4/8), arg3=sign_ext(0/1), arg4=is_stack_rel) -> ret0=val_id
_emit_mem_load:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, aid @ abi.s1, wd @ abi.s2, sext @ abi.s3, id @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, bi: u64), align 16
			is = a0
			aid = a1
			wd = a2
			sext = a3
			// Record read access for --check-mem
			a3 = 0
			invoke _record_mem_acc

			a0 = is
			invoke _def_tmp_open
			id = r0
			t0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.sb] = t0

			// Optional sign/zero extension wrapper for width < 8
			if wd <u 8 then
				a0 = mem64[stack + frame.sb]
				if sext ~= 0 then
					if wd == 1 then
						addr.near @a1, .ml_sext56
					elseif wd == 2 then
						addr.near @a1, .ml_sext48
					else
						addr.near @a1, .ml_sext32
					end
				else
					if wd == 1 then
						addr.near @a1, .ml_zext56
					elseif wd == 2 then
						addr.near @a1, .ml_zext48
					else
						addr.near @a1, .ml_zext32
					end
				end
				invoke verify_expr.sb_puts
			end

			if wd >u 1 then
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ml_concat
				invoke verify_expr.sb_puts
			end

			// Emit little-endian bytes from high (wd-1) down to 0
			t0 = wd
			mem64[stack + frame.bi] = t0
			.ml_lp:
			t0 = mem64[stack + frame.bi]
			if t0 == 0 then
				goto .ml_done
			end
			t0 -= 1
			mem64[stack + frame.bi] = t0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ml_sel
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[is + IsaState.mem_ver]
			invoke verify_expr.sb_put_mem_ssa
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			t0 = mem64[stack + frame.bi]
			if t0 == 0 then
				a0 = mem64[stack + frame.sb]
				a1 = aid
				invoke _put_tmp
			else
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ml_bvadd
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = aid
				invoke _put_tmp
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.sb]
				a1 = mem64[stack + frame.bi]
				invoke verify_expr.sb_put_hex64
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = mem64[stack + frame.sb]
			a1 = ')'
			invoke verify_expr.sb_putc
			t0 = mem64[stack + frame.bi]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
			end
			goto .ml_lp

			.ml_done:
			if wd >u 1 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			if wd <u 8 then
				a0 = mem64[stack + frame.sb]
				a1 = ')'
				invoke verify_expr.sb_putc
			end
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end
.ml_zext56: byte "((_ zero_extend 56) ", 0
.ml_zext48: byte "((_ zero_extend 48) ", 0
.ml_zext32: byte "((_ zero_extend 32) ", 0
.ml_sext56: byte "((_ sign_extend 56) ", 0
.ml_sext48: byte "((_ sign_extend 48) ", 0
.ml_sext32: byte "((_ sign_extend 32) ", 0
.ml_concat: byte "(concat ", 0
.ml_sel:    byte "(select ", 0
.ml_bvadd:  byte "(bvadd ", 0

align 4
// _emit_mem_store(arg0=IsaState*, arg1=addr_id, arg2=val_id, arg3=width(1/2/4/8), arg4=is_stack_rel)
_emit_mem_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, aid @ abi.s1, vid @ abi.s2, wd @ abi.s3, bi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, nver: u64, over: u64), align 16
			is = a0
			aid = a1
			vid = a2
			wd = a3
			// Record write access for --check-mem
			a2 = wd
			a3 = 1
			invoke _record_mem_acc

			a0 = mem64[is + IsaState.mem_ver]
			mem64[stack + frame.over] = a0
			a0 = is
			invoke _fresh_id
			mem64[stack + frame.nver] = r0
			t0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.sb] = t0

			// (define-fun mem_<nver> () (Array (_ BitVec 64) (_ BitVec 8))
			a0 = t0
			addr.near @a1, .ms_hdr
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.nver]
			invoke verify_expr.sb_put_mem_ssa
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .ms_ty
			invoke verify_expr.sb_puts

			// Open wd nested `(store `
			bi = 0
			while bi <u wd do
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ms_store
				invoke verify_expr.sb_puts
				bi += 1
			end
			// Innermost array: mem_<over>
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.over]
			invoke verify_expr.sb_put_mem_ssa

			// Emit byte 0..wd-1 stores
			bi = 0
			while bi <u wd do
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				if bi == 0 then
					a0 = mem64[stack + frame.sb]
					a1 = aid
					invoke _put_tmp
				else
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .ms_bvadd
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = aid
					invoke _put_tmp
					a0 = mem64[stack + frame.sb]
					a1 = ' '
					invoke verify_expr.sb_putc
					a0 = mem64[stack + frame.sb]
					a1 = bi
					invoke verify_expr.sb_put_hex64
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ms_ext1
				invoke verify_expr.sb_puts
				// hi = bi*8 + 7, lo = bi*8
				a0 = mem64[stack + frame.sb]
				a1 = bi
				a1 <<= 3
				a1 += 7
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[stack + frame.sb]
				a1 = bi
				a1 <<= 3
				invoke verify_expr.sb_put_u64
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ms_ext2
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.sb]
				a1 = vid
				invoke _put_tmp
				a0 = mem64[stack + frame.sb]
				addr.near @a1, .ms_ext3
				invoke verify_expr.sb_puts
				bi += 1
			end
			a0 = is
			invoke _def_close
			t0 = mem64[stack + frame.nver]
			mem64[is + IsaState.mem_ver] = t0
		end
		ret
	end
.ms_hdr:   byte "(define-fun ", 0
.ms_ty:    byte " () (Array (_ BitVec 64) (_ BitVec 8)) ", 0
.ms_store: byte "(store ", 0
.ms_bvadd: byte "(bvadd ", 0
.ms_ext1:  byte " ((_ extract ", 0
.ms_ext2:  byte ") ", 0
.ms_ext3:  byte "))", 0

// ============================================================================
// Exact Condition Flag Semantics (x86-64 & AArch64)
// ============================================================================

align 4
// _emit_flags_sub(arg0=is*, arg1=a_id, arg2=b_id, arg3=res_id, arg4=bits(64/32/16/8), arg5=is_arm(0=x86,1=a64))
// NOTE: x86 CF = (bvult a b) [borrow]; AArch64 C = (bvuge a b) [not borrow]!
_emit_flags_sub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, aid @ abi.s1, bid @ abi.s2, rid @ abi.s3, bw @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_arm: u64, sb: u64, msb: u64), align 16
			is = a0
			aid = a1
			bid = a2
			rid = a3
			bw = a4
			mem64[stack + frame.is_arm] = a5
			t0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			t0 = bw
			t0 -= 1
			mem64[stack + frame.msb] = t0

			// fz: (= ((_ extract msb 0) res) (_ bv0 bits))
			a0 = is
			addr.near @a1, .fl_fz
			invoke _def_bool_open
			mem64[is + IsaState.flg_z] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_eq_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_bv0
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = bw
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fn: (= ((_ extract msb msb) res) #b1)
			a0 = is
			addr.near @a1, .fl_fn
			invoke _def_bool_open
			mem64[is + IsaState.flg_n] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_eq_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_b1_cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fc: (bvult a_w b_w) on x86, (bvuge a_w b_w) on AArch64
			a0 = is
			addr.near @a1, .fl_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = mem64[stack + frame.sb]
			t0 = mem64[stack + frame.is_arm]
			if t0 ~= 0 then
				addr.near @a1, .fl_bvuge
			else
				addr.near @a1, .fl_bvult
			end
			invoke verify_expr.sb_puts
			// ((_ extract msb 0) a) ((_ extract msb 0) b))
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_ext_o
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = bid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fv: (and (not (= msb(a) msb(b))) (not (= msb(res) msb(a))))
			a0 = is
			addr.near @a1, .fl_fv
			invoke _def_bool_open
			mem64[is + IsaState.flg_v] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_sub_ov1
			invoke verify_expr.sb_puts
			// msb(a)
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_ext
			invoke verify_expr.sb_puts
			// msb(b)
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = bid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_sub_ov2
			invoke verify_expr.sb_puts
			// msb(res)
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_ext
			invoke verify_expr.sb_puts
			// msb(a)
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fl_sub_ov3
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
		end
		ret
	end
.fl_fz:      byte "fz_", 0
.fl_fn:      byte "fn_", 0
.fl_fc:      byte "fc_", 0
.fl_fv:      byte "fv_", 0
.fl_eq_ext:  byte "(= ((_ extract ", 0
.fl_0_cl:    byte " 0) ", 0
.fl_bv0:     byte ") (_ bv0 ", 0
.fl_2cl:     byte "))", 0
.fl_cl_sp:   byte ") ", 0
.fl_b1_cl:   byte ") #b1)", 0
.fl_bvult:   byte "(bvult ", 0
.fl_bvuge:   byte "(bvuge ", 0
.fl_ext_o:   byte "((_ extract ", 0
.fl_cl_ext:  byte ") ((_ extract ", 0
.fl_sub_ov1: byte "(and (not (= ((_ extract ", 0
.fl_sub_ov2: byte "))) (not (= ((_ extract ", 0
.fl_sub_ov3: byte "))))", 0

align 4
// _emit_flags_add(arg0=is*, arg1=a_id, arg2=b_id, arg3=res_id, arg4=bits(64/32/16/8))
_emit_flags_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, aid @ abi.s1, bid @ abi.s2, rid @ abi.s3, bw @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sb: u64, msb: u64), align 16
			is = a0
			aid = a1
			bid = a2
			rid = a3
			bw = a4
			t0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.sb] = t0
			t0 = bw
			t0 -= 1
			mem64[stack + frame.msb] = t0

			// fz
			a0 = is
			addr.near @a1, .fla_fz
			invoke _def_bool_open
			mem64[is + IsaState.flg_z] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_eq_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_bv0
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = bw
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fn
			a0 = is
			addr.near @a1, .fla_fn
			invoke _def_bool_open
			mem64[is + IsaState.flg_n] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_eq_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_b1_cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fc: (bvult res_w a_w) (identical on x86 and AArch64!)
			a0 = is
			addr.near @a1, .fla_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_bvult
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_0_cl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fv: (and (= msb(a) msb(b)) (not (= msb(res) msb(a))))
			a0 = is
			addr.near @a1, .fla_fv
			invoke _def_bool_open
			mem64[is + IsaState.flg_v] = r0
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_ov1
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = bid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_ov2
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = rid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_ext
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.sb]
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_cl_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.sb]
			a1 = aid
			invoke _put_tmp
			a0 = mem64[stack + frame.sb]
			addr.near @a1, .fla_ov3
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
		end
		ret
	end
.fla_fz:     byte "fz_", 0
.fla_fn:     byte "fn_", 0
.fla_fc:     byte "fc_", 0
.fla_fv:     byte "fv_", 0
.fla_eq_ext: byte "(= ((_ extract ", 0
.fla_0_cl:   byte " 0) ", 0
.fla_bv0:    byte ") (_ bv0 ", 0
.fla_2cl:    byte "))", 0
.fla_cl_sp:  byte ") ", 0
.fla_b1_cl:  byte ") #b1)", 0
.fla_bvult:  byte "(bvult ((_ extract ", 0
.fla_cl_ext: byte ") ((_ extract ", 0
.fla_ov1:    byte "(and (= ((_ extract ", 0
.fla_ov2:    byte ")) (not (= ((_ extract ", 0
.fla_ov3:    byte "))))", 0

align 4
// _emit_flags_logic(arg0=is*, arg1=res_id, arg2=bits) -> sets Z, N, clears C=false, V=false
_emit_flags_logic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, rid @ abi.s1, bw @ abi.s2, msb @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			is = a0
			rid = a1
			bw = a2
			msb = bw
			msb -= 1
			sb = mem64[is + IsaState.sb_defs]

			a0 = is
			addr.near @a1, .fll_fz
			invoke _def_bool_open
			mem64[is + IsaState.flg_z] = r0
			a0 = sb
			addr.near @a1, .fll_eq_ext
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = msb
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fll_0_cl
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = rid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fll_bv0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = bw
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fll_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			a0 = is
			addr.near @a1, .fll_fn
			invoke _def_bool_open
			mem64[is + IsaState.flg_n] = r0
			a0 = sb
			addr.near @a1, .fll_eq_ext
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = msb
			invoke verify_expr.sb_put_u64
			a0 = sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = sb
			a1 = msb
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fll_cl_sp
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = rid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fll_b1_cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			a0 = is
			addr.near @a1, .fll_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = sb
			addr.near @a1, .fll_false
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			a0 = is
			addr.near @a1, .fll_fv
			invoke _def_bool_open
			mem64[is + IsaState.flg_v] = r0
			a0 = sb
			addr.near @a1, .fll_false
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
		end
		ret
	end
.fll_fz:     byte "fz_", 0
.fll_fn:     byte "fn_", 0
.fll_fc:     byte "fc_", 0
.fll_fv:     byte "fv_", 0
.fll_eq_ext: byte "(= ((_ extract ", 0
.fll_0_cl:   byte " 0) ", 0
.fll_bv0:    byte ") (_ bv0 ", 0
.fll_2cl:    byte "))", 0
.fll_cl_sp:  byte ") ", 0
.fll_b1_cl:  byte ") #b1)", 0
.fll_false:  byte "false", 0

align 4
// _havoc_flags(arg0=IsaState*) — replaces Z/N/C/V with fresh unconstrained Bool constants (sound over-approx for undefined flags)
_havoc_flags:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, sb @ abi.s1, id @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			is = a0
			sb = mem64[is + IsaState.sb_defs]

			a0 = is
			invoke _fresh_id
			id = r0
			mem64[is + IsaState.flg_z] = id
			a0 = sb
			addr.near @a1, .hf_fz
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .hf_bool
			invoke verify_expr.sb_puts

			a0 = is
			invoke _fresh_id
			id = r0
			mem64[is + IsaState.flg_n] = id
			a0 = sb
			addr.near @a1, .hf_fn
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .hf_bool
			invoke verify_expr.sb_puts

			a0 = is
			invoke _fresh_id
			id = r0
			mem64[is + IsaState.flg_c] = id
			a0 = sb
			addr.near @a1, .hf_fc
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .hf_bool
			invoke verify_expr.sb_puts

			a0 = is
			invoke _fresh_id
			id = r0
			mem64[is + IsaState.flg_v] = id
			a0 = sb
			addr.near @a1, .hf_fv
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .hf_bool
			invoke verify_expr.sb_puts
		end
		ret
	end
.hf_fz:   byte "(declare-const fz_", 0
.hf_fn:   byte "(declare-const fn_", 0
.hf_fc:   byte "(declare-const fc_", 0
.hf_fv:   byte "(declare-const fv_", 0
.hf_bool: byte " Bool)\n", 0

align 4
// _emit_flags_shift_x86(arg0=is*, arg1=cnt_id, arg2=res_id, arg3=bw)
// Sound x86 shift flags: preserves ALL flags when cnt == 0; sets exact Z/N and fresh unconstrained C/V when cnt != 0.
_emit_flags_shift_x86:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, cid @ abi.s1, rid @ abi.s2, bw @ abi.s3, sb @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_z: u64, old_n: u64, old_c: u64, old_v: u64, msb: u64, u_c: u64, u_v: u64), align 16
			is = a0
			cid = a1
			rid = a2
			bw = a3
			sb = mem64[is + IsaState.sb_defs]
			t0 = bw
			t0 -= 1
			mem64[stack + frame.msb] = t0
			t0 = mem64[is + IsaState.flg_z]
			mem64[stack + frame.old_z] = t0
			t0 = mem64[is + IsaState.flg_n]
			mem64[stack + frame.old_n] = t0
			t0 = mem64[is + IsaState.flg_c]
			mem64[stack + frame.old_c] = t0
			t0 = mem64[is + IsaState.flg_v]
			mem64[stack + frame.old_v] = t0

			// Declare fresh unconstrained u_c, u_v for cnt != 0
			a0 = is
			invoke _fresh_id
			mem64[stack + frame.u_c] = r0
			a0 = sb
			addr.near @a1, .fsx_dc
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.u_c]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_db
			invoke verify_expr.sb_puts

			a0 = is
			invoke _fresh_id
			mem64[stack + frame.u_v] = r0
			a0 = sb
			addr.near @a1, .fsx_dv
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.u_v]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_db
			invoke verify_expr.sb_puts

			// fz: (ite (= cnt #x0) fz_old (= ((_ extract msb 0) res) (_ bv0 bw)))
			a0 = is
			addr.near @a1, .fsx_fz
			invoke _def_bool_open
			mem64[is + IsaState.flg_z] = r0
			a0 = sb
			addr.near @a1, .fsx_ite0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = cid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_z_old
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.old_z]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_eqext
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_0cl
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = rid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_bv0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = bw
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_3cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fn: (ite (= cnt #x0) fn_old (= ((_ extract msb msb) res) #b1))
			a0 = is
			addr.near @a1, .fsx_fn
			invoke _def_bool_open
			mem64[is + IsaState.flg_n] = r0
			a0 = sb
			addr.near @a1, .fsx_ite0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = cid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_n_old
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.old_n]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_eqext
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = sb
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = sb
			a1 = mem64[stack + frame.msb]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_clsp
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = rid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_b1_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// fc: (ite (= cnt #x0) fc_old ufc_<u_c>)
			a0 = is
			addr.near @a1, .fsx_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = sb
			addr.near @a1, .fsx_ite0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = cid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_c_old
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.old_c]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_sp_uc
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.u_c]
			invoke verify_expr.sb_put_u64
			a0 = sb
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = is
			invoke _def_close

			// fv: (ite (= cnt #x0) fv_old ufv_<u_v>)
			a0 = is
			addr.near @a1, .fsx_fv
			invoke _def_bool_open
			mem64[is + IsaState.flg_v] = r0
			a0 = sb
			addr.near @a1, .fsx_ite0
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = cid
			invoke _put_tmp
			a0 = sb
			addr.near @a1, .fsx_v_old
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.old_v]
			invoke verify_expr.sb_put_u64
			a0 = sb
			addr.near @a1, .fsx_sp_uv
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = mem64[stack + frame.u_v]
			invoke verify_expr.sb_put_u64
			a0 = sb
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = is
			invoke _def_close
		end
		ret
	end
.fsx_dc:     byte "(declare-const ufc_", 0
.fsx_dv:     byte "(declare-const ufv_", 0
.fsx_db:     byte " Bool)\n", 0
.fsx_fz:     byte "fz_", 0
.fsx_fn:     byte "fn_", 0
.fsx_fc:     byte "fc_", 0
.fsx_fv:     byte "fv_", 0
.fsx_ite0:   byte "(ite (= ", 0
.fsx_z_old:  byte " #x0000000000000000) fz_", 0
.fsx_n_old:  byte " #x0000000000000000) fn_", 0
.fsx_c_old:  byte " #x0000000000000000) fc_", 0
.fsx_v_old:  byte " #x0000000000000000) fv_", 0
.fsx_eqext:  byte " (= ((_ extract ", 0
.fsx_0cl:    byte " 0) ", 0
.fsx_bv0:    byte ") (_ bv0 ", 0
.fsx_3cl:    byte ")))", 0
.fsx_clsp:   byte ") ", 0
.fsx_b1_2cl: byte ") #b1))", 0
.fsx_sp_uc:  byte " ufc_", 0
.fsx_sp_uv:  byte " ufv_", 0

align 4
// _emit_clz64_tmp(arg0=sb*, arg1=tmp_id) — emits exact QF_BV CLZ64 expression around t_<id>
_emit_clz64_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sb @ abi.s0, id @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sb = a0
			id = a1
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_x_p
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke _put_tmp
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_a
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_b
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_c
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_d
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_e
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_f
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_g
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_clz_s
			invoke verify_expr.sb_puts
		end
		ret
	end

align 4
// _emit_ctz64_tmp(arg0=sb*, arg1=tmp_id) — emits exact QF_BV CTZ64 expression around t_<id>
_emit_ctz64_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let sb @ abi.s0, id @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sb = a0
			id = a1
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_x_p
			invoke verify_expr.sb_puts
			a0 = sb
			a1 = id
			invoke _put_tmp
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_a
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_b
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_c
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_d
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_e
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_f
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_g
			invoke verify_expr.sb_puts
			a0 = sb
			addr.near @a1, verify_expr.vexpr_s_ctz_s
			invoke verify_expr.sb_puts
		end
		ret
	end

align 4
// _emit_rot_tmp(arg0=is*, arg1=lhs_id, arg2=masked_cnt_id, arg3=bw(32/64), arg4=is_rol) -> ret0=tmp_id
// Emits exact 64-bit or 32-bit (zero-extended) rotate via QF_BV shifts (c=0 maps to identity).
_emit_rot_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let is @ abi.s0, lhs @ abi.s1, cnt @ abi.s2, bw @ abi.s3, is_rol @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(id: u64, s_sb: u64), align 16
			is = a0
			lhs = a1
			cnt = a2
			bw = a3
			is_rol = a4
			a0 = is
			invoke _def_tmp_open
			mem64[stack + frame.id] = r0
			a0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.s_sb] = a0
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rt_let_x
			invoke verify_expr.sb_puts
			if bw == 32 then
				a0 = mem64[stack + frame.s_sb]
				addr.near @a1, .rt_mask32_1
				invoke verify_expr.sb_puts
				a0 = mem64[stack + frame.s_sb]
				a1 = lhs
				invoke _put_tmp
				a0 = mem64[stack + frame.s_sb]
				addr.near @a1, .rt_mask32_2
				invoke verify_expr.sb_puts
			else
				a0 = mem64[stack + frame.s_sb]
				a1 = lhs
				invoke _put_tmp
				a0 = mem64[stack + frame.s_sb]
				addr.near @a1, .rt_bind_c
				invoke verify_expr.sb_puts
			end
			a0 = mem64[stack + frame.s_sb]
			a1 = cnt
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rt_hdr_end
			invoke verify_expr.sb_puts
			if bw == 32 then
				if is_rol ~= 0 then
					addr.near @a1, .rt_body32_l
				else
					addr.near @a1, .rt_body32_r
				end
			else
				if is_rol ~= 0 then
					addr.near @a1, .rt_body64_l
				else
					addr.near @a1, .rt_body64_r
				end
			end
			a0 = mem64[stack + frame.s_sb]
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = is
			invoke _def_close
			r0 = mem64[stack + frame.id]
		end
		ret
	end
.rt_let_x:      byte "(let ((_x ", 0
.rt_mask32_1:   byte "(bvand ", 0
.rt_mask32_2:   byte " #x00000000ffffffff)) (_c ", 0
.rt_bind_c:     byte ") (_c ", 0
.rt_hdr_end:    byte ")) ", 0
.rt_body64_l:   byte "(bvor (bvshl _x _c) (bvlshr _x (bvsub #x0000000000000040 _c)))", 0
.rt_body64_r:   byte "(bvor (bvlshr _x _c) (bvshl _x (bvsub #x0000000000000040 _c)))", 0
.rt_body32_l:   byte "(bvand (bvor (bvshl _x _c) (bvlshr _x (bvsub #x0000000000000020 _c))) #x00000000ffffffff)", 0
.rt_body32_r:   byte "(bvand (bvor (bvlshr _x _c) (bvshl _x (bvsub #x0000000000000020 _c))) #x00000000ffffffff)", 0

align 4
// _emit_flags_rotate_x86(arg0=is*, arg1=masked_cnt_id, arg2=res_id, arg3=bw, arg4=is_rol)
// Exact rotate flags: SF/ZF untouched; CF exact (bit rotated out) when cnt != 0; OF exact at cnt==1, fresh when >1.
_emit_flags_rotate_x86:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, cnt @ abi.s1, res @ abi.s2, bw @ abi.s3, is_rol @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(s_sb: u64, old_c: u64, old_v: u64, msb: u64, u_v: u64, bit: u64, bit2: u64), align 16
			is = a0
			cnt = a1
			res = a2
			bw = a3
			is_rol = a4
			a0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.s_sb] = a0
			t0 = mem64[is + IsaState.flg_c]
			mem64[stack + frame.old_c] = t0
			t0 = mem64[is + IsaState.flg_v]
			mem64[stack + frame.old_v] = t0
			t0 = bw
			t0 -= 1
			mem64[stack + frame.msb] = t0
			a0 = is
			invoke _fresh_id
			mem64[stack + frame.u_v] = r0
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_uv_decl
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.u_v]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_uv_end
			invoke verify_expr.sb_puts

			// CF: (ite (= cnt #x0) old_c (= ((_ extract bit bit) res) #b1))
			if is_rol ~= 0 then
				t0 = 0
			else
				t0 = mem64[stack + frame.msb]
			end
			mem64[stack + frame.bit] = t0
			a0 = is
			addr.near @a1, .fr_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ite0
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = cnt
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_fc_old
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.old_c]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_bit_eq
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ext_close
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = res
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_b1_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close

			// OF: (ite (= cnt #x0) old_v (ite (= cnt #x1) (not (= bitA bitB)) ufv_u))
			if is_rol ~= 0 then
				t0 = mem64[stack + frame.msb]
				mem64[stack + frame.bit] = t0
				t0 = 0
				mem64[stack + frame.bit2] = t0
			else
				t0 = mem64[stack + frame.msb]
				mem64[stack + frame.bit] = t0
				t0 -= 1
				mem64[stack + frame.bit2] = t0
			end
			a0 = is
			addr.near @a1, .fr_fv
			invoke _def_bool_open
			mem64[is + IsaState.flg_v] = r0
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ite0
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = cnt
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_fv_old
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.old_v]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ite1
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = cnt
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_one_sp
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_xor_open
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ext_close
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = res
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_xor_mid
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit2]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.bit2]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_ext_close
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = res
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_xor_close
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_sp_ufv
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.u_v]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .fr_2cl
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
		end
		ret
	end
.fr_uv_decl:  byte "(declare-const ufv_", 0
.fr_uv_end:   byte " Bool)\n", 0
.fr_fc:       byte "fc_", 0
.fr_fv:       byte "fv_", 0
.fr_ite0:     byte "(ite (= ", 0
.fr_ite1:     byte " (ite (= ", 0
.fr_fc_old:   byte " #x0000000000000000) fc_", 0
.fr_fv_old:   byte " #x0000000000000000) fv_", 0
.fr_one_sp:   byte " #x0000000000000001) ", 0
.fr_bit_eq:   byte " (= ((_ extract ", 0
.fr_ext_close: byte ") ", 0
.fr_b1_2cl:   byte ") #b1))", 0
.fr_xor_open: byte "(not (= ((_ extract ", 0
.fr_xor_mid:  byte ") ((_ extract ", 0
.fr_xor_close: byte ")))", 0
.fr_sp_ufv:   byte " ufv_", 0
.fr_2cl:      byte "))", 0

align 4
// _emit_rbit_tmp(arg0=is*, arg1=src_id, arg2=bw(32/64)) -> ret0=tmp_id
// Emits exact 64-bit bit reversal, or 32-bit reversal zero-extended to 64 bits.
_emit_rbit_tmp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0
		let is @ abi.s0, src @ abi.s1, bw @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(id: u64, s_sb: u64, i: u64), align 16
			is = a0
			src = a1
			bw = a2
			a0 = is
			invoke _def_tmp_open
			mem64[stack + frame.id] = r0
			a0 = mem64[is + IsaState.sb_defs]
			mem64[stack + frame.s_sb] = a0
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rb_let_b
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = src
			invoke _put_tmp
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rb_concat
			invoke verify_expr.sb_puts
			if bw == 32 then
				a0 = mem64[stack + frame.s_sb]
				addr.near @a1, .rb_hi0
				invoke verify_expr.sb_puts
			end
			t0 = 0
			mem64[stack + frame.i] = t0
			.rb_lp:
			t0 = mem64[stack + frame.i]
			if t0 >=u bw then
				goto .rb_dn
			end
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rb_bit1
			invoke verify_expr.sb_puts
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.i]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[stack + frame.s_sb]
			a1 = mem64[stack + frame.i]
			invoke verify_expr.sb_put_u64
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rb_bit2
			invoke verify_expr.sb_puts
			t0 = mem64[stack + frame.i]
			t0 += 1
			mem64[stack + frame.i] = t0
			goto .rb_lp
			.rb_dn:
			a0 = mem64[stack + frame.s_sb]
			addr.near @a1, .rb_close
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
			r0 = mem64[stack + frame.id]
		end
		ret
	end
.rb_let_b: byte "(let ((_b ", 0
.rb_concat: byte ")) (concat", 0
.rb_hi0:   byte " #x00000000", 0
.rb_bit1:  byte " ((_ extract ", 0
.rb_bit2:  byte ") _b)", 0
.rb_close: byte "))", 0

// ============================================================================
// Condition Evaluators (x86-64 & AArch64)
// ============================================================================

align 4
// _x64_cond_code(arg0=cc_suffix_cstr) -> ret0=0..13 or -1
// 0=e/z, 1=ne/nz, 2=b/c/nae, 3=ae/nb/nc, 4=be/na, 5=a/nbe,
// 6=s, 7=ns, 8=o, 9=no, 10=l/nge, 11=ge/nl, 12=le/ng, 13=g/nle
_x64_cond_code:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let cc @ abi.s0, tbl @ abi.s1, idx @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			cc = a0
			addr.near @tbl, .xcc_tbl
			idx = 0
			.xcc_lp:
			a1 = mem64[tbl + idx]
			if a1 == 0 then
				r0 = -1
				goto .xcc_ret
			end
			a1 += tbl
			a0 = cc
			invoke sys.strcaseeq
			if r0 ~= 0 then
				idx += 8
				r0 = mem64[tbl + idx]
				goto .xcc_ret
			end
			idx += 16
			goto .xcc_lp
			.xcc_ret:
		end
		ret
	end
.xcc_e:   byte "e", 0
.xcc_z:   byte "z", 0
.xcc_ne:  byte "ne", 0
.xcc_nz:  byte "nz", 0
.xcc_b:   byte "b", 0
.xcc_c:   byte "c", 0
.xcc_nae: byte "nae", 0
.xcc_ae:  byte "ae", 0
.xcc_nb:  byte "nb", 0
.xcc_nc:  byte "nc", 0
.xcc_be:  byte "be", 0
.xcc_na:  byte "na", 0
.xcc_a:   byte "a", 0
.xcc_nbe: byte "nbe", 0
.xcc_s:   byte "s", 0
.xcc_ns:  byte "ns", 0
.xcc_o:   byte "o", 0
.xcc_no:  byte "no", 0
.xcc_l:   byte "l", 0
.xcc_nge: byte "nge", 0
.xcc_ge:  byte "ge", 0
.xcc_nl:  byte "nl", 0
.xcc_le:  byte "le", 0
.xcc_ng:  byte "ng", 0
.xcc_g:   byte "g", 0
.xcc_nle: byte "nle", 0
align 8
.xcc_tbl:
	qword .xcc_e - .xcc_tbl, 0,   .xcc_z - .xcc_tbl, 0
	qword .xcc_ne - .xcc_tbl, 1,  .xcc_nz - .xcc_tbl, 1
	qword .xcc_b - .xcc_tbl, 2,   .xcc_c - .xcc_tbl, 2,  .xcc_nae - .xcc_tbl, 2
	qword .xcc_ae - .xcc_tbl, 3,  .xcc_nb - .xcc_tbl, 3, .xcc_nc - .xcc_tbl, 3
	qword .xcc_be - .xcc_tbl, 4,  .xcc_na - .xcc_tbl, 4
	qword .xcc_a - .xcc_tbl, 5,   .xcc_nbe - .xcc_tbl, 5
	qword .xcc_s - .xcc_tbl, 6,   .xcc_ns - .xcc_tbl, 7
	qword .xcc_o - .xcc_tbl, 8,   .xcc_no - .xcc_tbl, 9
	qword .xcc_l - .xcc_tbl, 10,  .xcc_nge - .xcc_tbl, 10
	qword .xcc_ge - .xcc_tbl, 11, .xcc_nl - .xcc_tbl, 11
	qword .xcc_le - .xcc_tbl, 12, .xcc_ng - .xcc_tbl, 12
	qword .xcc_g - .xcc_tbl, 13,  .xcc_nle - .xcc_tbl, 13
	qword 0, 0

align 4
// _emit_x64_cond(arg0=IsaState*, arg1=cc_code(0..13)) -> ret0=fresh br_<id>
_emit_x64_cond:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, cc @ abi.s1, id @ abi.s2, sb @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			cc = a1
			sb = mem64[is + IsaState.sb_defs]
			a0 = is
			addr.near @a1, .xc_br
			invoke _def_bool_open
			id = r0
			match cc
				when 0 then
					a0 = sb
					addr.near @a1, .xc_fz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
				when 1 then
					a0 = sb
					addr.near @a1, .xc_nfz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 2 then
					a0 = sb
					addr.near @a1, .xc_fc
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_c]
					invoke verify_expr.sb_put_u64
				when 3 then
					a0 = sb
					addr.near @a1, .xc_nfc
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_c]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 4 then
					// be: (or fc fz)
					a0 = sb
					addr.near @a1, .xc_or_fc
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_c]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_fz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 5 then
					// a: (and (not fc) (not fz))
					a0 = sb
					addr.near @a1, .xc_and_nfc
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_c]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_nfz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_2cl
					invoke verify_expr.sb_puts
				when 6 then
					a0 = sb
					addr.near @a1, .xc_fn
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
				when 7 then
					a0 = sb
					addr.near @a1, .xc_nfn
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 8 then
					a0 = sb
					addr.near @a1, .xc_fv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
				when 9 then
					a0 = sb
					addr.near @a1, .xc_nfv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 10 then
					// l: (xor fn fv)
					a0 = sb
					addr.near @a1, .xc_xor_fn
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_fv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 11 then
					// ge: (= fn fv)
					a0 = sb
					addr.near @a1, .xc_eq_fn
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_fv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
					a0 = sb
					a1 = ')'
					invoke verify_expr.sb_putc
				when 12 then
					// le: (or fz (xor fn fv))
					a0 = sb
					addr.near @a1, .xc_or_fz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_xor
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_fv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_2cl
					invoke verify_expr.sb_puts
				else
					// g (13): (and (not fz) (= fn fv))
					a0 = sb
					addr.near @a1, .xc_and_nfz
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_z]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_eq
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_n]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_sp_fv
					invoke verify_expr.sb_puts
					a0 = sb
					a1 = mem64[is + IsaState.flg_v]
					invoke verify_expr.sb_put_u64
					a0 = sb
					addr.near @a1, .xc_2cl
					invoke verify_expr.sb_puts
			end
			a0 = is
			invoke _def_close
			r0 = id
		end
		ret
	end
.xc_br:      byte "br_", 0
.xc_fz:      byte "fz_", 0
.xc_nfz:     byte "(not fz_", 0
.xc_fc:      byte "fc_", 0
.xc_nfc:     byte "(not fc_", 0
.xc_fn:      byte "fn_", 0
.xc_nfn:     byte "(not fn_", 0
.xc_fv:      byte "fv_", 0
.xc_nfv:     byte "(not fv_", 0
.xc_or_fc:   byte "(or fc_", 0
.xc_sp_fz:   byte " fz_", 0
.xc_and_nfc: byte "(and (not fc_", 0
.xc_sp_nfz:  byte ") (not fz_", 0
.xc_xor_fn:  byte "(xor fn_", 0
.xc_eq_fn:   byte "(= fn_", 0
.xc_sp_fv:   byte " fv_", 0
.xc_or_fz:   byte "(or fz_", 0
.xc_sp_xor:  byte " (xor fn_", 0
.xc_and_nfz: byte "(and (not fz_", 0
.xc_sp_eq:   byte ") (= fn_", 0
.xc_2cl:     byte "))", 0

align 4
// _emit_a64_cond(arg0=IsaState*, arg1=arm_cond(0..15)) -> ret0=fresh br_<id>
_emit_a64_cond:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let is @ abi.s0, cc @ abi.s1, id @ abi.s2, sb @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			cc = a1
			sb = mem64[is + IsaState.sb_defs]
			// Map ARM cond codes 0..15:
			// 0=eq,1=ne,2=cs(C),3=cc(!C),4=mi(N),5=pl(!N),6=vs(V),7=vc(!V),
			// 8=hi(C & !Z),9=ls(!C | Z),10=ge(N==V),11=lt(N!=V),12=gt(!Z & N==V),13=le(Z | N!=V),14..15=true
			if cc == 8 then
				a0 = is
				addr.near @a1, .ac_br
				invoke _def_bool_open
				id = r0
				a0 = sb
				addr.near @a1, .ac_hi1
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = mem64[is + IsaState.flg_c]
				invoke verify_expr.sb_put_u64
				a0 = sb
				addr.near @a1, .ac_hi2
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = mem64[is + IsaState.flg_z]
				invoke verify_expr.sb_put_u64
				a0 = sb
				addr.near @a1, .ac_2cl
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				r0 = id
				goto .eac_ret
			end
			if cc == 9 then
				a0 = is
				addr.near @a1, .ac_br
				invoke _def_bool_open
				id = r0
				a0 = sb
				addr.near @a1, .ac_ls1
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = mem64[is + IsaState.flg_c]
				invoke verify_expr.sb_put_u64
				a0 = sb
				addr.near @a1, .ac_ls2
				invoke verify_expr.sb_puts
				a0 = sb
				a1 = mem64[is + IsaState.flg_z]
				invoke verify_expr.sb_put_u64
				a0 = sb
				a1 = ')'
				invoke verify_expr.sb_putc
				a0 = is
				invoke _def_close
				r0 = id
				goto .eac_ret
			end
			if cc >=u 14 then
				a0 = is
				addr.near @a1, .ac_br
				invoke _def_bool_open
				id = r0
				a0 = sb
				addr.near @a1, .ac_true
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				r0 = id
				goto .eac_ret
			end
			// Reuse _emit_x64_cond for identical flag formulas
			match cc
				when 0 then
					a1 = 0
				when 1 then
					a1 = 1
				when 2 then
					a1 = 2
				when 3 then
					a1 = 3
				when 4 then
					a1 = 6
				when 5 then
					a1 = 7
				when 6 then
					a1 = 8
				when 7 then
					a1 = 9
				when 10 then
					a1 = 11
				when 11 then
					a1 = 10
				when 12 then
					a1 = 13
				else
					a1 = 12
			end
			a0 = is
			invoke _emit_x64_cond
			.eac_ret:
		end
		ret
	end
.ac_br:   byte "br_", 0
.ac_hi1:  byte "(and fc_", 0
.ac_hi2:  byte " (not fz_", 0
.ac_ls1:  byte "(or (not fc_", 0
.ac_ls2:  byte ") fz_", 0
.ac_true: byte "true", 0
.ac_2cl:  byte "))", 0

// ============================================================================
// x86-64 Operand & Instruction Semantics
// ============================================================================

align 4
// _x64_eval_imm(arg0=IsaState*, arg1=Expr*) -> ret0=val, ret1=ok(1/0)
_x64_eval_imm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let st @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a1 == 0 then
				r0 = 0
				r1 = 1
				goto .xei_ret
			end
			st = mem64[a0 + IsaState.cur_st]
			a0 = a1
			a1 = mem64[st + sapphire.SN_MOD]
			a2 = mem64[st + sapphire.SN_SCOPE]
			invoke core.eval_layout_int
			r1 := a2
			.xei_ret:
		end
		ret
	end

align 4
// _expr_has_sym(arg0=Expr*) -> ret0=1 if expr references any symbol/label/$, else 0
_expr_has_sym:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let ex @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ex = a0
			if ex == 0 then
				r0 = 0
				goto .ehs_ret
			end
			t0:32 = mem32[ex + sapphire.EX_KIND]
			if t0 == sapphire.EXPR_INT then
				r0 = 0
				goto .ehs_ret
			end
			if t0 == sapphire.EXPR_UNARY then
				a0 = mem64[ex + sapphire.EX_A]
				invoke _expr_has_sym
				goto .ehs_ret
			end
			if t0 == sapphire.EXPR_BINARY then
				a0 = mem64[ex + sapphire.EX_A]
				invoke _expr_has_sym
				if r0 ~= 0 then
					goto .ehs_ret
				end
				a0 = mem64[ex + sapphire.EX_B]
				invoke _expr_has_sym
				goto .ehs_ret
			end
			r0 = 1
			.ehs_ret:
		end
		ret
	end

align 4
// _x64_mem_addr(arg0=IsaState*, arg1=X86Op*) -> ret0=addr_tmp_id(0=err), ret1=is_stack_rel(0/1)
_x64_mem_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let is @ abi.s0, op @ abi.s1, acc @ abi.s2, is_stk @ abi.s3, sc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx_id: u64), align 16
			is = a0
			op = a1
			acc = 0
			is_stk = 0

			// Base register
			t0 = mem64[op + x86_enc.XO_BASE_CLS]
			if t0 == x86_enc.XR_GP64 then
				a1 = mem64[op + x86_enc.XO_BASE_NUM]
				if a1 == 4 then
					// Only mark stack-relative when unindexed (no dynamic [rsp + idx])!
					t1:32 = mem8[op + x86_enc.XO_IDX_CLS]
					if t1 == x86_enc.XR_NONE then
						is_stk = 1
					end
				end
				a0 = is
				invoke _def_tmp_reg
				acc = r0
			elseif t0 == x86_enc.XR_GP32 then
				a1 = mem64[op + x86_enc.XO_BASE_NUM]
				a0 = is
				invoke _def_tmp_reg
				a2 = r0
				a0 = is
				addr.near @a1, .xma_z32
				invoke _def_tmp_un
				acc = r0
			elseif t0 == x86_enc.XR_RIP then
				// RIP-relative address: symbolic expr already resolves to absolute addr; pure numeric disp adds RIP_next!
				a1 = mem64[op + x86_enc.XO_DISP]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					r0 = 0
					r1 = 0
					goto .xma_ret
				end
				mem64[stack + frame.idx_id] = r0
				a0 = mem64[op + x86_enc.XO_DISP]
				invoke _expr_has_sym
				if r0 == 0 then
					// Numeric displacement from next RIP = ST_ORG + SN_OFFSET + SN_SIZE_B
					a0 = mem64[is + IsaState.cur_st]
					t0 = mem64[state + sapphire.ST_ORG]
					t1 = mem64[a0 + sapphire.SN_OFFSET]
					t0 += t1
					t1 = mem64[a0 + sapphire.SN_SIZE_B]
					t0 += t1
					t1 = mem64[stack + frame.idx_id]
					t1 += t0
					mem64[stack + frame.idx_id] = t1
				end
				a1 = mem64[stack + frame.idx_id]
				a0 = is
				invoke _def_tmp_const
				r1 = 0
				goto .xma_ret
			elseif t0 ~= x86_enc.XR_NONE then
				r0 = 0
				r1 = 0
				goto .xma_ret
			end

			// Index * scale
			t0:32 = mem8[op + x86_enc.XO_IDX_CLS]
			if t0 == x86_enc.XR_GP64 then
				a0 = is
				a1:32 = mem8[op + x86_enc.XO_IDX_NUM]
				invoke _def_tmp_reg
				sc:32 = mem8[op + x86_enc.XO_SCALE]
				if sc >u 1 then
					mem64[stack + frame.idx_id] = r0
					a0 = is
					a1 = sc
					invoke _def_tmp_const
					a3 = r0
					a2 = mem64[stack + frame.idx_id]
					a0 = is
					addr.near @a1, .xma_bvmul
					invoke _def_tmp_bin
				end
				if acc == 0 then
					acc = r0
				else
					a3 = r0
					a2 = acc
					a0 = is
					addr.near @a1, .xma_bvadd
					invoke _def_tmp_bin
					acc = r0
				end
			elseif t0 ~= x86_enc.XR_NONE then
				r0 = 0
				r1 = 0
				goto .xma_ret
			end

			// Displacement
			a1 = mem64[op + x86_enc.XO_DISP]
			if a1 ~= 0 then
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					r0 = 0
					r1 = 0
					goto .xma_ret
				end
				if r0 ~= 0 then
					if r0 <s 0 then
						// Negative [rsp - k] offset is NOT trusted as an in-frame stack slot!
						is_stk = 0
					end
					a1 = r0
					a0 = is
					invoke _def_tmp_const
					if acc == 0 then
						acc = r0
					else
						a3 = r0
						a2 = acc
						a0 = is
						addr.near @a1, .xma_bvadd
						invoke _def_tmp_bin
						acc = r0
					end
				end
			end

			if acc == 0 then
				a0 = is
				a1 = 0
				invoke _def_tmp_const
				acc = r0
			end
			r0 = acc
			r1 = is_stk
			.xma_ret:
		end
		ret
	end
.xma_z32:   byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
.xma_bvmul: byte "bvmul", 0
.xma_bvadd: byte "bvadd", 0

align 4
// _x64_read_op(arg0=IsaState*, arg1=X86Op*, arg2=default_bytes(1/2/4/8)) -> ret0=tmp_id(0=err), ret1=bits(8/16/32/64)
_x64_read_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let is @ abi.s0, op @ abi.s1, dbytes @ abi.s2, bw @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			op = a1
			dbytes = a2
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t0 = smem8[op + x86_enc.XO_RCLS]
				a1:32 = mem8[op + x86_enc.XO_RNUM]
				if t0 == x86_enc.XR_GP64 then
					a0 = is
					invoke _def_tmp_reg
					r1 = 64
					goto .xro_ret
				elseif t0 == x86_enc.XR_GP32 then
					a0 = is
					invoke _def_tmp_reg
					a2 = r0
					a0 = is
					addr.near @a1, .xro_z32
					invoke _def_tmp_un
					r1 = 32
					goto .xro_ret
				elseif t0 == x86_enc.XR_GP16 then
					a0 = is
					invoke _def_tmp_reg
					a2 = r0
					a0 = is
					addr.near @a1, .xro_z16
					invoke _def_tmp_un
					r1 = 16
					goto .xro_ret
				elseif t0 == x86_enc.XR_GP8 then
					a0 = is
					invoke _def_tmp_reg
					a2 = r0
					a0 = is
					addr.near @a1, .xro_z8
					invoke _def_tmp_un
					r1 = 8
					goto .xro_ret
				elseif t0 == x86_enc.XR_GP8H then
					a1 -= 4
					a0 = is
					invoke _def_tmp_reg
					a2 = r0
					a0 = is
					addr.near @a1, .xro_z8h
					invoke _def_tmp_un
					r1 = 8
					goto .xro_ret
				end
				r0 = 0
				r1 = 0
				goto .xro_ret
			elseif t0 == x86_enc.XOP_IMM then
				a0 = is
				a1 = mem64[op + x86_enc.XO_BASE_CLS]
				invoke _x64_eval_imm
				if r1 == 0 then
					r0 = 0
					r1 = 0
					goto .xro_ret
				end
				a1 = r0
				a0 = is
				invoke _def_tmp_const
				r1 = dbytes
				r1 <<= 3
				goto .xro_ret
			elseif t0 == x86_enc.XOP_MEM then
				t0:32 = mem8[op + x86_enc.XO_SZHINT]
				if t0 ~= 0 then
					dbytes = t0
				end
				if dbytes == 0 then
					dbytes = 8
				end
				bw = dbytes
				bw <<= 3
				a0 = is
				a1 = op
				invoke _x64_mem_addr
				if r0 == 0 then
					r1 = 0
					goto .xro_ret
				end
				a4 = r1
				a1 = r0
				a0 = is
				a2 = dbytes
				a3 = 0
				invoke _emit_mem_load
				r1 = bw
				goto .xro_ret
			end
			r0 = 0
			r1 = 0
			.xro_ret:
		end
		ret
	end
.xro_z32: byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
.xro_z16: byte "((_ zero_extend 48) ((_ extract 15 0) ", 0
.xro_z8:  byte "((_ zero_extend 56) ((_ extract 7 0) ", 0
.xro_z8h: byte "((_ zero_extend 56) ((_ extract 15 8) ", 0

align 4
// _x64_write_op(arg0=IsaState*, arg1=X86Op*, arg2=val_tmp_id, arg3=default_bytes) -> ret0=ok(1/0)
// Enforces exact x86-64 partial-register rules: 32-bit zero-extends [63:32]; 8/16-bit preserves upper bits!
_x64_write_op:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let is @ abi.s0, op @ abi.s1, vid @ abi.s2, dbytes @ abi.s3, rid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tid: u64), align 16
			is = a0
			op = a1
			vid = a2
			dbytes = a3
			t0:32 = mem8[op + x86_enc.XO_KIND]
			if t0 == x86_enc.XOP_REG then
				t0 = smem8[op + x86_enc.XO_RCLS]
				rid:32 = mem8[op + x86_enc.XO_RNUM]
				if t0 == x86_enc.XR_GP64 then
					a0 = is
					a1 = rid
					a2 = vid
					invoke _def_reg_from_tmp
					r0 = 1
					goto .xwo_ret
				elseif t0 == x86_enc.XR_GP32 then
					// 32-bit GP write zero-extends [63:32]!
					a0 = is
					addr.near @a1, .xwo_z32
					a2 = vid
					invoke _def_tmp_un
					a2 = r0
					a0 = is
					a1 = rid
					invoke _def_reg_from_tmp
					r0 = 1
					goto .xwo_ret
				elseif t0 == x86_enc.XR_GP16 then
					// Preserve [63:16], replace [15:0]
					a0 = is
					invoke _def_tmp_open
					mem64[stack + frame.tid] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_p16_1
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = rid
					a2 = mem64[is + rid * 8]
					invoke verify_expr.sb_put_reg_ssa
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_p16_2
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = vid
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_2cl
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
					a0 = is
					a1 = rid
					a2 = mem64[stack + frame.tid]
					invoke _def_reg_from_tmp
					r0 = 1
					goto .xwo_ret
				elseif t0 == x86_enc.XR_GP8 then
					// Preserve [63:8], replace [7:0]
					a0 = is
					invoke _def_tmp_open
					mem64[stack + frame.tid] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_p8_1
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = rid
					a2 = mem64[is + rid * 8]
					invoke verify_expr.sb_put_reg_ssa
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_p8_2
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = vid
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xwo_2cl
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
					a0 = is
					a1 = rid
					a2 = mem64[stack + frame.tid]
					invoke _def_reg_from_tmp
					r0 = 1
					goto .xwo_ret
				end
				r0 = 0
				goto .xwo_ret
			elseif t0 == x86_enc.XOP_MEM then
				t0:32 = mem8[op + x86_enc.XO_SZHINT]
				if t0 ~= 0 then
					dbytes = t0
				end
				if dbytes == 0 then
					dbytes = 8
				end
				a0 = is
				a1 = op
				invoke _x64_mem_addr
				if r0 == 0 then
					r0 = 0
					goto .xwo_ret
				end
				a4 = r1
				a1 = r0
				a0 = is
				a2 = vid
				a3 = dbytes
				invoke _emit_mem_store
				r0 = 1
				goto .xwo_ret
			end
			r0 = 0
			.xwo_ret:
		end
		ret
	end
.xwo_z32:   byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
.xwo_p16_1: byte "(concat ((_ extract 63 16) ", 0
.xwo_p16_2: byte ") ((_ extract 15 0) ", 0
.xwo_p8_1:  byte "(concat ((_ extract 63 8) ", 0
.xwo_p8_2:  byte ") ((_ extract 7 0) ", 0
.xwo_2cl:   byte "))", 0

align 4
// step_x86(arg0=IsaState*, arg1=Stmt*, arg2=X86Insn*) -> ret0=STEP_*
step_x86:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let is @ abi.s0, mnem @ abi.s1, ops @ abi.s2, nops @ abi.s3, bw @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op0: u64, op1: u64, op2: u64, lhs: u64, rhs: u64, res: u64, dbytes: u64, cc: u64, rem_id: u64), align 16
			is = a0
			mem64[is + IsaState.cur_st] = a1
			t0 = 0
			mem64[is + IsaState.br_cond_id] = t0
			mem64[is + IsaState.err_msg] = t0

			mnem = mem64[a2 + x86_enc.XI_MNEM]
			nops:32 = mem8[a2 + x86_enc.XI_NOPS]
			ops = a2
			ops += x86_enc.XI_OPS
			mem64[stack + frame.op0] = ops
			t0 = ops
			t0 += x86_enc.XO_SIZE
			mem64[stack + frame.op1] = t0
			t0 += x86_enc.XO_SIZE
			mem64[stack + frame.op2] = t0

			// Infer default byte width from op0 (or op1 if op0 is unsized mem)
			t0 = 8
			if nops >=u 1 then
				a0 = mem64[stack + frame.op0]
				t1:32 = mem8[a0 + x86_enc.XO_KIND]
				if t1 == x86_enc.XOP_REG then
					t1 = smem8[a0 + x86_enc.XO_RCLS]
					if t1 == x86_enc.XR_GP32 then
						t0 = 4
					elseif t1 == x86_enc.XR_GP16 then
						t0 = 2
					elseif t1 == x86_enc.XR_GP8 then
						t0 = 1
					elseif t1 == x86_enc.XR_GP8H then
						t0 = 1
					end
				elseif t1 == x86_enc.XOP_MEM then
					t1:32 = mem8[a0 + x86_enc.XO_SZHINT]
					if t1 ~= 0 then
						t0 = t1
					elseif nops >=u 2 then
						a0 = mem64[stack + frame.op1]
						t1:32 = mem8[a0 + x86_enc.XO_KIND]
						if t1 == x86_enc.XOP_REG then
							t1 = smem8[a0 + x86_enc.XO_RCLS]
							if t1 == x86_enc.XR_GP32 then
								t0 = 4
							elseif t1 == x86_enc.XR_GP16 then
								t0 = 2
							elseif t1 == x86_enc.XR_GP8 then
								t0 = 1
							elseif t1 == x86_enc.XR_GP8H then
								t0 = 1
							end
						end
					end
				end
			end
			mem64[stack + frame.dbytes] = t0
			bw = t0
			bw <<= 3

			// Control-flow & NOP
			a0 = mnem
			addr.near @a1, .xm_nop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_NEXT
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_endbr64
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_NEXT
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_ret
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops ~= 0 then
					goto .sx_unsup
				end
				// Pop 8-byte return address slot: rsp += 8
				a0 = is
				a1 = 4
				invoke _def_tmp_reg
				mem64[stack + frame.lhs] = r0
				a0 = is
				a1 = 8
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .xop_add
				invoke _def_tmp_bin
				a2 = r0
				a0 = is
				a1 = 4
				invoke _def_reg_from_tmp
				r0 = STEP_RET
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_jmp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_JMP
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_call
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_CALL
				goto .sx_ret
			end

			// Conditional jumps j<cc>
			t0:32 = mem8[mnem]
			if t0:32 == 'j' then
				a0 = mnem
				a0 += 1
				invoke _x64_cond_code
				if r0 >=s 0 then
					a1 = r0
					a0 = is
					invoke _emit_x64_cond
					mem64[is + IsaState.br_cond_id] = r0
					r0 = STEP_JCC
					goto .sx_ret
				end
			elseif t0:32 == 'J' then
				a0 = mnem
				a0 += 1
				invoke _x64_cond_code
				if r0 >=s 0 then
					a1 = r0
					a0 = is
					invoke _emit_x64_cond
					mem64[is + IsaState.br_cond_id] = r0
					r0 = STEP_JCC
					goto .sx_ret
				end
			end

			// mov
			a0 = mnem
			addr.near @a1, .xm_mov
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				a0 = mem64[stack + frame.op0]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				if t0 == x86_enc.XOP_REG then
					t0:32 = mem8[a0 + x86_enc.XO_RNUM]
					if t0 == 2 then
						t0:32 = mem8[a0 + x86_enc.XO_RCLS]
						if t0 == x86_enc.XR_GP32 then
							goto .mov_chk_zrdx
						elseif t0 == x86_enc.XR_GP64 then
						.mov_chk_zrdx:
							a1 = mem64[stack + frame.op1]
							t1:32 = mem8[a1 + x86_enc.XO_KIND]
							if t1 == x86_enc.XOP_IMM then
								a0 = is
								a1 = mem64[a1 + x86_enc.XO_BASE_CLS]
								invoke _x64_eval_imm
								if r1 ~= 0 then
									if r0 == 0 then
										t0 = mem64[is + 16]
										mem64[is + IsaState.zero_rdx] = t0
									end
								end
							end
						end
					end
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// movzx
			a0 = mnem
			addr.near @a1, .xm_movzx
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = 1
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// movsx / movsxd
			a0 = mnem
			addr.near @a1, .xm_movsx
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .xm_movsxd
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = 4
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				if r1 == 8 then
					addr.near @a1, .xsx_8
				elseif r1 == 16 then
					addr.near @a1, .xsx_16
				else
					addr.near @a1, .xsx_32
				end
				a2 = r0
				a0 = is
				invoke _def_tmp_un
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// lea
			a0 = mnem
			addr.near @a1, .xm_lea
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _x64_mem_addr
				if r0 == 0 then
					goto .sx_unsup
				end
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// push (64-bit only; fail-closed on 16-bit push)
			a0 = mnem
			addr.near @a1, .xm_push
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.dbytes]
				if t0 ~= 8 then
					goto .sx_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = 8
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.lhs] = r0
				a0 = is
				a1 = 4
				invoke _def_tmp_reg
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = 8
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.rhs]
				a0 = is
				addr.near @a1, .xop_sub
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				a2 = r0
				a0 = is
				a1 = 4
				invoke _def_reg_from_tmp
				a0 = is
				a1 = mem64[stack + frame.res]
				a2 = mem64[stack + frame.lhs]
				a3 = 8
				a4 = 1
				invoke _emit_mem_store
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// pop (64-bit only; fail-closed on 16-bit pop)
			a0 = mnem
			addr.near @a1, .xm_pop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.dbytes]
				if t0 ~= 8 then
					goto .sx_unsup
				end
				a0 = is
				a1 = 4
				invoke _def_tmp_reg
				mem64[stack + frame.lhs] = r0
				a1 = r0
				a0 = is
				a2 = 8
				a3 = 0
				a4 = 1
				invoke _emit_mem_load
				mem64[stack + frame.res] = r0
				a0 = is
				a1 = 8
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .xop_add
				invoke _def_tmp_bin
				a2 = r0
				a0 = is
				a1 = 4
				invoke _def_reg_from_tmp
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = 8
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// add
			a0 = mnem
			addr.near @a1, .xm_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.rhs] = r0
				a3 = r0
				a0 = is
				addr.near @a1, .xop_add
				a2 = mem64[stack + frame.lhs]
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				a3 = r0
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a4 = bw
				invoke _emit_flags_add
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// sub / cmp
			a0 = mnem
			addr.near @a1, .xm_sub
			invoke sys.strcaseeq
			mem64[stack + frame.cc] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .xm_cmp
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.rhs] = r0
				a3 = r0
				a0 = is
				addr.near @a1, .xop_sub
				a2 = mem64[stack + frame.lhs]
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				a3 = r0
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a4 = bw
				a5 = 0
				invoke _emit_flags_sub
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					a0 = is
					a1 = mem64[stack + frame.op0]
					a2 = mem64[stack + frame.res]
					a3 = mem64[stack + frame.dbytes]
					invoke _x64_write_op
					if r0 == 0 then
						goto .sx_unsup
					end
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// and / test / or / xor
			a0 = mnem
			addr.near @a1, .xm_and
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sx_logic
			end
			a0 = mnem
			addr.near @a1, .xm_test
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sx_logic
			end
			a0 = mnem
			addr.near @a1, .xm_or
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sx_logic
			end
			a0 = mnem
			addr.near @a1, .xm_xor
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 4
				goto .sx_logic
			end
			goto .sx_after_logic

			.sx_logic:
			mem64[stack + frame.cc] = a0
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.dbytes]
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			mem64[stack + frame.lhs] = r0
			bw = r1
			a0 = is
			a1 = mem64[stack + frame.op1]
			a2 = mem64[stack + frame.dbytes]
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			mem64[stack + frame.rhs] = r0
			t0 = mem64[stack + frame.cc]
			if t0 == 3 then
				addr.near @a1, .xop_or
			elseif t0 == 4 then
				addr.near @a1, .xop_xor
			else
				addr.near @a1, .xop_and
			end
			a0 = is
			a2 = mem64[stack + frame.lhs]
			a3 = mem64[stack + frame.rhs]
			invoke _def_tmp_bin
			mem64[stack + frame.res] = r0
			a1 = r0
			a0 = is
			a2 = bw
			invoke _emit_flags_logic
			t0 = mem64[stack + frame.cc]
			if t0 ~= 2 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
			end
			// A full-width self-XOR defines a known zero SSA version, not
			// a fact about subsequent writes to the physical register.
			t0 = mem64[stack + frame.cc]
			if t0 == 4 then
				if bw <u 32 then
					goto .logic_done
				end
				a0 = mem64[stack + frame.op0]
				a1 = mem64[stack + frame.op1]
				t0:32 = mem8[a0 + x86_enc.XO_KIND]
				t1:32 = mem8[a1 + x86_enc.XO_KIND]
				if t0 ~= x86_enc.XOP_REG then
					goto .logic_done
				end
				if t1 ~= t0 then
					goto .logic_done
				end
				t0:32 = mem8[a0 + x86_enc.XO_RCLS]
				t1:32 = mem8[a1 + x86_enc.XO_RCLS]
				if t0 ~= t1 then
					goto .logic_done
				end
				t0:32 = mem8[a0 + x86_enc.XO_RNUM]
				t1:32 = mem8[a1 + x86_enc.XO_RNUM]
				if t0 == 2 then
					if t1 == 2 then
						t0 = mem64[is + 16]
						mem64[is + IsaState.zero_rdx] = t0
					end
				end
			end
			.logic_done:
			r0 = STEP_NEXT
			goto .sx_ret

			.sx_after_logic:
			// shl / sal / shr / sar (mask count by 63 for 64-bit, 31 for 32-bit!)
			a0 = mnem
			addr.near @a1, .xm_shl
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .xm_sal
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = 1
				goto .sx_shift
			end
			a0 = mnem
			addr.near @a1, .xm_shr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sx_shift
			end
			a0 = mnem
			addr.near @a1, .xm_sar
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sx_shift
			end
			goto .sx_after_shift

			.sx_shift:
			mem64[stack + frame.cc] = a0
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.dbytes]
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			mem64[stack + frame.lhs] = r0
			bw = r1
			a0 = is
			a1 = mem64[stack + frame.op1]
			a2 = 1
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			// Mask shift count: 0x3f if bits==64 else 0x1f
			mem64[stack + frame.rhs] = r0
			a0 = is
			if bw == 64 then
				a1 = 63
			else
				a1 = 31
			end
			invoke _def_tmp_const
			a3 = r0
			a2 = mem64[stack + frame.rhs]
			a0 = is
			addr.near @a1, .xop_and
			invoke _def_tmp_bin
			mem64[stack + frame.rhs] = r0
			// For 8/16/32-bit sar, sign-extend lhs to 64 bits before bvashr so sign bit propagates!
			t0 = mem64[stack + frame.cc]
			if t0 == 3 then
				if bw == 8 then
					a0 = is
					addr.near @a1, .xsx_8
					a2 = mem64[stack + frame.lhs]
					invoke _def_tmp_un
					mem64[stack + frame.lhs] = r0
				elseif bw == 16 then
					a0 = is
					addr.near @a1, .xsx_16
					a2 = mem64[stack + frame.lhs]
					invoke _def_tmp_un
					mem64[stack + frame.lhs] = r0
				elseif bw == 32 then
					a0 = is
					addr.near @a1, .xsx_32
					a2 = mem64[stack + frame.lhs]
					invoke _def_tmp_un
					mem64[stack + frame.lhs] = r0
				end
				addr.near @a1, .xop_ashr
			elseif t0 == 2 then
				addr.near @a1, .xop_lshr
			else
				addr.near @a1, .xop_shl
			end
			a0 = is
			a2 = mem64[stack + frame.lhs]
			a3 = mem64[stack + frame.rhs]
			invoke _def_tmp_bin
			mem64[stack + frame.res] = r0
			a2 = r0
			a0 = is
			a1 = mem64[stack + frame.rhs]
			a3 = bw
			invoke _emit_flags_shift_x86
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.res]
			a3 = mem64[stack + frame.dbytes]
			invoke _x64_write_op
			if r0 == 0 then
				goto .sx_unsup
			end
			r0 = STEP_NEXT
			goto .sx_ret

			.sx_after_shift:
			// neg / not / inc / dec
			a0 = mnem
			addr.near @a1, .xm_neg
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.rhs] = r0
				bw = r1
				a0 = is
				a1 = 0
				invoke _def_tmp_const
				mem64[stack + frame.lhs] = r0
				a2 = r0
				a3 = mem64[stack + frame.rhs]
				a0 = is
				addr.near @a1, .xop_sub
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				a3 = r0
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a4 = bw
				a5 = 0
				invoke _emit_flags_sub
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_not
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				a2 = r0
				a0 = is
				addr.near @a1, .xop_not
				invoke _def_tmp_un
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end
			a0 = mnem
			addr.near @a1, .xm_inc
			invoke sys.strcaseeq
			mem64[stack + frame.cc] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .xm_dec
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				// inc/dec preserve CF! Save old flg_c and restore after add/sub flags.
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				a1 = 1
				invoke _def_tmp_const
				mem64[stack + frame.rhs] = r0
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, .xop_add
				else
					addr.near @a1, .xop_sub
				end
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				t1 = mem64[is + IsaState.flg_c]
				mem64[stack + frame.op2] = t1
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					a0 = is
					a1 = mem64[stack + frame.lhs]
					a2 = mem64[stack + frame.rhs]
					a3 = mem64[stack + frame.res]
					a4 = bw
					invoke _emit_flags_add
				else
					a0 = is
					a1 = mem64[stack + frame.lhs]
					a2 = mem64[stack + frame.rhs]
					a3 = mem64[stack + frame.res]
					a4 = bw
					a5 = 0
					invoke _emit_flags_sub
				end
				t1 = mem64[stack + frame.op2]
				mem64[is + IsaState.flg_c] = t1
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// imul (2-op or 3-op)
			a0 = mnem
			addr.near @a1, .xm_imul
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops == 2 then
					a0 = is
					a1 = mem64[stack + frame.op0]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					mem64[stack + frame.lhs] = r0
					a0 = is
					a1 = mem64[stack + frame.op1]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					a3 = r0
					a2 = mem64[stack + frame.lhs]
					a0 = is
					addr.near @a1, .xop_mul
					invoke _def_tmp_bin
					a2 = r0
					a0 = is
					a1 = mem64[stack + frame.op0]
					a3 = mem64[stack + frame.dbytes]
					invoke _x64_write_op
					if r0 == 0 then
						goto .sx_unsup
					end
					a0 = is
					invoke _havoc_flags
					r0 = STEP_NEXT
					goto .sx_ret
				elseif nops == 3 then
					a0 = is
					a1 = mem64[stack + frame.op1]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					mem64[stack + frame.lhs] = r0
					a0 = is
					a1 = mem64[stack + frame.op2]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					a3 = r0
					a2 = mem64[stack + frame.lhs]
					a0 = is
					addr.near @a1, .xop_mul
					invoke _def_tmp_bin
					a2 = r0
					a0 = is
					a1 = mem64[stack + frame.op0]
					a3 = mem64[stack + frame.dbytes]
					invoke _x64_write_op
					if r0 == 0 then
						goto .sx_unsup
					end
					a0 = is
					invoke _havoc_flags
					r0 = STEP_NEXT
					goto .sx_ret
				end
				goto .sx_unsup
			end

			// div / idiv (1-operand: rdx:rax / op0 -> rax=quot, rdx=rem; emits div-by-0 VC when check_arith!)
			a0 = mnem
			addr.near @a1, .xm_div
			invoke sys.strcaseeq
			mem64[stack + frame.cc] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .xm_idiv
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				if nops ~= 1 then
					goto .sx_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.rhs] = r0
				bw = r1
				if bw ~= 64 then
					goto .sx_unsup
				end
				// Emit div-by-zero & quotient-overflow VCs if check_arith != 0
				t0 = mem64[is + IsaState.check_arith]
				if t0 ~= 0 then
					a0 = is
					addr.near @a1, .xav_pfx
					invoke _def_bool_open
					mem64[stack + frame.res] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xav_ne0
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.rhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xav_zero_cl
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
					a0 = is
					a1 = mem64[stack + frame.res]
					a2 = 1
					invoke _record_arith_vc
				end
				// Compute quotient & remainder on 128-bit rdx:rax / rhs
				a0 = is
				a1 = 0
				invoke _def_tmp_reg
				mem64[stack + frame.lhs] = r0
				a0 = is
				a1 = 2
				invoke _def_tmp_reg
				mem64[stack + frame.op2] = r0
				// Exact narrowing only for proven zero/sign-extended dividends.
				// A phi or intervening write has a different SSA id.
				t0 = mem64[is + 16]
				if t0 == 0 then
					goto .wide_div
				end
				t1 = mem64[stack + frame.cc]
				if t1 ~= 0 then
					t1 = mem64[is + IsaState.zero_rdx]
					if t0 ~= t1 then
						goto .wide_div
					end
				else
					t1 = mem64[is + IsaState.cqo_rdx]
					if t0 ~= t1 then
						goto .wide_div
					end
					t0 = mem64[is]
					t1 = mem64[is + IsaState.cqo_rax]
					if t0 ~= t1 then
						goto .wide_div
					end
					t0 = mem64[is + IsaState.check_arith]
					if t0 ~= 0 then
						a0 = is
						addr.near @a1, .xav_pfx
						invoke _def_bool_open
						mem64[stack + frame.res] = r0
						a0 = mem64[is + IsaState.sb_defs]
						addr.near @a1, .min_div
						invoke verify_expr.sb_puts
						a0 = mem64[is + IsaState.sb_defs]
						a1 = mem64[stack + frame.lhs]
						invoke _put_tmp
						a0 = mem64[is + IsaState.sb_defs]
						addr.near @a1, .minus_one
						invoke verify_expr.sb_puts
						a0 = mem64[is + IsaState.sb_defs]
						a1 = mem64[stack + frame.rhs]
						invoke _put_tmp
						a0 = mem64[is + IsaState.sb_defs]
						addr.near @a1, .xdiv_3
						invoke verify_expr.sb_puts
						a0 = is
						invoke _def_close
						a0 = is
						a1 = mem64[stack + frame.res]
						a2 = 2
						invoke _record_arith_vc
					end
				end
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, verify_expr.vexpr_bv_udiv
				else
					addr.near @a1, verify_expr.vexpr_bv_sdiv
				end
				a0 = is
				a2 = mem64[stack + frame.lhs]
				a3 = mem64[stack + frame.rhs]
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, verify_expr.vexpr_bv_urem
				else
					addr.near @a1, verify_expr.vexpr_bv_srem
				end
				a0 = is
				a2 = mem64[stack + frame.lhs]
				a3 = mem64[stack + frame.rhs]
				invoke _def_tmp_bin
				mem64[stack + frame.rem_id] = r0
				goto .div_write
				.wide_div:
				// Quotient-overflow VC (x86 #DE): 128-bit quotient must fit in 64-bit unsigned (div) or signed (idiv)!
				t0 = mem64[is + IsaState.check_arith]
				if t0 ~= 0 then
					a0 = is
					addr.near @a1, .xav_pfx
					invoke _def_bool_open
					mem64[stack + frame.rem_id] = r0
					a0 = mem64[is + IsaState.sb_defs]
					t1 = mem64[stack + frame.cc]
					if t1 ~= 0 then
						addr.near @a1, .xdiv_ov_u1
					else
						addr.near @a1, .xdiv_ov_s1
					end
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.op2]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ' '
					invoke verify_expr.sb_putc
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					t1 = mem64[stack + frame.cc]
					if t1 ~= 0 then
						addr.near @a1, .xdiv_u2
					else
						addr.near @a1, .xdiv_s2
					end
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.rhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					t1 = mem64[stack + frame.cc]
					if t1 ~= 0 then
						addr.near @a1, .xdiv_ov_u3
					else
						addr.near @a1, .xdiv_ov_s3
					end
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
					a0 = is
					a1 = mem64[stack + frame.rem_id]
					a2 = 2
					invoke _record_arith_vc
				end
				// 128-bit dividend (concat rdx rax) / zero_extend(64, rhs) (or sign_extend for idiv)
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, .xdiv_u1
				else
					addr.near @a1, .xdiv_s1
				end
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.op2]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, .xdiv_u2
				else
					addr.near @a1, .xdiv_s2
				end
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xdiv_3
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				// Remainder
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.rem_id] = r0
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, .xrem_u1
				else
					addr.near @a1, .xrem_s1
				end
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.op2]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.cc]
				if t0 ~= 0 then
					addr.near @a1, .xdiv_u2
				else
					addr.near @a1, .xdiv_s2
				end
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xdiv_3
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				.div_write:
				// Write rax=quot, rdx=rem, havoc undefined flags
				a0 = is
				a1 = 0
				a2 = mem64[stack + frame.res]
				invoke _def_reg_from_tmp
				a0 = is
				a1 = 2
				a2 = mem64[stack + frame.rem_id]
				invoke _def_reg_from_tmp
				a0 = is
				invoke _havoc_flags
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// cqo / cdq (sign-extend rax->rdx or eax->edx)
			a0 = mnem
			addr.near @a1, .xm_cqo
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = 0
				invoke _def_tmp_reg
				mem64[stack + frame.lhs] = r0
				a0 = is
				a1 = 63
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .xop_ashr
				invoke _def_tmp_bin
				a2 = r0
				a0 = is
				a1 = 2
				invoke _def_reg_from_tmp
				t0 = mem64[is]
				mem64[is + IsaState.cqo_rax] = t0
				t0 = mem64[is + 16]
				mem64[is + IsaState.cqo_rdx] = t0
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// cmov<cc>
			a0 = mnem
			addr.near @a1, .xm_cmov
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				a0 = mnem
				a0 += 4
				invoke _x64_cond_code
				if r0 >=s 0 then
					a1 = r0
					a0 = is
					invoke _emit_x64_cond
					mem64[stack + frame.cc] = r0
					a0 = is
					a1 = mem64[stack + frame.op0]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					mem64[stack + frame.lhs] = r0
					a0 = is
					a1 = mem64[stack + frame.op1]
					a2 = mem64[stack + frame.dbytes]
					invoke _x64_read_op
					if r0 == 0 then
						goto .sx_unsup
					end
					mem64[stack + frame.rhs] = r0
					a0 = is
					invoke _def_tmp_open
					mem64[stack + frame.res] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xcm_ite
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.cc]
					invoke verify_expr.sb_put_u64
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ' '
					invoke verify_expr.sb_putc
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.rhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ' '
					invoke verify_expr.sb_putc
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ')'
					invoke verify_expr.sb_putc
					a0 = is
					invoke _def_close
					a0 = is
					a1 = mem64[stack + frame.op0]
					a2 = mem64[stack + frame.res]
					a3 = mem64[stack + frame.dbytes]
					invoke _x64_write_op
					if r0 == 0 then
						goto .sx_unsup
					end
					r0 = STEP_NEXT
					goto .sx_ret
				end
			end

			// set<cc>
			a0 = mnem
			addr.near @a1, .xm_set
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				a0 = mnem
				a0 += 3
				invoke _x64_cond_code
				if r0 >=s 0 then
					a1 = r0
					a0 = is
					invoke _emit_x64_cond
					mem64[stack + frame.cc] = r0
					a0 = is
					invoke _def_tmp_open
					mem64[stack + frame.res] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xcm_ite
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.cc]
					invoke verify_expr.sb_put_u64
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xset_10
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
					a0 = is
					a1 = mem64[stack + frame.op0]
					a2 = mem64[stack + frame.res]
					a3 = 1
					invoke _x64_write_op
					if r0 == 0 then
						goto .sx_unsup
					end
					r0 = STEP_NEXT
					goto .sx_ret
				end
			end

			// bswap (64-bit or 32-bit byte reverse)
			a0 = mnem
			addr.near @a1, .xm_bswap
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.dbytes]
				invoke _x64_read_op
				if r0 == 0 then
					goto .sx_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				if bw == 64 then
					addr.near @a1, .xbsw_64
				else
					addr.near @a1, .xbsw_32
				end
				invoke verify_expr.sb_puts
				// Emit (let ((_b t_<lhs>)) ...)
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				if bw == 64 then
					addr.near @a1, .xbsw_64b
				else
					addr.near @a1, .xbsw_32b
				end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.dbytes]
				invoke _x64_write_op
				if r0 == 0 then
					goto .sx_unsup
				end
				r0 = STEP_NEXT
				goto .sx_ret
			end

			// rol / ror (32-bit zero-extending & 64-bit; immediate and cl counts)
			a0 = mnem
			addr.near @a1, .xm_rol
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sx_rot
			end
			a0 = mnem
			addr.near @a1, .xm_ror
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 0
				goto .sx_rot
			end
			goto .sx_after_rot

			.sx_rot:
			mem64[stack + frame.cc] = a0
			if nops ~= 2 then
				goto .sx_unsup
			end
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.dbytes]
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			mem64[stack + frame.lhs] = r0
			bw = r1
			if bw ~= 64 then
				if bw ~= 32 then
					goto .sx_unsup
				end
			end
			a0 = is
			a1 = mem64[stack + frame.op1]
			a2 = 1
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			mem64[stack + frame.rhs] = r0
			// Mask count: & 63 for 64-bit, & 31 for 32-bit
			a0 = is
			if bw == 64 then
				a1 = 63
			else
				a1 = 31
			end
			invoke _def_tmp_const
			a3 = r0
			a2 = mem64[stack + frame.rhs]
			a0 = is
			addr.near @a1, .xop_and
			invoke _def_tmp_bin
			mem64[stack + frame.rhs] = r0
			// Rotate value expression
			a0 = is
			a1 = mem64[stack + frame.lhs]
			a2 = mem64[stack + frame.rhs]
			a3 = bw
			a4 = mem64[stack + frame.cc]
			invoke _emit_rot_tmp
			mem64[stack + frame.res] = r0
			// Flags
			a0 = is
			a1 = mem64[stack + frame.rhs]
			a2 = mem64[stack + frame.res]
			a3 = bw
			a4 = mem64[stack + frame.cc]
			invoke _emit_flags_rotate_x86
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.res]
			a3 = mem64[stack + frame.dbytes]
			invoke _x64_write_op
			if r0 == 0 then
				goto .sx_unsup
			end
			r0 = STEP_NEXT
			goto .sx_ret

			.sx_after_rot:
			// bsr / bsf / lzcnt / tzcnt (32-bit & 64-bit)
			a0 = mnem
			addr.near @a1, .xm_bsr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sx_bitscan
			end
			a0 = mnem
			addr.near @a1, .xm_bsf
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sx_bitscan
			end
			a0 = mnem
			addr.near @a1, .xm_lzcnt
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sx_bitscan
			end
			a0 = mnem
			addr.near @a1, .xm_tzcnt
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 4
				goto .sx_bitscan
			end
			goto .sx_after_bitscan

			.sx_bitscan:
			mem64[stack + frame.cc] = a0
			if nops ~= 2 then
				goto .sx_unsup
			end
			a0 = mem64[stack + frame.op0]
			t0:32 = mem8[a0 + x86_enc.XO_KIND]
			if t0 ~= x86_enc.XOP_REG then
				goto .sx_unsup
			end
			t0 = smem8[a0 + x86_enc.XO_RCLS]
			if t0 == x86_enc.XR_GP32 then
				t1 = 4
				bw = 32
			elseif t0 == x86_enc.XR_GP64 then
				t1 = 8
				bw = 64
			else
				goto .sx_unsup
			end
			mem64[stack + frame.dbytes] = t1
			a0 = is
			a1 = mem64[stack + frame.op1]
			a2 = mem64[stack + frame.dbytes]
			invoke _x64_read_op
			if r0 == 0 then
				goto .sx_unsup
			end
			if r1 ~= bw then
				goto .sx_unsup
			end
			mem64[stack + frame.lhs] = r0
			t0 = mem64[stack + frame.cc]
			if t0 <=u 2 then
				// bsr / bsf: dst = (src == 0) ? fresh_bv64 : (63 - clz64(src) | ctz64(src))
				a0 = is
				invoke _fresh_id
				mem64[stack + frame.rem_id] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_ub_decl
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rem_id]
				invoke verify_expr.sb_put_u64
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_ub_end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_ite_src
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_zero_ub
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rem_id]
				invoke verify_expr.sb_put_u64
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				t0 = mem64[stack + frame.cc]
				if t0 == 1 then
					// bsr: 63 - clz64(src)
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xb_bsr_pre
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_clz64_tmp
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ')'
					invoke verify_expr.sb_putc
				else
					// bsf: ctz64(src)
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_ctz64_tmp
				end
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ')'
				invoke verify_expr.sb_putc
				a0 = is
				invoke _def_close
				a0 = is
				a1 = mem64[stack + frame.op0]
				t0:32 = mem8[a1 + x86_enc.XO_RNUM]
				a0 = is
				a1 = t0
				a2 = mem64[stack + frame.res]
				invoke _def_reg_from_tmp
				a0 = is
				invoke _havoc_flags
				a0 = is
				addr.near @a1, .xb_fz
				invoke _def_bool_open
				mem64[is + IsaState.flg_z] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_eq_open
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .xb_zero_end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				r0 = STEP_NEXT
				goto .sx_ret
			end
			// lzcnt / tzcnt
			a0 = is
			invoke _def_tmp_open
			mem64[stack + frame.res] = r0
			t0 = mem64[stack + frame.cc]
			if t0 == 3 then
				if bw == 64 then
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_clz64_tmp
				else
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xb_lz32_pre
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_clz64_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xb_lz32_post
					invoke verify_expr.sb_puts
				end
			else
				if bw == 64 then
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_ctz64_tmp
				else
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xb_tz32_pre
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .xb_tz32_mid
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_ctz64_tmp
					a0 = mem64[is + IsaState.sb_defs]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
			end
			a0 = is
			invoke _def_close
			a0 = mem64[stack + frame.op0]
			t0:32 = mem8[a0 + x86_enc.XO_RNUM]
			a0 = is
			a1 = t0
			a2 = mem64[stack + frame.res]
			invoke _def_reg_from_tmp
			// Flags: CF = (src == 0), ZF = (res == 0), SF/OF undefined
			a0 = is
			invoke _havoc_flags
			a0 = is
			addr.near @a1, .xb_fz
			invoke _def_bool_open
			mem64[is + IsaState.flg_z] = r0
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .xb_eq_open
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.res]
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .xb_zero_end
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
			a0 = is
			addr.near @a1, .xb_fc
			invoke _def_bool_open
			mem64[is + IsaState.flg_c] = r0
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .xb_eq_open
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.lhs]
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .xb_zero_end
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
			r0 = STEP_NEXT
			goto .sx_ret

			.sx_after_bitscan:
			.sx_unsup:
			addr.near @t0, .m_x86_unsup
			mem64[is + IsaState.err_msg] = t0
			r0 = STEP_UNSUP
			.sx_ret:
			mem64[is + IsaState.step_kind] = r0
		end
		ret
	end
.xm_nop:     byte "nop", 0
.xm_endbr64: byte "endbr64", 0
.xm_ret:     byte "ret", 0
.xm_jmp:     byte "jmp", 0
.xm_call:    byte "call", 0
.xm_mov:     byte "mov", 0
.xm_movzx:   byte "movzx", 0
.xm_movsx:   byte "movsx", 0
.xm_movsxd:  byte "movsxd", 0
.xm_lea:     byte "lea", 0
.xm_push:    byte "push", 0
.xm_pop:     byte "pop", 0
.xm_add:     byte "add", 0
.xm_sub:     byte "sub", 0
.xm_cmp:     byte "cmp", 0
.xm_and:     byte "and", 0
.xm_test:    byte "test", 0
.xm_or:      byte "or", 0
.xm_xor:     byte "xor", 0
.xm_shl:     byte "shl", 0
.xm_sal:     byte "sal", 0
.xm_shr:     byte "shr", 0
.xm_sar:     byte "sar", 0
.xm_neg:     byte "neg", 0
.xm_not:     byte "not", 0
.xm_inc:     byte "inc", 0
.xm_dec:     byte "dec", 0
.xm_imul:    byte "imul", 0
.xm_div:     byte "div", 0
.xm_idiv:    byte "idiv", 0
.xm_cqo:     byte "cqo", 0
.xm_cmov:    byte "cmov", 0
.xm_set:     byte "set", 0
.xm_bswap:   byte "bswap", 0
.xm_rol:     byte "rol", 0
.xm_ror:     byte "ror", 0
.xm_bsr:     byte "bsr", 0
.xm_bsf:     byte "bsf", 0
.xm_lzcnt:   byte "lzcnt", 0
.xm_tzcnt:   byte "tzcnt", 0
.xop_add:    byte "bvadd", 0
.xop_sub:    byte "bvsub", 0
.xop_mul:    byte "bvmul", 0
.xop_and:    byte "bvand", 0
.xop_or:     byte "bvor", 0
.xop_xor:    byte "bvxor", 0
.xop_shl:    byte "bvshl", 0
.xop_lshr:   byte "bvlshr", 0
.xop_ashr:   byte "bvashr", 0
.xop_not:    byte "(bvnot ", 0
.xsx_8:      byte "((_ sign_extend 56) ((_ extract 7 0) ", 0
.xsx_16:     byte "((_ sign_extend 48) ((_ extract 15 0) ", 0
.xsx_32:     byte "((_ sign_extend 32) ((_ extract 31 0) ", 0
.xav_pfx:    byte "avc_", 0
.xav_ne0:    byte "(not (= ", 0
.xav_zero_cl: byte " #x0000000000000000))", 0
.min_div: byte "(not (and (= #x8000000000000000 ", 0
.minus_one: byte ") (= #xffffffffffffffff ", 0
.xdiv_u1:    byte "((_ extract 63 0) (bvudiv (concat ", 0
.xdiv_s1:    byte "((_ extract 63 0) (bvsdiv (concat ", 0
.xrem_u1:    byte "((_ extract 63 0) (bvurem (concat ", 0
.xrem_s1:    byte "((_ extract 63 0) (bvsrem (concat ", 0
.xdiv_u2:    byte ") ((_ zero_extend 64) ", 0
.xdiv_s2:    byte ") ((_ sign_extend 64) ", 0
.xdiv_3:     byte ")))", 0
.xdiv_ov_u1: byte "(let ((_q (bvudiv (concat ", 0
.xdiv_ov_s1: byte "(let ((_q (bvsdiv (concat ", 0
.xdiv_ov_u3: byte ")))) (= ((_ extract 127 64) _q) #x0000000000000000))", 0
.xdiv_ov_s3: byte ")))) (= _q ((_ sign_extend 64) ((_ extract 63 0) _q))))", 0
.xcm_ite:    byte "(ite br_", 0
.xset_10:    byte " #x0000000000000001 #x0000000000000000)", 0
.xbsw_64:    byte "(let ((_b ", 0
.xbsw_32:    byte "(let ((_b ", 0
.xbsw_64b:   byte ")) (concat ((_ extract 7 0) _b) ((_ extract 15 8) _b) ((_ extract 23 16) _b) ((_ extract 31 24) _b) ((_ extract 39 32) _b) ((_ extract 47 40) _b) ((_ extract 55 48) _b) ((_ extract 63 56) _b)))", 0
.xbsw_32b:   byte ")) (concat #x00000000 ((_ extract 7 0) _b) ((_ extract 15 8) _b) ((_ extract 23 16) _b) ((_ extract 31 24) _b)))", 0
.xb_ub_decl: byte "(declare-const ub_", 0
.xb_ub_end:  byte " (_ BitVec 64))\n", 0
.xb_ite_src: byte "(ite (= ", 0
.xb_zero_ub: byte " #x0000000000000000) ub_", 0
.xb_bsr_pre: byte "(bvsub #x000000000000003f ", 0
.xb_lz32_pre:  byte "(bvsub ", 0
.xb_lz32_post: byte " #x0000000000000020)", 0
.xb_tz32_pre:  byte "(ite (= ", 0
.xb_tz32_mid:  byte " #x0000000000000000) #x0000000000000020 ", 0
.xb_eq_open:  byte "(= ", 0
.xb_zero_end: byte " #x0000000000000000)", 0
.xb_fz:      byte "fz_", 0
.xb_fc:      byte "fc_", 0
.m_x86_unsup: byte "unmodeled x86-64 instruction", 0

// ============================================================================
// AArch64 Operand & Instruction Semantics
// ============================================================================

align 4
// _a64_read_reg(arg0=IsaState*, arg1=A64Op*) -> ret0=tmp_id(0=err), ret1=bits(32/64)
_a64_read_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let is @ abi.s0, op @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			is = a0
			op = a1
			t0:32 = mem16[op + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				r0 = 0
				r1 = 0
				goto .arr_ret
			end
			t0:32 = mem16[op + a64_enc.AO_A]
			a1 = mem64[op + a64_enc.AO_B]
			if t0 == a64_enc.RCLS_X then
				if a1 == 31 then
					a0 = is
					a1 = 0
					invoke _def_tmp_const
				else
					a0 = is
					invoke _def_tmp_reg
				end
				r1 = 64
				goto .arr_ret
			elseif t0 == a64_enc.RCLS_W then
				if a1 == 31 then
					a0 = is
					a1 = 0
					invoke _def_tmp_const
				else
					a0 = is
					invoke _def_tmp_reg
					a2 = r0
					a0 = is
					addr.near @a1, .arr_z32
					invoke _def_tmp_un
				end
				r1 = 32
				goto .arr_ret
			elseif t0 == a64_enc.RCLS_SP then
				a0 = is
				a1 = 31
				invoke _def_tmp_reg
				r1 = 64
				goto .arr_ret
			elseif t0 == a64_enc.RCLS_WSP then
				a0 = is
				a1 = 31
				invoke _def_tmp_reg
				a2 = r0
				a0 = is
				addr.near @a1, .arr_z32
				invoke _def_tmp_un
				r1 = 32
				goto .arr_ret
			end
			r0 = 0
			r1 = 0
			.arr_ret:
		end
		ret
	end
.arr_z32: byte "((_ zero_extend 32) ((_ extract 31 0) ", 0

align 4
// _a64_write_reg(arg0=IsaState*, arg1=A64Op*, arg2=val_tmp_id) -> ret0=ok(1/0)
_a64_write_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let is @ abi.s0, op @ abi.s1, vid @ abi.s2, rid @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			is = a0
			op = a1
			vid = a2
			t0:32 = mem16[op + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_REG then
				r0 = 0
				goto .awr_ret
			end
			t0:32 = mem16[op + a64_enc.AO_A]
			rid = mem64[op + a64_enc.AO_B]
			if t0 == a64_enc.RCLS_X then
				if rid == 31 then
					// Write to xzr is a no-op
					r0 = 1
					goto .awr_ret
				end
				a0 = is
				a1 = rid
				a2 = vid
				invoke _def_reg_from_tmp
				r0 = 1
				goto .awr_ret
			elseif t0 == a64_enc.RCLS_W then
				if rid == 31 then
					r0 = 1
					goto .awr_ret
				end
				// W-register write zero-extends [63:32]!
				a0 = is
				addr.near @a1, .awr_z32
				a2 = vid
				invoke _def_tmp_un
				a2 = r0
				a0 = is
				a1 = rid
				invoke _def_reg_from_tmp
				r0 = 1
				goto .awr_ret
			elseif t0 == a64_enc.RCLS_SP then
				a0 = is
				a1 = 31
				a2 = vid
				invoke _def_reg_from_tmp
				r0 = 1
				goto .awr_ret
			elseif t0 == a64_enc.RCLS_WSP then
				a0 = is
				addr.near @a1, .awr_z32
				a2 = vid
				invoke _def_tmp_un
				a2 = r0
				a0 = is
				a1 = 31
				invoke _def_reg_from_tmp
				r0 = 1
				goto .awr_ret
			end
			r0 = 0
			.awr_ret:
		end
		ret
	end
.awr_z32: byte "((_ zero_extend 32) ((_ extract 31 0) ", 0

align 4
// _a64_apply_mod(arg0=IsaState*, arg1=val_id, arg2=mod_kind, arg3=amt_expr_or_0, arg4=bw(32/64)) -> ret0=mod_tmp_id(0=err)
_a64_apply_mod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let is @ abi.s0, vid @ abi.s1, mk @ abi.s2, amt @ abi.s3, bw @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(id: u64, sb: u64), align 16
			is = a0
			vid = a1
			mk = a2
			bw = a4
			amt = 0
			if a3 ~= 0 then
				a0 = is
				a1 = a3
				invoke _x64_eval_imm
				if r1 == 0 then
					r0 = 0
					goto .aam_ret
				end
				amt = r0
			end
			if mk == a64_enc.AMOD_NONE then
				r0 = vid
				goto .aam_ret
			end
			if mk == a64_enc.AMOD_MSL then
				r0 = 0
				goto .aam_ret
			end
			// First apply extension if UXTB..SXTX
			if mk == a64_enc.AMOD_UXTB then
				a0 = is
				addr.near @a1, .am_z8
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			elseif mk == a64_enc.AMOD_UXTH then
				a0 = is
				addr.near @a1, .am_z16
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			elseif mk == a64_enc.AMOD_UXTW then
				a0 = is
				addr.near @a1, .am_z32
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			elseif mk == a64_enc.AMOD_SXTB then
				a0 = is
				addr.near @a1, .am_s8
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			elseif mk == a64_enc.AMOD_SXTH then
				a0 = is
				addr.near @a1, .am_s16
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			elseif mk == a64_enc.AMOD_SXTW then
				a0 = is
				addr.near @a1, .am_s32
				a2 = vid
				invoke _def_tmp_un
				vid = r0
			end
			if amt == 0 then
				r0 = vid
				goto .aam_ret
			end
			// Explicit ROR handling (64-bit or 32-bit zero-extended)
			if mk == a64_enc.AMOD_ROR then
				a0 = mem64[is + IsaState.sb_defs]
				mem64[stack + frame.sb] = a0
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.id] = r0
				if bw == 32 then
					amt &= 31
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .am_ror32_1
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = amt
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .am_ror32_2
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = vid
					invoke _put_tmp
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .am_ror32_3
					invoke verify_expr.sb_puts
				else
					amt &= 63
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .am_ror64_1
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = amt
					invoke verify_expr.sb_put_u64
					a0 = mem64[stack + frame.sb]
					addr.near @a1, .am_ror64_2
					invoke verify_expr.sb_puts
					a0 = mem64[stack + frame.sb]
					a1 = vid
					invoke _put_tmp
					a0 = mem64[stack + frame.sb]
					a1 = ')'
					invoke verify_expr.sb_putc
				end
				a0 = is
				invoke _def_close
				r0 = mem64[stack + frame.id]
				goto .aam_ret
			end
			// For 32-bit ASR, sign-extend bit 31 before bvashr!
			if mk == a64_enc.AMOD_ASR then
				if bw == 32 then
					a0 = is
					addr.near @a1, .am_s32
					a2 = vid
					invoke _def_tmp_un
					vid = r0
				end
			end
			a0 = is
			a1 = amt
			invoke _def_tmp_const
			a3 = r0
			a2 = vid
			a0 = is
			if mk == a64_enc.AMOD_LSR then
				addr.near @a1, .am_lshr
			elseif mk == a64_enc.AMOD_ASR then
				addr.near @a1, .am_ashr
			else
				addr.near @a1, .am_shl
			end
			invoke _def_tmp_bin
			.aam_ret:
		end
		ret
	end
.am_z8:      byte "((_ zero_extend 56) ((_ extract 7 0) ", 0
.am_z16:     byte "((_ zero_extend 48) ((_ extract 15 0) ", 0
.am_z32:     byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
.am_s8:      byte "((_ sign_extend 56) ((_ extract 7 0) ", 0
.am_s16:     byte "((_ sign_extend 48) ((_ extract 15 0) ", 0
.am_s32:     byte "((_ sign_extend 32) ((_ extract 31 0) ", 0
.am_shl:     byte "bvshl", 0
.am_lshr:    byte "bvlshr", 0
.am_ashr:    byte "bvashr", 0
.am_ror64_1: byte "((_ rotate_right ", 0
.am_ror64_2: byte ") ", 0
.am_ror32_1: byte "((_ zero_extend 32) ((_ rotate_right ", 0
.am_ror32_2: byte ") ((_ extract 31 0) ", 0
.am_ror32_3: byte ")))", 0

align 4
// _a64_mem_addr(arg0=IsaState*, arg1=A64Op*) -> ret0=eff_addr_id(0=err), ret1=is_stack_rel(0/1)
// Handles AMEM_OFF, AMEM_PRE (updates base before access), AMEM_POST (updates base after; returns pre-addr!), AMEM_REG!
// NOTE: For AMEM_POST, caller must commit writeback; here we return base_before as eff_addr and update base immediately
// because eff_addr_id is already a frozen SSA `t_<id>` capturing base_before! (100% sound in SSA!)
_a64_mem_addr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let is @ abi.s0, op @ abi.s1, base_id @ abi.s2, bnum @ abi.s3, mode @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_stk: u64, off_id: u64), align 16
			is = a0
			op = a1
			t0:32 = mem16[op + a64_enc.AO_KIND]
			if t0 ~= a64_enc.AOP_MEM then
				r0 = 0
				r1 = 0
				goto .ama_ret
			end
			mode:32 = mem16[op + a64_enc.AO_A]
			if mode >u a64_enc.AMEM_REG then
				// Fail closed on AMEM_POST_REG or unknown addressing modes
				r0 = 0
				r1 = 0
				goto .ama_ret
			end
			bnum = mem64[op + a64_enc.AO_B]
			t0 = 0
			if bnum == 31 then
				if mode ~= a64_enc.AMEM_REG then
					t0 = 1
				end
			end
			mem64[stack + frame.is_stk] = t0
			a0 = is
			a1 = bnum
			invoke _def_tmp_reg
			base_id = r0

			if mode == a64_enc.AMEM_REG then
				// [base, idx{, mod #amt}]
				a1:32 = mem8[op + a64_enc.AO_D]
				if a1 == 31 then
					a0 = is
					a1 = 0
					invoke _def_tmp_const
				else
					a0 = is
					invoke _def_tmp_reg
				end
				a1 = r0
				a2:32 = mem8[op + a64_enc.AO_F]
				a3 = mem64[op + a64_enc.AO_G]
				a4 = 64
				a0 = is
				invoke _a64_apply_mod
				if r0 == 0 then
					r1 = 0
					goto .ama_ret
				end
				a3 = r0
				a2 = base_id
				a0 = is
				addr.near @a1, .ama_add
				invoke _def_tmp_bin
				r1 = mem64[stack + frame.is_stk]
				goto .ama_ret
			end

			// Offset immediate
			a1 = mem64[op + a64_enc.AO_E]
			if a1 == 0 then
				r0 = base_id
				r1 = mem64[stack + frame.is_stk]
				goto .ama_ret
			end
			a0 = is
			invoke _x64_eval_imm
			if r1 == 0 then
				r0 = 0
				r1 = 0
				goto .ama_ret
			end
			a1 = r0
			a0 = is
			invoke _def_tmp_const
			a3 = r0
			a2 = base_id
			a0 = is
			addr.near @a1, .ama_add
			invoke _def_tmp_bin
			mem64[stack + frame.off_id] = r0

			if mode == a64_enc.AMEM_PRE then
				a2 = r0
				a0 = is
				a1 = bnum
				invoke _def_reg_from_tmp
				r0 = mem64[stack + frame.off_id]
			elseif mode == a64_enc.AMEM_POST then
				a2 = r0
				a0 = is
				a1 = bnum
				invoke _def_reg_from_tmp
				r0 = base_id
			else
				r0 = mem64[stack + frame.off_id]
			end
			r1 = mem64[stack + frame.is_stk]
			.ama_ret:
		end
		ret
	end
.ama_add: byte "bvadd", 0

align 4
// step_a64(arg0=IsaState*, arg1=Stmt*, arg2=A64Insn*) -> ret0=STEP_*
step_a64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let is @ abi.s0, mnem @ abi.s1, ops @ abi.s2, nops @ abi.s3, bw @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op0: u64, op1: u64, op2: u64, op3: u64, lhs: u64, rhs: u64, res: u64, tag: u64, is_stk: u64), align 16
			is = a0
			mem64[is + IsaState.cur_st] = a1
			t0 = 0
			mem64[is + IsaState.br_cond_id] = t0
			mem64[is + IsaState.err_msg] = t0

			mnem = mem64[a2 + a64_enc.AI_MNEM]
			nops = mem64[a2 + a64_enc.AI_NOPS]
			ops = a2
			ops += a64_enc.AI_OPS
			mem64[stack + frame.op0] = ops
			t0 = ops
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op1] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op2] = t0
			t0 += a64_enc.AO_SIZE
			mem64[stack + frame.op3] = t0
			bw = 64

			// Control-flow & NOP
			a0 = mnem
			addr.near @a1, .am_nop
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_NEXT
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_ret
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_RET
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_b
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_JMP
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_bl
			invoke sys.strcaseeq
			if r0 ~= 0 then
				r0 = STEP_CALL
				goto .sa_ret
			end

			// b.<cc>
			a0 = mnem
			addr.near @a1, .am_bdot
			invoke advise.str_has_prefix
			if r0 ~= 0 then
				a0 = mnem
				a0 += 2
				invoke a64_enc.parse_cond
				if r0 >=s 0 then
					a1 = r0
					a0 = is
					invoke _emit_a64_cond
					mem64[is + IsaState.br_cond_id] = r0
					r0 = STEP_JCC
					goto .sa_ret
				end
			end

			// cbz / cbnz
			a0 = mnem
			addr.near @a1, .am_cbz
			invoke sys.strcaseeq
			mem64[stack + frame.tag] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_cbnz
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				a0 = is
				addr.near @a1, .am_br
				invoke _def_bool_open
				mem64[is + IsaState.br_cond_id] = r0
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.tag]
				if t0 ~= 0 then
					addr.near @a1, .am_eq0
				else
					addr.near @a1, .am_ne0
				end
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.tag]
				if t0 ~= 0 then
					addr.near @a1, .am_z_cl1
				else
					addr.near @a1, .am_z_cl2
				end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				r0 = STEP_JCC
				goto .sa_ret
			end

			// tbz / tbnz (reg, #bit, target)
			a0 = mnem
			addr.near @a1, .am_tbz
			invoke sys.strcaseeq
			mem64[stack + frame.tag] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_tbnz
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				a0 = mem64[stack + frame.op1]
				a1 = mem64[a0 + a64_enc.AO_E]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.rhs] = r0
				a0 = is
				addr.near @a1, .am_br
				invoke _def_bool_open
				mem64[is + IsaState.br_cond_id] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .am_tb1
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke verify_expr.sb_put_u64
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke verify_expr.sb_put_u64
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .am_tb2
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				t0 = mem64[stack + frame.tag]
				if t0 ~= 0 then
					addr.near @a1, .am_tb_b0
				else
					addr.near @a1, .am_tb_b1
				end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				r0 = STEP_JCC
				goto .sa_ret
			end

			// mov (reg or imm)
			a0 = mnem
			addr.near @a1, .am_mov
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[stack + frame.op1]
				t0:32 = mem16[a1 + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_REG then
					a0 = is
					invoke _a64_read_reg
					if r0 == 0 then
						goto .sa_unsup
					end
				elseif t0 == a64_enc.AOP_IMM then
					a1 = mem64[a1 + a64_enc.AO_E]
					a0 = is
					invoke _x64_eval_imm
					if r1 == 0 then
						goto .sa_unsup
					end
					a1 = r0
					a0 = is
					invoke _def_tmp_const
				else
					goto .sa_unsup
				end
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// movz / movn / movk
			a0 = mnem
			addr.near @a1, .am_movz
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sa_movwide
			end
			a0 = mnem
			addr.near @a1, .am_movn
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sa_movwide
			end
			a0 = mnem
			addr.near @a1, .am_movk
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sa_movwide
			end
			goto .sa_after_movw

			.sa_movwide:
			mem64[stack + frame.tag] = a0
			a1 = mem64[stack + frame.op1]
			a1 = mem64[a1 + a64_enc.AO_E]
			a0 = is
			invoke _x64_eval_imm
			if r1 == 0 then
				goto .sa_unsup
			end
			mem64[stack + frame.lhs] = r0    // imm16
			t0 = 0
			if nops >=u 3 then
				a1 = mem64[stack + frame.op2]
				a1 = mem64[a1 + a64_enc.AO_B]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				t0 = r0                      // shift (0, 16, 32, 48)
			end
			mem64[stack + frame.rhs] = t0
			a0 = mem64[stack + frame.tag]
			if a0 == 3 then
				// movk: (dst & ~(0xffff << sh)) | (imm16 << sh)
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.res] = r0
				t1 = mem64[stack + frame.rhs]
				movi @a1, 0xffff
				match t1
					when 16 then
						a1 <<= 16
					when 32 then
						a1 <<= 32
					when 48 then
						a1 <<= 48
				end
				a1 = ~a1
				a0 = is
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.res]
				a0 = is
				addr.near @a1, .aop_and
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				t1 = mem64[stack + frame.rhs]
				a1 = mem64[stack + frame.lhs]
				a1 &= 0xffff
				match t1
					when 16 then
						a1 <<= 16
					when 32 then
						a1 <<= 32
					when 48 then
						a1 <<= 48
				end
				a0 = is
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.res]
				a0 = is
				addr.near @a1, .aop_or
				invoke _def_tmp_bin
			else
				t1 = mem64[stack + frame.rhs]
				a1 = mem64[stack + frame.lhs]
				a1 &= 0xffff
				match t1
					when 16 then
						a1 <<= 16
					when 32 then
						a1 <<= 32
					when 48 then
						a1 <<= 48
				end
				if a0 == 2 then
					a1 = ~a1
				end
				a0 = is
				invoke _def_tmp_const
			end
			a2 = r0
			a0 = is
			a1 = mem64[stack + frame.op0]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_movw:
			// adr (loads label address constant, or PC + numeric offset)
			a0 = mnem
			addr.near @a1, .am_adr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a1 = mem64[stack + frame.op1]
				a1 = mem64[a1 + a64_enc.AO_E]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				a0 = mem64[stack + frame.op1]
				a0 = mem64[a0 + a64_enc.AO_E]
				invoke _expr_has_sym
				if r0 == 0 then
					a0 = mem64[is + IsaState.cur_st]
					t0 = mem64[state + sapphire.ST_ORG]
					t1 = mem64[a0 + sapphire.SN_OFFSET]
					t0 += t1
					t1 = mem64[stack + frame.lhs]
					t1 += t0
					mem64[stack + frame.lhs] = t1
				end
				a1 = mem64[stack + frame.lhs]
				a0 = is
				invoke _def_tmp_const
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// 3-op ALU & 2-op aliases: add/adds/sub/subs/cmp/cmn/and/ands/tst/orr/orn/eor/eon/bic/bics/lsl/lsr/asr/mul/udiv/sdiv
			a0 = mnem
			addr.near @a1, .am_add
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_adds
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_sub
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_subs
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 4
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_cmp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 5
				goto .sa_cmp2
			end
			a0 = mnem
			addr.near @a1, .am_cmn
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 6
				goto .sa_cmp2
			end
			a0 = mnem
			addr.near @a1, .am_and
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 7
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_ands
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 8
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_tst
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 9
				goto .sa_cmp2
			end
			a0 = mnem
			addr.near @a1, .am_orr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 10
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_eor
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 11
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_bic
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 12
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_lsl
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 13
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_lsr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 14
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_asr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 15
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_mul
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 16
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_udiv
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 17
				goto .sa_alu3
			end
			a0 = mnem
			addr.near @a1, .am_sdiv
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 18
				goto .sa_alu3
			end
			goto .sa_after_alu

			.sa_cmp2:
			// 2-op comparison (op0, op1{, op2=mod}): no dst write
			mem64[stack + frame.tag] = a0
			a0 = is
			a1 = mem64[stack + frame.op0]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			mem64[stack + frame.lhs] = r0
			bw = r1
			a1 = mem64[stack + frame.op1]
			t0:32 = mem16[a1 + a64_enc.AO_KIND]
			if t0 == a64_enc.AOP_REG then
				a0 = is
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
			elseif t0 == a64_enc.AOP_IMM then
				a1 = mem64[a1 + a64_enc.AO_E]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				a1 = r0
				a0 = is
				invoke _def_tmp_const
			else
				goto .sa_unsup
			end
			if nops >=u 3 then
				a1 = r0
				a0 = mem64[stack + frame.op2]
				a2:32 = mem16[a0 + a64_enc.AO_A]
				a3 = mem64[a0 + a64_enc.AO_B]
				a4 = bw
				a0 = is
				invoke _a64_apply_mod
				if r0 == 0 then
					goto .sa_unsup
				end
			end
			mem64[stack + frame.rhs] = r0
			t0 = mem64[stack + frame.tag]
			if t0 == 5 then
				a0 = is
				addr.near @a1, .aop_sub
				a2 = mem64[stack + frame.lhs]
				a3 = mem64[stack + frame.rhs]
				invoke _def_tmp_bin
				a3 = r0
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a4 = bw
				a5 = 1
				invoke _emit_flags_sub
			elseif t0 == 6 then
				a0 = is
				addr.near @a1, .aop_add
				a2 = mem64[stack + frame.lhs]
				a3 = mem64[stack + frame.rhs]
				invoke _def_tmp_bin
				a3 = r0
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a4 = bw
				invoke _emit_flags_add
			else
				a0 = is
				addr.near @a1, .aop_and
				a2 = mem64[stack + frame.lhs]
				a3 = mem64[stack + frame.rhs]
				invoke _def_tmp_bin
				a1 = r0
				a0 = is
				a2 = bw
				invoke _emit_flags_logic
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_alu3:
			mem64[stack + frame.tag] = a0
			a0 = is
			a1 = mem64[stack + frame.op1]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			mem64[stack + frame.lhs] = r0
			bw = r1
			a1 = mem64[stack + frame.op2]
			t0:32 = mem16[a1 + a64_enc.AO_KIND]
			if t0 == a64_enc.AOP_REG then
				a0 = is
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
			elseif t0 == a64_enc.AOP_IMM then
				a1 = mem64[a1 + a64_enc.AO_E]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				a1 = r0
				a0 = is
				invoke _def_tmp_const
			else
				goto .sa_unsup
			end
			if nops >=u 4 then
				a1 = r0
				a0 = mem64[stack + frame.op3]
				a2:32 = mem16[a0 + a64_enc.AO_A]
				a3 = mem64[a0 + a64_enc.AO_B]
				a4 = bw
				a0 = is
				invoke _a64_apply_mod
				if r0 == 0 then
					goto .sa_unsup
				end
			end
			mem64[stack + frame.rhs] = r0
			t0 = mem64[stack + frame.tag]
			// Mask shift counts for lsl/lsr/asr (13..15)
			if t0 >=u 13 then
				if t0 <=u 15 then
					a0 = is
					if bw == 64 then
						a1 = 63
					else
						a1 = 31
					end
					invoke _def_tmp_const
					a3 = r0
					a2 = mem64[stack + frame.rhs]
					a0 = is
					addr.near @a1, .aop_and
					invoke _def_tmp_bin
					mem64[stack + frame.rhs] = r0
					t0 = mem64[stack + frame.tag]
					if t0 == 15 then
						if bw == 32 then
							a0 = is
							addr.near @a1, .am_s32_o
							a2 = mem64[stack + frame.lhs]
							invoke _def_tmp_un
							mem64[stack + frame.lhs] = r0
						end
					end
				end
			end
			// bic: invert rhs
			t0 = mem64[stack + frame.tag]
			if t0 == 12 then
				a0 = is
				addr.near @a1, .aop_not
				a2 = mem64[stack + frame.rhs]
				invoke _def_tmp_un
				mem64[stack + frame.rhs] = r0
			end
			// udiv / sdiv (AArch64 semantics: x / 0 == 0! Never traps; sdiv INT_MIN/-1 == INT_MIN!)
			// For 32-bit sdiv, sign-extend both operands from 32 bits before bvsdiv!
			t0 = mem64[stack + frame.tag]
			if t0 == 18 then
				if bw == 32 then
					a0 = is
					addr.near @a1, .am_s32_o
					a2 = mem64[stack + frame.lhs]
					invoke _def_tmp_un
					mem64[stack + frame.lhs] = r0
					a0 = is
					addr.near @a1, .am_s32_o
					a2 = mem64[stack + frame.rhs]
					invoke _def_tmp_un
					mem64[stack + frame.rhs] = r0
				end
			end
			t0 = mem64[stack + frame.tag]
			if t0 == 17 then
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_ud1
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_ud2
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_2cl
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				goto .sa_alu3_wr
			elseif t0 == 18 then
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_sd1
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_sd2
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				a1 = ' '
				invoke verify_expr.sb_putc
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.rhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .a64_2cl
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				goto .sa_alu3_wr
			end

			match t0
				when 1, 2 then
					addr.near @a1, .aop_add
				when 3, 4 then
					addr.near @a1, .aop_sub
				when 7, 8, 12 then
					addr.near @a1, .aop_and
				when 10 then
					addr.near @a1, .aop_or
				when 11 then
					addr.near @a1, .aop_xor
				when 13 then
					addr.near @a1, .aop_shl
				when 14 then
					addr.near @a1, .aop_lshr
				when 15 then
					addr.near @a1, .aop_ashr
				else
					addr.near @a1, .aop_mul
			end
			a0 = is
			a2 = mem64[stack + frame.lhs]
			a3 = mem64[stack + frame.rhs]
			invoke _def_tmp_bin
			mem64[stack + frame.res] = r0

			t0 = mem64[stack + frame.tag]
			if t0 == 2 then
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a3 = mem64[stack + frame.res]
				a4 = bw
				invoke _emit_flags_add
			elseif t0 == 4 then
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a3 = mem64[stack + frame.res]
				a4 = bw
				a5 = 1
				invoke _emit_flags_sub
			elseif t0 == 8 then
				a0 = is
				a1 = mem64[stack + frame.res]
				a2 = bw
				invoke _emit_flags_logic
			end

			.sa_alu3_wr:
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.res]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_alu:
			// madd / msub (dst, a, b, acc)
			a0 = mnem
			addr.near @a1, .am_madd
			invoke sys.strcaseeq
			mem64[stack + frame.tag] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_msub
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				a0 = is
				a1 = mem64[stack + frame.op2]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .aop_mul
				invoke _def_tmp_bin
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = mem64[stack + frame.op3]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				a2 = r0
				a3 = mem64[stack + frame.rhs]
				a0 = is
				t0 = mem64[stack + frame.tag]
				if t0 ~= 0 then
					addr.near @a1, .aop_add
				else
					addr.near @a1, .aop_sub
				end
				invoke _def_tmp_bin
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// neg / negs / mvn / uxtb / uxth / uxtw / sxtb / sxth / sxtw / rev / rev32
			a0 = mnem
			addr.near @a1, .am_neg
			invoke sys.strcaseeq
			mem64[stack + frame.tag] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_negs
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				bw = r1
				if nops >=u 3 then
					a1 = r0
					a0 = mem64[stack + frame.op2]
					a2:32 = mem16[a0 + a64_enc.AO_A]
					a3 = mem64[a0 + a64_enc.AO_B]
					a4 = bw
					a0 = is
					invoke _a64_apply_mod
					if r0 == 0 then
						goto .sa_unsup
					end
				end
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = 0
				invoke _def_tmp_const
				mem64[stack + frame.lhs] = r0
				a2 = r0
				a3 = mem64[stack + frame.rhs]
				a0 = is
				addr.near @a1, .aop_sub
				invoke _def_tmp_bin
				mem64[stack + frame.res] = r0
				t0 = mem64[stack + frame.tag]
				if t0 == 0 then
					a0 = is
					a1 = mem64[stack + frame.lhs]
					a2 = mem64[stack + frame.rhs]
					a3 = mem64[stack + frame.res]
					a4 = bw
					a5 = 1
					invoke _emit_flags_sub
				end
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_mvn
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				bw = r1
				if nops >=u 3 then
					a1 = r0
					a0 = mem64[stack + frame.op2]
					a2:32 = mem16[a0 + a64_enc.AO_A]
					a3 = mem64[a0 + a64_enc.AO_B]
					a4 = bw
					a0 = is
					invoke _a64_apply_mod
					if r0 == 0 then
						goto .sa_unsup
					end
				end
				a2 = r0
				a0 = is
				addr.near @a1, .aop_not
				invoke _def_tmp_un
				a2 = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_sxtb
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_s8_o
				goto .sa_ext1
			end
			a0 = mnem
			addr.near @a1, .am_sxth
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_s16_o
				goto .sa_ext1
			end
			a0 = mnem
			addr.near @a1, .am_sxtw
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_s32_o
				goto .sa_ext1
			end
			a0 = mnem
			addr.near @a1, .am_uxtb
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_z8_o
				goto .sa_ext1
			end
			a0 = mnem
			addr.near @a1, .am_uxth
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_z16_o
				goto .sa_ext1
			end
			a0 = mnem
			addr.near @a1, .am_uxtw
			invoke sys.strcaseeq
			if r0 ~= 0 then
				addr.near @a1, .am_z32_o
				goto .sa_ext1
			end
			goto .sa_after_ext1

			.sa_ext1:
			mem64[stack + frame.tag] = a1
			a0 = is
			a1 = mem64[stack + frame.op1]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			a2 = r0
			a1 = mem64[stack + frame.tag]
			a0 = is
			invoke _def_tmp_un
			a2 = r0
			a0 = is
			a1 = mem64[stack + frame.op0]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_ext1:
			// csel / csinc / csinv / csneg / cset / csetm
			a0 = mnem
			addr.near @a1, .am_csel
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 1
				goto .sa_csel
			end
			a0 = mnem
			addr.near @a1, .am_csinc
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 2
				goto .sa_csel
			end
			a0 = mnem
			addr.near @a1, .am_csinv
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 3
				goto .sa_csel
			end
			a0 = mnem
			addr.near @a1, .am_csneg
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 4
				goto .sa_csel
			end
			a0 = mnem
			addr.near @a1, .am_cset
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 5
				goto .sa_cset
			end
			a0 = mnem
			addr.near @a1, .am_csetm
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = 6
				goto .sa_cset
			end
			goto .sa_after_csel

			.sa_cset:
			mem64[stack + frame.tag] = a0
			a1 = mem64[stack + frame.op1]
			a1:32 = mem16[a1 + a64_enc.AO_A]
			a0 = is
			invoke _emit_a64_cond
			mem64[stack + frame.lhs] = r0
			a0 = is
			invoke _def_tmp_open
			mem64[stack + frame.res] = r0
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .am_ite
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.lhs]
			invoke verify_expr.sb_put_u64
			a0 = mem64[is + IsaState.sb_defs]
			t0 = mem64[stack + frame.tag]
			if t0 == 5 then
				addr.near @a1, .am_cset10
			else
				addr.near @a1, .am_csetm10
			end
			invoke verify_expr.sb_puts
			a0 = is
			invoke _def_close
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.res]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_csel:
			mem64[stack + frame.tag] = a0
			a0 = is
			a1 = mem64[stack + frame.op1]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			mem64[stack + frame.lhs] = r0
			a0 = is
			a1 = mem64[stack + frame.op2]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			t0 = mem64[stack + frame.tag]
			if t0 == 2 then
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = 1
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.rhs]
				a0 = is
				addr.near @a1, .aop_add
				invoke _def_tmp_bin
			elseif t0 == 3 then
				a2 = r0
				a0 = is
				addr.near @a1, .aop_not
				invoke _def_tmp_un
			elseif t0 == 4 then
				a2 = r0
				a0 = is
				addr.near @a1, .aop_neg
				invoke _def_tmp_un
			end
			mem64[stack + frame.rhs] = r0
			a1 = mem64[stack + frame.op3]
			a1:32 = mem16[a1 + a64_enc.AO_A]
			a0 = is
			invoke _emit_a64_cond
			mem64[stack + frame.tag] = r0
			a0 = is
			invoke _def_tmp_open
			mem64[stack + frame.res] = r0
			a0 = mem64[is + IsaState.sb_defs]
			addr.near @a1, .am_ite
			invoke verify_expr.sb_puts
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.tag]
			invoke verify_expr.sb_put_u64
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.lhs]
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ' '
			invoke verify_expr.sb_putc
			a0 = mem64[is + IsaState.sb_defs]
			a1 = mem64[stack + frame.rhs]
			invoke _put_tmp
			a0 = mem64[is + IsaState.sb_defs]
			a1 = ')'
			invoke verify_expr.sb_putc
			a0 = is
			invoke _def_close
			a0 = is
			a1 = mem64[stack + frame.op0]
			a2 = mem64[stack + frame.res]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_csel:
			// Loads: ldr / ldur / ldrb / ldrh / ldrsb / ldrsh / ldrsw
			a0 = mnem
			addr.near @a1, .am_ldr
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_ldur
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 == a64_enc.RCLS_W then
					a2 = 4
				else
					a2 = 8
				end
				a3 = 0
				goto .sa_load1
			end
			a0 = mnem
			addr.near @a1, .am_ldrb
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 1
				a3 = 0
				goto .sa_load1
			end
			a0 = mnem
			addr.near @a1, .am_ldrh
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 2
				a3 = 0
				goto .sa_load1
			end
			a0 = mnem
			addr.near @a1, .am_ldrsb
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 1
				a3 = 1
				goto .sa_load1
			end
			a0 = mnem
			addr.near @a1, .am_ldrsh
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 2
				a3 = 1
				goto .sa_load1
			end
			a0 = mnem
			addr.near @a1, .am_ldrsw
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 4
				a3 = 1
				goto .sa_load1
			end
			goto .sa_after_ld1

			.sa_load1:
			mem64[stack + frame.tag] = a2     // width
			mem64[stack + frame.rhs] = a3     // sext
			a0 = is
			a1 = mem64[stack + frame.op1]
			invoke _a64_mem_addr
			if r0 == 0 then
				goto .sa_unsup
			end
			a4 = r1
			a1 = r0
			a0 = is
			a2 = mem64[stack + frame.tag]
			a3 = mem64[stack + frame.rhs]
			invoke _emit_mem_load
			a2 = r0
			a0 = is
			a1 = mem64[stack + frame.op0]
			invoke _a64_write_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_ld1:
			// Stores: str / stur / strb / strh
			a0 = mnem
			addr.near @a1, .am_str
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_stur
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 == a64_enc.RCLS_W then
					a2 = 4
				else
					a2 = 8
				end
				goto .sa_store1
			end
			a0 = mnem
			addr.near @a1, .am_strb
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 1
				goto .sa_store1
			end
			a0 = mnem
			addr.near @a1, .am_strh
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a2 = 2
				goto .sa_store1
			end
			goto .sa_after_st1

			.sa_store1:
			mem64[stack + frame.tag] = a2
			a0 = is
			a1 = mem64[stack + frame.op0]
			invoke _a64_read_reg
			if r0 == 0 then
				goto .sa_unsup
			end
			mem64[stack + frame.lhs] = r0
			a0 = is
			a1 = mem64[stack + frame.op1]
			invoke _a64_mem_addr
			if r0 == 0 then
				goto .sa_unsup
			end
			a4 = r1
			a1 = r0
			a0 = is
			a2 = mem64[stack + frame.lhs]
			a3 = mem64[stack + frame.tag]
			invoke _emit_mem_store
			r0 = STEP_NEXT
			goto .sa_ret

			.sa_after_st1:
			// Paired load/store: ldp / stp
			a0 = mnem
			addr.near @a1, .am_ldp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 == a64_enc.RCLS_W then
					t1 = 4
				else
					t1 = 8
				end
				mem64[stack + frame.tag] = t1
				a0 = is
				a1 = mem64[stack + frame.op2]
				invoke _a64_mem_addr
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				mem64[stack + frame.is_stk] = r1
				// First load
				a4 = r1
				a1 = r0
				a0 = is
				a2 = mem64[stack + frame.tag]
				a3 = 0
				invoke _emit_mem_load
				mem64[stack + frame.res] = r0
				// Second load at addr + width
				a0 = is
				a1 = mem64[stack + frame.tag]
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .aop_add
				invoke _def_tmp_bin
				a1 = r0
				a0 = is
				a2 = mem64[stack + frame.tag]
				a3 = 0
				a4 = mem64[stack + frame.is_stk]
				invoke _emit_mem_load
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op1]
				a2 = mem64[stack + frame.rhs]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end
			a0 = mnem
			addr.near @a1, .am_stp
			invoke sys.strcaseeq
			if r0 ~= 0 then
				a0 = mem64[stack + frame.op0]
				t0:32 = mem16[a0 + a64_enc.AO_A]
				if t0 == a64_enc.RCLS_W then
					t1 = 4
				else
					t1 = 8
				end
				mem64[stack + frame.tag] = t1
				a0 = is
				a1 = mem64[stack + frame.op0]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.res] = r0
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.rhs] = r0
				a0 = is
				a1 = mem64[stack + frame.op2]
				invoke _a64_mem_addr
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				mem64[stack + frame.is_stk] = r1
				a4 = r1
				a1 = r0
				a0 = is
				a2 = mem64[stack + frame.res]
				a3 = mem64[stack + frame.tag]
				invoke _emit_mem_store
				a0 = is
				a1 = mem64[stack + frame.tag]
				invoke _def_tmp_const
				a3 = r0
				a2 = mem64[stack + frame.lhs]
				a0 = is
				addr.near @a1, .aop_add
				invoke _def_tmp_bin
				a1 = r0
				a0 = is
				a2 = mem64[stack + frame.rhs]
				a3 = mem64[stack + frame.tag]
				a4 = mem64[stack + frame.is_stk]
				invoke _emit_mem_store
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// rev / rev32 (byte swap; 64-bit rev32 reverses each 32-bit half independently!)
			a0 = mnem
			addr.near @a1, .am_rev
			invoke sys.strcaseeq
			mem64[stack + frame.tag] = r0
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_rev32
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				a0 = mem64[is + IsaState.sb_defs]
				addr.near @a1, .absw_0
				invoke verify_expr.sb_puts
				a0 = mem64[is + IsaState.sb_defs]
				a1 = mem64[stack + frame.lhs]
				invoke _put_tmp
				a0 = mem64[is + IsaState.sb_defs]
				if bw == 64 then
					t0 = mem64[stack + frame.tag]
					if t0 ~= 0 then
						addr.near @a1, .absw_64
					else
						addr.near @a1, .absw_r32_64
					end
				else
					addr.near @a1, .absw_32
				end
				invoke verify_expr.sb_puts
				a0 = is
				invoke _def_close
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// ror / rorv (rotate right, 32-bit & 64-bit, imm and reg)
			a0 = mnem
			addr.near @a1, .am_ror
			invoke sys.strcaseeq
			if r0 == 0 then
				a0 = mnem
				addr.near @a1, .am_rorv
				invoke sys.strcaseeq
			end
			if r0 ~= 0 then
				if nops ~= 3 then
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				if bw ~= 32 then
					if bw ~= 64 then
						goto .sa_unsup
					end
				end
				a0 = mem64[stack + frame.op2]
				t0:32 = mem16[a0 + a64_enc.AO_KIND]
				if t0 == a64_enc.AOP_IMM then
					a1 = mem64[a0 + a64_enc.AO_E]
					a0 = is
					invoke _x64_eval_imm
					if r1 == 0 then
						goto .sa_unsup
					end
					a1 = r0
					if bw == 64 then
						a1 &= 63
					else
						a1 &= 31
					end
					a0 = is
					invoke _def_tmp_const
					mem64[stack + frame.rhs] = r0
				elseif t0 == a64_enc.AOP_REG then
					a0 = is
					a1 = mem64[stack + frame.op2]
					invoke _a64_read_reg
					if r0 == 0 then
						goto .sa_unsup
					end
					mem64[stack + frame.rhs] = r0
					a0 = is
					if bw == 64 then
						a1 = 63
					else
						a1 = 31
					end
					invoke _def_tmp_const
					a3 = r0
					a2 = mem64[stack + frame.rhs]
					a0 = is
					addr.near @a1, .aop_and
					invoke _def_tmp_bin
					mem64[stack + frame.rhs] = r0
				else
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = mem64[stack + frame.rhs]
				a3 = bw
				a4 = 0
				invoke _emit_rot_tmp
				mem64[stack + frame.res] = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// extr (extract bit-field: (Rn:Rm) >> lsb, low width bits)
			a0 = mnem
			addr.near @a1, .am_extr
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops ~= 4 then
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				a1 = mem64[stack + frame.op2]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.rhs] = r0
				if r1 ~= bw then
					goto .sa_unsup
				end
				a0 = mem64[stack + frame.op3]
				a1 = mem64[a0 + a64_enc.AO_E]
				a0 = is
				invoke _x64_eval_imm
				if r1 == 0 then
					goto .sa_unsup
				end
				if r0 >=u bw then
					goto .sa_unsup
				end
				mem64[stack + frame.tag] = r0
				if r0 == 0 then
					a2 = mem64[stack + frame.rhs]
					mem64[stack + frame.res] = a2
				else
					a0 = is
					invoke _def_tmp_open
					mem64[stack + frame.res] = r0
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64x_let
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64x_mid
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.rhs]
					invoke _put_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64x_body
					invoke verify_expr.sb_puts
					if bw == 64 then
						a0 = mem64[is + IsaState.sb_defs]
						addr.near @a1, .a64x_bv64
						invoke verify_expr.sb_puts
					else
						a0 = mem64[is + IsaState.sb_defs]
						addr.near @a1, .a64x_bv32
						invoke verify_expr.sb_puts
					end
					// _b >> lsb
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.tag]
					invoke verify_expr.sb_put_hex64
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64x_sha
					invoke verify_expr.sb_puts
					// _a << (width - lsb)
					a1 = bw
					t0 = mem64[stack + frame.tag]
					a1 -= t0
					a0 = mem64[is + IsaState.sb_defs]
					invoke verify_expr.sb_put_hex64
					a0 = mem64[is + IsaState.sb_defs]
					if bw == 64 then
						addr.near @a1, .a64x_end
					else
						addr.near @a1, .a64x_end32
					end
					invoke verify_expr.sb_puts
					a0 = is
					invoke _def_close
				end
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// clz (32-bit & 64-bit)
			a0 = mnem
			addr.near @a1, .am_clz
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops ~= 2 then
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				invoke _def_tmp_open
				mem64[stack + frame.res] = r0
				if bw == 32 then
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64z_32pre
					invoke verify_expr.sb_puts
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_clz64_tmp
					a0 = mem64[is + IsaState.sb_defs]
					addr.near @a1, .a64z_32post
					invoke verify_expr.sb_puts
				else
					a0 = mem64[is + IsaState.sb_defs]
					a1 = mem64[stack + frame.lhs]
					invoke _emit_clz64_tmp
				end
				a0 = is
				invoke _def_close
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			// rbit (bit-reverse, 32-bit & 64-bit)
			a0 = mnem
			addr.near @a1, .am_rbit
			invoke sys.strcaseeq
			if r0 ~= 0 then
				if nops ~= 2 then
					goto .sa_unsup
				end
				a0 = is
				a1 = mem64[stack + frame.op1]
				invoke _a64_read_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				mem64[stack + frame.lhs] = r0
				bw = r1
				a0 = is
				a1 = mem64[stack + frame.lhs]
				a2 = bw
				invoke _emit_rbit_tmp
				mem64[stack + frame.res] = r0
				a0 = is
				a1 = mem64[stack + frame.op0]
				a2 = mem64[stack + frame.res]
				invoke _a64_write_reg
				if r0 == 0 then
					goto .sa_unsup
				end
				r0 = STEP_NEXT
				goto .sa_ret
			end

			.sa_unsup:
			addr.near @t0, .m_a64_unsup
			mem64[is + IsaState.err_msg] = t0
			r0 = STEP_UNSUP
			.sa_ret:
			mem64[is + IsaState.step_kind] = r0
		end
		ret
	end
.am_nop:    byte "nop", 0
.am_ret:    byte "ret", 0
.am_b:      byte "b", 0
.am_bl:     byte "bl", 0
.am_bdot:   byte "b.", 0
.am_cbz:    byte "cbz", 0
.am_cbnz:   byte "cbnz", 0
.am_tbz:    byte "tbz", 0
.am_tbnz:   byte "tbnz", 0
.am_mov:    byte "mov", 0
.am_movz:   byte "movz", 0
.am_movn:   byte "movn", 0
.am_movk:   byte "movk", 0
.am_adr:    byte "adr", 0
.am_add:    byte "add", 0
.am_adds:   byte "adds", 0
.am_sub:    byte "sub", 0
.am_subs:   byte "subs", 0
.am_cmp:    byte "cmp", 0
.am_cmn:    byte "cmn", 0
.am_and:    byte "and", 0
.am_ands:   byte "ands", 0
.am_tst:    byte "tst", 0
.am_orr:    byte "orr", 0
.am_eor:    byte "eor", 0
.am_bic:    byte "bic", 0
.am_lsl:    byte "lsl", 0
.am_lsr:    byte "lsr", 0
.am_asr:    byte "asr", 0
.am_mul:    byte "mul", 0
.am_udiv:   byte "udiv", 0
.am_sdiv:   byte "sdiv", 0
.am_madd:   byte "madd", 0
.am_msub:   byte "msub", 0
.am_neg:    byte "neg", 0
.am_negs:   byte "negs", 0
.am_mvn:    byte "mvn", 0
.am_sxtb:   byte "sxtb", 0
.am_sxth:   byte "sxth", 0
.am_sxtw:   byte "sxtw", 0
.am_uxtb:   byte "uxtb", 0
.am_uxth:   byte "uxth", 0
.am_uxtw:   byte "uxtw", 0
.am_csel:   byte "csel", 0
.am_csinc:  byte "csinc", 0
.am_csinv:  byte "csinv", 0
.am_csneg:  byte "csneg", 0
.am_cset:   byte "cset", 0
.am_csetm:  byte "csetm", 0
.am_ldr:    byte "ldr", 0
.am_ldur:   byte "ldur", 0
.am_ldrb:   byte "ldrb", 0
.am_ldrh:   byte "ldrh", 0
.am_ldrsb:  byte "ldrsb", 0
.am_ldrsh:  byte "ldrsh", 0
.am_ldrsw:  byte "ldrsw", 0
.am_str:    byte "str", 0
.am_stur:   byte "stur", 0
.am_strb:   byte "strb", 0
.am_strh:   byte "strh", 0
.am_ldp:    byte "ldp", 0
.am_stp:    byte "stp", 0
.am_rev:    byte "rev", 0
.am_rev32:  byte "rev32", 0
.am_ror:    byte "ror", 0
.am_rorv:   byte "rorv", 0
.am_extr:   byte "extr", 0
.am_clz:    byte "clz", 0
.am_rbit:   byte "rbit", 0
.a64x_let:   byte "(let ((_a ", 0
.a64x_mid:   byte ") (_b ", 0
.a64x_body:  byte ")) ", 0
.a64x_bv64:  byte "(bvor (bvlshr _b ", 0
.a64x_bv32:  byte "(bvand (bvor (bvlshr _b ", 0
.a64x_sha:   byte ") (bvshl _a ", 0
.a64x_end:   byte ")))", 0
.a64x_end32: byte ")) #x00000000ffffffff))", 0
.a64z_32pre: byte "(bvsub ", 0
.a64z_32post: byte " #x0000000000000020)", 0
.am_br:     byte "br_", 0
.am_eq0:    byte "(= ", 0
.am_ne0:    byte "(not (= ", 0
.am_z_cl1:  byte " #x0000000000000000)", 0
.am_z_cl2:  byte " #x0000000000000000))", 0
.am_tb1:    byte "(= ((_ extract ", 0
.am_tb2:    byte ") ", 0
.am_tb_b0:  byte ") #b0)", 0
.am_tb_b1:  byte ") #b1)", 0
.aop_add:   byte "bvadd", 0
.aop_sub:   byte "bvsub", 0
.aop_mul:   byte "bvmul", 0
.aop_and:   byte "bvand", 0
.aop_or:    byte "bvor", 0
.aop_xor:   byte "bvxor", 0
.aop_shl:   byte "bvshl", 0
.aop_lshr:  byte "bvlshr", 0
.aop_ashr:  byte "bvashr", 0
.aop_not:   byte "(bvnot ", 0
.aop_neg:   byte "(bvneg ", 0
.am_z8_o:   byte "((_ zero_extend 56) ((_ extract 7 0) ", 0
.am_z16_o:  byte "((_ zero_extend 48) ((_ extract 15 0) ", 0
.am_z32_o:  byte "((_ zero_extend 32) ((_ extract 31 0) ", 0
.am_s8_o:   byte "((_ sign_extend 56) ((_ extract 7 0) ", 0
.am_s16_o:  byte "((_ sign_extend 48) ((_ extract 15 0) ", 0
.am_s32_o:  byte "((_ sign_extend 32) ((_ extract 31 0) ", 0
.a64_ud1:   byte "(ite (= ", 0
.a64_ud2:   byte " #x0000000000000000) #x0000000000000000 (bvudiv ", 0
.a64_sd1:   byte "(ite (= ", 0
.a64_sd2:   byte " #x0000000000000000) #x0000000000000000 (bvsdiv ", 0
.a64_2cl:   byte "))", 0
.am_ite:    byte "(ite br_", 0
.am_cset10: byte " #x0000000000000001 #x0000000000000000)", 0
.am_csetm10: byte " #xffffffffffffffff #x0000000000000000)", 0
.absw_0:    byte "(let ((_b ", 0
.absw_64:     byte ")) (concat ((_ extract 7 0) _b) ((_ extract 15 8) _b) ((_ extract 23 16) _b) ((_ extract 31 24) _b) ((_ extract 39 32) _b) ((_ extract 47 40) _b) ((_ extract 55 48) _b) ((_ extract 63 56) _b)))", 0
.absw_r32_64: byte ")) (concat ((_ extract 39 32) _b) ((_ extract 47 40) _b) ((_ extract 55 48) _b) ((_ extract 63 56) _b) ((_ extract 7 0) _b) ((_ extract 15 8) _b) ((_ extract 23 16) _b) ((_ extract 31 24) _b)))", 0
.absw_32:     byte ")) (concat #x00000000 ((_ extract 7 0) _b) ((_ extract 15 8) _b) ((_ extract 23 16) _b) ((_ extract 31 24) _b)))", 0
.m_a64_unsup: byte "unmodeled AArch64 instruction", 0

align 4
// step_insn(arg0=IsaState*, arg1=Stmt*) -> ret0=STEP_*
step_insn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0:32 = mem32[a1 + sapphire.SN_KIND]
			if t0 ~= sapphire.STMT_INSN then
				r0 = STEP_NEXT
				goto .si_ret
			end
			a2 = mem64[a1 + sapphire.SN_ARG1]
			if a2 == 0 then
				r0 = STEP_NEXT
				goto .si_ret
			end
			t0 = mem64[a0 + IsaState.arch]
			if t0 == sapphire.ARCH_AARCH64 then
				invoke step_a64
			else
				invoke step_x86
			end
			.si_ret:
		end
		ret
	end
align 4
