// tools/hydro/emit_expr.asm — Constant folding, expression/branch/call codegen, addr_expr, strength reduction, div/mod, intrinsics, asm portable, and CPU f32/f64 helpers
// ---- Compile-Time Integer Constant Folding ----
// try_eval_int_const(node_id: arg0, state) -> (ret0 = 1 if folded else 0, ret1 = 64-bit normalized value)
contract try_eval_int_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
try_eval_int_const:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_l @ abi.s1, s_r @ abi.s2, s_kind @ abi.s3, s_sz @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                goto .fail
            end
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_INT_LIT then
                s_l = mem64[s_np + defs.AstNode.val]
                a0 = mem32[s_np + defs.AstNode.type_id]
                if a0 ~= 0 then
                    invoke emit_slots.repr_type
                    s_kind = mem32[r0 + defs.TypeDesc.kind]
                    s_sz = mem32[r0 + defs.TypeDesc.size]
                    goto .norm_ret
                end
                r1 := s_l
                r0 = 1
                goto .done
            end
            if kind == defs.NK_BOOL_LIT then
                r1 = mem64[s_np + defs.AstNode.val]
                r0 = 1
                goto .done
            end
            if kind == defs.NK_SIZEOF then
                r1 = mem64[s_np + defs.AstNode.val]
                r0 = 1
                goto .done
            end
            if kind == defs.NK_ALIGNOF then
                r1 = mem64[s_np + defs.AstNode.val]
                r0 = 1
                goto .done
            end
            if kind == defs.NK_OFFSETOF then
                r1 = mem64[s_np + defs.AstNode.val]
                r0 = 1
                goto .done
            end
            if kind == defs.NK_ENUM_DOT then
                r1 = mem64[s_np + defs.AstNode.val]
                r0 = 1
                goto .done
            end
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_ENUM_VAR then
                        r1 = mem64[s_np + defs.AstNode.val]
                        r0 = 1
                        goto .done
                    elseif kind == defs.SYMK_CONST then
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke sema.is_float_type
                        if r0 == 0 then
                            r1 = mem64[s_np + defs.AstNode.val]
                            r0 = 1
                            goto .done
                        end
                    end
                end
                goto .fail
            end
            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_inline.lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 1 then
                        s_l := r1
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke sema.is_float_type
                        if r0 == 0 then
                            r1 := s_l
                            r0 = 1
                            goto .done
                        end
                    end
                    goto .fail
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                kind = mem32[r0 + defs.Sym.kind]
                if kind == defs.SYMK_CONST then
                    s_l = mem64[r0 + defs.Sym.val]
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke sema.is_float_type
                    if r0 == 0 then
                        r1 := s_l
                        r0 = 1
                        goto .done
                    end
                end
                goto .fail
            end

            if kind == defs.NK_UNARY then
                op = mem32[s_np + defs.AstNode.op]
                if op ~= defs.OP_NEG then
                    if op ~= defs.OP_BITNOT then
                        if op ~= defs.OP_NOT then
                            goto .fail
                        end
                    end
                end
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
                if s_kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke emit_slots.repr_type
                    s_kind = mem32[r0 + defs.TypeDesc.kind]
                end
                s_sz = mem32[r0 + defs.TypeDesc.size]
                if s_kind ~= defs.TY_INT then
                    if s_kind ~= defs.TY_UINT then
                        if s_kind ~= defs.TY_BOOL then
                            goto .fail
                        end
                    end
                end
                a0 = mem32[s_np + defs.AstNode.a]
                invoke try_eval_int_const
                if r0 == 0 then
                    goto .fail
                end
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_NEG then
                    s_l = 0
                    s_l -= r1
                elseif op == defs.OP_BITNOT then
                    s_l := r1
                    op = 0
                    op -= 1
                    s_l ^= op
                else
                    if r1 == 0 then
                        r1 = 1
                    else
                        r1 = 0
                    end
                    r0 = 1
                    goto .done
                end
                goto .norm_ret
            end

            if kind == defs.NK_BINARY then
                // Check result type is integer/bool/enum
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_kind = mem32[r0 + defs.TypeDesc.kind]
                if s_kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke emit_slots.repr_type
                    s_kind = mem32[r0 + defs.TypeDesc.kind]
                end
                s_sz = mem32[r0 + defs.TypeDesc.size]
                if s_kind ~= defs.TY_INT then
                    if s_kind ~= defs.TY_UINT then
                        if s_kind ~= defs.TY_BOOL then
                            goto .fail
                        end
                    end
                end
                // Check LHS type is integer/bool/enum (and capture its kind for comparisons)
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                end
                if kind ~= defs.TY_INT then
                    if kind ~= defs.TY_UINT then
                        if kind ~= defs.TY_BOOL then
                            goto .fail
                        end
                    end
                end
                // Check RHS type is integer/bool/enum
                a0 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                op = mem32[r0 + defs.TypeDesc.kind]
                if op == defs.TY_ENUM then
                    a0 = mem32[r0 + defs.TypeDesc.count]
                    invoke emit_slots.repr_type
                    op = mem32[r0 + defs.TypeDesc.kind]
                end
                if op ~= defs.TY_INT then
                    if op ~= defs.TY_UINT then
                        if op ~= defs.TY_BOOL then
                            goto .fail
                        end
                    end
                end

                // Eval LHS and RHS
                a0 = mem32[s_np + defs.AstNode.a]
                invoke try_eval_int_const
                if r0 == 0 then
                    goto .fail
                end
                s_l := r1
                a0 = mem32[s_np + defs.AstNode.b]
                invoke try_eval_int_const
                if r0 == 0 then
                    goto .fail
                end
                s_r := r1

                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_ADD then
                    s_l += s_r
                    goto .norm_ret
                elseif op == defs.OP_SUB then
                    s_l -= s_r
                    goto .norm_ret
                elseif op == defs.OP_MUL then
                    s_l *= s_r
                    goto .norm_ret
                elseif op == defs.OP_BITAND then
                    s_l &= s_r
                    goto .norm_ret
                elseif op == defs.OP_BITOR then
                    s_l |= s_r
                    goto .norm_ret
                elseif op == defs.OP_BITXOR then
                    s_l ^= s_r
                    goto .norm_ret
                elseif op == defs.OP_SHL then
                    kind := s_sz
                    if kind == 0 then
                        kind = 8
                    end
                    kind <<= 3
                    kind -= 1
                    s_r &= kind
                    while s_r ~= 0 do
                        s_l <<= 1
                        s_r -= 1
                    end
                    goto .norm_ret
                elseif op == defs.OP_SHR then
                    kind := s_sz
                    if kind == 0 then
                        kind = 8
                    end
                    kind <<= 3
                    kind -= 1
                    s_r &= kind
                    if s_kind == defs.TY_INT then
                        while s_r ~= 0 do
                            s_l >>>= 1
                            s_r -= 1
                        end
                    else
                        while s_r ~= 0 do
                            s_l >>= 1
                            s_r -= 1
                        end
                    end
                    goto .norm_ret
                elseif op == defs.OP_DIV then
                    if s_r == 0 then
                        s_l = 0
                        goto .norm_ret
                    end
                    if s_kind == defs.TY_INT then
                        kind = 0
                        kind -= 1
                        if s_r == kind then
                            movi @kind, 0x8000000000000000
                            if s_l == kind then
                                goto .norm_ret
                            end
                        end
                        r0 := s_l
                        if_arch x86
                            cqo
                            idiv @s_r
                        elseif_arch aarch64
                            sdiv @r0, @r0, @s_r
                        end
                        s_l := r0
                    else
                        r0 := s_l
                        if_arch x86
                            xor edx, edx
                            div @s_r
                        elseif_arch aarch64
                            udiv @r0, @r0, @s_r
                        end
                        s_l := r0
                    end
                    goto .norm_ret
                elseif op == defs.OP_MOD then
                    if s_r == 0 then
                        s_l = 0
                        goto .norm_ret
                    end
                    if s_kind == defs.TY_INT then
                        kind = 0
                        kind -= 1
                        if s_r == kind then
                            movi @kind, 0x8000000000000000
                            if s_l == kind then
                                s_l = 0
                                goto .norm_ret
                            end
                        end
                        r0 := s_l
                        if_arch x86
                            cqo
                            idiv @s_r
                            mov @r0, rdx
                        elseif_arch aarch64
                            sdiv @op, @r0, @s_r
                            msub @r0, @op, @s_r, @r0
                        end
                        s_l := r0
                    else
                        r0 := s_l
                        if_arch x86
                            xor edx, edx
                            div @s_r
                            mov @r0, rdx
                        elseif_arch aarch64
                            udiv @op, @r0, @s_r
                            msub @r0, @op, @s_r, @r0
                        end
                        s_l := r0
                    end
                    goto .norm_ret
                elseif op == defs.OP_AND then
                    r1 = 0
                    if s_l ~= 0 then
                        if s_r ~= 0 then
                            r1 = 1
                        end
                    end
                    r0 = 1
                    goto .done
                elseif op == defs.OP_OR then
                    r1 = 0
                    if s_l ~= 0 then
                        r1 = 1
                    elseif s_r ~= 0 then
                        r1 = 1
                    end
                    r0 = 1
                    goto .done
                elseif op == defs.OP_EQ then
                    r1 = 0
                    if s_l == s_r then
                        r1 = 1
                    end
                    r0 = 1
                    goto .done
                elseif op == defs.OP_NEQ then
                    r1 = 0
                    if s_l ~= s_r then
                        r1 = 1
                    end
                    r0 = 1
                    goto .done
                else
                    // Relational comparisons: need LHS signedness
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_ENUM then
                        a0 = mem32[r0 + defs.TypeDesc.count]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                    end
                    op = mem32[s_np + defs.AstNode.op]
                    r1 = 0
                    if kind == defs.TY_INT then
                        if op == defs.OP_LT then
                            if s_l <s s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_LE then
                            if s_l <=s s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_GT then
                            if s_l >s s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_GE then
                            if s_l >=s s_r then
                                r1 = 1
                            end
                        else
                            goto .fail
                        end
                    else
                        if op == defs.OP_LT then
                            if s_l <u s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_LE then
                            if s_l <=u s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_GT then
                            if s_l >u s_r then
                                r1 = 1
                            end
                        elseif op == defs.OP_GE then
                            if s_l >=u s_r then
                                r1 = 1
                            end
                        else
                            goto .fail
                        end
                    end
                    r0 = 1
                    goto .done
                end
            end

        .fail:
            r0 = 0
            r1 = 0
            goto .done

        .norm_ret:
            if s_kind == defs.TY_UINT then
                if s_sz == 1 then
                    s_l = zext8(s_l)
                elseif s_sz == 2 then
                    s_l = zext16(s_l)
                elseif s_sz == 4 then
                    s_l:32 := s_l:32
                end
            elseif s_kind == defs.TY_INT then
                if s_sz == 1 then
                    s_l = sext8(s_l)
                elseif s_sz == 2 then
                    s_l = sext16(s_l)
                elseif s_sz == 4 then
                    s_l = sext32(s_l)
                end
            end
            r1 := s_l
            r0 = 1
        .done:
        end
        ret
    end

// ---- Simple RHS Classifier & Call Detector ----
// classify_simple_rhs(node_id) -> (ret0=kind: 0=complex, 1=imm, 2=scalar_local, 3=inl_rs, 4=inl_e; ret1=val_or_slot_or_reg_or_d)

contract classify_simple_rhs
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
classify_simple_rhs:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_sym @ abi.s1
        let kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .done
            end
            s_sym := a0
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_INT_LIT then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_FLOAT_LIT then
                r0 = 1
                kind = mem32[s_np + defs.AstNode.type_id]
                if kind == defs.TY_ID_F32 then
                    r1 = mem32[s_np + defs.AstNode.a]
                else
                    r1 = mem64[s_np + defs.AstNode.val]
                end
                goto .done
            end
            if kind == defs.NK_BOOL_LIT then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_NIL_LIT then
                r0 = 1
                r1 = 0
                goto .done
            end
            if kind == defs.NK_SIZEOF then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_ALIGNOF then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_OFFSETOF then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_ENUM_DOT then
                r0 = 1
                r1 = mem64[s_np + defs.AstNode.val]
                goto .done
            end
            if kind == defs.NK_BINARY then
                a0 := s_sym
                invoke try_eval_int_const
                goto .done
            elseif kind == defs.NK_UNARY then
                a0 := s_sym
                invoke try_eval_int_const
                goto .done
            end
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_ENUM_VAR then
                        r0 = 1
                        r1 = mem64[s_np + defs.AstNode.val]
                        goto .done
                    elseif kind == defs.SYMK_CONST then
                        kind = mem32[r0 + defs.Sym.type_id]
                        if kind == defs.TY_ID_UNTYPED_FLOAT then
                            kind = mem32[s_np + defs.AstNode.type_id]
                            if kind == defs.TY_ID_F32 then
                                r1 = mem64[r0 + defs.Sym.aux]
                                r0 = 1
                                goto .done
                            end
                        end
                        r1 = mem64[s_np + defs.AstNode.val]
                        r0 = 1
                        goto .done
                    end
                end
            end
            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_inline.lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 1 then
                        goto .done
                    elseif r0 == 2 then
                        r0 = 3
                        goto .done
                    elseif r0 == 3 then
                        r0 = 4
                        goto .done
                    elseif r0 == 4 then
                        r0 = 2
                        goto .done
                    else
                        r0 = 0
                        r1 = 0
                        goto .done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_sym := r0
                kind = mem32[s_sym + defs.Sym.kind]
                if kind == defs.SYMK_CONST then
                    kind = mem32[s_sym + defs.Sym.type_id]
                    if kind == defs.TY_ID_UNTYPED_FLOAT then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            r1 = mem64[s_sym + defs.Sym.aux]
                            r0 = 1
                            goto .done
                        end
                    end
                    r1 = mem64[s_sym + defs.Sym.val]
                    r0 = 1
                    goto .done
                end
                if kind ~= defs.SYMK_LOCAL then
                    if kind ~= defs.SYMK_PARAM then
                        r0 = 0
                        r1 = 0
                        goto .done
                    end
                end
                a0 = mem32[s_sym + defs.Sym.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_SPAN then
                    r0 = 0
                    goto .done
                elseif kind == defs.TY_CONST_SPAN then
                    r0 = 0
                    goto .done
                end
                if kind ~= defs.TY_STRUCT then
                    if kind ~= defs.TY_ARRAY then
                        if kind ~= defs.TY_VEC then
                            r0 = 2
                            r1 = mem32[s_sym + defs.Sym.slot]
                            goto .done
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// norm_const_tid(val: arg0, tid: arg1, state) -> ret0 = val normalized to tid
contract norm_const_tid
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
norm_const_tid:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_val @ abi.s0, s_k @ abi.s1, s_z @ abi.s2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_val := a0
			a0 := a1
			invoke emit_slots.repr_type
			s_k = mem32[r0 + defs.TypeDesc.kind]
			s_z = mem32[r0 + defs.TypeDesc.size]
			if s_k == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke emit_slots.repr_type
				s_k = mem32[r0 + defs.TypeDesc.kind]
				s_z = mem32[r0 + defs.TypeDesc.size]
			end
			if s_k == defs.TY_UINT then
				if s_z == 1 then
					s_val &= 255
				elseif s_z == 2 then
					s_val &= 65535
				elseif s_z == 4 then
					movi @t0, 0xffffffff
					s_val &= t0
				end
			elseif s_k == defs.TY_INT then
				if s_z == 1 then
					s_val = sext8(s_val)
				elseif s_z == 2 then
					s_val = sext16(s_val)
				elseif s_z == 4 then
					s_val = sext32(s_val)
				end
			end
			r0 := s_val
		end
		ret
	end

// type_size(type_id: arg0, state) -> ret0 = TypeDesc.size (0 if type_id == 0)
contract type_size
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
type_size:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			invoke emit_slots.repr_type
			r0 = mem32[r0 + defs.TypeDesc.size]
		.done:
		end
		ret
	end

// type_pure_int_size(type_id: arg0, state) -> ret0 = size if pure integer/enum type else 0
contract type_pure_int_size
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
type_pure_int_size:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
		frame save abi.lr, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			invoke emit_slots.repr_type
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_UINT then
				goto .ok
			elseif kind == defs.TY_INT then
				goto .ok
			elseif kind == defs.TY_ENUM then
				goto .ok
			elseif kind == defs.TY_UNTYPED_INT then
			.ok:
				r0 = mem32[r0 + defs.TypeDesc.size]
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

// classify_simple_store_rhs(rhs_id: arg0, lhs_tid: arg1, state) -> (ret0=kind, ret1=val)
// Like classify_simple_rhs, but also treats a pure integer/enum cast as rematerializable when
// the store width fits entirely within both source and destination widths (cast preserves low
// store_width bytes; no widening/sign-extension is needed for the bytes actually stored).
contract classify_simple_store_rhs
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
classify_simple_store_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_rhs @ abi.s0, s_lhs @ abi.s1, s_np @ abi.s2, s_inner @ abi.s3, s_sw @ abi.s4
		let kind @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_rhs := a0
			s_lhs := a1
			a0 := s_rhs
			invoke classify_simple_rhs
			if r0 ~= 0 then
				goto .done
			end
			if s_rhs == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			a0 := s_rhs
			invoke parser.node_ptr
			s_np := r0
			kind = mem32[s_np + defs.AstNode.kind]
			if kind ~= defs.NK_CAST then
				r0 = 0
				r1 = 0
				goto .done
			end
			s_inner = mem32[s_np + defs.AstNode.a]
			// store_width = type_size(lhs_tid)
			a0 := s_lhs
			invoke type_size
			s_sw := r0
			if s_sw == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			// dst_size = pure int size of cast destination type
			a0 = mem32[s_np + defs.AstNode.type_id]
			invoke type_pure_int_size
			if r0 == 0 then
				goto .reject
			end
			if s_sw >u r0 then
				goto .reject
			end
			// src_size = pure int size of cast source type
			a0 := s_inner
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.type_id]
			invoke type_pure_int_size
			if r0 == 0 then
				goto .reject
			end
			if r0 <u s_sw then
				goto .reject
			end
			// Recurse on inner expression; each cast level must preserve low store_width bytes.
			a0 := s_inner
			a1 := s_lhs
			invoke classify_simple_store_rhs
			goto .done
		.reject:
			r0 = 0
			r1 = 0
		.done:
		end
		ret
	end

// expr_store_rhs(rhs_id: arg0, lhs_tid: arg1, depth: arg2, state) — emit RHS for a memory store.
// Skips redundant trailing width normalization for a pure integer/enum cast when store_width fits
// within both destination and source widths; spill pre-pass (calc_spill_expr NK_CAST) already
// recurses on `.a` at the same depth.
contract expr_store_rhs
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
expr_store_rhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_rhs @ abi.s0, s_lhs @ abi.s1, s_depth @ abi.s2, s_inner @ abi.s3
		let kind @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_rhs := a0
			s_lhs := a1
			s_depth := a2
			if s_rhs == 0 then
				goto .fallback
			end
			a0 := s_rhs
			invoke parser.node_ptr
			kind = mem32[r0 + defs.AstNode.kind]
			if kind ~= defs.NK_CAST then
				goto .fallback
			end
			s_inner = mem32[r0 + defs.AstNode.a]
			a0 := s_lhs
			invoke type_size
			if r0 == 0 then
				goto .fallback
			end
			s_lhs := r0 // store_width
			a0 := s_rhs
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.type_id]
			invoke type_pure_int_size
			if r0 == 0 then
				goto .fallback
			end
			if s_lhs >u r0 then
				goto .fallback
			end
			a0 := s_inner
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.type_id]
			invoke type_pure_int_size
			if r0 == 0 then
				goto .fallback
			end
			if r0 <u s_lhs then
				goto .fallback
			end
			a0 := s_inner
			a1 := s_depth
			invoke expr
			goto .done
		.fallback:
			a0 := s_rhs
			a1 := s_depth
			invoke expr
		.done:
		end
		ret
	end

// classify_simple_lhs(lhs_id: arg0, rhs_id: arg1, state) -> (ret0=kind: 1=imm, 2=slot, 3=inl_rs, 4=inl_e; ret1=val)
// Returns 0 if LHS is complex OR rematerializing it after RHS could observe RHS side effects.
contract classify_simple_lhs
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
classify_simple_lhs:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let s_lhs @ abi.s0, s_rhs @ abi.s1, s_kind @ abi.s2, s_val @ abi.s3, kind @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_lhs := a0
			s_rhs := a1
			a0 := s_lhs
			invoke classify_simple_rhs
			if r0 == 0 then
				// Cast of an integer constant is itself a rematerializable immediate
				a0 := s_lhs
				invoke parser.node_ptr
				s_kind := r0
				kind = mem32[s_kind + defs.AstNode.kind]
				if kind ~= defs.NK_CAST then
					r0 = 0
					r1 = 0
					goto .done
				end
				a0 = mem32[s_kind + defs.AstNode.a]
				invoke classify_simple_rhs
				if r0 ~= 1 then
					r0 = 0
					r1 = 0
					goto .done
				end
				s_val := r1
				// Require BOTH inner and outer cast types to be pure integer/enum (never float or bool!)
				a0 = mem32[s_kind + defs.AstNode.a]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke emit_slots.repr_type
				kind = mem32[r0 + defs.TypeDesc.kind]
				if kind ~= defs.TY_UINT then
					if kind ~= defs.TY_INT then
						if kind ~= defs.TY_ENUM then
							if kind ~= defs.TY_UNTYPED_INT then
								r0 = 0
								r1 = 0
								goto .done
							end
						end
					end
				end
				a0 := s_lhs
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke emit_slots.repr_type
				kind = mem32[r0 + defs.TypeDesc.kind]
				if kind ~= defs.TY_UINT then
					if kind ~= defs.TY_INT then
						if kind ~= defs.TY_ENUM then
							r0 = 0
							r1 = 0
							goto .done
						end
					end
				end
				a0 = mem32[s_kind + defs.AstNode.a]
				invoke parser.node_ptr
				a1 = mem32[r0 + defs.AstNode.type_id]
				a0 := s_val
				invoke norm_const_tid
				s_val := r0
				a0 := s_lhs
				invoke parser.node_ptr
				a1 = mem32[r0 + defs.AstNode.type_id]
				a0 := s_val
				invoke norm_const_tid
				r1 := r0
				r0 = 1
				goto .done
			end
			s_kind := r0
			s_val := r1
			if s_kind == 1 then
				r0 := s_kind
				r1 := s_val
				goto .done
			end
			if s_kind == 2 then
				a0 := s_val
				invoke emit_slots.slot_is_addr_taken
				if r0 ~= 0 then
					r0 = 0
					r1 = 0
					goto .done
				end
				r0 := s_kind
				r1 := s_val
				goto .done
			end
			if s_kind == 3 then
				r0 := s_kind
				r1 := s_val
				goto .done
			end
			a0 := s_rhs
			invoke expr_has_call
			if r0 ~= 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			r0 := s_kind
			r1 := s_val
		.done:
		end
		ret
	end

contract expr_has_call
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
expr_has_call:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_np @ abi.s0, kind @ abi.t0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_CALL then
                r0 = 1
                goto .done
            elseif kind == defs.NK_METHOD_CALL then
                r0 = 1
                goto .done
            end
            if kind == defs.NK_UNARY then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke expr_has_call
                goto .done
            end
            if kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke expr_has_call
                goto .done
            end
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke expr_has_call
                goto .done
            end
            if kind == defs.NK_BINARY then
                kind = mem32[s_np + defs.AstNode.op]
                if kind == defs.OP_DIV then
                    r0 = 1
                    goto .done
                elseif kind == defs.OP_MOD then
                    r0 = 1
                    goto .done
                elseif kind == defs.OP_SHL then
                    r0 = 1
                    goto .done
                elseif kind == defs.OP_SHR then
                    r0 = 1
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.a]
                invoke expr_has_call
                if r0 ~= 0 then
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                invoke expr_has_call
                goto .done
            end
            if kind == defs.NK_SUBSPAN then
                a0 = mem32[s_np + defs.AstNode.c]
                invoke expr_has_call
                if r0 ~= 0 then
                    goto .done
                end
                goto .both_children
            elseif kind == defs.NK_SPAN_CTOR then
                goto .both_children
            elseif kind == defs.NK_INDEX then
            .both_children:
                a0 = mem32[s_np + defs.AstNode.a]
                invoke expr_has_call
                if r0 ~= 0 then
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                invoke expr_has_call
                goto .done
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Exact Spill-Slot Depth Pre-Pass (mirrors lowering rules) ----

contract calc_spill_addr
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_spill_addr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_max @ abi.s2, s_aux @ abi.s3
        let kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_UNARY then
                kind = mem32[s_np + defs.AstNode.op]
                if kind == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end
                r0 = 0
                goto .done
            end

            if kind == defs.NK_FIELD then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                a0 := s_aux
                a1 := s_depth
                if kind == defs.TY_PTR then
                    invoke calc_spill_expr
                elseif kind == defs.TY_CONST_PTR then
                    invoke calc_spill_expr
                elseif kind == defs.TY_SPAN then
                    invoke calc_spill_expr
                elseif kind == defs.TY_CONST_SPAN then
                    invoke calc_spill_expr
                else
                    invoke calc_spill_addr
                end
                goto .done
            end

            if kind == defs.NK_INDEX then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_SPAN then
                    goto .csa_idx_spill
                elseif kind == defs.TY_CONST_SPAN then
                    goto .csa_idx_spill
                elseif kind == defs.TY_PTR then
                    goto .csa_chk_simple_ptr
                elseif kind == defs.TY_CONST_PTR then
                .csa_chk_simple_ptr:
                    a0 := s_aux
                    invoke classify_simple_rhs
                    if r0 ~= 0 then
                        s_max := r0
                        if s_max == 2 then
                            a0 := r1
                            invoke emit_slots.slot_is_addr_taken
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                invoke expr_has_call
                                if r0 ~= 0 then
                                    goto .csa_idx_spill
                                end
                            end
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                .csa_idx_spill:
                    s_max := s_depth
                    s_max += 1
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_expr
                else
                    s_max := s_depth
                    s_max += 1
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_addr
                end
                if r0 >u s_max then
                    s_max := r0
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            r0 = 0
        .done:
        end
        ret
    end

contract calc_spill_expr
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_spill_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_id @ abi.s0, s_np @ abi.s1, s_depth @ abi.s2, s_max @ abi.s3, s_aux @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argc: u64, has_c: u64, idx: u64), align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            s_id := a0
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

			if kind == defs.NK_SUBSPAN then
				goto .span_depth
			elseif kind == defs.NK_SPAN_CTOR then
			.span_depth:
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke calc_spill_expr
				s_max := r0
				s_depth += 1
				kind = mem32[s_np + defs.AstNode.kind]
				if kind == defs.NK_SUBSPAN then
					a0 = mem32[s_np + defs.AstNode.a]
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.type_id]
					invoke emit_slots.is_span
					s_depth += r0
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_depth
				invoke calc_spill_expr
				if r0 >u s_max then
					s_max := r0
				end
				kind = mem32[s_np + defs.AstNode.kind]
				if kind == defs.NK_SUBSPAN then
					s_depth += 1
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_depth
					invoke calc_spill_expr
					if r0 >u s_max then
						s_max := r0
					end
				end
				r0 := s_max
				if s_depth >u s_max then
					r0 := s_depth
				end
				goto .done
			end
            if kind == defs.NK_UNARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    r0 = 0
                    goto .done
                end
                op = mem32[s_np + defs.AstNode.op]
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                if op == defs.OP_ADDR then
                    invoke calc_spill_addr
                else
                    invoke calc_spill_expr
                end
                goto .done
            end

            if kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                goto .done
            end

            if kind == defs.NK_FIELD then
                op = mem32[s_np + defs.AstNode.op]
                if op == 1 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_ENUM_VAR then
                        r0 = 0
                        goto .done
                    elseif kind == defs.SYMK_CONST then
                        r0 = 0
                        goto .done
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke calc_spill_addr
                goto .done
            end

            if kind == defs.NK_RECORD_LIT then
                s_max = 0
                s_aux = mem32[s_np + defs.AstNode.a]
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    mem64[stack + frame.idx] = a0
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.kind]
                    a0 = mem64[stack + frame.idx]
                    if kind == defs.NK_RECORD_LIT then
                        a1 := s_depth
                        a1 += 1
                        if a1 >u s_max then
                            s_max := a1
                        end
                        invoke calc_spill_expr
                    else
                        a1 := s_depth
                        invoke calc_spill_expr
                    end
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_INDEX then
                // Zero-spill scalar indexed load fast paths (mirrors expr NK_INDEX)
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.is_scalar_mem_type
                if r0 ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke emit_slots.get_ptr_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 := s_aux
                    invoke emit_slots.get_local_base_slot
                    if r0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_ident_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .cse_idx_p
                        elseif kind == defs.TY_CONST_PTR then
                        .cse_idx_p:
                            a0 := s_aux
                            a1 := s_depth
                            invoke calc_spill_expr
                            goto .done
                        end
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke calc_spill_addr
                goto .done
            end

            if kind == defs.NK_BINARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    r0 = 0
                    goto .done
                end
                s_aux = mem32[s_np + defs.AstNode.op]
                if s_aux == defs.OP_MUL then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.get_pow2_mul_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.get_pow2_mul_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end
                if s_aux == defs.OP_AND then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    s_max := r0
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke calc_spill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    r0 := s_max
                    goto .done
                end
                if s_aux == defs.OP_OR then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    s_max := r0
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke calc_spill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    r0 := s_max
                    goto .done
                end
                if s_aux == defs.OP_SHL then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_const_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end
                if s_aux == defs.OP_SHR then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_const_shift
                    if r1 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end

                // Mirror fp_expr zero-spill fast paths for f32/f64 + - * /
                if s_aux >=u defs.OP_ADD then
                    if s_aux <=u defs.OP_DIV then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            goto .cse_fp_bin
                        elseif kind == defs.TY_ID_F64 then
                        .cse_fp_bin:
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke get_ident_fp_reg
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke calc_spill_expr
                                goto .done
                            end
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke is_simple_fp_rhs
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke calc_spill_expr
                                goto .done
                            end
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 = mem32[s_np + defs.AstNode.b]
                            invoke can_eval_fp_rhs_first
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                a1 := s_depth
                                invoke calc_spill_expr
                                goto .done
                            end
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke expr_has_call
                            if r0 == 0 then
                                op = mem64[state + defs.State.cur_fn_n_fprom]
                                op += 2
                                if op <u 6 then
                                    a0 = mem32[s_np + defs.AstNode.a]
                                    a1 := s_depth
                                    invoke calc_spill_expr
                                    s_max := r0
                                    op = mem64[state + defs.State.cur_fn_n_fprom]
                                    op += 1
                                    mem64[state + defs.State.cur_fn_n_fprom] = op
                                    a0 = mem32[s_np + defs.AstNode.b]
                                    a1 := s_depth
                                    invoke calc_spill_expr
                                    op = mem64[state + defs.State.cur_fn_n_fprom]
                                    op -= 1
                                    mem64[state + defs.State.cur_fn_n_fprom] = op
                                    if r0 >u s_max then
                                        s_max := r0
                                    end
                                    r0 := s_max
                                    goto .done
                                end
                            end
                        end
                    end
                end

                // Check if RHS is simple (no spill!)
                a0 = mem32[s_np + defs.AstNode.b]
                invoke classify_simple_rhs
                if r0 ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end
                // Opt 2: Check if RHS is simple base+off memory load (`r_sN.field`, `r_sN[k]`, `r_sN.*`) -> 0 spills!
                a0 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                a1 = mem32[r0 + defs.AstNode.type_id]
                a0 = mem32[s_np + defs.AstNode.b]
                invoke emit_slots.try_opt2_base_off
                if r0 <u codegen.GP_SLOT_LIMIT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end

                // Check commutative non-float op with constant LHS (matches bin_operands zero-spill swap!)
                match s_aux
                when defs.OP_ADD, defs.OP_MUL, defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR, defs.OP_EQ, defs.OP_NEQ then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_float_type
                    if r0 == 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            invoke calc_spill_expr
                            goto .done
                        end
                    end
                end

                // Opt 2: Simple non-float LHS (literal/slot) with complex RHS -> zero spill (mirrors bin_operands!)
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_float_type
                if r0 == 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.b]
                    invoke classify_simple_lhs
                    if r0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end

                // Complex RHS: spills LHS to e<depth>, evaluates RHS at depth+1
                s_max := s_depth
                s_max += 1
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_CALL then
                // 2-deep inlined function spill calculation (mirrors bind_inline_args + expr/stmt)
                a0 := s_id
                a1 := s_depth
                invoke emit_inline.try_calc_spill_inline
                if r0 ~= 0 then
                    r0 := r1
                    goto .done
                end
                // Indirect call: callee evaluated at s_depth and spilled to e<s_depth>, args evaluated at s_depth + 1
                s_max = 0
                kind = mem32[s_np + defs.AstNode.flags]
                movi @op, defs.NFLG_INDIRECT_CALL
                kind &= op
                if kind ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke calc_spill_expr
                    s_max := r0
                    s_depth += 1
                    if s_depth >u s_max then
                        s_max := s_depth
                    end
                end
                // Count args and detect nested calls
                s_aux = mem32[s_np + defs.AstNode.b]
                kind = 0
                mem64[stack + frame.argc] = kind
                mem64[stack + frame.has_c] = kind
                op = mem32[s_np + defs.AstNode.op]
                if op == 0 then
                    op = mem64[s_np + defs.AstNode.val]
                    if op == defs.INTR_SELECT then
                        mem64[stack + frame.has_c] = op
                    end
                end
                while s_aux ~= 0 do
					a0 := s_aux
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.type_id]
					invoke emit_slots.is_span
					if r0 ~= 0 then
						mem64[stack + frame.has_c] = r0
					end
                    kind = mem64[stack + frame.argc]
                    kind += r0
                    kind += 1
                    mem64[stack + frame.argc] = kind
                    kind = mem64[stack + frame.has_c]
                    if kind == 0 then
                        a0 := s_aux
                        invoke expr_has_call
                        if r0 ~= 0 then
                            mem64[stack + frame.has_c] = r0
                        else
                            a0 := s_aux
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke sema.is_vec_type
                            if r0 ~= 0 then
                                mem64[stack + frame.has_c] = r0
                            end
                        end
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end

                kind = mem64[stack + frame.argc]
				if kind >u 6 then
					op = mem32[s_np + defs.AstNode.flags]
					op &= defs.NFLG_NATIVE_SEVEN
					if op ~= 0 then
						mem64[stack + frame.has_c] = op
						goto .wide_call
					end
					op := kind
					op -= 5
					a0 = mem64[state + defs.State.cur_fn_xargs_max]
					if op >u a0 then
						mem64[state + defs.State.cur_fn_xargs_max] = op
					end
				end
                .wide_call:
                if kind >=u 5 then
                    // Propagate NFLG_HAS_WIDE_CALL to caller so Win64 reserves outargs 48 even for inlined cold calls
                    a0 = mem64[state + defs.State.cur_fn_node]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        op = mem32[r0 + defs.AstNode.flags]
                        a1 = mem32[s_np + defs.AstNode.flags]
                        a1 &= defs.NFLG_NATIVE_SEVEN
                        a1 |= defs.NFLG_HAS_WIDE_CALL
                        op |= a1
                        mem32[r0 + defs.AstNode.flags] = op:32
                    end
                    kind = mem64[stack + frame.argc]
                end
                if kind == 0 then
                    r0 := s_max
                    goto .done
                end
                op = mem64[stack + frame.has_c]
                if kind == 1 then
                    op = 0
                else
                    // Multi-arg built-in intrinsics always spill args 0..argc-2 (except rol*/ror* or 2-arg with simple arg1)
                    kind = mem32[s_np + defs.AstNode.op]
                    if kind ~= 0 then
                        if kind >=u defs.INTR_ROL32 then
                            if kind <=u defs.INTR_ROR64 then
                                op = 0
                            else
                                goto .cse_intr_chk2
                            end
                        else
                        .cse_intr_chk2:
                            a0 = mem64[stack + frame.argc]
                            if a0 == 2 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.next]
                                invoke classify_simple_rhs
                                if r0 ~= 0 then
                                    op = 0
                                else
                                    op = 1
                                end
                            else
                                op = 1
                            end
                        end
                    end
                end
                // Call-free >6-param calls use the direct-arg path (0 e-slot spills; args 5..N-1 pack directly into frame.xargs)

                s_aux = mem32[s_np + defs.AstNode.b]
                if op == 0 then
                    // Direct arg passing: all args at s_depth, no spill
                    while s_aux ~= 0 do
                        a0 := s_aux
                        a1 := s_depth
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_aux = mem32[r0 + defs.AstNode.next]
                    end
                else
                    // Spill path: args 0..argc-2 spill to e<depth+i>, last arg direct
                    kind = 0
                    mem64[stack + frame.idx] = kind
                    while s_aux ~= 0 do
                        a0 := s_aux
                        a1 := s_depth
                        kind = mem64[stack + frame.idx]
                        a1 += kind
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_aux = mem32[r0 + defs.AstNode.next]
						a0 = mem32[r0 + defs.AstNode.type_id]
						invoke emit_slots.is_span
						if r0 ~= 0 then
							kind = mem64[stack + frame.idx]
							kind += 1
							mem64[stack + frame.idx] = kind
							kind += s_depth
							if kind >u s_max then
								s_max := kind
							end
						end
                        if s_aux ~= 0 then
                            kind = mem64[stack + frame.idx]
                            kind += s_depth
                            kind += 1
                            if kind >u s_max then
                                s_max := kind
                            end
                        end
                        kind = mem64[stack + frame.idx]
                        kind += 1
                        mem64[stack + frame.idx] = kind
                    end
                end
                r0 := s_max
                goto .done
            end

            r0 = 0
        .done:
        end
        ret
    end

contract calc_spill_stmt
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_spill_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_max @ abi.s2, s_aux @ abi.s3, s_aux2 @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_BLOCK then
                s_max = 0
                s_aux = mem32[s_np + defs.AstNode.a]
                while s_aux ~= 0 do
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_LOCAL then
                s_aux = mem32[s_np + defs.AstNode.b]
                if s_aux ~= 0 then
                    a0 := s_aux
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.kind]
                    if kind == defs.NK_RECORD_LIT then
                        s_max := s_depth
                        s_max += 1
                        a0 := s_aux
                        a1 := s_depth
                        a1 += 1
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        r0 := s_max
                        goto .done
                    end
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end
                r0 = 0
                goto .done
            end

            if kind == defs.NK_LOCAL2 then
                a0 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_depth
                    invoke calc_spill_expr
                    goto .done
                end
                r0 = 0
                goto .done
            end

            if kind == defs.NK_ASSIGN then
                s_aux = mem32[s_np + defs.AstNode.a]   // lhs
                s_aux2 = mem32[s_np + defs.AstNode.b]  // rhs
                // Vector or swizzle assignment always spills LHS address to frame.e<depth>
                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]
                op = mem32[r0 + defs.AstNode.op]
                if kind == defs.NK_FIELD then
                    if op == 1 then
                        // Swizzle LHS: base may be ptr (calc_spill_expr) or value (calc_spill_addr)
                        s_max := s_depth
                        s_max += 1
                        // Single-lane swizzle compound assign uses e<depth> (lane addr) and e<depth+1> (rhs)
                        kind = mem64[r0 + defs.AstNode.val]
                        kind &= 15
                        if kind == 1 then
                            op = mem32[s_np + defs.AstNode.op]
                            if op ~= defs.TK_EQ then
                                s_max := s_depth
                                s_max += 2
                            end
                        end
                        a0 = mem32[r0 + defs.AstNode.a]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            a0 := s_aux
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.a]
                            a1 := s_depth
                            invoke calc_spill_expr
                        else
                            a0 := s_aux
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.a]
                            a1 := s_depth
                            invoke calc_spill_addr
                        end
                        if r0 >u s_max then
                            s_max := r0
                        end
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        r0 := s_max
                        goto .done
                    end
                end
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_vec_type
                if r0 ~= 0 then
                    s_max := s_depth
                    s_max += 1
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_addr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_aux2
                    a1 := s_depth
                    a1 += 1
                    invoke calc_spill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    r0 := s_max
                    goto .done
                end
                a0 := s_aux
                invoke parser.node_ptr
                kind = mem32[r0 + defs.AstNode.kind]
                op = mem32[s_np + defs.AstNode.op]
                if kind == defs.NK_IDENT then
                    if op ~= defs.TK_EQ then
                        a0 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            kind = mem32[r0 + defs.Sym.kind]
                            if kind == defs.SYMK_PIN then
                                s_max := s_depth
                                s_max += 1
                                a0 := s_aux2
                                a1 := s_depth
                                invoke calc_spill_expr
                                if r0 >u s_max then
                                    s_max := r0
                                end
                                r0 := s_max
                                goto .done
                            end
                        end
                        op = mem32[s_np + defs.AstNode.op]
                    end
                    if op == defs.TK_SHL_EQ then
                        a0 := s_aux2
                        invoke emit_slots.get_const_shift
                        if r1 ~= 0 then
                            r0 = 0
                            goto .done
                        end
                    elseif op == defs.TK_SHR_EQ then
                        a0 := s_aux2
                        invoke emit_slots.get_const_shift
                        if r1 ~= 0 then
                            r0 = 0
                            goto .done
                        end
                    end
                    a0 := s_aux2
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.kind]
                    if kind == defs.NK_RECORD_LIT then
                        s_max := s_depth
                        s_max += 1
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        r0 := s_max
                    else
                        a0 := s_aux2
                        a1 := s_depth
                        invoke calc_spill_expr
                    end
                    goto .done
                end
                // Zero-spill fast path check for Opt 2 (`r_sN.field`, `r_sN[k]`, `r_sN.*`) and scalar `ptr[idx] = val` (mirrors stmt NK_ASSIGN)
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.TK_EQ then
                    a0 := s_aux2
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.kind]
                    if kind ~= defs.NK_RECORD_LIT then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a1 = mem32[r0 + defs.AstNode.type_id]
                        a0 := s_aux
                        invoke emit_slots.try_opt2_base_off
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            a0 := s_aux2
                            a1 := s_depth
                            invoke calc_spill_expr
                            goto .done
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.kind]
                        if kind == defs.NK_INDEX then
                            s_max := r0
                            a0 = mem32[s_max + defs.AstNode.type_id]
                            invoke emit_slots.is_scalar_mem_type
                            if r0 ~= 0 then
                                a0 = mem32[s_max + defs.AstNode.a]
                                invoke emit_slots.get_ptr_reg
                                if r0 <u codegen.GP_SLOT_LIMIT then
                                    a0 = mem32[s_max + defs.AstNode.b]
                                    invoke emit_slots.get_ident_reg
                                    if r0 <u codegen.GP_SLOT_LIMIT then
                                        a0 := s_aux2
                                        a1 := s_depth
                                        invoke calc_spill_expr
                                        goto .done
                                    end
                                    a0 := s_aux2
                                    a1 = mem32[s_max + defs.AstNode.type_id]
                                    invoke classify_simple_store_rhs
                                    if r0 ~= 0 then
                                        a0 = mem32[s_max + defs.AstNode.b]
                                        a1 := s_depth
                                        invoke calc_spill_expr
                                        goto .done
                                    end
                                else
                                    a0 = mem32[s_max + defs.AstNode.a]
                                    invoke emit_slots.get_local_base_slot
                                    if r0 ~= 0 then
                                        if r0 == 1 then
                                            a0 := r1
                                            invoke emit_slots.slot_is_addr_taken
                                            if r0 ~= 0 then
                                                a0 := s_aux2
                                                invoke expr_has_call
                                                if r0 ~= 0 then
                                                    goto .cs_skip_idx_ptr_fast
                                                end
                                            end
                                        end
                                        a0 = mem32[s_max + defs.AstNode.b]
                                        invoke emit_slots.get_ident_reg
                                        if r0 <u codegen.GP_SLOT_LIMIT then
                                            a0 := s_aux2
                                            a1 := s_depth
                                            invoke calc_spill_expr
                                            goto .done
                                        end
                                    .cs_skip_idx_ptr_fast:
                                    end
                                end
                            end
                        end
                    end
                elseif op >=u defs.TK_PLUS_EQ then
                    if op <=u defs.TK_SHR_EQ then
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_max = mem32[r0 + defs.AstNode.type_id]
                        a0 := s_max
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind ~= defs.TY_FLOAT then
                            a0 := s_aux
                            a1 := s_max
                            invoke emit_slots.try_opt2_base_off
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                op = mem32[s_np + defs.AstNode.op]
                                if op == defs.TK_SHL_EQ then
                                    a0 := s_aux2
                                    invoke emit_slots.get_const_shift
                                    if r1 ~= 0 then
                                        r0 = 0
                                        goto .done
                                    end
                                elseif op == defs.TK_SHR_EQ then
                                    a0 := s_aux2
                                    invoke emit_slots.get_const_shift
                                    if r1 ~= 0 then
                                        r0 = 0
                                        goto .done
                                    end
                                end
                                a0 := s_aux2
                                invoke classify_simple_rhs
                                if r0 ~= 0 then
                                    r0 = 0
                                    goto .done
                                end
                            end
                        end
                    end
                end
                // Zero-spill fast path for general scalar store with simple or base+off RHS (mirrors stmt NK_ASSIGN)
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.TK_EQ then
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke emit_slots.is_scalar_mem_type
                    if r0 ~= 0 then
                        a0 := s_aux
                        invoke parser.node_ptr
                        a1 = mem32[r0 + defs.AstNode.type_id]
                        a0 := s_aux2
                        invoke classify_simple_store_rhs
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            invoke calc_spill_addr
                            goto .done
                        end
                        a0 := s_aux2
                        invoke parser.node_ptr
                        a1 = mem32[r0 + defs.AstNode.type_id]
                        a0 := s_aux2
                        invoke emit_slots.try_opt2_base_off
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            a0 := s_aux
                            a1 := s_depth
                            invoke calc_spill_addr
                            goto .done
                        end
                    end
                end
                // General memory lvalue: always spills address to e<depth>
                s_max := s_depth
                s_max += 1
                a0 := s_aux
                a1 := s_depth
                invoke calc_spill_addr
                if r0 >u s_max then
                    s_max := r0
                end
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.TK_EQ then
                    a0 := s_aux2
                    a1 := s_depth
                    a1 += 1
                    invoke calc_spill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                else
                    // Constant shift compound op needs no extra spill; variable shift falls through to general compound op
                    if op == defs.TK_SHL_EQ then
                        a0 := s_aux2
                        invoke emit_slots.get_const_shift
                        if r1 ~= 0 then
                            r0 := s_max
                            goto .done
                        end
                    elseif op == defs.TK_SHR_EQ then
                        a0 := s_aux2
                        invoke emit_slots.get_const_shift
                        if r1 ~= 0 then
                            r0 := s_max
                            goto .done
                        end
                    end
                    // Compound op on memory lvalue
                    a0 := s_aux2
                    invoke classify_simple_rhs
                    if r0 == 0 then
                        // Complex RHS spills to e<depth+1>
                        kind := s_depth
                        kind += 2
                        if kind >u s_max then
                            s_max := kind
                        end
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                    end
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_IF then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                s_max := r0
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                invoke calc_spill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_depth
                invoke calc_spill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_WHILE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                s_max := r0
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                invoke calc_spill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_FOR_RANGE then
                a0 = mem32[s_np + defs.AstNode.b]
                invoke classify_simple_rhs
                if r0 == 1 then
                    op = 4095
                    if r1 <=u op then
                        // Constant bound 0..4095: no spill for hi, body runs at s_depth!
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke calc_spill_expr
                        s_max := r0
                        a0 = mem32[s_np + defs.AstNode.c]
                        a1 := s_depth
                        invoke calc_spill_stmt
                        if r0 >u s_max then
                            s_max := r0
                        end
                        r0 := s_max
                        goto .done
                    end
                end
                s_max := s_depth
                s_max += 1
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_depth
                a1 += 1
                invoke calc_spill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_RETURN then
                s_aux = mem32[s_np + defs.AstNode.a]
                s_aux2 = mem32[s_np + defs.AstNode.b]
                if s_aux ~= 0 then
                    if s_aux2 ~= 0 then
                        s_max := s_depth
                        s_max += 1
                        a0 := s_aux
                        a1 := s_depth
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        a0 := s_aux2
                        a1 := s_depth
                        a1 += 1
                        invoke calc_spill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        r0 := s_max
                        goto .done
                    else
                        a0 := s_aux
                        a1 := s_depth
                        invoke calc_spill_expr
                        goto .done
                    end
                end
                r0 = 0
                goto .done
            end

            if kind == defs.NK_MATCH then
                s_max := s_depth
                s_max += 1
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_aux = mem32[s_np + defs.AstNode.b]
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.b]
                    a1 := s_depth
                    invoke calc_spill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_depth
                invoke calc_spill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_CONST_IF then
                op = mem64[s_np + defs.AstNode.val]
                if op == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke calc_spill_stmt
                elseif op == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    a1 := s_depth
                    invoke calc_spill_stmt
                else
                    r0 = 0
                end
                goto .done
            end

            if kind == defs.NK_CONST_FOR then
                s_max = 0
                s_aux = mem32[s_np + defs.AstNode.d]
                while s_aux ~= 0 do
                    a0 := s_aux
                    a1 := s_depth
                    invoke calc_spill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_ASM_TARGET then
				goto .asm_bindings
			elseif kind == defs.NK_ASM_PORTABLE then
			.asm_bindings:
                s_max = 0
                s_aux = mem32[s_np + defs.AstNode.a]
                s_aux2 = 0
                while s_aux ~= 0 do
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_depth
                    a1 += s_aux2
                    invoke calc_spill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_aux2 += 1
                end
                if s_aux2 >u 1 then
                    s_aux2 += s_depth
                    if s_aux2 >u s_max then
                        s_max := s_aux2
                    end
                end
                r0 := s_max
                goto .done
            end

            if kind == defs.NK_DEFER then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_stmt
                goto .done
            end

            if kind == defs.NK_EXPR_STMT then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke calc_spill_expr
                goto .done
            end

            r0 = 0
        .done:
        end
        ret
    end

// ---- Binary Operands / Direct Branch / Call Emission Helpers ----

// bin_operands(bin_np: arg0, depth: arg1) -> emits LHS into t0, RHS into t1 (zero spill for simple RHS)
contract bin_operands
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
bin_operands:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_rk @ abi.s2, s_rv @ abi.s3, s_tid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_np := a0
            s_depth := a1
            a0 = mem32[s_np + defs.AstNode.b]
            invoke classify_simple_rhs
            s_rk := r0
            s_rv := r1

            if s_rk ~= 0 then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                a0 := s_rk
                a1 := s_rv
                invoke emit_slots.load_rhs_t1
            else
                // Opt 2: Simple base+off memory RHS (`r_sN.field`, `r_sN[k]`, `r_sN.*`) -> zero spill!
                a0 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                s_tid = mem32[r0 + defs.AstNode.type_id]
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_tid
                invoke emit_slots.try_opt2_base_off
                if r0 <u codegen.GP_SLOT_LIMIT then
                    s_rk := r0
                    s_rv := r1
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    a0 := s_rk
                    a1 := s_rv
                    a2 := s_tid
                    invoke emit_slots.emit_load_base_off_t1
                    goto .bo_done
                end
                // Commutative non-float op with constant LHS: eval RHS -> t0, load const LHS -> t1 (zero spill!)
                a0 = mem32[s_np + defs.AstNode.op]
                match a0
                when defs.OP_ADD, defs.OP_MUL, defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR, defs.OP_EQ, defs.OP_NEQ then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_float_type
                    if r0 == 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            s_rv := r1
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            invoke expr
                            a0 := s_rv
                            invoke emit_slots.load_imm_t1
                            goto .bo_done
                        end
                    end
                end
                // Opt 2: Simple non-float LHS (literal/slot) with complex RHS -> eval RHS at depth, rematerialize LHS (zero spill!)
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_float_type
                if r0 == 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.b]
                    invoke classify_simple_lhs
                    if r0 ~= 0 then
                        s_rk := r0
                        s_rv := r1
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        addr.near @a0, codegen.s_t1_mov_t0
                        invoke hsys.out_cstr
                        a0 := s_rk
                        a1 := s_rv
                        invoke emit_slots.load_rhs_t0
                        goto .bo_done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                a0 := s_depth
                invoke emit_slots.emit_spill_e_t0

                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke expr
                addr.near @a0, codegen.s_t1_mov_t0
                invoke hsys.out_cstr

                a0 := s_depth
                invoke emit_slots.emit_reload_t0_e
            end
        .bo_done:
        end
        ret
    end

// emit_cmp_op(op: arg0 [OP_EQ..OP_GE], is_signed: arg1, invert: arg2, state)
// Emits comparison operator with surrounding spaces (e.g. " <u ")
contract emit_cmp_op
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_cmp_op:
    do
        let op @ abi.arg0, is_s @ abi.arg1, inv @ abi.arg2
        let a0 @ abi.arg0, s_op @ abi.s0, s_sgn @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_op := op
            s_sgn := is_s
            if inv ~= 0 then
                match s_op
                when defs.OP_EQ then
                    s_op = defs.OP_NEQ
                when defs.OP_NEQ then
                    s_op = defs.OP_EQ
                when defs.OP_LT then
                    s_op = defs.OP_GE
                when defs.OP_LE then
                    s_op = defs.OP_GT
                when defs.OP_GT then
                    s_op = defs.OP_LE
                else
                    s_op = defs.OP_LT
                end
            end
            if s_op == defs.OP_EQ then
                addr.near @a0, codegen.s_op_eq
            elseif s_op == defs.OP_NEQ then
                addr.near @a0, codegen.s_op_neq
            elseif s_sgn ~= 0 then
                if s_op == defs.OP_LT then
                    addr.near @a0, codegen.s_op_lts
                elseif s_op == defs.OP_LE then
                    addr.near @a0, codegen.s_op_les
                elseif s_op == defs.OP_GT then
                    addr.near @a0, codegen.s_op_gts
                else
                    addr.near @a0, codegen.s_op_ges
                end
            else
                if s_op == defs.OP_LT then
                    addr.near @a0, codegen.s_op_ltu
                elseif s_op == defs.OP_LE then
                    addr.near @a0, codegen.s_op_leu
                elseif s_op == defs.OP_GT then
                    addr.near @a0, codegen.s_op_gtu
                else
                    addr.near @a0, codegen.s_op_geu
                end
            end
            invoke hsys.out_cstr
        end
        ret
    end

// get_ident_fp_reg(node_id: arg0, state) -> ret0 = 2..5 (FP reg) or 0 (not FP-promoted), ret1 = is_f32 (1/0)
contract get_ident_fp_reg
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
get_ident_fp_reg:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0
        let s_sym @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                goto .no
            end
            invoke parser.node_ptr
            kind = mem32[r0 + defs.AstNode.kind]
            if kind ~= defs.NK_IDENT then
                goto .no
            end
            a0 = mem32[r0 + defs.AstNode.d]
            if a0 == 0 then
                goto .no
            end
            s_sym := a0
            invoke emit_inline.lookup_inline_param
            if r0 ~= 0 then
                if r0 == 4 then
                    a0 := r1
                    goto .chk_slot
                end
                goto .no
            end
            a0 := s_sym
            invoke sema.sym_ptr
            kind = mem32[r0 + defs.Sym.kind]
            if kind ~= defs.SYMK_LOCAL then
                if kind ~= defs.SYMK_PARAM then
                    goto .no
                end
            end
            a0 = mem32[r0 + defs.Sym.slot]
        .chk_slot:
            invoke emit_slots.get_slot_info
            if r0 >=u codegen.FP_SLOT_BASE then
                if r0 <u codegen.SLOT_STACK_LIM then
                    r0 -= 9
                    if r1 == 4 then
                        r1 = 1
                    else
                        r1 = 0
                    end
                    goto .done
                end
            end
        .no:
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// is_simple_fp_rhs(node_id: arg0, state) -> ret0 = 1 if fp_expr(node, depth, dst=1) touches zero FP scratch regs
contract is_simple_fp_rhs
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
is_simple_fp_rhs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let s_np @ abi.s0, s_id @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            s_id := a0
            invoke parser.node_ptr
            s_np := r0
            t0 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_FLOAT_LIT then
                r0 = 1
                goto .done
            elseif t0 == defs.NK_IDENT then
                r0 = 1
                goto .done
            elseif t0 == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    t0 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_CONST then
                        r0 = 1
                        goto .done
                    end
                end
            elseif t0 == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke emit_slots.get_ptr_reg
                if r0 <u codegen.GP_SLOT_LIMIT then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_ident_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        r0 = 1
                        goto .done
                    end
                end
            end
            a0 := s_id
            a1 = mem32[s_np + defs.AstNode.type_id]
            invoke emit_slots.try_opt2_base_off
            if r0 <u codegen.GP_SLOT_LIMIT then
                r0 = 1
                goto .done
            end
            r0 = 0
        .done:
        end
        ret
    end

// can_eval_fp_rhs_first(lhs_id: arg0, rhs_id: arg1, state) -> ret0 = 1 if LHS is simple FP leaf and safe to load after RHS
contract can_eval_fp_rhs_first
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
can_eval_fp_rhs_first:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_lhs @ abi.s0, s_rhs @ abi.s1, s_np @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_lhs := a0
            s_rhs := a1
            invoke is_simple_fp_rhs
            if r0 == 0 then
                goto .done
            end
            a0 := s_rhs
            invoke expr_has_call
            if r0 == 0 then
                r0 = 1
                goto .done
            end
            // RHS has a call: only safe if LHS is a constant or non-addr-taken local/param
            a0 := s_lhs
            invoke parser.node_ptr
            s_np := r0
            t0 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_FLOAT_LIT then
                r0 = 1
                goto .done
            elseif t0 == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    t0 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_CONST then
                        r0 = 1
                        goto .done
                    end
                end
            elseif t0 == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_inline.lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 4 then
                        a0 := r1
                        invoke emit_slots.slot_is_addr_taken
                        if r0 == 0 then
                            r0 = 1
                            goto .done
                        end
                        r0 = 0
                        goto .done
                    end
                    r0 = 1
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                t0 = mem32[r0 + defs.Sym.kind]
                if t0 == defs.SYMK_CONST then
                    r0 = 1
                    goto .done
                elseif t0 == defs.SYMK_LOCAL then
                    goto .chk_slot
                elseif t0 == defs.SYMK_PARAM then
                .chk_slot:
                    a0 = mem32[r0 + defs.Sym.slot]
                    invoke emit_slots.slot_is_addr_taken
                    if r0 == 0 then
                        r0 = 1
                        goto .done
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// assembly_mode(node_id: arg0, state) -> ret0 = 0 none, 1 raw, 2 bound arch, 3 bound ABI
contract assembly_mode
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
assembly_mode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, kind @ abi.t0
		let cur @ abi.s0, node @ abi.s1, mode @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			mode = 0
			cur := a0
			while cur ~= 0 do
				a0 := cur
				invoke parser.node_ptr
				node := r0
				cur = mem32[node + defs.AstNode.next]
				kind = mem32[node + defs.AstNode.kind]
				match kind
				when defs.NK_ASM_TARGET then
					kind = mem32[node + defs.AstNode.a]
					if kind == 0 then
						kind = mem32[node + defs.AstNode.b]
					end
					if kind ~= 0 then
						kind = mem32[node + defs.AstNode.op]
						if kind >=u defs.ASM_TGT_SYSV_X64 then
							r0 = 3
							goto .done
						end
						mode = 2
					end
					goto .raw
				when defs.NK_RAW_ASM, defs.NK_ASM_PORTABLE then
				.raw:
					if mode == 0 then
						mode = 1
					end
					continue
				when defs.NK_BLOCK, defs.NK_DEFER then
					a0 = mem32[node + defs.AstNode.a]
				when defs.NK_WHILE, defs.NK_WHEN_ARM then
					a0 = mem32[node + defs.AstNode.b]
				when defs.NK_IF, defs.NK_MATCH then
					a0 = mem32[node + defs.AstNode.b]
					invoke assembly_mode
					if r0 >u mode then
						mode := r0
					end
					a0 = mem32[node + defs.AstNode.c]
				when defs.NK_FOR_RANGE then
					a0 = mem32[node + defs.AstNode.c]
				when defs.NK_CONST_IF then
					kind = mem64[node + defs.AstNode.val]
					if kind == 1 then
						a0 = mem32[node + defs.AstNode.b]
					elseif kind == 2 then
						a0 = mem32[node + defs.AstNode.c]
					else
						continue
					end
				when defs.NK_CONST_FOR then
					a0 = mem32[node + defs.AstNode.d]
				else
					continue
				end
				invoke assembly_mode
				if r0 >u mode then
					mode := r0
				end
				if mode == 3 then
					break
				end
			end
			r0 := mode
		.done:
		end
		ret
	end

// is_unsigned_pow2_div(type_id: arg0, rhs_node: arg1, state) -> ret0 = 1 if unsigned type & constant pow2 RHS
contract is_unsigned_pow2_div
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
is_unsigned_pow2_div:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let kind @ abi.t0, op @ abi.t1
        let s_tid @ abi.s0, s_rhs @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_tid := a0
            s_rhs := a1
            r0 = 0
            if s_tid == 0 then
                goto .done
            end
            if s_rhs == 0 then
                goto .done
            end
            a0 := s_tid
            invoke emit_slots.repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_FLOAT then
                r0 = 1
                goto .done
            end
            if kind == defs.TY_ENUM then
                a0 = mem32[r0 + defs.TypeDesc.count]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
            end
            r0 = 0
            if kind ~= defs.TY_UINT then
                goto .done
            end
            a0 := s_rhs
            invoke classify_simple_rhs
            if r0 ~= 1 then
                r0 = 0
                goto .done
            end
            kind = r1
            r0 = 0
            if kind == 0 then
                goto .done
            end
            op := kind
            op -= 1
            op &= kind
            if op ~= 0 then
                goto .done
            end
            r0 = 1
        .done:
        end
        ret
    end

// ast_vol_clobber_mask(node_id: arg0, state) -> ret0 = 6-bit mask of abi.arg0..arg5 clobbered in leaf body
contract ast_vol_clobber_mask
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
ast_vol_clobber_mask:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_cur @ abi.s0, s_np @ abi.s1, s_mask @ abi.s2, s_kind @ abi.s3, s_op @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cur := a0
            s_mask = 0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                s_kind = mem32[s_np + defs.AstNode.kind]
                s_op = mem32[s_np + defs.AstNode.op]

                if s_kind == defs.NK_BLOCK then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_LOCAL then
                    // Aggregate local init/zero may use copy_agg_t1_t0 (touches a0/a1)
                    s_op = mem32[s_np + defs.AstNode.type_id]
                    if s_op ~= 0 then
                        a0 := s_op
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_STRUCT then
                            s_mask |= 3
                        elseif kind == defs.TY_ARRAY then
                            s_mask |= 3
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_LOCAL2 then
                    s_op = mem32[s_np + defs.AstNode.type_id]
                    if s_op ~= 0 then
                        a0 := s_op
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_STRUCT then
                            s_mask |= 3
                        elseif kind == defs.TY_ARRAY then
                            s_mask |= 3
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_ASSIGN then
                    // Aggregate copy_agg_t1_t0 uses a0/a1
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        kind = mem32[r0 + defs.AstNode.type_id]
                        if kind ~= 0 then
                            a0 := kind
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.kind]
                            if kind == defs.TY_STRUCT then
                                s_mask |= 3
                            elseif kind == defs.TY_ARRAY then
                                s_mask |= 3
                            end
                        end
                    end
                    if s_op == defs.TK_SHL_EQ then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke emit_slots.get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.TK_SHR_EQ then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke emit_slots.get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.TK_SLASH_EQ then
                        // Unsigned pow2 on simple local/param lowers to pure shift (no clobber)
                        a0 = mem32[s_np + defs.AstNode.a]
                        if a0 == 0 then
                            s_mask |= 7
                        else
                            invoke parser.node_ptr
                            s_op = mem32[r0 + defs.AstNode.type_id]
                            kind = mem32[r0 + defs.AstNode.kind]
                            if kind ~= defs.NK_IDENT then
                                s_mask |= 7
                            else
                                a0 = mem32[r0 + defs.AstNode.d]
                                if a0 == 0 then
                                    s_mask |= 7
                                else
                                    invoke sema.sym_ptr
                                    kind = mem32[r0 + defs.Sym.kind]
                                    if kind == defs.SYMK_LOCAL then
                                        goto .asgn_div_chk
                                    elseif kind == defs.SYMK_PARAM then
                                    .asgn_div_chk:
                                        a0 := s_op
                                        a1 = mem32[s_np + defs.AstNode.b]
                                        invoke is_unsigned_pow2_div
                                        if r0 ~= 1 then
                                            s_mask |= 7
                                        end
                                    else
                                        s_mask |= 7
                                    end
                                end
                            end
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_IF then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_WHILE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_FOR_RANGE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_RETURN then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_EXPR_STMT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_MATCH then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.c]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_WHEN_ARM then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_CONST_IF then
                    kind = mem64[s_np + defs.AstNode.val]
                    if kind == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke ast_vol_clobber_mask
                            s_mask |= r0
                        end
                    elseif kind == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            invoke ast_vol_clobber_mask
                            s_mask |= r0
                        end
                    end

                elseif s_kind == defs.NK_CONST_FOR then
                    a0 = mem32[s_np + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_DEFER then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_UNARY then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_BINARY then
                    if s_op == defs.OP_SHL then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke emit_slots.get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.OP_SHR then
                        a0 = mem32[s_np + defs.AstNode.b]
                        if a0 ~= 0 then
                            invoke emit_slots.get_const_shift
                            if r1 == 0 then
                                s_mask |= 1
                                s_mask |= 8
                            end
                        end
                    elseif s_op == defs.OP_DIV then
                        s_op = mem32[s_np + defs.AstNode.type_id]
                        a0 := s_op
                        a1 = mem32[s_np + defs.AstNode.b]
                        invoke is_unsigned_pow2_div
                        if r0 ~= 1 then
                            s_mask |= 7
                        end
                    elseif s_op == defs.OP_MOD then
                        s_op = mem32[s_np + defs.AstNode.type_id]
                        a0 := s_op
                        a1 = mem32[s_np + defs.AstNode.b]
                        invoke is_unsigned_pow2_div
                        if r0 ~= 1 then
                            s_mask |= 7
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_CAST then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_FIELD then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_SUBSPAN then
                    a0 = mem32[s_np + defs.AstNode.c]
                    invoke ast_vol_clobber_mask
                    s_mask |= r0
                    goto .both_children
                elseif s_kind == defs.NK_SPAN_CTOR then
                    goto .both_children
                elseif s_kind == defs.NK_INDEX then
                .both_children:
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_CALL then
                    match s_op
                    when 0 then
                        s_mask |= 63
                    when defs.INTR_ATOMIC_CAS_U32, defs.INTR_ATOMIC_CAS_U64, defs.INTR_ATOMIC_FETCH_ADD_U32, defs.INTR_ATOMIC_FETCH_ADD_U64, defs.INTR_MUL_WIDE_U64, defs.INTR_MUL_WIDE_I64, defs.INTR_DIVMOD_U64, defs.INTR_DIVMOD_I64 then
                        s_mask |= 7
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_METHOD_CALL then
                    s_mask |= 63
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_RECORD_LIT then
                    s_mask |= 1
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_RECORD_FIELD then
                    a0 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke ast_vol_clobber_mask
                        s_mask |= r0
                    end

                elseif s_kind == defs.NK_RAW_ASM then
                    s_mask |= 63
                elseif s_kind == defs.NK_ASM_PORTABLE then
                    s_mask |= 63
                elseif s_kind == defs.NK_ASM_BIND then
                    s_mask |= 63
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
            r0 := s_mask
        end
        ret
    end

// fp_expr(node_id: arg0, depth: arg1, dst_freg: arg2 [0 or 1], state)
// Evaluates any TY_FLOAT expression directly into xmm<dst>/s<dst>/d<dst> with zero GP bounce.
contract fp_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
fp_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0, op @ abi.t1
        let s_id @ abi.s0, s_np @ abi.s1, s_depth @ abi.s2, s_dst @ abi.s3, s_f32 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(aux0: u64, aux1: u64), align 16
            s_id := a0
            s_depth := a1
            s_dst := a2
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.type_id]
            if kind == defs.TY_ID_F32 then
                s_f32 = 1
            else
                s_f32 = 0
            end
            kind = mem32[s_np + defs.AstNode.kind]

            // 1. Float literal (+0.0 -> zero-bounce fmov wzr/xzr / xorps/xorpd!)
            if kind == defs.NK_FLOAT_LIT then
                if s_f32 ~= 0 then
                    op = mem32[s_np + defs.AstNode.a]
                else
                    op = mem64[s_np + defs.AstNode.val]
                end
                if op == 0 then
                    addr.near @a0, codegen.s_if_a64_fmov
                    invoke hsys.out_cstr
                    if s_f32 ~= 0 then
                        a0 = 's'
                    else
                        a0 = 'd'
                    end
                    invoke hsys.out_ch
                    a0 := s_dst
                    invoke hsys.out_u64
                    if s_f32 ~= 0 then
                        addr.near @a0, codegen.s_comma_wzr_nl
                    else
                        addr.near @a0, codegen.s_comma_xzr_nl
                    end
                    invoke hsys.out_cstr
                    if s_f32 ~= 0 then
                        addr.near @a0, codegen.s_elif_x86_xorps
                    else
                        addr.near @a0, codegen.s_elif_x86_xorpd
                    end
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_xmm_pfx
                    invoke hsys.out_cstr
                    a0 := s_dst
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_comma_sp
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_xmm_pfx
                    invoke hsys.out_cstr
                    a0 := s_dst
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_end_nl
                    invoke hsys.out_cstr
                    goto .done
                end
                a0 := op
                invoke emit_slots.load_imm_t0
                a0 := s_dst
                addr.near @a1, codegen.s_at_t0
                a2 := s_f32
                a3 = 1
                invoke emit_slots.emit_fp_gp_xfer
                goto .done
            end

            // 2. Float identifier (SYMK_CONST / FP-promoted local / stack local / GP local)
            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind:32 = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_CONST then
                        kind:32 = mem32[r0 + defs.Sym.type_id]
                        if kind == defs.TY_ID_UNTYPED_FLOAT then
                            if s_f32 ~= 0 then
                                a0 = mem64[r0 + defs.Sym.aux]
                            else
                                a0 = mem64[r0 + defs.Sym.val]
                            end
                        else
                            a0 = mem64[r0 + defs.Sym.val]
                        end
                        invoke emit_slots.load_imm_t0
                        a0 := s_dst
                        addr.near @a1, codegen.s_at_t0
                        a2 := s_f32
                        a3 = 1
                        invoke emit_slots.emit_fp_gp_xfer
                        goto .done
                    end
                end
                a0 := s_id
                invoke get_ident_fp_reg
                if r0 ~= 0 then
                    a1 := r0
                    a0 := s_dst
                    a2 := s_f32
                    invoke emit_slots.emit_fp_mov
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_inline.lookup_inline_param
                if r0 ~= 0 then
                    if r0 == 3 then
                        mem64[stack + frame.aux0] = r1
                        addr.near @a0, codegen.s_addr_t1_e
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.aux0]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = codegen.REG_SEL_T1
                        a4 = -1
                        invoke emit_slots.emit_fp_mem
                        goto .done
                    elseif r0 == 4 then
                        mem64[stack + frame.aux0] = r1
                        a0 := r1
                        invoke emit_slots.get_slot_reg
                        if r0 >=u codegen.SLOT_STACK_LIM then
                            addr.near @a0, codegen.s_addr_t1_l
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.aux0]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 := s_dst
                            a1 = 0
                            a2 := s_f32
                            a3 = codegen.REG_SEL_T1
                            a4 = -1
                            invoke emit_slots.emit_fp_mem
                            goto .done
                        end
                    end
                    goto .fallback
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                kind = mem32[r0 + defs.Sym.kind]
                if kind == defs.SYMK_LOCAL then
                    goto .fp_id_chk
                elseif kind == defs.SYMK_PARAM then
                .fp_id_chk:
                    op = mem32[r0 + defs.Sym.slot]
                    mem64[stack + frame.aux0] = op
                    a0 := op
                    invoke emit_slots.get_slot_reg
                    if r0 >=u codegen.SLOT_STACK_LIM then
                        addr.near @a0, codegen.s_addr_t1_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.aux0]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = codegen.REG_SEL_T1
                        a4 = -1
                        invoke emit_slots.emit_fp_mem
                        goto .done
                    end
                end
                goto .fallback
            end

            // 2b. Namespaced/imported float const (NK_FIELD resolving to SYMK_CONST)
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind:32 = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_CONST then
                        kind:32 = mem32[r0 + defs.Sym.type_id]
                        if kind == defs.TY_ID_UNTYPED_FLOAT then
                            if s_f32 ~= 0 then
                                a0 = mem64[r0 + defs.Sym.aux]
                            else
                                a0 = mem64[r0 + defs.Sym.val]
                            end
                        else
                            a0 = mem64[r0 + defs.Sym.val]
                        end
                        invoke emit_slots.load_imm_t0
                        a0 := s_dst
                        addr.near @a1, codegen.s_at_t0
                        a2 := s_f32
                        a3 = 1
                        invoke emit_slots.emit_fp_gp_xfer
                        goto .done
                    end
                end
            end

            // 3. Direct indexed FP load: `depth[idx]` -> `ldr s0, [@base, @idx, lsl #2]` / `movss xmm0, [@base + @idx * 4]`
            if kind == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke emit_slots.get_ptr_reg
                if r0 <u codegen.GP_SLOT_LIMIT then
                    mem64[stack + frame.aux0] = r0
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_ident_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        a4 := r0
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = mem64[stack + frame.aux0]
                        invoke emit_slots.emit_fp_mem
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke emit_slots.normalize_t0
                    a0 := s_dst
                    a1 = 0
                    a2 := s_f32
                    a3 = mem64[stack + frame.aux0]
                    a4 = codegen.REG_SEL_T0
                    invoke emit_slots.emit_fp_mem
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.a]
                invoke emit_slots.get_local_base_slot
                if r0 ~= 0 then
                    mem64[stack + frame.aux0] = r0 // b_kind (1=ptr, 2=arr)
                    mem64[stack + frame.aux1] = r1 // b_slot
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_ident_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        op := r0
                    else
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.normalize_t0
                        op = codegen.REG_SEL_T0
                    end
                    kind = mem64[stack + frame.aux0]
                    mem64[stack + frame.aux0] = op // idx_reg
                    a0 = mem64[stack + frame.aux1]
                    if kind == 1 then
                        invoke emit_slots.load_slot_t1
                    else
                        addr.near @a0, codegen.s_addr_t1_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.aux1]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    end
                    a0 := s_dst
                    a1 = 0
                    a2 := s_f32
                    a3 = codegen.REG_SEL_T1
                    a4 = mem64[stack + frame.aux0]
                    invoke emit_slots.emit_fp_mem
                    goto .done
                end
                // Dynamic pointer expression + promoted register index (matches calc_spill_expr .cse_idx_p)
                a0 = mem32[s_np + defs.AstNode.b]
                invoke emit_slots.get_ident_reg
                if r0 <u codegen.GP_SLOT_LIMIT then
                    mem64[stack + frame.aux0] = r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_PTR then
                        goto .fp_idx_dyn_p
                    elseif kind == defs.TY_CONST_PTR then
                    .fp_idx_dyn_p:
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        a0 := s_dst
                        a1 = 0
                        a2 := s_f32
                        a3 = codegen.REG_SEL_T0
                        a4 = mem64[stack + frame.aux0]
                        invoke emit_slots.emit_fp_mem
                        goto .done
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                addr.near @a0, codegen.s_t1_mov_t0
                invoke hsys.out_cstr
                a0 := s_dst
                a1 = 0
                a2 := s_f32
                a3 = codegen.REG_SEL_T1
                a4 = -1
                invoke emit_slots.emit_fp_mem
                goto .done
            end

            // 4. Unary `-x`: IEEE-754 `-0.0`-exact FP sign flip (dst == 0 only; xmm1 scratch on x86)
            if kind == defs.NK_UNARY then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_NEG then
                    if s_dst == 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 0
                        invoke fp_expr
                        if s_f32 ~= 0 then
                            addr.near @a0, codegen.s_fp_fneg_32
                        else
                            addr.near @a0, codegen.s_fp_fneg_64
                        end
                        invoke hsys.out_cstr
                        goto .done
                    end
                end
                goto .fallback
            end

            // 5. Float-to-float cast (`f32 <-> f64`) directly in xmm0/s0/d0
            if kind == defs.NK_CAST then
                if s_dst == 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    op = mem32[r0 + defs.AstNode.type_id]
                    if op == defs.TY_ID_F32 then
                        goto .fp_fcvt
                    elseif op == defs.TY_ID_F64 then
                    .fp_fcvt:
                        mem64[stack + frame.aux0] = op
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 0
                        invoke fp_expr
                        op = mem64[stack + frame.aux0]
                        if s_f32 ~= 0 then
                            if op == defs.TY_ID_F64 then
                                addr.near @a0, codegen.s_fp_fcvt_d2s
                                invoke hsys.out_cstr
                            end
                        else
                            if op == defs.TY_ID_F32 then
                                addr.near @a0, codegen.s_fp_fcvt_s2d
                                invoke hsys.out_cstr
                            end
                        end
                        goto .done
                    end
                end
                goto .fallback
            end

            // 6. Chained binary FP arithmetic `+ - * /` directly in xmm0/xmm1 / s0/s1 / d0/d1 (dst == 0)
            if kind == defs.NK_BINARY then
                op = mem32[s_np + defs.AstNode.op]
                if op >=u defs.OP_ADD then
                    if op <=u defs.OP_DIV then
                        if s_dst == 0 then
                            mem64[stack + frame.aux1] = op
                            // Fast path A: RHS is an FP-promoted local (xmm2..xmm5 / s2..s5) -> 0 extra moves!
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke get_ident_fp_reg
                            if r0 ~= 0 then
                                mem64[stack + frame.aux0] = r0
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                a2 = 0
                                invoke fp_expr
                                a0 = mem64[stack + frame.aux1]
                                a1 = 0
                                a2 = mem64[stack + frame.aux0]
                                a3 := s_f32
                                invoke emit_slots.emit_fp_alu
                                goto .done
                            end
                            // Fast path B: RHS is a simple FP leaf -> evaluate LHS into 0, RHS directly into 1!
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke is_simple_fp_rhs
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                a2 = 0
                                invoke fp_expr
                                a0 = mem32[s_np + defs.AstNode.b]
                                a1 := s_depth
                                a2 = 1
                                invoke fp_expr
                                a0 = mem64[stack + frame.aux1]
                                a1 = 0
                                a2 = 1
                                a3 := s_f32
                                invoke emit_slots.emit_fp_alu
                                goto .done
                            end
                            // Fast path C: LHS is simple & safe to load after RHS -> 0 stack spills!
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 = mem32[s_np + defs.AstNode.b]
                            invoke can_eval_fp_rhs_first
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                a1 := s_depth
                                a2 = 0
                                invoke fp_expr
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                a2 = 1
                                invoke fp_expr
                                op = mem64[stack + frame.aux1]
                                if op == defs.OP_ADD then
                                    a0 := op
                                    a1 = 0
                                    a2 = 1
                                    a3 := s_f32
                                    invoke emit_slots.emit_fp_alu
                                elseif op == defs.OP_MUL then
                                    a0 := op
                                    a1 = 0
                                    a2 = 1
                                    a3 := s_f32
                                    invoke emit_slots.emit_fp_alu
                                elseif op == defs.OP_SUB then
                                    if s_f32 ~= 0 then
                                        addr.near @a0, codegen.s_fp_fsub_rev_32
                                    else
                                        addr.near @a0, codegen.s_fp_fsub_rev_64
                                    end
                                    invoke hsys.out_cstr
                                else
                                    if s_f32 ~= 0 then
                                        addr.near @a0, codegen.s_fp_fdiv_rev_32
                                    else
                                        addr.near @a0, codegen.s_fp_fdiv_rev_64
                                    end
                                    invoke hsys.out_cstr
                                end
                                goto .done
                            end
                            // Fast path D: Both complex & !expr_has_call(RHS) -> save LHS in free volatile FP reg (2..5)
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke expr_has_call
                            if r0 == 0 then
                                op = mem64[state + defs.State.cur_fn_n_fprom]
                                op += 2
                                if op <u 6 then
                                    mem64[stack + frame.aux0] = op
                                    a0 = mem32[s_np + defs.AstNode.a]
                                    a1 := s_depth
                                    a2 = 0
                                    invoke fp_expr
                                    a0 = mem64[stack + frame.aux0]
                                    a1 = 0
                                    a2 := s_f32
                                    invoke emit_slots.emit_fp_mov
                                    op = mem64[state + defs.State.cur_fn_n_fprom]
                                    op += 1
                                    mem64[state + defs.State.cur_fn_n_fprom] = op
                                    a0 = mem32[s_np + defs.AstNode.b]
                                    a1 := s_depth
                                    a2 = 0
                                    invoke fp_expr
                                    op = mem64[state + defs.State.cur_fn_n_fprom]
                                    op -= 1
                                    mem64[state + defs.State.cur_fn_n_fprom] = op
                                    op = mem64[stack + frame.aux1]
                                    if op == defs.OP_ADD then
                                        a0 := op
                                        a1 = 0
                                        a2 = mem64[stack + frame.aux0]
                                        a3 := s_f32
                                        invoke emit_slots.emit_fp_alu
                                    elseif op == defs.OP_MUL then
                                        a0 := op
                                        a1 = 0
                                        a2 = mem64[stack + frame.aux0]
                                        a3 := s_f32
                                        invoke emit_slots.emit_fp_alu
                                    else
                                        a0 = 1
                                        a1 = 0
                                        a2 := s_f32
                                        invoke emit_slots.emit_fp_mov
                                        a0 = 0
                                        a1 = mem64[stack + frame.aux0]
                                        a2 := s_f32
                                        invoke emit_slots.emit_fp_mov
                                        a0 = mem64[stack + frame.aux1]
                                        a1 = 0
                                        a2 = 1
                                        a3 := s_f32
                                        invoke emit_slots.emit_fp_alu
                                    end
                                    goto .done
                                end
                            end
                            // General path: spill xmm0/s0/d0 directly to frame.e<depth> via addr_stack @t1 (0 GP bounce!)
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 := s_depth
                            a2 = 0
                            invoke fp_expr
							invoke emit_slots.count_e_spill
                            addr.near @a0, codegen.s_addr_t1_e
                            invoke hsys.out_cstr
                            a0 := s_depth
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 = 0
                            a1 = 1
                            a2 := s_f32
                            a3 = codegen.REG_SEL_T1
                            a4 = -1
                            invoke emit_slots.emit_fp_mem
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            a1 += 1
                            a2 = 0
                            invoke fp_expr
                            a0 = 1
                            a1 = 0
                            a2 := s_f32
                            invoke emit_slots.emit_fp_mov
                            addr.near @a0, codegen.s_addr_t1_e
                            invoke hsys.out_cstr
                            a0 := s_depth
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 := s_f32
                            a3 = codegen.REG_SEL_T1
                            a4 = -1
                            invoke emit_slots.emit_fp_mem
                            a0 = mem64[stack + frame.aux1]
                            a1 = 0
                            a2 = 1
                            a3 := s_f32
                            invoke emit_slots.emit_fp_alu
                            goto .done
                        end
                    end
                end
                goto .fallback
            end

            // 7. Inlined leaf call returning float (INL_EXPR only; INL_STMTS falls through to expr)
            if kind == defs.NK_CALL then
                a0 := s_id
                invoke emit_inline.can_inline_leaf
                if r0 == defs.INL_EXPR then
                    mem64[stack + frame.aux0] = r1
                    a0 := s_id
                    a1 := r1
                    a2 := s_depth
                    invoke emit_inline.bind_inline_args
                    s_depth := r0
                    a0 = mem64[stack + frame.aux0]
                    invoke emit_inline.inl_single_ret_expr
                    a0 := r0
                    a1 := s_depth
                    a2 := s_dst
                    invoke fp_expr
                    op = mem64[state + defs.State.inl_depth]
                    op -= 1
                    mem64[state + defs.State.inl_depth] = op
                    goto .done
                end
            end

        .fallback:
            a0 := s_id
            a1 := s_depth
            invoke expr
            a0 := s_dst
            addr.near @a1, codegen.s_at_t0
            a2 := s_f32
            a3 = 1
            invoke emit_slots.emit_fp_gp_xfer
        .done:
        end
        ret
    end

// emit_fp_cmp_branch(bin_np: arg0, depth: arg1, jtrue: arg2 [0=jump_if_false, 1=jump_if_true], lbl: arg3, state)
// Emits 100% IEEE-754 NaN-exact fused float compare-and-branch directly on XMM/S/D registers (zero GP bounce!).
contract emit_fp_cmp_branch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_fp_cmp_branch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, t0 @ abi.t0
        let s_np @ abi.s0, s_op @ abi.s1, s_jt @ abi.s2, s_lbl @ abi.s3, s_f32 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(depth: u64, skip_lbl: u64, lf: u64, rf: u64), align 16
            s_np := a0
            mem64[stack + frame.depth] = a1
            s_jt := a2
            s_lbl := a3
            s_op = mem32[s_np + defs.AstNode.op]
            a0 = mem32[s_np + defs.AstNode.a]
            invoke parser.node_ptr
            t0 = mem32[r0 + defs.AstNode.type_id]
            if t0 == defs.TY_ID_F32 then
                s_f32 = 1
            else
                s_f32 = 0
            end

            // Evaluate LHS -> lf (FP reg 0 or promoted 2..5) and RHS -> rf (FP reg 1 or promoted 2..5)
            // Always evaluates LHS before RHS!
            a0 = mem32[s_np + defs.AstNode.b]
            invoke get_ident_fp_reg
            if r0 ~= 0 then
                mem64[stack + frame.rf] = r0
                a0 = mem32[s_np + defs.AstNode.a]
                invoke get_ident_fp_reg
                if r0 ~= 0 then
                    mem64[stack + frame.lf] = r0
                else
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem64[stack + frame.depth]
                    a2 = 0
                    invoke fp_expr
                    t0 = 0
                    mem64[stack + frame.lf] = t0
                end
            else
                a0 = mem32[s_np + defs.AstNode.b]
                invoke is_simple_fp_rhs
                if r0 ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke get_ident_fp_reg
                    if r0 ~= 0 then
                        mem64[stack + frame.lf] = r0
                    else
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 = mem64[stack + frame.depth]
                        a2 = 0
                        invoke fp_expr
                        t0 = 0
                        mem64[stack + frame.lf] = t0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem64[stack + frame.depth]
                    a2 = 1
                    invoke fp_expr
                    t0 = 1
                    mem64[stack + frame.rf] = t0
                else
                    // Complex RHS: evaluate LHS -> 0, spill directly to frame.e<depth>, evaluate RHS -> 0 -> 1, reload LHS -> 0
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem64[stack + frame.depth]
                    a2 = 0
                    invoke fp_expr
					invoke emit_slots.count_e_spill
                    addr.near @a0, codegen.s_addr_t1_e
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.depth]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 := s_f32
                    a3 = codegen.REG_SEL_T1
                    a4 = -1
                    invoke emit_slots.emit_fp_mem
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem64[stack + frame.depth]
                    a1 += 1
                    a2 = 0
                    invoke fp_expr
                    a0 = 1
                    a1 = 0
                    a2 := s_f32
                    invoke emit_slots.emit_fp_mov
                    addr.near @a0, codegen.s_addr_t1_e
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.depth]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 := s_f32
                    a3 = codegen.REG_SEL_T1
                    a4 = -1
                    invoke emit_slots.emit_fp_mem
                    t0 = 0
                    mem64[stack + frame.lf] = t0
                    t0 = 1
                    mem64[stack + frame.rf] = t0
                end
            end

            // Allocate skip label if x86 NaN-guarded 2-branch sequence needed (== jtrue or ~= jfalse)
            t0 = 0
            if s_op == defs.OP_EQ then
                if s_jt ~= 0 then
                    t0 = 1
                end
            elseif s_op == defs.OP_NEQ then
                if s_jt == 0 then
                    t0 = 1
                end
            end
            if t0 ~= 0 then
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.skip_lbl] = r0
            else
                mem64[stack + frame.skip_lbl] = t0
            end

            // AArch64: fcmp s/d<lf>, s/d<rf> + single NaN-exact b.<cc>
            addr.near @a0, codegen.s_if_a64_fcmp
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 = mem64[stack + frame.lf]
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            if s_f32 ~= 0 then
                a0 = 's'
            else
                a0 = 'd'
            end
            invoke hsys.out_ch
            a0 = mem64[stack + frame.rf]
            invoke hsys.out_u64
            invoke hsys.out_nl

            if s_jt ~= 0 then
                match s_op
                when defs.OP_EQ then
                    addr.near @a0, codegen.s_br_a64_eq
                when defs.OP_NEQ then
                    addr.near @a0, codegen.s_br_a64_ne
                when defs.OP_LT then
                    addr.near @a0, codegen.s_br_a64_mi
                when defs.OP_LE then
                    addr.near @a0, codegen.s_br_a64_ls
                when defs.OP_GT then
                    addr.near @a0, codegen.s_br_a64_gt
                else
                    addr.near @a0, codegen.s_br_a64_ge
                end
            else
                match s_op
                when defs.OP_EQ then
                    addr.near @a0, codegen.s_br_a64_ne
                when defs.OP_NEQ then
                    addr.near @a0, codegen.s_br_a64_eq
                when defs.OP_LT then
                    addr.near @a0, codegen.s_br_a64_pl
                when defs.OP_LE then
                    addr.near @a0, codegen.s_br_a64_hi
                when defs.OP_GT then
                    addr.near @a0, codegen.s_br_a64_le
                else
                    addr.near @a0, codegen.s_br_a64_lt
                end
            end
            invoke hsys.out_cstr
            a0 := s_lbl
            invoke hsys.out_u64
            invoke hsys.out_nl

            // x86-64: ucomiss/ucomisd xmm<a_reg>, xmm<b_reg> (swapped for < and <=) + NaN-exact j<cc>
            if s_f32 ~= 0 then
                addr.near @a0, codegen.s_elif_x86_ucomiss
            else
                addr.near @a0, codegen.s_elif_x86_ucomisd
            end
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            if s_op == defs.OP_LT then
                a0 = mem64[stack + frame.rf]
            elseif s_op == defs.OP_LE then
                a0 = mem64[stack + frame.rf]
            else
                a0 = mem64[stack + frame.lf]
            end
            invoke hsys.out_u64
            addr.near @a0, codegen.s_comma_sp
            invoke hsys.out_cstr
            addr.near @a0, codegen.s_xmm_pfx
            invoke hsys.out_cstr
            if s_op == defs.OP_LT then
                a0 = mem64[stack + frame.lf]
            elseif s_op == defs.OP_LE then
                a0 = mem64[stack + frame.lf]
            else
                a0 = mem64[stack + frame.rf]
            end
            invoke hsys.out_u64
            invoke hsys.out_nl

            if s_op == defs.OP_EQ then
                if s_jt == 0 then
                    addr.near @a0, codegen.s_br_x64_jp
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_br_x64_jne
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                else
                    addr.near @a0, codegen.s_br_x64_jp
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_br_x64_je
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_lbl_in_arch
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_colon_nl
                    invoke hsys.out_cstr
                end
            elseif s_op == defs.OP_NEQ then
                if s_jt ~= 0 then
                    addr.near @a0, codegen.s_br_x64_jp
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_br_x64_jne
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                else
                    addr.near @a0, codegen.s_br_x64_jp
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_br_x64_je
                    invoke hsys.out_cstr
                    a0 := s_lbl
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_lbl_in_arch
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.skip_lbl]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_colon_nl
                    invoke hsys.out_cstr
                end
            elseif s_op == defs.OP_GT then
                goto .x_strict
            elseif s_op == defs.OP_LT then
            .x_strict:
                if s_jt ~= 0 then
                    addr.near @a0, codegen.s_br_x64_ja
                else
                    addr.near @a0, codegen.s_br_x64_jbe
                end
                invoke hsys.out_cstr
                a0 := s_lbl
                invoke hsys.out_u64
                invoke hsys.out_nl
            else
                // OP_GE or OP_LE (swapped)
                if s_jt ~= 0 then
                    addr.near @a0, codegen.s_br_x64_jae
                else
                    addr.near @a0, codegen.s_br_x64_jb
                end
                invoke hsys.out_cstr
                a0 := s_lbl
                invoke hsys.out_u64
                invoke hsys.out_nl
            end

            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        end
        ret
    end

// emit_cmp_branch(bin_np: arg0, depth: arg1, mode: arg2 [0=if..then, 1=jump_if_false, 2=jump_if_true], lbl: arg3, state) -> ret0 = 1 if emitted, 0 if fallback
contract emit_cmp_branch
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_cmp_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let s_np @ abi.s0, s_depth @ abi.s1, s_mode @ abi.s2, s_lbl @ abi.s3, s_lreg @ abi.s4
		let kind @ abi.t0, lim @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_s: u64, rk: u64, rv: u64, rreg: u64), align 16
			s_np := a0
			s_depth := a1
			s_mode := a2
			s_lbl := a3

			// Check LHS type: skip integer direct branch for floats; unwrap enums
			a0 = mem32[s_np + defs.AstNode.a]
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.type_id]
			invoke emit_slots.repr_type
			kind = mem32[r0 + defs.TypeDesc.kind]
			if kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke emit_slots.repr_type
				kind = mem32[r0 + defs.TypeDesc.kind]
			end
			if kind == defs.TY_VEC then
				r0 = 0
				goto .done
			end
			if kind == defs.TY_FLOAT then
				if s_mode == 0 then
					r0 = 0
					goto .done
				end
				a0 := s_np
				a1 := s_depth
				if s_mode == 2 then
					a2 = 1
				else
					a2 = 0
				end
				a3 := s_lbl
				invoke emit_fp_cmp_branch
				r0 = 1
				goto .done
			end
			if kind == defs.TY_INT then
				kind = 1
			else
				kind = 0
			end
			mem64[stack + frame.is_s] = kind

			a0 = mem32[s_np + defs.AstNode.a]
			invoke emit_slots.get_ident_reg
			s_lreg := r0

			a0 = mem32[s_np + defs.AstNode.b]
			invoke classify_simple_rhs
			mem64[stack + frame.rk] = r0
			mem64[stack + frame.rv] = r1

			// Case 1: small constant immediate RHS (0..4095)
			kind = mem64[stack + frame.rk]
			if kind == 1 then
				kind = mem64[stack + frame.rv]
				lim = 4095
				if kind <=u lim then
					if s_lreg >=u codegen.GP_SLOT_LIMIT then
						a0 = mem32[s_np + defs.AstNode.a]
						a1 := s_depth
						invoke expr
					end
					if s_lreg <u codegen.GP_SLOT_LIMIT then
						addr.near @a0, codegen.s_if_rs_pfx
						invoke hsys.out_cstr
						a0 := s_lreg
						invoke hsys.out_u64
					else
						addr.near @a0, codegen.s_if_t0_pfx
						invoke hsys.out_cstr
					end
					a0 = mem32[s_np + defs.AstNode.op]
					a1 = mem64[stack + frame.is_s]
					if s_mode == 1 then
						a2 = 1
					else
						a2 = 0
					end
					invoke emit_cmp_op
					a0 = mem64[stack + frame.rv]
					invoke hsys.out_u64
					goto .emit_tail
				end
			end

			// Case 2: promoted register local RHS (r_sR) or inlined r_sK
			kind = mem64[stack + frame.rk]
			if kind == 2 then
				a0 = mem64[stack + frame.rv]
				invoke emit_slots.get_slot_reg
				if r0 <u codegen.GP_SLOT_LIMIT then
					mem64[stack + frame.rreg] = r0
					goto .cmp_rs_rhs
				end
			elseif kind == 3 then
				kind = mem64[stack + frame.rv]
				mem64[stack + frame.rreg] = kind
			.cmp_rs_rhs:
				if s_lreg >=u codegen.GP_SLOT_LIMIT then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_depth
					invoke expr
				end
				if s_lreg <u codegen.GP_SLOT_LIMIT then
					addr.near @a0, codegen.s_if_rs_pfx
					invoke hsys.out_cstr
					a0 := s_lreg
					invoke hsys.out_u64
				else
					addr.near @a0, codegen.s_if_t0_pfx
					invoke hsys.out_cstr
				end
				a0 = mem32[s_np + defs.AstNode.op]
				a1 = mem64[stack + frame.is_s]
				if s_mode == 1 then
					a2 = 1
				else
					a2 = 0
				end
				invoke emit_cmp_op
				addr.near @a0, codegen.s_rs_pfx
				invoke hsys.out_cstr
				a0 = mem64[stack + frame.rreg]
				invoke hsys.out_u64
				goto .emit_tail
			end

			// Case 3: promoted LHS (r_sL) with general RHS evaluated directly into t0
			if s_lreg <u codegen.GP_SLOT_LIMIT then
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_depth
				invoke expr
				addr.near @a0, codegen.s_if_rs_pfx
				invoke hsys.out_cstr
				a0 := s_lreg
				invoke hsys.out_u64
				a0 = mem32[s_np + defs.AstNode.op]
				a1 = mem64[stack + frame.is_s]
				if s_mode == 1 then
					a2 = 1
				else
					a2 = 0
				end
				invoke emit_cmp_op
				addr.near @a0, codegen.s_t0_name
				invoke hsys.out_cstr
				goto .emit_tail
			end

			// Case 4: general fallback (LHS -> t0, RHS -> t1)
			a0 := s_np
			a1 := s_depth
			invoke bin_operands
			addr.near @a0, codegen.s_if_t0_pfx
			invoke hsys.out_cstr
			a0 = mem32[s_np + defs.AstNode.op]
			a1 = mem64[stack + frame.is_s]
			if s_mode == 1 then
				a2 = 1
			else
				a2 = 0
			end
			invoke emit_cmp_op
			if s_mode == 0 then
				addr.near @a0, codegen.s_t1_then_nl
				invoke hsys.out_cstr
			else
				addr.near @a0, codegen.s_t1_then_goto_l
				invoke hsys.out_cstr
				a0 := s_lbl
				invoke hsys.out_u64
				invoke hsys.out_nl
				addr.near @a0, codegen.s_end_nl
				invoke hsys.out_cstr
			end
			r0 = 1
			goto .done

		.emit_tail:
			if s_mode == 0 then
				addr.near @a0, codegen.s_then_nl
				invoke hsys.out_cstr
			else
				addr.near @a0, codegen.s_then_goto_l
				invoke hsys.out_cstr
				a0 := s_lbl
				invoke hsys.out_u64
				invoke hsys.out_nl
				addr.near @a0, codegen.s_end_nl
				invoke hsys.out_cstr
			end
			r0 = 1
		.done:
		end
		ret
	end

// cond_jump(cond_id: arg0, depth: arg1, jump_if_true: arg2, target_lbl: arg3, state)
// Emits fused conditional jump(s) to .L<target_lbl> without materializing 0/1 booleans.
contract cond_jump
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
cond_jump:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_cid @ abi.s0, s_depth @ abi.s1, s_jtrue @ abi.s2, s_lbl @ abi.s3, s_np @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fall: u64), align 16
            s_cid := a0
            s_depth := a1
            s_jtrue := a2
            s_lbl := a3
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            // Unary NOT: flip polarity and recurse
            if kind == defs.NK_UNARY then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_NOT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    a2 := s_jtrue
                    a2 ~= 1
                    a3 := s_lbl
                    invoke cond_jump
                    goto .done
                end
            end

            if kind == defs.NK_BINARY then
                op = mem32[s_np + defs.AstNode.op]

                // Short-circuit AND
                if op == defs.OP_AND then
                    if s_jtrue == 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 0
                        a3 := s_lbl
                        invoke cond_jump
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = 0
                        a3 := s_lbl
                        invoke cond_jump
                    else
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.fall] = r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 0
                        a3 = mem64[stack + frame.fall]
                        invoke cond_jump
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = 1
                        a3 := s_lbl
                        invoke cond_jump
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.fall]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    end
                    goto .done
                end

                // Short-circuit OR
                if op == defs.OP_OR then
                    if s_jtrue ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 1
                        a3 := s_lbl
                        invoke cond_jump
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = 1
                        a3 := s_lbl
                        invoke cond_jump
                    else
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.fall] = r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = 1
                        a3 = mem64[stack + frame.fall]
                        invoke cond_jump
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = 0
                        a3 := s_lbl
                        invoke cond_jump
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.fall]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    end
                    goto .done
                end

                // Direct integer/pointer comparison
                if op >=u defs.OP_EQ then
                    if op <=u defs.OP_GE then
                        a0 := s_np
                        a1 := s_depth
                        if s_jtrue == 0 then
                            a2 = 1
                        else
                            a2 = 2
                        end
                        a3 := s_lbl
                        invoke emit_cmp_branch
                        if r0 ~= 0 then
                            goto .done
                        end
                        goto .gen_bool
                    end
                end
            elseif kind == defs.NK_CALL then
                a0 := s_cid
                invoke emit_inline.can_inline_leaf
                if r0 == defs.INL_EXPR then
                    s_np := r1 // fn_id
                    a0 := s_cid
                    a1 := r1   // fn_id
                    a2 := s_depth
                    invoke emit_inline.bind_inline_args
                    s_depth := r0
                    a0 := s_np
                    invoke emit_inline.inl_single_ret_expr
                    a0 := r0
                    a1 := s_depth
                    a2 := s_jtrue
                    a3 := s_lbl
                    invoke cond_jump
                    op = mem64[state + defs.State.inl_depth]
                    op -= 1
                    mem64[state + defs.State.inl_depth] = op
                    goto .done
                end
            end

        .gen_bool:
            a0 := s_cid
            invoke emit_slots.get_ident_reg
            if r0 <u codegen.GP_SLOT_LIMIT then
                s_np := r0
                addr.near @a0, codegen.s_if_rs_pfx
                invoke hsys.out_cstr
                a0 := s_np
                invoke hsys.out_u64
                if s_jtrue == 0 then
                    addr.near @a0, codegen.s_if_rs_z_goto
                else
                    addr.near @a0, codegen.s_if_rs_nz_goto
                end
                invoke hsys.out_cstr
                a0 := s_lbl
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
                goto .done
            end
            a0 := s_cid
            a1 := s_depth
            invoke expr
            if s_jtrue == 0 then
                addr.near @a0, codegen.s_if_t0_z_goto
            else
                addr.near @a0, codegen.s_if_t0_nz_goto
            end
            invoke hsys.out_cstr
            a0 := s_lbl
            invoke hsys.out_u64
            invoke hsys.out_nl
            addr.near @a0, codegen.s_end_nl
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// cond_branch(cond_id: arg0, depth: arg1, invert: arg2, target_lbl: arg3)
// invert == 0: emits `if <cond> then\n` (caller emits body + optional else + end)
// invert != 0: delegates to cond_jump(cond_id, depth, 0, target_lbl)
contract cond_branch
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
cond_branch:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_cid @ abi.s0, s_depth @ abi.s1, s_inv @ abi.s2, s_lbl @ abi.s3, s_np @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cid := a0
            s_depth := a1
            s_inv := a2
            s_lbl := a3
            if s_inv ~= 0 then
                a2 = 0
                invoke cond_jump
                goto .done
            end
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_BINARY then
                op = mem32[s_np + defs.AstNode.op]
                if op >=u defs.OP_EQ then
                    if op <=u defs.OP_GE then
                        a0 := s_np
                        a1 := s_depth
                        a2 = 0
                        a3 = 0
                        invoke emit_cmp_branch
                        if r0 ~= 0 then
                            goto .done
                        end
                        goto .gen_bool
                    end
                end
            end

            // General boolean expression condition
        .gen_bool:
            a0 := s_cid
            invoke emit_slots.get_ident_reg
            if r0 <u codegen.GP_SLOT_LIMIT then
                s_np := r0
                addr.near @a0, codegen.s_if_rs_pfx
                invoke hsys.out_cstr
                a0 := s_np
                invoke hsys.out_u64
                addr.near @a0, codegen.s_if_rs_nz_then
                invoke hsys.out_cstr
                goto .done
            end
            a0 := s_cid
            a1 := s_depth
            invoke expr
            addr.near @a0, codegen.s_if_t0_nz
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// sym_name(sym_id: arg0) -> emits `<Owner>__<method>`, `<alias>.<fn>`, or `<fn>`
contract sym_name
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
sym_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_sym @ abi.s0, s_own @ abi.s1, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, align 16
            invoke sema.sym_ptr
            s_sym := r0
            // Cross-module inline cold call: qualify same-module private/exported callees with caller's root import alias
            a0 = mem64[state + defs.State.inl_depth]
            if a0 ~= 0 then
                invoke emit_inline.cur_inl_frame
                s_own := r0
                a0 = mem64[s_own + defs.InlFrame.mod_sym]
                if a0 ~= 0 then
                    kind = mem32[s_sym + defs.Sym.kind]
                    if kind == defs.SYMK_FUNC then
                        goto .inl_chk_xmod
                    elseif kind == defs.SYMK_IMPORT_FUNC then
                    .inl_chk_xmod:
                        a1 = mem32[s_sym + defs.Sym.flags]
                        a1 &= defs.SFLG_EXTERN_C
                        if a1 == 0 then
                            a1 = mem64[s_own + defs.InlFrame.orig_mod]
                            if a1 ~= 0 then
                                kind = mem32[s_sym + defs.Sym.slot]
                                if kind == a1 then
                                    invoke sema.sym_ptr
                                    a1 = mem64[r0 + defs.Sym.name_len]
                                    a0 = mem64[r0 + defs.Sym.name_ptr]
                                    invoke hsys.out_bytes
                                    a0 = 46 // '.'
                                    invoke hsys.out_ch
                                    goto .emit_sym_leaf
                                end
                            end
                        end
                    end
                end
            end
            kind = mem32[s_sym + defs.Sym.kind]
            if kind == defs.SYMK_IMPORT_FUNC then
                a0 = mem32[s_sym + defs.Sym.slot]
                invoke sema.sym_ptr
                a1 = mem64[r0 + defs.Sym.name_len]
                a0 = mem64[r0 + defs.Sym.name_ptr]
                invoke hsys.out_bytes
                a0 = 46 // '.'
                invoke hsys.out_ch
            elseif kind == defs.SYMK_METHOD then
                a0 = mem32[s_sym + defs.Sym.slot]
                invoke sema.sym_ptr
                s_own := r0
                a0 = mem32[s_own + defs.Sym.slot]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind := r0
                    a1 = mem64[kind + defs.Sym.name_len]
                    a0 = mem64[kind + defs.Sym.name_ptr]
                    invoke hsys.out_bytes
                    a0 = mem32[s_own + defs.Sym.slot]
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_MODULE then
                        a0 = 46 // '.'
                        invoke hsys.out_ch
                    else
                        addr.near @a0, codegen.s_dunder
                        invoke hsys.out_cstr
                    end
                end
                a1 = mem64[s_own + defs.Sym.name_len]
                a0 = mem64[s_own + defs.Sym.name_ptr]
                invoke hsys.out_bytes
                addr.near @a0, codegen.s_dunder
                invoke hsys.out_cstr
            else
                // SYMK_FUNC, SYMK_STRUCT, SYMK_ENUM, SYMK_CONST: prefix if owned by module ('.') or namespace ('__')
                a0 = mem32[s_sym + defs.Sym.slot]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    s_own := r0
                    kind = mem32[s_own + defs.Sym.kind]
                    if kind == defs.SYMK_MODULE then
                        a1 = mem64[s_own + defs.Sym.name_len]
                        a0 = mem64[s_own + defs.Sym.name_ptr]
                        invoke hsys.out_bytes
                        a0 = 46 // '.'
                        invoke hsys.out_ch
                    elseif kind == defs.SYMK_NAMESPACE then
                        a1 = mem64[s_own + defs.Sym.name_len]
                        a0 = mem64[s_own + defs.Sym.name_ptr]
                        invoke hsys.out_bytes
                        addr.near @a0, codegen.s_dunder
                        invoke hsys.out_cstr
                    end
                end
            end
            .emit_sym_leaf:
            a1 = mem64[s_sym + defs.Sym.name_len]
            a0 = mem64[s_sym + defs.Sym.name_ptr]
			kind = mem32[s_sym + defs.Sym.flags]
			movi @s_own, defs.SFLG_EXPORT | defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C | defs.SFLG_EXTERN_ASM
			kind &= s_own
			if kind == 0 then
				kind = mem32[s_sym + defs.Sym.kind]
				if kind ~= defs.SYMK_IMPORT_FUNC then
					kind = mem32[s_sym + defs.Sym.slot]
					if kind == 0 then
						invoke codegen.emit_safe_ident
						goto .named
					end
				end
			end
            invoke hsys.out_bytes
		.named:
        end
        ret
    end

// emit_wide_arg_t0(idx: arg0, xarg_n: arg1, state) — move t0 into arg slot 4/5 across all 6 ABIs (Win64 stack / SysV r8-r9 / AArch64 x4-x5)
// When xarg_n != 0 (callee has >6 params), args 5..N-1 are packed into caller frame.xargs[idx-5].
contract emit_wide_arg_t0
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_wide_arg_t0:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let s_idx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_idx := a0
            if a1 ~= 0 then
                if s_idx >=u 5 then
                    addr.near @a0, codegen.s_addr_t1_xargs
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_st64_off
                    invoke hsys.out_cstr
                    a0 := s_idx
                    a0 -= 5
                    a0 <<= 3
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_spill_e_end
                    invoke hsys.out_cstr
                    goto .done
                end
            end
            if s_idx == 4 then
                addr.near @a0, codegen.s_put_arg4
            elseif s_idx == 6 then
                addr.near @a0, codegen.s_put_arg6
            else
                addr.near @a0, codegen.s_put_arg5
            end
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// call_raw(call_id: arg0, depth: arg1, vdepth: arg2) -> emits args + `invoke <callee>` (leaves result in r0[, r1])
contract call_raw
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
call_raw:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_aux @ abi.s2, s_idx @ abi.s3, s_argc @ abi.s4
        let tmp @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(has_c: u64, nxt: u64, rv: u64, vdepth: u64, old_vd: u64, ind_slot: u64, xarg_n: u64), align 16
            s_depth := a1
            mem64[stack + frame.vdepth] = a2
            tmp = mem64[state + defs.State.cur_vdepth]
            mem64[stack + frame.old_vd] = tmp
            mem64[state + defs.State.cur_vdepth] = a2
            invoke parser.node_ptr
            s_np := r0
            tmp = mem32[s_np + defs.AstNode.op]
            if tmp == 0 then
                tmp = mem64[s_np + defs.AstNode.val]
                if tmp == defs.INTR_SELECT then
                    a0 := s_np
                    a1 := s_depth
                    invoke emit_select
                    addr.near @a0, codegen.s_r0_mov_t0
                    invoke hsys.out_cstr
                    goto .done
                end
            end

            tmp = 0
            mem64[stack + frame.xarg_n] = tmp

            // Indirect call: evaluate callee first and spill to frame.e<s_depth>, then advance s_depth
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_INDIRECT_CALL
            tmp &= a0
            if tmp ~= 0 then
                mem64[stack + frame.ind_slot] = s_depth
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                a0 := s_depth
                invoke emit_slots.emit_spill_e_t0
                s_depth += 1
            end

            // Count args and check for nested calls or TY_VEC args
            s_aux = mem32[s_np + defs.AstNode.b]
            s_argc = 0
            tmp = 0
            mem64[stack + frame.has_c] = tmp
            while s_aux ~= 0 do
                s_argc += 1
				a0 := s_aux
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke emit_slots.is_span
				if r0 ~= 0 then
					s_argc += 1
					mem64[stack + frame.has_c] = r0
				end
                tmp = mem64[stack + frame.has_c]
                if tmp == 0 then
                    a0 := s_aux
                    invoke expr_has_call
                    if r0 ~= 0 then
                        mem64[stack + frame.has_c] = r0
                    else
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            mem64[stack + frame.has_c] = r0
                        end
                    end
                end
                a0 := s_aux
                invoke parser.node_ptr
                s_aux = mem32[r0 + defs.AstNode.next]
            end

            if s_argc ~= 0 then
				tmp = mem32[s_np + defs.AstNode.flags]
				tmp &= defs.NFLG_NATIVE_SEVEN
				if tmp ~= 0 then
					// Stage every argument before writing the outgoing stack area.
					mem64[stack + frame.has_c] = tmp
				elseif s_argc >u 6 then
					tmp := s_argc
					tmp -= 5
					mem64[stack + frame.xarg_n] = tmp
				end
                tmp = mem64[stack + frame.has_c]
                if s_argc == 1 then
                    tmp = 0
                end
                // Call-free >6-param calls use the direct-arg path: args 0..4 go straight to a0..a4
                // and args 5..argc-1 pack directly into frame.xargs via emit_wide_arg_t0 (0 e-slot spills).
                if tmp == 0 then
                    // Direct arg passing: emit constants & scalar locals straight into a<i> (or t0 -> wide arg4/5)
                    s_aux = mem32[s_np + defs.AstNode.b]
                    s_idx = 0
                    while s_aux ~= 0 do
                        // Handle TY_VEC single-arg directly: *x2 -> value in t0, *x3/*x4 -> ptr to frame.v<vdepth>
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        mem64[stack + frame.rv] = a0
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            a2 = mem64[stack + frame.vdepth]
                            invoke emit_vec.vec_expr
                            a0 = mem64[stack + frame.rv]
                            invoke emit_slots.repr_type
                            a0 := r0
                            invoke emit_vec.storage_lanes
                            tmp := r0
                            if tmp == 2 then
                                addr.near @a0, codegen.s_vec_to_t0_lo
                                invoke hsys.out_cstr
                            else
                                mem64[stack + frame.rv] = tmp
                                addr.near @a0, codegen.s_addr_t1_v
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = 0
                                a1 = 1
                                a2 = mem64[stack + frame.rv]
                                invoke emit_vec.emit_vec_store_ptr
                                addr.near @a0, codegen.s_addr_t0_v
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            end
                            addr.near @a0, codegen.s_ld_arg_pfx
                            invoke hsys.out_cstr
                            a0 := s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_mov_arg_t0
                            invoke hsys.out_cstr
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                            s_idx += 1
                            continue
                        end
                        if s_idx >=u 4 then
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            a0 := s_idx
                            a1 = mem64[stack + frame.xarg_n]
                            invoke emit_wide_arg_t0
                            a0 := s_aux
                            invoke parser.node_ptr
                            s_aux = mem32[r0 + defs.AstNode.next]
                            s_idx += 1
                            continue
                        end
                        a0 := s_aux
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            mem64[stack + frame.rv] = r1
                            tmp = 65535
                            if r1 <=u tmp then
                                addr.near @a0, codegen.s_ld_arg_pfx
                                invoke hsys.out_cstr
                                a0 := s_idx
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_eq_sp
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_movi_a_pfx
                                invoke hsys.out_cstr
                                a0 := s_idx
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_comma_sp
                                invoke hsys.out_cstr
                            end
                            a0 = mem64[stack + frame.rv]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                        elseif r0 == 2 then
                            mem64[stack + frame.rv] = r1
                            a0 := r1
                            invoke emit_slots.get_slot_reg
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                mem64[stack + frame.rv] = r0
                                addr.near @a0, codegen.s_ld_arg_pfx
                                invoke hsys.out_cstr
                                a0 := s_idx
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_mov_rs_pfx
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            else
                                addr.near @a0, codegen.s_ld_arg_pfx
                                invoke hsys.out_cstr
                                a0 := s_idx
                                invoke hsys.out_u64
                                a0 = mem64[stack + frame.rv]
                                invoke emit_slots.emit_slot_ld_op
                                a0 = mem64[stack + frame.rv]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_rbrack_nl
                                invoke hsys.out_cstr
                            end
                        elseif r0 == 3 then
                            mem64[stack + frame.rv] = r1
                            addr.near @a0, codegen.s_ld_arg_pfx
                            invoke hsys.out_cstr
                            a0 := s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_mov_rs_pfx
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                        elseif r0 == 4 then
                            mem64[stack + frame.rv] = r1
                            addr.near @a0, codegen.s_ld_arg_pfx
                            invoke hsys.out_cstr
                            a0 := s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_ld_arg_mid
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.rv]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_rbrack_nl
                            invoke hsys.out_cstr
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            addr.near @a0, codegen.s_ld_arg_pfx
                            invoke hsys.out_cstr
                            a0 := s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_mov_arg_t0
                            invoke hsys.out_cstr
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_aux = mem32[r0 + defs.AstNode.next]
                        s_idx += 1
                    end
                else
                    // Spill path for multi-arg calls with nested calls:
                    // spill args 0..argc-2, move last arg directly into a{argc-1}
                    s_aux = mem32[s_np + defs.AstNode.b]
                    s_idx = 0
                    while s_aux ~= 0 do
                        a0 := s_aux
                        invoke parser.node_ptr
                        tmp = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.nxt] = tmp
						a0 = mem32[r0 + defs.AstNode.type_id]
						invoke emit_slots.is_span
						if r0 ~= 0 then
							a0 := s_aux
							a1 := s_depth
							a1 += s_idx
							invoke expr
							a0 := s_depth
							a0 += s_idx
							invoke emit_slots.emit_spill_e_t0
							s_idx += 1
							addr.near @a0, codegen.s_t0_mov_t1
							invoke hsys.out_cstr
							goto .place_word
						end
						tmp = mem64[stack + frame.nxt]
                        if tmp == 0 then
                            if s_idx <u 4 then
                                a0 := s_aux
                                invoke classify_simple_rhs
                                if r0 == 1 then
                                    mem64[stack + frame.rv] = r1
                                    tmp = 65535
                                    if r1 <=u tmp then
                                        addr.near @a0, codegen.s_ld_arg_pfx
                                        invoke hsys.out_cstr
                                        a0 := s_idx
                                        invoke hsys.out_u64
                                        addr.near @a0, codegen.s_eq_sp
                                        invoke hsys.out_cstr
                                    else
                                        addr.near @a0, codegen.s_movi_a_pfx
                                        invoke hsys.out_cstr
                                        a0 := s_idx
                                        invoke hsys.out_u64
                                        addr.near @a0, codegen.s_comma_sp
                                        invoke hsys.out_cstr
                                    end
                                    a0 = mem64[stack + frame.rv]
                                    invoke hsys.out_u64
                                    invoke hsys.out_nl
                                    s_aux = mem64[stack + frame.nxt]
                                    s_idx += 1
                                    continue
                                elseif r0 == 3 then
                                    mem64[stack + frame.rv] = r1
                                    addr.near @a0, codegen.s_ld_arg_pfx
                                    invoke hsys.out_cstr
                                    a0 := s_idx
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_mov_rs_pfx
                                    invoke hsys.out_cstr
                                    a0 = mem64[stack + frame.rv]
                                    invoke hsys.out_u64
                                    invoke hsys.out_nl
                                    s_aux = mem64[stack + frame.nxt]
                                    s_idx += 1
                                    continue
                                elseif r0 == 4 then
                                    mem64[stack + frame.rv] = r1
                                    addr.near @a0, codegen.s_ld_arg_pfx
                                    invoke hsys.out_cstr
                                    a0 := s_idx
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_ld_arg_mid
                                    invoke hsys.out_cstr
                                    a0 = mem64[stack + frame.rv]
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_rbrack_nl
                                    invoke hsys.out_cstr
                                    s_aux = mem64[stack + frame.nxt]
                                    s_idx += 1
                                    continue
                                end
                            end
                        end

                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        mem64[stack + frame.rv] = a0
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            a1 += s_idx
                            a2 = mem64[stack + frame.vdepth]
                            a2 += s_idx
                            invoke emit_vec.vec_expr
                            a0 = mem64[stack + frame.rv]
                            invoke emit_slots.repr_type
                            a0 := r0
                            invoke emit_vec.storage_lanes
                            tmp := r0
                            if tmp == 2 then
                                addr.near @a0, codegen.s_vec_to_t0_lo
                                invoke hsys.out_cstr
                            else
                                mem64[stack + frame.rv] = tmp
                                addr.near @a0, codegen.s_addr_t1_v
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                a0 += s_idx
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = 0
                                a1 = 1
                                a2 = mem64[stack + frame.rv]
                                invoke emit_vec.emit_vec_store_ptr
                                addr.near @a0, codegen.s_addr_t0_v
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.vdepth]
                                a0 += s_idx
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            end
                        else
                            tmp = mem64[stack + frame.vdepth]
                            tmp += s_idx
                            mem64[state + defs.State.cur_vdepth] = tmp
                            a0 := s_aux
                            a1 := s_depth
                            a1 += s_idx
                            invoke expr
                        end

                    .place_word:
                        tmp = mem64[stack + frame.nxt]
                        if tmp ~= 0 then
                            a0 := s_depth
                            a0 += s_idx
                            invoke emit_slots.emit_spill_e_t0
                        else
                            if s_idx <u 4 then
                                addr.near @a0, codegen.s_ld_arg_pfx
                                invoke hsys.out_cstr
                                a0 := s_idx
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_mov_arg_t0
                                invoke hsys.out_cstr
                            else
                                a0 := s_idx
                                a1 = mem64[stack + frame.xarg_n]
                                invoke emit_wide_arg_t0
                            end
                        end
                        s_aux = mem64[stack + frame.nxt]
                        s_idx += 1
                    end

                    // Reload args 0..argc-2 into a0..a3 (and wide arg4 via t0)
                    s_idx = 0
                    s_argc -= 1
                    while s_idx <u s_argc do
                        if s_idx <u 4 then
                            addr.near @a0, codegen.s_ld_arg_pfx
                            invoke hsys.out_cstr
                            a0 := s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_ld_arg_mid
                            invoke hsys.out_cstr
                            a0 := s_depth
                            a0 += s_idx
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_rbrack_nl
                            invoke hsys.out_cstr
                        else
                            a0 := s_depth
                            a0 += s_idx
                            invoke emit_slots.emit_reload_t0_e
                            a0 := s_idx
                            a1 = mem64[stack + frame.xarg_n]
                            invoke emit_wide_arg_t0
                        end
                        s_idx += 1
                    end
                end
            end

            // Extended-arg convention: pass &frame.xargs in arg5 after args 0..4 are placed
            tmp = mem64[stack + frame.xarg_n]
            if tmp ~= 0 then
                addr.near @a0, codegen.s_addr_t0_xargs
                invoke hsys.out_cstr
                addr.near @a0, codegen.s_put_arg5
                invoke hsys.out_cstr
            end

            // Emit invoke_ind (for TY_FN) or direct invoke <callee>
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_INDIRECT_CALL
            tmp &= a0
            if tmp ~= 0 then
                a0 = mem64[stack + frame.ind_slot]
                invoke emit_slots.emit_reload_t0_e
                addr.near @a0, codegen.s_invoke_ind_cb
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke hsys.out_u64
                invoke hsys.out_nl
            else
                addr.near @a0, codegen.s_invoke
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_name
                else
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke hsys.out_bytes
                end
                invoke hsys.out_nl
            end
            .done:
            tmp = mem64[stack + frame.old_vd]
            mem64[state + defs.State.cur_vdepth] = tmp
        end
        ret
    end

// ---- Lvalue Address Emitter: addr_expr(node_id, depth) -> address in t0 ----

contract addr_expr
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
addr_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_aux @ abi.s2, s_aux2 @ abi.s3
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(bk: u64, bv: u64), align 16
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

			op = mem32[s_np + defs.AstNode.flags]
			op &= defs.NFLG_STATIC_ARRAY
			if op ~= 0 then
				addr.near @a0, codegen.s_addr_t0
				invoke hsys.out_cstr
				a0 = mem32[s_np + defs.AstNode.d]
				invoke sym_name
				invoke hsys.out_nl
				goto .done
			end
            if kind == defs.NK_IDENT then
                op = mem64[state + defs.State.inl_depth]
                if op ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke emit_inline.lookup_inline_param
                    if r0 == 3 then
                        s_aux := r1
                        addr.near @a0, codegen.s_addr_e
                        invoke hsys.out_cstr
                        a0 := s_aux
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        goto .done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                kind:32 = mem32[r0 + defs.Sym.kind]
                if kind == defs.SYMK_SH_EMIT then
                    s_aux := r0
                    addr.near @a0, codegen.s_addr_t0
                    invoke hsys.out_cstr
                    a0 = mem64[s_aux + defs.Sym.name_ptr]
                    a1 = mem64[s_aux + defs.Sym.name_len]
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                    goto .done
                end
                s_aux = mem32[r0 + defs.Sym.slot]
                addr.near @a0, codegen.s_addr_l
                invoke hsys.out_cstr
                a0 := s_aux
                invoke hsys.out_u64
                invoke hsys.out_nl
                goto .done
            end

            if kind == defs.NK_UNARY then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    goto .done
                end
            end

            if kind == defs.NK_FIELD then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_PTR then
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
                elseif kind == defs.TY_CONST_PTR then
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
                else
                    a0 := s_aux
                    a1 := s_depth
                    invoke addr_expr
                end
                s_aux2 = mem64[s_np + defs.AstNode.val]
                if s_aux2 ~= 0 then
                    op = 4095
                    if s_aux2 <=u op then
                        addr.near @a0, codegen.s_t0_add_imm
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    else
                        a0 := s_aux2
                        invoke emit_slots.load_imm_t1
                        addr.near @a0, codegen.s_t0_add_t1
                        invoke hsys.out_cstr
                    end
                end
                goto .done
            end

            if kind == defs.NK_INDEX then
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                s_aux2 := r0
                // Compute element size into s_aux2
                kind = mem32[s_aux2 + defs.TypeDesc.kind]
                a0 = mem32[s_aux2 + defs.TypeDesc.elem]
                invoke emit_slots.repr_type
                s_aux2 = mem32[r0 + defs.TypeDesc.size]

                // Fast path: pointer base in register/stack/inline slot (zero frame.e spill!)
                kind = 0
                mem64[stack + frame.bk] = kind
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                kind = mem32[r0 + defs.TypeDesc.kind]
                if kind == defs.TY_SPAN then
                    goto .ae_idx_spill
                elseif kind == defs.TY_CONST_SPAN then
                    goto .ae_idx_spill
                elseif kind == defs.TY_PTR then
                    goto .ae_chk_simple_ptr
                elseif kind == defs.TY_CONST_PTR then
                .ae_chk_simple_ptr:
                    a0 := s_aux
                    invoke classify_simple_rhs
                    if r0 ~= 0 then
                        mem64[stack + frame.bk] = r0
                        mem64[stack + frame.bv] = r1
                        if r0 == 2 then
                            a0 := r1
                            invoke emit_slots.slot_is_addr_taken
                            if r0 ~= 0 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                invoke expr_has_call
                                if r0 ~= 0 then
                                    kind = 0
                                    mem64[stack + frame.bk] = kind
                                    goto .ae_idx_spill
                                end
                            end
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        goto .ae_idx_scale
                    end
                .ae_idx_spill:
                    a0 := s_aux
                    a1 := s_depth
                    invoke expr
                else
                    a0 := s_aux
                    a1 := s_depth
                    invoke addr_expr
                end

                // Spill base address to frame.e<depth>
                a0 := s_depth
                invoke emit_slots.emit_spill_e_t0

                // Evaluate index into t0 at depth + 1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_depth
                a1 += 1
                invoke expr

            .ae_idx_scale:
                // Scale t0 by elem_size (s_aux2): general power-of-2 shift (1 <= k <= 63) or multiply
                if s_aux2 == 1 then
                    // no scaling
                else
                    kind = 0
                    if s_aux2 ~= 0 then
                        op := s_aux2
                        op -= 1
                        op &= s_aux2
                        if op == 0 then
                            kind = 1
                        end
                    end
                    if kind ~= 0 then
                        op = 0
                        kind := s_aux2
                        while kind >u 1 do
                            kind >>= 1
                            op += 1
                        end
                        s_aux := op
                        addr.near @a0, codegen.s_t0_shl
                        invoke hsys.out_cstr
                        a0 := s_aux
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    else
                        a0 := s_aux2
                        invoke emit_slots.load_imm_t1
                        addr.near @a0, codegen.s_t0_mul_t1
                        invoke hsys.out_cstr
                    end
                end

                // Load base into t1 (direct on simple fast path, or reload from frame.e<depth>) and add
                a0 = mem64[stack + frame.bk]
                if a0 ~= 0 then
                    a1 = mem64[stack + frame.bv]
                    invoke emit_slots.load_rhs_t1
                else
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e
                end
                addr.near @a0, codegen.s_t0_add_t1
                invoke hsys.out_cstr
            end
        .done:
        end
        ret
    end

// ---- CPU f32/f64 Operation & Cast Emitters ----

// fp_binop(op: arg0, is_f32: arg1): operates on t0 (LHS) and t1 (RHS), result in t0
contract fp_binop
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
fp_binop:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let s_op @ abi.s0, s_f32 @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_op := a0
            s_f32 := a1
            if s_f32 ~= 0 then
                if s_op == defs.OP_ADD then
                    addr.near @a0, codegen.s_f32_add
                elseif s_op == defs.OP_SUB then
                    addr.near @a0, codegen.s_f32_sub
                elseif s_op == defs.OP_MUL then
                    addr.near @a0, codegen.s_f32_mul
                elseif s_op == defs.OP_DIV then
                    addr.near @a0, codegen.s_f32_div
                elseif s_op == defs.OP_EQ then
                    addr.near @a0, codegen.s_f32_eq
                elseif s_op == defs.OP_NEQ then
                    addr.near @a0, codegen.s_f32_neq
                elseif s_op == defs.OP_LT then
                    addr.near @a0, codegen.s_f32_lt
                elseif s_op == defs.OP_LE then
                    addr.near @a0, codegen.s_f32_le
                elseif s_op == defs.OP_GT then
                    addr.near @a0, codegen.s_f32_gt
                else
                    addr.near @a0, codegen.s_f32_ge
                end
            else
                if s_op == defs.OP_ADD then
                    addr.near @a0, codegen.s_f64_add
                elseif s_op == defs.OP_SUB then
                    addr.near @a0, codegen.s_f64_sub
                elseif s_op == defs.OP_MUL then
                    addr.near @a0, codegen.s_f64_mul
                elseif s_op == defs.OP_DIV then
                    addr.near @a0, codegen.s_f64_div
                elseif s_op == defs.OP_EQ then
                    addr.near @a0, codegen.s_f64_eq
                elseif s_op == defs.OP_NEQ then
                    addr.near @a0, codegen.s_f64_neq
                elseif s_op == defs.OP_LT then
                    addr.near @a0, codegen.s_f64_lt
                elseif s_op == defs.OP_LE then
                    addr.near @a0, codegen.s_f64_le
                elseif s_op == defs.OP_GT then
                    addr.near @a0, codegen.s_f64_gt
                else
                    addr.near @a0, codegen.s_f64_ge
                end
            end
            invoke hsys.out_cstr
        end
        ret
    end

// cast_needs_norm(src_tid: arg0, dst_tid: arg1, state) -> ret0 = 1 if normalize_t0(dst_tid) is required
contract cast_needs_norm
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
cast_needs_norm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let s_sk @ abi.s0, s_ssz @ abi.s1, s_dk @ abi.s2, s_dsz @ abi.s3, s_dst @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_dst := a1
			invoke emit_slots.repr_type
			s_sk = mem32[r0 + defs.TypeDesc.kind]
			s_ssz = mem32[r0 + defs.TypeDesc.size]
			if s_sk == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke emit_slots.repr_type
				s_sk = mem32[r0 + defs.TypeDesc.kind]
				s_ssz = mem32[r0 + defs.TypeDesc.size]
			end
			a0 := s_dst
			invoke emit_slots.repr_type
			s_dk = mem32[r0 + defs.TypeDesc.kind]
			s_dsz = mem32[r0 + defs.TypeDesc.size]
			if s_dk == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke emit_slots.repr_type
				s_dk = mem32[r0 + defs.TypeDesc.kind]
				s_dsz = mem32[r0 + defs.TypeDesc.size]
			end
			r0 = 1
			if s_dk == defs.TY_UINT then
				if s_sk == defs.TY_UINT then
					if s_dsz >=u s_ssz then
						r0 = 0
					end
				end
				goto .done
			end
			if s_dk ~= defs.TY_INT then
				goto .done
			end
			if s_sk == defs.TY_INT then
				if s_dsz >=u s_ssz then
					r0 = 0
				end
			elseif s_sk == defs.TY_UINT then
				if s_dsz >u s_ssz then
					r0 = 0
				end
			end
		.done:
		end
		ret
	end

// fp_cast(src_tid: arg0, dst_tid: arg1): converts value in t0 from src_tid to dst_tid
contract fp_cast
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
fp_cast:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_src @ abi.s0, s_dst @ abi.s1, s_sk @ abi.s2, s_ssz @ abi.s3, s_dk @ abi.s4
        let dsz @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_dsz: u64, lbl1: u64, lbl2: u64), align 16
            s_src := a0
            s_dst := a1
            invoke emit_slots.repr_type
            s_sk = mem32[r0 + defs.TypeDesc.kind]
            s_ssz = mem32[r0 + defs.TypeDesc.size]
            a0 := s_dst
            invoke emit_slots.repr_type
            s_dk = mem32[r0 + defs.TypeDesc.kind]
            dsz = mem32[r0 + defs.TypeDesc.size]
            mem64[stack + frame.sp_dsz] = dsz

            if s_sk == defs.TY_FLOAT then
                if s_dk == defs.TY_FLOAT then
                    if s_ssz == 4 then
                        if dsz == 8 then
                            addr.near @a0, codegen.s_cast_f32_f64
                            invoke hsys.out_cstr
                        end
                    else
                        if dsz == 4 then
                            addr.near @a0, codegen.s_cast_f64_f32
                            invoke hsys.out_cstr
                        end
                    end
                    goto .done
                end
                // Float -> Int
                if s_dk == defs.TY_INT then
                    if s_ssz == 4 then
                        addr.near @a0, codegen.s_cast_f32_i64
                    else
                        addr.near @a0, codegen.s_cast_f64_i64
                    end
                    invoke hsys.out_cstr
                    a0 := s_dst
                    invoke emit_slots.normalize_t0
                else
                    dsz = mem64[stack + frame.sp_dsz]
                    if dsz <u 8 then
                        if s_ssz == 4 then
                            addr.near @a0, codegen.s_cast_f32_i64
                        else
                            addr.near @a0, codegen.s_cast_f64_i64
                        end
                        invoke hsys.out_cstr
                        a0 := s_dst
                        invoke emit_slots.normalize_t0
                    else
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl1] = r0
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl2] = r0
                        if s_ssz == 4 then
                            addr.near @a0, codegen.s_cf32_u64_1
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cf32_u64_2
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_lbl_def_x86
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cf32_u64_3
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_end_x86_lbl
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_cf64_u64_1
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cf64_u64_2
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_lbl_def_x86
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cf64_u64_3
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_end_x86_lbl
                            invoke hsys.out_cstr
                        end
                    end
                end
                goto .done
            end

            if s_dk == defs.TY_FLOAT then
                // Int -> Float
                dsz = mem64[stack + frame.sp_dsz]
                if s_sk == defs.TY_INT then
                    if dsz == 4 then
                        addr.near @a0, codegen.s_cast_i64_f32
                    else
                        addr.near @a0, codegen.s_cast_i64_f64
                    end
                    invoke hsys.out_cstr
                else
                    if s_ssz <u 8 then
                        if dsz == 4 then
                            addr.near @a0, codegen.s_cast_i64_f32
                        else
                            addr.near @a0, codegen.s_cast_i64_f64
                        end
                        invoke hsys.out_cstr
                    else
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl1] = r0
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.lbl2] = r0
                        dsz = mem64[stack + frame.sp_dsz]
                        if dsz == 4 then
                            addr.near @a0, codegen.s_cu64_f32_1
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f32_2
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_lbl_def_x86
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f32_3
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f32_4
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_cu64_f64_1
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f64_2
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_lbl_def_x86
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl1]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f64_3
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.lbl2]
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_cu64_f64_4
                            invoke hsys.out_cstr
                        end
                    end
                end
                goto .done
            end

            // Pure integer/pointer/enum cast: skip redundant widen normalizations
            a0 := s_src
            a1 := s_dst
            invoke cast_needs_norm
            if r0 ~= 0 then
                a0 := s_dst
                invoke emit_slots.normalize_t0
            end
        .done:
        end
        ret
    end

// ---- Constant-Divisor Strength Reduction (Granlund-Montgomery) ----

// load_imm_r1(val: arg0, state) -> emits `r1 = <val>` or `movi @r1, <val>`
contract load_imm_r1
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
load_imm_r1:
	do
		let a0 @ abi.arg0, s_val @ abi.s0, lim @ abi.t0
		frame save abi.lr, abi.s0, align 16
			s_val := a0
			lim = 65535
			if s_val <=u lim then
				addr.near @a0, codegen.s_r1_eq
				invoke hsys.out_cstr
			else
				addr.near @a0, codegen.s_movi_r1
				invoke hsys.out_cstr
			end
			a0 := s_val
			invoke hsys.out_u64
			invoke hsys.out_nl
		end
		ret
	end

// const_div_magic(bits: arg0 [8/16/32/64], d: arg1 [unsigned, 1..2^bits-1]) -> (ret0 = M', ret1 = L)
// Computes M' = ceil(2^bits * (2^L - d) / d) and L = ceil(log2(d)) using
// portable 64-bit restoring long division only (no widemul/div instructions).
contract const_div_magic
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
const_div_magic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_n @ abi.s0, s_d @ abi.s1, s_l @ abi.s2, s_a @ abi.s3, s_q @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rem: u64, mask: u64, total: u64, idx: u64, bit: u64, qbit: u64, carry: u64), align 16
			s_n := a0
			s_d := a1
			if s_d == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end
			// L = bitlength(d - 1) = ceil(log2(d))
			t0 := s_d
			t0 -= 1
			s_l = 0
			while t0 ~= 0 do
				t0 >>= 1
				s_l += 1
			end
			// a = (2^L - d) mod 2^64 (exact for L <= 64)
			t0 = 1
			t1 = 0
			while t1 <u s_l do
				t0 <<= 1
				t1 += 1
			end
			s_a := t0
			s_a -= s_d
			// mask = 1 << (L - 1) when L > 0
			t0 = 0
			if s_l ~= 0 then
				t0 = 1
				t1 := s_l
				t1 -= 1
				while t1 >u 0 do
					t0 <<= 1
					t1 -= 1
				end
			end
			mem64[stack + frame.mask] = t0
			t0 := s_l
			t0 += s_n
			mem64[stack + frame.total] = t0
			s_q = 0
			t0 = 0
			mem64[stack + frame.rem] = t0
			mem64[stack + frame.idx] = t0
			t1 = mem64[stack + frame.total]
			while t0 <u t1 do
				t1 = 0
				if t0 <u s_l then
					t1 = mem64[stack + frame.mask]
					t1 &= s_a
					if t1 ~= 0 then
						t1 = 1
					end
					t0 = mem64[stack + frame.mask]
					t0 >>= 1
					mem64[stack + frame.mask] = t0
				end
				mem64[stack + frame.bit] = t1
				t0 = mem64[stack + frame.rem]
				t1 := t0
				t1 >>= 63
				mem64[stack + frame.carry] = t1
				t0 <<= 1
				t1 = mem64[stack + frame.bit]
				t0 |= t1
				t1 = mem64[stack + frame.carry]
				if t1 ~= 0 then
					t0 -= s_d
					mem64[stack + frame.rem] = t0
					t1 = 1
				else
					if t0 >=u s_d then
						t0 -= s_d
						mem64[stack + frame.rem] = t0
						t1 = 1
					else
						mem64[stack + frame.rem] = t0
						t1 = 0
					end
				end
				mem64[stack + frame.qbit] = t1
				s_q <<= 1
				t1 = mem64[stack + frame.qbit]
				if t1 ~= 0 then
					s_q |= 1
				end
				t0 = mem64[stack + frame.idx]
				t0 += 1
				mem64[stack + frame.idx] = t0
				t1 = mem64[stack + frame.total]
			end
			t0 = mem64[stack + frame.rem]
			if t0 ~= 0 then
				s_q += 1
			end
			r0 := s_q
			r1 := s_l
		.done:
		end
		ret
	end

// emit_const_divmod(bin_np: arg0, op: arg1, depth: arg2, state) -> ret0 = 1 if emitted
// Always evaluates LHS first (preserving side effects). Divides/modulos by an integer constant:
// - unsigned pow2 keeps the legacy shift/mask fast path identical
// - unsigned non-pow2 uses Granlund-Montgomery multiply-shift (mul/umulh, zero div/udiv)
// - signed uses sign-magnitude + unsigned multiply-shift + sext* normalization
// - preserves Hydro non-trapping semantics: x/0=0, x%0=0, INT_MIN/-1=INT_MIN, INT_MIN%-1=0
contract emit_const_divmod
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_const_divmod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
		let s_np @ abi.s0, s_op @ abi.s1, s_depth @ abi.s2, s_kind @ abi.s3, s_sz @ abi.s4
		let kind @ abi.t0, op @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tid: u64, dval: u64, bits: u64, magic: u64, lsh: u64, dabs: u64, negd: u64), align 16
			s_np := a0
			s_op := a1
			s_depth := a2
			kind = mem32[s_np + defs.AstNode.type_id]
			mem64[stack + frame.tid] = kind
			a0 := kind
			invoke emit_slots.repr_type
			s_kind = mem32[r0 + defs.TypeDesc.kind]
			s_sz = mem32[r0 + defs.TypeDesc.size]
			if s_kind == defs.TY_ENUM then
				a0 = mem32[r0 + defs.TypeDesc.count]
				invoke emit_slots.repr_type
				s_kind = mem32[r0 + defs.TypeDesc.kind]
				s_sz = mem32[r0 + defs.TypeDesc.size]
			end
			if s_kind ~= defs.TY_UINT then
				if s_kind ~= defs.TY_INT then
					r0 = 0
					goto .done
				end
			end
			a0 = mem32[s_np + defs.AstNode.b]
			invoke classify_simple_rhs
			if r0 ~= 1 then
				r0 = 0
				goto .done
			end
			op = r1
			if s_kind == defs.TY_UINT then
				if s_sz == 1 then
					op &= 255
				elseif s_sz == 2 then
					op &= 65535
				elseif s_sz == 4 then
					movi @kind, 0xffffffff
					op &= kind
				end
			else
				if s_sz == 1 then
					op = sext8(op)
				elseif s_sz == 2 then
					op = sext16(op)
				elseif s_sz == 4 then
					op = sext32(op)
				end
			end
			mem64[stack + frame.dval] = op
			kind = s_sz
			kind <<= 3
			mem64[stack + frame.bits] = kind

			if s_kind == defs.TY_UINT then
				op = mem64[stack + frame.dval]
				if op ~= 0 then
					kind = op
					kind -= 1
					kind &= op
					if kind == 0 then
						a0 = mem32[s_np + defs.AstNode.a]
						a1 := s_depth
						invoke expr
						op = mem64[stack + frame.dval]
						if s_op == defs.OP_DIV then
							if op ~= 1 then
								kind = 0
								while op >u 1 do
									op >>= 1
									kind += 1
								end
								mem64[stack + frame.lsh] = kind
								addr.near @a0, codegen.s_t0_shr
								invoke hsys.out_cstr
								a0 = mem64[stack + frame.lsh]
								invoke hsys.out_u64
								invoke hsys.out_nl
							end
						else
							op -= 1
							mem64[stack + frame.lsh] = op
							if op == 0 then
								addr.near @a0, codegen.s_t0_zero
								invoke hsys.out_cstr
							else
								movi @kind, 2147483647
								if op <=u kind then
									addr.near @a0, codegen.s_t0_and_imm
									invoke hsys.out_cstr
									a0 = mem64[stack + frame.lsh]
									invoke hsys.out_u64
									invoke hsys.out_nl
								else
									a0 = mem64[stack + frame.lsh]
									invoke emit_slots.load_imm_t1
									addr.near @a0, codegen.s_t0_and_t1
									invoke hsys.out_cstr
								end
							end
						end
						r0 = 1
						goto .done
					end
				end
				if op == 0 then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_depth
					invoke expr
					addr.near @a0, codegen.s_t0_zero
					invoke hsys.out_cstr
					r0 = 1
					goto .done
				end
				a0 = mem64[stack + frame.bits]
				a1 = mem64[stack + frame.dval]
				invoke const_div_magic
				mem64[stack + frame.magic] = r0
				mem64[stack + frame.lsh] = r1
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				a0 = mem64[stack + frame.magic]
				invoke emit_slots.load_imm_t1
				kind = mem64[stack + frame.bits]
				if kind == 64 then
					addr.near @a0, codegen.s_cd_mulhi64_t1
					invoke hsys.out_cstr
				else
					addr.near @a0, codegen.s_t1_mul_t0
					invoke hsys.out_cstr
					addr.near @a0, codegen.s_t1_shr
					invoke hsys.out_cstr
					a0 = mem64[stack + frame.bits]
					invoke hsys.out_u64
					invoke hsys.out_nl
				end
				addr.near @a0, codegen.s_r0_mov_t0
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_r0_sub_t1
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_r0_shr1
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_r0_add_t1
				invoke hsys.out_cstr
				kind = mem64[stack + frame.lsh]
				if kind >u 1 then
					kind -= 1
					mem64[stack + frame.lsh] = kind
					addr.near @a0, codegen.s_r0_shr
					invoke hsys.out_cstr
					a0 = mem64[stack + frame.lsh]
					invoke hsys.out_u64
					invoke hsys.out_nl
				end
				if s_op == defs.OP_DIV then
					addr.near @a0, codegen.s_t0_mov_r0
					invoke hsys.out_cstr
				else
					a0 = mem64[stack + frame.dval]
					invoke emit_slots.load_imm_t1
					addr.near @a0, codegen.s_r0_mul_t1
					invoke hsys.out_cstr
					addr.near @a0, codegen.s_t0_sub_r0
					invoke hsys.out_cstr
				end
				r0 = 1
				goto .done
			end

			// Signed constant divisor
			op = mem64[stack + frame.dval]
			if op == 0 then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				addr.near @a0, codegen.s_t0_zero
				invoke hsys.out_cstr
				r0 = 1
				goto .done
			end
			if op == 1 then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				if s_op == defs.OP_MOD then
					addr.near @a0, codegen.s_t0_zero
					invoke hsys.out_cstr
				end
				r0 = 1
				goto .done
			end
			kind = 0
			kind -= 1
			if op == kind then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				if s_op == defs.OP_MOD then
					addr.near @a0, codegen.s_t0_zero
					invoke hsys.out_cstr
				else
					addr.near @a0, codegen.s_t0_neg
					invoke hsys.out_cstr
					if s_sz <u 8 then
						a0 = mem64[stack + frame.tid]
						invoke emit_slots.normalize_t0
					end
				end
				r0 = 1
				goto .done
			end
			// INT_MIN check
			if s_sz == 1 then
				movi @kind, 0xffffffffffffff80
			elseif s_sz == 2 then
				movi @kind, 0xffffffffffff8000
			elseif s_sz == 4 then
				movi @kind, 0xffffffff80000000
			else
				movi @kind, 0x8000000000000000
			end
			if op == kind then
				a0 = mem32[s_np + defs.AstNode.a]
				a1 := s_depth
				invoke expr
				a0 = mem64[stack + frame.dval]
				invoke emit_slots.load_imm_t1
				if s_op == defs.OP_DIV then
					addr.near @a0, codegen.s_cd_intmin_div
					invoke hsys.out_cstr
				else
					addr.near @a0, codegen.s_cd_intmin_mod
					invoke hsys.out_cstr
				end
				r0 = 1
				goto .done
			end
			// General signed: dabs = |d|, sign = (d < 0)
			op = mem64[stack + frame.dval]
			kind = 0
			if op <s 0 then
				kind = 1
				mem64[stack + frame.negd] = kind
				kind = 0
				kind -= op
				op := kind
			else
				mem64[stack + frame.negd] = kind
			end
			mem64[stack + frame.dabs] = op
			a0 = mem64[stack + frame.bits]
			a1 = op
			invoke const_div_magic
			mem64[stack + frame.magic] = r0
			mem64[stack + frame.lsh] = r1
			a0 = mem32[s_np + defs.AstNode.a]
			a1 := s_depth
			invoke expr
			addr.near @a0, codegen.s_cd_abs
			invoke hsys.out_cstr
			if s_op == defs.OP_DIV then
				kind = mem64[stack + frame.negd]
				if kind ~= 0 then
					addr.near @a0, codegen.s_cd_t1_xor1
					invoke hsys.out_cstr
				end
			end
			a0 = mem64[stack + frame.magic]
			invoke load_imm_r1
			kind = mem64[stack + frame.bits]
			if kind == 64 then
				addr.near @a0, codegen.s_cd_mulhi64_r1
				invoke hsys.out_cstr
			else
				addr.near @a0, codegen.s_r1_mul_t0
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_r1_shr
				invoke hsys.out_cstr
				a0 = mem64[stack + frame.bits]
				invoke hsys.out_u64
				invoke hsys.out_nl
			end
			addr.near @a0, codegen.s_r0_mov_t0
			invoke hsys.out_cstr
			addr.near @a0, codegen.s_r0_sub_r1
			invoke hsys.out_cstr
			addr.near @a0, codegen.s_r0_shr1
			invoke hsys.out_cstr
			addr.near @a0, codegen.s_r0_add_r1
			invoke hsys.out_cstr
			kind = mem64[stack + frame.lsh]
			if kind >u 1 then
				kind -= 1
				mem64[stack + frame.lsh] = kind
				addr.near @a0, codegen.s_r0_shr
				invoke hsys.out_cstr
				a0 = mem64[stack + frame.lsh]
				invoke hsys.out_u64
				invoke hsys.out_nl
			end
			if s_op == defs.OP_DIV then
				addr.near @a0, codegen.s_t0_mov_r0
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_cd_if_t1_nz_then
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_cd_neg_t0_i16
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_end_i12
				invoke hsys.out_cstr
			else
				a0 = mem64[stack + frame.dabs]
				invoke load_imm_r1
				addr.near @a0, codegen.s_r0_mul_r1
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_t0_sub_r0
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_cd_if_t1_nz_then
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_cd_neg_t0_i16
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_end_i12
				invoke hsys.out_cstr
			end
			if s_sz <u 8 then
				a0 = mem64[stack + frame.tid]
				invoke emit_slots.normalize_t0
			end
			r0 = 1
		.done:
		end
		ret
	end

// ---- Deterministic Integer Division / Modulo Helper ----
// int_divmod(op: arg0 [OP_DIV or OP_MOD], type_id: arg1, state)
// Inputs in emitted code: LHS in t0 (r10/x9), RHS in t1 (r11/x10). Output in t0.
// Semantics: divisor == 0 -> 0; signed INT_MIN / -1 -> INT_MIN (no #DE trap); signed INT_MIN % -1 -> 0.
contract int_divmod
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
int_divmod:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_op @ abi.s0, s_tid @ abi.s1, s_lbl1 @ abi.s2, s_lbl2 @ abi.s3, kind @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_op := a0
            s_tid := a1
            a0 := s_tid
            invoke emit_slots.repr_type
            kind = mem32[r0 + defs.TypeDesc.kind]
            if kind == defs.TY_INT then
                invoke emit_slots.alloc_lbl
                s_lbl1 := r0
                invoke emit_slots.alloc_lbl
                s_lbl2 := r0
                if s_op == defs.OP_DIV then
                    addr.near @a0, codegen.s_sdiv_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_sdiv_2
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_sdiv_3
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_sdiv_4
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_sdiv_5
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_smod_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_smod_2
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_smod_3
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_smod_4
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_smod_5
                    invoke hsys.out_cstr
                end
            else
                if s_op == defs.OP_DIV then
                    addr.near @a0, codegen.s_udiv_all
                else
                    addr.near @a0, codegen.s_umod_all
                end
                invoke hsys.out_cstr
            end
            a0 := s_tid
            invoke emit_slots.normalize_t0
        end
        ret
    end

// ---- Expression Emitter: expr(node_id, depth) -> result in t0 ----

contract expr
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
        let s_id @ abi.s0, s_np @ abi.s1, s_depth @ abi.s2, s_aux @ abi.s3, s_aux2 @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(b_kind: u64, idx_r: u64), align 16
            s_id := a0
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

			// Span expressions produce (pointer, length) in t0, t1. Save only
			// values that must survive evaluation of the next operand.
			if kind == defs.NK_SPAN_CTOR then
				goto .make_span
			elseif kind == defs.NK_SUBSPAN then
			.make_span:
				s_aux = mem32[s_np + defs.AstNode.a]
				a0 := s_aux
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke emit_slots.repr_type
				s_aux2 = mem32[r0 + defs.TypeDesc.kind]
				a0 := s_aux
				a1 := s_depth
				if s_aux2 == defs.TY_ARRAY then
					invoke addr_expr
				else
					invoke expr
				end
				a0 := s_depth
				invoke emit_slots.emit_spill_e_t0
				s_aux := s_depth
				s_aux += 1
				kind = mem32[s_np + defs.AstNode.kind]
				if kind == defs.NK_SUBSPAN then
					s_aux2 -= defs.TY_SPAN
					if s_aux2 <=u 1 then
						addr.near @a0, codegen.s_t0_mov_t1
						invoke hsys.out_cstr
						a0 := s_aux
						invoke emit_slots.emit_spill_e_t0
						s_aux += 1
					end
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_aux
				invoke expr
				kind = mem32[s_np + defs.AstNode.kind]
				if kind == defs.NK_SUBSPAN then
					a0 := s_aux
					invoke emit_slots.emit_spill_e_t0
					a0 = mem32[s_np + defs.AstNode.c]
					a1 := s_aux
					a1 += 1
					invoke expr
					if s_aux2 <=u 1 then
						a0 := s_depth
						a0 += 1
						invoke emit_slots.emit_reload_t1_e
						addr.near @a0, codegen.s_span_clamp_hi
						invoke hsys.out_cstr
					end
					a0 := s_aux
					invoke emit_slots.emit_reload_t1_e
					addr.near @a0, codegen.s_span_clamp_lo
					invoke hsys.out_cstr
					addr.near @a0, codegen.s_t0_sub_t1
					invoke hsys.out_cstr
					// Reuse the low-bound slot for length while scaling the clamped offset.
					a0 := s_aux
					invoke emit_slots.emit_spill_e_t0
					addr.near @a0, codegen.s_t0_mov_t1
					invoke hsys.out_cstr
					a0 = mem32[s_np + defs.AstNode.type_id]
					invoke emit_slots.repr_type
					a0 = mem32[r0 + defs.TypeDesc.elem]
					invoke type_size
					if r0 ~= 1 then
						a0 := r0
						invoke emit_slots.load_imm_t1
						addr.near @a0, codegen.s_t0_mul_t1
						invoke hsys.out_cstr
					end
					a0 := s_depth
					invoke emit_slots.emit_reload_t1_e
					addr.near @a0, codegen.s_t0_add_t1
					invoke hsys.out_cstr
					a0 := s_aux
					invoke emit_slots.emit_reload_t1_e
					goto .done
				end
				addr.near @a0, codegen.s_t1_mov_t0
				invoke hsys.out_cstr
				a0 := s_depth
				invoke emit_slots.emit_reload_t0_e
				goto .done
			end
			a0 = mem32[s_np + defs.AstNode.type_id]
			invoke emit_slots.is_span
			if r0 ~= 0 then
				kind = mem32[s_np + defs.AstNode.kind]
				if kind == defs.NK_NIL_LIT then
					addr.near @a0, codegen.s_span_zero
				elseif kind == defs.NK_CALL then
					a0 := s_id
					a1 := s_depth
					a2 = mem64[state + defs.State.cur_vdepth]
					invoke call_raw
					addr.near @a0, codegen.s_span_result
				elseif kind == defs.NK_CAST then
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_depth
					invoke expr
					goto .done
				else
					a0 := s_id
					a1 := s_depth
					invoke addr_expr
					addr.near @a0, codegen.s_span_load
				end
				invoke hsys.out_cstr
				goto .done
			end
			kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_INT_LIT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_FLOAT_LIT then
                kind = mem32[s_np + defs.AstNode.type_id]
                if kind == defs.TY_ID_F32 then
                    a0 = mem32[s_np + defs.AstNode.a]
                else
                    a0 = mem64[s_np + defs.AstNode.val]
                end
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_BOOL_LIT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_NIL_LIT then
                addr.near @a0, codegen.s_t0_zero
                invoke hsys.out_cstr
                goto .done
            end

            if kind == defs.NK_STR_LIT then
                addr.near @a0, codegen.s_addr_str
                invoke hsys.out_cstr
                a0 := s_id
                invoke hsys.out_u64
                invoke hsys.out_nl
                goto .done
            end

            if kind == defs.NK_SIZEOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_ALIGNOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_OFFSETOF then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_ENUM_DOT then
                a0 = mem64[s_np + defs.AstNode.val]
                invoke emit_slots.load_imm_t0
                goto .done
            end

            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_inline.lookup_inline_param
                if r0 ~= 0 then
                    s_aux := r0
                    s_aux2 := r1
                    if s_aux == 1 then
                        a0 := s_aux2
                        invoke emit_slots.load_imm_t0
                    elseif s_aux == 2 then
                        addr.near @a0, codegen.s_t0_mov_pfx
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_rs_pfx
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    elseif s_aux == 3 then
                        a0 := s_aux2
                        invoke emit_slots.emit_reload_t0_e
                    else
                        a0 := s_aux2
                        invoke emit_slots.load_slot_t0
                    end
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_aux := r0
                kind = mem32[s_aux + defs.Sym.kind]
                if kind == defs.SYMK_CONST then
                    a0 = mem64[s_aux + defs.Sym.val]
                    kind = mem32[s_aux + defs.Sym.type_id]
                    if kind == defs.TY_ID_UNTYPED_FLOAT then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            a0 = mem64[s_aux + defs.Sym.aux]
                        end
                    end
                    invoke emit_slots.load_imm_t0
                elseif kind == defs.SYMK_PIN then
                    addr.near @a0, codegen.s_t0_eq_sp
                    invoke hsys.out_cstr
                    a0 = mem64[s_aux + defs.Sym.name_ptr]
                    a1 = mem64[s_aux + defs.Sym.name_len]
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                elseif kind == defs.SYMK_FUNC then
                    kind = mem32[s_aux + defs.Sym.flags]
                    movi @op, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                    kind &= op
                    if kind ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, sema.m_fnptr_pin
                        invoke hsys.diag_err
                    end
                    addr.near @a0, codegen.s_addr_t0
                    invoke hsys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sym_name
                    invoke hsys.out_nl
                else
                    s_aux2 = mem32[s_aux + defs.Sym.slot]
                    a0 = mem32[s_aux + defs.Sym.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_STRUCT then
                        addr.near @a0, codegen.s_addr_l
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    elseif kind == defs.TY_ARRAY then
                        addr.near @a0, codegen.s_addr_l
                        invoke hsys.out_cstr
                        a0 := s_aux2
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                    else
                        a0 := s_aux2
                        invoke emit_slots.load_slot_t0
                    end
                end
                goto .done
            end

            if kind == defs.NK_UNARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    a0 := r1
                    invoke emit_slots.load_imm_t0
                    goto .done
                end
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_ADDR then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke addr_expr
                elseif op == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.is_scalar_mem_type
                    if r0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.a]
                        invoke emit_slots.get_ptr_reg
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            a1 := r0
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a2 = 0
                            invoke emit_slots.emit_load_base_off
                            goto .done
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.load_typed_t0
                elseif op == defs.OP_NEG then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    kind = mem32[s_np + defs.AstNode.type_id]
                    if kind == defs.TY_ID_F32 then
                        addr.near @a0, codegen.s_f32_neg
                        invoke hsys.out_cstr
                    elseif kind == defs.TY_ID_F64 then
                        addr.near @a0, codegen.s_f64_neg
                        invoke hsys.out_cstr
                    elseif kind == defs.TY_ID_UNTYPED_FLOAT then
                        addr.near @a0, codegen.s_f64_neg
                        invoke hsys.out_cstr
                    else
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.is_u32_type
                        if r0 ~= 0 then
                            addr.near @a0, codegen.s_t0_32_neg
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_neg
                            invoke hsys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                    end
                elseif op == defs.OP_BITNOT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_not
                        invoke hsys.out_cstr
                    else
                        addr.near @a0, codegen.s_t0_not
                        invoke hsys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.normalize_t0
                    end
                elseif op == defs.OP_NOT then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_bool_not
                    invoke hsys.out_cstr
                end
                goto .done
            end

            if kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.is_u32_type
                if r0 ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux2 := r0
                    a0 = mem32[s_aux2 + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind ~= defs.TY_FLOAT then
                        kind = mem32[s_aux2 + defs.AstNode.kind]
                        if kind == defs.NK_INT_LIT then
                            a0 = mem64[s_aux2 + defs.AstNode.val]
                            movi @a1, 4294967295
                            a0 &= a1
                            invoke emit_slots.load_imm_t0
                            goto .done
                        end
                        a0 := s_aux
                        invoke emit_slots.get_ident_reg
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            s_aux2 := r0
                            addr.near @a0, codegen.s_t0_32_mov_rs
                            invoke hsys.out_cstr
                            a0 := s_aux2
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_zext32_rs_2
                            invoke hsys.out_cstr
                            goto .done
                        end
                    end
                end
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                a1 = mem32[s_np + defs.AstNode.type_id]
                invoke fp_cast
                goto .done
            end

            if kind == defs.NK_FIELD then
				a0 = mem32[s_np + defs.AstNode.a]
				invoke parser.node_ptr
				a0 = mem32[r0 + defs.AstNode.type_id]
				invoke emit_slots.is_span
				if r0 ~= 0 then
					a0 = mem32[s_np + defs.AstNode.a]
					invoke emit_slots.get_local_base_slot
					if r0 == 1 then
						s_aux := r1
						addr.near @a0, codegen.s_ld_l
						invoke hsys.out_cstr
						a0 := s_aux
						invoke hsys.out_u64
						op = mem64[s_np + defs.AstNode.val]
						if op == 8 then
							addr.near @a0, codegen.s_span_read_length
						else
							addr.near @a0, codegen.s_rbrack_nl
						end
						invoke hsys.out_cstr
						goto .done
					end
					a0 = mem32[s_np + defs.AstNode.a]
					a1 := s_depth
					invoke expr
					op = mem64[s_np + defs.AstNode.val]
					if op == 8 then
						addr.near @a0, codegen.s_t0_mov_t1
						invoke hsys.out_cstr
					end
					goto .done
				end
                // Single-lane vector swizzle producing scalar f32/i32/u32 in t0
                op = mem32[s_np + defs.AstNode.op]
                if op == 1 then
                    s_aux = mem64[s_np + defs.AstNode.val]
                    s_aux >>= 4
                    s_aux &= 15                             // lane 0..5
                    if s_aux == 4 then
                        addr.near @a0, codegen.s_t0_zero
                        invoke hsys.out_cstr
                    elseif s_aux == 5 then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            a0 = 16256
                            a0 <<= 16
                            invoke emit_slots.load_imm_t0
                        else
                            a0 = 1
                            invoke emit_slots.load_imm_t0
                        end
                    else
                        s_aux2 = mem32[s_np + defs.AstNode.a]
                        a0 := s_aux2
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .efld_swz_ptr
                        elseif kind == defs.TY_CONST_PTR then
                        .efld_swz_ptr:
                            a0 = mem32[r0 + defs.TypeDesc.elem]
                            invoke emit_slots.repr_type
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.b_kind] = kind
                            a0 := s_aux2
                            a1 := s_depth
                            invoke expr
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.b_kind]
                            invoke emit_vec.emit_vec_load_ptr
                        else
                            a0 := s_aux2
                            a1 := s_depth
                            a2 = mem64[state + defs.State.cur_vdepth]
                            invoke emit_vec.vec_expr
                        end
                        a0 := s_aux
                        invoke emit_vec.emit_vec_extract_t0
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.is_u32_type
                        if r0 == 0 then
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                    end
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_SH_EMIT then
                        s_aux := r0
                        addr.near @a0, codegen.s_movi_t0
                        invoke hsys.out_cstr
                        a0 = mem64[s_aux + defs.Sym.name_ptr]
                        a1 = mem64[s_aux + defs.Sym.name_len]
                        invoke hsys.out_bytes
                        a0 = 46 // '.'
                        invoke hsys.out_ch
                        a0 = mem64[s_np + defs.AstNode.ptr]
                        a1 = mem64[s_np + defs.AstNode.len]
                        invoke hsys.out_bytes
                        invoke hsys.out_nl
                        goto .done
                    end
                    if kind == defs.SYMK_ENUM_VAR then
                        a0 = mem64[s_np + defs.AstNode.val]
                        invoke emit_slots.load_imm_t0
                        goto .done
                    elseif kind == defs.SYMK_CONST then
                        kind = mem32[r0 + defs.Sym.type_id]
                        if kind == defs.TY_ID_UNTYPED_FLOAT then
                            kind = mem32[s_np + defs.AstNode.type_id]
                            if kind == defs.TY_ID_F32 then
                                a0 = mem64[r0 + defs.Sym.aux]
                            else
                                a0 = mem64[s_np + defs.AstNode.val]
                            end
                        else
                            a0 = mem64[s_np + defs.AstNode.val]
                        end
                        invoke emit_slots.load_imm_t0
                        goto .done
                    elseif kind == defs.SYMK_IMPORT_FUNC then
                        goto .fld_fn_val
                    elseif kind == defs.SYMK_FUNC then
                    .fld_fn_val:
                        kind = mem32[r0 + defs.Sym.flags]
                        movi @op, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                        kind &= op
                        if kind ~= 0 then
                            a0 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, sema.m_fnptr_pin
                            invoke hsys.diag_err
                        end
                        addr.near @a0, codegen.s_addr_t0
                        invoke hsys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.d]
                        invoke sym_name
                        invoke hsys.out_nl
                        goto .done
                    end
                end
                // Opt 2: Fused base+offset load for scalar fields within portable disp range
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.is_scalar_mem_type
                if r0 ~= 0 then
                    a1 := r0
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke emit_slots.disp_ok
                    if r0 ~= 0 then
                        s_aux = mem32[s_np + defs.AstNode.a]
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .fld_ptr
                        elseif kind == defs.TY_CONST_PTR then
                        .fld_ptr:
                            a0 := s_aux
                            invoke emit_slots.get_ptr_reg
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                a1 := r0
                                a0 = mem32[s_np + defs.AstNode.type_id]
                                a2 = mem64[s_np + defs.AstNode.val]
                                invoke emit_slots.emit_load_base_off
                                goto .done
                            end
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = codegen.REG_SEL_T0
                            a2 = mem64[s_np + defs.AstNode.val]
                            invoke emit_slots.emit_load_base_off
                            goto .done
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke addr_expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = codegen.REG_SEL_T0
                            a2 = mem64[s_np + defs.AstNode.val]
                            invoke emit_slots.emit_load_base_off
                            goto .done
                        end
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.load_typed_t0
                goto .done
            end

            if kind == defs.NK_INDEX then
                // Opt 2: Fused base+const_idx*elem_size load for scalar elements within portable disp range
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.is_scalar_mem_type
                if r0 ~= 0 then
                    s_aux2 := r0
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke classify_simple_rhs
                    if r0 == 1 then
                        op = 4095
                        if r1 <=u op then
                            op := r1
                            op *= s_aux2
                            a1 := s_aux2
                            s_aux2 := op
                            a0 := op
                            invoke emit_slots.disp_ok
                            if r0 ~= 0 then
                                s_aux = mem32[s_np + defs.AstNode.a]
                                a0 := s_aux
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.type_id]
                                invoke emit_slots.repr_type
                                kind = mem32[r0 + defs.TypeDesc.kind]
                                if kind == defs.TY_PTR then
                                    goto .idx_ptr
                                elseif kind == defs.TY_CONST_PTR then
                                .idx_ptr:
                                    a0 := s_aux
                                    invoke emit_slots.get_ptr_reg
                                    if r0 <u codegen.GP_SLOT_LIMIT then
                                        a1 := r0
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        a2 := s_aux2
                                        invoke emit_slots.emit_load_base_off
                                        goto .done
                                    end
                                    a0 := s_aux
                                    a1 := s_depth
                                    invoke expr
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    a1 = codegen.REG_SEL_T0
                                    a2 := s_aux2
                                    invoke emit_slots.emit_load_base_off
                                    goto .done
                                else
                                    a0 := s_aux
                                    a1 := s_depth
                                    invoke addr_expr
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    a1 = codegen.REG_SEL_T0
                                    a2 := s_aux2
                                    invoke emit_slots.emit_load_base_off
                                    goto .done
                                end
                            end
                        end
                    end
                    // #156: Zero-spill runtime indexed load via portable `memW[base + idx * S]`
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke emit_slots.get_ptr_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke emit_slots.get_ident_reg
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            a2 := r0
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 := s_aux2
                            invoke emit_slots.emit_load_base_idx
                            goto .done
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.normalize_t0
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        a1 := s_aux2
                        a2 = codegen.REG_SEL_T0
                        invoke emit_slots.emit_load_base_idx
                        goto .done
                    end
                    a0 := s_aux
                    invoke emit_slots.get_local_base_slot
                    if r0 ~= 0 then
                        mem64[stack + frame.b_kind] = r0
                        s_aux2 := r1
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke emit_slots.get_ident_reg
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            mem64[stack + frame.idx_r] = r0
                        else
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                            op = codegen.REG_SEL_T0
                            mem64[stack + frame.idx_r] = op
                        end
                        kind = mem64[stack + frame.b_kind]
                        if kind == 1 then
                            a0 := s_aux2
                            invoke emit_slots.load_slot_t1
                        else
                            addr.near @a0, codegen.s_addr_t1_l
                            invoke hsys.out_cstr
                            a0 := s_aux2
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                        end
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        a1 = codegen.REG_SEL_T1
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_slots.emit_load_base_idx
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_ident_reg
                    if r0 <u codegen.GP_SLOT_LIMIT then
                        s_aux2 := r0
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_PTR then
                            goto .idx_dyn_p
                        elseif kind == defs.TY_CONST_PTR then
                        .idx_dyn_p:
                            a0 := s_aux
                            a1 := s_depth
                            invoke expr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            a1 = codegen.REG_SEL_T0
                            a2 := s_aux2
                            invoke emit_slots.emit_load_base_idx
                            goto .done
                        end
                    end
                end
                a0 := s_id
                a1 := s_depth
                invoke addr_expr
                a0 = mem32[s_np + defs.AstNode.type_id]
                invoke emit_slots.load_typed_t0
                goto .done
            end

            if kind == defs.NK_BINARY then
                a0 := s_id
                invoke try_eval_int_const
                if r0 ~= 0 then
                    a0 := r1
                    invoke emit_slots.load_imm_t0
                    goto .done
                end
                s_aux = mem32[s_np + defs.AstNode.op]

                // Short-circuit AND
                if s_aux == defs.OP_AND then
                    invoke emit_slots.alloc_lbl
                    s_aux2 := r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_if_t0_z_goto
                    invoke hsys.out_cstr
                    a0 := s_aux2
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_end_nl
                    invoke hsys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_lbl_def
                    invoke hsys.out_cstr
                    a0 := s_aux2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_colon_nl
                    invoke hsys.out_cstr
                    goto .done
                end

                // Short-circuit OR
                if s_aux == defs.OP_OR then
                    invoke emit_slots.alloc_lbl
                    s_aux2 := r0
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_if_t0_nz_goto
                    invoke hsys.out_cstr
                    a0 := s_aux2
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    addr.near @a0, codegen.s_end_nl
                    invoke hsys.out_cstr
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_lbl_def
                    invoke hsys.out_cstr
                    a0 := s_aux2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_colon_nl
                    invoke hsys.out_cstr
                    goto .done
                end

                // Vector equality: a == b / a ~= b -> bool in t0
                if s_aux == defs.OP_EQ then
                    goto .chk_vec_eq
                elseif s_aux == defs.OP_NEQ then
                .chk_vec_eq:
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    mem64[stack + frame.b_kind] = a0
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.b_kind]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.elem]
                        mem64[stack + frame.b_kind] = kind
                        kind = mem32[r0 + defs.TypeDesc.count]
                        mem64[stack + frame.idx_r] = kind

                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke emit_vec.is_simple_vec_rhs
                        if r0 ~= 0 then
                            a0 = mem32[s_np + defs.AstNode.a]
                            a1 := s_depth
                            a2 = mem64[state + defs.State.cur_vdepth]
                            invoke emit_vec.vec_expr
                            a0 = mem32[s_np + defs.AstNode.b]
                            a1 = mem64[stack + frame.idx_r]
                            invoke emit_vec.emit_simple_vec_rhs_v1
                            if s_aux == defs.OP_NEQ then
                                a0 = 1
                            else
                                a0 = 0
                            end
                            a1 = mem64[stack + frame.b_kind]
                            a2 = mem64[stack + frame.idx_r]
                            invoke emit_vec.emit_vec_eq
                            goto .done
                        end

                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        invoke emit_vec.vec_expr
                        addr.near @a0, codegen.s_addr_t1_v
                        invoke hsys.out_cstr
                        a0 = mem64[state + defs.State.cur_vdepth]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec.emit_vec_store_ptr

                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        a2 += 1
                        invoke emit_vec.vec_expr
                        addr.near @a0, codegen.s_vec_mov_10
                        invoke hsys.out_cstr

                        addr.near @a0, codegen.s_addr_t0_v
                        invoke hsys.out_cstr
                        a0 = mem64[state + defs.State.cur_vdepth]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec.emit_vec_load_ptr

                        if s_aux == defs.OP_NEQ then
                            a0 = 1
                        else
                            a0 = 0
                        end
                        a1 = mem64[stack + frame.b_kind]
                        a2 = mem64[stack + frame.idx_r]
                        invoke emit_vec.emit_vec_eq
                        goto .done
                    end
                end

                // Constant or runtime shifts
                if s_aux == defs.OP_SHL then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_const_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        a0 = 0
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        a2 := s_aux2
                        invoke emit_slots.shift_t0
                    else
                        a0 := s_np
                        a1 := s_depth
                        invoke bin_operands
                        a0 = 0
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.var_shift_t0_t1
                    end
                    goto .done
                end

                if s_aux == defs.OP_SHR then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke emit_slots.get_const_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        a0 = 1
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        a2 := s_aux2
                        invoke emit_slots.shift_t0
                    else
                        a0 := s_np
                        a1 := s_depth
                        invoke bin_operands
                        a0 = 1
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.var_shift_t0_t1
                    end
                    goto .done
                end

                // Fast path for integer + / - with small immediate (0..4095), incl. commutative `imm + x`
                if s_aux == defs.OP_ADD then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind ~= defs.TY_FLOAT then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            op = 4095
                            if r1 <=u op then
                                s_aux2 := r1
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke expr
                                if s_aux2 ~= 0 then
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke emit_slots.is_u32_type
                                    if r0 ~= 0 then
                                        addr.near @a0, codegen.s_t0_32_add_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                    else
                                        addr.near @a0, codegen.s_t0_add_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        invoke emit_slots.normalize_t0
                                    end
                                end
                                goto .done
                            end
                        end
                        a0 = mem32[s_np + defs.AstNode.a]
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            op = 4095
                            if r1 <=u op then
                                s_aux2 := r1
                                a0 = mem32[s_np + defs.AstNode.b]
                                a1 := s_depth
                                invoke expr
                                if s_aux2 ~= 0 then
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke emit_slots.is_u32_type
                                    if r0 ~= 0 then
                                        addr.near @a0, codegen.s_t0_32_add_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                    else
                                        addr.near @a0, codegen.s_t0_add_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        invoke emit_slots.normalize_t0
                                    end
                                end
                                goto .done
                            end
                        end
                    end
                elseif s_aux == defs.OP_SUB then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind ~= defs.TY_FLOAT then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke classify_simple_rhs
                        if r0 == 1 then
                            op = 4095
                            if r1 <=u op then
                                s_aux2 := r1
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke expr
                                if s_aux2 ~= 0 then
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke emit_slots.is_u32_type
                                    if r0 ~= 0 then
                                        addr.near @a0, codegen.s_t0_32_sub_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                    else
                                        addr.near @a0, codegen.s_t0_sub_imm
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        invoke emit_slots.normalize_t0
                                    end
                                end
                                goto .done
                            end
                        end
                    end
                elseif s_aux == defs.OP_BITAND then
                    goto .chk_bit_imm
                elseif s_aux == defs.OP_BITOR then
                    goto .chk_bit_imm
                elseif s_aux == defs.OP_BITXOR then
                .chk_bit_imm:
                    // Portable bitwise immediate fast path for (2^k - 1) masks in 1..65535 (valid on both x86 & AArch64)
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke classify_simple_rhs
                    if r0 == 1 then
                        if r1 ~= 0 then
                            op = 65535
                            if r1 <=u op then
                                kind := r1
                                kind += 1
                                kind &= r1
                                if kind == 0 then
                                    s_aux2 := r1
                                    a0 = mem32[s_np + defs.AstNode.a]
                                    a1 := s_depth
                                    invoke expr
                                    goto .emit_bit_imm
                                end
                            end
                        end
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke classify_simple_rhs
                    if r0 == 1 then
                        if r1 ~= 0 then
                            op = 65535
                            if r1 <=u op then
                                kind := r1
                                kind += 1
                                kind &= r1
                                if kind == 0 then
                                    s_aux2 := r1
                                    a0 = mem32[s_np + defs.AstNode.b]
                                    a1 := s_depth
                                    invoke expr
                                .emit_bit_imm:
                                    a0 = mem32[s_np + defs.AstNode.type_id]
                                    invoke emit_slots.is_u32_type
                                    if r0 ~= 0 then
                                        if s_aux == defs.OP_BITAND then
                                            addr.near @a0, codegen.s_t0_32_and_imm
                                        elseif s_aux == defs.OP_BITOR then
                                            addr.near @a0, codegen.s_t0_32_or_imm
                                        else
                                            addr.near @a0, codegen.s_t0_32_xor_imm
                                        end
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                    else
                                        if s_aux == defs.OP_BITAND then
                                            addr.near @a0, codegen.s_t0_and_imm
                                        elseif s_aux == defs.OP_BITOR then
                                            addr.near @a0, codegen.s_t0_or_imm
                                        else
                                            addr.near @a0, codegen.s_t0_xor_imm
                                        end
                                        invoke hsys.out_cstr
                                        a0 := s_aux2
                                        invoke hsys.out_u64
                                        invoke hsys.out_nl
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        invoke emit_slots.normalize_t0
                                    end
                                    goto .done
                                end
                            end
                        end
                    end
                end

                // Opt 4 / M3A: Constant-divisor integer `/` and `%` strength reduction
                if s_aux == defs.OP_DIV then
                    goto .chk_const_divmod
                elseif s_aux == defs.OP_MOD then
                .chk_const_divmod:
                    a0 := s_np
                    a1 := s_aux
                    a2 := s_depth
                    invoke emit_const_divmod
                    if r0 ~= 0 then
                        goto .done
                    end
                end

                // #156: Power-of-2 integer `*` strength reduction (`x * pow2` and `pow2 * x`)
                if s_aux == defs.OP_MUL then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.get_pow2_mul_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.a]
                        a1 := s_depth
                        invoke expr
                        if s_aux2 ~= 0 then
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.is_u32_type
                            if r0 ~= 0 then
                                addr.near @a0, codegen.s_t0_32_shl
                                invoke hsys.out_cstr
                                a0 := s_aux2
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            else
                                addr.near @a0, codegen.s_t0_shl
                                invoke hsys.out_cstr
                                a0 := s_aux2
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = mem32[s_np + defs.AstNode.type_id]
                                invoke emit_slots.normalize_t0
                            end
                        else
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                        goto .done
                    end
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.get_pow2_mul_shift
                    if r1 ~= 0 then
                        s_aux2 := r0
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_depth
                        invoke expr
                        if s_aux2 ~= 0 then
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.is_u32_type
                            if r0 ~= 0 then
                                addr.near @a0, codegen.s_t0_32_shl
                                invoke hsys.out_cstr
                                a0 := s_aux2
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            else
                                addr.near @a0, codegen.s_t0_shl
                                invoke hsys.out_cstr
                                a0 := s_aux2
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = mem32[s_np + defs.AstNode.type_id]
                                invoke emit_slots.normalize_t0
                            end
                        else
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                        goto .done
                    end
                end

                // Direct-register RHS fast path for non-float binary ALU (`t0 <op>= r_sR`)
                if s_aux >=u defs.OP_ADD then
                    if s_aux <=u defs.OP_BITXOR then
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.repr_type
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind ~= defs.TY_FLOAT then
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke emit_slots.get_ident_reg
                            if r0 <u codegen.GP_SLOT_LIMIT then
                                s_aux2 := r0
                                a0 = mem32[s_np + defs.AstNode.a]
                                a1 := s_depth
                                invoke expr
                                a0 = mem32[s_np + defs.AstNode.type_id]
                                invoke emit_slots.is_u32_type
                                if r0 ~= 0 then
                                    match s_aux
                                    when defs.OP_ADD then
                                        addr.near @a0, codegen.s_t0_32_add_rs
                                    when defs.OP_SUB then
                                        addr.near @a0, codegen.s_t0_32_sub_rs
                                    when defs.OP_MUL then
                                        addr.near @a0, codegen.s_t0_32_mul_rs
                                    when defs.OP_BITAND then
                                        addr.near @a0, codegen.s_t0_32_and_rs
                                    when defs.OP_BITOR then
                                        addr.near @a0, codegen.s_t0_32_or_rs
                                    else
                                        addr.near @a0, codegen.s_t0_32_xor_rs
                                    end
                                    invoke hsys.out_cstr
                                    a0 := s_aux2
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_zext32_rs_2
                                    invoke hsys.out_cstr
                                else
                                    match s_aux
                                    when defs.OP_ADD then
                                        addr.near @a0, codegen.s_t0_add_rs
                                    when defs.OP_SUB then
                                        addr.near @a0, codegen.s_t0_sub_rs
                                    when defs.OP_MUL then
                                        addr.near @a0, codegen.s_t0_mul_rs
                                    when defs.OP_BITAND then
                                        addr.near @a0, codegen.s_t0_and_rs
                                    when defs.OP_BITOR then
                                        addr.near @a0, codegen.s_t0_or_rs
                                    else
                                        addr.near @a0, codegen.s_t0_xor_rs
                                    end
                                    invoke hsys.out_cstr
                                    a0 := s_aux2
                                    invoke hsys.out_u64
                                    invoke hsys.out_nl
                                    match s_aux
                                    when defs.OP_ADD, defs.OP_SUB, defs.OP_MUL then
                                        a0 = mem32[s_np + defs.AstNode.type_id]
                                        invoke emit_slots.normalize_t0
                                    end
                                end
                                goto .done
                            end
                        end
                    end
                end

                // General binary op: eval LHS -> t0, RHS -> t1 (zero spill for simple RHS)
                // #158: Keep chained f32/f64 arithmetic in XMM/S/D regs; single GP transfer at boundary
                if s_aux >=u defs.OP_ADD then
                    if s_aux <=u defs.OP_DIV then
                        kind = mem32[s_np + defs.AstNode.type_id]
                        if kind == defs.TY_ID_F32 then
                            a0 := s_id
                            a1 := s_depth
                            a2 = 0
                            invoke fp_expr
                            a0 = 0
                            addr.near @a1, codegen.s_at_t0
                            a2 = 1
                            a3 = 0
                            invoke emit_slots.emit_fp_gp_xfer
                            goto .done
                        elseif kind == defs.TY_ID_F64 then
                            a0 := s_id
                            a1 := s_depth
                            a2 = 0
                            invoke fp_expr
                            a0 = 0
                            addr.near @a1, codegen.s_at_t0
                            a2 = 0
                            a3 = 0
                            invoke emit_slots.emit_fp_gp_xfer
                            goto .done
                        end
                    end
                end

                a0 := s_np
                a1 := s_depth
                invoke bin_operands

                if s_aux == defs.OP_ADD then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_FLOAT then
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        if a1 == defs.TY_ID_F32 then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        invoke fp_binop
                    else
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.is_u32_type
                        if r0 ~= 0 then
                            addr.near @a0, codegen.s_t0_32_add_t1
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_add_t1
                            invoke hsys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                    end
                elseif s_aux == defs.OP_SUB then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_FLOAT then
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        if a1 == defs.TY_ID_F32 then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        invoke fp_binop
                    else
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.is_u32_type
                        if r0 ~= 0 then
                            addr.near @a0, codegen.s_t0_32_sub_t1
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_sub_t1
                            invoke hsys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                    end
                elseif s_aux == defs.OP_MUL then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_FLOAT then
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        if a1 == defs.TY_ID_F32 then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        invoke fp_binop
                    else
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.is_u32_type
                        if r0 ~= 0 then
                            addr.near @a0, codegen.s_t0_32_mul_t1
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_mul_t1
                            invoke hsys.out_cstr
                            a0 = mem32[s_np + defs.AstNode.type_id]
                            invoke emit_slots.normalize_t0
                        end
                    end
                elseif s_aux == defs.OP_DIV then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_FLOAT then
                        a0 := s_aux
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        if a1 == defs.TY_ID_F32 then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        invoke fp_binop
                    else
                        a0 = defs.OP_DIV
                        a1 = mem32[s_np + defs.AstNode.type_id]
                        invoke int_divmod
                    end
                elseif s_aux == defs.OP_MOD then
                    a0 = defs.OP_MOD
                    a1 = mem32[s_np + defs.AstNode.type_id]
                    invoke int_divmod
                elseif s_aux == defs.OP_BITAND then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_and_t1
                    else
                        addr.near @a0, codegen.s_t0_and_t1
                    end
                    invoke hsys.out_cstr
                elseif s_aux == defs.OP_BITOR then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_or_t1
                    else
                        addr.near @a0, codegen.s_t0_or_t1
                    end
                    invoke hsys.out_cstr
                elseif s_aux == defs.OP_BITXOR then
                    a0 = mem32[s_np + defs.AstNode.type_id]
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_xor_t1
                    else
                        addr.near @a0, codegen.s_t0_xor_t1
                    end
                    invoke hsys.out_cstr
                else
                    // Comparisons: check if LHS is float, signed int, or unsigned
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    s_aux2 = mem32[r0 + defs.AstNode.type_id]
                    a0 := s_aux2
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_FLOAT then
                        a0 := s_aux
                        if s_aux2 == defs.TY_ID_F32 then
                            a1 = 1
                        else
                            a1 = 0
                        end
                        invoke fp_binop
                    elseif s_aux == defs.OP_EQ then
                        addr.near @a0, codegen.s_cmp_eq
                        invoke hsys.out_cstr
                    elseif s_aux == defs.OP_NEQ then
                        addr.near @a0, codegen.s_cmp_neq
                        invoke hsys.out_cstr
                    elseif kind == defs.TY_INT then
                        if s_aux == defs.OP_LT then
                            addr.near @a0, codegen.s_cmp_lts
                        elseif s_aux == defs.OP_LE then
                            addr.near @a0, codegen.s_cmp_les
                        elseif s_aux == defs.OP_GT then
                            addr.near @a0, codegen.s_cmp_gts
                        else
                            addr.near @a0, codegen.s_cmp_ges
                        end
                        invoke hsys.out_cstr
                    else
                        if s_aux == defs.OP_LT then
                            addr.near @a0, codegen.s_cmp_ltu
                        elseif s_aux == defs.OP_LE then
                            addr.near @a0, codegen.s_cmp_leu
                        elseif s_aux == defs.OP_GT then
                            addr.near @a0, codegen.s_cmp_gtu
                        else
                            addr.near @a0, codegen.s_cmp_geu
                        end
                        invoke hsys.out_cstr
                    end
                end
                goto .done
            end

            if kind == defs.NK_CALL then
                kind = mem32[s_np + defs.AstNode.op]
                if kind == 0 then
                    op = mem64[s_np + defs.AstNode.val]
                    if op == defs.INTR_SELECT then
                        a0 := s_np
                        a1 := s_depth
                        invoke emit_select
                        goto .done
                    end
                end
                if kind == defs.INTR_VEC_DOT then
                    s_aux = mem32[s_np + defs.AstNode.b]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke emit_slots.repr_type
                    kind = mem32[r0 + defs.TypeDesc.elem]
                    mem64[stack + frame.b_kind] = kind
                    kind = mem32[r0 + defs.TypeDesc.count]
                    mem64[stack + frame.idx_r] = kind

                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.next]
                    invoke emit_vec.is_simple_vec_rhs
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 = mem64[state + defs.State.cur_vdepth]
                        invoke emit_vec.vec_expr
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.next]
                        a1 = mem64[stack + frame.idx_r]
                        invoke emit_vec.emit_simple_vec_rhs_v1
                        a0 = mem64[stack + frame.b_kind]
                        a1 = mem64[stack + frame.idx_r]
                        invoke emit_vec.emit_vec_dot
                        goto .done
                    end

                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[state + defs.State.cur_vdepth]
                    invoke emit_vec.vec_expr
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 = mem64[state + defs.State.cur_vdepth]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.idx_r]
                    invoke emit_vec.emit_vec_store_ptr

                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    a1 := s_depth
                    a2 = mem64[state + defs.State.cur_vdepth]
                    a2 += 1
                    invoke emit_vec.vec_expr
                    addr.near @a0, codegen.s_vec_mov_10
                    invoke hsys.out_cstr

                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 = mem64[state + defs.State.cur_vdepth]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.idx_r]
                    invoke emit_vec.emit_vec_load_ptr

                    a0 = mem64[stack + frame.b_kind]
                    a1 = mem64[stack + frame.idx_r]
                    invoke emit_vec.emit_vec_dot
                    goto .done
                end
                if kind ~= 0 then
                    a0 := s_id
                    a1 := s_depth
                    invoke emit_intrinsic
                    goto .done
                end
                // Milestone 6B: 2-deep multi-statement, void, nested-leaf & cross-module inliner
                a0 := s_id
                invoke emit_inline.can_inline_leaf
                if r0 ~= 0 then
                    mem64[stack + frame.b_kind] = r0 // mode (INL_EXPR or INL_STMTS)
                    mem64[stack + frame.idx_r] = r1  // fn_id
                    a0 := s_id
                    a1 := r1
                    a2 := s_depth
                    invoke emit_inline.bind_inline_args
                    s_aux := r0 // next_d
                    kind = mem64[stack + frame.b_kind]
                    if kind == defs.INL_EXPR then
                        a0 = mem64[stack + frame.idx_r]
                        invoke emit_inline.inl_single_ret_expr
                        a0 := r0
                        a1 := s_aux
                        invoke expr
                    else
                        invoke emit_slots.alloc_lbl
                        mem64[stack + frame.b_kind] = r0 // ret_lbl
                        invoke emit_inline.cur_inl_frame
                        op = mem64[stack + frame.b_kind]
                        mem64[r0 + defs.InlFrame.ret_lbl] = op
                        a0 = mem64[stack + frame.idx_r]
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.c]
                        a1 := s_aux
                        a2 = 1 // is_tail = 1
                        invoke emit_stmt.stmt
                        addr.near @a0, codegen.s_lbl_def
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.b_kind]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_nl
                        invoke hsys.out_cstr
                    end
                    op = mem64[state + defs.State.inl_depth]
                    op -= 1
                    mem64[state + defs.State.inl_depth] = op
                    goto .done
                end
                a0 := s_id
                a1 := s_depth
                a2 = mem64[state + defs.State.cur_vdepth]
                invoke call_raw
                kind = mem32[s_np + defs.AstNode.type_id]
                if kind ~= defs.TY_ID_VOID then
                    a0 := kind
                    invoke emit_slots.is_u32_type
                    if r0 ~= 0 then
                        addr.near @a0, codegen.s_t0_32_mov_r0
                        invoke hsys.out_cstr
                    else
                        addr.near @a0, codegen.s_t0_mov_r0
                        invoke hsys.out_cstr
                        a0 = mem32[s_np + defs.AstNode.type_id]
                        invoke emit_slots.normalize_t0
                    end
                end
            end
        .done:
        end
        ret
    end

_select_cmp: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcmp @t1, 0", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tcmp @t1, 0", 10, "\t\t\tend", 10, 0
_select_move: byte "\t\t\tif_arch aarch64", 10, "\t\t\t\tcsel @t0, @t1, @t0, ne", 10, "\t\t\telseif_arch x86_64", 10, "\t\t\t\tcmovne @t0, @t1", 10, "\t\t\tend", 10, 0

contract emit_select
    inputs abi.arg0, abi.arg1, state
    clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_select:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let item @ abi.s0, depth @ abi.s1, arg @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            depth = a1
            item = a0
            arg = mem32[item + defs.AstNode.b]
            a0 = arg
            a1 = depth
            invoke expr
            a0 = depth
            invoke emit_slots.emit_spill_e_t0
            a0 = arg
            invoke parser.node_ptr
            arg = mem32[r0 + defs.AstNode.next]
            a0 = arg
            a1 = depth
            a1 += 1
            invoke expr
            a0 = depth
            a0 += 1
            invoke emit_slots.emit_spill_e_t0
            a0 = arg
            invoke parser.node_ptr
            a0 = mem32[r0 + defs.AstNode.next]
            a1 = depth
            a1 += 2
            invoke expr
            a0 = depth
            invoke emit_slots.emit_reload_t1_e
            addr.near @a0, _select_cmp
            invoke hsys.out_cstr
            a0 = depth
            a0 += 1
            invoke emit_slots.emit_reload_t1_e
            addr.near @a0, _select_move
            invoke hsys.out_cstr
        end
        ret
    end

// ---- Built-in Systems Intrinsics Emitter ----
// emit_intrinsic(call_id: arg0, depth: arg1, state)
contract emit_intrinsic
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_intrinsic:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_depth @ abi.s1, s_intr @ abi.s2, s_lbl1 @ abi.s3, s_lbl2 @ abi.s4
        let tmp @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arg0: u64, arg1: u64, arg2: u64, lbl3: u64), align 16
            s_depth := a1
            invoke parser.node_ptr
            s_np := r0
            s_intr = mem32[s_np + defs.AstNode.op]

            // 0-arg barriers
            if s_intr == defs.INTR_FENCE_R then
                addr.near @a0, codegen.s_bar_r
                invoke hsys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_W then
                addr.near @a0, codegen.s_bar_w
                invoke hsys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_RW then
                addr.near @a0, codegen.s_bar_rw
                invoke hsys.out_cstr
                goto .done
            elseif s_intr == defs.INTR_FENCE_IO then
                addr.near @a0, codegen.s_bar_io
                invoke hsys.out_cstr
                goto .done
            end

            // Extract arg0, arg1, arg2
            tmp = mem32[s_np + defs.AstNode.b]
            mem64[stack + frame.arg0] = tmp
            if tmp ~= 0 then
                a0 := tmp
                invoke parser.node_ptr
                tmp = mem32[r0 + defs.AstNode.next]
            end
            mem64[stack + frame.arg1] = tmp
            if tmp ~= 0 then
                a0 := tmp
                invoke parser.node_ptr
                tmp = mem32[r0 + defs.AstNode.next]
            end
            mem64[stack + frame.arg2] = tmp

            // 3-arg: atomic_cas_u32 / atomic_cas_u64
            if s_intr == defs.INTR_ATOMIC_CAS_U32 then
                goto .do_cas
            elseif s_intr == defs.INTR_ATOMIC_CAS_U64 then
            .do_cas:
                // arg0 (ptr) -> e<depth>
                a0 = mem64[stack + frame.arg0]
                a1 := s_depth
                invoke expr
                a0 := s_depth
                invoke emit_slots.emit_spill_e_t0
                // arg1 (expected) -> e<depth+1>
                a0 = mem64[stack + frame.arg1]
                a1 := s_depth
                a1 += 1
                invoke expr
                a0 := s_depth
                a0 += 1
                invoke emit_slots.emit_spill_e_t0
                // arg2 (desired) -> t0
                a0 = mem64[stack + frame.arg2]
                a1 := s_depth
                a1 += 2
                invoke expr
                // Reload ptr -> a0, expected -> t1
				a0 := s_depth
				addr.near @a1, codegen.s_a0_mov_rs
				addr.near @a2, codegen.s_reload_a0_e
				invoke emit_slots.emit_e_transfer
                a0 := s_depth
                a0 += 1
                invoke emit_slots.emit_reload_t1_e

                invoke emit_slots.alloc_lbl
                s_lbl1 := r0
                invoke emit_slots.alloc_lbl
                s_lbl2 := r0
                invoke emit_slots.alloc_lbl
                mem64[stack + frame.lbl3] = r0
                if s_intr == defs.INTR_ATOMIC_CAS_U32 then
                    addr.near @a0, codegen.s_cas32_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_2
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_3
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_4
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_5
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_6
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas32_7
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_cas64_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_2
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_3
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_4
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_5
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_6
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.lbl3]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_cas64_7
                    invoke hsys.out_cstr
                end
                goto .done
            end

            // 2-arg const-count rotates: rol32, rol64, ror32, ror64 (arg1 is compile-time const in s_np.val)
            if s_intr >=u defs.INTR_ROL32 then
                if s_intr <=u defs.INTR_ROR64 then
                    a0 = mem64[stack + frame.arg0]
                    a1 := s_depth
                    invoke expr
                    s_lbl1 = mem64[s_np + defs.AstNode.val]
                    if s_lbl1 == 0 then
                        if s_intr == defs.INTR_ROL64 then
                            goto .done
                        elseif s_intr == defs.INTR_ROR64 then
                            goto .done
                        end
                    end
                    match s_intr
                    when defs.INTR_ROL32 then
                        addr.near @a0, codegen.s_rol32_pfx
                    when defs.INTR_ROL64 then
                        addr.near @a0, codegen.s_rol64_pfx
                    when defs.INTR_ROR32 then
                        addr.near @a0, codegen.s_ror32_pfx
                    else
                        addr.near @a0, codegen.s_ror64_pfx
                    end
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_rparen_nl
                    invoke hsys.out_cstr
                    goto .done
                end
            end

            // 2-arg: mmio_write*, atomic_store_rel_*, atomic_fetch_add_*, mul_wide_*, divmod_*
            tmp = mem64[stack + frame.arg1]
            if tmp ~= 0 then
                // Zero-spill fast path when arg1 is a simple immediate or local/param
                a0 := tmp
                invoke classify_simple_rhs
                if r0 ~= 0 then
                    s_lbl1 := r0
                    s_lbl2 := r1
                    a0 = mem64[stack + frame.arg0]
                    a1 := s_depth
                    invoke expr
                    addr.near @a0, codegen.s_t1_mov_t0
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    a1 := s_lbl2
                    invoke emit_slots.load_rhs_t0
                else
                    // arg0 -> e<depth>, arg1 -> t0, reload arg0 -> t1
                    a0 = mem64[stack + frame.arg0]
                    a1 := s_depth
                    invoke expr
                    a0 := s_depth
                    invoke emit_slots.emit_spill_e_t0
                    a0 = mem64[stack + frame.arg1]
                    a1 := s_depth
                    a1 += 1
                    invoke expr
                    a0 := s_depth
                    invoke emit_slots.emit_reload_t1_e
                end

                match s_intr
                when defs.INTR_MMIO_WRITE8 then
                    addr.near @a0, codegen.s_mmio_w8
                    invoke hsys.out_cstr
                when defs.INTR_MMIO_WRITE16 then
                    addr.near @a0, codegen.s_mmio_w16
                    invoke hsys.out_cstr
                when defs.INTR_MMIO_WRITE32 then
                    addr.near @a0, codegen.s_mmio_w32
                    invoke hsys.out_cstr
                when defs.INTR_MMIO_WRITE64 then
                    addr.near @a0, codegen.s_mmio_w64
                    invoke hsys.out_cstr
                when defs.INTR_ATOMIC_STORE_REL_U32 then
                    addr.near @a0, codegen.s_ast_u32
                    invoke hsys.out_cstr
                when defs.INTR_ATOMIC_STORE_REL_U64 then
                    addr.near @a0, codegen.s_ast_u64
                    invoke hsys.out_cstr
                when defs.INTR_ATOMIC_FETCH_ADD_U32 then
                    invoke emit_slots.alloc_lbl
                    s_lbl1 := r0
                    addr.near @a0, codegen.s_afa32_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_afa32_2
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_afa32_3
                    invoke hsys.out_cstr
                when defs.INTR_ATOMIC_FETCH_ADD_U64 then
                    invoke emit_slots.alloc_lbl
                    s_lbl1 := r0
                    addr.near @a0, codegen.s_afa64_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_afa64_2
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_afa64_3
                    invoke hsys.out_cstr
                when defs.INTR_MUL_WIDE_U64 then
                    addr.near @a0, codegen.s_mul_wu64
                    invoke hsys.out_cstr
                when defs.INTR_MUL_WIDE_I64 then
                    addr.near @a0, codegen.s_mul_wi64
                    invoke hsys.out_cstr
                when defs.INTR_DIVMOD_U64 then
                    addr.near @a0, codegen.s_dm_u64
                    invoke hsys.out_cstr
                when defs.INTR_DIVMOD_I64 then
                    invoke emit_slots.alloc_lbl
                    s_lbl1 := r0
                    invoke emit_slots.alloc_lbl
                    s_lbl2 := r0
                    addr.near @a0, codegen.s_dm_i64_1
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_dm_i64_2
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_dm_i64_3
                    invoke hsys.out_cstr
                    a0 := s_lbl1
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_dm_i64_4
                    invoke hsys.out_cstr
                    a0 := s_lbl2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_dm_i64_5
                    invoke hsys.out_cstr
                end
                goto .done
            end

            // Byte-vector mask extraction evaluates the aggregate into SIMD regs.
            if s_intr == defs.INTR_MOVEMASK then
                a0 = mem64[stack + frame.arg0]
                a1 := s_depth
                a2 = mem64[state + defs.State.cur_vdepth]
                invoke emit_vec.vec_expr
                a0 = mem64[stack + frame.arg0]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke emit_slots.repr_type
                a0 = mem32[r0 + defs.TypeDesc.count]
                if a0 == 16 then
                    addr.near @a0, codegen.s_vec_mask16
                else
                    addr.near @a0, codegen.s_vec_mask32
                end
                invoke hsys.out_cstr
                goto .done
            end

            // 1-arg: bswap*, clz*, ctz*, popcnt*, mmio_read*, atomic_load_acq_*
            a0 = mem64[stack + frame.arg0]
            a1 := s_depth
            invoke expr
            match s_intr
            when defs.INTR_BSWAP16 then
                addr.near @a0, codegen.s_bswap16
            when defs.INTR_BSWAP32 then
                addr.near @a0, codegen.s_bswap32
            when defs.INTR_BSWAP64 then
                addr.near @a0, codegen.s_bswap64
            when defs.INTR_CLZ32 then
                addr.near @a0, codegen.s_clz32
            when defs.INTR_CLZ64 then
                addr.near @a0, codegen.s_clz64
            when defs.INTR_CTZ32 then
                addr.near @a0, codegen.s_ctz32
            when defs.INTR_CTZ64 then
                addr.near @a0, codegen.s_ctz64
            when defs.INTR_CLEAR_LOWEST_BIT32, defs.INTR_CLEAR_LOWEST_BIT64 then
                addr.near @a0, codegen.s_clear_lowest
            when defs.INTR_POPCNT32 then
                addr.near @a0, codegen.s_popcnt32
            when defs.INTR_POPCNT64 then
                addr.near @a0, codegen.s_popcnt64
            when defs.INTR_MMIO_READ8 then
                addr.near @a0, codegen.s_mmio_r8
            when defs.INTR_MMIO_READ16 then
                addr.near @a0, codegen.s_mmio_r16
            when defs.INTR_MMIO_READ32 then
                addr.near @a0, codegen.s_mmio_r32
            when defs.INTR_MMIO_READ64 then
                addr.near @a0, codegen.s_mmio_r64
            when defs.INTR_ATOMIC_LOAD_ACQ_U32 then
                addr.near @a0, codegen.s_ald_u32
            when defs.INTR_ATOMIC_LOAD_ACQ_U64 then
                addr.near @a0, codegen.s_ald_u64
            else
                goto .done
            end
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// ---- asm portable Emitter Helpers ----

// emit_asm_role_reg(role: arg0, state) -> writes "a0".."a5"|"r0"|"r1"|"t0"|"t1"
contract emit_asm_role_reg
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_asm_role_reg:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            match a0
            when defs.ASM_ROLE_ARG0 then
                addr.near @a0, codegen.s_reg_a0
            when defs.ASM_ROLE_ARG1 then
                addr.near @a0, codegen.s_reg_a1
            when defs.ASM_ROLE_ARG2 then
                addr.near @a0, codegen.s_reg_a2
            when defs.ASM_ROLE_ARG3 then
                addr.near @a0, codegen.s_reg_a3
            when defs.ASM_ROLE_ARG4 then
                addr.near @a0, codegen.s_reg_a4
            when defs.ASM_ROLE_ARG5 then
                addr.near @a0, codegen.s_reg_a5
            when defs.ASM_ROLE_RET0 then
                addr.near @a0, codegen.s_reg_r0
            when defs.ASM_ROLE_RET1 then
                addr.near @a0, codegen.s_reg_r1
            when defs.ASM_ROLE_T0 then
                addr.near @a0, codegen.s_reg_t0
            else
                addr.near @a0, codegen.s_reg_t1
            end
            invoke hsys.out_cstr
        end
        ret
    end

// emit_asm_role_abi(role: arg0, state) -> writes "abi.arg0".."abi.t1"
contract emit_asm_role_abi
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_asm_role_abi:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            match a0
            when defs.ASM_ROLE_ARG0 then
                addr.near @a0, codegen.s_role_a0
            when defs.ASM_ROLE_ARG1 then
                addr.near @a0, codegen.s_role_a1
            when defs.ASM_ROLE_ARG2 then
                addr.near @a0, codegen.s_role_a2
            when defs.ASM_ROLE_ARG3 then
                addr.near @a0, codegen.s_role_a3
            when defs.ASM_ROLE_ARG4 then
                addr.near @a0, codegen.s_role_a4
            when defs.ASM_ROLE_ARG5 then
                addr.near @a0, codegen.s_role_a5
            when defs.ASM_ROLE_RET0 then
                addr.near @a0, codegen.s_role_r0
            when defs.ASM_ROLE_RET1 then
                addr.near @a0, codegen.s_role_r1
            when defs.ASM_ROLE_T0 then
                addr.near @a0, codegen.s_role_t0
            else
                addr.near @a0, codegen.s_role_t1
            end
            invoke hsys.out_cstr
        end
        ret
    end

contract target_guard
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
target_guard:
	do
		let a0 @ abi.arg0, which @ abi.t0, c @ abi.t1
		which := a0
		addr.near @a0, codegen.s_target_guards
		while which >u 1 do
			c = mem8[a0]
			a0 += 1
			if c == 0 then
				which -= 1
			end
		end
		tail_invoke hsys.out_cstr
	end

// emit_asm_portable(node_ptr: arg0, depth: arg1, state)
contract emit_asm_portable
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_asm_portable:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_depth @ abi.s1, s_cur @ abi.s2, s_idx @ abi.s3, s_cnt @ abi.s4
        let tmp @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bnp: u64, slot: u64, tid: u64), align 16
            s_np := a0
            s_depth := a1

            // Count inputs
            s_cnt = 0
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                s_cnt += 1
                a0 := s_cur
                invoke parser.node_ptr
                s_cur = mem32[r0 + defs.AstNode.next]
            end

            // Evaluate inputs
            if s_cnt == 1 then
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.bnp] = r0
                a0 = mem32[r0 + defs.AstNode.a]
                a1 := s_depth
                invoke expr
                addr.near @a0, codegen.s_ind12
                invoke hsys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_reg
                addr.near @a0, codegen.s_mov_t0_nl
                invoke hsys.out_cstr
            elseif s_cnt >u 1 then
                s_idx = 0
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    mem64[stack + frame.bnp] = r0
                    s_cur = mem32[r0 + defs.AstNode.next]
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_depth
                    a1 += s_idx
                    invoke expr
                    a0 := s_depth
                    a0 += s_idx
                    invoke emit_slots.emit_spill_e_t0
                    s_idx += 1
                end
                s_idx = 0
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    mem64[stack + frame.bnp] = r0
                    s_cur = mem32[r0 + defs.AstNode.next]
                    addr.near @a0, codegen.s_ind12
                    invoke hsys.out_cstr
                    tmp = mem64[stack + frame.bnp]
                    a0 = mem64[tmp + defs.AstNode.val]
                    invoke emit_asm_role_reg
                    addr.near @a0, codegen.s_ld_arg_mid
                    invoke hsys.out_cstr
                    a0 := s_depth
                    a0 += s_idx
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                    s_idx += 1
                end
            end

			addr.near @a0, codegen.s_asm_do
			invoke hsys.out_cstr
            s_cur = mem32[s_np + defs.AstNode.a]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                mem64[stack + frame.bnp] = r0
                s_cur = mem32[r0 + defs.AstNode.next]
				addr.near @a0, codegen.s_asm_let
                invoke hsys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.ptr]
                a1 = mem64[tmp + defs.AstNode.len]
                invoke hsys.out_bytes
                addr.near @a0, codegen.s_sp_at_sp
                invoke hsys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_abi
                invoke hsys.out_nl
            end
            s_cur = mem32[s_np + defs.AstNode.b]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                mem64[stack + frame.bnp] = r0
                s_cur = mem32[r0 + defs.AstNode.next]
				addr.near @a0, codegen.s_asm_let
                invoke hsys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.ptr]
                a1 = mem64[tmp + defs.AstNode.len]
                invoke hsys.out_bytes
                addr.near @a0, codegen.s_sp_at_sp
                invoke hsys.out_cstr
                tmp = mem64[stack + frame.bnp]
                a0 = mem64[tmp + defs.AstNode.val]
                invoke emit_asm_role_abi
                invoke hsys.out_nl
            end

			// Guard only the raw bytes. Bindings and register transfers remain portable.
			tmp = mem32[s_np + defs.AstNode.kind]
			if tmp == defs.NK_ASM_TARGET then
				a0 = mem32[s_np + defs.AstNode.op]
				invoke target_guard
			end
            // Emit raw payload
            a0 = mem64[s_np + defs.AstNode.ptr]
            a1 = mem64[s_np + defs.AstNode.len]
            if a1 ~= 0 then
                invoke hsys.out_bytes
                invoke hsys.out_nl
            end

			tmp = mem32[s_np + defs.AstNode.kind]
			if tmp == defs.NK_ASM_TARGET then
				// Portable native arms require an explicit no-op on other profiles.
				addr.near @a0, codegen.s_else_nl
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_end_nl
				invoke hsys.out_cstr
			end
			addr.near @a0, codegen.s_end_nl
			invoke hsys.out_cstr
            // Store outputs back into their Hydro local/param slots.
            // Pass 0 stores any @ abi.t0 output first so `t0 := <role>` for other
            // outputs cannot clobber t0 before it is saved.
            s_idx = 0
            while s_idx <u 2 do
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    mem64[stack + frame.bnp] = r0
                    s_cur = mem32[r0 + defs.AstNode.next]
                    tmp = mem64[r0 + defs.AstNode.val]
                    if s_idx == 0 then
                        if tmp ~= defs.ASM_ROLE_T0 then
                            continue
                        end
                    else
                        if tmp == defs.ASM_ROLE_T0 then
                            continue
                        end
                    end
                    // t0 := <role>
                    addr.near @a0, codegen.s_t0_mov_pfx
                    invoke hsys.out_cstr
                    tmp = mem64[stack + frame.bnp]
                    a0 = mem64[tmp + defs.AstNode.val]
                    invoke emit_asm_role_reg
                    invoke hsys.out_nl
                    // normalize & store to target local/param slot
                    tmp = mem64[stack + frame.bnp]
                    a0 = mem32[tmp + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        tmp = mem32[r0 + defs.AstNode.type_id]
                        mem64[stack + frame.tid] = tmp
                        a0 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sema.sym_ptr
                            tmp = mem32[r0 + defs.Sym.slot]
                            mem64[stack + frame.slot] = tmp
                            a0 = mem64[stack + frame.tid]
                            invoke emit_slots.normalize_t0
                            a0 = mem64[stack + frame.slot]
                            invoke emit_slots.store_slot_t0
						else
							a0 = mem32[s_np + defs.AstNode.line]
							addr.near @a1, codegen.s_unresolved_asm_output
							invoke hsys.diag_err
                        end
                    end
                end
                s_idx += 1
            end
        end
        ret
    end

