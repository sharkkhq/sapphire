// tools/hydro/emit_vec.asm — Fixed SIMD vector (f32x2..4, i32x2..4, u32x2..4) codegen helpers
// ---- Issue #164: Fixed SIMD Vector Codegen Helpers (volatile xmm0..xmm3 / v0..v3 only) ----

// Transfer widths use 32-bit words except for the byte-vector paths.
contract storage_lanes
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_net 0
end
align 4
storage_lanes:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
		kind = mem32[a0 + defs.TypeDesc.elem]
		if kind == defs.TY_ID_U8 then
			r0 = mem32[a0 + defs.TypeDesc.count]
		else
			r0 = mem32[a0 + defs.TypeDesc.size]
			r0 >>= 2
		end
		ret
	end

// emit_vec_load_ptr(vreg: arg0 [0..1], base_is_t1: arg1 [0=t0, 1=t1], lanes: arg2 [2..4])
contract emit_vec_load_ptr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_load_ptr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_v @ abi.s0, s_t1 @ abi.s1, s_n @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_v := a0
            s_t1 := a1
            s_n := a2
            if s_n == 32 then
                if s_v == 0 then
                    addr.near @a0, codegen.s_vec_ld32_0
                else
                    addr.near @a0, codegen.s_vec_ld32_1
                end
                invoke hsys.out_cstr
            elseif s_n == 16 then
                addr.near @a0, codegen.s_vec_ld16_a64
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld16_x86_t0
                else
                    addr.near @a0, codegen.s_vec_ld16_x86_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld8_x86_t0
                else
                    addr.near @a0, codegen.s_vec_ld8_x86_t1
                end
                invoke hsys.out_cstr
            elseif s_n == 2 then
                addr.near @a0, codegen.s_vec_ld8_t0
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld8_a64_t0
                else
                    addr.near @a0, codegen.s_vec_ld8_a64_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld8_x86_t0
                else
                    addr.near @a0, codegen.s_vec_ld8_x86_t1
                end
                invoke hsys.out_cstr
            elseif s_n == 3 then
                if s_t1 == 0 then
                    if s_v == 0 then
                        addr.near @a0, codegen.s_vec_ld12_t0_0
                    else
                        addr.near @a0, codegen.s_vec_ld12_t0_1
                    end
                else
                    if s_v == 0 then
                        addr.near @a0, codegen.s_vec_ld12_t1_0
                    else
                        addr.near @a0, codegen.s_vec_ld12_t1_1
                    end
                end
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_vec_ld16_a64
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld16_x86_t0
                else
                    addr.near @a0, codegen.s_vec_ld16_x86_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_ld8_x86_t0
                else
                    addr.near @a0, codegen.s_vec_ld8_x86_t1
                end
                invoke hsys.out_cstr
            end
        end
        ret
    end

// emit_vec_store_ptr(vreg: arg0 [0..1], base_is_t1: arg1 [0=t0, 1=t1], lanes: arg2 [2..4])
contract emit_vec_store_ptr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_store_ptr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_v @ abi.s0, s_t1 @ abi.s1, s_n @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_v := a0
            s_t1 := a1
            s_n := a2
            if s_n == 32 then
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_st32_t0
                else
                    addr.near @a0, codegen.s_vec_st32_t1
                end
                invoke hsys.out_cstr
            elseif s_n == 16 then
                addr.near @a0, codegen.s_vec_st16_a64
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_st16_x86_t0
                else
                    addr.near @a0, codegen.s_vec_st16_x86_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
            elseif s_n == 2 then
                addr.near @a0, codegen.s_vec_st8_a64
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_st8_x86_t0
                else
                    addr.near @a0, codegen.s_vec_st8_x86_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
            elseif s_n == 3 then
                if s_t1 == 0 then
                    if s_v == 0 then
                        addr.near @a0, codegen.s_vec_st12_t0_0
                    else
                        addr.near @a0, codegen.s_vec_st12_t0_1
                    end
                else
                    if s_v == 0 then
                        addr.near @a0, codegen.s_vec_st12_t1_0
                    else
                        addr.near @a0, codegen.s_vec_st12_t1_1
                    end
                end
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_vec_st16_a64
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                if s_t1 == 0 then
                    addr.near @a0, codegen.s_vec_st16_x86_t0
                else
                    addr.near @a0, codegen.s_vec_st16_x86_t1
                end
                invoke hsys.out_cstr
                a0 := s_v
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
            end
        end
        ret
    end

// emit_vec_splat_t0(vreg: arg0 [0..1])
contract emit_vec_splat_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_splat_t0:
    do
        let a0 @ abi.arg0
        frame save abi.lr, align 16
            if a0 == 0 then
                addr.near @a0, codegen.s_vec_splat_0
            else
                addr.near @a0, codegen.s_vec_splat_1
            end
            invoke hsys.out_cstr
        end
        ret
    end

// emit_vec_extract_t0(lane: arg0 [0..3]) — extracts lane from v0/xmm0 into t0:32
contract emit_vec_extract_t0
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_extract_t0:
    do
        let a0 @ abi.arg0
        let s_ln @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ln := a0
            if s_ln == 0 then
                addr.near @a0, codegen.s_vec_ext0_t0
                invoke hsys.out_cstr
            else
                addr.near @a0, codegen.s_vec_extk_a64
                invoke hsys.out_cstr
                a0 := s_ln
                invoke hsys.out_u64
                addr.near @a0, codegen.s_vec_extk_x86
                invoke hsys.out_cstr
                a0 := s_ln
                invoke hsys.out_u64
                addr.near @a0, codegen.s_vec_extk_end
                invoke hsys.out_cstr
            end
        end
        ret
    end

// emit_vec_alu(op: arg0 [OP_ADD/SUB/MUL/DIV], elem_tid: arg1, lanes: arg2, vdepth: arg3) — v0 = op(v0, v1)
contract emit_vec_alu
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_alu:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let s_op @ abi.s0, s_el @ abi.s1, s_n @ abi.s2, s_vd @ abi.s3, s_i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_op := a0
            s_el := a1
            s_n := a2
            s_vd := a3
            match s_op
                when defs.OP_BITAND then
                    addr.near @a0, codegen.s_byte_and16
                    goto .packed
                when defs.OP_BITOR then
                    addr.near @a0, codegen.s_byte_or16
                    goto .packed
                when defs.OP_BITXOR then
                    addr.near @a0, codegen.s_byte_xor16
                    goto .packed
                when defs.OP_EQ then
                    match s_el
                        when defs.TY_ID_I16, defs.TY_ID_U16 then
                            addr.near @a0, codegen.s_vec_h_cmeq
                        when defs.TY_ID_I64 then
                            addr.near @a0, codegen.s_vec_q_cmeq
                        else
                            addr.near @a0, codegen.s_vec_w_cmeq
                    end
                    goto .packed
            end
            match s_el
                when defs.TY_ID_I16, defs.TY_ID_U16 then
                    match s_op
                        when defs.OP_ADD then
                            addr.near @a0, codegen.s_vec_h_add
                        when defs.OP_SUB then
                            addr.near @a0, codegen.s_vec_h_sub
                        when defs.OP_MUL then
                            addr.near @a0, codegen.s_vec_h_mul
                    end
                    goto .packed
                when defs.TY_ID_I64 then
                    match s_op
                        when defs.OP_ADD then
                            addr.near @a0, codegen.s_vec_q_add
                        when defs.OP_SUB then
                            addr.near @a0, codegen.s_vec_q_sub
                    end
                    goto .packed
                when defs.TY_ID_F64 then
                    match s_op
                        when defs.OP_ADD then
                            addr.near @a0, codegen.s_vec_d_fadd
                        when defs.OP_SUB then
                            addr.near @a0, codegen.s_vec_d_fsub
                        when defs.OP_MUL then
                            addr.near @a0, codegen.s_vec_d_fmul
                        when defs.OP_DIV then
                            addr.near @a0, codegen.s_vec_d_fdiv
                    end
                    goto .packed
            end
            if s_el == defs.TY_ID_F32 then
                match s_op
                when defs.OP_ADD then
                    addr.near @a0, codegen.s_vec_fadd
                when defs.OP_SUB then
                    addr.near @a0, codegen.s_vec_fsub
                when defs.OP_MUL then
                    addr.near @a0, codegen.s_vec_fmul
                else
                    addr.near @a0, codegen.s_vec_fdiv
                end
                .packed:
                invoke hsys.out_cstr
                goto .done
            end
            if s_op == defs.OP_ADD then
                addr.near @a0, codegen.s_vec_iadd
                invoke hsys.out_cstr
                goto .done
            elseif s_op == defs.OP_SUB then
                addr.near @a0, codegen.s_vec_isub
                invoke hsys.out_cstr
                goto .done
            elseif s_op == defs.OP_MUL then
                addr.near @a0, codegen.s_vec_imul
                invoke hsys.out_cstr
                goto .done
            end
            // Integer OP_DIV: non-trapping lane-wise via int_divmod (frame.v<vd> = lhs/out, frame.v<vd+1> = rhs)
            addr.near @a0, codegen.s_addr_t1_v
            invoke hsys.out_cstr
            a0 := s_vd
            invoke hsys.out_u64
            invoke hsys.out_nl
            a0 = 0
            a1 = 1
            a2 := s_n
            invoke emit_vec_store_ptr

            addr.near @a0, codegen.s_addr_t1_v
            invoke hsys.out_cstr
            a0 := s_vd
            a0 += 1
            invoke hsys.out_u64
            invoke hsys.out_nl
            a0 = 1
            a1 = 1
            a2 := s_n
            invoke emit_vec_store_ptr

            s_i = 0
            while s_i <u s_n do
                // t0 = lhs[i]
                addr.near @a0, codegen.s_addr_t1_v
                invoke hsys.out_cstr
                a0 := s_vd
                invoke hsys.out_u64
                invoke hsys.out_nl
                if s_i == 0 then
                    addr.near @a0, codegen.s_t0_ld32_t1
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_t0_ld32_t1_p
                    invoke hsys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                end
                if s_el == defs.TY_ID_I32 then
                    a0 = defs.TY_ID_I32
                    invoke emit_slots.normalize_t0
                end
                // t1 = rhs[i]
                addr.near @a0, codegen.s_addr_t1_v
                invoke hsys.out_cstr
                a0 := s_vd
                a0 += 1
                invoke hsys.out_u64
                invoke hsys.out_nl
                if s_i == 0 then
                    addr.near @a0, codegen.s_t1_ld32_t1
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_t1_ld32_t1_p
                    invoke hsys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_rbrack_nl
                    invoke hsys.out_cstr
                end
                if s_el == defs.TY_ID_I32 then
                    addr.near @a0, codegen.s_t1_sext32
                    invoke hsys.out_cstr
                end
                a0 = defs.OP_DIV
                a1 := s_el
                invoke emit_expr.int_divmod
                // Store lane result t0:32 into frame.v<vd>[i]
                addr.near @a0, codegen.s_addr_t1_v
                invoke hsys.out_cstr
                a0 := s_vd
                invoke hsys.out_u64
                invoke hsys.out_nl
                if s_i == 0 then
                    addr.near @a0, codegen.s_st_32
                    invoke hsys.out_cstr
                else
                    addr.near @a0, codegen.s_st32_off
                    invoke hsys.out_cstr
                    a0 := s_i
                    a0 <<= 2
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_spill_e_end
                    invoke hsys.out_cstr
                end
                s_i += 1
            end
            addr.near @a0, codegen.s_addr_t0_v
            invoke hsys.out_cstr
            a0 := s_vd
            invoke hsys.out_u64
            invoke hsys.out_nl
            a0 = 0
            a1 = 0
            a2 := s_n
            invoke emit_vec_load_ptr
        .done:
        end
        ret
    end

// emit_vec_minmax(is_max: arg0 [0=min, 1=max], elem_tid: arg1) — v0 = min/max(v0, v1)
contract emit_vec_minmax
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_minmax:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        frame save abi.lr, align 16
            if a1 == defs.TY_ID_F32 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_fmin
                else
                    addr.near @a0, codegen.s_vec_fmax
                end
            elseif a1 == defs.TY_ID_U8 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_b_umin
                else
                    addr.near @a0, codegen.s_vec_b_umax
                end
            elseif a1 == defs.TY_ID_I16 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_h_smin
                else
                    addr.near @a0, codegen.s_vec_h_smax
                end
            elseif a1 == defs.TY_ID_U16 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_h_umin
                else
                    addr.near @a0, codegen.s_vec_h_umax
                end
            elseif a1 == defs.TY_ID_F64 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_d_fminnm
                else
                    addr.near @a0, codegen.s_vec_d_fmaxnm
                end
            elseif a1 == defs.TY_ID_I32 then
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_smin
                else
                    addr.near @a0, codegen.s_vec_smax
                end
            else
                if a0 == 0 then
                    addr.near @a0, codegen.s_vec_umin
                else
                    addr.near @a0, codegen.s_vec_umax
                end
            end
            invoke hsys.out_cstr
        end
        ret
    end

// emit_vec_swizzle(packed: arg0, elem_tid: arg1, vdepth: arg2) — swizzles v0 in-place
contract emit_vec_swizzle
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_swizzle:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_pk @ abi.s0, s_el @ abi.s1, s_vd @ abi.s2, s_n @ abi.s3, s_i @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(imm: u64), align 16
            s_pk := a0
            s_el := a1
            s_vd := a2
            s_n := s_pk
            s_n &= 15
            tmp := s_pk
            tmp >>= 21
            tmp &= 1
            if tmp == 0 then
                // Pure lane permutation: NEON ins v2.s[i], v0.s[l_i] / SSE2 pshufd xmm0, xmm0, imm8
                addr.near @a0, codegen.s_vec_swz_a64_p
                invoke hsys.out_cstr
                tmp = 0
                mem64[stack + frame.imm] = tmp
                s_i = 0
                while s_i <u s_n do
                    addr.near @a0, codegen.s_vec_swz_ins1
                    invoke hsys.out_cstr
                    a0 := s_i
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_vec_swz_ins2
                    invoke hsys.out_cstr
                    tmp := s_pk
                    if s_i == 0 then
                        tmp >>= 4
                    elseif s_i == 1 then
                        tmp >>= 8
                    elseif s_i == 2 then
                        tmp >>= 12
                    else
                        tmp >>= 16
                    end
                    tmp &= 3
                    // Accumulate pshufd imm8
                    tmp2 := tmp
                    if s_i == 1 then
                        tmp2 <<= 2
                    elseif s_i == 2 then
                        tmp2 <<= 4
                    elseif s_i == 3 then
                        tmp2 <<= 6
                    end
                    a0 = mem64[stack + frame.imm]
                    a0 |= tmp2
                    mem64[stack + frame.imm] = a0
                    a0 := tmp
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_vec_swz_ins3
                    invoke hsys.out_cstr
                    s_i += 1
                end
                addr.near @a0, codegen.s_vec_swz_x86
                invoke hsys.out_cstr
                a0 = mem64[stack + frame.imm]
                invoke hsys.out_u64
                invoke hsys.out_nl
                addr.near @a0, codegen.s_end_nl
                invoke hsys.out_cstr
            else
                // Contains '0' or '1' constant lanes: portable staging via frame.v<vd> -> frame.v<vd+1>
                addr.near @a0, codegen.s_addr_t1_v
                invoke hsys.out_cstr
                a0 := s_vd
                invoke hsys.out_u64
                invoke hsys.out_nl
                a0 = 0
                a1 = 1
                a2 = 4
                invoke emit_vec_store_ptr

                s_i = 0
                while s_i <u s_n do
                    tmp := s_pk
                    if s_i == 0 then
                        tmp >>= 4
                    elseif s_i == 1 then
                        tmp >>= 8
                    elseif s_i == 2 then
                        tmp >>= 12
                    else
                        tmp >>= 16
                    end
                    tmp &= 15
                    mem64[stack + frame.imm] = tmp
                    if tmp == 4 then
                        addr.near @a0, codegen.s_t0_zero
                        invoke hsys.out_cstr
                    elseif tmp == 5 then
                        if s_el == defs.TY_ID_F32 then
                            a0 = 16256
                            a0 <<= 16                       // 0x3f800000 = 1.0f
                            invoke emit_slots.load_imm_t0
                        else
                            a0 = 1
                            invoke emit_slots.load_imm_t0
                        end
                    else
                        addr.near @a0, codegen.s_addr_t1_v
                        invoke hsys.out_cstr
                        a0 := s_vd
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        tmp = mem64[stack + frame.imm]
                        if tmp == 0 then
                            addr.near @a0, codegen.s_t0_ld32_t1
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_ld32_t1_p
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.imm]
                            a0 <<= 2
                            invoke hsys.out_u64
                            addr.near @a0, codegen.s_rbrack_nl
                            invoke hsys.out_cstr
                        end
                    end
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    a0 += 1
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    if s_i == 0 then
                        addr.near @a0, codegen.s_st_32
                        invoke hsys.out_cstr
                    else
                        addr.near @a0, codegen.s_st32_off
                        invoke hsys.out_cstr
                        a0 := s_i
                        a0 <<= 2
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_spill_e_end
                        invoke hsys.out_cstr
                    end
                    s_i += 1
                end
                addr.near @a0, codegen.s_addr_t0_v
                invoke hsys.out_cstr
                a0 := s_vd
                a0 += 1
                invoke hsys.out_u64
                invoke hsys.out_nl
                a0 = 0
                a1 = 0
                a2 := s_n
                invoke emit_vec_load_ptr
            end
        end
        ret
    end

// emit_vec_eq(is_neq: arg0 [0=eq, 1=neq], elem_tid: arg1, lanes: arg2) — t0 = bool(v0 ==/!= v1)
contract emit_vec_eq
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_eq:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_neq @ abi.s0, s_el @ abi.s1, s_n @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_neq := a0
            s_el := a1
            s_n := a2
            if s_el == defs.TY_ID_F32 then
                addr.near @a0, codegen.s_vec_feq_a64
            else
                addr.near @a0, codegen.s_vec_ieq_a64
            end
            invoke hsys.out_cstr
            if s_n == 2 then
                addr.near @a0, codegen.s_vec_eq_a64_2
            elseif s_n == 3 then
                addr.near @a0, codegen.s_vec_eq_a64_3
            else
                addr.near @a0, codegen.s_vec_eq_a64_4
            end
            invoke hsys.out_cstr
            if s_el == defs.TY_ID_F32 then
                addr.near @a0, codegen.s_vec_feq_x86
            else
                addr.near @a0, codegen.s_vec_ieq_x86
            end
            invoke hsys.out_cstr
            if s_n == 2 then
                addr.near @a0, codegen.s_vec_eq_fin_2
            elseif s_n == 3 then
                addr.near @a0, codegen.s_vec_eq_fin_3
            else
                addr.near @a0, codegen.s_vec_eq_fin_4
            end
            invoke hsys.out_cstr
            if s_neq ~= 0 then
                addr.near @a0, codegen.s_bool_not
                invoke hsys.out_cstr
            end
        end
        ret
    end

// emit_vec_dot(elem_tid: arg0, lanes: arg1) — t0 = horizontal sum of (v0 * v1)
contract emit_vec_dot
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_vec_dot:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let s_el @ abi.s0, s_n @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_el := a0
            s_n := a1
            a0 = defs.OP_MUL
            a1 := s_el
            a2 := s_n
            a3 = 0
            invoke emit_vec_alu
            if s_el == defs.TY_ID_F32 then
                if s_n == 2 then
                    addr.near @a0, codegen.s_vec_fdot_2
                elseif s_n == 3 then
                    addr.near @a0, codegen.s_vec_fdot_3
                else
                    addr.near @a0, codegen.s_vec_fdot_4
                end
                invoke hsys.out_cstr
            else
                if s_n == 2 then
                    addr.near @a0, codegen.s_vec_idot_2
                elseif s_n == 3 then
                    addr.near @a0, codegen.s_vec_idot_3
                else
                    addr.near @a0, codegen.s_vec_idot_4
                end
                invoke hsys.out_cstr
                if s_el == defs.TY_ID_I32 then
                    a0 = defs.TY_ID_I32
                    invoke emit_slots.normalize_t0
                end
            end
        end
        ret
    end

// is_simple_vec_rhs(node_id: arg0, state) -> ret0 = 1 if node can load directly into v1/xmm1 without touching v0
contract is_simple_vec_rhs
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
is_simple_vec_rhs:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0, op @ abi.t1
        let s_id @ abi.s0, s_np @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            s_id := a0
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.type_id]
            invoke sema.is_vec_type
            if r0 ~= 0 then
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_IDENT then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    kind = mem32[r0 + defs.Sym.kind]
                    if kind == defs.SYMK_LOCAL then
                        r0 = 1
                        goto .done
                    elseif kind == defs.SYMK_PARAM then
                        r0 = 1
                        goto .done
                    end
                elseif kind == defs.NK_CALL then
                    op = mem32[s_np + defs.AstNode.op]
                    if op == defs.INTR_VEC_CTOR then
                        kind = mem32[s_np + defs.AstNode.c]
                        if kind == 1 then
                            a0 = mem32[s_np + defs.AstNode.b]
                            invoke parser.node_ptr
                            a0 = mem32[r0 + defs.AstNode.type_id]
                            invoke sema.is_vec_type
                            if r0 == 0 then
                                a0 = mem32[s_np + defs.AstNode.b]
                                invoke emit_expr.classify_simple_rhs
                                if r0 ~= 0 then
                                    r0 = 1
                                    goto .done
                                end
                            end
                        end
                    end
                end
                r0 = 0
                goto .done
            end
            a0 := s_id
            invoke emit_expr.classify_simple_rhs
            if r0 ~= 0 then
                r0 = 1
            else
                r0 = 0
            end
        .done:
        end
        ret
    end

// emit_simple_vec_rhs_v1(node_id: arg0, lanes: arg1, state) — loads simple vec/scalar RHS directly into v1/xmm1
contract emit_simple_vec_rhs_v1
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_simple_vec_rhs_v1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, kind @ abi.t0
        let s_id @ abi.s0, s_lanes @ abi.s1, s_np @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_id := a0
            s_lanes := a1
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.type_id]
            invoke sema.is_vec_type
            if r0 ~= 0 then
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_IDENT then
                    a0 = mem32[s_np + defs.AstNode.d]
                    invoke sema.sym_ptr
                    s_id = mem32[r0 + defs.Sym.slot]
                    addr.near @a0, codegen.s_addr_l
                    invoke hsys.out_cstr
                    a0 := s_id
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 1
                    a1 = 0
                    a2 := s_lanes
                    invoke emit_vec_load_ptr
                    goto .done
                end
                // 1-arg scalar splat ctor
                a0 = mem32[s_np + defs.AstNode.b]
            else
                a0 := s_id
            end
            invoke emit_expr.classify_simple_rhs
            a0 := r0
            a1 := r1
            invoke emit_slots.load_rhs_t0
            kind = mem32[s_np + defs.AstNode.type_id]
            match kind
                when defs.TY_ID_I16X8, defs.TY_ID_U16X8 then
                    addr.near @a0, codegen.s_vec_h_splat_1
                when defs.TY_ID_I64X2, defs.TY_ID_F64X2 then
                    addr.near @a0, codegen.s_vec_q_splat_1
                when defs.TY_ID_U8X16 then
                    addr.near @a0, codegen.s_vec_b_splat_1
                else
                    a0 = 1
                    invoke emit_vec_splat_t0
                    goto .done
            end
            invoke hsys.out_cstr
        .done:
        end
        ret
    end

// SSE word shifts cross byte boundaries. Clear the incoming bits in every lane.
contract _byte_shift
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_byte_shift:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, tmp @ abi.t0
		let op @ abi.s0, amount @ abi.s1, lanes @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			op = a0
			amount = a1
			lanes = a2
			if op == defs.OP_SHL then
				addr.near @a0, codegen.s_byte_left
			else
				addr.near @a0, codegen.s_byte_right
			end
			invoke hsys.out_cstr
			a0 = amount
			invoke hsys.out_u64
			if lanes == 32 then
				if op == defs.OP_SHL then
					addr.near @a0, codegen.s_byte_left_hi
				else
					addr.near @a0, codegen.s_byte_right_hi
				end
				invoke hsys.out_cstr
				a0 = amount
				invoke hsys.out_u64
				if op == defs.OP_SHL then
					addr.near @a0, codegen.s_byte_left32
				else
					addr.near @a0, codegen.s_byte_right32
				end
			elseif op == defs.OP_SHL then
				addr.near @a0, codegen.s_byte_left16
			else
				addr.near @a0, codegen.s_byte_right16
			end
			invoke hsys.out_cstr
			a0 = amount
			invoke hsys.out_u64
			invoke hsys.out_nl
			addr.near @a0, codegen.s_byte_mask_imm
			invoke hsys.out_cstr
			a0 = 255
			if op == defs.OP_SHL then
				a0 <<= amount
				a0 &= 255
			else
				a0 >>= amount
			end
			if lanes == 16 then
				movi @tmp, 0x01010101
				a0 *= tmp
			end
			invoke hsys.out_u64
			if lanes == 32 then
				addr.near @a0, codegen.s_byte_mask32
			else
				addr.near @a0, codegen.s_byte_mask16
			end
			invoke hsys.out_cstr
		end
		ret
	end

// vec_expr(node_id: arg0, depth: arg1, vdepth: arg2) — evaluates any TY_VEC expression into v0/xmm0
contract vec_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
vec_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_id @ abi.s0, s_np @ abi.s1, s_depth @ abi.s2, s_vd @ abi.s3, s_aux @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(el: u64, lanes: u64, off: u64, arg_n: u64, old_vd: u64), align 16
            s_id := a0
            s_depth := a1
            s_vd := a2
            kind = mem64[state + defs.State.cur_vdepth]
            mem64[stack + frame.old_vd] = kind
            mem64[state + defs.State.cur_vdepth] = s_vd
            invoke parser.node_ptr
            s_np := r0

            a0 = mem32[s_np + defs.AstNode.type_id]
            invoke sema.type_ptr
            kind = mem32[r0 + defs.TypeDesc.elem]
            mem64[stack + frame.el] = kind
            a0 := r0
            invoke storage_lanes
            mem64[stack + frame.lanes] = r0

            kind = mem32[s_np + defs.AstNode.kind]

            // 1. Local/param variable (stack-homed frame.l<slot>)
            if kind == defs.NK_IDENT then
                a0 = mem32[s_np + defs.AstNode.d]
                invoke sema.sym_ptr
                s_aux = mem32[r0 + defs.Sym.slot]
                addr.near @a0, codegen.s_addr_l
                invoke hsys.out_cstr
                a0 := s_aux
                invoke hsys.out_u64
                invoke hsys.out_nl
                a0 = 0
                a1 = 0
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_load_ptr
                goto .done
            end

            // 2. Unary: OP_DEREF, OP_NEG, OP_BITNOT
            if kind == defs.NK_UNARY then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_DEREF then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_depth
                    invoke emit_expr.expr
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_depth
                a2 := s_vd
                invoke vec_expr
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.OP_NEG then
                    kind = mem64[stack + frame.el]
                    if kind == defs.TY_ID_F32 then
                        addr.near @a0, codegen.s_vec_fneg
                    else
                        addr.near @a0, codegen.s_vec_ineg
                    end
                    invoke hsys.out_cstr
                else
                    kind = mem64[stack + frame.lanes]
                    if kind == 32 then
                        addr.near @a0, codegen.s_byte_not32
                    else
                        addr.near @a0, codegen.s_vec_not
                    end
                    invoke hsys.out_cstr
                end
                goto .done
            end

            // 3. Field access: swizzle (op == 1) or struct field of type TY_VEC
            if kind == defs.NK_FIELD then
                op = mem32[s_np + defs.AstNode.op]
                if op == 1 then
                    // Swizzle: evaluate base TY_VEC (auto-deref if pointer!) -> v0, then swizzle
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.type_ptr
                    kind = mem32[r0 + defs.TypeDesc.kind]
                    if kind == defs.TY_PTR then
                        goto .swz_ptr
                    elseif kind == defs.TY_CONST_PTR then
                    .swz_ptr:
                        a0 = mem32[r0 + defs.TypeDesc.elem]
                        invoke sema.type_ptr
                        op = mem32[r0 + defs.TypeDesc.count]
                        mem64[stack + frame.off] = op
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.off]
                        invoke emit_vec_load_ptr
                    else
                        a0 := s_aux
                        a1 := s_depth
                        a2 := s_vd
                        invoke vec_expr
                    end
                    a0 = mem64[s_np + defs.AstNode.val]
                    a1 = mem64[stack + frame.el]
                    a2 := s_vd
                    invoke emit_vec_swizzle
                    goto .done
                end
                a0 := s_id
                a1 := s_depth
                invoke emit_expr.addr_expr
                a0 = 0
                a1 = 0
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_load_ptr
                goto .done
            end

            // 4. Indexing: arr[i] / ptr[i] of type TY_VEC
            if kind == defs.NK_INDEX then
                a0 := s_id
                a1 := s_depth
                invoke emit_expr.addr_expr
                a0 = 0
                a1 = 0
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_load_ptr
                goto .done
            end

            // 5. Elementwise binary ops: +, -, *, / on (V, V), (V, scalar), (scalar, V)
            if kind == defs.NK_BINARY then
                kind = mem64[stack + frame.el]
                if kind == defs.TY_ID_U8 then
                    s_aux = mem32[s_np + defs.AstNode.a]
                    op = mem32[s_np + defs.AstNode.op]
                    if op <u defs.OP_SHL then
                        kind = mem32[s_np + defs.AstNode.b]
                        mem64[stack + frame.arg_n] = kind
                        goto .byte_pair
                    end
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    invoke vec_expr
                    a0 = mem32[s_np + defs.AstNode.op]
                    a1 = mem64[s_np + defs.AstNode.val]
                    a2 = mem64[stack + frame.lanes]
                    invoke _byte_shift
                    goto .done
                end
                // Fast path: simple RHS loads directly into v1/xmm1 with zero vector stack spills!
                a0 = mem32[s_np + defs.AstNode.b]
                invoke is_simple_vec_rhs
                if r0 ~= 0 then
                    s_aux = mem32[s_np + defs.AstNode.a]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 := s_vd
                        invoke vec_expr
                    else
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                        a0 = 0
                        invoke emit_vec_splat_t0
                    end
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 = mem64[stack + frame.lanes]
                    invoke emit_simple_vec_rhs_v1
                    a0 = mem32[s_np + defs.AstNode.op]
                    a1 = mem64[stack + frame.el]
                    a2 = mem64[stack + frame.lanes]
                    a3 := s_vd
                    invoke emit_vec_alu
                    goto .done
                end
                // Eval LHS into v0, spill to frame.v<vd>
                s_aux = mem32[s_np + defs.AstNode.a]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_vec_type
                if r0 ~= 0 then
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    invoke vec_expr
                else
                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.expr
                    a0 = 0
                    invoke emit_vec_splat_t0
                end
                addr.near @a0, codegen.s_addr_t1_v
                invoke hsys.out_cstr
                a0 := s_vd
                invoke hsys.out_u64
                invoke hsys.out_nl
                a0 = 0
                a1 = 1
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_store_ptr

                // Eval RHS into v1 (at vdepth + 1)
                s_aux = mem32[s_np + defs.AstNode.b]
                a0 := s_aux
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_vec_type
                if r0 ~= 0 then
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    a2 += 1
                    invoke vec_expr
                    addr.near @a0, codegen.s_vec_mov_10
                    invoke hsys.out_cstr
                else
                    kind := s_vd
                    kind += 1
                    mem64[state + defs.State.cur_vdepth] = kind
                    a0 := s_aux
                    a1 := s_depth
                    invoke emit_expr.expr
                    mem64[state + defs.State.cur_vdepth] = s_vd
                    a0 = 1
                    invoke emit_vec_splat_t0
                end

                // Reload LHS from frame.v<vd> into v0
                addr.near @a0, codegen.s_addr_t0_v
                invoke hsys.out_cstr
                a0 := s_vd
                invoke hsys.out_u64
                invoke hsys.out_nl
                a0 = 0
                a1 = 0
                a2 = mem64[stack + frame.lanes]
                invoke emit_vec_load_ptr

                a0 = mem32[s_np + defs.AstNode.op]
                a1 = mem64[stack + frame.el]
                a2 = mem64[stack + frame.lanes]
                a3 := s_vd
                invoke emit_vec_alu
                goto .done
            end

            // 6. Call: constructor, byte shuffle, min, max, clamp, or normal function returning TY_VEC
            if kind == defs.NK_CALL then
                op = mem32[s_np + defs.AstNode.op]
                if op == defs.INTR_CMPEQ then
                    goto .vec_shuffle
                elseif op == defs.INTR_SHUFFLE then
                    goto .vec_shuffle
                elseif op == defs.INTR_TBL then
                .vec_shuffle:
                    s_aux = mem32[s_np + defs.AstNode.b]
                    a0 := s_aux
                    invoke parser.node_ptr
                    kind = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.arg_n] = kind
                .byte_pair:
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    invoke vec_expr
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_store_ptr
                    a0 = mem64[stack + frame.arg_n]
                    a1 := s_depth
                    a2 := s_vd
                    a2 += 1
                    invoke vec_expr
                    kind = mem64[stack + frame.lanes]
                    op = mem32[s_np + defs.AstNode.op]
                    if op == defs.INTR_SHUFFLE then
                        goto .shuffle_move
                    elseif op == defs.INTR_TBL then
                        .shuffle_move:
                        if kind == 32 then
                            addr.near @a0, codegen.s_vec_shuffle_move32
                        else
                            addr.near @a0, codegen.s_vec_shuffle_move16
                        end
                    elseif kind == 32 then
                        addr.near @a0, codegen.s_byte_move32
                    else
                        addr.near @a0, codegen.s_vec_mov_10
                    end
                    invoke hsys.out_cstr
                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    kind = mem64[stack + frame.lanes]
                    op = mem32[s_np + defs.AstNode.op]
                    if kind == 16 then
                        match op
                            when defs.OP_BITAND then
                                addr.near @a0, codegen.s_byte_and16
                            when defs.OP_BITOR then
                                addr.near @a0, codegen.s_byte_or16
                            when defs.OP_BITXOR then
                                addr.near @a0, codegen.s_byte_xor16
                            when defs.OP_ADD then
                                addr.near @a0, codegen.s_vec_b_add
                            when defs.OP_SUB then
                                addr.near @a0, codegen.s_vec_b_sub
                            when defs.INTR_CMPEQ then
                                addr.near @a0, codegen.s_byte_eq16
                            else
                                addr.near @a0, codegen.s_vec_shuffle16
                        end
                    else
                        match op
                            when defs.OP_BITAND then
                                addr.near @a0, codegen.s_byte_and32
                            when defs.OP_BITOR then
                                addr.near @a0, codegen.s_byte_or32
                            when defs.OP_BITXOR then
                                addr.near @a0, codegen.s_byte_xor32
                            when defs.INTR_CMPEQ then
                                addr.near @a0, codegen.s_byte_eq32
                            else
                                addr.near @a0, codegen.s_vec_shuffle32
                        end
                    end
                    invoke hsys.out_cstr
                    goto .done
                elseif op == defs.INTR_VEC_CTOR then
                    kind = mem32[s_np + defs.AstNode.c]
                    s_aux = mem32[s_np + defs.AstNode.b]
                    if kind == 1 then
                        // Splat or identity copy
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 := s_aux
                            a1 := s_depth
                            a2 := s_vd
                            invoke vec_expr
                        else
                            a0 := s_aux
                            a1 := s_depth
                            invoke emit_expr.expr
                            kind = mem64[stack + frame.el]
                            if kind == defs.TY_ID_U8 then
                                kind = mem64[stack + frame.lanes]
                                if kind == 16 then
                                    addr.near @a0, codegen.s_vec_bcast16
                                else
                                    addr.near @a0, codegen.s_vec_bcast32
                                end
                            elseif kind == defs.TY_ID_I16 then
                                addr.near @a0, codegen.s_vec_h_splat_0
                            elseif kind == defs.TY_ID_U16 then
                                addr.near @a0, codegen.s_vec_h_splat_0
                            elseif kind == defs.TY_ID_I64 then
                                addr.near @a0, codegen.s_vec_q_splat_0
                            elseif kind == defs.TY_ID_F64 then
                                addr.near @a0, codegen.s_vec_q_splat_0
                            else
                                a0 = 0
                                invoke emit_vec_splat_t0
                                goto .done
                            end
                            invoke hsys.out_cstr
                        end
                        goto .done
                    end
                    // Multi-arg component / flattening ctor: stage into frame.v<vd>
                    kind = 0
                    mem64[stack + frame.off] = kind
                    while s_aux ~= 0 do
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        mem64[stack + frame.arg_n] = a0
                        invoke sema.is_vec_type
                        if r0 ~= 0 then
                            a0 = mem64[stack + frame.arg_n]
                            invoke sema.type_ptr
                            kind = mem32[r0 + defs.TypeDesc.count]
                            mem64[stack + frame.arg_n] = kind
                            a0 := s_aux
                            a1 := s_depth
                            a2 := s_vd
                            a2 += 1
                            invoke vec_expr
                            addr.near @a0, codegen.s_addr_t1_v
                            invoke hsys.out_cstr
                            a0 := s_vd
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            kind = mem64[stack + frame.off]
                            if kind ~= 0 then
                                addr.near @a0, codegen.s_t1_add_imm
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.off]
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                            end
                            a0 = 0
                            a1 = 1
                            a2 = mem64[stack + frame.arg_n]
                            invoke emit_vec_store_ptr
                            kind = mem64[stack + frame.arg_n]
                            op = mem64[stack + frame.el]
                            if op ~= defs.TY_ID_U8 then
                                kind <<= 2
                            end
                            op = mem64[stack + frame.off]
                            op += kind
                            mem64[stack + frame.off] = op
                        else
                            kind := s_vd
                            kind += 1
                            mem64[state + defs.State.cur_vdepth] = kind
                            a0 := s_aux
                            a1 := s_depth
                            invoke emit_expr.expr
                            mem64[state + defs.State.cur_vdepth] = s_vd
                            addr.near @a0, codegen.s_addr_t1_v
                            invoke hsys.out_cstr
                            a0 := s_vd
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            kind = mem64[stack + frame.off]
                            op = mem64[stack + frame.el]
                            if op == defs.TY_ID_U8 then
                                if kind == 0 then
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
                                kind = mem64[stack + frame.off]
                                kind += 1
                            elseif op == defs.TY_ID_I64 then
                                goto .wide_lane
                            elseif op == defs.TY_ID_F64 then
                                .wide_lane:
                                if kind == 0 then
                                    addr.near @a0, codegen.s_st_64
                                    invoke hsys.out_cstr
                                else
                                    addr.near @a0, codegen.s_st64_off
                                    invoke hsys.out_cstr
                                    a0 = 8
                                    invoke hsys.out_u64
                                    addr.near @a0, codegen.s_spill_e_end
                                    invoke hsys.out_cstr
                                end
                                kind = 8
                            else
                                if kind == 0 then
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
                                kind = mem64[stack + frame.off]
                                kind += 4
                            end
                            mem64[stack + frame.off] = kind
                        end
                        a0 := s_aux
                        invoke parser.node_ptr
                        s_aux = mem32[r0 + defs.AstNode.next]
                    end
                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    goto .done
                elseif op == defs.INTR_VEC_MIN then
                    goto .vec_mm
                elseif op == defs.INTR_VEC_MAX then
                .vec_mm:
                    s_aux = mem32[s_np + defs.AstNode.b]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.next]
                    invoke is_simple_vec_rhs
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 := s_vd
                        invoke vec_expr
                        a0 := s_aux
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.next]
                        a1 = mem64[stack + frame.lanes]
                        invoke emit_simple_vec_rhs_v1
                        op = mem32[s_np + defs.AstNode.op]
                        if op == defs.INTR_VEC_MAX then
                            a0 = 1
                        else
                            a0 = 0
                        end
                        a1 = mem64[stack + frame.el]
                        invoke emit_vec_minmax
                        goto .done
                    end
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    invoke vec_expr
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_store_ptr

                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    a2 += 1
                    invoke vec_expr
                    addr.near @a0, codegen.s_vec_mov_10
                    invoke hsys.out_cstr

                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr

                    op = mem32[s_np + defs.AstNode.op]
                    if op == defs.INTR_VEC_MAX then
                        a0 = 1
                    else
                        a0 = 0
                    end
                    a1 = mem64[stack + frame.el]
                    invoke emit_vec_minmax
                    goto .done
                elseif op == defs.INTR_VEC_CLAMP then
                    // v -> frame.v<vd>
                    s_aux = mem32[s_np + defs.AstNode.b]
                    a0 := s_aux
                    a1 := s_depth
                    a2 := s_vd
                    invoke vec_expr
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_store_ptr

                    // lo -> v1; v0 = max(v0, lo) -> frame.v<vd>
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 := s_vd
                        a2 += 1
                        invoke vec_expr
                        addr.near @a0, codegen.s_vec_mov_10
                        invoke hsys.out_cstr
                    else
                        kind := s_vd
                        kind += 1
                        mem64[state + defs.State.cur_vdepth] = kind
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                        mem64[state + defs.State.cur_vdepth] = s_vd
                        a0 = 1
                        invoke emit_vec_splat_t0
                    end
                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    a0 = 1
                    a1 = mem64[stack + frame.el]
                    invoke emit_vec_minmax
                    addr.near @a0, codegen.s_addr_t1_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 1
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_store_ptr

                    // hi -> v1; v0 = min(v0, hi)
                    a0 := s_aux
                    invoke parser.node_ptr
                    s_aux = mem32[r0 + defs.AstNode.next]
                    a0 := s_aux
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        a0 := s_aux
                        a1 := s_depth
                        a2 := s_vd
                        a2 += 1
                        invoke vec_expr
                        addr.near @a0, codegen.s_vec_mov_10
                        invoke hsys.out_cstr
                    else
                        kind := s_vd
                        kind += 1
                        mem64[state + defs.State.cur_vdepth] = kind
                        a0 := s_aux
                        a1 := s_depth
                        invoke emit_expr.expr
                        mem64[state + defs.State.cur_vdepth] = s_vd
                        a0 = 1
                        invoke emit_vec_splat_t0
                    end
                    addr.near @a0, codegen.s_addr_t0_v
                    invoke hsys.out_cstr
                    a0 := s_vd
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    a0 = 0
                    a1 = 0
                    a2 = mem64[stack + frame.lanes]
                    invoke emit_vec_load_ptr
                    a0 = 0
                    a1 = mem64[stack + frame.el]
                    invoke emit_vec_minmax
                    goto .done
                else
                    // Normal function call returning TY_VEC: *x2 in r0, *x3/*x4 in (r0, r1)
                    a0 := s_id
                    a1 := s_depth
                    a2 := s_vd
                    invoke emit_expr.call_raw
                    kind = mem64[stack + frame.lanes]
                    if kind == 2 then
                        addr.near @a0, codegen.s_vec_from_r0
                    else
                        addr.near @a0, codegen.s_vec_from_r01
                    end
                    invoke hsys.out_cstr
                    goto .done
                end
            end
        .done:
            kind = mem64[stack + frame.old_vd]
            mem64[state + defs.State.cur_vdepth] = kind
        end
        ret
    end

// calc_vspill_expr(node_id: arg0, vdepth: arg1) -> (max_vs: ret0, vector flags: ret1, bit 0 used, bit 1 needs 32-byte spills)
contract calc_vspill_expr
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_vspill_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_vd @ abi.s1, s_max @ abi.s2, s_hv @ abi.s3, s_cur @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(idx: u64), align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .done
            end
            s_vd := a1
            s_max = 0
            s_hv = 0
            invoke parser.node_ptr
            s_np := r0

            a0 = mem32[s_np + defs.AstNode.type_id]
            invoke sema.is_vec_type
            if r0 ~= 0 then
                s_hv |= 1
                kind = mem32[s_np + defs.AstNode.type_id]
                if kind == defs.TY_ID_U8X32 then
                    s_hv |= 2
                end
            end

            kind = mem32[s_np + defs.AstNode.kind]
            if kind == defs.NK_UNARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_FIELD then
                op = mem32[s_np + defs.AstNode.op]
                if op == 1 then
                    s_hv |= 1
                    kind = mem64[s_np + defs.AstNode.val]
                    kind >>= 21
                    kind &= 1
                    if kind ~= 0 then
                        kind := s_vd
                        kind += 2
                        if kind >u s_max then
                            s_max := kind
                        end
                    end
                end
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_INDEX then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_BINARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                // Vector binary ops & vector == / ~= spill LHS at vdepth and evaluate RHS at vdepth+1
                // Integer vector OP_DIV additionally uses vdepth and vdepth+1
                a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.type_id]
                invoke sema.is_vec_type
                kind := r0
                if kind == 0 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    kind := r0
                end
                if kind ~= 0 then
                    s_hv |= 1
                    a0 = mem32[s_np + defs.AstNode.b]
                    invoke is_simple_vec_rhs
                    kind = mem32[s_np + defs.AstNode.type_id]
                    if kind == defs.TY_ID_U8X16 then
                        r0 = 0
                    elseif kind == defs.TY_ID_U8X32 then
                        r0 = 0
                    end
                    if r0 ~= 0 then
                        op = mem32[s_np + defs.AstNode.op]
                        if op == defs.OP_DIV then
                            kind := s_vd
                            kind += 2
                            if kind >u s_max then
                                s_max := kind
                            end
                        end
                    else
                        op = mem32[s_np + defs.AstNode.op]
                        if op == defs.OP_DIV then
                            kind := s_vd
                            kind += 2
                        else
                            kind := s_vd
                            kind += 1
                        end
                        if kind >u s_max then
                            s_max := kind
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_vd
                        a1 += 1
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                    end
                else
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_vd
                    invoke calc_vspill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                end
            elseif kind == defs.NK_CALL then
                kind = mem32[s_np + defs.AstNode.flags]
                movi @op, defs.NFLG_INDIRECT_CALL
                kind &= op
                if kind ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_vd
                    invoke calc_vspill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                end
                op = mem32[s_np + defs.AstNode.op]
                s_cur = mem32[s_np + defs.AstNode.b]
                if op == defs.INTR_MOVEMASK then
                    while s_cur ~= 0 do
                        a0 := s_cur
                        a1 := s_vd
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_cur = mem32[r0 + defs.AstNode.next]
                    end
                    goto .cv_call_done
                elseif op == defs.INTR_CMPEQ then
                    goto .cv_shuffle
                elseif op == defs.INTR_SHUFFLE then
                    goto .cv_shuffle
                elseif op == defs.INTR_TBL then
                .cv_shuffle:
                    s_hv |= 1
                    kind := s_vd
                    kind += 1
                    if kind >u s_max then
                        s_max := kind
                    end
                    kind = 0
                    mem64[stack + frame.idx] = kind
                    while s_cur ~= 0 do
                        a0 := s_cur
                        a1 := s_vd
                        kind = mem64[stack + frame.idx]
                        if kind ~= 0 then
                            a1 += 1
                        end
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                        kind = mem64[stack + frame.idx]
                        kind += 1
                        mem64[stack + frame.idx] = kind
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_cur = mem32[r0 + defs.AstNode.next]
                    end
                    goto .cv_call_done
                elseif op == defs.INTR_VEC_CTOR then
                    s_hv |= 1
                    kind = mem32[s_np + defs.AstNode.c]
                    if kind >=u 2 then
                        kind := s_vd
                        kind += 1
                        if kind >u s_max then
                            s_max := kind
                        end
                    end
                    while s_cur ~= 0 do
                        a0 := s_cur
                        a1 := s_vd
                        a1 += 1
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_cur = mem32[r0 + defs.AstNode.next]
                    end
                elseif op >=u defs.INTR_VEC_DOT then
                    if op <=u defs.INTR_VEC_CLAMP then
                        s_hv |= 1
                        // Zero-vspill fast path for dot(a, b), min(a, b), max(a, b) with simple RHS
                        if op ~= defs.INTR_VEC_CLAMP then
                            if s_cur ~= 0 then
                                a0 := s_cur
                                invoke parser.node_ptr
                                a0 = mem32[r0 + defs.AstNode.next]
                                invoke is_simple_vec_rhs
                                if r0 ~= 0 then
                                    a0 := s_cur
                                    a1 := s_vd
                                    invoke calc_vspill_expr
                                    if r0 >u s_max then
                                        s_max := r0
                                    end
                                    s_hv |= r1
                                    goto .cv_call_done
                                end
                            end
                        end
                        kind := s_vd
                        kind += 1
                        if kind >u s_max then
                            s_max := kind
                        end
                        kind = 0
                        mem64[stack + frame.idx] = kind
                        while s_cur ~= 0 do
                            a0 := s_cur
                            a1 := s_vd
                            kind = mem64[stack + frame.idx]
                            if kind ~= 0 then
                                a1 += 1
                            end
                            invoke calc_vspill_expr
                            if r0 >u s_max then
                                s_max := r0
                            end
                            s_hv |= r1
                            kind = mem64[stack + frame.idx]
                            kind += 1
                            mem64[stack + frame.idx] = kind
                            a0 := s_cur
                            invoke parser.node_ptr
                            s_cur = mem32[r0 + defs.AstNode.next]
                        end
                    .cv_call_done:
                    else
                        goto .cv_normal_call
                    end
                else
                    .cv_normal_call:
                    // Normal call (or other intrinsic): each arg i evaluated at vdepth + i; *x3/*x4 arg needs slot vdepth+i
                    kind = 0
                    mem64[stack + frame.idx] = kind
                    while s_cur ~= 0 do
                        a0 := s_cur
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.type_id]
                        invoke sema.type_ptr
                        kind = mem32[r0 + defs.TypeDesc.kind]
                        if kind == defs.TY_VEC then
                            s_hv |= 1
                            op = mem32[r0 + defs.TypeDesc.size]
                            if op >u 8 then
                                kind := s_vd
                                op = mem64[stack + frame.idx]
                                kind += op
                                kind += 1
                                if kind >u s_max then
                                    s_max := kind
                                end
                            end
                        end
                        a0 := s_cur
                        a1 := s_vd
                        op = mem64[stack + frame.idx]
                        a1 += op
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                        kind = mem64[stack + frame.idx]
                        kind += 1
                        mem64[stack + frame.idx] = kind
                        a0 := s_cur
                        invoke parser.node_ptr
                        s_cur = mem32[r0 + defs.AstNode.next]
                    end
                end
            elseif kind == defs.NK_RECORD_LIT then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_vd
                    invoke calc_vspill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
            end
            r0 := s_max
            r1 := s_hv
        .done:
        end
        ret
    end

// calc_vspill_stmt(node_id: arg0, vdepth: arg1) -> (max_vs: ret0, vector flags: ret1, bit 0 used, bit 1 needs 32-byte spills)
contract calc_vspill_stmt
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
calc_vspill_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_np @ abi.s0, s_vd @ abi.s1, s_max @ abi.s2, s_hv @ abi.s3, s_cur @ abi.s4
        let kind @ abi.t0, op @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            if a0 == 0 then
                r0 = 0
                r1 = 0
                goto .done
            end
            s_vd := a1
            s_max = 0
            s_hv = 0
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_BLOCK then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_vd
                    invoke calc_vspill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
            elseif kind == defs.NK_LOCAL then
                a0 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_vd
                    invoke calc_vspill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                end
            elseif kind == defs.NK_LOCAL2 then
                a0 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_vd
                    invoke calc_vspill_expr
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                end
            elseif kind == defs.NK_ASSIGN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                // Vector compound assign (including swizzle compound assign) spills old v0 at vdepth (+2 for int div)
                op = mem32[s_np + defs.AstNode.op]
                if op ~= defs.TK_EQ then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        s_hv |= 1
                        op = mem32[s_np + defs.AstNode.op]
                        if op == defs.TK_SLASH_EQ then
                            kind := s_vd
                            kind += 2
                        else
                            kind := s_vd
                            kind += 1
                        end
                        if kind >u s_max then
                            s_max := kind
                        end
                        a0 = mem32[s_np + defs.AstNode.b]
                        a1 := s_vd
                        a1 += 1
                        invoke calc_vspill_expr
                        if r0 >u s_max then
                            s_max := r0
                        end
                        s_hv |= r1
                        goto .ret_res
                    end
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_IF then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_WHILE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_FOR_RANGE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_RETURN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_DEFER then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_EXPR_STMT then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_MATCH then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_vd
                invoke calc_vspill_expr
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.b]
                    a1 := s_vd
                    invoke calc_vspill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_vd
                invoke calc_vspill_stmt
                if r0 >u s_max then
                    s_max := r0
                end
                s_hv |= r1
            elseif kind == defs.NK_CONST_IF then
                op = mem64[s_np + defs.AstNode.val]
                if op == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                elseif op == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                else
                    a0 = 0
                end
                if a0 ~= 0 then
                    a1 := s_vd
                    invoke calc_vspill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                end
            elseif kind == defs.NK_CONST_FOR then
                s_cur = mem32[s_np + defs.AstNode.d]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_vd
                    invoke calc_vspill_stmt
                    if r0 >u s_max then
                        s_max := r0
                    end
                    s_hv |= r1
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
            end
        .ret_res:
            r0 := s_max
            r1 := s_hv
        .done:
        end
        ret
    end

