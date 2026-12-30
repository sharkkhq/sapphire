// tools/hydro/emit_stmt.asm — Record literal direct-destination emitter and statement emitter
// ---- Record Literal Direct-Destination Emitter ----
// record_init(rec_id: arg0, depth: arg1)
// Precondition: destination base address is already stored in frame.e<depth>.
contract record_init
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
record_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_np @ abi.s0, s_depth @ abi.s1, s_cur @ abi.s2, s_fp @ abi.s3, s_sz @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, lbl: u64, vnode: u64), align 16
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0

            // Optional inline zero-fill of entire sizeof(T) when `..0` is present
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_ZERO_REST
            if tmp ~= 0 then
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_sz = mem32[r0 + defs.TypeDesc.size]
                if s_sz ~= 0 then
                    if s_sz <=u 64 then
                        // Unrolled inline zero stores (zero branches, zero memset call)
                        addr.near @a0, codegen.s_t0_zero
                        invoke hsys.out_cstr
                        a0 := s_depth
                        invoke emit_slots.emit_reload_t1_e

                        tmp = 0
                        mem64[stack + frame.off] = tmp
                    .z_u64:
                        tmp = mem64[stack + frame.off]
                        tmp2 := tmp
                        tmp2 += 8
                        if tmp2 <=u s_sz then
                            if tmp == 0 then
                                addr.near @a0, codegen.s_st_64
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_st64_off
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_spill_e_end
                                invoke hsys.out_cstr
                            end
                            tmp = mem64[stack + frame.off]
                            tmp += 8
                            mem64[stack + frame.off] = tmp
                            goto .z_u64
                        end
                        tmp = mem64[stack + frame.off]
                        tmp2 := tmp
                        tmp2 += 4
                        if tmp2 <=u s_sz then
                            if tmp == 0 then
                                addr.near @a0, codegen.s_st_32
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_st32_off
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_spill_e_end
                                invoke hsys.out_cstr
                            end
                            tmp = mem64[stack + frame.off]
                            tmp += 4
                            mem64[stack + frame.off] = tmp
                        end
                        tmp = mem64[stack + frame.off]
                        tmp2 := tmp
                        tmp2 += 2
                        if tmp2 <=u s_sz then
                            if tmp == 0 then
                                addr.near @a0, codegen.s_st_16
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_st16_off
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_spill_e_end
                                invoke hsys.out_cstr
                            end
                            tmp = mem64[stack + frame.off]
                            tmp += 2
                            mem64[stack + frame.off] = tmp
                        end
                        tmp = mem64[stack + frame.off]
                        tmp2 := tmp
                        tmp2 += 1
                        if tmp2 <=u s_sz then
                            if tmp == 0 then
                                addr.near @a0, codegen.s_st_8
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_st8_off
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_spill_e_end
                                invoke hsys.out_cstr
                            end
                        end
                    else
                        // Inline zeroing loop for large structs (> 64 bytes)
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl] = r0
                        addr.near @a0, codegen.s_a0_zero
                        invoke hsys.out_cstr
                        a0 := s_depth
                        invoke emit_slots.emit_reload_t0_e
                        a0 := s_sz
                        invoke emit_slots.load_imm_t1
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_zloop_body
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_end_nl
                        invoke hsys.out_cstr
                        // Tail bytes if s_sz & 7 ~= 0
                        tmp := s_sz
                        tmp &= 4
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_zloop_tail4
                            invoke hsys.out_cstr
                        end
                        tmp := s_sz
                        tmp &= 2
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_zloop_tail2
                            invoke hsys.out_cstr
                        end
                        tmp := s_sz
                        tmp &= 1
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_zloop_tail1
                            invoke hsys.out_cstr
                        end
                    end
                end
            end

            // Store each named field in source order
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_fp := r0
                a0 = mem32[s_fp + defs.AstNode.a]
                mem64[stack + frame.vnode] = a0
                invoke parser.node_ptr
                tmp = mem32[r0 + defs.AstNode.kind]
                if tmp == defs.NK_RECORD_LIT then
                    // Nested record literal: base + field_off -> frame.e<depth+1>
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t0_e
                    s_sz = mem64[s_fp + defs.AstNode.val]
                    if s_sz ~= 0 then
                        tmp = 4095
                        if s_sz <=u tmp then
                            addr.near @a0, codegen.s_t0_add_imm
                            invoke hsys.out_cstr
                            a0 := s_sz
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                        else
                            a0 := s_sz
                            invoke emit_slots.load_imm_t1
                            addr.near @a0, codegen.s_t0_add_t1
                            invoke hsys.out_cstr
                        end
                    end
                    a0 := s_depth
                    a0 += 1
                    invoke emit_slots.emit_spill_e_t0
                    a0 = mem64[stack + frame.vnode]
                    a1 := s_depth
                    a1 += 1
                    invoke record_init
                else
                    // Scalar/pointer/enum or TY_VEC field
                    a0 = mem32[s_fp + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.vnode]
                        a1 := s_depth
                        a1 += 1
                        a2 = 0
                        invoke emit_vec.vec_expr
                        a0 := s_depth
                        invoke emit_slots.emit_reload_t1_e
                        s_sz = mem64[s_fp + defs.AstNode.val]
                        if s_sz ~= 0 then
                            tmp = 4095
                            if s_sz <=u tmp then
                                addr.near @a0, codegen.s_t1_add_imm
                                invoke hsys.out_cstr
                                a0 := s_sz
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            else
                                addr.near @a0, codegen.s_movi_a0
                                invoke hsys.out_cstr
                                a0 := s_sz
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                addr.near @a0, codegen.s_t1_add_a0
                                invoke hsys.out_cstr
                            end
                        end
                        a0 = mem32[s_fp + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        a0 := r0
                        invoke emit_vec.storage_lanes
                        a2 := r0
                        a0 = 0
                        a1 = 1
                        invoke emit_vec.emit_vec_store_ptr
                    else
                    a0 = mem64[stack + frame.vnode]
                    a1 := s_depth
                    a1 += 1
                    invoke emit_expr.expr
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e
                    s_sz = mem64[s_fp + defs.AstNode.val]
                    if s_sz ~= 0 then
                        tmp = 4095
                        if s_sz <=u tmp then
                            addr.near @a0, codegen.s_t1_add_imm
                            invoke hsys.out_cstr
                            a0 := s_sz
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                        else
                            addr.near @a0, codegen.s_movi_a0
                            invoke hsys.out_cstr
                            a0 := s_sz
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            addr.near @a0, codegen.s_t1_add_a0
                            invoke hsys.out_cstr
                        end
                    end
                    a0 = mem32[s_fp + defs.AstNode.type_id]
                    invoke emit_slots.store_typed_t1_t0
                    end
                end
                s_cur = mem32[s_fp + defs.AstNode.next]
            end
        end
        ret
    end

// ---- Statement Emitter: stmt(node_id, depth, is_tail) ----

// emit_loop_proves(body_blk_id: arg0): emit leading // prove: invariant & // prove: decreases before loop header
contract emit_loop_proves
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_loop_proves:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_fn @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                goto .ret
            end
            invoke parser.node_ptr
            s_cur = mem32[r0 + defs.AstNode.a]
            s_fn = 0
            a0 = mem64[state + defs.State.cur_fn_node]
            if a0 ~= 0 then
                invoke parser.node_ptr
                s_fn := r0
            end
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                t0 = mem32[r0 + defs.AstNode.kind]
                if t0 ~= defs.NK_FN_CONTRACT then
                    break
                end
                t1 = mem32[r0 + defs.AstNode.op]
                if t1 == defs.FNC_INVARIANT then
                    addr.near @a0, codegen.s_prove_inv
                    invoke hsys.out_cstr
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_fn
                    a2 = 1
                    invoke codegen.emit_spec_expr
                    invoke hsys.out_nl
                elseif t1 == defs.FNC_DECREASES then
                    addr.near @a0, codegen.s_prove_dec
                    invoke hsys.out_cstr
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_fn
                    a2 = 1
                    invoke codegen.emit_spec_expr
                    invoke hsys.out_nl
                else
                    break
                end
                a0 := s_cur
                invoke parser.node_ptr
                s_cur = mem32[r0 + defs.AstNode.next]
            end
        .ret:
        end
        ret
    end

contract emit_defers_down_to
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_defers_down_to:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_tgt @ abi.s0, s_depth @ abi.s1, s_saved @ abi.s2, s_i @ abi.s3, t0 @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_tgt := a0
            s_depth := a1
            s_saved = mem64[state + defs.State.defer_cnt]
            s_i := s_saved
            while s_i >u s_tgt do
                s_i -= 1
                mem64[state + defs.State.defer_cnt] = s_i
                t0 = mem64[state + defs.State.defer_nodes]
                a0 = mem32[t0 + s_i * 4]
                a1 := s_depth
                a2 = 0
                invoke stmt
            end
            mem64[state + defs.State.defer_cnt] = s_saved
        end
        ret
    end

contract store_span
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
store_span:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, slot @ abi.s0
		frame save abi.lr, abi.s0, align 16
			slot := a2
			if a0 ~= 0 then
				invoke emit_expr.expr
			else
				addr.near @a0, codegen.s_span_zero
				invoke hsys.out_cstr
			end
			a0 := slot
			invoke sema.sym_ptr
			slot = mem32[r0 + defs.Sym.slot]
			a0 := slot
			invoke emit_slots.store_slot_t0
			addr.near @a0, codegen.s_st_l
			invoke hsys.out_cstr
			a0 := slot
			invoke hsys.out_u64
			addr.near @a0, codegen.s_span_length
			invoke hsys.out_cstr
		end
		ret
	end

contract stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_aux @ abi.s2, s_aux2 @ abi.s3, s_aux3 @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_brk: u64, old_cnt: u64, lbl_h: u64, lbl_c: u64, lbl_e: u64, is_tail: u64, rk: u64, rv: u64, old_dc: u64, old_dlb: u64), align 16
            if a0 == 0 then
                goto .done
            end
            s_depth := a1
            mem64[stack + frame.is_tail] = a2
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_FN_CONTRACT then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.FNC_ASSUME then
                    addr.near @a0, codegen.s_prove_assume
                    invoke hsys.out_cstr
                    a0 = mem64[state + defs.State.cur_fn_node]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        a1 := r0
                    else
                        a1 = 0
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a2 = 1
                    invoke codegen.emit_spec_expr
                    invoke hsys.out_nl
                end
                goto .done
            end
            if kind == defs.NK_BLOCK then
                op = mem64[state + defs.State.defer_cnt]
                mem64[stack + frame.old_dc] = op
                s_aux = mem32[s_np + defs.AstNode.a]
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    a1 := s_depth
                    if s_aux2 == 0 then
                        a2 = mem64[stack + frame.is_tail]
                    else
                        a2 = 0
                    end
                    invoke stmt
                    s_aux := s_aux2
                end
                op = mem64[stack + frame.old_dc]
                kind = mem64[state + defs.State.defer_cnt]
                if kind >u op then
                    a0 := op
                    a1 := s_depth
                    invoke emit_defers_down_to
                    op = mem64[stack + frame.old_dc]
                    mem64[state + defs.State.defer_cnt] = op
                end
                goto .done
            end

            if kind == defs.NK_DEFER then
                s_aux = mem64[state + defs.State.defer_cnt]
                s_aux2 = mem64[state + defs.State.defer_cap]
                if s_aux >=u s_aux2 then
                    if s_aux2 == 0 then
                        s_aux2 = 64
                    else
                        s_aux2 <<= 1
                    end
                    a0 := s_aux2
                    a0 <<= 2
                    invoke hsys.alloc
                    s_aux3 := r0
                    op = mem64[state + defs.State.defer_nodes]
                    if op ~= 0 then
                        kind = 0
                        while kind <u s_aux do
                            a0 = mem32[op + kind * 4]
                            mem32[s_aux3 + kind * 4] = a0:32
                            kind += 1
                        end
                    end
                    mem64[state + defs.State.defer_nodes] = s_aux3
                    mem64[state + defs.State.defer_cap] = s_aux2
                end
                op = mem64[state + defs.State.defer_nodes]
                kind = mem32[s_np + defs.AstNode.a]
                mem32[op + s_aux * 4] = kind:32
                s_aux += 1
                mem64[state + defs.State.defer_cnt] = s_aux
                goto .done
            end

            if kind ~= defs.NK_CONST_IF then
                if kind ~= defs.NK_CONST_FOR then
                    a0 = mem32[s_np + defs.AstNode.line]
                    a1 = 1
                    invoke emit_slots.emit_loc
                    kind = mem32[s_np + defs.AstNode.kind]
                end
            end

            if kind == defs.NK_LOCAL then
				a0 = mem32[s_np + defs.AstNode.type_id]
				invoke emit_slots.is_span
				if r0 ~= 0 then
					a0 = mem32[s_np + defs.AstNode.b]
					a1 := s_depth
					a2 = mem32[s_np + defs.AstNode.d]
					invoke store_span
					goto .done
				end
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.b]
                    if s_aux ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                    else
                        addr.near @a0, codegen.s_t0_zero
                        invoke hsys.out_cstr
                    end
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke emit_inline.emit_inl_store_t0
                    goto .done
                end
                s_aux = mem32[s_np + defs.AstNode.b]
                if s_aux ~= 0 then
                    a0 := s_aux
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.kind]
                    if kind == defs.NK_RECORD_LIT then
                        a0 = mem32[s_np + defs.AstNode.d]
                        invoke sema.sym_ptr
                        s_aux2 = mem32[r0 + defs.Sym.slot]
                        addr.near @a0, codegen.s_addr_l
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 := s_depth
                        invoke emit_slots.emit_spill_e_t0
                        a0 := s_aux
                        a1 := s_depth
                        invoke record_init
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    mem64[stack + frame.lbl_h] = r0
                    // #164: Fixed SIMD vector local initialization via vec_expr
                    a0 = mem32[r0 + defs.Sym.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 = 0
                        invoke emit_vec.vec_expr
                        addr.near @a0, codegen.s_addr_t1_l
                        invoke hsys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke emit_slots.repr_type
                        a0 := r0
                        invoke emit_vec.storage_lanes
                        a2 := r0
                        a0 = 0
                        a1 = 1
                        invoke emit_vec.emit_vec_store_ptr
                        goto .done
                    end
                    r0 = mem64[stack + frame.lbl_h]
                    // #158: Zero-bounce float local initialization via fp_expr
                    op = mem32[r0 + defs.Sym.type_id]
                    if op == defs.TY_ID_F32 then
                        goto .loc_fp
                    elseif op == defs.TY_ID_F64 then
                    .loc_fp:
                        a0 = mem32[r0 + defs.Sym.slot]
                        mem64[stack + frame.rv] = a0
                        invoke emit_slots.get_slot_reg
                        if r0 >=u codegen.FP_SLOT_BASE then
                            if r0 <u codegen.SLOT_STACK_LIM then
                                mem64[stack + frame.rk] = r0
                                a0 := s_aux
                                a1 := s_depth
                                a2 = 0
                                invoke emit_expr.fp_expr
                                a0 = mem64[stack + frame.rk]
                                a0 -= 9
                                a1 = 0
                                op = mem64[stack + frame.lbl_h]
                                op = mem32[op + defs.Sym.type_id]
                                if op == defs.TY_ID_F32 then
                                    a2 = 1
                                else
                                    a2 = 0
                                end
                                invoke emit_slots.emit_fp_mov
                                goto .done
                            else
                                a0 := s_aux
                                a1 := s_depth
                                a2 = 0
                                invoke emit_expr.fp_expr
                                addr.near @a0, codegen.s_addr_t1_l
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = 0
                                a1 = 1
                                op = mem64[stack + frame.lbl_h]
                                op = mem32[op + defs.Sym.type_id]
                                if op == defs.TY_ID_F32 then
                                    a2 = 1
                                else
                                    a2 = 0
                                end
                                a3 = codegen.REG_SEL_T1
                                a4 = -1
                                invoke emit_slots.emit_fp_mem
                                goto .done
                            end
                        end
                    end
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke emit_slots.get_slot_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        a2 := r0
                        a0 := s_aux
                        op = mem64[stack + frame.lbl_h]
                        a1 = mem32[op + defs.Sym.type_id]
                        invoke emit_slots.store_simple_rs
                        if r0 ~= 0 then
                            goto .done
                        end
                    end
                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.expr
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_STRUCT then
                        goto .loc_copy_agg
                    elseif kind == defs.TY_ARRAY then
                    .loc_copy_agg:
                        addr.near @a0, codegen.s_addr_t1_l
                        invoke hsys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke emit_slots.copy_agg_t1_t0
                    else
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke emit_slots.store_slot_t0
                    end
                end
                goto .done
            end

            if kind == defs.NK_LOCAL2 then
                s_aux = mem32[s_np + defs.AstNode.b]
                if s_aux ~= 0 then
                    a0 := s_aux
                    invoke parser.node_ptr
                    op = mem32[r0 + defs.AstNode.op]
                    if op ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.emit_intrinsic
                    else
                        a0 := s_aux
                        a1 := s_depth
                        a2 = 0
                        invoke emit_expr.call_raw
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    mem64[stack + frame.lbl_h] = r0
                    a0 = mem32[r0 + defs.Sym.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    op = mem32[r0 + defs.TypeDesc.size]
                    if kind == defs.TY_INT then
                        goto .loc2_norm0
                    elseif kind == defs.TY_UINT then
                        goto .loc2_norm0
                    elseif kind == defs.TY_ENUM then
                    .loc2_norm0:
                        if op <u 8 then
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke emit_slots.is_u32_type
                            if r0 ~= 0 then
                                addr.near @a0, codegen.s_t0_32_mov_r0
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_t0_mov_r0
                                invoke hsys.out_cstr
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.normalize_t0
                            end
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke emit_slots.store_slot_t0
                            goto .loc2_second
                        end
                    end
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke emit_slots.store_slot_r0
                end
            .loc2_second:
                a0 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sema.sym_ptr
                        mem64[stack + frame.lbl_h] = r0
                        a0 = mem32[r0 + defs.Sym.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        op = mem32[r0 + defs.TypeDesc.size]
                        if kind == defs.TY_INT then
                            goto .loc2_norm1
                        elseif kind == defs.TY_UINT then
                            goto .loc2_norm1
                        elseif kind == defs.TY_ENUM then
                        .loc2_norm1:
                            if op <u 8 then
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.is_u32_type
                                if r0 ~= 0 then
                                    addr.near @a0, codegen.s_t0_32_mov_r1
                                    invoke hsys.out_cstr
                                else
                                    addr.near @a0, codegen.s_t0_mov_r1
                                    invoke hsys.out_cstr
                                    op = mem64[stack + frame.lbl_h]
                                    a0 = mem32[op + defs.Sym.type_id]
                                    invoke emit_slots.normalize_t0
                                end
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke emit_slots.store_slot_t0
                                goto .done
                            end
                        end
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.slot]
                        invoke emit_slots.store_slot_r1
                    end
                end
                goto .done
            end

            if kind == defs.NK_ASSIGN then
                s_aux = mem32[s_np + defs.AstNode.a]   // lhs node id
                s_aux2 = mem32[s_np + defs.AstNode.b]  // rhs node id
                s_aux3 = mem32[s_np + defs.AstNode.op] // TK_EQ or compound

				a0 := s_aux
				invoke parser.node_ptr
				kind = mem32[r0 + defs.AstNode.kind]
				if kind == defs.NK_IDENT then
					a0 = mem32[r0 + defs.AstNode.type_id]
					invoke emit_slots.is_span
					if r0 ~= 0 then
						a0 := s_aux
						invoke parser.node_ptr
						a2 = mem32[r0 + defs.AstNode.d]
						a0 := s_aux2
						a1 := s_depth
						invoke store_span
						goto .done
					end
				end
                // Direct assignment to pinned global register (SYMK_PIN)
                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]
                if kind == defs.NK_IDENT then
                    a0 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sema.sym_ptr
                        op = mem32[r0 + defs.Sym.kind]
                        if op == defs.SYMK_PIN then
                            mem64[stack + frame.lbl_h] = r0
                            if s_aux3 == defs.TK_EQ then
                                a0 := s_aux2
                                a1 := s_depth
                                invoke emit_expr.expr
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                invoke emit_expr.expr
                                a0 := s_depth
                                invoke emit_slots.emit_spill_e_t0
                                addr.near @a0, codegen.s_t0_eq_sp
                                invoke hsys.out_cstr
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem64[op + defs.Sym.name_ptr]
                                a1 = mem64[op + defs.Sym.name_len]
                                invoke hsys.out_bytes
                                invoke hsys.out_nl
                                a0 := s_depth
                                invoke emit_slots.emit_reload_t1_e
                                a0 := s_aux3
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke compound_op
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.normalize_t0
                            end
                            addr.near @a0, codegen.s_c_ind4
                            invoke hsys.out_cstr
                            addr.near @a0, codegen.s_c_ind4
                            invoke hsys.out_cstr
                            addr.near @a0, codegen.s_c_ind4
                            invoke hsys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem64[op + defs.Sym.name_ptr]
                            a1 = mem64[op + defs.Sym.name_len]
                            invoke hsys.out_bytes
                            addr.near @a0, codegen.s_sp_eq_t0
                            invoke hsys.out_cstr
                            goto .done
                        end
                    end
                end

                // #164: Mutable vector swizzle assignment (v.x = ..., v.xy = ..., v.rgb += ...)
                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]
                op = mem32[r0 + defs.AstNode.op]
                if kind == defs.NK_FIELD then
                    if op == 1 then
                        mem64[stack + frame.lbl_h] = r0     // lhs NK_FIELD*
                        // Compute base vector address into t0 (auto-deref if *TY_VEC)
                        a0 = mem32[r0 + defs.AstNode.a]
                        mem64[stack + frame.lbl_c] = a0     // base node id
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            a0 = mem32[r0 + defs.TypeDesc.elem]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.elem]
                            mem64[stack + frame.rk] = kind  // elem_tid
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.rv] = kind  // base_lanes
                            a0 = mem64[stack + frame.lbl_c]
                            a1 := s_depth
                            invoke emit_expr.expr
                        else
                            kind = mem32[r0 + defs.TypeDesc.elem]
                            mem64[stack + frame.rk] = kind  // elem_tid
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.rv] = kind  // base_lanes
                            a0 = mem64[stack + frame.lbl_c]
                            a1 := s_depth
                            invoke emit_expr.addr_expr
                        end
                        // Spill base vector address to frame.e<s_depth>
                        a0 := s_depth
                        invoke emit_slots.emit_spill_e_t0

                        op = mem64[stack + frame.lbl_h]
                        kind = mem64[op + defs.AstNode.val]
                        kind &= 15                          // out_lanes
                        mem64[stack + frame.lbl_e] = kind

                        if s_aux3 == defs.TK_EQ then
                            if kind == 1 then
                                // Single-lane write: eval scalar -> t0, store to base + lane0*4
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                invoke emit_expr.expr
                                a0 := s_depth
                                invoke emit_slots.emit_reload_t1_e
                                op = mem64[stack + frame.lbl_h]
                                kind = mem64[op + defs.AstNode.val]
                                kind >>= 4
                                kind &= 3
                                if kind == 0 then
                                    addr.near @a0, codegen.s_st_32
                                    invoke hsys.out_cstr
                                else
                                    mem64[stack + frame.rk] = kind
                                    addr.near @a0, codegen.s_st32_off
                                    invoke hsys.out_cstr
                                    a0 = mem64[stack + frame.rk]
                                    a0 <<= 2
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_spill_e_end
                                    invoke hsys.out_cstr
                                end
                                goto .done
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                a2 = 0
                                invoke emit_vec.vec_expr
                            end
                        elseif kind == 1 then
                            // Single-lane compound swizzle assign: exact scalar RMW on base + lane0*4 (0 vector spills, all scalar ops!)
                            op = mem64[stack + frame.lbl_h]
                            kind = mem64[op + defs.AstNode.val]
                            kind >>= 4
                            kind &= 3
                            if kind ~= 0 then
                                mem64[stack + frame.rv] = kind
                                addr.near @a0, codegen.s_t0_add_imm
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                a0 <<= 2
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 := s_depth
                                invoke emit_slots.emit_spill_e_t0
                            end
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke emit_expr.expr
                            a0 := s_depth
                            a0 += 1
                            invoke emit_slots.emit_spill_e_t0
                            a0 := s_depth
                            invoke emit_slots.emit_reload_t0_e
                            a0 = mem64[stack + frame.rk]
                            invoke emit_slots.load_typed_t0
                            a0 := s_depth
                            a0 += 1
                            invoke emit_slots.emit_reload_t1_e
                            a0 := s_aux3
                            a1 = mem64[stack + frame.rk]
                            invoke compound_op
                            a0 := s_depth
                            invoke emit_slots.emit_reload_t1_e
                            a0 = mem64[stack + frame.rk]
                            invoke emit_slots.store_typed_t1_t0
                            goto .done
                        else
                            // Multi-lane compound swizzle assign: load base -> swizzle -> spill v0 -> eval rhs -> alu
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.rv]
                            invoke emit_vec.emit_vec_load_ptr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem64[op + defs.AstNode.val]
                            a1 = mem64[stack + frame.rk]
                            a2 = 0
                            invoke emit_vec.emit_vec_swizzle
                            addr.near @a0, codegen.s_addr_t1_v
                            invoke hsys.out_cstr
                            a0 = 0
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 = 0
                            a1 = 1
                            a2 = mem64[stack + frame.lbl_e]
                            invoke emit_vec.emit_vec_store_ptr

                            a0 := s_aux2
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke sema.is_vec_type
                            if r0 ~= 0 then
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                a2 = 1
                                invoke emit_vec.vec_expr
                                addr.near @a0, codegen.s_vec_mov_10
                                invoke hsys.out_cstr
                            else
                                kind = 1
                                mem64[state + defs.State.cur_vdepth] = kind
                                a0 := s_aux2
                                a1 := s_depth
                                a1 += 1
                                invoke emit_expr.expr
                                kind = 0
                                mem64[state + defs.State.cur_vdepth] = kind
                                a0 = 1
                                invoke emit_vec.emit_vec_splat_t0
                            end

                            addr.near @a0, codegen.s_addr_t0_v
                            invoke hsys.out_cstr
                            a0 = 0
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.lbl_e]
                            invoke emit_vec.emit_vec_load_ptr

                            match s_aux3
                            when defs.TK_PLUS_EQ then
                                a0 = defs.OP_ADD
                            when defs.TK_MINUS_EQ then
                                a0 = defs.OP_SUB
                            when defs.TK_STAR_EQ then
                                a0 = defs.OP_MUL
                            else
                                a0 = defs.OP_DIV
                            end
                            a1 = mem64[stack + frame.rk]
                            a2 = mem64[stack + frame.lbl_e]
                            a3 = 0
                            invoke emit_vec.emit_vec_alu
                        end

                        // Scatter out_lanes of v0 into base[lane_i * 4]
                        s_aux3 = 0
                    .swz_sc_lp:
                        kind = mem64[stack + frame.lbl_e]
                        if s_aux3 <u kind then
                            a0 := s_aux3
                            invoke emit_vec.emit_vec_extract_t0
                            a0 := s_depth
                            invoke emit_slots.emit_reload_t1_e
                            op = mem64[stack + frame.lbl_h]
                            kind = mem64[op + defs.AstNode.val]
                            if s_aux3 == 0 then
                                kind >>= 4
                            elseif s_aux3 == 1 then
                                kind >>= 8
                            elseif s_aux3 == 2 then
                                kind >>= 12
                            else
                                kind >>= 16
                            end
                            kind &= 3
                            if kind == 0 then
                                addr.near @a0, codegen.s_st_32
                                invoke hsys.out_cstr
                            else
                                mem64[stack + frame.rk] = kind
                                addr.near @a0, codegen.s_st32_off
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                a0 <<= 2
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_spill_e_end
                                invoke hsys.out_cstr
                            end
                            s_aux3 += 1
                            goto .swz_sc_lp
                        end
                        goto .done
                    end
                end

                // #164: Non-swizzle TY_VEC assignment (v = ..., v += ..., p.* = ..., arr[i] = ..., s.v = ...)
                a0 = mem32[r0 + defs.AstNode.type_id]
                mem64[stack + frame.lbl_h] = a0
                invoke sema.is_vec_type
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.lbl_h]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.elem]
                    mem64[stack + frame.rk] = kind          // elem_tid
                    a0 := r0
                    invoke emit_vec.storage_lanes
                    mem64[stack + frame.rv] = r0

                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.addr_expr
                    a0 := s_depth
                    invoke emit_slots.emit_spill_e_t0

                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        a2 = 0
                        invoke emit_vec.vec_expr
                    else
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec.emit_vec_load_ptr
                        addr.near @a0, codegen.s_addr_t1_v
                        invoke hsys.out_cstr
                        a0 = 0
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec.emit_vec_store_ptr

                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            a2 = 1
                            invoke emit_vec.vec_expr
                            addr.near @a0, codegen.s_vec_mov_10
                            invoke hsys.out_cstr
                        else
                            kind = 1
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke emit_expr.expr
                            kind = 0
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 = 1
                            invoke emit_vec.emit_vec_splat_t0
                        end

                        addr.near @a0, codegen.s_addr_t0_v
                        invoke hsys.out_cstr
                        a0 = 0
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.rv]
                        invoke emit_vec.emit_vec_load_ptr

                        match s_aux3
                        when defs.TK_PLUS_EQ then
                            a0 = defs.OP_ADD
                        when defs.TK_MINUS_EQ then
                            a0 = defs.OP_SUB
                        when defs.TK_STAR_EQ then
                            a0 = defs.OP_MUL
                        else
                            a0 = defs.OP_DIV
                        end
                        a1 = mem64[stack + frame.rk]
                        a2 = mem64[stack + frame.rv]
                        a3 = 0
                        invoke emit_vec.emit_vec_alu
                    end

                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.rv]
                    invoke emit_vec.emit_vec_store_ptr
                    goto .done
                end

                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]

                if kind == defs.NK_IDENT then
                    // Fast path: inline local/param stored in frame.e<val> (never touch slot_reg_tbl!)
                    op = mem64[state + defs.State.inl_depth]
                    if op ~= 0 then
                        a0 = mem32[r0 + defs.AstNode.d]
                        mem64[stack + frame.rk] = a0
                        invoke emit_inline.lookup_inline_param
                        if r0 == 3 then
                            mem64[stack + frame.rv] = r1
                            if s_aux3 == defs.TK_EQ then
                                a0 := s_aux2
                                a1 := s_depth
                                invoke emit_expr.expr
                            else
                                a0 := s_aux2
                                a1 := s_depth
                                invoke emit_expr.expr
                                addr.near @a0, codegen.s_t1_mov_t0
                                invoke hsys.out_cstr
                                addr.near @a0, codegen.s_reload_t0_e
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_rbrack_nl
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                invoke sema.sym_ptr
                                a1 = mem32[r0 + defs.Sym.type_id]
                                mem64[stack + frame.lbl_h] = a1
                                a0 := s_aux3
                                invoke compound_op
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.normalize_t0
                            end
                            addr.near @a0, codegen.s_spill_e
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_spill_e_end
                            invoke hsys.out_cstr
                            goto .done
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                    end
                    // Fast path: local/param variable (or struct record literal init)
                    a0 = mem32[r0 + defs.AstNode.d]
                    invoke sema.sym_ptr
                    mem64[stack + frame.lbl_h] = r0 // borrow slot for sym*
                    a0 = mem32[r0 + defs.Sym.slot]
                    invoke emit_slots.get_slot_reg
                    mem64[stack + frame.lbl_c] = r0 // dst_reg (0..4 if promoted, else -1)
                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        if kind == defs.NK_RECORD_LIT then
                            addr.near @a0, codegen.s_addr_l
                            invoke hsys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 := s_depth
                            invoke emit_slots.emit_spill_e_t0
                            a0 := s_aux2
                            a1 := s_depth
                            invoke record_init
                            goto .done
                        end
                        kind = mem64[stack + frame.lbl_c]
                        // #158: Zero-bounce float local assignment (`x = expr`)
                        op = mem64[stack + frame.lbl_h]
                        op = mem32[op + defs.Sym.type_id]
                        if op == defs.TY_ID_F32 then
                            goto .asgn_fp_eq
                        elseif op == defs.TY_ID_F64 then
                        .asgn_fp_eq:
                            if kind >=u codegen.FP_SLOT_BASE then
                                if kind <u codegen.SLOT_STACK_LIM then
                                    a0 := s_aux2
                                    a1 := s_depth
                                    a2 = 0
                                    invoke emit_expr.fp_expr
                                    a0 = mem64[stack + frame.lbl_c]
                                    a0 -= 9
                                    a1 = 0
                                    op = mem64[stack + frame.lbl_h]
                                    op = mem32[op + defs.Sym.type_id]
                                    if op == defs.TY_ID_F32 then
                                        a2 = 1
                                    else
                                        a2 = 0
                                    end
                                    invoke emit_slots.emit_fp_mov
                                    goto .done
                                else
                                    a0 := s_aux2
                                    a1 := s_depth
                                    a2 = 0
                                    invoke emit_expr.fp_expr
                                    addr.near @a0, codegen.s_addr_t1_l
                                    invoke hsys.out_cstr
                                    op = mem64[stack + frame.lbl_h]
                                    a0 = mem32[op + defs.Sym.slot]
                                    invoke hsys.out_u64
                                    invoke hsys.out_nl
                                    a0 = 0
                                    a1 = 1
                                    op = mem64[stack + frame.lbl_h]
                                    op = mem32[op + defs.Sym.type_id]
                                    if op == defs.TY_ID_F32 then
                                        a2 = 1
                                    else
                                        a2 = 0
                                    end
                                    a3 = codegen.REG_SEL_T1
                                    a4 = -1
                                    invoke emit_slots.emit_fp_mem
                                    goto .done
                                end
                            end
                        end
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem32[op + defs.Sym.type_id]
                        invoke emit_slots.repr_type
                        op = mem32[r0 + defs.TypeDesc.kind]
                        if op == defs.TY_STRUCT then
                            goto .ident_copy_agg
                        elseif op == defs.TY_ARRAY then
                        .ident_copy_agg:
                            a0 := s_aux2
                            a1 := s_depth
                            invoke emit_expr.expr
                            addr.near @a0, codegen.s_addr_t1_l
                            invoke hsys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke emit_slots.copy_agg_t1_t0
                            goto .done
                        end
                        kind = mem64[stack + frame.lbl_c]
                        if kind <u codegen.GP_SLOT_LIMIT then
                            a0 := s_aux2
                            op = mem64[stack + frame.lbl_h]
                            a1 = mem32[op + defs.Sym.type_id]
                            a2 := kind
                            invoke emit_slots.store_simple_rs
                            if r0 ~= 0 then
                                goto .done
                            end
                        end
                        a0 := s_aux2
                        a1 := s_depth
                        invoke emit_expr.expr
                    else
                        // #158: Direct-register compound assignment on FP-promoted local (`z += dz_dx` -> 1 insn!)
                        kind = mem64[stack + frame.lbl_c]
                        if kind >=u codegen.FP_SLOT_BASE then
                            if kind <u codegen.SLOT_STACK_LIM then
                                op = 0
                                match s_aux3
                                when defs.TK_PLUS_EQ then
                                    op = defs.OP_ADD
                                when defs.TK_MINUS_EQ then
                                    op = defs.OP_SUB
                                when defs.TK_STAR_EQ then
                                    op = defs.OP_MUL
                                when defs.TK_SLASH_EQ then
                                    op = defs.OP_DIV
                                end
                                if op ~= 0 then
                                    mem64[stack + frame.rk] = op
                                    a0 := s_aux2
                                    invoke emit_expr.get_ident_fp_reg
                                    if r0 ~= 0 then
                                        a2 := r0
                                    else
                                        a0 := s_aux2
                                        a1 := s_depth
                                        a2 = 0
                                        invoke emit_expr.fp_expr
                                        a2 = 0
                                    end
                                    a0 = mem64[stack + frame.rk]
                                    a1 = mem64[stack + frame.lbl_c]
                                    a1 -= 9
                                    op = mem64[stack + frame.lbl_h]
                                    op = mem32[op + defs.Sym.type_id]
                                    if op == defs.TY_ID_F32 then
                                        a3 = 1
                                    else
                                        a3 = 0
                                    end
                                    invoke emit_slots.emit_fp_alu
                                    goto .done
                                end
                            end
                        end
                        // Direct-register compound assignment on promoted integer local (r_s0..r_s4)
                        kind = mem64[stack + frame.lbl_c]
                        if kind <u codegen.GP_SLOT_LIMIT then
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.type_id]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind ~= defs.TY_FLOAT then
                                // Constant shifts: r_sD <<= k / >>= k / >>>= k directly (width-masked 0..W-1)
                                if s_aux3 == defs.TK_SHL_EQ then
                                    a0 := s_aux2
                                    invoke emit_slots.get_const_shift
                                    if r1 ~= 0 then
                                        mem64[stack + frame.rv] = r0
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.repr_type
                                        kind = mem32[r0 + defs.TypeDesc.kind]
                                        if kind == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke emit_slots.repr_type
                                        end
                                        op = mem32[r0 + defs.TypeDesc.size]
                                        if op == 0 then
                                            op = 8
                                        end
                                        op <<= 3
                                        op -= 1
                                        kind = mem64[stack + frame.rv]
                                        kind &= op
                                        if kind == 0 then
                                            goto .done
                                        end
                                        mem64[stack + frame.rv] = kind
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.is_u32_type
                                        mem64[stack + frame.rk] = r0
                                        addr.near @a0, codegen.s_rs_ind
                                        invoke hsys.out_cstr
                                        a0 = mem64[stack + frame.lbl_c]
                                        invoke hsys.out_u64
                                        kind = mem64[stack + frame.rk]
                                        if kind ~= 0 then
                                            addr.near @a0, codegen.s_colon32
                                            invoke hsys.out_cstr
                                        end
                                        addr.near @a0, codegen.s_shl_eq_sp
                                        invoke hsys.out_cstr
                                        a0 = mem64[stack + frame.rv]
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        kind = mem64[stack + frame.rk]
                                        if kind == 0 then
                                            op = mem64[stack + frame.lbl_h]
                                            a0 = mem32[op + defs.Sym.type_id]
                                            a1 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.normalize_rs
                                        end
                                        goto .done
                                    end
                                elseif s_aux3 == defs.TK_SHR_EQ then
                                    a0 := s_aux2
                                    invoke emit_slots.get_const_shift
                                    if r1 ~= 0 then
                                        mem64[stack + frame.rv] = r0
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.repr_type
                                        kind = mem32[r0 + defs.TypeDesc.kind]
                                        if kind == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke emit_slots.repr_type
                                            kind = mem32[r0 + defs.TypeDesc.kind]
                                        end
                                        mem64[stack + frame.rk] = kind
                                        op = mem32[r0 + defs.TypeDesc.size]
                                        if op == 0 then
                                            op = 8
                                        end
                                        op <<= 3
                                        op -= 1
                                        kind = mem64[stack + frame.rv]
                                        kind &= op
                                        if kind == 0 then
                                            goto .done
                                        end
                                        mem64[stack + frame.rv] = kind
                                        addr.near @a0, codegen.s_rs_ind
                                        invoke hsys.out_cstr
                                        a0 = mem64[stack + frame.lbl_c]
                                        invoke hsys.out_u64
                                        kind = mem64[stack + frame.rk]
                                        if kind == defs.TY_INT then
                                            addr.near @a0, codegen.s_sar_eq_sp
                                        else
                                            addr.near @a0, codegen.s_shr_eq_sp
                                        end
                                        invoke hsys.out_cstr
                                        a0 = mem64[stack + frame.rv]
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        goto .done
                                    end
                                end

                                a0 := s_aux2
                                invoke emit_expr.classify_simple_rhs
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1

                                kind = mem64[stack + frame.rk]
                                if kind == 1 then
                                    op = 4095
                                    kind = mem64[stack + frame.rv]
                                    if s_aux3 == defs.TK_PLUS_EQ then
                                        if kind <=u op then
                                            if kind ~= 0 then
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.is_u32_type
                                                mem64[stack + frame.rk] = r0
                                                addr.near @a0, codegen.s_rs_ind
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke hsys.out_u64
                                                kind = mem64[stack + frame.rk]
                                                if kind ~= 0 then
                                                    addr.near @a0, codegen.s_colon32
                                                    invoke hsys.out_cstr
                                                end
                                                addr.near @a0, codegen.s_add_eq_sp
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                kind = mem64[stack + frame.rk]
                                                if kind == 0 then
                                                    op = mem64[stack + frame.lbl_h]
                                                    a0 = mem32[op + defs.Sym.type_id]
                                                    a1 = mem64[stack + frame.lbl_c]
                                                    invoke emit_slots.normalize_rs
                                                end
                                            end
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_MINUS_EQ then
                                        if kind <=u op then
                                            if kind ~= 0 then
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.is_u32_type
                                                mem64[stack + frame.rk] = r0
                                                addr.near @a0, codegen.s_rs_ind
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke hsys.out_u64
                                                kind = mem64[stack + frame.rk]
                                                if kind ~= 0 then
                                                    addr.near @a0, codegen.s_colon32
                                                    invoke hsys.out_cstr
                                                end
                                                addr.near @a0, codegen.s_sub_eq_sp
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                kind = mem64[stack + frame.rk]
                                                if kind == 0 then
                                                    op = mem64[stack + frame.lbl_h]
                                                    a0 = mem32[op + defs.Sym.type_id]
                                                    a1 = mem64[stack + frame.lbl_c]
                                                    invoke emit_slots.normalize_rs
                                                end
                                            end
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_SLASH_EQ then
                                        op = mem64[stack + frame.lbl_h]
                                        a0 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.repr_type
                                        op = mem32[r0 + defs.TypeDesc.kind]
                                        if op == defs.TY_ENUM then
                                            a0 = mem32[r0 + defs.TypeDesc.count]
                                            invoke emit_slots.repr_type
                                            op = mem32[r0 + defs.TypeDesc.kind]
                                        end
                                        kind = mem64[stack + frame.rv]
                                        if op == defs.TY_UINT then
                                            if kind ~= 0 then
                                                op := kind
                                                op -= 1
                                                op &= kind
                                                if op == 0 then
                                                    if kind ~= 1 then
                                                        op = 0
                                                        while kind >u 1 do
                                                            kind >>= 1
                                                            op += 1
                                                        end
                                                        mem64[stack + frame.rk] = op
                                                        addr.near @a0, codegen.s_rs_ind
                                                        invoke hsys.out_cstr
                                                        a0 = mem64[stack + frame.lbl_c]
                                                        invoke hsys.out_u64
                                                        addr.near @a0, codegen.s_shr_eq_sp
                                                        invoke hsys.out_cstr
                                                        a0 = mem64[stack + frame.rk]
                                                        invoke hsys.out_u64
                                                        invoke hsys.out_nl
                                                    end
                                                    goto .done
                                                end
                                            end
                                        end
                                    elseif s_aux3 == defs.TK_STAR_EQ then
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux2
                                        invoke emit_slots.get_pow2_mul_shift
                                        if r1 ~= 0 then
                                            if r0 ~= 0 then
                                                mem64[stack + frame.rk] = r0
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.is_u32_type
                                                mem64[stack + frame.rv] = r0
                                                addr.near @a0, codegen.s_rs_ind
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.lbl_c]
                                                invoke hsys.out_u64
                                                kind = mem64[stack + frame.rv]
                                                if kind ~= 0 then
                                                    addr.near @a0, codegen.s_colon32
                                                    invoke hsys.out_cstr
                                                end
                                                addr.near @a0, codegen.s_shl_eq_sp
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                kind = mem64[stack + frame.rv]
                                                if kind == 0 then
                                                    op = mem64[stack + frame.lbl_h]
                                                    a0 = mem32[op + defs.Sym.type_id]
                                                    a1 = mem64[stack + frame.lbl_c]
                                                    invoke emit_slots.normalize_rs
                                                end
                                            end
                                            goto .done
                                        end
                                    end
                                    a0 := s_aux3
                                    invoke emit_slots.is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t0
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = codegen.REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.emit_rs_op_rhs
                                        goto .done
                                    end
                                elseif kind == 2 then
                                    a0 := s_aux3
                                    invoke emit_slots.is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.get_slot_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            a2 := r0
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_c]
                                            op = mem64[stack + frame.lbl_h]
                                            a3 = mem32[op + defs.Sym.type_id]
                                            invoke emit_slots.emit_rs_op_rhs
                                        else
                                            a0 = mem64[stack + frame.rv]
                                            invoke emit_slots.load_slot_t0
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_c]
                                            a2 = codegen.REG_SEL_T0
                                            op = mem64[stack + frame.lbl_h]
                                            a3 = mem32[op + defs.Sym.type_id]
                                            invoke emit_slots.emit_rs_op_rhs
                                        end
                                        goto .done
                                    end
                                elseif kind == 3 then
                                    a0 := s_aux3
                                    invoke emit_slots.is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = mem64[stack + frame.rv]
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.emit_rs_op_rhs
                                        goto .done
                                    end
                                elseif kind == 4 then
                                    a0 := s_aux3
                                    invoke emit_slots.is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 = 4
                                        a1 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_rhs_t0
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = codegen.REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.emit_rs_op_rhs
                                        goto .done
                                    end
                                else
                                    a0 := s_aux3
                                    invoke emit_slots.is_direct_rs_op
                                    if r0 ~= 0 then
                                        a0 := s_aux2
                                        a1 := s_depth
                                        invoke emit_expr.expr
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_c]
                                        a2 = codegen.REG_SEL_T0
                                        op = mem64[stack + frame.lbl_h]
                                        a3 = mem32[op + defs.Sym.type_id]
                                        invoke emit_slots.emit_rs_op_rhs
                                        goto .done
                                    end
                                end
                            end
                        end

                        if s_aux3 == defs.TK_SHL_EQ then
                            a0 := s_aux2
                            invoke emit_slots.get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke emit_slots.load_slot_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 0
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.shift_t0
                                goto .ident_store
                            end
                        elseif s_aux3 == defs.TK_SHR_EQ then
                            a0 := s_aux2
                            invoke emit_slots.get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.slot]
                                invoke emit_slots.load_slot_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 1
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.shift_t0
                                goto .ident_store
                            end
                        end
                        a0 := s_aux2
                        invoke emit_expr.classify_simple_rhs
                        mem64[stack + frame.rk] = r0
                        mem64[stack + frame.rv] = r1
                        kind = mem64[stack + frame.rk]
                        if kind ~= 0 then
                            // Load local directly into t0
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke emit_slots.load_slot_t0

                            kind = mem64[stack + frame.rk]
                            if kind == 1 then
                                // Immediate RHS: skip integer small-imm fast path for float types
                                op = mem64[stack + frame.lbl_h]
                                a0 = mem32[op + defs.Sym.type_id]
                                invoke emit_slots.repr_type
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_FLOAT then
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                else
                                op = 4095
                                kind = mem64[stack + frame.rv]
                                if s_aux3 == defs.TK_PLUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            op = mem64[stack + frame.lbl_h]
                                            a0 = mem32[op + defs.Sym.type_id]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_add_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_add_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t1
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux3
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_MINUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            op = mem64[stack + frame.lbl_h]
                                            a0 = mem32[op + defs.Sym.type_id]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_sub_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_sub_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t1
                                        op = mem64[stack + frame.lbl_h]
                                        a1 = mem32[op + defs.Sym.type_id]
                                        a0 := s_aux3
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_SLASH_EQ then
                                    op = mem64[stack + frame.lbl_h]
                                    a0 = mem32[op + defs.Sym.type_id]
                                    invoke emit_slots.repr_type
                                    op = mem32[r0 + defs.TypeDesc.kind]
                                    if op == defs.TY_ENUM then
                                        a0 = mem32[r0 + defs.TypeDesc.count]
                                        invoke emit_slots.repr_type
                                        op = mem32[r0 + defs.TypeDesc.kind]
                                    end
                                    kind = mem64[stack + frame.rv]
                                    if op == defs.TY_UINT then
                                        if kind ~= 0 then
                                            op := kind
                                            op -= 1
                                            op &= kind
                                            if op == 0 then
                                                if kind ~= 1 then
                                                    op = 0
                                                    while kind >u 1 do
                                                        kind >>= 1
                                                        op += 1
                                                    end
                                                    mem64[stack + frame.rk] = op
                                                    addr.near @a0, codegen.s_t0_shr
                                                    invoke hsys.out_cstr
                                                    a0 = mem64[stack + frame.rk]
                                                    invoke hsys.out_u64
                                                    invoke hsys.out_nl
                                                end
                                                goto .ident_store
                                            end
                                        end
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                elseif s_aux3 == defs.TK_STAR_EQ then
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux2
                                    invoke emit_slots.get_pow2_mul_shift
                                    if r1 ~= 0 then
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rk] = r0
                                            op = mem64[stack + frame.lbl_h]
                                            a0 = mem32[op + defs.Sym.type_id]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_shl
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_shl
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                op = mem64[stack + frame.lbl_h]
                                                a0 = mem32[op + defs.Sym.type_id]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                        goto .ident_store
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                else
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    op = mem64[stack + frame.lbl_h]
                                    a1 = mem32[op + defs.Sym.type_id]
                                    a0 := s_aux3
                                    invoke compound_op
                                end
                                end
                            else
                                // Scalar local/param/inline RHS -> load directly into t1
                                a0 = mem64[stack + frame.rk]
                                a1 = mem64[stack + frame.rv]
                                invoke emit_slots.load_rhs_t1
                                op = mem64[stack + frame.lbl_h]
                                a1 = mem32[op + defs.Sym.type_id]
                                a0 := s_aux3
                                invoke compound_op
                            end
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            invoke emit_expr.expr
                            addr.near @a0, codegen.s_t1_mov_t0
                            invoke hsys.out_cstr
                            op = mem64[stack + frame.lbl_h]
                            a0 = mem32[op + defs.Sym.slot]
                            invoke emit_slots.load_slot_t0
                            op = mem64[stack + frame.lbl_h]
                            a1 = mem32[op + defs.Sym.type_id]
                            a0 := s_aux3
                            invoke compound_op
                        end
                    end
                .ident_store:
                    op = mem64[stack + frame.lbl_h]
                    a0 = mem32[op + defs.Sym.slot]
                    invoke emit_slots.store_slot_t0
                else
                    // General memory lvalue (p.*, p.field, p[i])
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    mem64[stack + frame.lbl_h] = a0 // lhs type_id

                    // Opt 2: Fused base+offset store when simple `=`, scalar type, and base is reg-allocated pointer `r_sN`
                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        invoke parser.node_ptr
                        op = mem32[r0 + defs.AstNode.kind]
                        if op ~= defs.NK_RECORD_LIT then
                            a0 = mem64[stack + frame.lbl_h]
                            invoke emit_slots.is_scalar_mem_type
                            if r0 ~= 0 then
                                mem64[stack + frame.rk] = r0 // access_bytes
                                a0 := s_aux
                                invoke parser.node_ptr
                                mem64[stack + frame.lbl_e] = r0 // lhs node_ptr
                                kind = mem32[r0 + defs.AstNode.kind]
                                if kind == defs.NK_FIELD then
                                    a0 = mem64[r0 + defs.AstNode.val]
                                    mem64[stack + frame.rv] = a0 // disp
                                    a1 = mem64[stack + frame.rk]
                                    invoke emit_slots.disp_ok
                                    if r0 ~= 0 then
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.a]
                                        invoke emit_slots.get_ptr_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // reg_num
                                            a0 := s_aux2
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 := s_depth
                                            invoke emit_expr.expr_store_rhs
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_slots.emit_store_base_off
                                            goto .done
                                        end
                                    end
                                elseif kind == defs.NK_INDEX then
                                    a0 = mem32[r0 + defs.AstNode.b]
                                    invoke emit_expr.classify_simple_rhs
                                    if r0 == 1 then
                                        op = 4095
                                        if r1 <=u op then
                                            kind = mem64[stack + frame.rk]
                                            op := r1
                                            op *= kind
                                            mem64[stack + frame.rv] = op // disp
                                            a0 := op
                                            a1 := kind
                                            invoke emit_slots.disp_ok
                                            if r0 ~= 0 then
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.a]
                                                invoke emit_slots.get_ptr_reg
                                                if r0 <u codegen.GP_SLOT_LIMIT then
                                                    mem64[stack + frame.rk] = r0 // reg_num
                                                    a0 := s_aux2
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    a2 := s_depth
                                                    invoke emit_expr.expr_store_rhs
                                                    a0 = mem64[stack + frame.lbl_h]
                                                    a1 = mem64[stack + frame.rk]
                                                    a2 = mem64[stack + frame.rv]
                                                    invoke emit_slots.emit_store_base_off
                                                    goto .done
                                                end
                                            end
                                        end
                                    end
                                    // #158: Zero-bounce direct FP indexed store (`depth[idx] = z` / `depth[idx] = fp_expr`)
                                    op = mem64[stack + frame.lbl_h]
                                    if op == defs.TY_ID_F32 then
                                        goto .idx_fp_st
                                    elseif op == defs.TY_ID_F64 then
                                    .idx_fp_st:
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.a]
                                        invoke emit_slots.get_ptr_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // base_reg
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke emit_slots.get_ident_reg
                                            if r0 <u codegen.GP_SLOT_LIMIT then
                                                mem64[stack + frame.rv] = r0 // idx_reg
                                                a0 := s_aux2
                                                invoke emit_expr.get_ident_fp_reg
                                                if r0 ~= 0 then
                                                    a0 := r0
                                                else
                                                    a0 := s_aux2
                                                    a1 := s_depth
                                                    a2 = 0
                                                    invoke emit_expr.fp_expr
                                                    a0 = 0
                                                end
                                                a1 = 1
                                                op = mem64[stack + frame.lbl_h]
                                                if op == defs.TY_ID_F32 then
                                                    a2 = 1
                                                else
                                                    a2 = 0
                                                end
                                                a3 = mem64[stack + frame.rk]
                                                a4 = mem64[stack + frame.rv]
                                                invoke emit_slots.emit_fp_mem
                                                goto .done
                                            end
                                            a0 := s_aux2
                                            invoke emit_expr.get_ident_fp_reg
                                            if r0 ~= 0 then
                                                mem64[stack + frame.rv] = r0 // fp_src
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.b]
                                                a1 := s_depth
                                                invoke emit_expr.expr
                                                op = mem64[stack + frame.lbl_e]
                                                a0 = mem32[op + defs.AstNode.b]
                                                invoke parser.node_ptr
                                                a0 = mem32[r0 + defs.AstNode.type_id]
                                                invoke emit_slots.normalize_t0
                                                a0 = mem64[stack + frame.rv]
                                                a1 = 1
                                                op = mem64[stack + frame.lbl_h]
                                                if op == defs.TY_ID_F32 then
                                                    a2 = 1
                                                else
                                                    a2 = 0
                                                end
                                                a3 = mem64[stack + frame.rk]
                                                a4 = codegen.REG_SEL_T0
                                                invoke emit_slots.emit_fp_mem
                                                goto .done
                                            end
                                        end
                                    end
                                    // #156: Zero-spill runtime indexed store via portable `memW[base + idx * S] = t0`
                                    op = mem64[stack + frame.lbl_e]
                                    a0 = mem32[op + defs.AstNode.a]
                                    invoke emit_slots.get_ptr_reg
                                    if r0 <u codegen.GP_SLOT_LIMIT then
                                        mem64[stack + frame.rk] = r0 // base_reg
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.b]
                                        invoke emit_slots.get_ident_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            mem64[stack + frame.rv] = r0 // idx_reg
                                            a0 := s_aux2
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 := s_depth
                                            invoke emit_expr.expr_store_rhs
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_slots.emit_store_base_idx
                                            goto .done
                                        end
                                        a0 := s_aux2
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke emit_expr.classify_simple_store_rhs
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            mem64[stack + frame.lbl_c] = r1
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            a1 := s_depth
                                            invoke emit_expr.expr
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke parser.node_ptr
                                            a0 = mem32[r0 + defs.AstNode.type_id]
                                            invoke emit_slots.normalize_t0
                                            addr.near @a0, codegen.s_t1_mov_t0
                                            invoke hsys.out_cstr
                                            a0 = mem64[stack + frame.rv]
                                            a1 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.load_rhs_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = codegen.REG_SEL_T1
                                            invoke emit_slots.emit_store_base_idx
                                            goto .done
                                        end
                                    else
                                        op = mem64[stack + frame.lbl_e]
                                        a0 = mem32[op + defs.AstNode.a]
                                        invoke emit_slots.get_local_base_slot
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rk] = r0 // 1=ptr, 2=arr
                                            mem64[stack + frame.lbl_c] = r1 // base_slot
                                            if r0 == 1 then
                                                a0 := r1
                                                invoke emit_slots.slot_is_addr_taken
                                                if r0 ~= 0 then
                                                    a0 := s_aux2
                                                    invoke emit_expr.expr_has_call
                                                    if r0 ~= 0 then
                                                        goto .skip_idx_ptr_fast
                                                    end
                                                end
                                            end
                                            op = mem64[stack + frame.lbl_e]
                                            a0 = mem32[op + defs.AstNode.b]
                                            invoke emit_slots.get_ident_reg
                                            if r0 <u codegen.GP_SLOT_LIMIT then
                                                mem64[stack + frame.rv] = r0 // idx_reg
                                                a0 := s_aux2
                                                a1 = mem64[stack + frame.lbl_h]
                                                a2 := s_depth
                                                invoke emit_expr.expr_store_rhs
                                                kind = mem64[stack + frame.rk]
                                                a0 = mem64[stack + frame.lbl_c]
                                                if kind == 1 then
                                                    invoke emit_slots.load_slot_t1
                                                else
                                                    addr.near @a0, codegen.s_addr_t1_l
                                                    invoke hsys.out_cstr
                                                    a0 = mem64[stack + frame.lbl_c]
                                                    invoke hsys.out_u64
                                                    invoke hsys.out_nl
                                                end
                                                a0 = mem64[stack + frame.lbl_h]
                                                a1 = codegen.REG_SEL_T1
                                                a2 = mem64[stack + frame.rv]
                                                invoke emit_slots.emit_store_base_idx
                                                goto .done
                                            end
                                        .skip_idx_ptr_fast:
                                        end
                                    end
                                elseif kind == defs.NK_UNARY then
                                    op = mem32[r0 + defs.AstNode.op]
                                    if op == defs.OP_DEREF then
                                        a0 = mem32[r0 + defs.AstNode.a]
                                        invoke emit_slots.get_ptr_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            mem64[stack + frame.rk] = r0 // reg_num
                                            a0 := s_aux2
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 := s_depth
                                            invoke emit_expr.expr_store_rhs
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.rk]
                                            a2 = 0
                                            invoke emit_slots.emit_store_base_off
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    elseif s_aux3 >=u defs.TK_PLUS_EQ then
                        // Opt 2b: Zero-spill compound assign on `r_sN.field`, `r_sN[k]`, `r_sN.*` (mirrors calc_spill_stmt)
                        if s_aux3 <=u defs.TK_SHR_EQ then
                            a0 = mem64[stack + frame.lbl_h]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind ~= defs.TY_FLOAT then
                                a0 := s_aux
                                a1 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.try_opt2_base_off
                                if r0 <u codegen.GP_SLOT_LIMIT then
                                    mem64[stack + frame.lbl_e] = r0 // reg_num
                                    mem64[stack + frame.lbl_c] = r1 // disp
                                    if s_aux3 == defs.TK_SHL_EQ then
                                        a0 := s_aux2
                                        invoke emit_slots.get_const_shift
                                        if r1 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.emit_load_base_off
                                            a0 = 0
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_slots.shift_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.emit_store_base_off
                                            goto .done
                                        end
                                    elseif s_aux3 == defs.TK_SHR_EQ then
                                        a0 := s_aux2
                                        invoke emit_slots.get_const_shift
                                        if r1 ~= 0 then
                                            mem64[stack + frame.rv] = r0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.emit_load_base_off
                                            a0 = 1
                                            a1 = mem64[stack + frame.lbl_h]
                                            a2 = mem64[stack + frame.rv]
                                            invoke emit_slots.shift_t0
                                            a0 = mem64[stack + frame.lbl_h]
                                            a1 = mem64[stack + frame.lbl_e]
                                            a2 = mem64[stack + frame.lbl_c]
                                            invoke emit_slots.emit_store_base_off
                                            goto .done
                                        end
                                    end
                                    a0 := s_aux2
                                    invoke emit_expr.classify_simple_rhs
                                    if r0 ~= 0 then
                                        mem64[stack + frame.rk] = r0
                                        mem64[stack + frame.rv] = r1
                                        a0 = mem64[stack + frame.lbl_h]
                                        a1 = mem64[stack + frame.lbl_e]
                                        a2 = mem64[stack + frame.lbl_c]
                                        invoke emit_slots.emit_load_base_off
                                        kind = mem64[stack + frame.rk]
                                        if kind == 1 then
                                            op = 4095
                                            kind = mem64[stack + frame.rv]
                                            if s_aux3 == defs.TK_PLUS_EQ then
                                                if kind <=u op then
                                                    if kind ~= 0 then
                                                        a0 = mem64[stack + frame.lbl_h]
                                                        invoke emit_slots.is_u32_type
                                                        if r0 ~= 0 then
                                                            addr.near @a0, codegen.s_t0_32_add_imm
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rv]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                        else
                                                            addr.near @a0, codegen.s_t0_add_imm
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rv]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                            a0 = mem64[stack + frame.lbl_h]
                                                            invoke emit_slots.normalize_t0
                                                        end
                                                    end
                                                else
                                                    a0 = mem64[stack + frame.rv]
                                                    invoke emit_slots.load_imm_t1
                                                    a0 := s_aux3
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    invoke compound_op
                                                end
                                            elseif s_aux3 == defs.TK_MINUS_EQ then
                                                if kind <=u op then
                                                    if kind ~= 0 then
                                                        a0 = mem64[stack + frame.lbl_h]
                                                        invoke emit_slots.is_u32_type
                                                        if r0 ~= 0 then
                                                            addr.near @a0, codegen.s_t0_32_sub_imm
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rv]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                        else
                                                            addr.near @a0, codegen.s_t0_sub_imm
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rv]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                            a0 = mem64[stack + frame.lbl_h]
                                                            invoke emit_slots.normalize_t0
                                                        end
                                                    end
                                                else
                                                    a0 = mem64[stack + frame.rv]
                                                    invoke emit_slots.load_imm_t1
                                                    a0 := s_aux3
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    invoke compound_op
                                                end
                                            elseif s_aux3 == defs.TK_STAR_EQ then
                                                a0 := s_aux2
                                                a1 = mem64[stack + frame.lbl_h]
                                                invoke emit_slots.get_pow2_mul_shift
                                                if r1 ~= 0 then
                                                    if r0 ~= 0 then
                                                        mem64[stack + frame.rk] = r0
                                                        a0 = mem64[stack + frame.lbl_h]
                                                        invoke emit_slots.is_u32_type
                                                        if r0 ~= 0 then
                                                            addr.near @a0, codegen.s_t0_32_shl
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rk]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                        else
                                                            addr.near @a0, codegen.s_t0_shl
                                                            invoke hsys.out_cstr
                                                            a0 = mem64[stack + frame.rk]
                                                            invoke hsys.out_u64
                                                            invoke hsys.out_nl
                                                            a0 = mem64[stack + frame.lbl_h]
                                                            invoke emit_slots.normalize_t0
                                                        end
                                                    end
                                                else
                                                    a0 = mem64[stack + frame.rv]
                                                    invoke emit_slots.load_imm_t1
                                                    a0 := s_aux3
                                                    a1 = mem64[stack + frame.lbl_h]
                                                    invoke compound_op
                                                end
                                            else
                                                a0 = mem64[stack + frame.rv]
                                                invoke emit_slots.load_imm_t1
                                                a0 := s_aux3
                                                a1 = mem64[stack + frame.lbl_h]
                                                invoke compound_op
                                            end
                                        else
                                            a0 = mem64[stack + frame.rk]
                                            a1 = mem64[stack + frame.rv]
                                            invoke emit_slots.load_rhs_t1
                                            a0 := s_aux3
                                            a1 = mem64[stack + frame.lbl_h]
                                            invoke compound_op
                                        end
                                        a0 = mem64[stack + frame.lbl_h]
                                        a1 = mem64[stack + frame.lbl_e]
                                        a2 = mem64[stack + frame.lbl_c]
                                        invoke emit_slots.emit_store_base_off
                                        goto .done
                                    end
                                end
                            end
                        end
                    end

                    // Zero-spill fast path for general scalar store with simple or base+off RHS (mirrors calc_spill_stmt)
                    if s_aux3 == defs.TK_EQ then
                        a0 = mem64[stack + frame.lbl_h]
                        invoke emit_slots.is_scalar_mem_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            a1 = mem64[stack + frame.lbl_h]
                            invoke emit_expr.classify_simple_store_rhs
                            if r0 ~= 0 then
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1
                                a0 := s_aux
                                a1 := s_depth
                                invoke emit_expr.addr_expr
                                addr.near @a0, codegen.s_t1_mov_t0
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rk]
                                a1 = mem64[stack + frame.rv]
                                invoke emit_slots.load_rhs_t0
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.store_typed_t1_t0
                                goto .done
                            end
                            a0 := s_aux2
                            invoke parser.node_ptr
                            op = mem32[r0 + defs.AstNode.type_id]
                            mem64[stack + frame.lbl_c] = op
                            a0 := s_aux2
                            a1 := op
                            invoke emit_slots.try_opt2_base_off
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                mem64[stack + frame.rk] = r0
                                mem64[stack + frame.rv] = r1
                                a0 := s_aux
                                a1 := s_depth
                                invoke emit_expr.addr_expr
                                addr.near @a0, codegen.s_t1_mov_t0
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.lbl_c]
                                a1 = mem64[stack + frame.rk]
                                a2 = mem64[stack + frame.rv]
                                invoke emit_slots.emit_load_base_off
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.store_typed_t1_t0
                                goto .done
                            end
                        end
                    end

                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.addr_expr
                    a0 := s_depth
                    invoke emit_slots.emit_spill_e_t0

                    if s_aux3 == defs.TK_EQ then
                        a0 := s_aux2
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        if kind == defs.NK_RECORD_LIT then
                            a0 := s_aux2
                            a1 := s_depth
                            invoke record_init
                            goto .done
                        end
                        a0 := s_aux2
                        a1 = mem64[stack + frame.lbl_h]
                        a2 := s_depth
                        a2 += 1
                        invoke emit_expr.expr_store_rhs
                    else
                        if s_aux3 == defs.TK_SHL_EQ then
                            a0 := s_aux2
                            invoke emit_slots.get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                a0 := s_depth
                                invoke emit_slots.emit_reload_t0_e
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.load_typed_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 0
                                a1 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.shift_t0
                                goto .mem_store
                            end
                        elseif s_aux3 == defs.TK_SHR_EQ then
                            a0 := s_aux2
                            invoke emit_slots.get_const_shift
                            if r1 ~= 0 then
                                mem64[stack + frame.rv] = r0
                                a0 := s_depth
                                invoke emit_slots.emit_reload_t0_e
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.load_typed_t0
                                a2 = mem64[stack + frame.rv]
                                a0 = 1
                                a1 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.shift_t0
                                goto .mem_store
                            end
                        end
                        a0 := s_aux2
                        invoke emit_expr.classify_simple_rhs
                        mem64[stack + frame.rk] = r0
                        mem64[stack + frame.rv] = r1
                        kind = mem64[stack + frame.rk]
                        if kind ~= 0 then
                            // t0 already holds the lvalue address; load old value into t0
                            a0 = mem64[stack + frame.lbl_h]
                            invoke emit_slots.load_typed_t0

                            kind = mem64[stack + frame.rk]
                            if kind == 1 then
                                a0 = mem64[stack + frame.lbl_h]
                                invoke emit_slots.repr_type
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_FLOAT then
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    a0 := s_aux3
                                    a1 = mem64[stack + frame.lbl_h]
                                    invoke compound_op
                                else
                                op = 4095
                                kind = mem64[stack + frame.rv]
                                if s_aux3 == defs.TK_PLUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            a0 = mem64[stack + frame.lbl_h]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_add_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_add_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                a0 = mem64[stack + frame.lbl_h]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t1
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_MINUS_EQ then
                                    if kind <=u op then
                                        if kind ~= 0 then
                                            a0 = mem64[stack + frame.lbl_h]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_sub_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_sub_imm
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rv]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                a0 = mem64[stack + frame.lbl_h]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t1
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke compound_op
                                    end
                                elseif s_aux3 == defs.TK_STAR_EQ then
                                    a0 := s_aux2
                                    a1 = mem64[stack + frame.lbl_h]
                                    invoke emit_slots.get_pow2_mul_shift
                                    if r1 ~= 0 then
                                        if r0 ~= 0 then
                                            mem64[stack + frame.rk] = r0
                                            a0 = mem64[stack + frame.lbl_h]
                                            invoke emit_slots.is_u32_type
                                            if r0 ~= 0 then
                                                addr.near @a0, codegen.s_t0_32_shl
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                            else
                                                addr.near @a0, codegen.s_t0_shl
                                                invoke hsys.out_cstr
                                                a0 = mem64[stack + frame.rk]
                                                invoke hsys.out_u64
                                                invoke hsys.out_nl
                                                a0 = mem64[stack + frame.lbl_h]
                                                invoke emit_slots.normalize_t0
                                            end
                                        end
                                    else
                                        a0 = mem64[stack + frame.rv]
                                        invoke emit_slots.load_imm_t1
                                        a0 := s_aux3
                                        a1 = mem64[stack + frame.lbl_h]
                                        invoke compound_op
                                    end
                                else
                                    a0 = mem64[stack + frame.rv]
                                    invoke emit_slots.load_imm_t1
                                    a0 := s_aux3
                                    a1 = mem64[stack + frame.lbl_h]
                                    invoke compound_op
                                end
                                end
                            else
                                a0 = mem64[stack + frame.rk]
                                a1 = mem64[stack + frame.rv]
                                invoke emit_slots.load_rhs_t1
                                a0 := s_aux3
                                a1 = mem64[stack + frame.lbl_h]
                                invoke compound_op
                            end
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke emit_expr.expr
                            a0 := s_depth
                            a0 += 1
                            invoke emit_slots.emit_spill_e_t0

                            a0 := s_depth
                            invoke emit_slots.emit_reload_t0_e
                            a0 = mem64[stack + frame.lbl_h]
                            invoke emit_slots.load_typed_t0

                            a0 := s_depth
                            a0 += 1
                            invoke emit_slots.emit_reload_t1_e

                            a0 := s_aux3
                            a1 = mem64[stack + frame.lbl_h]
                            invoke compound_op
                        end
                    end

                .mem_store:
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e
                    a0 = mem64[stack + frame.lbl_h]
                    invoke emit_slots.store_typed_t1_t0
                end
                goto .done
            end

            if kind == defs.NK_IF then
                // Opt 1: Fuse compound boolean conditions (and/or/not) via cond_jump without 0/1 materialization
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]
                op = mem32[r0 + defs.AstNode.op]
                s_aux2 = 0
                if kind == defs.NK_UNARY then
                    if op == defs.OP_NOT then
                        s_aux2 = 1
                    end
                elseif kind == defs.NK_BINARY then
                    if op == defs.OP_AND then
                        s_aux2 = 1
                    elseif op == defs.OP_OR then
                        s_aux2 = 1
                    elseif op >=u defs.OP_EQ then
                        if op <=u defs.OP_GE then
                            a0 = mem32[r0 + defs.AstNode.a]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind == defs.TY_FLOAT then
                                s_aux2 = 1
                            end
                        end
                    end
                elseif kind == defs.NK_CALL then
                    a0 := s_aux
                    invoke emit_inline.can_inline_leaf
                    if r0 == defs.INL_EXPR then
                        s_aux2 = 1
                    end
                end
                if s_aux2 ~= 0 then
                    invoke emit_slots.alloc_lbl
                    mem64[stack + frame.lbl_h] = r0 // lbl_else
                    a0 := s_aux
                    a1 := s_depth
                    a2 = 0
                    a3 = mem64[stack + frame.lbl_h]
                    invoke emit_expr.cond_jump
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                    s_aux = mem32[s_np + defs.AstNode.c]
                    if s_aux ~= 0 then
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl_e] = r0 // lbl_end
                        addr.near @a0, codegen.s_goto_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                        a0 := s_aux
                        a1 := s_depth
                        a2 = mem64[stack + frame.is_tail]
                        invoke stmt
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    else
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    end
                    goto .done
                end
                a0 := s_aux
                a1 := s_depth
                a2 = 0
                a3 = 0
                invoke emit_expr.cond_branch
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a2 = mem64[stack + frame.is_tail]
                invoke stmt
                s_aux = mem32[s_np + defs.AstNode.c]
                if s_aux ~= 0 then
                    addr.near @a0, codegen.s_else_nl
                    invoke hsys.out_cstr
                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                end
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
                goto .done
            end

            if kind == defs.NK_WHILE then
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_h] = r0
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_e] = r0

                op = mem64[state + defs.State.cur_brk_lbl]
                mem64[stack + frame.old_brk] = op
                op = mem64[state + defs.State.cur_cnt_lbl]
                mem64[stack + frame.old_cnt] = op

                op = mem64[stack + frame.lbl_e]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.lbl_h]
                mem64[state + defs.State.cur_cnt_lbl] = op

                // Emit leading loop invariant / decreases annotations before loop header label
                a0 = mem32[s_np + defs.AstNode.b]
                invoke emit_loop_proves

                // .L<head>:
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                // cond (direct inverted branch to .L<end>; elide unreachable exit on constant-true `while`)
                a0 = mem32[s_np + defs.AstNode.a]
                invoke emit_expr.try_eval_int_const
                if r0 == 0 then
                    goto .while_emit_cond
                elseif r1 == 0 then
                .while_emit_cond:
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    a2 = 1
                    a3 = mem64[stack + frame.lbl_e]
                    invoke emit_expr.cond_branch
                end

                // body (not in tail position)
                op = mem64[state + defs.State.defer_loop_base]
                mem64[stack + frame.old_dlb] = op
                op = mem64[state + defs.State.defer_cnt]
                mem64[state + defs.State.defer_loop_base] = op
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a2 = 0
                invoke stmt
                op = mem64[stack + frame.old_dlb]
                mem64[state + defs.State.defer_loop_base] = op

                // goto .L<head>
                addr.near @a0, codegen.s_goto_l
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke hsys.out_u64
                invoke hsys.out_nl

                // .L<end>:
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                op = mem64[stack + frame.old_brk]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.old_cnt]
                mem64[state + defs.State.cur_cnt_lbl] = op
                goto .done
            end

            if kind == defs.NK_FOR_RANGE then
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_h] = r0
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_c] = r0
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_e] = r0

                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_aux = mem32[r0 + defs.Sym.slot]     // loop var slot
                s_aux2 = mem32[r0 + defs.Sym.type_id] // loop var type_id

                // Evaluate lo -> slot
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke emit_expr.expr
                a0 := s_aux
                invoke emit_slots.store_slot_t0

                // Evaluate hi -> constant 0..4095 fast path (no spill!) or frame.e<depth>
                s_aux3 = 0
                a0 = mem32[s_np + defs.AstNode.b]
                invoke emit_expr.classify_simple_rhs
                if r0 == 1 then
                    op = 4095
                    if r1 <=u op then
                        s_aux3 = 1
                        mem64[stack + frame.rv] = r1
                    end
                end
                if s_aux3 == 0 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke emit_expr.expr
                    a0 := s_depth
                    invoke emit_slots.emit_spill_e_t0
                end

                op = mem64[state + defs.State.cur_brk_lbl]
                mem64[stack + frame.old_brk] = op
                op = mem64[state + defs.State.cur_cnt_lbl]
                mem64[stack + frame.old_cnt] = op

                op = mem64[stack + frame.lbl_e]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.lbl_c]
                mem64[state + defs.State.cur_cnt_lbl] = op

                // Emit leading loop invariant / decreases annotations before loop header label
                a0 = mem32[s_np + defs.AstNode.c]
                invoke emit_loop_proves

                // .L<head>:
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                if s_aux3 ~= 0 then
                    // Constant bound 0..4095: compare loop var directly against immediate!
                    a0 := s_aux
                    invoke emit_slots.get_slot_reg
                    mem64[stack + frame.rk] = r0
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        addr.near @a0, codegen.s_if_rs_pfx
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.rk]
                        invoke hsys.out_u64
                    else
                        a0 := s_aux
                        invoke emit_slots.load_slot_t0
                        addr.near @a0, codegen.s_if_t0_pfx
                        invoke hsys.out_cstr
                    end
                    a0 := s_aux2
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    a0 = defs.OP_GE
                    if kind == defs.TY_INT then
                        a1 = 1
                    else
                        a1 = 0
                    end
                    a2 = 0
                    invoke emit_expr.emit_cmp_op
                    a0 = mem64[stack + frame.rv]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_then_goto_l
                    invoke hsys.out_cstr
                else
                    // Reload hi into t1 and exit if loop var >= hi (signed or unsigned)
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e

                    a0 := s_aux
                    invoke emit_slots.get_slot_reg
                    mem64[stack + frame.rk] = r0
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        addr.near @a0, codegen.s_if_rs_pfx
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.rk]
                        invoke hsys.out_u64
                        a0 := s_aux2
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        a0 = defs.OP_GE
                        if kind == defs.TY_INT then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        a2 = 0
                        invoke emit_expr.emit_cmp_op
                        addr.near @a0, codegen.s_t1_then_goto_l
                        invoke hsys.out_cstr
                    else
                        a0 := s_aux
                        invoke emit_slots.load_slot_t0
                        a0 := s_aux2
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_INT then
                            addr.near @a0, codegen.s_if_ges_goto
                        else
                            addr.near @a0, codegen.s_if_geu_goto
                        end
                        invoke hsys.out_cstr
                    end
                end
                a0 = mem64[stack + frame.lbl_e]
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr

                // Body at depth (const hi) or depth + 1 (preserves e<depth> = hi; not in tail position)
                op = mem64[state + defs.State.defer_loop_base]
                mem64[stack + frame.old_dlb] = op
                op = mem64[state + defs.State.defer_cnt]
                mem64[state + defs.State.defer_loop_base] = op
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_depth
                if s_aux3 == 0 then
                    a1 += 1
                end
                a2 = 0
                invoke stmt
                op = mem64[stack + frame.old_dlb]
                mem64[state + defs.State.defer_loop_base] = op

                // .L<cont>: increment loop var
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_c]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                a0 := s_aux
                invoke emit_slots.get_slot_reg
                if r0 <u codegen.GP_SLOT_LIMIT then
                    mem64[stack + frame.rk] = r0
                    a0 := s_aux2
                    invoke emit_slots.is_u32_type
                    mem64[stack + frame.rv] = r0
                    addr.near @a0, codegen.s_rs_ind
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.rk]
                    invoke hsys.out_u64
                    kind = mem64[stack + frame.rv]
                    if kind ~= 0 then
                        addr.near @a0, codegen.s_colon32
                        invoke hsys.out_cstr
                    end
                    addr.near @a0, codegen.s_add_eq_sp
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_one_nl
                    invoke hsys.out_cstr
                    kind = mem64[stack + frame.rv]
                    if kind == 0 then
                        a0 := s_aux2
                        a1 = mem64[stack + frame.rk]
                        invoke emit_slots.normalize_rs
                    end
                else
                    a0 := s_aux
                    invoke emit_slots.load_slot_t0
                    a0 := s_aux2
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_inc
                        invoke hsys.out_cstr
                    else
                        addr.near @a0, codegen.s_t0_inc
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke emit_slots.normalize_t0
                    end
                    a0 := s_aux
                    invoke emit_slots.store_slot_t0
                end

                // goto .L<head>
                addr.near @a0, codegen.s_goto_l
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_h]
                invoke hsys.out_u64
                invoke hsys.out_nl

                // .L<end>:
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                op = mem64[stack + frame.old_brk]
                mem64[state + defs.State.cur_brk_lbl] = op
                op = mem64[stack + frame.old_cnt]
                mem64[state + defs.State.cur_cnt_lbl] = op
                goto .done
            end

            if kind == defs.NK_BREAK then
                op = mem64[state + defs.State.defer_loop_base]
                kind = mem64[state + defs.State.defer_cnt]
                if kind >u op then
                    a0 := op
                    a1 := s_depth
                    invoke emit_defers_down_to
                end
                addr.near @a0, codegen.s_goto_l
                invoke hsys.out_cstr
                a0 = mem64[state + defs.State.cur_brk_lbl]
                invoke hsys.out_u64
                invoke hsys.out_nl
                goto .done
            end

            if kind == defs.NK_CONTINUE then
                op = mem64[state + defs.State.defer_loop_base]
                kind = mem64[state + defs.State.defer_cnt]
                if kind >u op then
                    a0 := op
                    a1 := s_depth
                    invoke emit_defers_down_to
                end
                addr.near @a0, codegen.s_goto_l
                invoke hsys.out_cstr
                a0 = mem64[state + defs.State.cur_cnt_lbl]
                invoke hsys.out_u64
                invoke hsys.out_nl
                goto .done
            end

            if kind == defs.NK_RETURN then
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    invoke emit_inline.cur_inl_frame
                    mem64[stack + frame.lbl_h] = r0
                    s_aux = mem32[s_np + defs.AstNode.a]
                    if s_aux ~= 0 then
                        kind = mem64[r0 + defs.InlFrame.is_void]
                        if kind == 0 then
                            a0 := s_aux
                            a1 := s_depth
                            invoke emit_expr.expr
                        end
                    end
                    kind = mem64[stack + frame.is_tail]
                    if kind == 0 then
                        addr.near @a0, codegen.s_goto_l
                        invoke hsys.out_cstr
                        op = mem64[stack + frame.lbl_h]
                        a0 = mem64[op + defs.InlFrame.ret_lbl]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    end
                    goto .done
                end
                s_aux = mem32[s_np + defs.AstNode.a]
                s_aux2 = mem32[s_np + defs.AstNode.b]
                if s_aux ~= 0 then
                    if s_aux2 ~= 0 then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            a2 = 0
                            invoke emit_vec.vec_expr
                            addr.near @a0, codegen.s_vec_to_t0_lo
                            invoke hsys.out_cstr
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke emit_expr.expr
                        end
                        a0 := s_depth
                        invoke emit_slots.emit_spill_e_t0
                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            a2 = 0
                            invoke emit_vec.vec_expr
                            addr.near @a0, codegen.s_vec_to_t0_lo
                            invoke hsys.out_cstr
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a1 += 1
                            invoke emit_expr.expr
                        end
						// Consume the temporary before ret1 overwrites arg1 (A64) or arg2 (SysV).
						a0 := s_depth
						invoke emit_slots.emit_reload_r0_e
						addr.near @a0, codegen.s_r1_mov_t0
						invoke hsys.out_cstr
                    else
                        a0 := s_aux
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        op = mem32[r0 + defs.AstNode.op]
                        if kind == defs.NK_CALL then
                            if op == 0 then
                                a0 := s_aux
                                invoke emit_inline.can_inline_leaf
                                if r0 == 0 then
                                    a0 := s_aux
                                    a1 := s_depth
                                    a2 = 0
                                    invoke emit_expr.call_raw
                                    // Normalize sub-64-bit scalar returns from extern "c" / extern "asm" callees
                                    a0 := s_aux
                                    invoke parser.node_ptr
                                    op = mem32[r0 + defs.AstNode.type_id]
                                    mem64[stack + frame.rk] = op
                                    a0 = mem32[r0 + defs.AstNode.d]
                                    if a0 ~= 0 then
                                        invoke sema.sym_ptr
                                        kind = mem32[r0 + defs.Sym.flags]
                                        kind &= defs.SFLG_EXTERN_C | defs.SFLG_EXTERN_ASM
                                        if kind ~= 0 then
                                            a0 = mem64[stack + frame.rk]
                                            invoke emit_slots.repr_type
                                            kind = mem32[r0 + defs.TypeDesc.kind]
                                            op = mem32[r0 + defs.TypeDesc.size]
                                            if kind == defs.TY_INT then
                                                goto .ret_ext_norm
                                            elseif kind == defs.TY_UINT then
                                                goto .ret_ext_norm
                                            elseif kind == defs.TY_ENUM then
                                            .ret_ext_norm:
                                                if op <u 8 then
                                                    addr.near @a0, codegen.s_t0_mov_r0
                                                    invoke hsys.out_cstr
                                                    a0 = mem64[stack + frame.rk]
                                                    invoke emit_slots.normalize_t0
                                                    addr.near @a0, codegen.s_r0_mov_t0
                                                    invoke hsys.out_cstr
                                                end
                                            end
                                        end
                                    end
                                    goto .ret_val_done
                                end
                            end
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        mem64[stack + frame.rk] = a0
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            a2 = 0
                            invoke emit_vec.vec_expr
                            a0 = mem64[stack + frame.rk]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.size]
                            if kind == 8 then
                                addr.near @a0, codegen.s_vec_to_r0_lo
                            else
                                addr.near @a0, codegen.s_vec_to_r01
                            end
                            invoke hsys.out_cstr
                            goto .ret_val_done
                        end
						a0 = mem64[stack + frame.rk]
						invoke emit_slots.is_span
						if r0 ~= 0 then
							a0 := s_aux
							a1 := s_depth
							invoke emit_expr.expr
							addr.near @a0, codegen.s_span_ret
							invoke hsys.out_cstr
							goto .ret_val_done
						end
                        // Direct simple returns: `return <imm>` or `return <r_sK>` without t0 bounce
                        a0 := s_aux
                        invoke emit_expr.classify_simple_rhs
                        if r0 == 1 then
                            op = 65535
                            if r1 <=u op then
                                mem64[stack + frame.rv] = r1
                                addr.near @a0, codegen.s_r0_eq_imm
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                goto .ret_val_done
                            end
                        elseif r0 == 2 then
                            a0 := r1
                            invoke emit_slots.get_slot_reg
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, codegen.s_r0_mov_rs
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                goto .ret_val_done
                            end
                        end
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                        addr.near @a0, codegen.s_r0_mov_t0
                        invoke hsys.out_cstr
                    .ret_val_done:
                    end
                end
                kind = mem64[state + defs.State.defer_cnt]
                if kind ~= 0 then
                    op = 0
                    mem64[stack + frame.rv] = op
                    if s_aux2 ~= 0 then
                        op = 1
                        mem64[stack + frame.rv] = op
                    elseif s_aux ~= 0 then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_SPAN then
                            mem64[stack + frame.rv] = kind
                        elseif kind == defs.TY_CONST_SPAN then
                            mem64[stack + frame.rv] = kind
                        elseif kind == defs.TY_VEC then
                            kind = mem32[r0 + defs.TypeDesc.size]
                            if kind >u 8 then
                                op = 1
                                mem64[stack + frame.rv] = op
                            end
                        end
                    end
                    if s_aux ~= 0 then
                        addr.near @a0, codegen.s_save_dr0
                        invoke hsys.out_cstr
                        op = mem64[stack + frame.rv]
                        if op ~= 0 then
                            addr.near @a0, codegen.s_save_dr1
                            invoke hsys.out_cstr
                        end
                    end
                    a0 = 0
                    a1 := s_depth
                    invoke emit_defers_down_to
                    if s_aux ~= 0 then
                        addr.near @a0, codegen.s_load_dr0
                        invoke hsys.out_cstr
                        op = mem64[stack + frame.rv]
                        if op ~= 0 then
                            addr.near @a0, codegen.s_load_dr1
                            invoke hsys.out_cstr
                        end
                    end
                end
                kind = mem64[stack + frame.is_tail]
                if kind == 0 then
                    addr.near @a0, codegen.s_goto_l
                    invoke hsys.out_cstr
                    a0 = mem64[state + defs.State.cur_ret_lbl]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                else
                    kind = mem64[state + defs.State.defer_cnt]
                    if kind ~= 0 then
                        addr.near @a0, codegen.s_goto_l
                        invoke hsys.out_cstr
                        a0 = mem64[state + defs.State.cur_ret_lbl]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    end
                end
                goto .done
            end

            if kind == defs.NK_MATCH then
				// Dense matches rename .L labels across the function, including raw text.
				op = mem64[state + defs.State.cur_fn_e_reg_tbl]
				op = mem64[op + codegen.TempHomes.assembly]
				if op ~= 0 then
					goto .ordinary_match
				end
                // Opt 3: Dense integer match -> PC-relative i32 jump table in rodata
                a0 := s_np
                a1 := s_depth
                a2 = mem64[stack + frame.is_tail]
                invoke try_emit_dense_match
                if r0 ~= 0 then
                    goto .done
                end

            .ordinary_match:
                // Check if all arm patterns are within portable Sapphire `match` range (0..4095)
                s_aux = mem32[s_np + defs.AstNode.b]    // cur NK_WHEN_ARM
                s_aux3 = 0                              // arm_cnt
                kind = 1
                mem64[stack + frame.rk] = kind          // can_match = 1
                while s_aux ~= 0 do
                    s_aux3 += 1
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.a] // first label
                    while s_aux2 ~= 0 do
                        a0 := s_aux2
                        invoke parser.node_ptr
                        kind = mem64[r0 + defs.AstNode.val]
                        if kind >u 4095 then
                            kind = 0
                            mem64[stack + frame.rk] = kind
                        end
                        s_aux2 = mem32[r0 + defs.AstNode.next]
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end

                kind = mem64[stack + frame.rk]
                if kind ~= 0 then
                    if s_aux3 ~= 0 then
                        // Fast path: emit native Sapphire `match t0` / `when ... goto .L<arm>`
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke emit_expr.expr

                        // Reserve arm_cnt consecutive labels for arm bodies: base_lbl .. base_lbl + arm_cnt - 1
                        kind = mem64[state + defs.State.next_lbl]
                        mem64[stack + frame.lbl_c] = kind
                        op := kind
                        op += s_aux3
                        mem64[state + defs.State.next_lbl] = op

                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl_e] = r0     // match end label
                        a0 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            invoke emit_slots.alloc_lbl
                            mem64[stack + frame.lbl_h] = r0 // else label
                        else
                            kind = mem64[stack + frame.lbl_e]
                            mem64[stack + frame.lbl_h] = kind
                        end

                        addr.near @a0, codegen.s_match_t0
                        invoke hsys.out_cstr

                        // Emit `when v0, v1 goto .L<base_lbl + i>` for each arm
                        s_aux = mem32[s_np + defs.AstNode.b]
                        s_aux3 = mem64[stack + frame.lbl_c] // cur arm label
                        while s_aux ~= 0 do
                            addr.near @a0, codegen.s_when_pfx
                            invoke hsys.out_cstr
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux2 = mem32[r0 + defs.AstNode.a]
                            kind = 0
                            mem64[stack + frame.rv] = kind  // label index within arm
                            while s_aux2 ~= 0 do
                                kind = mem64[stack + frame.rv]
                                if kind ~= 0 then
                                    kind += 1
                                    mem64[stack + frame.rv] = kind
                                    addr.near @a0, codegen.s_comma_sp
                                    invoke hsys.out_cstr
                                else
                                    kind = 1
                                    mem64[stack + frame.rv] = kind
                                end
                                a0 := s_aux2
                                invoke parser.node_ptr
                                a0 = mem64[r0 + defs.AstNode.val]
                                invoke hsys.out_u64
                                a0 := s_aux2
                                invoke parser.node_ptr
                                s_aux2 = mem32[r0 + defs.AstNode.next]
                            end
                            addr.near @a0, codegen.s_when_goto_l
                            invoke hsys.out_cstr
                            a0 := s_aux3
                            invoke hsys.out_u64
                            invoke hsys.out_nl

                            s_aux3 += 1
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                        end

                        addr.near @a0, codegen.s_else_goto_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_end_nl
                        invoke hsys.out_cstr

                        // Emit arm bodies
                        s_aux = mem32[s_np + defs.AstNode.b]
                        s_aux3 = mem64[stack + frame.lbl_c]
                        while s_aux ~= 0 do
                            addr.near @a0, codegen.s_lbl_def
                            invoke hsys.out_cstr
                            a0 := s_aux3
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_colon_nl
                            invoke hsys.out_cstr

                            a0 := s_aux
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.b]
                            a1 := s_depth
                            a2 = mem64[stack + frame.is_tail]
                            invoke stmt

                            addr.near @a0, codegen.s_goto_l
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl_e]
                            invoke hsys.out_u64
                            invoke hsys.out_nl

                            s_aux3 += 1
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                        end

                        // Optional else block
                        a0 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            addr.near @a0, codegen.s_lbl_def
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl_h]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_colon_nl
                            invoke hsys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.c]
                            a1 := s_depth
                            a2 = mem64[stack + frame.is_tail]
                            invoke stmt
                        end

                        // .L<end>:
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_e]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                        goto .done
                    end
                end

                // Fallback path (negative or >4095 patterns): evaluate selector once -> spill to frame.e<depth>
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke emit_expr.expr
                a0 := s_depth
                invoke emit_slots.emit_spill_e_t0

                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl_e] = r0     // match end label

                s_aux = mem32[s_np + defs.AstNode.b] // cur NK_WHEN_ARM
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.a] // first label
                    s_aux3 = mem32[r0 + defs.AstNode.b] // arm body

                    invoke emit_slots.alloc_lbl
                    mem64[stack + frame.lbl_h] = r0     // next arm label

                    // Load selector into t0
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t0_e

                    // Check single-label vs multi-label arm
                    a0 := s_aux2
                    invoke parser.node_ptr
                    op = mem32[r0 + defs.AstNode.next]
                    if op == 0 then
                        // Single label: if t0 ~= val then goto .L<next> end
                        a0 = mem64[r0 + defs.AstNode.val]
                        invoke emit_slots.load_imm_t1
                        addr.near @a0, codegen.s_if_neq_goto
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_end_nl
                        invoke hsys.out_cstr
                    else
                        // Multi-label: if t0 == val_i then goto .L<body> end ... goto .L<next>; .L<body>:
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl_c] = r0 // body label
                        while s_aux2 ~= 0 do
                            a0 := s_aux2
                            invoke parser.node_ptr
                            a0 = mem64[r0 + defs.AstNode.val]
                            invoke emit_slots.load_imm_t1
                            addr.near @a0, codegen.s_if_eq_goto
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl_c]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            addr.near @a0, codegen.s_end_nl
                            invoke hsys.out_cstr
                            a0 := s_aux2
                            invoke parser.node_ptr
                            s_aux2 = mem32[r0 + defs.AstNode.next]
                        end
                        addr.near @a0, codegen.s_goto_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_h]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.lbl_c]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    end

                    // Arm body (scoped, no fallthrough)
                    a0 := s_aux3
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt

                    addr.near @a0, codegen.s_goto_l
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl_e]
                    invoke hsys.out_u64
                    invoke hsys.out_nl

                    addr.near @a0, codegen.s_lbl_def
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl_h]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_colon_nl
                    invoke hsys.out_cstr

                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end

                // Optional else block
                a0 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                end

                // .L<end>:
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.lbl_e]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr
                goto .done
            end

            if kind == defs.NK_CONST_IF then
                op = mem64[s_np + defs.AstNode.val]
                if op == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                elseif op == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    a1 := s_depth
                    a2 = mem64[stack + frame.is_tail]
                    invoke stmt
                end
                goto .done
            end

            if kind == defs.NK_CONST_FOR then
                s_aux = mem32[s_np + defs.AstNode.d]
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    a1 := s_depth
                    a2 = 0
                    invoke stmt
                    s_aux := s_aux2
                end
                goto .done
            end

			if kind == defs.NK_ASM_TARGET then
				op = mem64[state + defs.State.cur_fn_e_reg_tbl]
				op = mem64[op + codegen.TempHomes.target]
				kind = mem32[s_np + defs.AstNode.op]
				if op == 0 then
					goto .asm_bindings
				elseif op == kind then
					goto .asm_bindings
				elseif op >=u defs.ASM_TGT_SYSV_X64 then
					if op <u defs.ASM_TGT_AAPCS64 then
						op = defs.ASM_TGT_X86_64
					else
						op = defs.ASM_TGT_AARCH64
					end
					if op == kind then
						goto .asm_bindings
					end
				end
				goto .done
			elseif kind == defs.NK_ASM_PORTABLE then
			.asm_bindings:
                a0 := s_np
                a1 := s_depth
                invoke emit_expr.emit_asm_portable
                goto .done
            end

            if kind == defs.NK_RAW_ASM then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                if a1 ~= 0 then
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                end
                goto .done
            end

            if kind == defs.NK_EXPR_STMT then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_vec_type
                if r0 ~= 0 then
                    a0 := s_aux
                    a1 := s_depth
                    a2 = 0
                    invoke emit_vec.vec_expr
                else
                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.expr
                end
            end
        .done:
        end
        ret
    end

// Helper: try to lower dense integer NK_MATCH to PC-relative i32 jump table in rodata
// try_emit_dense_match(np: arg0, depth: arg1, is_tail: arg2, state) -> ret0 (1 if emitted, 0 if fell back)
contract try_emit_dense_match
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
try_emit_dense_match:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_np @ abi.s0, s_arm @ abi.s1, s_lbl @ abi.s2, s_entries @ abi.s3, s_i @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(depth: u64, is_tail: u64, arm_cnt: u64, lbl_cnt: u64, min_val: u64, max_val: u64, span: u64, base_lbl: u64, end_lbl: u64, else_lbl: u64, jt_id: u64, fn_sym_id: u64), align 16
            s_np := a0
            mem64[stack + frame.depth] = a1
            mem64[stack + frame.is_tail] = a2

            // Pass 1: count arms, labels, and compute signed [min_val, max_val]
            t0 = 0
            mem64[stack + frame.arm_cnt] = t0
            mem64[stack + frame.lbl_cnt] = t0
            mem64[stack + frame.min_val] = t0
            mem64[stack + frame.max_val] = t0
            s_arm = mem32[s_np + defs.AstNode.b]
            while s_arm ~= 0 do
                t0 = mem64[stack + frame.arm_cnt]
                t0 += 1
                mem64[stack + frame.arm_cnt] = t0
                a0 := s_arm
                invoke parser.node_ptr
                s_lbl = mem32[r0 + defs.AstNode.a]
                while s_lbl ~= 0 do
                    a0 := s_lbl
                    invoke parser.node_ptr
                    t0 = mem64[r0 + defs.AstNode.val]
                    t1 = mem64[stack + frame.lbl_cnt]
                    if t1 == 0 then
                        mem64[stack + frame.min_val] = t0
                        mem64[stack + frame.max_val] = t0
                    else
                        a0 = mem64[stack + frame.min_val]
                        if t0 <s a0 then
                            mem64[stack + frame.min_val] = t0
                        end
                        a0 = mem64[stack + frame.max_val]
                        if t0 >s a0 then
                            mem64[stack + frame.max_val] = t0
                        end
                    end
                    t1 += 1
                    mem64[stack + frame.lbl_cnt] = t1
                    a0 := s_lbl
                    invoke parser.node_ptr
                    s_lbl = mem32[r0 + defs.AstNode.next]
                end
                a0 := s_arm
                invoke parser.node_ptr
                s_arm = mem32[r0 + defs.AstNode.next]
            end

            // Check thresholds: arm_cnt >= 6, lbl_cnt > 0, (max - min) <= 512, density >= 50%
            t0 = mem64[stack + frame.arm_cnt]
            if t0 <u 6 then
                r0 = 0
                goto .done
            end
            t0 = mem64[stack + frame.lbl_cnt]
            if t0 == 0 then
                r0 = 0
                goto .done
            end
            t0 = mem64[stack + frame.max_val]
            t1 = mem64[stack + frame.min_val]
            t0 -= t1
            if t0 >u 512 then
                r0 = 0
                goto .done
            end
            t0 += 1
            mem64[stack + frame.span] = t0
            t1 = mem64[stack + frame.lbl_cnt]
            t1 <<= 1
            if t1 <u t0 then
                r0 = 0
                goto .done
            end

            // Allocate and zero entries[span] (u64 each)
            a0 := t0
            a0 <<= 3
            invoke hsys.alloc
            s_entries := r0
            s_i = 0
            t0 = mem64[stack + frame.span]
            t1 = 0
            while s_i <u t0 do
                mem64[s_entries + s_i * 8] = t1
                s_i += 1
            end

            // Pass 2: populate 1-based arm index to detect duplicate keys
            s_arm = mem32[s_np + defs.AstNode.b]
            s_i = 1
            while s_arm ~= 0 do
                a0 := s_arm
                invoke parser.node_ptr
                s_lbl = mem32[r0 + defs.AstNode.a]
                while s_lbl ~= 0 do
                    a0 := s_lbl
                    invoke parser.node_ptr
                    t0 = mem64[r0 + defs.AstNode.val]
                    t1 = mem64[stack + frame.min_val]
                    t0 -= t1
                    t1 = mem64[s_entries + t0 * 8]
                    if t1 ~= 0 then
                        r0 = 0
                        goto .done
                    end
                    mem64[s_entries + t0 * 8] = s_i
                    a0 := s_lbl
                    invoke parser.node_ptr
                    s_lbl = mem32[r0 + defs.AstNode.next]
                end
                s_i += 1
                a0 := s_arm
                invoke parser.node_ptr
                s_arm = mem32[r0 + defs.AstNode.next]
            end

            // Committed! Reserve labels: base_lbl .. base_lbl + arm_cnt - 1, end_lbl, else_lbl
            t0 = mem64[state + defs.State.next_lbl]
            mem64[stack + frame.base_lbl] = t0
            t1 = mem64[stack + frame.arm_cnt]
            t0 += t1
            mem64[state + defs.State.next_lbl] = t0

            invoke emit_slots.alloc_lbl
            mem64[stack + frame.end_lbl] = r0
            a0 = mem32[s_np + defs.AstNode.c]
            if a0 ~= 0 then
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.else_lbl] = r0
            else
                t0 = mem64[stack + frame.end_lbl]
                mem64[stack + frame.else_lbl] = t0
            end

            // Map 1-based arm indices -> label numbers (0 -> else_lbl)
            s_i = 0
            t0 = mem64[stack + frame.span]
            while s_i <u t0 do
                t1 = mem64[s_entries + s_i * 8]
                if t1 == 0 then
                    t1 = mem64[stack + frame.else_lbl]
                else
                    t1 -= 1
                    a0 = mem64[stack + frame.base_lbl]
                    t1 += a0
                end
                mem64[s_entries + s_i * 8] = t1
                s_i += 1
            end

            // Record JtDesc for inline text emission right after the owning function
            t0 = mem64[state + defs.State.jt_cnt]
            t0 += 1
            mem64[state + defs.State.jt_cnt] = t0
            mem64[stack + frame.jt_id] = t0

            a0 = mem64[state + defs.State.cur_fn_node]
            invoke parser.node_ptr
            t0 = mem32[r0 + defs.AstNode.d]
            mem64[stack + frame.fn_sym_id] = t0

            a0 = codegen.JtDesc.SIZE
            invoke hsys.alloc
            t0 = 0
            mem64[r0 + codegen.JtDesc.next] = t0
            t0 = mem64[stack + frame.jt_id]
            mem64[r0 + codegen.JtDesc.jt_id] = t0
            t0 = mem64[stack + frame.fn_sym_id]
            mem64[r0 + codegen.JtDesc.fn_sym_id] = t0
            t0 = mem64[stack + frame.span]
            mem64[r0 + codegen.JtDesc.span] = t0
            mem64[r0 + codegen.JtDesc.entries] = s_entries

            t0 = mem64[state + defs.State.jt_tail]
            if t0 == 0 then
                mem64[state + defs.State.jt_head] = r0
            else
                mem64[t0 + codegen.JtDesc.next] = r0
            end
            mem64[state + defs.State.jt_tail] = r0

            t0 = 1
            mem64[state + defs.State.cur_fn_has_jt] = t0

            // Evaluate selector into t0
            a0 = mem32[s_np + defs.AstNode.a]
            a1 = mem64[stack + frame.depth]
            invoke emit_expr.expr

            // Bias selector by min_val if min_val != 0
            t0 = mem64[stack + frame.min_val]
            if t0 ~= 0 then
                t1 = 4095
                if t0 >s 0 then
                    if t0 <=u t1 then
                        addr.near @a0, codegen.s_t0_sub_imm
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.min_val]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        goto .bias_done
                    end
                elseif t0 <s 0 then
                    a0 = 0
                    a0 -= t0
                    if a0 <=u t1 then
                        mem64[stack + frame.min_val] = a0
                        addr.near @a0, codegen.s_t0_add_imm
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.min_val]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        goto .bias_done
                    end
                end
                a0 = mem64[stack + frame.min_val]
                invoke emit_slots.load_imm_t1
                addr.near @a0, codegen.s_t0_sub_t1
                invoke hsys.out_cstr
            .bias_done:
            end

            // Bounds check: if t0 >=u <span_u> then goto .L<else_lbl> end
            addr.near @a0, codegen.s_if_geu_imm
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.span]
            invoke hsys.out_u64
            addr.near @a0, codegen.s_then_goto_l
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.else_lbl]
            invoke hsys.out_u64
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr

            // PC-relative i32 jump table dispatch
            addr.near @a0, codegen.s_jt_addr
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke emit_expr.sym_name
            addr.near @a0, codegen.s_jt_mid
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke hsys.out_u64
            invoke hsys.out_nl

            addr.near @a0, codegen.s_jt_load_add
            invoke hsys.out_cstr

            addr.near @a0, codegen.s_jt_disp_1
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke emit_expr.sym_name
            addr.near @a0, codegen.s_jt_mid
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke hsys.out_u64
            addr.near @a0, codegen.s_jt_disp_2
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.fn_sym_id]
            invoke emit_expr.sym_name
            addr.near @a0, codegen.s_jt_mid
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.jt_id]
            invoke hsys.out_u64
            addr.near @a0, codegen.s_jt_disp_3
            invoke hsys.out_cstr

            // Emit arm bodies
            s_arm = mem32[s_np + defs.AstNode.b]
            s_i = mem64[stack + frame.base_lbl]
            while s_arm ~= 0 do
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 := s_i
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                a0 := s_arm
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.b]
                a1 = mem64[stack + frame.depth]
                a2 = mem64[stack + frame.is_tail]
                invoke stmt

                addr.near @a0, codegen.s_goto_l
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.end_lbl]
                invoke hsys.out_u64
                invoke hsys.out_nl

                s_i += 1
                a0 := s_arm
                invoke parser.node_ptr
                s_arm = mem32[r0 + defs.AstNode.next]
            end

            // Optional else block
            a0 = mem32[s_np + defs.AstNode.c]
            if a0 ~= 0 then
                addr.near @a0, codegen.s_lbl_def
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.else_lbl]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.c]
                a1 = mem64[stack + frame.depth]
                a2 = mem64[stack + frame.is_tail]
                invoke stmt
            end

            // .L<end_lbl>:
            addr.near @a0, codegen.s_lbl_def
            invoke hsys.out_cstr
            a0 = mem64[stack + frame.end_lbl]
            invoke hsys.out_u64
            addr.near @a0, codegen.s_colon_nl
            invoke hsys.out_cstr

            r0 = 1
        .done:
        end
        ret
    end

// Helper: emit compound ALU op `t0 <op>= t1` + normalize
contract compound_op
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
compound_op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_op @ abi.s0, s_tid @ abi.s1, s_u32 @ abi.s2, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_op := a0
            s_tid := a1
            a0 := s_tid
            invoke emit_slots.repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_FLOAT then
                match s_op
                when defs.TK_PLUS_EQ then
                    a0 = defs.OP_ADD
                when defs.TK_MINUS_EQ then
                    a0 = defs.OP_SUB
                when defs.TK_STAR_EQ then
                    a0 = defs.OP_MUL
                else
                    a0 = defs.OP_DIV
                end
                if s_tid == defs.TY_ID_F32 then
                    a1 = 1
                else
                    a1 = 0
                end
                invoke emit_expr.fp_binop
                goto .done
            end
            a0 := s_tid
            invoke emit_slots.is_u32_type
            s_u32 := r0
            match s_op
            when defs.TK_PLUS_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_add_t1
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_t0_add_t1
                    invoke hsys.out_cstr
                    a0 := s_tid
                    invoke emit_slots.normalize_t0
                end
            when defs.TK_MINUS_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_sub_t1
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_t0_sub_t1
                    invoke hsys.out_cstr
                    a0 := s_tid
                    invoke emit_slots.normalize_t0
                end
            when defs.TK_STAR_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_mul_t1
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_t0_mul_t1
                    invoke hsys.out_cstr
                    a0 := s_tid
                    invoke emit_slots.normalize_t0
                end
            when defs.TK_SLASH_EQ then
                a0 = defs.OP_DIV
                a1 := s_tid
                invoke emit_expr.int_divmod
            when defs.TK_AMP_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_and_t1
                else
                    addr.near @a0, codegen.s_t0_and_t1
                end
                invoke hsys.out_cstr
            when defs.TK_PIPE_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_or_t1
                else
                    addr.near @a0, codegen.s_t0_or_t1
                end
                invoke hsys.out_cstr
            when defs.TK_CARET_EQ then
                if s_u32 ~= 0 then
                    addr.near @a0, codegen.s_t0_32_xor_t1
                else
                    addr.near @a0, codegen.s_t0_xor_t1
                end
                invoke hsys.out_cstr
            when defs.TK_SHL_EQ then
                a0 = 0
                a1 := s_tid
                invoke emit_slots.var_shift_t0_t1
            when defs.TK_SHR_EQ then
                a0 = 1
                a1 := s_tid
                invoke emit_slots.var_shift_t0_t1
            end
        .done:
        end
        ret
    end

