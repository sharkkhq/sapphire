// tools/hydro/emit_slots.asm — Tier-1 slot lookup, register load/store, width/type helpers, and slot analysis
// Resolve nominal wrappers only at the representation boundary.
contract repr_type
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
repr_type:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
		if a0 <u defs.TY_FIRST_USER then
			tail_invoke sema.type_ptr
		end
		frame save abi.lr, align 16
		.again:
			invoke sema.type_ptr
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_DISTINCT then
				a0 = mem32[r0 + defs.TypeDesc.elem]
				goto .again
			end
		end
		ret
	end

// ---- Leaf Table Lookup Helpers ----

contract emit_spill_e_t0
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_spill_e_t0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr.near @a1, codegen.s_rs_ind
		addr.near @a2, codegen.s_spill_e
		tail_invoke emit_e_transfer
	end

contract emit_reload_t0_e
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_reload_t0_e:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr.near @a1, codegen.s_t0_mov_rs
		addr.near @a2, codegen.s_reload_t0_e
		tail_invoke emit_e_transfer
	end

contract emit_reload_t1_e
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_reload_t1_e:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr.near @a1, codegen.s_t1_mov_rs
		addr.near @a2, codegen.s_reload_t1_e
		tail_invoke emit_e_transfer
	end

contract emit_reload_r0_e
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_reload_r0_e:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		addr.near @a1, codegen.s_r0_mov_rs
		addr.near @a2, codegen.s_reload_r0_e
		tail_invoke emit_e_transfer
	end

contract count_e_spill
	inputs state
	outputs none
	clobbers abi.t0, flags
	stack_net 0
end
align 4
count_e_spill:
	do
		let tmp @ abi.t0
		tmp = mem64[state + defs.State.cur_fn_e_spill_cnt]
		tmp += 1
		mem64[state + defs.State.cur_fn_e_spill_cnt] = tmp
		ret
	end

// Only used when every e0 lifetime is a return pair with a literal RHS.
PAIR_TEMP = 254
_pair_reload: byte "\t\t\tr0 := t1", 10, 0

contract emit_e_transfer
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_e_transfer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, tmp @ abi.t0
		let index @ abi.s0, store @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			index := a0
			store = 0
			addr.near @tmp, codegen.s_spill_e
			if tmp == a2 then
				store = 1
			end
			if index <u 8 then
				tmp = mem64[state + defs.State.cur_fn_e_reg_tbl]
				tmp = mem8[tmp + index]
				if tmp == PAIR_TEMP then
					addr.near @a0, _pair_reload
					if store ~= 0 then
						addr.near @a0, codegen.s_t1_mov_t0
					end
					invoke hsys.out_cstr
					goto .done
				elseif tmp ~= 255 then
					index := tmp
					a0 := a1
					invoke hsys.out_cstr
					a0 := index
					invoke hsys.out_u64
					if store ~= 0 then
						addr.near @a0, codegen.s_mov_t0_nl
						invoke hsys.out_cstr
					else
						invoke hsys.out_nl
					end
					goto .done
				end
			end
			a0 := a2
			invoke hsys.out_cstr
			a0 := index
			invoke hsys.out_u64
			if store ~= 0 then
				invoke count_e_spill
				addr.near @a0, codegen.s_spill_e_end
			else
				addr.near @a0, codegen.s_rbrack_nl
			end
			invoke hsys.out_cstr
		.done:
		end
		ret
	end

contract is_span
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
is_span:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
		if a0 <u defs.TY_FIRST_USER then
			r0 = 0
			ret
		end
		frame save abi.lr, align 16
			invoke repr_type
			kind = mem32[r0 + defs.TypeDesc.kind]
			kind -= defs.TY_SPAN
			r0 = 0
			if kind <=u 1 then
				r0 = 1
			end
		end
		ret
	end

// Count machine arguments without changing source arity or symbol slot IDs.
contract param_words
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
param_words:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, cur @ abi.s0, words @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cur = mem32[a0 + defs.AstNode.a]
			words = 0
			while cur ~= 0 do
				a0 := cur
				invoke parser.node_ptr
				cur = mem32[r0 + defs.AstNode.next]
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke is_span
				words += 1
				words += r0
			end
			r0 := words
		end
		ret
	end

contract alloc_lbl
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
alloc_lbl:
    do
        let res @ abi.ret0, cur @ abi.t0, nxt @ abi.t1
        cur = mem64[state + defs.State.next_lbl]
        nxt := cur
        nxt += 1
        mem64[state + defs.State.next_lbl] = nxt
        res := cur
        ret
    end

// ---- Tier-1 Slot Register Lookup & Load/Store Helpers ----

contract get_slot_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
get_slot_reg:
    do
        let slot @ abi.arg0, res @ abi.ret0, tbl @ abi.t0, cap @ abi.t1
        tbl = mem64[state + defs.State.slot_reg_tbl]
        if tbl == 0 then
            res = 0
            res -= 1
            ret
        end
        cap = mem64[state + defs.State.slot_cap]
        if slot >=u cap then
            res = 0
            res -= 1
            ret
        end
        slot <<= 5
        tbl += slot
        res = mem32[tbl + codegen.SlotInfo.reg]
        ret
    end

// slot_is_addr_taken(slot: arg0, state) -> ret0 = 1 if (SlotInfo[slot].flags & SLOT_FLG_ADDR) ~= 0, else 0
contract slot_is_addr_taken
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
slot_is_addr_taken:
    do
        let slot @ abi.arg0, res @ abi.ret0, tbl @ abi.t0, cap @ abi.t1
        tbl = mem64[state + defs.State.slot_reg_tbl]
        if tbl == 0 then
            res = 0
            ret
        end
        cap = mem64[state + defs.State.slot_cap]
        if slot >=u cap then
            res = 0
            ret
        end
        slot <<= 5
        tbl += slot
        res = mem32[tbl + codegen.SlotInfo.flags]
        res &= codegen.SLOT_FLG_ADDR
        if res ~= 0 then
            res = 1
        end
        ret
    end

// args_tail_has_call(cur_arg_id: arg0, state) -> ret0 = 1 if any subsequent arg in next chain has expr_has_call ~= 0
contract args_tail_has_call
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
args_tail_has_call:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_cur @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            invoke parser.node_ptr
            s_cur = mem32[r0 + defs.AstNode.next]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke emit_expr.expr_has_call
                if r0 ~= 0 then
                    r0 = 1
                    goto .done
                end
                a0 := s_cur
                invoke parser.node_ptr
                s_cur = mem32[r0 + defs.AstNode.next]
            end
            r0 = 0
        .done:
        end
        ret
    end

// color_reg_conflicts(cand_reg: arg0, lo: arg1, hi: arg2, tbl: arg3, n: arg4) -> ret0 = 1 if interval overlap
contract color_reg_conflicts
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
color_reg_conflicts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t1 := a4
        t1 <<= 5
        a4 := a3
        a4 += t1
        while a3 <u a4 do
            t0 = mem32[a3 + codegen.SlotInfo.reg]
            if t0 == a0 then
                t0 = mem32[a3 + codegen.SlotInfo.last_pos]
                if t0 >=u a1 then
                    t0 = mem32[a3 + codegen.SlotInfo.first_pos]
                    if a2 >=u t0 then
                        r0 = 1
                        goto .done
                    end
                end
            end
            a3 += 32
        end
        r0 = 0
    .done:
        ret
    end

// get_slot_info(slot: arg0, state) -> ret0 = reg (0..10=GP r_sN, 11..14=fp2..5, -1=stack), ret1 = size
contract get_slot_info
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
get_slot_info:
    do
        let slot @ abi.arg0, res @ abi.ret0, sz @ abi.ret1, tbl @ abi.t0, cap @ abi.t1
        tbl = mem64[state + defs.State.slot_reg_tbl]
        if tbl == 0 then
            res = 0
            res -= 1
            sz = 0
            ret
        end
        cap = mem64[state + defs.State.slot_cap]
        if slot >=u cap then
            res = 0
            res -= 1
            sz = 0
            ret
        end
        slot <<= 5
        tbl += slot
        res = mem32[tbl + codegen.SlotInfo.reg]
        sz = mem32[tbl + codegen.SlotInfo.size]
        ret
    end

// emit_slot_ld_op(slot: arg0, state): emits " = [s]mem{8,16,32,64}[stack + frame.l"
// Uses exact narrow width for address-taken locals (<8B) so pointer writes never leave dirty upper bits.
contract emit_slot_ld_op
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_slot_ld_op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, tbl @ abi.t0, cap @ abi.t1
        frame save abi.lr, align 16
            tbl = mem64[state + defs.State.slot_reg_tbl]
            cap = mem64[state + defs.State.slot_cap]
            if tbl == 0 then
                addr @a0, codegen.s_ld_arg_l
                goto .out
            end
            if a0 >=u cap then
                addr @a0, codegen.s_ld_arg_l
                goto .out
            end
            a0 <<= 5
            tbl += a0
            cap = mem32[tbl + codegen.SlotInfo.flags]
            a1 := cap
            a1 &= codegen.SLOT_FLG_ADDR
            if a1 == 0 then
                addr @a0, codegen.s_ld_arg_l
                goto .out
            end
            a0 = mem32[tbl + codegen.SlotInfo.size]
            if a0 >=u 8 then
                addr @a0, codegen.s_ld_arg_l
                goto .out
            end
            cap &= codegen.SLOT_FLG_SIGNED
            if a0 == 4 then
                if cap ~= 0 then
                    addr @a0, codegen.s_ld_arg_l_s32
                else
                    addr @a0, codegen.s_ld_arg_l_u32
                end
            elseif a0 == 2 then
                if cap ~= 0 then
                    addr @a0, codegen.s_ld_arg_l_s16
                else
                    addr @a0, codegen.s_ld_arg_l_u16
                end
            elseif a0 == 1 then
                if cap ~= 0 then
                    addr @a0, codegen.s_ld_arg_l_s8
                else
                    addr @a0, codegen.s_ld_arg_l_u8
                end
            else
                addr @a0, codegen.s_ld_arg_l
            end
        .out:
            invoke hsys.out_cstr
        end
        ret
    end

// emit_slot_st_op(slot: arg0, state): emits "\t\t\tmem{8,16,32,64}[stack + frame.l"
contract emit_slot_st_op
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_slot_st_op:
    do
        let a0 @ abi.arg0, tbl @ abi.t0, cap @ abi.t1
        frame save abi.lr, align 16
            tbl = mem64[state + defs.State.slot_reg_tbl]
            cap = mem64[state + defs.State.slot_cap]
            if tbl == 0 then
                addr @a0, codegen.s_st_l
                goto .out
            end
            if a0 >=u cap then
                addr @a0, codegen.s_st_l
                goto .out
            end
            a0 <<= 5
            tbl += a0
            cap = mem32[tbl + codegen.SlotInfo.flags]
            cap &= codegen.SLOT_FLG_ADDR
            if cap == 0 then
                addr @a0, codegen.s_st_l
                goto .out
            end
            a0 = mem32[tbl + codegen.SlotInfo.size]
            if a0 == 4 then
                addr @a0, codegen.s_st_l_32
            elseif a0 == 2 then
                addr @a0, codegen.s_st_l_16
            elseif a0 == 1 then
                addr @a0, codegen.s_st_l_8
            else
                addr @a0, codegen.s_st_l
            end
        .out:
            invoke hsys.out_cstr
        end
        ret
    end

// emit_fp_gp_xfer(fp_reg: arg0 [0..5], gp_str: arg1 ["@t0"|"@t1"|"@r0"|"@r1"|"@aN"], is_f32: arg2, gp_to_fp: arg3, state)
contract emit_fp_gp_xfer
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_fp_gp_xfer:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let s_f @ abi.s0, s_gp @ abi.s1, s_f32 @ abi.s2, s_g2f @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_f := a0
            s_gp := a1
            s_f32 := a2
            s_g2f := a3
            // AArch64: fmov s/d<f>, <gp>[:32]  OR  fmov <gp>[:32], s/d<f>
            addr.near @a0, codegen.s_if_a64_fmov
            invoke hsys.out_cstr
            if s_g2f ~= 0 then
                if s_f32 ~= 0 then
                    a0 = 's'
                else
                    a0 = 'd'
                end
                invoke hsys.out_ch
                a0 := s_f
                invoke hsys.out_u64
                addr.near @a0, codegen.s_comma_sp
                invoke hsys.out_cstr
                a0 := s_gp
                invoke hsys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_colon32
                    invoke hsys.out_cstr
                end
            else
                a0 := s_gp
                invoke hsys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_colon32
                    invoke hsys.out_cstr
                end
                addr.near @a0, codegen.s_comma_sp
                invoke hsys.out_cstr
                if s_f32 ~= 0 then
                    a0 = 's'
                else
                    a0 = 'd'
                end
                invoke hsys.out_ch
                a0 := s_f
                invoke hsys.out_u64
            end
            invoke hsys.out_nl
            // x86-64: movd/movq xmm<f>, <gp>[:32]  OR  movd/movq <gp>[:32], xmm<f>
            if s_f32 ~= 0 then
                addr.near @a0, codegen.s_elif_x86_movd
            else
                addr.near @a0, codegen.s_elif_x86_movq
            end
            invoke hsys.out_cstr
            if s_g2f ~= 0 then
                addr.near @a0, codegen.s_xmm_pfx
                invoke hsys.out_cstr
                a0 := s_f
                invoke hsys.out_u64
                addr.near @a0, codegen.s_comma_sp
                invoke hsys.out_cstr
                a0 := s_gp
                invoke hsys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_colon32
                    invoke hsys.out_cstr
                end
            else
                a0 := s_gp
                invoke hsys.out_cstr
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_colon32
                    invoke hsys.out_cstr
                end
                addr.near @a0, codegen.s_comma_sp
                invoke hsys.out_cstr
                addr.near @a0, codegen.s_xmm_pfx
                invoke hsys.out_cstr
                a0 := s_f
                invoke hsys.out_u64
            end
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        end
        ret
    end

// emit_fp_mov(dst: arg0, src: arg1, is_f32: arg2, state) — 0 bytes when dst == src
contract emit_fp_mov
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_fp_mov:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_d @ abi.s0, s_s @ abi.s1, s_f32 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            if a0 == a1 then
                goto .done
            end
            s_d := a0
            s_s := a1
            s_f32 := a2
            addr.near @a0, codegen.s_if_a64_fmov
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_d
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_s
            invoke hsys.out_u64
            invoke hsys.out_nl
            if s_f32 ~= 0 then
                addr.near @a0, codegen.s_elif_x86_movss
            else
                addr.near @a0, codegen.s_elif_x86_movsd
            end
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            a0 := s_d
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            a0 := s_s
            invoke hsys.out_u64
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// emit_fp_alu(op: arg0 [OP_ADD..OP_DIV], dst: arg1, rhs: arg2, is_f32: arg3, state)
contract emit_fp_alu
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_fp_alu:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let s_op @ abi.s0, s_d @ abi.s1, s_r @ abi.s2, s_f32 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_op := a0
            s_d := a1
            s_r := a2
            s_f32 := a3
            match s_op
            when defs.OP_ADD then
                addr.near @a0, codegen.s_if_a64_fadd
            when defs.OP_SUB then
                addr.near @a0, codegen.s_if_a64_fsub
            when defs.OP_MUL then
                addr.near @a0, codegen.s_if_a64_fmul
            else
                addr.near @a0, codegen.s_if_a64_fdiv
            end
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_d
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_d
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_r
            invoke hsys.out_u64
            invoke hsys.out_nl

            if s_f32 ~= 0 then
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, codegen.s_elif_x86_addss
                when defs.OP_SUB then
                    addr.near @a0, codegen.s_elif_x86_subss
                when defs.OP_MUL then
                    addr.near @a0, codegen.s_elif_x86_mulss
                else
                    addr.near @a0, codegen.s_elif_x86_divss
                end
            else
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, codegen.s_elif_x86_addsd
                when defs.OP_SUB then
                    addr.near @a0, codegen.s_elif_x86_subsd
                when defs.OP_MUL then
                    addr.near @a0, codegen.s_elif_x86_mulsd
                else
                    addr.near @a0, codegen.s_elif_x86_divsd
                end
            end
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            a0 := s_d
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            a0 := s_r
            invoke hsys.out_u64
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        end
        ret
    end

// emit_fp_mem(freg: arg0, is_store: arg1, is_f32: arg2, base_reg: arg3 [0..GP_SLOT_LIMIT-1=r_sN, REG_SEL_T0=t0, REG_SEL_T1=t1], idx_reg: arg4 [-1=plain [base], 0..17=indexed], state)
contract emit_fp_mem
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_fp_mem:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let s_f @ abi.s0, s_st @ abi.s1, s_f32 @ abi.s2, s_base @ abi.s3, s_idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_f := a0
            s_st := a1
            s_f32 := a2
            s_base := a3
            s_idx := a4
            // AArch64: ldr/str s/d<f>, [@<base>[, @<idx>, lsl #2|#3]]
            if s_st ~= 0 then
                addr.near @a0, codegen.s_if_a64_str
            else
                addr.near @a0, codegen.s_if_a64_ldr
            end
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 := s_f
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_lbr_at
            invoke hsys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            if s_idx >=s 0 then
                addr.near @a0, codegen.s_comma_at
                invoke hsys.out_cstr
                a0 := s_idx
                invoke emit_reg_name
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_lsl2_rbr
                else
                    addr.near @a0, codegen.s_lsl3_rbr
                end
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_rbrack_nl
                invoke hsys.out_cstr
            end

            // x86-64: movss/movsd xmm<f>, [@<base>[ + @<idx> * 4|8]] (or store)
            if s_f32 ~= 0 then
                addr.near @a0, codegen.s_elif_x86_movss
            else
                addr.near @a0, codegen.s_elif_x86_movsd
            end
            invoke hsys.out_cstr
            if s_st == 0 then
                addr.near @a0, codegen.s_xmm_pfx
                invoke hsys.out_cstr
                a0 := s_f
                invoke hsys.out_u64
                addr.near @a0, codegen.s_comma_lbr_at
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_lbr_at
                invoke hsys.out_cstr
            end
            a0 := s_base
            invoke emit_reg_name
            if s_idx >=s 0 then
                addr.near @a0, codegen.s_plus_at
                invoke hsys.out_cstr
                a0 := s_idx
                invoke emit_reg_name
                if s_f32 ~= 0 then
                    addr.near @a0, codegen.s_mul4_rbr
                else
                    addr.near @a0, codegen.s_mul8_rbr
                end
                invoke hsys.out_cstr
            else
                a0 = ']'
                invoke hsys.out_ch
            end
            if s_st ~= 0 then
                addr.near @a0, codegen.s_comma_sp
                invoke hsys.out_cstr
                addr.near @a0, codegen.s_xmm_pfx
                invoke hsys.out_cstr
                a0 := s_f
                invoke hsys.out_u64
            end
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        end
        ret
    end


include once "emit_vec.asm"

contract load_slot_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
load_slot_t0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_reg @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot := a0
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_t0_mov_rs
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
                invoke hsys.out_nl
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, codegen.s_at_t0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 0
                invoke emit_fp_gp_xfer
            else
                addr @a0, codegen.s_ind_t0
                invoke hsys.out_cstr
                a0 := s_slot
                invoke emit_slot_ld_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_rbrack_nl
                invoke hsys.out_cstr
            end
        end
        ret
    end

contract load_slot_t1
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
load_slot_t1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_reg @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot := a0
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_t1_mov_rs
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
                invoke hsys.out_nl
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, codegen.s_at_t1
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 0
                invoke emit_fp_gp_xfer
            else
                addr @a0, codegen.s_ind_t1
                invoke hsys.out_cstr
                a0 := s_slot
                invoke emit_slot_ld_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_rbrack_nl
                invoke hsys.out_cstr
            end
        end
        ret
    end

contract store_slot_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
store_slot_t0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_reg @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot := a0
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_rs_ind
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
                addr.near @a0, codegen.s_mov_t0_nl
                invoke hsys.out_cstr
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, codegen.s_at_t0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                a0 := s_slot
                invoke emit_slot_st_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_spill_e_end
                invoke hsys.out_cstr
            end
        end
        ret
    end

contract store_slot_r0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
store_slot_r0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_reg @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot := a0
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_rs_ind
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
                addr.near @a0, codegen.s_mov_r0_nl
                invoke hsys.out_cstr
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, codegen.s_at_r0
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                a0 := s_slot
                invoke emit_slot_st_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_eq_r0_nl
                invoke hsys.out_cstr
            end
        end
        ret
    end

contract store_slot_r1
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
store_slot_r1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_reg @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot := a0
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_rs_ind
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
                addr.near @a0, codegen.s_mov_r1_nl
                invoke hsys.out_cstr
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                addr.near @a1, codegen.s_at_r1
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                a0 := s_slot
                invoke emit_slot_st_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_eq_r1_nl
                invoke hsys.out_cstr
            end
        end
        ret
    end

contract store_slot_arg
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
store_slot_arg:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_slot @ abi.s0, s_arg @ abi.s1, s_reg @ abi.s2, s_sz @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_slot := a0
            s_arg := a1
            invoke get_slot_info
            s_reg := r0
            s_sz := r1
            if s_reg <u codegen.GP_SLOT_LIMIT then
                // Zero-copy parameter coalescing: skip `r_s(s_arg+GP_VOL_BASE) := a<s_arg>`
                a0 := s_arg
                a0 += codegen.GP_VOL_BASE
                if s_reg ~= a0 then
                    addr.near @a0, codegen.s_rs_ind
                    invoke hsys.out_cstr
                    a0 := s_reg
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_mov_a_pfx
                    invoke hsys.out_cstr
                    a0 := s_arg
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                end
            elseif s_reg <u codegen.SLOT_STACK_LIM then
                a0 := s_reg
                a0 -= 9
                match s_arg
                when 0 then
                    addr.near @a1, codegen.s_at_a0
                when 1 then
                    addr.near @a1, codegen.s_at_a1
                when 2 then
                    addr.near @a1, codegen.s_at_a2
                when 3 then
                    addr.near @a1, codegen.s_at_a3
                when 4 then
                    addr.near @a1, codegen.s_at_a4
                else
                    addr.near @a1, codegen.s_at_a5
                end
                if s_sz == 4 then
                    a2 = 1
                else
                    a2 = 0
                end
                a3 = 1
                invoke emit_fp_gp_xfer
            else
                a0 := s_slot
                invoke emit_slot_st_op
                a0 := s_slot
                invoke hsys.out_u64
                addr.near @a0, codegen.s_eq_a
                invoke hsys.out_cstr
                a0 := s_arg
                invoke hsys.out_u64
                invoke hsys.out_nl
            end
        end
        ret
    end


include once "emit_inline.asm"

// ---- Direct Promoted-Register (r_s0..r_s4) Emission Helpers ----

// get_ident_reg(node_id: arg0, state) -> ret0 = 0..4 (r_sN) if node is a promoted scalar local/param, else 5
contract get_ident_reg
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
get_ident_reg:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0
		let s_sym @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = codegen.REG_SEL_T0
				goto .done
			end
			invoke parser.node_ptr
			kind = mem32[r0 + defs.AstNode.kind]
			if kind ~= defs.NK_IDENT then
				r0 = codegen.REG_SEL_T0
				goto .done
			end
			a0 = mem32[r0 + defs.AstNode.d]
			if a0 == 0 then
				r0 = codegen.REG_SEL_T0
				goto .done
			end
			s_sym := a0
			invoke emit_inline.lookup_inline_param
			if r0 ~= 0 then
				if r0 == 2 then
					r0 := r1
				else
					r0 = codegen.REG_SEL_T0
				end
				goto .done
			end
			a0 := s_sym
			invoke sema.sym_ptr
			s_sym := r0
			kind = mem32[s_sym + defs.Sym.kind]
			if kind ~= defs.SYMK_LOCAL then
				if kind ~= defs.SYMK_PARAM then
					r0 = codegen.REG_SEL_T0
					goto .done
				end
			end
			a0 = mem32[s_sym + defs.Sym.slot]
			invoke get_slot_reg
			if r0 >=u codegen.GP_SLOT_LIMIT then
				r0 = codegen.REG_SEL_T0
			end
		.done:
		end
		ret
	end

// load_imm_rs(val: arg0, dst_reg: arg1, state) -> emits `r_s<dst> = <val>` or `movi @r_s<dst>, <val>`
contract load_imm_rs
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
load_imm_rs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, lim @ abi.t0
		let s_val @ abi.s0, s_reg @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_val := a0
			s_reg := a1
			lim = 65535
			if s_val <=u lim then
				addr.near @a0, codegen.s_rs_ind
				invoke hsys.out_cstr
				a0 := s_reg
				invoke hsys.out_u64
				addr.near @a0, codegen.s_eq_sp
				invoke hsys.out_cstr
			else
				addr.near @a0, codegen.s_movi_rs_pfx
				invoke hsys.out_cstr
				a0 := s_reg
				invoke hsys.out_u64
				addr.near @a0, codegen.s_comma_sp
				invoke hsys.out_cstr
			end
			a0 := s_val
			invoke hsys.out_u64
			invoke hsys.out_nl
		end
		ret
	end

// normalize_rs(type_id: arg0, reg: arg1, state) -> in-place zext/sext on r_s<reg> for sub-64-bit integer/enum types
contract normalize_rs
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
normalize_rs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_kind @ abi.s0, s_sz @ abi.s1, s_reg @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_reg := a1
			invoke repr_type
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke repr_type
				s_kind = mem32[r0 + defs.TypeDesc.kind]
			end
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_UINT then
				match s_sz
				when 1 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_zext8_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rparen_nl
					invoke hsys.out_cstr
				when 2 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_zext16_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rparen_nl
					invoke hsys.out_cstr
				when 4 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_zext32_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_zext32_rs_2
					invoke hsys.out_cstr
				end
			elseif s_kind == defs.TY_INT then
				match s_sz
				when 1 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_sext8_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rparen_nl
					invoke hsys.out_cstr
				when 2 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_sext16_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rparen_nl
					invoke hsys.out_cstr
				when 4 then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_sext32_rs_1
					invoke hsys.out_cstr
					a0 := s_reg
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rparen_nl
					invoke hsys.out_cstr
				end
			end
		end
		ret
	end

// store_simple_rs(rhs_id: arg0, lhs_tid: arg1, dst_reg: arg2, state) -> ret0 = 1 if emitted directly into r_s<dst>, else 0
contract store_simple_rs
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
store_simple_rs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let s_rhs @ abi.s0, s_dst @ abi.s1, s_val @ abi.s2, s_src @ abi.s3, kind @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_rhs := a0
			s_dst := a2
			a0 := a1
			invoke repr_type
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_FLOAT then
				r0 = 0
				goto .done
			end
			a0 := s_rhs
			invoke emit_expr.classify_simple_rhs
			if r0 == 1 then
				a0 := r1
				a1 := s_dst
				invoke load_imm_rs
				r0 = 1
				goto .done
			elseif r0 == 2 then
				s_val := r1
				a0 := s_val
				invoke get_slot_reg
				if r0 <u codegen.GP_SLOT_LIMIT then
					s_src := r0
					if s_src ~= s_dst then
						addr.near @a0, codegen.s_rs_ind
						invoke hsys.out_cstr
						a0 := s_dst
						invoke hsys.out_u64
						addr.near @a0, codegen.s_mov_rs_pfx
						invoke hsys.out_cstr
						a0 := s_src
						invoke hsys.out_u64
						invoke hsys.out_nl
					end
				else
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_dst
					invoke hsys.out_u64
					a0 := s_val
					invoke emit_slot_ld_op
					a0 := s_val
					invoke hsys.out_u64
					addr.near @a0, codegen.s_rbrack_nl
					invoke hsys.out_cstr
				end
				r0 = 1
				goto .done
			elseif r0 == 3 then
				s_src := r1
				if s_src ~= s_dst then
					addr.near @a0, codegen.s_rs_ind
					invoke hsys.out_cstr
					a0 := s_dst
					invoke hsys.out_u64
					addr.near @a0, codegen.s_mov_rs_pfx
					invoke hsys.out_cstr
					a0 := s_src
					invoke hsys.out_u64
					invoke hsys.out_nl
				end
				r0 = 1
				goto .done
			elseif r0 == 4 then
				s_val := r1
				addr.near @a0, codegen.s_rs_ind
				invoke hsys.out_cstr
				a0 := s_dst
				invoke hsys.out_u64
				addr.near @a0, codegen.s_ld_arg_mid
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				addr.near @a0, codegen.s_rbrack_nl
				invoke hsys.out_cstr
				r0 = 1
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

// is_direct_rs_op(op: arg0) -> ret0 = 1 if compound op can operate directly on r_sD (non-float), else 0
TK_PLUS_EQ = defs.TK_PLUS_EQ
TK_MINUS_EQ = defs.TK_MINUS_EQ
TK_STAR_EQ = defs.TK_STAR_EQ
TK_AMP_EQ = defs.TK_AMP_EQ
TK_PIPE_EQ = defs.TK_PIPE_EQ
TK_CARET_EQ = defs.TK_CARET_EQ

contract is_direct_rs_op
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) == TK_PLUS_EQ || old(abi.arg0) == TK_MINUS_EQ || old(abi.arg0) == TK_STAR_EQ || old(abi.arg0) == TK_AMP_EQ || old(abi.arg0) == TK_PIPE_EQ || old(abi.arg0) == TK_CARET_EQ, 1, 0)
end
align 4
is_direct_rs_op:
	do
		let op @ abi.arg0, r0 @ abi.ret0
		match op
		when defs.TK_PLUS_EQ, defs.TK_MINUS_EQ, defs.TK_STAR_EQ, defs.TK_AMP_EQ, defs.TK_PIPE_EQ, defs.TK_CARET_EQ then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

// emit_rs_op_rhs(op: arg0, dst_reg: arg1, rhs_reg_sel: arg2 [0..GP_SLOT_LIMIT-1=r_sN, REG_SEL_T0=t0], lhs_tid: arg3, state)
contract emit_rs_op_rhs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_rs_op_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let s_op @ abi.s0, s_dst @ abi.s1, s_rhs @ abi.s2, s_tid @ abi.s3, s_u32 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_op := a0
			s_dst := a1
			s_rhs := a2
			s_tid := a3
			a0 := s_tid
			invoke is_u32_type
			s_u32 := r0

			addr.near @a0, codegen.s_rs_ind
			invoke hsys.out_cstr
			a0 := s_dst
			invoke hsys.out_u64
			if s_u32 ~= 0 then
				addr.near @a0, codegen.s_colon32
				invoke hsys.out_cstr
			end

			match s_op
			when defs.TK_PLUS_EQ then
				addr.near @a0, codegen.s_add_eq_sp
			when defs.TK_MINUS_EQ then
				addr.near @a0, codegen.s_sub_eq_sp
			when defs.TK_STAR_EQ then
				addr.near @a0, codegen.s_mul_eq_sp
			when defs.TK_AMP_EQ then
				addr.near @a0, codegen.s_and_eq_sp
			when defs.TK_PIPE_EQ then
				addr.near @a0, codegen.s_or_eq_sp
			else
				addr.near @a0, codegen.s_xor_eq_sp
			end
			invoke hsys.out_cstr

			if s_rhs <u codegen.GP_SLOT_LIMIT then
				addr.near @a0, codegen.s_rs_pfx
				invoke hsys.out_cstr
				a0 := s_rhs
				invoke hsys.out_u64
				if s_u32 ~= 0 then
					addr.near @a0, codegen.s_zext32_rs_2
					invoke hsys.out_cstr
				else
					invoke hsys.out_nl
				end
			else
				if s_u32 ~= 0 then
					addr.near @a0, codegen.s_t0_32_nl
				else
					addr.near @a0, codegen.s_t0_nl
				end
				invoke hsys.out_cstr
			end

			if s_u32 == 0 then
				match s_op
				when defs.TK_PLUS_EQ, defs.TK_MINUS_EQ, defs.TK_STAR_EQ then
					a0 := s_tid
					a1 := s_dst
					invoke normalize_rs
				end
			end
		end
		ret
	end

// ---- Immediate / Width / Type Emission Helpers ----

contract load_imm_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
load_imm_t0:
    do
        let a0 @ abi.arg0, s_val @ abi.s0, lim @ abi.t0
        frame save abi.lr, abi.s0, align 16
            s_val := a0
            lim = 65535
            if s_val <=u lim then
                addr.near @a0, codegen.s_t0_eq
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_movi_t0
                invoke hsys.out_cstr
            end
            a0 := s_val
            invoke hsys.out_u64
            invoke hsys.out_nl
        end
        ret
    end

contract load_imm_t1
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
load_imm_t1:
    do
        let a0 @ abi.arg0, s_val @ abi.s0, lim @ abi.t0
        frame save abi.lr, abi.s0, align 16
            s_val := a0
            lim = 65535
            if s_val <=u lim then
                addr.near @a0, codegen.s_t1_eq
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_movi_t1
                invoke hsys.out_cstr
            end
            a0 := s_val
            invoke hsys.out_u64
            invoke hsys.out_nl
        end
        ret
    end

// load_rhs_t0(kind: arg0 [1=imm, 2=slot, 3=inl_rs, 4=inl_e], val: arg1, state)
contract load_rhs_t0
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
load_rhs_t0:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_val := a1
			if a0 == 1 then
				a0 := s_val
				invoke load_imm_t0
			elseif a0 == 2 then
				a0 := s_val
				invoke load_slot_t0
			elseif a0 == 3 then
				addr.near @a0, codegen.s_t0_mov_rs
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				invoke hsys.out_nl
			elseif a0 == 4 then
				addr.near @a0, codegen.s_reload_t0_e
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				addr.near @a0, codegen.s_rbrack_nl
				invoke hsys.out_cstr
			end
		end
		ret
	end

// load_rhs_t1(kind: arg0 [1=imm, 2=slot, 3=inl_rs, 4=inl_e], val: arg1, state)
contract load_rhs_t1
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
load_rhs_t1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_val := a1
			if a0 == 1 then
				a0 := s_val
				invoke load_imm_t1
			elseif a0 == 2 then
				a0 := s_val
				invoke load_slot_t1
			elseif a0 == 3 then
				addr.near @a0, codegen.s_t1_mov_rs
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				invoke hsys.out_nl
			elseif a0 == 4 then
				addr.near @a0, codegen.s_reload_t1_e
				invoke hsys.out_cstr
				a0 := s_val
				invoke hsys.out_u64
				addr.near @a0, codegen.s_rbrack_nl
				invoke hsys.out_cstr
			end
		end
		ret
	end

// is_u32_type(tid: arg0, state) -> ret0 = 1 if tid resolves to a uint of size 4
contract is_u32_type
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
is_u32_type:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let s_td @ abi.s0, kind @ abi.t0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			invoke repr_type
			s_td := r0
			kind = mem32[s_td + defs.TypeDesc.kind]
			if kind == defs.TY_ENUM then
				a0 = mem32[s_td + defs.TypeDesc.count]
				invoke repr_type
				s_td := r0
				kind = mem32[s_td + defs.TypeDesc.kind]
			end
			if kind ~= defs.TY_UINT then
				r0 = 0
				goto .done
			end
			kind = mem32[s_td + defs.TypeDesc.size]
			if kind == 4 then
				r0 = 1
			else
				r0 = 0
			end
		.done:
		end
		ret
	end

contract normalize_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
normalize_t0:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_kind @ abi.s0, s_sz @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            invoke repr_type
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_UINT then
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_zext8_t0
                    invoke hsys.out_cstr
                when 2 then
                    addr.near @a0, codegen.s_zext16_t0
                    invoke hsys.out_cstr
                when 4 then
                    addr.near @a0, codegen.s_zext32_t0
                    invoke hsys.out_cstr
                end
            elseif s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_sext8_t0
                    invoke hsys.out_cstr
                when 2 then
                    addr.near @a0, codegen.s_sext16_t0
                    invoke hsys.out_cstr
                when 4 then
                    addr.near @a0, codegen.s_sext32_t0
                    invoke hsys.out_cstr
                end
            end
        end
        ret
    end

contract load_typed_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
load_typed_t0:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_kind @ abi.s0, s_sz @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            invoke repr_type
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_STRUCT then
                goto .done
            end
            if s_kind == defs.TY_ARRAY then
                goto .done
            end
            if s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_s8
                when 2 then
                    addr.near @a0, codegen.s_ld_s16
                when 4 then
                    addr.near @a0, codegen.s_ld_s32
                else
                    addr.near @a0, codegen.s_ld_64
                end
                invoke hsys.out_cstr
            else
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_u8
                when 2 then
                    addr.near @a0, codegen.s_ld_u16
                when 4 then
                    addr.near @a0, codegen.s_ld_u32
                else
                    addr.near @a0, codegen.s_ld_64
                end
                invoke hsys.out_cstr
            end
        .done:
        end
        ret
    end

// copy_agg_t1_t0(type_id: arg0, state) — emit portable aggregate copy from t0 (src) to t1 (dst)
// Uses only {t0, t1, a0, a1} (mutually distinct volatile GP regs on all 6 ABIs; 0 spill slots).
contract copy_agg_t1_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
copy_agg_t1_t0:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, tmp @ abi.t0, tmp2 @ abi.t1
        let s_sz @ abi.s0, s_off @ abi.s1, s_lbl @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            invoke repr_type
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_sz == 0 then
                goto .done
            end
            if s_sz <=u 64 then
                // Unrolled greedy 8 -> 4 -> 2 -> 1 byte copy (all offsets <= 63 <= 255, always disp_ok)
                s_off = 0
                while s_off <u s_sz do
                    tmp := s_sz
                    tmp -= s_off
                    if tmp >=u 8 then
                        addr.near @a0, codegen.s_cp_ld64
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_rbrack_nl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_cp_st64
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_cp_eq_a0
                        invoke hsys.out_cstr
                        s_off += 8
                    elseif tmp >=u 4 then
                        addr.near @a0, codegen.s_cp_ld32
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_rbrack_nl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_cp_st32
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_cp_eq_a0
                        invoke hsys.out_cstr
                        s_off += 4
                    elseif tmp >=u 2 then
                        addr.near @a0, codegen.s_cp_ld16
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_rbrack_nl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_cp_st16
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_cp_eq_a0
                        invoke hsys.out_cstr
                        s_off += 2
                    else
                        addr.near @a0, codegen.s_cp_ld8
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_rbrack_nl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_cp_st8
                        invoke hsys.out_cstr
                        if s_off ~= 0 then
                            addr.near @a0, codegen.s_plus_sp
                            invoke hsys.out_cstr
                            a0 := s_off
                            invoke hsys.out_u64
                        end
                        addr.near @a0, codegen.s_cp_eq_a0
                        invoke hsys.out_cstr
                        s_off += 1
                    end
                end
            else
                // Inline 8-byte copy loop for large aggregates (> 64 bytes)
                invoke alloc_lbl
                s_lbl := r0
                movi @tmp2, 65535
                if s_sz <=u tmp2 then
                    addr.near @a0, codegen.s_a1_eq
                else
                    addr.near @a0, codegen.s_movi_a1
                end
                invoke hsys.out_cstr
                a0 := s_sz
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 := s_lbl
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr
                addr.near @a0, codegen.s_cloop_body
                invoke hsys.out_cstr
                a0 := s_lbl
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
                // Constant-offset tail (0..6 bytes) if s_sz & 7 ~= 0
                s_off = 0
                tmp := s_sz
                tmp &= 4
                if tmp ~= 0 then
                    addr.near @a0, codegen.s_cp_ld32
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_cp_st32
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_cp_eq_a0
                    invoke hsys.out_cstr
                    s_off += 4
                end
                tmp := s_sz
                tmp &= 2
                if tmp ~= 0 then
                    addr.near @a0, codegen.s_cp_ld16
                    invoke hsys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, codegen.s_plus_sp
                        invoke hsys.out_cstr
                        a0 := s_off
                        invoke hsys.out_u64
                    end
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_cp_st16
                    invoke hsys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, codegen.s_plus_sp
                        invoke hsys.out_cstr
                        a0 := s_off
                        invoke hsys.out_u64
                    end
                    addr.near @a0, codegen.s_cp_eq_a0
                    invoke hsys.out_cstr
                    s_off += 2
                end
                tmp := s_sz
                tmp &= 1
                if tmp ~= 0 then
                    addr.near @a0, codegen.s_cp_ld8
                    invoke hsys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, codegen.s_plus_sp
                        invoke hsys.out_cstr
                        a0 := s_off
                        invoke hsys.out_u64
                    end
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_cp_st8
                    invoke hsys.out_cstr
                    if s_off ~= 0 then
                        addr.near @a0, codegen.s_plus_sp
                        invoke hsys.out_cstr
                        a0 := s_off
                        invoke hsys.out_u64
                    end
                    addr.near @a0, codegen.s_cp_eq_a0
                    invoke hsys.out_cstr
                end
            end
        .done:
        end
        ret
    end

contract store_typed_t1_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
store_typed_t1_t0:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, sz @ abi.t0, knd @ abi.t1
        let s_tid @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_tid := a0
            invoke repr_type
            knd = mem32[r0 + defs.TypeDesc.kind]
            if knd == defs.TY_STRUCT then
                a0 := s_tid
                invoke copy_agg_t1_t0
                goto .done
            elseif knd == defs.TY_ARRAY then
                a0 := s_tid
                invoke copy_agg_t1_t0
                goto .done
            end
            sz = mem32[r0 + defs.TypeDesc.size]
            match sz
            when 1 then
                addr.near @a0, codegen.s_st_8
            when 2 then
                addr.near @a0, codegen.s_st_16
            when 4 then
                addr.near @a0, codegen.s_st_32
            else
                addr.near @a0, codegen.s_st_64
            end
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// disp_ok(disp: arg0, access_bytes: arg1) -> ret0 = 1 if legal portable memW[base + disp] on both sysv_x64 & aapcs64
contract disp_ok
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) <=u 255 || ((old(abi.arg0) & (old(abi.arg1) - 1)) == 0 && old(abi.arg0) <=u ((old(abi.arg1) << 12) - old(abi.arg1))), 1, 0)
end
align 4
disp_ok:
    do
        let disp @ abi.arg0, ab @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if disp <=u 255 then
            r0 = 1
            ret
        end
        t0 := ab
        t0 -= 1
        t1 := disp
        t1 &= t0
        if t1 ~= 0 then
            r0 = 0
            ret
        end
		t1 := ab
		t1 <<= 12
		t1 -= ab
        if disp <=u t1 then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_scalar_mem_type(type_id: arg0, state) -> ret0 = access_bytes (1|2|4|8) or 0 if aggregate/void
contract is_scalar_mem_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
is_scalar_mem_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
        frame save abi.lr, align 16
            invoke repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            if kind == defs.TY_STRUCT then
                r0 = 0
            elseif kind == defs.TY_ARRAY then
                r0 = 0
            elseif kind == defs.TY_VEC then
                r0 = 0
            elseif kind == defs.TY_SPAN then
                r0 = 0
            elseif kind == defs.TY_CONST_SPAN then
                r0 = 0
            elseif kind == defs.TY_VOID then
                r0 = 0
            else
                r0 = mem32[r0 + defs.TypeDesc.size]
            end
        end
        ret
    end

// get_ptr_reg(node_id: arg0, state) -> ret0 = 0..4 (r_sN) if node is a reg-allocated pointer local, else 5
contract get_ptr_reg
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
get_ptr_reg:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0
        let s_sym @ abi.s0, s_tid @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            invoke parser.node_ptr
            kind = mem32[r0 + defs.AstNode.kind]
            if kind ~= defs.NK_IDENT then
                r0 = codegen.REG_SEL_T0
                goto .done
            end
            s_tid = mem32[r0 + defs.AstNode.type_id]
            a0 = mem32[r0 + defs.AstNode.d]
            if a0 == 0 then
                r0 = codegen.REG_SEL_T0
                goto .done
            end
            s_sym := a0
            invoke emit_inline.lookup_inline_param
            if r0 ~= 0 then
                if r0 == 2 then
                    s_sym := r1
                    a0 := s_tid
                    invoke repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_PTR then
                        r0 := s_sym
                        goto .done
                    elseif kind == defs.TY_CONST_PTR then
                        r0 := s_sym
                        goto .done
                    end
                end
                r0 = codegen.REG_SEL_T0
                goto .done
            end
            a0 := s_sym
            invoke sema.sym_ptr
            s_sym := r0
            kind = mem32[s_sym + defs.Sym.kind]
            if kind ~= defs.SYMK_LOCAL then
                if kind ~= defs.SYMK_PARAM then
                    r0 = codegen.REG_SEL_T0
                    goto .done
                end
            end
            a0 = mem32[s_sym + defs.Sym.type_id]
            invoke repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind ~= defs.TY_PTR then
                if kind ~= defs.TY_CONST_PTR then
                    r0 = codegen.REG_SEL_T0
                    goto .done
                end
            end
            a0 = mem32[s_sym + defs.Sym.slot]
            invoke get_slot_reg
            if r0 >=u codegen.GP_SLOT_LIMIT then
                r0 = codegen.REG_SEL_T0
            end
        .done:
        end
        ret
    end

// emit_load_base_off(type_id: arg0, reg_sel: arg1 [0..GP_SLOT_LIMIT-1=r_sN, REG_SEL_T0=t0], disp: arg2, state)
contract emit_load_base_off
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_load_base_off:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_kind @ abi.s0, s_sz @ abi.s1, s_reg @ abi.s2, s_disp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_reg := a1
            s_disp := a2
            invoke repr_type
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_pfx_s8
                when 2 then
                    addr.near @a0, codegen.s_ld_pfx_s16
                when 4 then
                    addr.near @a0, codegen.s_ld_pfx_s32
                else
                    addr.near @a0, codegen.s_ld_pfx_64
                end
            else
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_pfx_u8
                when 2 then
                    addr.near @a0, codegen.s_ld_pfx_u16
                when 4 then
                    addr.near @a0, codegen.s_ld_pfx_u32
                else
                    addr.near @a0, codegen.s_ld_pfx_64
                end
            end
            invoke hsys.out_cstr
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_rs_pfx
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
            else
                addr.near @a0, codegen.s_t0_name
                invoke hsys.out_cstr
            end
            if s_disp ~= 0 then
                addr.near @a0, codegen.s_plus_sp
                invoke hsys.out_cstr
                a0 := s_disp
                invoke hsys.out_u64
            end
            addr.near @a0, codegen.s_rbrack_nl
            invoke hsys.out_cstr
        end
        ret
    end

// emit_load_base_off_t1(base_reg: arg0 [0..GP_SLOT_LIMIT-1=r_sN], disp: arg1, tid: arg2, state)
contract emit_load_base_off_t1
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_load_base_off_t1:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_kind @ abi.s0, s_sz @ abi.s1, s_reg @ abi.s2, s_disp @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_reg := a0
			s_disp := a1
			a0 := a2
			invoke repr_type
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke repr_type
				s_kind = mem32[r0 + defs.TypeDesc.kind]
			end
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_INT then
				match s_sz
				when 1 then
					addr.near @a0, codegen.s_ld_t1_pfx_s8
				when 2 then
					addr.near @a0, codegen.s_ld_t1_pfx_s16
				when 4 then
					addr.near @a0, codegen.s_ld_t1_pfx_s32
				else
					addr.near @a0, codegen.s_ld_t1_pfx_64
				end
			else
				match s_sz
				when 1 then
					addr.near @a0, codegen.s_ld_t1_pfx_u8
				when 2 then
					addr.near @a0, codegen.s_ld_t1_pfx_u16
				when 4 then
					addr.near @a0, codegen.s_ld_t1_pfx_u32
				else
					addr.near @a0, codegen.s_ld_t1_pfx_64
				end
			end
			invoke hsys.out_cstr
			if s_reg <u codegen.GP_SLOT_LIMIT then
				addr.near @a0, codegen.s_rs_pfx
				invoke hsys.out_cstr
				a0 := s_reg
				invoke hsys.out_u64
			else
				addr.near @a0, codegen.s_t0_name
				invoke hsys.out_cstr
			end
			if s_disp ~= 0 then
				addr.near @a0, codegen.s_plus_sp
				invoke hsys.out_cstr
				a0 := s_disp
				invoke hsys.out_u64
			end
			addr.near @a0, codegen.s_rbrack_nl
			invoke hsys.out_cstr
		end
		ret
	end

// emit_store_base_off(type_id: arg0, reg_num: arg1 [0..GP_SLOT_LIMIT-1=r_sN], disp: arg2, state)
contract emit_store_base_off
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_store_base_off:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_reg @ abi.s0, s_disp @ abi.s1, sz @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_reg := a1
            s_disp := a2
            invoke repr_type
            sz = mem32[r0 + defs.TypeDesc.size]
            match sz
            when 1 then
                addr.near @a0, codegen.s_st_pfx_8
            when 2 then
                addr.near @a0, codegen.s_st_pfx_16
            when 4 then
                addr.near @a0, codegen.s_st_pfx_32
            else
                addr.near @a0, codegen.s_st_pfx_64
            end
            invoke hsys.out_cstr
            a0 := s_reg
            invoke hsys.out_u64
            if s_disp ~= 0 then
                addr.near @a0, codegen.s_plus_sp
                invoke hsys.out_cstr
                a0 := s_disp
                invoke hsys.out_u64
            end
            addr.near @a0, codegen.s_spill_e_end
            invoke hsys.out_cstr
        end
        ret
    end

// try_opt2_base_off(lhs_node_id: arg0, lhs_tid: arg1, state) -> (ret0 = reg_num [0..4] or 5, ret1 = disp)
// Checks if scalar lvalue is `r_sN.field`, `r_sN[const_idx]`, or `r_sN.*` with valid displacement.
contract try_opt2_base_off
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
try_opt2_base_off:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_lhs @ abi.s0, s_ab @ abi.s1, s_disp @ abi.s2, kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_lhs := a0
            a0 := a1
            invoke is_scalar_mem_type
            if r0 == 0 then
                r0 = codegen.REG_SEL_T0
                r1 = 0
                goto .done
            end
            s_ab := r0
            a0 := s_lhs
            invoke parser.node_ptr
            s_lhs := r0
            kind = mem32[s_lhs + defs.AstNode.kind]
            if kind == defs.NK_FIELD then
                op = mem32[s_lhs + defs.AstNode.op]
                if op ~= 0 then
                    goto .fail
                end
                a0 = mem32[s_lhs + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    op = mem32[r0 + defs.Sym.kind]
                    if op ~= defs.SYMK_FIELD then
                        goto .fail
                    end
                end
                s_disp = mem64[s_lhs + defs.AstNode.val]
                a0 := s_disp
                a1 := s_ab
                invoke disp_ok
                if r0 ~= 0 then
                    a0 = mem32[s_lhs + defs.AstNode.a]
                    invoke get_ptr_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        r1 := s_disp
                        goto .done
                    end
                end
            elseif kind == defs.NK_INDEX then
                a0 = mem32[s_lhs + defs.AstNode.b]
                invoke emit_expr.classify_simple_rhs
                if r0 == 1 then
                    op = 4095
                    if r1 <=u op then
                        s_disp := r1
                        s_disp *= s_ab
                        a0 := s_disp
                        a1 := s_ab
                        invoke disp_ok
                        if r0 ~= 0 then
                            a0 = mem32[s_lhs + defs.AstNode.a]
                            invoke get_ptr_reg
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                r1 := s_disp
                                goto .done
                            end
                        end
                    end
                end
            elseif kind == defs.NK_UNARY then
                op = mem32[s_lhs + defs.AstNode.op]
                if op == defs.OP_DEREF then
                    a0 = mem32[s_lhs + defs.AstNode.a]
                    invoke get_ptr_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        r1 = 0
                        goto .done
                    end
                end
            end
        .fail:
            r0 = codegen.REG_SEL_T0
            r1 = 0
        .done:
        end
        ret
    end

// emit_reg_name(reg: arg0 [0..GP_SLOT_LIMIT-1=r_sN, REG_SEL_T0=t0, REG_SEL_T1=t1], state)
contract emit_reg_name
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_reg_name:
    do
        let a0 @ abi.arg0, s_reg @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_reg := a0
            if s_reg <u codegen.GP_SLOT_LIMIT then
                addr.near @a0, codegen.s_rs_pfx
                invoke hsys.out_cstr
                a0 := s_reg
                invoke hsys.out_u64
            elseif s_reg == codegen.REG_SEL_T0 then
                addr.near @a0, codegen.s_t0_name
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_t1_name
                invoke hsys.out_cstr
            end
        end
        ret
    end

// emit_load_base_idx(type_id: arg0, base_reg: arg1, idx_reg: arg2, state)
// Emits: t0 = [s]memW[<base> + <idx> [* S]]
contract emit_load_base_idx
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_load_base_idx:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_kind @ abi.s0, s_sz @ abi.s1, s_base @ abi.s2, s_idx @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_base := a1
            s_idx := a2
            invoke repr_type
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_sz = mem32[r0 + defs.TypeDesc.size]
            if s_kind == defs.TY_INT then
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_pfx_s8
                when 2 then
                    addr.near @a0, codegen.s_ld_pfx_s16
                when 4 then
                    addr.near @a0, codegen.s_ld_pfx_s32
                else
                    addr.near @a0, codegen.s_ld_pfx_64
                end
            else
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ld_pfx_u8
                when 2 then
                    addr.near @a0, codegen.s_ld_pfx_u16
                when 4 then
                    addr.near @a0, codegen.s_ld_pfx_u32
                else
                    addr.near @a0, codegen.s_ld_pfx_64
                end
            end
            invoke hsys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            addr.near @a0, codegen.s_plus_sp
            invoke hsys.out_cstr
            a0 := s_idx
            invoke emit_reg_name
            if s_sz >u 1 then
                addr.near @a0, codegen.s_mul_sp
                invoke hsys.out_cstr
                a0 := s_sz
                invoke hsys.out_u64
            end
            addr.near @a0, codegen.s_rbrack_nl
            invoke hsys.out_cstr
        end
        ret
    end

// emit_store_base_idx(type_id: arg0, base_reg: arg1, idx_reg: arg2, state)
// Emits: memW[<base> + <idx> [* S]] = t0
contract emit_store_base_idx
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_store_base_idx:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_sz @ abi.s0, s_base @ abi.s1, s_idx @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_base := a1
            s_idx := a2
            invoke repr_type
            s_sz = mem32[r0 + defs.TypeDesc.size]
            match s_sz
            when 1 then
                addr.near @a0, codegen.s_st_mem_8
            when 2 then
                addr.near @a0, codegen.s_st_mem_16
            when 4 then
                addr.near @a0, codegen.s_st_mem_32
            else
                addr.near @a0, codegen.s_st_mem_64
            end
            invoke hsys.out_cstr
            a0 := s_base
            invoke emit_reg_name
            addr.near @a0, codegen.s_plus_sp
            invoke hsys.out_cstr
            a0 := s_idx
            invoke emit_reg_name
            if s_sz >u 1 then
                addr.near @a0, codegen.s_mul_sp
                invoke hsys.out_cstr
                a0 := s_sz
                invoke hsys.out_u64
            end
            addr.near @a0, codegen.s_spill_e_end
            invoke hsys.out_cstr
        end
        ret
    end

// get_local_base_slot(node_id: arg0, state) -> ret0 = 0 (none) | 1 (stack ptr local) | 2 (stack array local), ret1 = slot
contract get_local_base_slot
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
get_local_base_slot:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_tid @ abi.s0, s_slot @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                goto .no
            end
            invoke parser.node_ptr
            t0 = mem32[r0 + defs.AstNode.kind]
            if t0 ~= defs.NK_IDENT then
                goto .no
            end
            s_tid = mem32[r0 + defs.AstNode.type_id]
            a0 = mem32[r0 + defs.AstNode.d]
            if a0 == 0 then
                goto .no
            end
            s_slot := a0
            invoke emit_inline.lookup_inline_param
            if r0 ~= 0 then
                if r0 == 4 then
                    s_slot := r1
                    goto .chk_ty
                end
                goto .no
            end
            a0 := s_slot
            invoke sema.sym_ptr
            t0 = mem32[r0 + defs.Sym.kind]
            if t0 ~= defs.SYMK_LOCAL then
                if t0 ~= defs.SYMK_PARAM then
                    goto .no
                end
            end
            s_slot = mem32[r0 + defs.Sym.slot]
        .chk_ty:
            a0 := s_tid
            invoke repr_type
            t0 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_SPAN then
                goto .chk_ptr
            elseif t0 == defs.TY_CONST_SPAN then
                goto .chk_ptr
            elseif t0 == defs.TY_PTR then
                goto .chk_ptr
            elseif t0 == defs.TY_CONST_PTR then
            .chk_ptr:
                a0 := s_slot
                invoke get_slot_reg
                if r0 <u codegen.SLOT_STACK_LIM then
                    goto .no
                end
                r0 = 1
                r1 := s_slot
                goto .done
            elseif t0 == defs.TY_ARRAY then
                r0 = 2
                r1 := s_slot
                goto .done
            end
        .no:
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// get_pow2_mul_shift(node_id: arg0, type_id: arg1, state) -> ret0 = shift_k, ret1 = 1 if valid pow2 multiply else 0
contract get_pow2_mul_shift
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
get_pow2_mul_shift:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_node @ abi.s0, s_kind @ abi.s1, s_bits @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_node := a0
            a0 := a1
            invoke repr_type
            s_kind = mem32[r0 + defs.TypeDesc.kind]
            if s_kind ~= defs.TY_UINT then
                if s_kind ~= defs.TY_INT then
                    goto .no
                end
            end
            s_bits = mem32[r0 + defs.TypeDesc.size]
            s_bits <<= 3
            a0 := s_node
            invoke emit_expr.classify_simple_rhs
            if r0 ~= 1 then
                goto .no
            end
            if r1 == 0 then
                goto .no
            end
            t0 := r1
            t0 -= 1
            t0 &= r1
            if t0 ~= 0 then
                goto .no
            end
            t0 = 0
            t1 := r1
            while t1 >u 1 do
                t1 >>= 1
                t0 += 1
            end
            if s_kind == defs.TY_INT then
                t1 := s_bits
                t1 -= 1
                if t0 >=u t1 then
                    goto .no
                end
            else
                if t0 >=u s_bits then
                    goto .no
                end
            end
            r0 := t0
            r1 = 1
            goto .done
        .no:
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

contract sapphire_type
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
sapphire_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_td @ abi.s0, s_kind @ abi.s1, s_sz @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            invoke repr_type
            s_td := r0
            s_kind = mem32[s_td + defs.TypeDesc.kind]
            s_sz = mem32[s_td + defs.TypeDesc.size]
            match s_kind
            when defs.TY_SPAN, defs.TY_CONST_SPAN then
                addr.near @a0, codegen.s_span_ty
                invoke hsys.out_cstr
            when defs.TY_ARRAY then
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke sapphire_type
                a0 = 91 // '['
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke hsys.out_u64
                a0 = 93 // ']'
                invoke hsys.out_ch
            when defs.TY_STRUCT then
                a0 = mem32[s_td + defs.TypeDesc.sym_id]
                invoke emit_expr.sym_name
            when defs.TY_VEC then
                s_sz = mem32[s_td + defs.TypeDesc.elem]
                if s_sz == defs.TY_ID_U8 then
                    addr.near @a0, codegen.s_u8_lbrack
                else
                    addr.near @a0, codegen.s_u32_lbrack
                end
                invoke hsys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke hsys.out_u64
                a0 = 93 // ']'
                invoke hsys.out_ch
            when defs.TY_BOOL then
                addr.near @a0, codegen.s_ty_u8
                invoke hsys.out_cstr
            when defs.TY_PTR, defs.TY_CONST_PTR, defs.TY_FN then
                addr.near @a0, codegen.s_ty_u64
                invoke hsys.out_cstr
            else
                match s_sz
                when 1 then
                    addr.near @a0, codegen.s_ty_u8
                when 2 then
                    addr.near @a0, codegen.s_ty_u16
                when 4 then
                    addr.near @a0, codegen.s_ty_u32
                else
                    addr.near @a0, codegen.s_ty_u64
                end
                invoke hsys.out_cstr
            end
        end
        ret
    end

// hydro_type(type_id: arg0) -> emits canonical Hydro type spelling (*T, *const T, [N]T, i32, bool, etc.)
contract hydro_type
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
hydro_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_tid @ abi.s0, s_td @ abi.s1, s_kind @ abi.s2, s_sz @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_tid := a0
            invoke sema.type_ptr
            s_td := r0
            s_kind = mem32[s_td + defs.TypeDesc.kind]
            s_sz = mem32[s_td + defs.TypeDesc.size]
			if s_kind == defs.TY_DISTINCT then
				a0 = mem32[s_td + defs.TypeDesc.sym_id]
				invoke emit_expr.sym_name
			elseif s_kind == defs.TY_SPAN then
				addr.near @a0, codegen.s_span_prefix
				invoke hsys.out_cstr
				a0 = mem32[s_td + defs.TypeDesc.elem]
				invoke hydro_type
			elseif s_kind == defs.TY_CONST_SPAN then
				addr.near @a0, codegen.s_const_span_prefix
				invoke hsys.out_cstr
				a0 = mem32[s_td + defs.TypeDesc.elem]
				invoke hydro_type
            elseif s_kind == defs.TY_BOOL then
                addr.near @a0, codegen.s_hty_bool
                invoke hsys.out_cstr
            elseif s_kind == defs.TY_PTR then
                a0 = 42 // '*'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_CONST_PTR then
                addr.near @a0, codegen.s_hty_cptr
                invoke hsys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_ARRAY then
                a0 = 91 // '['
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke hsys.out_u64
                a0 = 93 // ']'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type
            elseif s_kind == defs.TY_FN then
                addr.near @a0, codegen.s_hty_fn_pfx
                invoke hsys.out_cstr
                s_sz = mem32[s_td + defs.TypeDesc.count]
                s_tid = 0
                while s_tid <u s_sz do
                    if s_tid ~= 0 then
                        addr.near @a0, codegen.s_comma_sp
                        invoke hsys.out_cstr
                    end
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0 = mem32[a0 + s_tid * 4]
                    invoke hydro_type
                    s_tid += 1
                end
                a0 = 41 // ')'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                if a0 ~= defs.TY_ID_VOID then
                    addr.near @a0, codegen.s_colon_sp
                    invoke hsys.out_cstr
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0:32 = mem32[a0 + defs.FN_RET2]
                    if a0 ~= 0 then
                        a0 = 40 // '('
                        invoke hsys.out_ch
                        a0 = mem32[s_td + defs.TypeDesc.elem]
                        invoke hydro_type
                        addr.near @a0, codegen.s_comma_sp
                        invoke hsys.out_cstr
                        a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                        a0:32 = mem32[a0 + defs.FN_RET2]
                        invoke hydro_type
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    else
                        a0 = mem32[s_td + defs.TypeDesc.elem]
                        invoke hydro_type
                    end
                end
            elseif s_kind == defs.TY_STRUCT then
                goto .named_ty
            elseif s_kind == defs.TY_ENUM then
            .named_ty:
                a0 = mem32[s_td + defs.TypeDesc.sym_id]
                invoke emit_expr.sym_name
            elseif s_kind == defs.TY_VEC then
                match s_tid
                when defs.TY_ID_F32X2 then
                    addr.near @a0, codegen.s_hty_f32x2
                when defs.TY_ID_F32X3 then
                    addr.near @a0, codegen.s_hty_f32x3
                when defs.TY_ID_F32X4 then
                    addr.near @a0, codegen.s_hty_f32x4
                when defs.TY_ID_I32X2 then
                    addr.near @a0, codegen.s_hty_i32x2
                when defs.TY_ID_I32X3 then
                    addr.near @a0, codegen.s_hty_i32x3
                when defs.TY_ID_I32X4 then
                    addr.near @a0, codegen.s_hty_i32x4
                when defs.TY_ID_U32X2 then
                    addr.near @a0, codegen.s_hty_u32x2
                when defs.TY_ID_U32X3 then
                    addr.near @a0, codegen.s_hty_u32x3
                when defs.TY_ID_U32X4 then
                    addr.near @a0, codegen.s_hty_u32x4
                when defs.TY_ID_I16X8 then
                    addr.near @a0, sema.t_i16x8
                when defs.TY_ID_U16X8 then
                    addr.near @a0, sema.t_u16x8
                when defs.TY_ID_I64X2 then
                    addr.near @a0, sema.t_i64x2
                when defs.TY_ID_F64X2 then
                    addr.near @a0, sema.t_f64x2
                when defs.TY_ID_U8X16 then
                    addr.near @a0, codegen.s_hty_u8x16
                else
                    addr.near @a0, codegen.s_hty_u8x32
                end
                invoke hsys.out_cstr
            elseif s_kind == defs.TY_FLOAT then
                if s_sz == 4 then
                    addr.near @a0, codegen.s_hty_f32
                else
                    addr.near @a0, codegen.s_hty_f64
                end
                invoke hsys.out_cstr
            elseif s_kind == defs.TY_INT then
                if s_tid == defs.TY_ID_ISIZE then
                    addr.near @a0, codegen.s_hty_isize
                elseif s_sz == 1 then
                    addr.near @a0, codegen.s_hty_i8
                elseif s_sz == 2 then
                    addr.near @a0, codegen.s_hty_i16
                elseif s_sz == 4 then
                    addr.near @a0, codegen.s_hty_i32
                else
                    addr.near @a0, codegen.s_hty_i64
                end
                invoke hsys.out_cstr
            else
                if s_tid == defs.TY_ID_USIZE then
                    addr.near @a0, codegen.s_hty_usize
                elseif s_sz == 1 then
                    addr.near @a0, codegen.s_ty_u8
                elseif s_sz == 2 then
                    addr.near @a0, codegen.s_ty_u16
                elseif s_sz == 4 then
                    addr.near @a0, codegen.s_ty_u32
                else
                    addr.near @a0, codegen.s_ty_u64
                end
                invoke hsys.out_cstr
            end
        end
        ret
    end

// hydro_type_nospace(tid: arg0) — emits Hydro type string with NO spaces (for // @hydro-local)
contract hydro_type_nospace
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
hydro_type_nospace:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_tid @ abi.s0, s_td @ abi.s1, s_kind @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_tid := a0
            invoke repr_type
            s_td := r0
            s_kind = mem32[s_td + defs.TypeDesc.kind]
			if s_kind == defs.TY_SPAN then
				addr.near @a0, codegen.s_span_prefix
				invoke hsys.out_cstr
				a0 = mem32[s_td + defs.TypeDesc.elem]
				invoke hydro_type_nospace
			elseif s_kind == defs.TY_CONST_SPAN then
				addr.near @a0, codegen.s_const_span_prefix_ns
				invoke hsys.out_cstr
				a0 = mem32[s_td + defs.TypeDesc.elem]
				invoke hydro_type_nospace
            elseif s_kind == defs.TY_PTR then
                a0 = 42 // '*'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_CONST_PTR then
                addr.near @a0, codegen.s_hty_cptr_ns
                invoke hsys.out_cstr
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_ARRAY then
                a0 = 91 // '['
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.count]
                invoke hsys.out_u64
                a0 = 93 // ']'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                invoke hydro_type_nospace
            elseif s_kind == defs.TY_FN then
                addr.near @a0, codegen.s_hty_fn_pfx
                invoke hsys.out_cstr
                s_kind = mem32[s_td + defs.TypeDesc.count]
                s_tid = 0
                while s_tid <u s_kind do
                    if s_tid ~= 0 then
                        a0 = 44 // ','
                        invoke hsys.out_ch
                    end
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0 = mem32[a0 + s_tid * 4]
                    invoke hydro_type_nospace
                    s_tid += 1
                end
                a0 = 41 // ')'
                invoke hsys.out_ch
                a0 = mem32[s_td + defs.TypeDesc.elem]
                if a0 ~= defs.TY_ID_VOID then
                    a0 = 58 // ':'
                    invoke hsys.out_ch
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0:32 = mem32[a0 + defs.FN_RET2]
                    if a0 ~= 0 then
                        a0 = 40 // '('
                        invoke hsys.out_ch
                        a0 = mem32[s_td + defs.TypeDesc.elem]
                        invoke hydro_type_nospace
                        a0 = 44 // ','
                        invoke hsys.out_ch
                        a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                        a0:32 = mem32[a0 + defs.FN_RET2]
                        invoke hydro_type_nospace
                        a0 = 41 // ')'
                        invoke hsys.out_ch
                    else
                        a0 = mem32[s_td + defs.TypeDesc.elem]
                        invoke hydro_type_nospace
                    end
                end
            else
                a0 := s_tid
                invoke hydro_type
            end
        end
        ret
    end

// src_basename(cstr: arg0) -> ptr: ret0 (returns pointer after last '/' for host-path-free provenance)
contract src_basename
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
align 4
src_basename:
    do
        let a0 @ abi.arg0, best @ abi.ret0, bch @ abi.t0, cur @ abi.t1
        cur := a0
        best := a0
        if cur == 0 then
            ret
        end
        while cur == cur do
            bch = mem8[cur]
            if bch:32 == 0 then
                break
            end
            if bch:32 == '/' then
                best := cur
                best += 1
            end
            cur += 1
        end
        ret
    end

// emit_loc(line: arg0, indented: arg1) — emits `// @loc <basename>:<line>\n` when line changes
contract emit_loc
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_loc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, tmp @ abi.t0
        let s_line @ abi.s0, s_ind @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            tmp = mem64[state + defs.State.inl_depth]
            if tmp ~= 0 then
                goto .done
            end
            if a0 == 0 then
                goto .done
            end
            tmp = mem64[state + defs.State.src_path]
            if tmp == 0 then
                goto .done
            end
            tmp = mem64[state + defs.State.last_loc_line]
            if a0 == tmp then
                goto .done
            end
            s_line := a0
            s_ind := a1
            mem64[state + defs.State.last_loc_line] = s_line
            if s_ind ~= 0 then
                addr.near @a0, codegen.s_at_loc_ind
            else
                addr.near @a0, codegen.s_at_loc
            end
            invoke hsys.out_cstr
            a0 = mem64[state + defs.State.src_base_ptr]
            if a0 == 0 then
                a0 = mem64[state + defs.State.src_path]
                invoke src_basename
                a0 := r0
            end
            invoke hsys.out_cstr
            a0 = ':'
            invoke hsys.out_ch
            a0 := s_line
            invoke hsys.out_u64
            invoke hsys.out_nl
        .done:
        end
        ret
    end

// emit_hydro_locals(fn_sym_id: arg0, slot_tbl: arg1, n_slots: arg2)
// Emits `// @hydro-local <fn> <name> <type> <file> <line> <loc_kind> <reg_or_slot> <frame_off> <byte_size> <flags>`
contract emit_hydro_locals
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_hydro_locals:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let tmp @ abi.t0, tmp2 @ abi.t1
        let s_fn @ abi.s0, s_tbl @ abi.s1, s_n @ abi.s2, s_i @ abi.s3, s_sym @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ent: u64, dline: u64, lkind: u64, rslot: u64, foff: u64, bsz: u64, flg: u64), align 16
            tmp = mem64[state + defs.State.src_path]
            if tmp == 0 then
                goto .done
            end
            if a1 == 0 then
                goto .done
            end
            s_fn := a0
            s_tbl := a1
            s_n := a2
            s_i = 0
            while s_i <u s_n do
                tmp := s_i
                tmp <<= 5
                tmp += s_tbl
                mem64[stack + frame.ent] = tmp
                a0 = mem32[tmp + codegen.SlotInfo.sym_id]
                if a0 == 0 then
                    goto .next
                end
                invoke sema.sym_ptr
                s_sym := r0

                // Declaration line from Sym.node_id -> AstNode.line
                a0 = mem32[s_sym + defs.Sym.node_id]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    tmp = mem32[r0 + defs.AstNode.line]
                else
                    tmp = 0
                end
                mem64[stack + frame.dline] = tmp

                // Byte size from SlotInfo.size
                tmp2 = mem64[stack + frame.ent]
                tmp = mem32[tmp2 + codegen.SlotInfo.size]
                mem64[stack + frame.bsz] = tmp

                // Flags: bit0=PARAM, bit1=MUT (not SFLG_READONLY), bit2=PROMOTED
                tmp = 0
                tmp2 = mem32[s_sym + defs.Sym.kind]
                if tmp2 == defs.SYMK_PARAM then
                    tmp |= 1
                end
                tmp2 = mem32[s_sym + defs.Sym.flags]
                tmp2 &= defs.SFLG_READONLY
                if tmp2 == 0 then
                    tmp |= 2
                end

                // Location kind / reg_or_slot / frame_off from SlotInfo.reg
                tmp2 = mem64[stack + frame.ent]
                a0 = mem32[tmp2 + codegen.SlotInfo.reg]
                if a0 <u codegen.GP_CALLEE_CNT then
                    // Promoted to abi.sK
                    tmp |= 4
                    mem64[stack + frame.flg] = tmp
                    tmp = 1
                    mem64[stack + frame.lkind] = tmp
                    mem64[stack + frame.rslot] = a0
                    tmp = 0
                    mem64[stack + frame.foff] = tmp
                elseif a0 <u codegen.GP_SLOT_LIMIT then
                    // Promoted to volatile GP arg reg (reg 5..10 -> arg index 0..5)
                    tmp |= 4
                    mem64[stack + frame.flg] = tmp
                    tmp = 2
                    mem64[stack + frame.lkind] = tmp
                    a0 -= codegen.GP_VOL_BASE
                    mem64[stack + frame.rslot] = a0
                    tmp = 0
                    mem64[stack + frame.foff] = tmp
                elseif a0 <u codegen.SLOT_STACK_LIM then
                    // Promoted to FP reg xmmK/sK (reg 11..14 -> K = 2..5)
                    tmp |= 4
                    mem64[stack + frame.flg] = tmp
                    tmp = 3
                    mem64[stack + frame.lkind] = tmp
                    a0 -= 9
                    mem64[stack + frame.rslot] = a0
                    tmp = 0
                    mem64[stack + frame.foff] = tmp
                else
                    // Stack-homed: [sp + frame_off]
                    mem64[stack + frame.flg] = tmp
                    tmp = 0
                    mem64[stack + frame.lkind] = tmp
                    mem64[stack + frame.rslot] = tmp
                    tmp = mem32[tmp2 + codegen.SlotInfo.frame_off]
                    mem64[stack + frame.foff] = tmp
                end

                // Emit `// @hydro-local <fn> <name> <type> <file> <line> <loc_kind> <reg_or_slot> <frame_off> <byte_size> <flags>\n`
                addr.near @a0, codegen.s_at_hlocal
                invoke hsys.out_cstr
                a0 := s_fn
                invoke emit_expr.sym_name
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[s_sym + defs.Sym.name_ptr]
                a1 = mem64[s_sym + defs.Sym.name_len]
                invoke hsys.out_bytes
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem32[s_sym + defs.Sym.type_id]
                invoke hydro_type_nospace
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[state + defs.State.src_base_ptr]
                if a0 == 0 then
                    a0 = mem64[state + defs.State.src_path]
                    invoke src_basename
                    a0 := r0
                end
                invoke hsys.out_cstr
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.dline]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.lkind]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.rslot]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.foff]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.bsz]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch
                a0 = mem64[stack + frame.flg]
                invoke hsys.out_u64
                invoke hsys.out_nl
            .next:
                s_i += 1
            end
        .done:
        end
        ret
    end

contract get_const_shift
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
get_const_shift:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0, s_np @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_INT_LIT then
                r0 = mem64[s_np + defs.AstNode.val]
                r1 = 1
            elseif kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                kind = mem32[r0 + defs.Sym.kind]
                if kind == defs.SYMK_CONST then
                    r0 = mem64[r0 + defs.Sym.val]
                    r1 = 1
                else
                    r0 = 0
                    r1 = 0
                end
            elseif kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_CONST then
                        r0 = mem64[s_np + defs.AstNode.val]
                        r1 = 1
                    else
                        r0 = 0
                        r1 = 0
                    end
                else
                    r0 = 0
                    r1 = 0
                end
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

contract shift_t0
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
shift_t0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_shr @ abi.s0, s_tid @ abi.s1, s_amt @ abi.s2, s_kind @ abi.s3, kind @ abi.t0, sz @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_shr := a0
            s_tid := a1
            s_amt := a2
            a0 := s_tid
            invoke repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            s_kind := kind
            sz = mem32[r0 + defs.TypeDesc.size]
            if sz == 0 then
                sz = 8
            end
            sz <<= 3
            sz -= 1
            s_amt &= sz
            if s_amt == 0 then
                goto .done
            end
            if s_shr == 0 then
                a0 := s_tid
                invoke is_u32_type
                if r0 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_shl
                    invoke hsys.out_cstr
                    a0 := s_amt
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                else
                    addr.near @a0, codegen.s_t0_shl
                    invoke hsys.out_cstr
                    a0 := s_amt
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 := s_tid
                    invoke normalize_t0
                end
            else
                if s_kind == defs.TY_INT then
                    addr.near @a0, codegen.s_t0_sar
                else
                    addr.near @a0, codegen.s_t0_shr
                end
                invoke hsys.out_cstr
                a0 := s_amt
                invoke hsys.out_u64
                invoke hsys.out_nl
            end
        .done:
        end
        ret
    end

// Pure portable masked barrel-shifter using ONLY t0 (value) and t1 (shift amount).
// var_shift_t0_t1(is_shr: arg0, type_id: arg1)
contract var_shift_t0_t1
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
var_shift_t0_t1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_shr @ abi.s0, s_tid @ abi.s1, s_stage @ abi.s2, s_opstr @ abi.s3
        let kind @ abi.t0, sz @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_shr := a0
            s_tid := a1

            // For right shifts, ensure upper bits of t0 are zero/sign-extended for sub-64-bit types
            // (u32 uses 32-bit shr/lsrv directly, so pre-shift zext32 is redundant)
            if s_shr ~= 0 then
                a0 := s_tid
                invoke is_u32_type
                if r0 == 0 then
                    a0 := s_tid
                    invoke normalize_t0
                end
            end

            a0 := s_tid
            invoke repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            sz = mem32[r0 + defs.TypeDesc.size]
            s_stage := sz
            s_opstr := kind

            if s_stage == 1 then
                addr.near @a0, codegen.s_t1_and_7
                invoke hsys.out_cstr
            elseif s_stage == 2 then
                addr.near @a0, codegen.s_t1_and_15
                invoke hsys.out_cstr
            end

            if s_stage == 8 then
                if s_shr == 0 then
                    addr.near @a0, codegen.s_vsh_shl64
                elseif s_opstr == defs.TY_INT then
                    addr.near @a0, codegen.s_vsh_sar64
                else
                    addr.near @a0, codegen.s_vsh_shr64
                end
                invoke hsys.out_cstr
            else
                if s_shr == 0 then
                    addr.near @a0, codegen.s_vsh_shl32
                    invoke hsys.out_cstr
                elseif s_opstr == defs.TY_INT then
                    if s_stage == 4 then
                        addr.near @a0, codegen.s_t1_and_31
                        invoke hsys.out_cstr
                    end
                    addr.near @a0, codegen.s_vsh_sar64
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_vsh_shr32
                    invoke hsys.out_cstr
                end
            end

            if s_shr == 0 then
                a0 := s_tid
                invoke is_u32_type
                if r0 == 0 then
                    a0 := s_tid
                    invoke normalize_t0
                end
            end
        end
        ret
    end

// ---- Tier-1 Per-Function Slot Analysis Pass (O(AST), deterministic) ----

// record_slot_decl(sym_id: arg0, tbl: arg1, cap: arg2, init_weight: arg3) -> ret0 = SlotInfo* or 0
contract record_slot_decl
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
record_slot_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let s_sym @ abi.s0, s_tbl @ abi.s1, s_cap @ abi.s2, s_w @ abi.s3, s_ent @ abi.s4
		let tmp @ abi.t0, tmp2 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym_id: u64), align 16
			s_ent = 0
			if a0 == 0 then
				goto .done
			end
			mem64[stack + frame.sym_id] = a0
			s_tbl := a1
			s_cap := a2
			s_w := a3
			invoke sema.sym_ptr
			s_sym := r0
			tmp = mem32[s_sym + defs.Sym.slot]
			if tmp >=u s_cap then
				goto .done
			end
			tmp <<= 5
			tmp += s_tbl
			s_ent := tmp

			tmp = mem64[stack + frame.sym_id]
			mem32[s_ent + codegen.SlotInfo.sym_id] = tmp

			a0 = mem32[s_sym + defs.Sym.type_id]
			invoke repr_type
			tmp = mem32[r0 + defs.TypeDesc.size]
			mem32[s_ent + codegen.SlotInfo.size] = tmp

			tmp2 = mem32[r0 + defs.TypeDesc.kind]
			if tmp2 == defs.TY_STRUCT then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_NONSCALAR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_ARRAY then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_NONSCALAR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_VEC then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_NONSCALAR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp >u 8 then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_NONSCALAR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp == 0 then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_NONSCALAR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_FLOAT then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_FLOAT
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			elseif tmp2 == defs.TY_INT then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_SIGNED
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			end

			tmp = mem32[s_sym + defs.Sym.flags]
            movi @tmp2, defs.SFLG_REG_LOCAL
            tmp2 &= tmp
            if tmp2 ~= 0 then
                tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
                tmp2 |= codegen.SLOT_FLG_REG
                mem32[s_ent + codegen.SlotInfo.flags] = tmp2
            end
			tmp &= defs.SFLG_ADDR_TAKEN
			if tmp ~= 0 then
				tmp2 = mem32[s_ent + codegen.SlotInfo.flags]
				tmp2 |= codegen.SLOT_FLG_ADDR
				mem32[s_ent + codegen.SlotInfo.flags] = tmp2
			end

			tmp = mem32[s_ent + codegen.SlotInfo.score]
			tmp += s_w
			movi @tmp2, 0x7fffffff
			if tmp >u tmp2 then
				tmp := tmp2
			end
			mem32[s_ent + codegen.SlotInfo.score] = tmp
		.done:
			r0 := s_ent
		end
		ret
	end

// Reserve explicit locals before ordinary promotion; return the used callee mask, or -1.
contract reserve_reg_locals
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
reserve_reg_locals:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let table @ abi.s0, count @ abi.s1, pinned @ abi.s2, index @ abi.s3, used @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(candidate: u64, bit: u64), align 16
			table = a0
			count = a1
			pinned = a2
			used = 0
			index = 0
		.scan:
			if index >=u count then
				r0 = used
				goto .done
			end
			tmp = index
			tmp <<= 5
			tmp += table
			other = mem32[tmp + codegen.SlotInfo.flags]
			other &= codegen.SLOT_FLG_REG
			if other == 0 then
				goto .next
			end
			other = 0
			mem64[stack + frame.candidate] = other
			other = 1
			mem64[stack + frame.bit] = other
		.try:
			other = mem64[stack + frame.candidate]
			if other >=u codegen.GP_CALLEE_CNT then
				r0 = -1
				goto .done
			end
			tmp = mem64[stack + frame.bit]
			other = pinned
			other &= tmp
			if other ~= 0 then
				goto .candidate
			end
			a0 = mem64[stack + frame.candidate]
			tmp = index
			tmp <<= 5
			tmp += table
			a1 = mem32[tmp + codegen.SlotInfo.first_pos]
			a2 = mem32[tmp + codegen.SlotInfo.last_pos]
			a3 = table
			a4 = count
			invoke color_reg_conflicts
			if r0 ~= 0 then
				goto .candidate
			end
			tmp = index
			tmp <<= 5
			tmp += table
			other = mem64[stack + frame.candidate]
			mem32[tmp + codegen.SlotInfo.reg] = other
			other = mem64[stack + frame.bit]
			used |= other
			goto .next
		.candidate:
			other = mem64[stack + frame.candidate]
			other += 1
			mem64[stack + frame.candidate] = other
			other = mem64[stack + frame.bit]
			other <<= 1
			mem64[stack + frame.bit] = other
			goto .try
		.next:
			index += 1
			goto .scan
		.done:
		end
		ret
	end

// mark_addr_taken(expr_id: arg0, tbl: arg1, cap: arg2)
contract mark_addr_taken
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
mark_addr_taken:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_np @ abi.s0, s_tbl @ abi.s1, s_cap @ abi.s2, s_base @ abi.s3
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                goto .done
            end
            s_tbl := a1
            s_cap := a2
            invoke parser.node_ptr
            s_np := r0
            tmp = mem32[s_np + defs.AstNode.kind]
            if tmp == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.kind]
                    if tmp == defs.SYMK_LOCAL then
                        tmp2 = mem32[r0 + defs.Sym.slot]
                        if tmp2 <u s_cap then
                            tmp2 <<= 5
                            tmp2 += s_tbl
                            tmp = mem32[tmp2 + codegen.SlotInfo.flags]
                            tmp |= codegen.SLOT_FLG_ADDR
                            mem32[tmp2 + codegen.SlotInfo.flags] = tmp
                        end
                    elseif tmp == defs.SYMK_PARAM then
                        tmp2 = mem32[r0 + defs.Sym.slot]
                        if tmp2 <u s_cap then
                            tmp2 <<= 5
                            tmp2 += s_tbl
                            tmp = mem32[tmp2 + codegen.SlotInfo.flags]
                            tmp |= codegen.SLOT_FLG_ADDR
                            mem32[tmp2 + codegen.SlotInfo.flags] = tmp
                        end
                    end
                end
            elseif tmp == defs.NK_FIELD then
                s_base = mem32[s_np + defs.AstNode.a]
                if s_base ~= 0 then
                    a0 := s_base
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke repr_type
                    tmp = mem32[r0 + defs.TypeDesc.kind]
                    if tmp ~= defs.TY_PTR then
                        if tmp ~= defs.TY_CONST_PTR then
                            a0 := s_base
                            a1 := s_tbl
                            a2 := s_cap
                            invoke mark_addr_taken
                        end
                    end
                end
            elseif tmp == defs.NK_INDEX then
                s_base = mem32[s_np + defs.AstNode.a]
                if s_base ~= 0 then
                    a0 := s_base
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke repr_type
                    tmp = mem32[r0 + defs.TypeDesc.kind]
                    if tmp ~= defs.TY_PTR then
                        if tmp ~= defs.TY_CONST_PTR then
                            a0 := s_base
                            a1 := s_tbl
                            a2 := s_cap
                            invoke mark_addr_taken
                        end
                    end
                end
            end
        .done:
        end
        ret
    end

// analyze_slots(node_id: arg0, tbl: arg1, cap: arg2, weight: arg3, ctx: arg4)
contract analyze_slots
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
analyze_slots:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let s_np @ abi.s0, s_tbl @ abi.s1, s_cap @ abi.s2, s_w @ abi.s3, s_cur @ abi.s4
		let kind @ abi.t0, tmp @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lw: u64, ctx: u64, enter_tick: u64, for_ent: u64), align 16
			if a0 == 0 then
				goto .done
			end
			s_tbl := a1
			s_cap := a2
			s_w := a3
			mem64[stack + frame.ctx] = a4
			invoke parser.node_ptr
			s_np := r0
			kind = mem32[s_np + defs.AstNode.kind]

			if kind == defs.NK_BLOCK then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				goto .done
			end

			// Rule B: NK_LOCAL — visit initializer FIRST, then declare local at ++ctx.tick
			if kind == defs.NK_LOCAL then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				a0 = mem32[s_np + defs.AstNode.d]
				tmp = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				if tmp ~= 0 then
					a3 := s_w
				else
					a3 = 0
				end
				invoke record_slot_decl
				if r0 ~= 0 then
					a1 = mem64[stack + frame.ctx]
					tmp = mem64[a1 + codegen.SlotCtx.tick]
					tmp += 1
					mem64[a1 + codegen.SlotCtx.tick] = tmp
					mem32[r0 + codegen.SlotInfo.first_pos] = tmp
					mem32[r0 + codegen.SlotInfo.last_pos] = tmp
				end
				goto .done
			end

			// Rule C: NK_LOCAL2 — visit RHS first, then ++ctx.tick ONCE for BOTH target slots
			if kind == defs.NK_LOCAL2 then
				a0 = mem32[s_np + defs.AstNode.b]
				if a0 ~= 0 then
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				a1 = mem64[stack + frame.ctx]
				s_cur = mem64[a1 + codegen.SlotCtx.tick]
				s_cur += 1
				mem64[a1 + codegen.SlotCtx.tick] = s_cur
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					invoke record_slot_decl
					if r0 ~= 0 then
						mem32[r0 + codegen.SlotInfo.first_pos] = s_cur
						mem32[r0 + codegen.SlotInfo.last_pos] = s_cur
					end
				end
				a0 = mem32[s_np + defs.AstNode.c]
				if a0 ~= 0 then
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.d]
					if a0 ~= 0 then
						a1 := s_tbl
						a2 := s_cap
						a3 := s_w
						invoke record_slot_decl
						if r0 ~= 0 then
							mem32[r0 + codegen.SlotInfo.first_pos] = s_cur
							mem32[r0 + codegen.SlotInfo.last_pos] = s_cur
						end
					end
				end
				goto .done
			end

			if kind == defs.NK_ASSIGN then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				// Compound assignment both reads and writes LHS
				tmp = mem32[s_np + defs.AstNode.op]
				if tmp ~= defs.TK_EQ then
					a0 = mem32[s_np + defs.AstNode.a]
					invoke parser.node_ptr
					kind = mem32[r0 + defs.AstNode.kind]
					if kind == defs.NK_IDENT then
						a0 = mem32[s_np + defs.AstNode.a]
						a1 := s_tbl
						a2 := s_cap
						a3 := s_w
						a4 = mem64[stack + frame.ctx]
						invoke analyze_slots
					end
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_IF then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			// Rule E: NK_WHILE — enter_tick, visit cond & body, exit_tick, post-order loop extension
			if kind == defs.NK_WHILE then
				tmp := s_w
				tmp <<= 2
				if tmp >u 64 then
					tmp = 64
				end
				mem64[stack + frame.lw] = tmp
				a1 = mem64[stack + frame.ctx]
				tmp = mem64[a1 + codegen.SlotCtx.tick]
				tmp += 1
				mem64[a1 + codegen.SlotCtx.tick] = tmp
				mem64[stack + frame.enter_tick] = tmp
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 = mem64[stack + frame.lw]
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 = mem64[stack + frame.lw]
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a1 = mem64[stack + frame.ctx]
				s_cur = mem64[a1 + codegen.SlotCtx.tick]
				s_cur += 1
				mem64[a1 + codegen.SlotCtx.tick] = s_cur
				goto .loop_extend
			end

			// Rule D: NK_FOR_RANGE — enter_tick, visit lo, declare i BEFORE hi, visit hi & body, exit_tick, force i.last_pos, loop extension
			if kind == defs.NK_FOR_RANGE then
				tmp := s_w
				tmp <<= 2
				if tmp >u 64 then
					tmp = 64
				end
				mem64[stack + frame.lw] = tmp
				a1 = mem64[stack + frame.ctx]
				tmp = mem64[a1 + codegen.SlotCtx.tick]
				tmp += 1
				mem64[a1 + codegen.SlotCtx.tick] = tmp
				mem64[stack + frame.enter_tick] = tmp
				tmp = 0
				mem64[stack + frame.for_ent] = tmp
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					a1 := s_tbl
					a2 := s_cap
					a3 = mem64[stack + frame.lw]
					a3 <<= 1
					invoke record_slot_decl
					mem64[stack + frame.for_ent] = r0
					if r0 ~= 0 then
						a1 = mem64[stack + frame.ctx]
						tmp = mem64[a1 + codegen.SlotCtx.tick]
						tmp += 1
						mem64[a1 + codegen.SlotCtx.tick] = tmp
						mem32[r0 + codegen.SlotInfo.first_pos] = tmp
						mem32[r0 + codegen.SlotInfo.last_pos] = tmp
					end
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_tbl
				a2 := s_cap
				a3 = mem64[stack + frame.lw]
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a1 = mem64[stack + frame.ctx]
				s_cur = mem64[a1 + codegen.SlotCtx.tick]
				s_cur += 1
				mem64[a1 + codegen.SlotCtx.tick] = s_cur
				a0 = mem64[stack + frame.for_ent]
				if a0 ~= 0 then
					tmp = mem32[a0 + codegen.SlotInfo.last_pos]
					if tmp <u s_cur then
						mem32[a0 + codegen.SlotInfo.last_pos] = s_cur
					end
				end
			.loop_extend:
				a0 = 0
				a1 = mem64[stack + frame.enter_tick]
				while a0 <u s_cap do
					tmp := a0
					tmp <<= 5
					tmp += s_tbl
					kind = mem32[tmp + codegen.SlotInfo.first_pos]
					if kind <u a1 then
						kind = mem32[tmp + codegen.SlotInfo.last_pos]
						if kind >=u a1 then
							if kind <u s_cur then
								mem32[tmp + codegen.SlotInfo.last_pos] = s_cur
							end
						end
					end
					a0 += 1
				end
				goto .done
			end

			if kind == defs.NK_RETURN then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_MATCH then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.b]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_CONST_IF then
				tmp = mem64[s_np + defs.AstNode.val]
				if tmp == 1 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				elseif tmp == 2 then
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				goto .done
			end

			if kind == defs.NK_CONST_FOR then
				s_cur = mem32[s_np + defs.AstNode.d]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				goto .done
			end

			// Rule F: NK_DEFER — increment ctx.in_defer around body
			if kind == defs.NK_DEFER then
				a4 = mem64[stack + frame.ctx]
				tmp = mem64[a4 + codegen.SlotCtx.in_defer]
				tmp += 1
				mem64[a4 + codegen.SlotCtx.in_defer] = tmp
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				invoke analyze_slots
				a4 = mem64[stack + frame.ctx]
				tmp = mem64[a4 + codegen.SlotCtx.in_defer]
				tmp -= 1
				mem64[a4 + codegen.SlotCtx.in_defer] = tmp
				goto .done
			end

			if kind == defs.NK_EXPR_STMT then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			// Rule G: NK_IDENT — saturating score + tick + first_pos/last_pos (in_defer => 0xffffffff)
			if kind == defs.NK_IDENT then
				a0 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					kind = mem32[r0 + defs.Sym.kind]
					if kind == defs.SYMK_LOCAL then
						goto .ident_slot
					elseif kind == defs.SYMK_PARAM then
					.ident_slot:
						tmp = mem32[r0 + defs.Sym.slot]
						if tmp <u s_cap then
							tmp <<= 5
							tmp += s_tbl
							// Read Sym.flags BEFORE clobbering a0 (shares x0 with r0 on aapcs64!)
							kind = mem32[r0 + defs.Sym.flags]
							kind &= defs.SFLG_ADDR_TAKEN
							if kind ~= 0 then
								kind = mem32[tmp + codegen.SlotInfo.flags]
								kind |= codegen.SLOT_FLG_ADDR
								mem32[tmp + codegen.SlotInfo.flags] = kind
							end
							// Saturating u32 score update
							kind = mem32[tmp + codegen.SlotInfo.score]
							kind += s_w
							movi @a0, 0x7fffffff
							if kind >u a0 then
								kind := a0
							end
							mem32[tmp + codegen.SlotInfo.score] = kind
							// Advance tick and update [first_pos, last_pos]
							a1 = mem64[stack + frame.ctx]
							a0 = mem64[a1 + codegen.SlotCtx.tick]
							a0 += 1
							mem64[a1 + codegen.SlotCtx.tick] = a0
							movi @a2, 0xffffffff
							kind = mem32[tmp + codegen.SlotInfo.first_pos]
							if kind == a2 then
								mem32[tmp + codegen.SlotInfo.first_pos] = a0
							end
							a3 = mem64[a1 + codegen.SlotCtx.in_defer]
							if a3 ~= 0 then
								mem32[tmp + codegen.SlotInfo.last_pos] = a2
							else
								kind = mem32[tmp + codegen.SlotInfo.last_pos]
								if kind <u a0 then
									mem32[tmp + codegen.SlotInfo.last_pos] = a0
								end
							end
						end
					end
				end
				goto .done
			end

			if kind == defs.NK_ASM_TARGET then
				goto .asm_bindings
			elseif kind == defs.NK_ASM_PORTABLE then
			.asm_bindings:
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				goto .done
			end

			if kind == defs.NK_UNARY then
				tmp = mem32[s_np + defs.AstNode.op]
				if tmp == defs.OP_ADDR then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_tbl
					a2 := s_cap
					invoke mark_addr_taken
				end
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_BINARY then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_CAST then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_FIELD then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_SUBSPAN then
				a0 = mem32[s_np + defs.AstNode.c]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .both_operands
			elseif kind == defs.NK_SPAN_CTOR then
				goto .both_operands
			elseif kind == defs.NK_INDEX then
			.both_operands:
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tbl
				a2 := s_cap
				a3 := s_w
				a4 = mem64[stack + frame.ctx]
				invoke analyze_slots
				goto .done
			end

			if kind == defs.NK_CALL then
				kind = mem32[s_np + defs.AstNode.flags]
				movi @s_cur, defs.NFLG_INDIRECT_CALL
				kind &= s_cur
				if kind ~= 0 then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
				end
				s_cur = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				goto .done
			end

			if kind == defs.NK_RECORD_LIT then
				s_cur = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.a]
					a1 := s_tbl
					a2 := s_cap
					a3 := s_w
					a4 = mem64[stack + frame.ctx]
					invoke analyze_slots
					a0 := s_cur
					invoke parser.node_ptr
					s_cur = mem32[r0 + defs.AstNode.next]
				end
				goto .done
			end
		.done:
		end
		ret
	end

